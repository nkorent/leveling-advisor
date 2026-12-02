-- Turn-in route evaluator (0.9.0 Task 2d): plans real Turn-in routes on the shipped data and
-- measures their order against the exact optimum, so an order can be judged on numbers. Run from
-- the repo root:
--   luajit tools/journey-eval.lua                the grid on today's engine
--   luajit tools/journey-eval.lua --root DIR     the orders of DIR/LevelingAdvisor's engine (e.g. a
--                                                git worktree of an older commit), priced by this one
-- Options: --set K=V (repeatable: the ordering engine's Tuning K = V, dotted keys reach sub-tables,
-- e.g. JOURNEY.EXACT_MAX=12); --totals (no per-case lines); --levels FROM-TO/STEP (default
-- 10-58/4); --perf (also the work, under `luajit -joff` the way WoW runs Lua: the unsliced plan's
-- milliseconds and garbage, and the sliced plan's job as the game runs it with a clock: its slices,
-- its longest slice, its milliseconds in all and the garbage of the plan and its job). Exits
-- non-zero on a Lua error or a bad argument.
--
-- The cases (JourneyEval.cases). Levels 10-58 in steps of 4, route-eval's two characters (an
-- Alliance Human Warrior and a Horde Orc Warrior, at home in their capital). For each:
--   * the top zone: the first zone the engine recommends to that character in its capital;
--   * the player stands at a hub of the top zone: the quest givers' and turn-ins' points on its
--     map clustered at Tuning.HUB_RADIUS_YD (Hubs.cluster), one of those with 3 points or more drawn
--     at random;
--   * the log: 3, 5, 8, 10, 12, 16 or 24 finished quests, drawn from the quests a character of
--     that level has done: quest level L-8 to L, required level at most L, the character's faction
--     (or both), race and class, with a turn-in point; spread over their zones (a zone drawn at
--     random among the givers' zones that have quests left, then a quest of it at random);
--   * the Hearthstone: ready with the bind at the capital's innkeeper ("cap"), ready with the bind
--     at the top zone's innkeeper ("inn"; without one of the faction there, the zone's busiest hub,
--     the town), or on cooldown ("cd").
-- 13 levels x 2 characters x 7 logs x 3 stones = 546 cases. Every draw comes from a generator
-- seeded by the case (the engine's Park-Miller, RouteImprove.generator): the same cases on every
-- run. No flight point is
-- known (the data has none: the client gives them) and the speeds are the planner's defaults.
--
-- The measure: an order's seconds in the planner's own cost model (Engine/Journey.lua: the legs'
-- costs C, the Hearthstone's HEARTH_S; a swim counted with its effort, as the order is chosen),
-- read off the plan's steps (which stops, in which order, the stone before which one). The orders:
--   now   today's order (0.7.0: nearest neighbour, 2-opt, one Hearthstone placement): the sliced
--         plan, before its job (an engine without one: its plan);
--   new   Journey.plan's order (unsliced: the order search run to the end; in game the sliced
--         plan's job gives the same order);
--   opt   the exact optimum by brute force where the route orders 8 stops or fewer: every order,
--         with the stone before each stop or not at all; the stone used only when it saves
--         Tuning.JOURNEY.HEARTH_MIN_GAIN_S over the best order without it (the planner's rule).
-- A gap is (order - opt) / opt; faster / slower: by more than 0.01 s, in seconds and (the
-- planner's own measure) with the stone's HEARTH_MIN_GAIN_S counted when it is used.
local ADDON = "LevelingAdvisor"
local MODE, LIB_ROOT = ...

local JourneyEval = {}

local function rootOf(path)
  return (path or ""):match("^(.*)/tools/[^/]*$") or "."
end

local ROOT = (MODE == "--lib" and LIB_ROOT) or rootOf(arg and arg[0])
JourneyEval.ROOT = ROOT

-- route-eval's loader and characters: the data and the engine the same way
local RE = assert(loadfile(ROOT .. "/tools/route-eval.lua"))("--lib", ROOT)

JourneyEval.SIZES = { 3, 5, 8, 10, 12, 16, 24 }
JourneyEval.STONES = { "cap", "inn", "cd" }
JourneyEval.LEVELS = { 10, 58, 4 }
JourneyEval.BRUTE_MAX = 8
JourneyEval.LEVELS_DONE = 8 -- a done quest's level: L - LEVELS_DONE to L

local FACTION = { Alliance = 1, Horde = 2 }

local function pick(rnd, n) return 1 + math.floor(rnd() * n) end

-- The hubs of zone mapID: its quest givers' and turn-ins' points on its map, clustered.
local function hubsOf(engine, db, mapID)
  local pts = {}
  for _, id in ipairs(db:questIDs()) do
    local q = db:quest(id)
    for _, p in ipairs({ q.giver or false, q.turnIn or false }) do
      if p and p.mapID == mapID and type(p.x) == "number" and type(p.y) == "number" then
        pts[#pts + 1] = { p.mapID, p.x, p.y, id }
      end
    end
  end
  return engine.Hubs.cluster(db, pts, engine.Tuning.HUB_RADIUS_YD)
end

-- The innkeeper of `faction` (or neutral) in zone mapID: { mapID, x, y, name } or nil.
local function innIn(db, mapID, faction)
  local ids = {}
  for id in pairs(db.data.npcs or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local npc = db:npc(id)
    local name, f, at = npc[1], npc[2], npc[4]
    if type(name) == "string" and name:match("^Innkeeper ") and (f == 3 or f == FACTION[faction]) then
      for _, p in ipairs(at or {}) do
        if p[1] == mapID then return { mapID, p[2], p[3], name } end
      end
    end
  end
  return nil
end

-- The quests a character `c` of `level` has done (see the header), by the zone of their giver:
-- zones (ascending mapID) and byZone[mapID] (ascending quest ID).
local function doneQuests(engine, db, c, level)
  local maskAllows = engine.Eligibility.maskAllows
  local byZone, zones = {}, {}
  for _, id in ipairs(db:questIDs()) do
    local q = db:quest(id)
    local t = q.turnIn
    if q.level and q.level >= level - JourneyEval.LEVELS_DONE and q.level <= level
        and (q.requiredLevel or 1) <= level and (q.faction == 3 or q.faction == FACTION[c.faction])
        and maskAllows(q.raceMask, c.raceMask) and maskAllows(q.classMask, c.classMask)
        and t and t.mapID and type(t.x) == "number" and type(t.y) == "number" then
      local z = q.giver and q.giver.mapID or t.mapID
      if not byZone[z] then
        byZone[z] = {}
        zones[#zones + 1] = z
      end
      local list = byZone[z]
      list[#list + 1] = id
    end
  end
  table.sort(zones)
  return zones, byZone
end

-- `size` quests drawn from them, spread over their zones -> log
local function drawLog(rnd, zones, byZone, size)
  local left = {}
  for _, z in ipairs(zones) do
    local copy = {}
    for i, id in ipairs(byZone[z]) do copy[i] = id end
    left[#left + 1] = copy
  end
  local log, n = {}, 0
  while n < size and #left > 0 do
    local zi = pick(rnd, #left)
    local list = left[zi]
    local qi = pick(rnd, #list)
    log[table.remove(list, qi)] = { complete = true }
    n = n + 1
    if #list == 0 then table.remove(left, zi) end
  end
  return log, n
end

local function character(c, level, mapID, x, y)
  return {
    faction = c.faction, raceMask = c.raceMask, classFile = c.classFile, classMask = c.classMask,
    level = level, xp = 0, xpMax = 0, mapID = mapID, x = x, y = y,
    completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = true, dungeons = true },
  }
end

-- The grid (see the header): { key, level, faction, size, stone, state, opts, top, innStandIn }.
function JourneyEval.cases(engine, db, opts)
  opts = opts or {}
  local lv = opts.levels or JourneyEval.LEVELS
  local out = {}
  for level = lv[1], lv[2], lv[3] do
    for ci, c in ipairs(RE.CHARACTERS) do
      local home = character(c, level, c.home[1], c.home[2], c.home[3])
      local top = (engine.Engine.compute(db, home).zones or {})[1]
      if top then
        local hubs = hubsOf(engine, db, top.mapID)
        local town, busy = {}, nil
        for _, h in ipairs(hubs) do
          if #h.members >= 3 then town[#town + 1] = h end
          if not busy or #h.members > #busy.members then busy = h end
        end
        if #town == 0 then town = hubs end
        local generator = engine.RouteImprove.generator
        local rnd = generator(level * 10 + ci)
        local at = town[pick(rnd, #town)]
        local cap = innIn(db, c.home[1], c.faction)
        local inn, standIn = innIn(db, top.mapID, c.faction), false
        if not inn then inn, standIn = { busy.mapID, busy.x, busy.y, "busiest hub" }, true end
        local zones, byZone = doneQuests(engine, db, c, level)
        for _, size in ipairs(JourneyEval.SIZES) do
          local log = drawLog(generator(level * 1000 + ci * 100 + size), zones, byZone, size)
          for _, stone in ipairs(JourneyEval.STONES) do
            local state = character(c, level, at.mapID, at.x, at.y)
            for id, e in pairs(log) do state.log[id] = { complete = e.complete } end
            local bind = (stone == "cap" and cap) or (stone == "inn" and inn) or nil
            out[#out + 1] = {
              key = string.format("L%02d %s q%02d %-3s", level, c.faction:sub(1, 1), size, stone),
              level = level, faction = c.faction, size = size, stone = stone, top = top.mapID,
              state = state, innStandIn = stone == "inn" and standIn or nil,
              hearth = bind and { point = { mapID = bind[1], x = bind[2], y = bind[3] }, name = bind[4] } or nil,
            }
          end
        end
      end
    end
  end
  return out
end

-- Pricing ---------------------------------------------------------------------------------------

-- The order of a plan's steps as stops of g: order[1..k] and the stone's place (nil: not used).
-- -> order, at, k
local function orderOf(g, plan)
  local byPoint = {}
  for j = 1, g.S do
    local s = g.stops[j]
    byPoint[s.mapID .. ":" .. s.x .. ":" .. s.y] = j
  end
  local order, at = {}, nil
  for _, s in ipairs(plan.steps) do
    if s.kind == "hearth" then
      at = #order + 1
    elseif s.kind == "turnin" then
      order[#order + 1] = assert(byPoint[s.mapID .. ":" .. s.x .. ":" .. s.y], "a turn-in that is no stop")
    end
  end
  return order, at, #order
end

-- The seconds of order[1..k] with the stone before order[at] in the cost model.
local function priceOf(g, order, k, at, hearthS)
  local C, S = g.C, g.S
  local total, prev = 0, g.PLAYER
  for i = 1, k do
    local j = order[i]
    if i == at then
      total = total + hearthS
      prev = g.BIND
    end
    total = total + C[(prev - 1) * S + j]
    prev = j
  end
  return total
end

JourneyEval.orderOf, JourneyEval.priceOf = orderOf, priceOf

-- The exact optimum over cand[1..n] by brute force (see the header): -> the optimum's seconds,
-- whether it uses the stone, the best without the stone and the best with it. first (optional):
-- the stop every order starts with; firstStone: the stone used before it.
function JourneyEval.brute(g, cand, n, hearthS, minGain, first, firstStone)
  local C, S, BIND = g.C, g.S, g.BIND
  local used = {}
  local best0, best1 = math.huge, math.huge
  local function go(prev, depth, cost, stone)
    if depth == n then
      if stone then
        if cost < best1 then best1 = cost end
      elseif cost < best0 then
        best0 = cost
      end
      return
    end
    if stone and cost >= best1 then return end
    if not stone and cost >= best0 and cost + hearthS >= best1 then return end
    for m = 1, n do
      local j = cand[m]
      if not used[j] and (depth > 0 or first == nil or j == first) then
        used[j] = true
        if not (depth == 0 and firstStone) then go(j, depth + 1, cost + C[(prev - 1) * S + j], stone) end
        if BIND and not stone and (depth > 0 or first == nil or firstStone) then
          go(j, depth + 1, cost + hearthS + C[(BIND - 1) * S + j], true)
        end
        used[j] = false
      end
    end
  end
  go(g.PLAYER, 0, 0, false)
  if best1 + minGain <= best0 then return best1, true, best0, best1 end
  return best0, false, best0, best1
end

-- Running -----------------------------------------------------------------------------------------

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- One case on `engine` (its orders), priced on `model` (this repo's engine: Journey.graph).
-- -> row { key, n (the stops it orders), now, new, opt (seconds), nowStone, newStone, optStone
-- (whether the stone is used), nowSteps, newSteps } or nil when nothing is planned
function JourneyEval.runCase(engine, model, db, c)
  local J = model.Tuning.JOURNEY
  local o = { hearth = c.hearth }
  local g, cand, n = model.Journey.graph(db, c.state, o)
  if not g then return nil end
  local planOf = engine.Journey.plan
  local now = planOf(db, copy(c.state), copy(o), true)
  local new = planOf(db, copy(c.state), copy(o))
  local row = { key = c.key, n = n, case = c }
  for _, side in ipairs({ { "now", now }, { "new", new } }) do
    local name, plan = side[1], side[2]
    local order, at, k = orderOf(g, plan)
    row[name] = priceOf(g, order, k, at, J.HEARTH_S)
    row[name .. "Stone"] = at ~= nil
    row[name .. "Steps"] = plan.steps
    assert(k == n, "a plan that leaves a stop out")
  end
  if n <= JourneyEval.BRUTE_MAX then
    row.opt, row.optStone = JourneyEval.brute(g, cand, n, J.HEARTH_S, J.HEARTH_MIN_GAIN_S)
  end
  return row
end

-- The grid's rows and totals. report = { rows, totals }: totals.<order> = { seconds, gapSum,
-- gapMax, gapCases, optSeconds, faster, same, slower, slowerRule } (faster/same/slower against now,
-- by more than 0.01 s; slowerRule: slower with the stone's gain counted).
function JourneyEval.run(engine, model, db, cases)
  local report = { rows = {}, totals = {} }
  local gain = model.Tuning.JOURNEY.HEARTH_MIN_GAIN_S
  for _, name in ipairs({ "now", "new" }) do
    report.totals[name] = { seconds = 0, gapSum = 0, gapMax = 0, gapCases = 0, faster = 0, same = 0, slower = 0,
      slowerRule = 0, optSeconds = 0 }
  end
  local skipped = 0
  for _, c in ipairs(cases) do
    local row = JourneyEval.runCase(engine, model, db, c)
    if row then
      report.rows[#report.rows + 1] = row
      for name, t in pairs(report.totals) do
        local v = row[name]
        t.seconds = t.seconds + v
        if v < row.now - 0.01 then t.faster = t.faster + 1
        elseif v > row.now + 0.01 then t.slower = t.slower + 1
        else t.same = t.same + 1 end
        if v + (row[name .. "Stone"] and gain or 0) > row.now + (row.nowStone and gain or 0) + 0.01 then
          t.slowerRule = t.slowerRule + 1
        end
        if row.opt then
          local gap = (v - row.opt) / row.opt
          t.gapSum, t.gapCases, t.optSeconds = t.gapSum + gap, t.gapCases + 1, t.optSeconds + row.opt
          if gap > t.gapMax then t.gapMax = gap end
        end
      end
    else
      skipped = skipped + 1
    end
  end
  report.skipped = skipped
  return report
end

local function pct(x) return string.format("%6.2f%%", x * 100) end

local function mmss(s)
  s = math.floor(s + 0.5)
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function hm(s)
  s = math.floor(s + 0.5)
  return string.format("%dh%02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

function JourneyEval.print(report, o)
  o = o or {}
  if not o.totals then
    for _, r in ipairs(report.rows) do
      local opt = r.opt and string.format("opt %7s%s", mmss(r.opt), r.optStone and "H" or " ") or string.rep(" ", 12)
      local gap = r.opt and string.format("gap now %s new %s", pct((r.now - r.opt) / r.opt),
        pct((r.new - r.opt) / r.opt)) or ""
      print(string.format("%-16s %2d stops  now %7s%s new %7s%s  %s  %s", r.key, r.n,
        mmss(r.now), r.nowStone and "H" or " ", mmss(r.new), r.newStone and "H" or " ", opt, gap))
    end
  end
  local brute = report.totals.now.gapCases
  print(string.format("cases: %d (%d with nothing to plan left out); brute force on %d (8 stops or fewer)",
    #report.rows, report.skipped, brute))
  for _, name in ipairs({ "now", "new" }) do
    local t = report.totals[name]
    print(string.format("%-4s total %s (%.0f s); gap to opt (%d cases, opt total %.0f s): mean %s max %s;"
      .. " against now: %d faster, %d same, %d slower (%d with the stone's gain counted)", name, hm(t.seconds),
      t.seconds, t.gapCases, t.optSeconds, pct(t.gapCases > 0 and t.gapSum / t.gapCases or 0), pct(t.gapMax),
      t.faster, t.same, t.slower, t.slowerRule))
  end
end

-- Perf (--perf): each case's plan and order job, timed with os.clock (CPU ms) -----------------------

function JourneyEval.perf(engine, db, cases)
  local clock = function() return os.clock() * 1000 end
  local byN = {}
  local function measure(fn)
    collectgarbage()
    collectgarbage("stop")
    local m0, t0 = collectgarbage("count"), clock()
    local a, b = fn()
    local t1, m1 = clock(), collectgarbage("count")
    collectgarbage("restart")
    return t1 - t0, m1 - m0, a, b
  end
  for _, c in ipairs(cases) do
    local ms, kb, plan = measure(function() return engine.Journey.plan(db, copy(c.state), { hearth = c.hearth }) end)
    if plan then
      -- the game's way: the sliced plan, then its job one slice at a time with a clock
      local slices, longest, jobMs = 0, 0, 0
      local _, gameKb = measure(function()
        local sliced = engine.Journey.plan(db, copy(c.state), { hearth = c.hearth, clock = clock }, true)
        local job = sliced.job
        while job do
          local s0 = clock()
          local done = job.run()
          local took = clock() - s0
          slices, jobMs = slices + 1, jobMs + took
          if took > longest then longest = took end
          if done then break end
        end
      end)
      local n = 0
      for _, s in ipairs(plan.steps) do if s.kind == "turnin" then n = n + 1 end end
      local b = byN[n] or { cases = 0, ms = 0, msMax = 0, kb = 0, kbMax = 0, slices = 0, longest = 0, jobMs = 0,
        jobMax = 0, gameKbMax = 0 }
      byN[n] = b
      b.cases, b.ms, b.kb, b.jobMs = b.cases + 1, b.ms + ms, b.kb + kb, b.jobMs + jobMs
      b.msMax, b.kbMax, b.jobMax = math.max(b.msMax, ms), math.max(b.kbMax, kb), math.max(b.jobMax, jobMs)
      b.slices, b.longest, b.gameKbMax = math.max(b.slices, slices), math.max(b.longest, longest),
        math.max(b.gameKbMax, gameKb)
    end
  end
  print("perf (CPU ms, os.clock; KB from collectgarbage with the collector stopped):")
  print(" stops cases | unsliced plan: mean ms  max ms  mean KB  max KB | sliced job: max slices"
    .. "  longest slice ms  mean ms  max ms | plan + job max KB")
  local ns = {}
  for n in pairs(byN) do ns[#ns + 1] = n end
  table.sort(ns)
  for _, n in ipairs(ns) do
    local b = byN[n]
    print(string.format(" %5d %5d | %22.2f %7.2f %8.0f %7.0f | %22d %17.2f %8.2f %7.2f | %17.0f", n, b.cases,
      b.ms / b.cases, b.msMax, b.kb / b.cases, b.kbMax, b.slices, b.longest, b.jobMs / b.cases, b.jobMax,
      b.gameKbMax))
  end
end

-- Command line ------------------------------------------------------------------------------

local USAGE = "usage: luajit tools/journey-eval.lua [--root DIR] [--set K=V]... [--levels FROM-TO/STEP]"
  .. " [--totals] [--perf]"

local function usageError(msg)
  io.stderr:write("journey-eval: " .. msg .. "\n" .. USAGE .. "\n")
  os.exit(2)
end

-- Sets T[key] = value; a dotted key ("JOURNEY.EXACT_MAX") reaches into sub-tables.
local function setTuning(T, key, value)
  local t, last = T, nil
  for part in key:gmatch("[^%.]+") do
    if last then
      if type(t[last]) ~= "table" then usageError("Tuning has no table " .. last .. " (in " .. key .. ")") end
      t = t[last]
    end
    last = part
  end
  if t[last] == nil then usageError("Tuning has no " .. key) end
  t[last] = tonumber(value) or value
end

function JourneyEval.parse(argv)
  local o, i = { set = {} }, 1
  while argv[i] ~= nil do
    local a = argv[i]
    if a == "--root" then
      i = i + 1
      o.root = argv[i] or usageError("--root needs a value")
    elseif a == "--set" then
      i = i + 1
      local k, v = (argv[i] or ""):match("^([%w_%.]+)=(.+)$")
      if not k then usageError("--set takes KEY=VALUE") end
      o.set[#o.set + 1] = { k, v }
    elseif a == "--levels" then
      i = i + 1
      local from, to, step = (argv[i] or ""):match("^(%d+)%-(%d+)/(%d+)$")
      from, to, step = tonumber(from), tonumber(to), tonumber(step)
      if not from or from < 1 or to > 59 or from > to or step < 1 then
        usageError("--levels takes FROM-TO/STEP within 1-59")
      end
      o.levels = { from, to, step }
    elseif a == "--totals" then
      o.totals = true
    elseif a == "--perf" then
      o.perf = true
    else
      usageError("unknown argument " .. a)
    end
    i = i + 1
  end
  return o
end

function JourneyEval.main(argv)
  local o = JourneyEval.parse(argv)
  local model = RE.load(ROOT, true)
  local engine = (o.root or #o.set > 0) and RE.load(o.root or ROOT, true) or model
  local sets = {}
  for _, kv in ipairs(o.set) do
    setTuning(engine.Tuning, kv[1], kv[2])
    sets[#sets + 1] = kv[1] .. "=" .. kv[2]
  end
  local db = model.DB.new(model.Data)
  local cases = JourneyEval.cases(model, db, o)
  local J = model.Tuning.JOURNEY
  print(string.format("journey-eval: orders of %s%s; %d cases; stone %d s, used when it saves %d s or more",
    o.root and ("engine " .. o.root) or "today's engine", #sets > 0 and (" with " .. table.concat(sets, ", ")) or "",
    #cases, J.HEARTH_S, J.HEARTH_MIN_GAIN_S))
  local report = JourneyEval.run(engine, model, db, cases)
  JourneyEval.print(report, o)
  if o.perf then JourneyEval.perf(engine, db, cases) end
end

if MODE == "--lib" then return JourneyEval end

local ok, err = xpcall(function() JourneyEval.main(arg or {}) end, debug.traceback)
if not ok then
  io.stderr:write("journey-eval: " .. tostring(err) .. "\n")
  os.exit(1)
end
