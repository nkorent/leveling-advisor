local _, ns = ...

-- The passes between zones (Contract P of the 1.3.0 plan): Data/Passes.lua, written by
-- pipeline/passes.py from the walk graph, and the search over them. Pure Lua 5.1, no WoW globals.
--
-- A crossing c is a walk from zone P.from[c] into zone P.to[c]; one stands at P.x[c], P.y[c] on
-- from's map (world yards P.wx[c], P.wy[c] on instance map P.inst[c]) having crossed it. A two-way
-- pass is two crossings. The data's walks[zone] holds triples a, b, yards: the walk inside zone from
-- crossing a (into it) to crossing b (out of it). A crossing's optional 8th field, its flags (3 when
-- absent): 1 a walk from a point may start for it (P.seeds[c]: its start lies where its zone's ground
-- leads), 2 a walk may end through it at a point (P.tails[c]: its landing leads to its far zone's
-- ground). Arathi's plateau by The Hinterlands is reached only by the drop from The Hinterlands, so
-- the crossing back up from it is no start for a walk from Arathi (pipeline/passes.py reach_flags).
--
-- Memory. P holds per crossing its seven fields and where its walks begin in two flat arrays (the
-- next crossing, the yards), and the search's scratch: the yards d, the predecessors and an indexed
-- binary heap, all made at load. A search makes no table: d and the predecessors are reused, and hold
-- until the next search.
local Passes = {}
ns.Passes = Passes

local FORMAT = 1
local huge, floor, type, pairs, setmetatable = math.huge, math.floor, type, pairs, setmetatable

local P = {}
P.__index = P

local function isNumber(v)
  return type(v) == "number" and v == v
end

-- Whether triple (a, b, yards) of walks[zone] fits: a leads into zone, b out of it.
local function fits(p, zone, a, b, yards)
  return isNumber(a) and isNumber(b) and isNumber(yards) and yards >= 0 and a % 1 == 0 and b % 1 == 0
    and a >= 1 and a <= p.n and b >= 1 and b <= p.n and p.to[a] == zone and p.from[b] == zone
end

-- Calls fn(a, b, yards) for each fitting triple of the data's walks.
local function eachWalk(p, walks, fn)
  if type(walks) ~= "table" then return end
  for zone, t in pairs(walks) do
    if type(t) == "table" then
      for k = 1, #t - 2, 3 do
        local a, b, yards = t[k], t[k + 1], t[k + 2]
        if fits(p, zone, a, b, yards) then fn(a, b, yards) end
      end
    end
  end
end

-- data: ns.Data.passes. P, or nil without data, with another format or a broken crossing. A walk
-- that does not fit its zone is left out.
function Passes.load(data)
  if type(data) ~= "table" or data.format ~= FORMAT or type(data.crossings) ~= "table" then return nil end
  local rows = data.crossings
  local n = #rows
  local p = setmetatable({ n = n, from = {}, to = {}, x = {}, y = {}, inst = {}, wx = {}, wy = {}, zones = {},
    seeds = {}, tails = {},
    first = {}, nextC = {}, yards = {}, d = {}, prev = {}, heap = {}, at = {} }, P)
  for c = 1, n do
    local r = rows[c]
    if type(r) ~= "table" then return nil end
    for k = 1, 7 do
      if not isNumber(r[k]) then return nil end
    end
    local flags = r[8]
    if flags == nil then flags = 3 end
    if not (isNumber(flags) and flags >= 0 and flags <= 3 and flags % 1 == 0) then return nil end
    p.from[c], p.to[c], p.x[c], p.y[c], p.inst[c], p.wx[c], p.wy[c] = r[1], r[2], r[3], r[4], r[5], r[6], r[7]
    p.seeds[c], p.tails[c] = flags % 2 == 1, flags >= 2
    p.zones[r[1]], p.zones[r[2]] = true, true
    p.d[c], p.prev[c], p.heap[c], p.at[c] = huge, 0, 0, 0
  end
  -- the walks out of each crossing, flat: first[a] .. first[a + 1] - 1 index nextC and yards
  local first, place = p.first, p.at
  for c = 1, n + 1 do first[c] = 0 end
  eachWalk(p, data.walks, function(a) first[a + 1] = first[a + 1] + 1 end)
  first[1] = 1
  for c = 1, n do
    first[c + 1] = first[c] + first[c + 1]
    place[c] = first[c]
  end
  local nextC, yards = p.nextC, p.yards
  eachWalk(p, data.walks, function(a, b, yd)
    nextC[place[a]], yards[place[a]] = b, yd
    place[a] = place[a] + 1
  end)
  for c = 1, n do place[c] = 0 end
  return p
