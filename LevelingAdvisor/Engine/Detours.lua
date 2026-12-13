local _, ns = ...

-- The detours inside a zone (1.13.0; the owner, Hyjal, 2026-12-13: "ti questovi se pokupljaju
-- iznad litice do koje ja ne mogu doci osim ako ne prehodam pola mape"). The route measured a leg
-- inside a zone by the straight line; Data/Detours.lua (tools/make-detours.lua, from the walk
-- graph) holds, per zone, the pairs of places between which the shortest walk is much longer, with
-- the extra yards. Pure Lua: no WoW globals.
--
-- A place is a cell of the zone's map on a grid of GRID x GRID (Detours.cell): the cells that hold
-- a quest's giver, turn-in or objective point. The file:
--   ns.Data.detours = { format = 1, stamp = n, zones = { [mapID] = "<cells>|<groups>" } }
--   cells: every place of the zone, 2 characters each (the cell, base 64, WalkGraph's alphabet);
--   groups: per place with detours, its cell (2), the count of its pairs (2), then per pair the
--   other cell (2) and the extra yards in units of UNIT (2). A pair is one way (from the group's
--   cell): a ledge is dropped from, not climbed. Only zones with a pair are listed.
--   stamp: Detours.stamp of the quest data the file was made from.
-- A zone's string is decoded when first asked for; KEEP zones stay decoded (the zone the player
-- is in and one more), the least recently used goes.
--
-- Detours.extra(db, mapID, x1, y1, x2, y2) -> yards to add to the straight line from point 1 to
--   point 2 of zone mapID (0-100), 0 without data or without a detour. A point in a cell that is
--   no place (the player in the wilds) counts as the nearest place within NEAR cells of it; with
--   none that near, 0.
-- Detours.walk(db, a, b) -> yards|nil, sameContinent: Geo.distance(db, a, b), plus the extra
--   when both points are in one zone. What the route's legs are measured with.
-- Detours.cell(x, y) -> the cell of a zone point. Detours.encode(extra, cells) and
-- Detours.stamp(db) are the file's writer's (tools/make-detours.lua) and its spec's;
-- Detours.count(db, mapID) -> the zone's pairs, or nil without a string that reads (the spec's).
local Detours = {}
ns.Detours = Detours

local floor, byte, char = math.floor, string.byte, string.char

local FORMAT = 1
local GRID = 64
local UNIT = 8
local KEEP = 2
local NEAR = 3
Detours.FORMAT, Detours.GRID, Detours.UNIT = FORMAT, GRID, UNIT

local ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
local VALUE = {}
for i = 1, 64 do VALUE[byte(ALPHABET, i)] = i - 1 end

function Detours.cell(x, y)
  local cx, cy = floor(x * GRID / 100), floor(y * GRID / 100)
  if cx < 0 then cx = 0 elseif cx >= GRID then cx = GRID - 1 end
  if cy < 0 then cy = 0 elseif cy >= GRID then cy = GRID - 1 end
  return cx * GRID + cy
end
local cellOf = Detours.cell

local function two(v)
  return char(byte(ALPHABET, floor(v / 64) + 1), byte(ALPHABET, v % 64 + 1))
end

