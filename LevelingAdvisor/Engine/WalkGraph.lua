local _, ns = ...

-- The walk graph (Contract G): pipeline/walk.py's encoded tiles (Data/Walk*.lua), read in place.
-- Pure Lua 5.1, no WoW globals.
--
-- Coordinates are world yards per continent instance map (UnitPosition's frame: x north, y west).
-- A tile is one ADT tile of 1600/3 yd, keyed (tx + 64) * 128 + (ty + 64), tx = floor(x / TILE); it
-- holds 17 x 17 blocks of 4 x 4 cells of TILE/67 yd, and up to 7 nodes (parts) per block. The string
-- format is described in pipeline/walk.py (encode_tile).
--
-- Memory. A tile is indexed when first used: one number per node (its cell, layer, open flag,
-- faction, level, edge flags and where its record starts in the string) and the first node of each
-- block, in a slot's reused arrays; at most CACHE tiles are indexed, the least recently used one
-- goes. Edges and bends are read from the tile's string as they are asked for, so a slot holds no
-- per-edge array.
--
-- Ids. A node's id is tileId * 4096 + block * 8 + part, tileId = mapSlot * 16384 + tile key: it names
-- the node without reading anything, and stays valid while the graph lives (a dropped tile is indexed
-- again). A bend's index is tileId * 2^19 + (block * 8 + part) * 64 + its place among the node's
-- bends. fromTables numbers nodes by index (the maps in ascending order, one after the other).
--
-- Edges: `for to, yards, factor, bendFirst, bendCount in g:edges(id) do ... end`. The iterator is one
-- shared function and its state one of CURSORS reused cursors: a call makes no table and no closure,
-- and loops may nest that deep. yards runs along the bends; factor is 1.0 on road to 1.6 off.
-- The cursors are shared, so a sliced search must not yield inside an edge loop (other code may
-- start CURSORS loops before it resumes): read a node's edges to the end, then yield. WalkRoute does
-- (it copies a node's edges before anything else, and yields only between nodes; specced).
-- Two parts of a block may stand on one cell (a floor over another); their ids differ.
local WalkGraph = {}
ns.WalkGraph = WalkGraph

local floor, sqrt, max, min, byte = math.floor, math.sqrt, math.max, math.min, string.byte
local pcall, type, next, ipairs = pcall, type, next, ipairs

local FORMAT = 1
local TILE = 1600 / 3
local CELLS = 67
local CS = TILE / CELLS
local BLOCK = 4
local BLOCKS = 17
local BLOCK_YD = BLOCK * CS
local PARTS = 7
local CACHE = 24
local CURSORS = 4
local TILE_IDS = 16384
local NODE_IDS = 4096
local BEND_IDS = 524288                -- 2^19 bend indexes a tile
local META = 32768                     -- an index entry: meta + META * (flags + FLAGS * pos)
local FLAGS = 2048
local FACTOR = { [0] = 1.0, 1.2, 1.4, 1.6 }

local VALUE, POP, BIT, FOUR = {}, {}, {}, { [0] = 1, 4, 16 }
do
  local alphabet = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
  for i = 1, 64 do VALUE[byte(alphabet, i)] = i - 1 end
  for v = 0, 255 do
    local n, x = 0, v
    while x > 0 do n, x = n + x % 2, floor(x / 2) end
    POP[v] = n
  end
  for d = 0, 10 do BIT[d] = 2 ^ d end
end

-- Block offsets: the 8 neighbours (bits 0-7 of a node's mask) and the block itself (8), 0-based;
-- then the ring two blocks away, in pipeline/walk.py's order.
local NEAR_X = { [0] = 1, -1, 0, 0, 1, 1, -1, -1, 0 }
local NEAR_Y = { [0] = 0, 0, 1, -1, 1, -1, 1, -1, 0 }
local RING_X, RING_Y = {}, {}
do
  local i = 0
  for dx = -2, 2 do
    for dy = -2, 2 do
      if max(dx, -dx, dy, -dy) == 2 then
        RING_X[i], RING_Y[i], i = dx, dy, i + 1
      end
    end
  end
end

local Graph = {}
Graph.__index = Graph

-- ---------------------------------------------------------------- reading a tile

-- A varint at pos: (value, next pos).
local function var(s, pos)
  local v, shift = 0, 1
  while true do
    local c = VALUE[byte(s, pos)]
    pos = pos + 1
    if c < 32 then return v + c * shift, pos end
    v, shift = v + (c - 32) * shift, shift * 32
  end
end

-- Past a node's edge targets (pos where its extra targets would begin): (the number of edges, the
-- position after the targets, the first extra target's position).
local function targets(s, pos, flags)
  local count, first = POP[flags % 256], pos
  if flags % 512 >= 256 then
    local extra
    extra, pos = var(s, pos)
    first = pos
    for _ = 1, extra do
      local c = VALUE[byte(s, pos)]
      pos = pos + 1
      if c == 63 then
        local _
        _, pos = var(s, pos)
      end
    end
    count = count + extra
  end
  return count, pos, first
end

-- Indexes tile string s into slot t (errors on malformed data; the caller pcalls): t.first[b] ..
-- t.first[b + 1] - 1 are block b's nodes; t.node[i] = meta + META * (flags + FLAGS * pos), meta =
-- cell + 16 * layer + 32 * open + 64 * faction + 256 * level, pos where its targets begin.
local function index(t, s)
  if VALUE[byte(s, 1)] ~= FORMAT then error("walk_tile_format") end
  local first, node, pf, pl = t.first, t.node, t.pf, t.pl
  local count, pos = var(s, 2)
  for a = 0, count - 1 do
    pf[a], pos = var(s, pos)
    pl[a], pos = var(s, pos)
  end
  count, pos = var(s, pos)
  local n, b, area = 0, -1, 0
  for _ = 1, count do
    local v
    v, pos = var(s, pos)
    local nb = b + floor(v / 8) + 1
    if nb >= BLOCKS * BLOCKS then error("walk_tile_block") end
    for k = b + 1, nb do first[k] = n + 1 end
    b = nb
    for _ = 1, v % 8 + 1 do
      n = n + 1
      local c = VALUE[byte(s, pos)]
      local flags = VALUE[byte(s, pos + 1)] + 64 * VALUE[byte(s, pos + 2)]
      pos = pos + 3
      if flags >= 2048 then
        area, pos = var(s, pos)
        flags = flags - 2048
      end
      if not pl[area] or pl[area] > 127 or pf[area] > 3 then error("walk_tile_area") end
      node[n] = c + 64 * pf[area] + 256 * pl[area] + META * (flags + FLAGS * pos)
      local edges
      edges, pos = targets(s, pos, flags)
      local groups = floor((edges + 2) / 3)
      if flags % 1024 >= 512 then pos = pos + groups end
      if flags >= 1024 then
        local bends = 0
        for g = 0, groups - 1 do
          local v3 = VALUE[byte(s, pos + g)]
          bends = bends + v3 % 4 + floor(v3 / 4) % 4 + floor(v3 / 16)
        end
        pos = pos + groups + 2 * bends
      end
    end
  end
  for k = b + 1, BLOCKS * BLOCKS do first[k] = n + 1 end
  if pos ~= #s + 1 then error("walk_tile_length") end
  t.n = n
end

local function newSlot()
  return { first = {}, node = {}, pf = {}, pl = {}, n = 0, tileId = -1, used = 0, s = "", x0 = 0, y0 = 0,
    tx = 0, ty = 0 }
end

-- The slot of tile tileId, indexed on demand (nil when the tile has no usable data).
function Graph:tile(tileId)
  local slot = self.slotOf[tileId]
  self.clock = self.clock + 1
  if slot then
    slot.used = self.clock
    return slot.n > 0 and slot or nil
  end
  local mapSlot = floor(tileId / TILE_IDS)
  local key = tileId - mapSlot * TILE_IDS
  local tiles = self.tiles[mapSlot]
  local s = tiles and tiles[key]
  if type(s) ~= "string" then return nil end
  local slots = self.slots
  if #slots < CACHE then
    slot = newSlot()
    slots[#slots + 1] = slot
  else
    slot = slots[1]
    for i = 2, #slots do
      if slots[i].used < slot.used then slot = slots[i] end
    end
    self.slotOf[slot.tileId] = nil
  end
  local tx, ty = floor(key / 128) - 64, key % 128 - 64
  slot.tileId, slot.used, slot.n, slot.s = tileId, self.clock, 0, s
  slot.tx, slot.ty, slot.x0, slot.y0 = tx, ty, tx * TILE, ty * TILE
  self.slotOf[tileId] = slot
  if not pcall(index, slot, s) then slot.n = 0 end
  return slot.n > 0 and slot or nil
end

-- (slot, local index, block) of a node id, or nil.
function Graph:locate(id)
  if type(id) ~= "number" or id < 0 or id % 1 ~= 0 then return nil end
  local st = self.static
  if st then
    if id >= 1 and id <= st.n then return st, id, 0 end
    return nil
  end
  local tileId = floor(id / NODE_IDS)
  local slot = self:tile(tileId)
  if not slot then return nil end
  local rest = id - tileId * NODE_IDS
  local b = floor(rest / 8)
  if b >= BLOCKS * BLOCKS then return nil end
  local i = slot.first[b] + rest % 8
  if i >= slot.first[b + 1] then return nil end
  return slot, i, b
end

-- The world position of cell `cell` (0-15) of block b of slot t.
local function cellXY(t, b, cell)
  return t.x0 + (floor(b / BLOCKS) * BLOCK + floor(cell / BLOCK) + 0.5) * CS,
    t.y0 + (b % BLOCKS * BLOCK + cell % BLOCK + 0.5) * CS
end

-- ---------------------------------------------------------------- the API

function Graph:node(id)
  local t, i, b = self:locate(id)
  if not t then return nil end
  if t == self.static then
    local m = t.meta[i]
    return t.x[i], t.y[i], m % 2, floor(m / 4) % 4, floor(m / 16), floor(m / 2) % 2 == 1
  end
  local meta = t.node[i] % META
  local x, y = cellXY(t, b, meta % 16)
  return x, y, floor(meta / 16) % 2, floor(meta / 64) % 4, floor(meta / 256), floor(meta / 32) % 2 == 1
end

-- A static graph's next edge (fromTables).
local function nextStatic(c)
  local t, j = c.g.static, c.at
  if j >= c.stop then return nil end
  c.at = j + 1
  local px, py, yards = t.x[c.i], t.y[c.i], 0
  local first, count = t.eb[j], t.bends[j]
  for k = first, first + count - 1 do
    yards = yards + sqrt((t.bx[k] - px) ^ 2 + (t.by[k] - py) ^ 2)
    px, py = t.bx[k], t.by[k]
  end
  local to = t.to[j]
  return to, yards + sqrt((t.x[to] - px) ^ 2 + (t.y[to] - py) ^ 2), t.factor[j], first, count
end

-- A tile's next edge, read from the tile's string at the cursor. The cursor holds only numbers: the
-- tile is looked up again each step, and indexed again if it was dropped meanwhile.
local function nextEdge(c)
  local k = c.at
  if k >= c.count then return nil end
  local g = c.g
  local t = g:tile(c.tileId)
  if not t then return nil end
  local s = t.s
  c.at = k + 1
  local dbx, dby, part
  if k < c.near then
    local d, mask = c.d, c.mask
    while floor(mask / BIT[d]) % 2 == 0 do d = d + 1 end
    c.d = d + 1
    dbx, dby, part = NEAR_X[d], NEAR_Y[d], 0
  else
    local code = VALUE[byte(s, c.xpos)]
    c.xpos = c.xpos + 1
    if code < 63 then
      dbx, dby, part = NEAR_X[code % 9], NEAR_Y[code % 9], floor(code / 9)
    else
      code, c.xpos = var(s, c.xpos)
      local r = floor(code / PARTS)
      dbx, dby, part = RING_X[r], RING_Y[r], code % PARTS
      if not dbx then return nil end
    end
  end
  local group, shift = floor(k / 3), FOUR[k % 3]
  local class = c.fpos > 0 and floor(VALUE[byte(s, c.fpos + group)] / shift) % 4 or 3
  local bends = c.cpos > 0 and floor(VALUE[byte(s, c.cpos + group)] / shift) % 4 or 0
  local px, py, yards, bp, gx, gy = c.sx, c.sy, 0, c.bpos, c.gx, c.gy
  for _ = 1, bends do
    local qx = t.x0 + (gx + VALUE[byte(s, bp)] - 32 + 0.5) * CS
    local qy = t.y0 + (gy + VALUE[byte(s, bp + 1)] - 32 + 0.5) * CS
    yards = yards + sqrt((qx - px) ^ 2 + (qy - py) ^ 2)
    px, py, bp = qx, qy, bp + 2
  end
  c.bpos = bp
  local bendFirst = c.bendBase + c.bord
  c.bord = c.bord + bends
  local tbx, tby = floor(c.b / BLOCKS) + dbx, c.b % BLOCKS + dby
  local ttx, tty = t.tx + floor(tbx / BLOCKS), t.ty + floor(tby / BLOCKS)
  local to = (c.mapBase + (ttx + 64) * 128 + tty + 64) * NODE_IDS + (tbx % BLOCKS * BLOCKS + tby % BLOCKS) * 8 + part
  local tx, ty = g:node(to)
  if not tx then return nextEdge(c) end
  return to, yards + sqrt((tx - px) ^ 2 + (ty - py) ^ 2), FACTOR[class], bendFirst, bends
end

local function noEdge() return nil end

-- Sets cursor c to the start of node i's edges (slot t, block b): where its targets, factor classes,
-- bend counts and bends begin, and where it stands.
local function start(c, t, i, b)
  local entry = t.node[i]
  local meta = entry % META
  local rest = floor(entry / META)
  local flags, pos = rest % FLAGS, floor(rest / FLAGS)
  local count, after, xpos = targets(t.s, pos, flags)
  local groups = floor((count + 2) / 3)
  c.count, c.near, c.mask, c.d, c.xpos, c.at = count, POP[flags % 256], flags % 256, 0, xpos, 0
  c.fpos = flags % 1024 >= 512 and after or 0
  if c.fpos > 0 then after = after + groups end
  c.cpos = flags >= 1024 and after or 0
  c.bpos = after + (c.cpos > 0 and groups or 0)
  local cell = meta % 16
  c.gx, c.gy = floor(b / BLOCKS) * BLOCK + floor(cell / BLOCK), b % BLOCKS * BLOCK + cell % BLOCK
  c.sx, c.sy = t.x0 + (c.gx + 0.5) * CS, t.y0 + (c.gy + 0.5) * CS
  c.b, c.tileId, c.mapBase = b, t.tileId, t.tileId - ((t.tx + 64) * 128 + t.ty + 64)
  c.bendBase, c.bord = t.tileId * BEND_IDS + (b * 8 + i - t.first[b]) * 64, 0
end

function Graph:edges(id)
  local t, i, b = self:locate(id)
  if not t then return noEdge end
  local c = self.cursors[self.cursor]
  self.cursor = self.cursor % CURSORS + 1
  if t == self.static then
    c.i, c.at, c.stop = i, t.e0[i], t.e0[i + 1]
    return nextStatic, c
  end
  start(c, t, i, b)
  return nextEdge, c
end

function Graph:bend(i)
  if type(i) ~= "number" then return nil end
  local st = self.static
  if st then return st.bx[i], st.by[i] end
  local tileId = floor(i / BEND_IDS)
  local rest = i - tileId * BEND_IDS
  local t, n, b = self:locate(tileId * NODE_IDS + floor(rest / 64))
  if not t then return nil end
  local c = self.scratch
  start(c, t, n, b)
  local p = c.bpos + 2 * (rest % 64)
  return t.x0 + (c.gx + VALUE[byte(t.s, p)] - 32 + 0.5) * CS, t.y0 + (c.gy + VALUE[byte(t.s, p + 1)] - 32 + 0.5) * CS
end

-- Inserts id at squared distance d2 into out[1..n], nearest first (dist keeps the distances).
local function insert(out, dist, n, id, d2)
  local k = n
  while k >= 1 and dist[k] > d2 do
    out[k + 1], dist[k + 1] = out[k], dist[k]
    k = k - 1
  end
  out[k + 1], dist[k + 1] = id, d2
  return n + 1
end

function Graph:nodesNear(mapID, x, y, radius, out)
  local dist, r2, n = self.dist, radius * radius, 0
  local st = self.static
  if st then
    local range = self.ranges[mapID]
    if not range then return 0 end
    for i = range[1], range[2] do
      local d2 = (st.x[i] - x) ^ 2 + (st.y[i] - y) ^ 2
      if d2 <= r2 then n = insert(out, dist, n, i, d2) end
    end
    return n
  end
  local mapSlot = self.mapSlot[mapID]
  if not mapSlot then return 0 end
  for tx = floor((x - radius) / TILE), floor((x + radius) / TILE) do
    for ty = floor((y - radius) / TILE), floor((y + radius) / TILE) do
      local tileId = mapSlot * TILE_IDS + (tx + 64) * 128 + ty + 64
      local t = self:tile(tileId)
      if t then
        local first, node = t.first, t.node
        local bx1 = min(BLOCKS - 1, floor((x + radius - t.x0) / BLOCK_YD))
        local by0 = max(0, floor((y - radius - t.y0) / BLOCK_YD))
        local by1 = min(BLOCKS - 1, floor((y + radius - t.y0) / BLOCK_YD))
        for bx = max(0, floor((x - radius - t.x0) / BLOCK_YD)), bx1 do
          for by = by0, by1 do
            local b = bx * BLOCKS + by
            local i0 = first[b]
            for i = i0, first[b + 1] - 1 do
              local nx, ny = cellXY(t, b, node[i] % 16)
              local d2 = (nx - x) ^ 2 + (ny - y) ^ 2
              if d2 <= r2 then n = insert(out, dist, n, tileId * NODE_IDS + b * 8 + i - i0, d2) end
            end
          end
        end
      end
    end
  end
  return n
end

-- How many tiles are indexed now (debug, specs).
function Graph:tilesCached()
  local n = 0
  for _ in next, self.slotOf do n = n + 1 end
  return n
end

-- A cursor with every field it will hold, so using it never grows it.
local function newCursor(g)
  return { g = g, at = 0, count = 0, near = 0, mask = 0, d = 0, xpos = 0, fpos = 0, cpos = 0, bpos = 0, gx = 0,
    gy = 0, sx = 0, sy = 0, b = 0, tileId = 0, mapBase = 0, bendBase = 0, bord = 0, i = 0, stop = 0 }
end

local function newGraph()
  local g = setmetatable({ slots = {}, slotOf = {}, clock = 0, dist = {}, cursors = {}, cursor = 1,
    tiles = {}, mapSlot = {} }, Graph)
  for i = 1, CURSORS do g.cursors[i] = newCursor(g) end
  g.scratch = newCursor(g)
  return g
end

-- data: ns.Data.walk ({ [continent map] = { [tile key] = string } }) or nil (an empty graph).
function WalkGraph.new(data)
  local g = newGraph()
  if type(data) ~= "table" then return g end
  local maps = {}
  for mapID, tiles in next, data do
    if type(mapID) == "number" and type(tiles) == "table" then maps[#maps + 1] = mapID end
  end
  table.sort(maps)
  for slot, mapID in ipairs(maps) do
    g.mapSlot[mapID], g.tiles[slot] = slot, data[mapID]
  end
  return g
end

-- For specs: t = { [map] = { nodes = { {x, y, layer, faction, level, open}, ... },
--   edges = { {a, b, factor, bends = { {x, y}, ... }}, ... } } }, a and b node indexes of that map.
function WalkGraph.fromTables(t)
  local g = newGraph()
  local s = { x = {}, y = {}, meta = {}, e0 = {}, to = {}, factor = {}, eb = {}, bends = {}, bx = {}, by = {},
    n = 0 }
  g.static, g.ranges = s, {}
  local maps = {}
  for mapID in next, t do maps[#maps + 1] = mapID end
  table.sort(maps)
  local ne, nb = 0, 0
  for _, mapID in ipairs(maps) do
    local m, base = t[mapID], s.n
    local out = {}
    for _, e in ipairs(m.edges or {}) do
      out[e[1]] = out[e[1]] or {}
      out[e[1]][#out[e[1]] + 1] = e
    end
    for i, nd in ipairs(m.nodes or {}) do
      local id = base + i
      s.x[id], s.y[id] = nd[1], nd[2]
      s.meta[id] = (nd[3] or 0) + 2 * (nd[6] and 1 or 0) + 4 * (nd[4] or 0) + 16 * (nd[5] or 0)
      s.e0[id] = ne + 1
      for _, e in ipairs(out[i] or {}) do
        ne = ne + 1
        s.to[ne], s.factor[ne], s.eb[ne] = base + e[2], e[3] or 1, nb + 1
        for _, p in ipairs(e.bends or {}) do
          nb = nb + 1
          s.bx[nb], s.by[nb] = p[1], p[2]
        end
        s.bends[ne] = nb + 1 - s.eb[ne]
      end
      s.n = id
    end
    s.e0[s.n + 1] = ne + 1
    g.ranges[mapID] = { base + 1, s.n }
  end
  return g
end
