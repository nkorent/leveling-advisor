-- A stand-in for Engine/Passes.lua (Contract P of the 1.3.0 plan) for the specs of the code that
-- uses the passes: a plain Dijkstra over a small data table in Data/Passes.lua's format, nothing
-- indexed.
--   fake(data) -> P, data = { crossings = { { from, to, x, y, inst, wx, wy }, ... },
--     walks = { [zone] = { a, b, yards, ... } } }.
--   P.n, P.from[c], P.to[c], P.x[c], P.y[c], P.inst[c], P.wx[c], P.wy[c]
--   P:has(zone), P:search(zone, seed) -> d, P:finish(d, zone, tail) -> yards, c | nil,
--   P:chain(c, out) -> out, as Contract P says.
--   P.seeds: the last search's seed(c) answers, by c (false for nil). P.calls[name] counts calls.
local huge = math.huge

return function(data)
  local P = { n = #data.crossings, from = {}, to = {}, x = {}, y = {}, inst = {}, wx = {}, wy = {},
    seeds = {}, calls = {} }
  local into, outOf, walk = {}, {}, {}
  for c, t in ipairs(data.crossings) do
    P.from[c], P.to[c], P.x[c], P.y[c], P.inst[c], P.wx[c], P.wy[c] = t[1], t[2], t[3], t[4], t[5], t[6], t[7]
    outOf[t[1]] = outOf[t[1]] or {}
    table.insert(outOf[t[1]], c)
    into[t[2]] = into[t[2]] or {}
    table.insert(into[t[2]], c)
  end
  for _, list in pairs(data.walks or {}) do
    for i = 1, #list, 3 do
      local a, b, yd = list[i], list[i + 1], list[i + 2]
      walk[a] = walk[a] or {}
      walk[a][b] = yd
    end
  end
  local d, prev = {}, {}

  local function count(name) P.calls[name] = (P.calls[name] or 0) + 1 end

  function P:has(zone)
    count("has")
    return into[zone] ~= nil or outOf[zone] ~= nil
  end

  function P:search(zone, seed)
    count("search")
    self.seeds = {}
    for c = 1, self.n do d[c], prev[c] = huge, 0 end
    for _, c in ipairs(outOf[zone] or {}) do
      local s = seed(c)
      self.seeds[c] = s or false
      if s then d[c] = s end
    end
    local done = {}
    while true do
      local u, best = nil, huge
      for c = 1, self.n do
        if not done[c] and d[c] < best then u, best = c, d[c] end
      end
      if not u then break end
      done[u] = true
      for b, yd in pairs(walk[u] or {}) do
        if self.from[b] == self.to[u] and best + yd < d[b] then d[b], prev[b] = best + yd, u end
      end
    end
    return d
  end

  function P:finish(dd, zone, tail)
    count("finish")
    local best, bc = huge, nil
    for _, c in ipairs(into[zone] or {}) do
      if dd[c] < huge then
        local v = dd[c] + tail(c)
        if v < best then best, bc = v, c end
      end
    end
    if not bc then return huge, nil end
    return best, bc
  end

  function P:chain(c, out)
    count("chain")
    local m = 0
    while c ~= 0 do
      m = m + 1
      out[m] = c
      c = prev[c]
    end
    for i = 1, math.floor(m / 2) do out[i], out[m + 1 - i] = out[m + 1 - i], out[i] end
    out.n = m
    return out
  end

  return P
end
