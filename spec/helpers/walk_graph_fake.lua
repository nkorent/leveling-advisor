-- A stand-in for Engine/WalkGraph.lua (Contract G of the 0.10.0 plan) for the specs of the code
-- that searches it: the specs' small hand-made graphs (the shipped Graph reads only encoded tiles),
-- nothing encoded or decoded.
--   fake(t) -> g, with t = { [mapID] = { nodes = { {x, y, layer, faction, level, open}, ... },
--     edges = { {a, b, factor, bends = { {x, y}, ... }, yards = n}, ... } } }.
--   Nodes are by index per map; a node's id is its index plus the count of the maps before it
--   (maps in mapID order), so one map's ids are its indexes. An edge goes from node a to node b
--   only (directed); factor defaults to 1, yards to the length through its bends.
--   open (a sixth node value, not in Contract G's five) is the walk graph's "open" flag that
--   smoothing reads: the node's block and its 8 neighbours are walkable on its layer.
--   g:nodesNear(mapID, x, y, radius, out) -> n   ids within radius, nearest first (ties by id)
--   g:node(id) -> x, y, layer, faction, level, open
--   g:edges(id) -> iterator of toID, yards, factor, bendFirst, bendCount
--   g:bend(i) -> x, y
--   g.calls[name] counts the calls of each method. Any call made while an edges iterator is still
--   running (not yet run out) is an error: a real tile decoded then could reuse the arrays the
--   iterator reads.
local G = {}
G.__index = G

local function count(g, name)
  if g.live then error("WalkGraph fake: " .. name .. " called inside an edges loop", 2) end
  g.calls[name] = (g.calls[name] or 0) + 1
end

function G:nodesNear(mapID, x, y, radius, out)
  count(self, "nodesNear")
  local list, d = self.byMap[mapID], {}
  if not list then return 0 end
  local n = 0
  for _, id in ipairs(list) do
    local dx, dy = self.X[id] - x, self.Y[id] - y
    local dd = dx * dx + dy * dy
    if dd <= radius * radius then n = n + 1; out[n] = id; d[id] = dd end
  end
  local sorted = {}
  for i = 1, n do sorted[i] = out[i] end
  table.sort(sorted, function(a, b) if d[a] ~= d[b] then return d[a] < d[b] end return a < b end)
  for i = 1, n do out[i] = sorted[i] end
  return n
end

function G:node(id)
  count(self, "node")
  local X = self.X[id]
  if X == nil then return nil end
  return X, self.Y[id], self.L[id], self.F[id], self.V[id], self.O[id]
end

function G:edges(id)
  count(self, "edges")
  local list, E, i = self.out[id], self.E, 0
  self.live = true
  return function()
    i = i + 1
    local e = list and list[i]
    if not e then self.live = false; return nil end
    return E.to[e], E.yd[e], E.fac[e], E.bf[e], E.bc[e]
  end
end

function G:bend(i)
  count(self, "bend")
  return self.BX[i], self.BY[i]
end

return function(t)
  local g = setmetatable({
    X = {}, Y = {}, L = {}, F = {}, V = {}, O = {}, byMap = {}, out = {}, calls = {},
    E = { to = {}, yd = {}, fac = {}, bf = {}, bc = {} }, BX = {}, BY = {},
  }, G)
  local maps = {}
  for mapID in pairs(t) do maps[#maps + 1] = mapID end
  table.sort(maps)
  local base, ne, nb = 0, 0, 0
  for _, mapID in ipairs(maps) do
    local m, list = t[mapID], {}
    g.byMap[mapID] = list
    for i, nd in ipairs(m.nodes or {}) do
      local id = base + i
      list[#list + 1] = id
      g.X[id], g.Y[id], g.L[id], g.F[id], g.V[id] = nd[1], nd[2], nd[3] or 0, nd[4] or 0, nd[5] or 0
      g.O[id] = nd[6] and true or false
    end
    for _, e in ipairs(m.edges or {}) do
      local a, b = base + e[1], base + e[2]
      local px, py, yd = g.X[a], g.Y[a], 0
      local first = nb + 1
      for _, p in ipairs(e.bends or {}) do
        nb = nb + 1
        g.BX[nb], g.BY[nb] = p[1], p[2]
        yd = yd + math.sqrt((p[1] - px) ^ 2 + (p[2] - py) ^ 2)
        px, py = p[1], p[2]
      end
      yd = yd + math.sqrt((g.X[b] - px) ^ 2 + (g.Y[b] - py) ^ 2)
      ne = ne + 1
      g.E.to[ne], g.E.yd[ne], g.E.fac[ne] = b, e.yards or yd, e[3] or 1
      g.E.bf[ne], g.E.bc[ne] = first, nb - first + 1
      g.out[a] = g.out[a] or {}
      table.insert(g.out[a], ne)
    end
    base = base + #(m.nodes or {})
  end
  return g
end
