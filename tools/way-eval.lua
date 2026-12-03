-- Way evaluator (0.10.0): the walk data and the way's search measured as WoW runs Lua, interpreted.
-- Run from the repo root:
--   luajit -joff tools/way-eval.lua      LuaJIT's interpreter (the JIT off, as WoW has none)
--   lua5.5 tools/way-eval.lua            PUC Lua (WoW's is 5.1; 5.5 is the nearest one installed)
-- It loads Engine/Tuning.lua, RouteImprove.lua, WalkGraph.lua and WalkRoute.lua and the three
-- Data/Walk*.lua files as the client does (chunk("LevelingAdvisor", ns)), then prints:
--   * memory: collectgarbage("count") after a full collect, before and after loading the data;
--   * the decode: every tile of each map indexed once (WalkGraph's tile index; at most 24 kept),
--     its average and worst time;
--   * 20 fixed ways (WAYS: the pipeline's golden checks, the specs' Darkshore road and Crossroads
--     detour, and seeded ways on each map): found or the reason, the straight distance D, the way's
--     length and its ratio to D, its points, the nodes reached and expanded, and the search run as
--     in game: sliced at Tuning.WAY.SLICE_MS by os.clock, its slices, longest slice and total time;
--     each way starts cold (a fresh graph, no tile indexed), so the times include the decode;
--   * the largest heap in use between two slices of those searches (a full collect after each
--     slice: the data, the engine, one graph's tiles and the search's arrays);
--   * memory after the 20 ways searched again on one graph (its 24 tiles indexed, the search arrays
--     as WalkRoute keeps them), and once both are let go.
-- The player is level 20 unless a way says otherwise; the ends join the graph as Core/Way.lua joins
-- them away from caves and buildings (the target the ground layer, the player the nearest nodes of
-- each layer). Exits non-zero on a Lua error.
local ADDON = "LevelingAdvisor"
local ROOT = (arg and arg[0] or ""):match("^(.*)/tools/[^/]*$") or "."
local ENGINE = { "Engine/Tuning.lua", "Engine/RouteImprove.lua", "Engine/WalkGraph.lua", "Engine/WalkRoute.lua" }
local DATA = { "Data/Walk0.lua", "Data/Walk1.lua", "Data/Walk2991.lua" }

local function kb()
  collectgarbage("collect")
  collectgarbage("collect")
  return collectgarbage("count")
end

local function run(ns, rel)
  assert(loadfile(ROOT .. "/" .. ADDON .. "/" .. rel))(ADDON, ns)
end

local ms = function() return os.clock() * 1000 end

-- name, map, from (x, y), to (x, y), faction (1 Alliance, 2 Horde), level
local WAYS = {
  { "Goldshire to Sentinel Hill (Elwynn-Westfall bridge)", 0, -9460.0, 60.0, -10628.9, 1036.7, 1 },
  { "Goldshire to Lakeshire (Lakeshire bridge)", 0, -9460.0, 60.0, -9429.1, -2231.4, 1 },
  { "Stormwind's flight master to Goldshire", 0, -8832.8, 478.6, -9460.0, 60.0, 1 },
  { "Goldshire to Stormwind's flight master", 0, -9460.0, 60.0, -8832.8, 478.6, 1 },
  { "Menethil Harbor to its dock", 0, -3792.3, -783.3, -3896.0, -593.0, 1 },
  { "Menethil Harbor to its other dock", 0, -3792.3, -783.3, -3721.0, -577.0, 1 },
  { "The Crossroads to Ratchet", 1, -441.8, -2596.1, -894.6, -3773.0, 2 },
  { "The Crossroads to Camp Taurajo", 1, -441.8, -2596.1, -2380.7, -1882.7, 2 },
  { "Orgrimmar's flight master to the Crossroads", 1, 1677.6, -4315.7, -441.8, -2596.1, 2 },
  { "Auberdine to Astranaar", 1, 6341.4, 557.7, 2827.3, -289.2, 1 },
  { "Darkshore, along the road (spec)", 1, 6152, -740, 5640, -612, 1, 15 },
  { "Past the Crossroads, Horde: through the town (spec)", 1, 0, -2650, -900, -2610, 2, 15 },
  { "Past the Crossroads, Alliance: round the town (spec)", 1, 0, -2650, -900, -2610, 1, 15 },
}
-- seeded ways: a node on the map and one 1,000 to 4,500 yd from it, on every map
local SEEDED = { { 0, 3 }, { 1, 3 }, { 2991, 1 } }

-- Park-Miller: exact in doubles and in integers, so every interpreter draws the same ways
local function lcg(seed)
  return function()
    seed = seed * 16807 % 2147483647
    return seed / 2147483647
  end
end

-- The world places of map's nodes: a node of each indexed tile, for the seeded ways.
local function nodesOf(ns, map)
  local G = ns.WalkGraph.new(ns.Data.walk)
  local keys = {}
  for key in pairs(ns.Data.walk[map]) do keys[#keys + 1] = key end
  table.sort(keys)
  local out, near = {}, {}
  local TILE = 1600 / 3
  for _, key in ipairs(keys) do
    local tx, ty = math.floor(key / 128) - 64, key % 128 - 64
    local n = G:nodesNear(map, (tx + 0.5) * TILE, (ty + 0.5) * TILE, 270, near)
    if n > 0 then
      local x, y = G:node(near[1])
      out[#out + 1] = { x, y }
    end
  end
  return out
end

local function addSeeded(ns)
  local rnd = lcg(20261203)
  for _, s in ipairs(SEEDED) do
    local map, count = s[1], s[2]
    local pts = nodesOf(ns, map)
    local made, tries = 0, 0
    while made < count and tries < 10000 do
      tries = tries + 1
      local a, b = pts[1 + math.floor(rnd() * #pts)], pts[1 + math.floor(rnd() * #pts)]
      local D = math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
      if D >= 1000 and D <= 4500 then
        made = made + 1
        WAYS[#WAYS + 1] = { string.format("seeded way %d on map %d", made, map), map, a[1], a[2], b[1], b[2],
          1 + math.floor(rnd() * 2) }
      end
    end
  end
end

local function main()
  local ns = {}
  local base = kb()
  for _, f in ipairs(ENGINE) do run(ns, f) end
  local engine = kb()
  for _, f in ipairs(DATA) do run(ns, f) end
  local loaded = kb()
  print(string.format("interpreter: %s%s", _VERSION, jit and (" (" .. jit.version .. ", JIT " .. (jit.status() and "on" or "off") .. ")") or ""))
  print(string.format("memory: %.0f KB before, engine files +%.0f KB, walk data +%.0f KB (%.2f MB)", base,
    engine - base, loaded - engine, (loaded - engine) / 1024))

  -- the decode: every tile indexed once
  local WG = ns.WalkGraph
  local all, worst, worstAt, tiles = 0, 0, nil, 0
  local maps = {}
  for map in pairs(ns.Data.walk) do maps[#maps + 1] = map end
  table.sort(maps)
  for _, map in ipairs(maps) do
    local g = WG.new(ns.Data.walk)
    local slot = g.mapSlot[map]
    local keys = {}
    for key in pairs(ns.Data.walk[map]) do keys[#keys + 1] = key end
    table.sort(keys)
    local sum = 0
    for _, key in ipairs(keys) do
      local t0 = ms()
      g:tile(slot * 16384 + key)
      local t = ms() - t0
      sum = sum + t
      if t > worst then worst, worstAt = t, map .. "/" .. key end
    end
    all, tiles = all + sum, tiles + #keys
    print(string.format("decode map %d: %d tiles, %.3f ms a tile on average", map, #keys, sum / #keys))
  end
  print(string.format("decode: %d tiles, %.3f ms on average, worst %.3f ms (tile %s)", tiles, all / tiles, worst, worstAt))

  -- the ways
  addSeeded(ns)
  local W, R = ns.Tuning.WAY, ns.WalkRoute
  local out = { n = 0, x = {}, y = {} }
  local peak, worstSlice, total, found = 0, 0, 0, 0
  print(string.format("ways (sliced at %d ms; NODE_BUDGET %d):", W.SLICE_MS, W.NODE_BUDGET))
  for i, way in ipairs(WAYS) do
    local name, map, fx, fy, tx, ty, faction, level = (unpack or table.unpack)(way)
    local D = math.sqrt((tx - fx) ^ 2 + (ty - fy) ^ 2)
    -- cold: a fresh graph, no tile indexed (the first way after login or a long move)
    local g = WG.new(ns.Data.walk)
    local job = R.job(g, map, fx, fy, tx, ty, { out = out, faction = faction, level = level or 20, clock = ms, fromLayer = false, toLayer = 0 }, true)
    while not job.run() do
      local c = kb()
      if c > peak then peak = c end
    end
    local s = job.stats
    local length = 0
    for k = 2, out.n do length = length + math.sqrt((out.x[k] - out.x[k - 1]) ^ 2 + (out.y[k] - out.y[k - 1]) ^ 2) end
    if job.found then found = found + 1 end
    total = total + (s.usedMs or 0)
    if (s.longestSliceMs or 0) > worstSlice then worstSlice = s.longestSliceMs end
    print(string.format("  %2d %-52s %s D %4.0f yd, way %4.0f yd (%.2f), %3d points, %5d reached, %5d expanded%s,"
      .. " %2d slices, longest %.1f ms, %.1f ms in all", i, name, job.found and "found " or ("none (" .. tostring(job.reason) .. ")"),
      D, length, length / D, out.n, s.touched or 0, s.expanded or 0, s.retried and " (retried)" or "", s.slices or 0,
      s.longestSliceMs or 0, s.usedMs or 0))
  end
  print(string.format("ways: %d of %d found, %.1f ms in all, longest slice %.1f ms", found, #WAYS, total, worstSlice))
  print(string.format("largest heap in use between slices: %.0f KB (%.2f MB)", peak, peak / 1024))
  -- warm: the same graph for every way, its tile cache kept, as in game
  local shared = WG.new(ns.Data.walk)
  for _, way in ipairs(WAYS) do
    local _, map, fx, fy, tx, ty, faction, level = (unpack or table.unpack)(way)
    local job = R.job(shared, map, fx, fy, tx, ty, { faction = faction, level = level or 20, clock = ms, fromLayer = false, toLayer = 0 }, true)
    while not job.run() do end
  end
  local after = kb()
  print(string.format("memory after %d ways: %.0f KB (%.2f MB), %.0f KB over the data and the engine",
    #WAYS, after, after / 1024, after - loaded))
  R.release()
  shared = nil
  local released = kb()
  print(string.format("memory with the search arrays and the tile cache let go: %.0f KB (%.2f MB)", released, released / 1024))
end

local ok, err = pcall(main)
if not ok then
  io.stderr:write("way-eval: " .. tostring(err) .. "\n")
  os.exit(1)
end
