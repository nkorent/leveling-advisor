-- The detours inside a zone (1.13.0): LevelingAdvisor/Data/Detours.lua.
--   .venv/bin/python -m pipeline.water      (once, and when SPF's maps change: the water cells)
--   luajit tools/make-detours.lua [--stats] [zone ...]
-- Run after the quest data or the walk graph changes (spec/engine/detours_real_spec.lua fails
-- when the file no longer matches the quest data).
--
-- The route measured every leg inside a zone by the straight line, so a quest giver on a plateau
-- 200 yd away over a cliff looked near when the walk to it was 3,800 yd (the owner, Hyjal,
-- 2026-12-13). This works out, from the shipped walk graph (Data/Walk0.lua, Walk1.lua, read by
-- Engine/WalkGraph.lua, so it matches what ships), how many yards further than the straight line
-- the shortest walk is between the places quests send a player to, and keeps the pairs where that
-- matters. Engine/Detours.lua reads the file; the format is described there.
--
-- * Places. Every quest's giver, turn-in and objective points, per zone, on a grid of 64 x 64
--   cells of the zone's map (Detours.cell). A cell's place is its point nearest the middle of its
--   points.
-- * Walks. From each cell's place, the shortest yards over the graph (plain yards: the road
--   factor is the drawn way's taste, not a distance) to every other cell's place, within the
--   zone's box widened by BOX_YD. An end joins every node within SNAP_YD by a straight leg. A
--   ledge drop is one-way, so the walks are worked out from each cell (a to b and b to a differ).
-- * Water. The graph has none (a river is a wall to it, as a cliff is: right for the drawn way,
--   which leads over the bridge). A river is swum in seconds and a cliff is not climbed, so here
--   a walk may swim: the water cells within some 130 yd of a shore (pipeline/water.py's file,
--   data/build/water-<map>.bin, from SPF's fine grid) are joined to each other at SWIM times
--   their yards (swimming is that much slower than running) and to the graph's nodes at the shore.
-- * Kept. A pair whose walk is at least FACTOR times the straight line and at least MIN_YD (and
--   one and a half cells) longer: its extra yards. A pair with no walk in the box is not kept
--   (the straight line, as before): the graph has no lifts and no boats, so what lies between is
--   not known.
-- Zones without a rect on a continent with a walk graph (Zephras Isle) have no detours.
package.path = "./?.lua;" .. package.path
local H = require("spec.helpers.engine")
local ADDON = "LevelingAdvisor"
local ns = H.load()
H.loadData(ns)
local chunk = require("spec.helpers.chunk")
local Detours = ns.Detours
local db = ns.DB.new(ns.Data)

local SNAP_YD = 40
local LINK_YD = 36
local SWIM = 1.5
local BOX_YD = 600
local FACTOR = 1.3
local MIN_YD = 150
-- pipeline/poi.py's CONTINENT_BOUNDS (left, right, top, bottom) and the instance map of each
local BOUNDS = {
  [1414] = { 17066.6, -19733.2, 12799.9, -11733.3, map = 1, file = "Walk1" },
  [1415] = { 16000.0, -19199.9, 7466.6, -15999.9, map = 0, file = "Walk0" },
}

local sqrt, floor, huge = math.sqrt, math.floor, math.huge

local function world(mapID, x, y)
  local c, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
  local b = c and BOUNDS[c]
  if not b then return nil end
  return b[3] - cy * (b[3] - b[4]), b[1] - cx * (b[1] - b[2])
end

-- The places: zones[mapID][cell] = { x, y } (the cell's place, zone 0-100).
local function places()
  local points = {}
  local function add(p)
    if type(p) == "table" and p.mapID and type(p.x) == "number" and type(p.y) == "number" then
      local zone = points[p.mapID]
      if not zone then zone = {}; points[p.mapID] = zone end
      local cell = Detours.cell(p.x, p.y)
      local list = zone[cell]
      if not list then list = {}; zone[cell] = list end
      list[#list + 1] = { p.x, p.y }
    end
  end
  for _, id in ipairs(db:questIDs()) do
    local q = db:quest(id)
    add(q.giver); add(q.turnIn)
    for _, p in ipairs(type(q.points) == "table" and q.points or {}) do add(p) end
  end
  local zones = {}
  for mapID, cells in pairs(points) do
    zones[mapID] = {}
    for cell, list in pairs(cells) do
      local mx, my = 0, 0
      for _, p in ipairs(list) do mx, my = mx + p[1], my + p[2] end
      mx, my = mx / #list, my / #list
      local best, bestD
      for _, p in ipairs(list) do
        local d = (p[1] - mx) ^ 2 + (p[2] - my) ^ 2
        if not bestD or d < bestD or (d == bestD and (p[1] < best[1] or (p[1] == best[1] and p[2] < best[2]))) then
          best, bestD = p, d
        end
      end
      zones[mapID][cell] = best
    end
  end
  return zones
end

-- pipeline/water.py's file of a continent: which cells of the fine grid are water near a shore.
local CS = 1600 / 3 / 67
local waters = {}
local function waterOf(map)
  if waters[map] == nil then
    local path = "data/build/water-" .. map .. ".bin"
    local f = io.open(path, "rb")
    if not f then
      io.stderr:write("make-detours: " .. path .. " is missing: run `.venv/bin/python -m pipeline.water` first\n")
      os.exit(2)
    end
    local s = f:read("*a")
    f:close()
    local line = s:match("^[^\n]*\n")
    local cx0, cy0, GX, GY = line:match("^(-?%d+) (-?%d+) (%d+) (%d+)")
    waters[map] = { s = s, off = #line, x0 = tonumber(cx0) * 67, y0 = tonumber(cy0) * 67, GX = tonumber(GX),
      GY = tonumber(GY) }
  end
  return waters[map]
end

-- One zone's graph, read once: the walk graph's nodes and the water cells a walker swims get an
-- index; adj[i] = { to, yards, to, yards, ... }. A water cell's id is negative: -(gx * GY + gy) - 1.
-- A swum cell joins its 8 neighbours that are swum (SWIM times the yards), and, at the shore (a
-- ground cell beside it), the graph's nodes within LINK_YD by a straight leg that crosses no
-- blocked cell; such a node joins it the same way.
local function reader(g, map, box)
  local index, X, Y, adj, ids, n = {}, {}, {}, {}, {}, 0
  local w = waterOf(map)
  local ws, off, GX, GY, wx0, wy0 = w.s, w.off, w.GX, w.GY, w.x0, w.y0
  local sbyte = string.byte
  local function class(gx, gy)
    if gx < 0 or gy < 0 or gx >= GX or gy >= GY then return 0 end
    return sbyte(ws, off + gx * GY + gy + 1)
  end
  local function shore(gx, gy)
    for dx = -1, 1 do
      for dy = -1, 1 do
        if class(gx + dx, gy + dy) == 1 then return true end
      end
    end
    return false
  end
  -- no blocked cell on the straight line between two cells
  local function clear(ax, ay, bx, by)
    local steps = 2 * math.max(math.abs(bx - ax), math.abs(by - ay))
    for k = 1, steps - 1 do
      local t = k / steps
      if class(floor(ax + (bx - ax) * t + 0.5), floor(ay + (by - ay) * t + 0.5)) == 0 then return false end
    end
    return true
  end
  local function at(id)
    local i = index[id]
    if i ~= nil then return i end
    local x, y
    if id < 0 then
      local c = -id - 1
      x, y = (wx0 + floor(c / GY) + 0.5) * CS, (wy0 + c % GY + 0.5) * CS
    else
      x, y = g:node(id)
    end
    if not x or x < box[1] or x > box[2] or y < box[3] or y > box[4] then
      index[id] = false
      return false
    end
    n = n + 1
    index[id], X[n], Y[n], ids[n] = n, x, y, id
    return n
  end
  local near = {}
  local reach = math.ceil(LINK_YD / CS)
  local function edges(i)
    local list = adj[i]
    if list then return list end
    list = {}
    local m, id = 0, ids[i]
    local gx, gy = floor(X[i] / CS) - wx0, floor(Y[i] / CS) - wy0
    if id < 0 then
      for dx = -1, 1 do
        for dy = -1, 1 do
          if (dx ~= 0 or dy ~= 0) and class(gx + dx, gy + dy) == 2 then
            local j = at(-((gx + dx) * GY + gy + dy) - 1)
            if j then
              m = m + 2
              list[m - 1], list[m] = j, CS * sqrt(dx * dx + dy * dy) * SWIM
            end
          end
        end
      end
      if shore(gx, gy) then
        local count = g:nodesNear(map, X[i], Y[i], LINK_YD, near)
        for k = 1, count do
          local j = at(near[k])
          if j and clear(gx, gy, floor(X[j] / CS) - wx0, floor(Y[j] / CS) - wy0) then
            m = m + 2
            list[m - 1], list[m] = j, sqrt((X[j] - X[i]) ^ 2 + (Y[j] - Y[i]) ^ 2)
          end
        end
      end
    else
      for v, yd in g:edges(id) do
        m = m + 2
        list[m - 1], list[m] = v, yd
      end
      for k = 1, m, 2 do list[k] = at(list[k]) end
      for dx = -reach, reach do
        for dy = -reach, reach do
          local cx, cy = gx + dx, gy + dy
          if class(cx, cy) == 2 and shore(cx, cy) then
            local d = sqrt(dx * dx + dy * dy) * CS
            if d <= LINK_YD and clear(gx, gy, cx, cy) then
              local j = at(-(cx * GY + cy) - 1)
              if j then
                m = m + 2
                list[m - 1], list[m] = j, d
              end
            end
          end
        end
      end
    end
    adj[i] = list
    return list
  end
  local snapped = {}
  local function snap(x, y, out)
    local count = g:nodesNear(map, x, y, SNAP_YD, snapped)
    local m = 0
    for k = 1, count do
      local i = at(snapped[k])
      if i then
        m = m + 1
        out[m] = { i, sqrt((X[i] - x) ^ 2 + (Y[i] - y) ^ 2) }
      end
    end
    return out
  end
  return { snap = snap, edges = edges, count = function() return n end }
end

-- The shortest yards from the nodes `from` ({ index, yards }) to every node: dist[index].
local hc, hi = {}, {}
local function shortest(r, from, dist)
  local hn = 0
  local function push(c, i)
    hn = hn + 1
    local k = hn
    while k > 1 do
      local p = floor(k / 2)
      if hc[p] <= c then break end
      hc[k], hi[k] = hc[p], hi[p]
      k = p
    end
    hc[k], hi[k] = c, i
  end
  for _, s in ipairs(from) do
    if not dist[s[1]] or s[2] < dist[s[1]] then
      dist[s[1]] = s[2]
      push(s[2], s[1])
    end
  end
  while hn > 0 do
    local c, u = hc[1], hi[1]
    local lc, li = hc[hn], hi[hn]
    hn = hn - 1
    local k = 1
    while true do
      local l = 2 * k
      if l > hn then break end
      if l < hn and hc[l + 1] < hc[l] then l = l + 1 end
      if hc[l] >= lc then break end
      hc[k], hi[k] = hc[l], hi[l]
      k = l
    end
    hc[k], hi[k] = lc, li
    if c <= dist[u] then
      local list = r.edges(u)
      for j = 1, #list, 2 do
        local v = list[j]
        if v then
          local nc = c + list[j + 1]
          local old = dist[v]
          if not old or nc < old then
            dist[v] = nc
            push(nc, v)
          end
        end
      end
    end
  end
  return dist
end

local graphs = {}
local function graphOf(b)
  if not graphs[b.file] then
    local w = { Data = {}, Tuning = ns.Tuning }
    chunk(ADDON .. "/Data/" .. b.file .. ".lua")(ADDON, w)
    graphs[b.file] = ns.WalkGraph.new(w.Data.walk)
  end
  return graphs[b.file]
end

-- One zone -> { cells (sorted), extra = { [from * 4096 + to] = yards } }, stats
local function zoneDetours(mapID, cells)
  local z = db:zone(mapID)
  local b = z and z.continent and BOUNDS[z.continent]
  if not (b and z.rect) then return nil end
  local ax, ay = world(mapID, 0, 0)
  local bx, by = world(mapID, 100, 100)
  local box = { math.min(ax, bx) - BOX_YD, math.max(ax, bx) + BOX_YD, math.min(ay, by) - BOX_YD, math.max(ay, by) + BOX_YD }
  local r = reader(graphOf(b), b.map, box)
  local list = {}
  for cell in pairs(cells) do list[#list + 1] = cell end
  table.sort(list)
  local zw, zh = ns.Geo.zoneYards(db, mapID)
  local cellYd = sqrt((zw / Detours.GRID) ^ 2 + (zh / Detours.GRID) ^ 2)
  local least = math.max(MIN_YD, 1.5 * cellYd)
  local snaps, wx, wy = {}, {}, {}
  for _, cell in ipairs(list) do
    local p = cells[cell]
    wx[cell], wy[cell] = world(mapID, p[1], p[2])
    snaps[cell] = r.snap(wx[cell], wy[cell], {})
  end
  local extra, stats = {}, { cells = #list, unsnapped = 0, pairs = 0, nowalk = 0 }
  for _, a in ipairs(list) do
    if #snaps[a] == 0 then
      stats.unsnapped = stats.unsnapped + 1
    else
      local dist = shortest(r, snaps[a], {})
      for _, c in ipairs(list) do
        if c ~= a and #snaps[c] > 0 then
          local best = huge
          for _, s in ipairs(snaps[c]) do
            local d = dist[s[1]]
            if d and d + s[2] < best then best = d + s[2] end
          end
          local straight = sqrt((wx[a] - wx[c]) ^ 2 + (wy[a] - wy[c]) ^ 2)
          if best == huge then
            stats.nowalk = stats.nowalk + 1
          elseif best >= straight * FACTOR and best - straight >= least then
            extra[a * 4096 + c] = best - straight
            stats.pairs = stats.pairs + 1
          end
          if os.getenv("DUMP") and best < huge then
            print(string.format("%5.1f,%5.1f -> %5.1f,%5.1f  straight %5d  walk %5d  x%.2f", cells[a][1], cells[a][2],
              cells[c][1], cells[c][2], straight, best, best / math.max(straight, 1)))
          end
        end
      end
    end
  end
  stats.nodes = r.count()
  return { cells = list, extra = extra }, stats
end

-- main ---------------------------------------------------------------------------------------
local statsOnly, only = false, {}
for _, a in ipairs(arg) do
  if a == "--stats" then statsOnly = true else only[tonumber(a)] = true end
end
local zones = places()
local ids = {}
for mapID in pairs(zones) do ids[#ids + 1] = mapID end
table.sort(ids)
local out, total, bytes = {}, 0, 0
for _, mapID in ipairs(ids) do
  if next(only) == nil or only[mapID] then
    local t0 = os.clock()
    local d, stats = zoneDetours(mapID, zones[mapID])
    if d then
      io.stderr:write(string.format("%5d %-26s cells %4d  no nodes %3d  pairs %6d  no walk %5d  nodes %6d  %.1fs\n",
        mapID, db:zone(mapID).name:sub(1, 26), stats.cells, stats.unsnapped, stats.pairs, stats.nowalk,
        stats.nodes, os.clock() - t0))
      if stats.pairs > 0 then
        out[#out + 1] = { mapID, Detours.encode(d.extra, d.cells) }
        total, bytes = total + stats.pairs, bytes + #out[#out][2]
      end
    end
  end
end
io.stderr:write(string.format("%d zones with detours, %d pairs, %d bytes\n", #out, total, bytes))
if statsOnly or next(only) ~= nil then return end

local lines = {
  "-- Derived from Shortest Path Forever's walking maps (Cillian Berragan, GPL-3.0-or-later, commit c7a1e42db753db84758ac6df96cfd6ae036e9259),",
  "-- baked from the WoW: Forever 1.60.1.71139 client's terrain with TrinityCore's tools, through our walk graph",
  "-- (Data/Walk*.lua, pipeline/walk.py), and from the quests' places (Data/Quests.lua); by tools/make-detours.lua.",
  "-- Do not edit.",
  string.format("-- %d zones, %d pairs. Format %d, read by Engine/Detours.lua and described there: per zone, the pairs of", #out,
    total, Detours.FORMAT),
  "-- places between which the shortest walk is much longer than the straight line, with the extra yards.",
  "local _, ns = ...",
  "ns.Data = ns.Data or {}",
  "ns.Data.detours = {",
  string.format("  format = %d,", Detours.FORMAT),
  string.format("  stamp = %d,", Detours.stamp(db)),
  "  zones = {",
}
for _, row in ipairs(out) do
  lines[#lines + 1] = string.format("    [%d] = %q,", row[1], row[2])
end
lines[#lines + 1] = "  },"
lines[#lines + 1] = "}"
lines[#lines + 1] = ""
local f = assert(io.open(ADDON .. "/Data/Detours.lua", "w"))
f:write(table.concat(lines, "\n"))
f:close()
io.stderr:write("wrote " .. ADDON .. "/Data/Detours.lua\n")