end

local shipped
-- The shipped data's P (Data/Passes.lua), built on the first call; nil without it.
function Passes.get()
  if shipped == nil then shipped = Passes.load(ns.Data and ns.Data.passes) or false end
  return shipped or nil
end

-- Whether at least one crossing leads into or out of zone.
function P:has(zone)
  return zone ~= nil and self.zones[zone] == true
end

-- The heap: heap[1 .. size] holds crossings, least d first; at[c] is c's place, 0 when not in it.
local function up(heap, at, d, i)
  local c = heap[i]
  local dc = d[c]
  while i > 1 do
    local parent = floor(i / 2)
    local pc = heap[parent]
    if d[pc] <= dc then break end
    heap[i], at[pc] = pc, i
    i = parent
  end
  heap[i], at[c] = c, i
end

local function down(heap, at, d, i, size)
  local c = heap[i]
  local dc = d[c]
  while true do
    local child = 2 * i
    if child > size then break end
    if child < size and d[heap[child + 1]] < d[heap[child]] then child = child + 1 end
    local cc = heap[child]
    if d[cc] >= dc then break end
    heap[i], at[cc] = cc, i
    i = child
  end
  heap[i], at[c] = c, i
end

-- Dijkstra from a point in zone: seed(c) gives the walk from the point to each crossing c out of zone
-- that takes a start (P.seeds; nil: not used). Returns d: d[c] the least yards to stand at crossing c having crossed it,
-- math.huge when not reached. After crossing c the walk goes on to the crossings out of P.to[c].
function P:search(zone, seed)
  local n, d, prev, heap, at = self.n, self.d, self.prev, self.heap, self.at
  local from, seeds, first, nextC, yards = self.from, self.seeds, self.first, self.nextC, self.yards
  for c = 1, n do d[c], prev[c], at[c] = huge, 0, 0 end
  local size = 0
  for c = 1, n do
    if from[c] == zone and seeds[c] then
      local s = seed(c)
      if isNumber(s) and s < d[c] then
        d[c] = s
        size = size + 1
        heap[size] = c
        up(heap, at, d, size)
      end
    end
  end
  while size > 0 do
    local c = heap[1]
    at[c] = 0
    heap[1] = heap[size]
    size = size - 1
    if size > 0 then down(heap, at, d, 1, size) end
    local dc = d[c]
    for k = first[c], first[c + 1] - 1 do
      local b = nextC[k]
      local nd = dc + yards[k]
      if nd < d[b] then
        d[b], prev[b] = nd, c
        if at[b] > 0 then
          up(heap, at, d, at[b])
        else
          size = size + 1
          heap[size] = b
          up(heap, at, d, size)
        end
      end
    end
  end
  return d
end

-- The least d[c] + tail(c) over the reached crossings c into zone that end a walk (P.tails; tail(c):
-- the walk from c to the target; nil: not used), and that c; nil when none.
function P:finish(d, zone, tail)
  local to, tails, best, bestC = self.to, self.tails, huge, nil
  for c = 1, self.n do
    local dc = d[c]
    if dc < huge and to[c] == zone and tails[c] then
      local t = tail(c)
      if isNumber(t) and dc + t < best then best, bestC = dc + t, c end
    end
  end
  if bestC then return best, bestC end
  return nil
end

-- The crossings of the last search's path to c, in walking order, in out[1 .. out.n] (out.n = 0 when
-- the search did not reach c). out is reused.
function P:chain(c, out)
  local prev, k = self.prev, 0
  if isNumber(c) and c >= 1 and c <= self.n and c % 1 == 0 and self.d[c] < huge then
    local at = c
    while at > 0 do
      k = k + 1
      at = prev[at]
    end
    at = c
    for i = k, 1, -1 do
      out[i] = at
      at = prev[at]
    end
  end
  out.n = k
  return out
end