-- extra: { [from * 4096 + to] = yards }; cells: the zone's places (a list) -> the zone's string.
function Detours.encode(extra, cells)
  local sorted = {}
  for _, c in ipairs(cells) do sorted[#sorted + 1] = c end
  table.sort(sorted)
  local out = {}
  for _, c in ipairs(sorted) do out[#out + 1] = two(c) end
  out[#out + 1] = "|"
  local keys = {}
  for k in pairs(extra) do keys[#keys + 1] = k end
  table.sort(keys)
  local i = 1
  while i <= #keys do
    local from, j = floor(keys[i] / 4096), i
    while j < #keys and floor(keys[j + 1] / 4096) == from do j = j + 1 end
    out[#out + 1] = two(from) .. two(j - i + 1)
    for k = i, j do
      local units = floor(extra[keys[k]] / UNIT + 0.5)
      if units < 1 then units = 1 elseif units > 4095 then units = 4095 end
      out[#out + 1] = two(keys[k] % 4096) .. two(units)
    end
    i = j + 1
  end
  return table.concat(out)
end

-- The quest data's places as one number: the count of (zone, cell) pairs that hold a giver, a
-- turn-in or an objective point, and a sum over them. The file's stamp: a spec fails when the
-- quest data's places changed and the file was not made again.
function Detours.stamp(db)
  local seen, count, sum = {}, 0, 0
  local function add(p)
    if type(p) == "table" and p.mapID and type(p.x) == "number" and type(p.y) == "number" then
      local key = p.mapID * 4096 + cellOf(p.x, p.y)
      if not seen[key] then
        seen[key] = true
        count, sum = count + 1, (sum + key) % 1000003
      end
    end
  end
  for _, id in ipairs(db:questIDs()) do
    local q = db:quest(id)
    add(q.giver); add(q.turnIn)
    for _, p in ipairs(type(q.points) == "table" and q.points or {}) do add(p) end
  end
  return count * 1000003 + sum
end

-- Decoded zones: per data table (weak), { [mapID] = { place = { [cell] = true }, extra = {...},
-- used = n } }, false for a string that does not read.
local decoded = setmetatable({}, { __mode = "k" })
local clock = 0

local function read(s)
  local z = { place = {}, extra = {}, used = 0 }
  local bar = s:find("|", 1, true)
  local n = #s
  if not bar or bar % 2 ~= 1 or (n - bar) % 4 ~= 0 then return false end
  -- the number of the 2 characters at pos, or nil for a character that is none of the alphabet's
  local function at(pos)
    local hi, lo = VALUE[byte(s, pos)], VALUE[byte(s, pos + 1)]
    return hi and lo and hi * 64 + lo
  end
  for pos = 1, bar - 1, 2 do
    local cell = at(pos)
    if not cell then return false end
    z.place[cell] = true
  end
  local pos = bar + 1
  while pos <= n do
    local from, count = at(pos), at(pos + 2)
    pos = pos + 4
    if not (from and count) or pos + count * 4 - 1 > n then return false end
    for _ = 1, count do
      local to, units = at(pos), at(pos + 2)
      if not (to and units) then return false end
      z.extra[from * 4096 + to] = units * UNIT
      pos = pos + 4
    end
  end
  return z
end

local function zoneOf(db, mapID)
  local data = type(db) == "table" and type(db.detours) == "function" and db:detours()
  if type(data) ~= "table" or data.format ~= FORMAT or type(data.zones) ~= "table" then return nil end
  local s = data.zones[mapID]
  if type(s) ~= "string" then return nil end
  local zones = decoded[data]
  if not zones then
    zones = {}
    decoded[data] = zones
  end
  local z = zones[mapID]
  if z == nil then
    z = read(s)
    zones[mapID] = z
    -- the least recently used decoded zone goes once more than KEEP are held
    local count, oldest, oldestAt = 0, nil, nil
    for id, other in pairs(zones) do
      if other then
        count = count + 1
        if id ~= mapID and (not oldestAt or other.used < oldestAt) then oldest, oldestAt = id, other.used end
      end
    end
    if count > KEEP and oldest then zones[oldest] = nil end
  end
  if z then
    clock = clock + 1
    z.used = clock
  end
  return z or nil
end

-- The place a point counts as: its own cell when that is one, else the nearest place within NEAR
-- cells (rings outward; in a ring the first in a fixed order), else nil.
local function placeOf(z, x, y)
  local cell = cellOf(x, y)
  local place = z.place
  if place[cell] then return cell end
  local cx, cy = floor(cell / GRID), cell % GRID
  for ring = 1, NEAR do
    local best, bestD
    for dx = -ring, ring do
      for dy = -ring, ring do
        if dx == ring or dx == -ring or dy == ring or dy == -ring then
          local nx, ny = cx + dx, cy + dy
          if nx >= 0 and nx < GRID and ny >= 0 and ny < GRID and place[nx * GRID + ny] then
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then best, bestD = nx * GRID + ny, d end
          end
        end
      end
    end
    if best then return best end
  end
  return nil
end

function Detours.extra(db, mapID, x1, y1, x2, y2)
  local z = zoneOf(db, mapID)
  if not z then return 0 end
  local a = placeOf(z, x1, y1)
  local b = a and placeOf(z, x2, y2)
  if not b or a == b then return 0 end
  return z.extra[a * 4096 + b] or 0
end

function Detours.count(db, mapID)
  local z = zoneOf(db, mapID)
  if not z then return nil end
  local n = 0
  for _ in pairs(z.extra) do n = n + 1 end
  return n
end

function Detours.walk(db, a, b)
  local d, same = ns.Geo.distance(db, a, b)
  if d then
    local m1, x1, y1 = ns.Geo.unpackPoint(a)
    local m2, x2, y2 = ns.Geo.unpackPoint(b)
    if m1 == m2 then d = d + Detours.extra(db, m1, x1, y1, x2, y2) end
  end
  return d, same
end
