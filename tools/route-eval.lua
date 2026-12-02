-- Route evaluator (0.9.0): replays zone routes on the shipped data and says what they gain, so
-- one route order can be compared with another on numbers, not by eye. Run from the repo root:
--   luajit tools/route-eval.lua                     the grid on today's engine (order A only)
--   luajit tools/route-eval.lua --b-set K=V ...     order A against order B (B: A's engine with
--                                                   Tuning K = V; dotted keys reach sub-tables,
--                                                   e.g. JOURNEY.WALK_YDS=8)
--   luajit tools/route-eval.lua --a-root DIR ...    A's engine from DIR/LevelingAdvisor (e.g. a
--                                                   git worktree of the old commit); --b-root too
-- Options: --a-set K=V and --b-set K=V (repeatable); --speed N (yd/s, default 7); --action-s N
-- (seconds per action, default 30); --levels FROM-TO/STEP (default 10-58/4); --start-xp F (how
-- far into its level each character starts, 0 to below 1, default 0); --zones a|own
-- (whose recommendation picks the zones: A's for both orders, the default, or each its own);
-- --late-after N (default 3); --max-xp-loss F (default 0.02); --max-time-gain F (default 0.05);
-- --totals (no per-case lines). Exits non-zero on a Lua error or a bad argument.
--
-- The model (RouteEval.simulate). From where the player stands, the route's steps are played
-- in order. Its costs inside a zone are the engine's own cost model (RouteImprove.legSeconds and
-- actionSeconds, the one the route optimizer minimizes; defaults Tuning.JOURNEY.WALK_YDS and
-- Tuning.ROUTE_ACTION_S):
--   * travel: in one zone the straight line (Geo.distance) at `speed`; between zones the
--     engine's own Travel (Dijkstra over the zone links) costed in seconds instead of XP: yards
--     / speed, a link's ride Tuning.JOURNEY.LINK_S (a kind it lacks: its LINK_XP as yards), and
--     the no-way-known fallback CONTINENT_CHANGE_XP as yards;
--   * every action (pickup, objective, turn-in) costs `actionS` seconds;
--   * a turn-in pays XP.estimate(quest, level) at the level reached by then (the estimate
--     already holds XP.factor, the grey-quest scaling); the XP levels the player up through
--     RouteEval.XP_TO_LEVEL (the Classic table), and XP past level 60 counts for nothing.
-- No clock and no randomness: the same input always gives the same numbers (the engine's route
-- is built with no clock, so its improver stops at its move cap).
--
-- The grid (RouteEval.gridCases). Levels 10-58 in steps of 4, an Alliance Human Warrior and a
-- Horde Orc Warrior. Each starts in its capital; the top zone of its recommendation is where it
-- stands (at 50, 50), and the top 2 zones of the recommendation there are routed, each with an
-- empty log and with a part-done log (RouteEval.partLog). Plus the named cases: the owner's
-- Riverglades at 43 (2548 at 50, 50), Alliance and Horde.
--
-- As a library (spec/engine/route_eval_spec.lua; Task 2's tuning):
--   local RE = loadfile("tools/route-eval.lua")("--lib"[, root])
--   RE.ns                  the repo's engine (no data): the simulation's model
--   RE.simulate(db, state, steps, opts) -> { xp, seconds, levelEnd, xpInto, lost, turnins }
--   RE.partLog(ns, db, state, mapID) -> log
--   RE.expiringStep(db, steps, level[, lo, hi]) -> index | nil
--   RE.variant{ name, root, set, route } -> variant (its own engine and data)
--   RE.gridCases(variants, opts), RE.namedCases(opts) -> cases
--   RE.run(db, cases, variants, opts) -> report;  RE.print(report, opts, cases)
-- e.g. two route builders on the grid:
--   local A = RE.variant{ name = "A" }
--   local B = RE.variant{ name = "B", route = function(ns, db, state, mapID) ... return steps end }
--   local db = RE.ns.DB.new(RE.load(RE.ROOT, true).Data)
--   local cases = RE.gridCases({ A, B }, {})
--   RE.print(RE.run(db, cases, { A, B }, {}), {}, cases)
local ADDON = "LevelingAdvisor"
local MODE, LIB_ROOT = ...

local RouteEval = {}

RouteEval.DEFAULTS = {
  speed = 7, actionS = 30, lateAfter = 3, maxXpLoss = 0.02, maxTimeGain = 0.05,
  levels = { 10, 58, 4 }, zones = "a", startXp = 0,
}

-- The XP to go from a level to the next: XP_TO_LEVEL[L] takes level L to L + 1, and 60, one
-- past the table, is the cap. The Classic (patch 1.x) 1-60 table, from warcraft.wiki.gg
-- "Experience to level" (its Vanilla / Classic table), read 2026-11-30. WoW Forever's own table
-- is not checked in game (UnitXPMax at each level would). The data has no such table. Only this
-- tool's simulation uses it; the addon does not.
RouteEval.XP_TO_LEVEL = {
  400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,                           -- 1-10
  8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,                -- 11-20
  25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,               -- 21-30
  50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,               -- 31-40
  95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,      -- 41-50
  153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,             -- 51-59
}

-- The grid's characters: where each starts (its capital) and who it is.
RouteEval.CHARACTERS = {
  { faction = "Alliance", raceMask = 1, classFile = "WARRIOR", classMask = 1, home = { 1453, 50, 50 } },
  { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, home = { 1454, 50, 50 } },
}

-- The owner's case (spec 2026-11-30): level 43 in Riverglades at 50, 50, where the route ran
-- a 40-41 chain first and reached the 37-38 quests at step 6. `mark`: the quest levels whose
-- first step the report gives.
RouteEval.NAMED = {
  { key = "Riverglades 43 Alliance", character = 1, level = 43, at = { 2548, 50, 50 }, mark = { 37, 38 } },
  { key = "Riverglades 43 Horde", character = 2, level = 43, at = { 2548, 50, 50 }, mark = { 37, 38 } },
}

local function rootOf(path)
  return (path or ""):match("^(.*)/tools/[^/]*$") or "."
end

local ROOT = (MODE == "--lib" and LIB_ROOT) or rootOf(arg and arg[0])
RouteEval.ROOT = ROOT

-- The TOC's Data files, and Core/Locale.lua, Core/DB.lua and the Engine files in TOC order.
local function tocFiles(dir)
  local f, err = io.open(dir .. "/" .. ADDON .. ".toc", "r")
  if not f then error(err, 0) end
  local data, engine = {}, {}
  for line in f:lines() do
    local path = line:gsub("\r$", ""):match("^%s*(.-)%s*$"):gsub("\\", "/")
    if path ~= "" and not path:match("^#") then
      if path:match("^Data/") then
        data[#data + 1] = path
      elseif path == "Core/Locale.lua" or path == "Core/DB.lua" or path:match("^Engine/") then
        engine[#engine + 1] = path
      end
    end
  end
  f:close()
  return data, engine
end

-- A fresh ns with the engine of root/LevelingAdvisor (in its TOC order) and, with data, the
-- data of this repo (RouteEval.ROOT), so every engine reads the same data.
function RouteEval.load(root, withData)
  local ns = {}
  local dir = (root or ROOT) .. "/" .. ADDON
  local _, engine = tocFiles(dir)
  if withData then
    local dataDir = ROOT .. "/" .. ADDON
    local data = tocFiles(dataDir)
    for _, f in ipairs(data) do assert(loadfile(dataDir .. "/" .. f))(ADDON, ns) end
  end
  for _, f in ipairs(engine) do assert(loadfile(dir .. "/" .. f))(ADDON, ns) end
  return ns
end

local ns = RouteEval.load(ROOT, false)
RouteEval.ns = ns
-- the engine's cost model: its run speed and its seconds per action
RouteEval.DEFAULTS.speed = ns.Tuning.JOURNEY.WALK_YDS
RouteEval.DEFAULTS.actionS = ns.Tuning.ROUTE_ACTION_S

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- Seconds from point `from` to point `to` ({ mapID, x, y }) at `speed` yd/s. In one zone the
-- straight line; between zones Travel's costs with seconds for XP (see the header). The swap of
-- ns.Tuning is undone before returning, also on an error.
function RouteEval.travelSeconds(db, state, from, to, speed)
  speed = speed or RouteEval.DEFAULTS.speed
  if from[1] == to[1] then
    return ns.RouteImprove.legSeconds(db, from, to, { speed = speed })
  end
  local real = ns.Tuning
  local rate, linkS = real.TRAVEL_XP_PER_YD, real.JOURNEY.LINK_S
  local links = {}
  for kind, xp in pairs(real.LINK_XP) do links[kind] = linkS[kind] or xp / rate / speed end
  for kind, s in pairs(linkS) do links[kind] = s end
  ns.Tuning = setmetatable({
    TRAVEL_XP_PER_YD = 1 / speed, LINK_XP = links,
    CONTINENT_CHANGE_XP = real.CONTINENT_CHANGE_XP / rate / speed,
  }, { __index = real })
  local ok, cost = pcall(function()
    local origin = { faction = state.faction, mapID = from[1], x = from[2], y = from[3] }
    return ns.Travel.costTo(db, ns.Travel.fromPlayer(db, origin), origin, to)
  end)
  ns.Tuning = real
  if not ok then error(cost, 0) end
  return cost
end

-- Plays `steps` (Route.forZone's: { mapID, x, y, actions = { {questID, kind[, index]}, ... } },
-- or actions keyed questID/kind) from the player's position. opts: speed (yd/s), actionS
-- (seconds per action), xpTable (default RouteEval.XP_TO_LEVEL). Returns
--   xp       the XP the turn-ins paid, at the level reached by each (none past the cap);
--   seconds  travel plus actions;
--   levelEnd the level at the end, xpInto the XP into it;
--   lost     the XP the same turn-ins would have paid at the start level, less xp;
--   turnins  how many turn-ins of known quests were played.
function RouteEval.simulate(db, state, steps, opts)
  opts = opts or {}
  local D = RouteEval.DEFAULTS
  local speed = opts.speed or D.speed
  local actionS = ns.RouteImprove.actionSeconds({ actionS = opts.actionS or D.actionS })
  local need = opts.xpTable or RouteEval.XP_TO_LEVEL
  local cap = #need + 1
  local start, recorded = state.level, state.recordedXP
  local level, into = start, state.xp or 0
  local xp, full, seconds, turnins = 0, 0, 0, 0
  local pos = (state.mapID and state.x and state.y) and { state.mapID, state.x, state.y } or nil
  for _, s in ipairs(steps) do
    local to = { s.mapID, s.x, s.y }
    if pos then seconds = seconds + RouteEval.travelSeconds(db, state, pos, to, speed) end
    pos = to
    for _, a in ipairs(s.actions or {}) do
      seconds = seconds + actionS
      local id, kind = a[1] or a.questID, a[2] or a.kind
      local q = kind == "turnin" and db:quest(id) or nil
      if q then
        turnins = turnins + 1
        full = full + (ns.XP.estimate(q, start, recorded) or 0)
        if level < cap then
          local gain = ns.XP.estimate(q, level, recorded) or 0
          xp, into = xp + gain, into + gain
          while level < cap and into >= need[level] do
            into = into - need[level]
            level = level + 1
          end
          if level >= cap then xp, into = xp - into, 0 end
        end
      end
    end
  end
  return { xp = xp, seconds = seconds, levelEnd = level, xpInto = into, lost = full - xp, turnins = turnins }
end

-- The index of the first step with an action on a quest whose level is in lo..hi; without
-- them, on a quest that loses value at the next level (XP.factor(level + 1, L) <
-- XP.factor(level, L): 5 to 9 levels below). nil when there is none.
function RouteEval.expiringStep(db, steps, level, lo, hi)
  local factor = ns.XP.factor
  for i, s in ipairs(steps) do
    for _, a in ipairs(s.actions or {}) do
      local L = db:questLevel(a[1] or a.questID)
      if L then
        local hit
        if lo then hit = L >= lo and L <= hi else hit = factor(level + 1, L) < factor(level, L) end
        if hit then return i end
      end
    end
  end
  return nil
end

-- A part-done log for zone mapID: the zone's quests are the ones the player could pick up there
-- now (eligible candidates the engine recommends, not dungeon quests, giver on mapID), in
-- ascending ID; the 1st, 4th, 7th, ... are picked up (one Eligibility then refuses, e.g. the
-- other of an exclusive pair, is left out). Over the picked quests' objectives (by quest ID,
-- then index) every second one is done, the first included; a quest with every objective
-- done, or none, is complete.
function RouteEval.partLog(engine, db, state, mapID)
  local ids = {}
  for _, c in ipairs(engine.Candidates.build(db, state)) do
    local q = c.quest
    if c.status == "eligible" and engine.Candidates.recommendable(c) and not q.dungeonQuest
        and q.giver and q.giver.mapID == mapID then
      ids[#ids + 1] = q.id
    end
  end
  table.sort(ids)
  local log, picked = {}, {}
  local probe = copy(state)
  probe.log = log
  for i = 1, #ids, 3 do
    local q = db:quest(ids[i])
    if engine.Eligibility.check(db, q, probe) == "eligible" then
      log[q.id] = { complete = false, objectives = {} }
      picked[#picked + 1] = q
    end
  end
  local n = 0
  for _, q in ipairs(picked) do
    local entry, all = log[q.id], true
    for _, o in ipairs(q.objectives or {}) do
      n = n + 1
      if n % 2 == 1 then entry.objectives[o.index] = { finished = true } else all = false end
    end
    entry.complete = all
  end
  return log
end

-- The default route builder: the zone route the addon shows (Engine.compute, then Engine.route
-- with no clock).
function RouteEval.engineRoute(engine, db, state, mapID)
  return engine.Engine.route(db, state, mapID, engine.Engine.compute(db, state))
end

-- Sets ns.Tuning[key] = value; a dotted key ("JOURNEY.WALK_YDS") reaches into sub-tables.
local function setTuning(T, key, value)
  local t, last = T, nil
  for part in key:gmatch("[^%.]+") do
    if last then
      if type(t[last]) ~= "table" then error("Tuning has no table " .. last .. " (in " .. key .. ")", 0) end
      t = t[last]
    end
    last = part
  end
  t[last] = value
end

-- An order to evaluate: spec.name; spec.root (a repo root whose LevelingAdvisor/ engine to use;
-- default this one); spec.set ({ [key] = value }: Tuning changes, dotted keys allowed);
-- spec.route (function(ns, db, state, mapID, case) -> steps; default RouteEval.engineRoute).
-- Each variant has its own engine and its own copy of the data.
function RouteEval.variant(spec)
  spec = spec or {}
  local engine = RouteEval.load(spec.root or ROOT, true)
  local keys = {}
  for k in pairs(spec.set or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do setTuning(engine.Tuning, k, spec.set[k]) end
  local db = engine.DB.new(engine.Data)
  local build = spec.route or RouteEval.engineRoute
  local v = { name = spec.name or "A", ns = engine, db = db, set = spec.set, root = spec.root }
  function v.route(state, mapID, case) return build(engine, db, state, mapID, case) end
  function v.zones(state) return engine.Engine.compute(db, state).zones or {} end
  return v
end

-- A grid character at `level`, standing at `at`, startXp (0-1) of the way into its level.
local function character(c, level, at, startXp)
  local need = RouteEval.XP_TO_LEVEL[level] or 0
  return {
    faction = c.faction, raceMask = c.raceMask, classFile = c.classFile, classMask = c.classMask,
    level = level, xp = math.floor(need * (startXp or 0)), xpMax = need,
    mapID = at[1], x = at[2], y = at[3],
    completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = true, dungeons = true },
  }
end

-- One variant's grid: { key, label, state, mapID } per case, in a fixed order.
local function gridOf(v, opts)
  local out = {}
  local lv = opts.levels or RouteEval.DEFAULTS.levels
  local startXp = opts.startXp or RouteEval.DEFAULTS.startXp
  for level = lv[1], lv[2], lv[3] do
    for _, c in ipairs(RouteEval.CHARACTERS) do
      local top = v.zones(character(c, level, c.home, startXp))[1]
      if top then
        local here = character(c, level, { top.mapID, 50, 50 }, startXp)
        local zones = v.zones(here)
        for rank = 1, math.min(2, #zones) do
          local z = zones[rank]
          for _, kind in ipairs({ "empty", "part" }) do
            local s = copy(here)
            s.log = kind == "part" and RouteEval.partLog(v.ns, v.db, here, z.mapID) or {}
            out[#out + 1] = {
              key = string.format("L%02d %s #%d %s", level, c.faction:sub(1, 1), rank, kind),
              label = string.format("%s [%d]", tostring(z.name), z.mapID),
              state = s, mapID = z.mapID, level = level,
            }
          end
        end
      end
    end
  end
  return out
end

-- The grid's cases for these variants: with opts.zones "own" each variant routes the zones of
-- its own recommendation (case.states[i], case.mapIDs[i]), else every variant routes the first
-- one's. A case one variant lacks is dropped.
function RouteEval.gridCases(variants, opts)
  opts = opts or {}
  local cases = gridOf(variants[1], opts)
  if opts.zones ~= "own" or #variants < 2 then return cases end
  local byKey = {}
  for i = 2, #variants do
    byKey[i] = {}
    for _, c in ipairs(gridOf(variants[i], opts)) do byKey[i][c.key] = c end
  end
  local out = {}
  for _, c in ipairs(cases) do
    local states, mapIDs, labels, ok = { c.state }, { c.mapID }, { c.label }, true
    for i = 2, #variants do
      local o = byKey[i][c.key]
      if not o then ok = false; break end
      states[i], mapIDs[i], labels[i] = o.state, o.mapID, o.label
    end
    if ok then
      c.states, c.mapIDs = states, mapIDs
      if labels[2] ~= labels[1] then c.label = labels[1] .. " / " .. labels[2] end
      out[#out + 1] = c
    end
  end
  return out
end

-- The named cases (RouteEval.NAMED), each with its mark; opts.startXp as in the grid.
function RouteEval.namedCases(opts)
  opts = opts or {}
  local out = {}
  for _, n in ipairs(RouteEval.NAMED) do
    out[#out + 1] = {
      key = n.key, label = string.format("[%d] at %s,%s", n.at[1], n.at[2], n.at[3]),
      state = character(RouteEval.CHARACTERS[n.character], n.level, n.at, opts.startXp or RouteEval.DEFAULTS.startXp),
      mapID = n.at[1],
      level = n.level, mark = n.mark,
    }
  end
  return out
end

local function pct(d, base)
  if base == 0 then return d == 0 and 0 or math.huge end
  return d / base
end

local function delta(a, b)
  return {
    xp = b.xp - a.xp, xpPct = pct(b.xp - a.xp, a.xp),
    seconds = b.seconds - a.seconds, secondsPct = pct(b.seconds - a.seconds, a.seconds),
  }
end

-- Plays every case with every variant's route; db is the model's (the simulation reads its
-- quests and map). Report: names; rows { key, label, mark, results[i], delta (B against A) };
-- totals[i] { xp, seconds, lost, cases, expiring, late }; delta (the totals' B against A);
-- violations (the keys of rows where B loses more than opts.maxXpLoss of A's XP or takes more
-- than opts.maxTimeGain more time).
function RouteEval.run(db, cases, variants, opts)
  opts = opts or {}
  local D = RouteEval.DEFAULTS
  local lateAfter = opts.lateAfter or D.lateAfter
  local maxXpLoss, maxTimeGain = opts.maxXpLoss or D.maxXpLoss, opts.maxTimeGain or D.maxTimeGain
  local report = { names = {}, rows = {}, totals = {}, violations = {} }
  for i, v in ipairs(variants) do
    report.names[i] = v.name
    report.totals[i] = { xp = 0, seconds = 0, lost = 0, cases = 0, expiring = 0, late = 0 }
  end
  for _, c in ipairs(cases) do
    local row = { key = c.key, label = c.label, mark = c.mark, results = {} }
    for i, v in ipairs(variants) do
      local state = c.states and c.states[i] or c.state
      local mapID = c.mapIDs and c.mapIDs[i] or c.mapID
      local steps = v.route(copy(state), mapID, c) or {}
      local r = RouteEval.simulate(db, state, steps, opts)
      r.steps, r.mapID = #steps, mapID
      r.expiring = RouteEval.expiringStep(db, steps, state.level)
      if c.mark then r.marked = RouteEval.expiringStep(db, steps, state.level, c.mark[1], c.mark[2]) end
      row.results[i] = r
      local t = report.totals[i]
      t.xp, t.seconds, t.lost, t.cases = t.xp + r.xp, t.seconds + r.seconds, t.lost + r.lost, t.cases + 1
      if r.expiring then
        t.expiring = t.expiring + 1
        if r.expiring > lateAfter then t.late = t.late + 1 end
      end
    end
    if #variants >= 2 then
      row.delta = delta(row.results[1], row.results[2])
      if row.delta.xpPct < -maxXpLoss or row.delta.secondsPct > maxTimeGain then
        report.violations[#report.violations + 1] = c.key
      end
    end
    report.rows[#report.rows + 1] = row
  end
  if #variants >= 2 then report.delta = delta(report.totals[1], report.totals[2]) end
  return report
end

-- Printing ------------------------------------------------------------------------------------

local function hms(s)
  s = math.floor(s + 0.5)
  return string.format("%dh%02dm", math.floor(s / 3600), math.floor(s % 3600 / 60))
end

local function thousands(n)
  local s = string.format("%d", math.floor(n + 0.5))
  local sign, digits = s:match("^(-?)(%d+)$")
  digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return sign .. digits
end

local function perHour(r)
  if r.seconds <= 0 then return "-" end
  return string.format("%.1fk", r.xp / r.seconds * 3.6)
end

local function levelText(start, r, need)
  local into = need[r.levelEnd] and r.xpInto / need[r.levelEnd] or 0
  return string.format("%d->%.2f", start, r.levelEnd + into)
end

local function signed(p)
  if p == math.huge then return "   new" end
  return string.format("%+6.1f%%", p * 100)
end

local function stepText(i) return i and tostring(i) or "-" end

-- Prints a report (RouteEval.run's) with its settings line. opts.totals: no per-case lines.
function RouteEval.print(report, opts, cases)
  opts = opts or {}
  local D = RouteEval.DEFAULTS
  local need = RouteEval.XP_TO_LEVEL
  local two = #report.names >= 2
  local levelOf = {}
  for _, c in ipairs(cases or {}) do levelOf[c.key] = c.state.level end
  if not opts.totals then
    for _, row in ipairs(report.rows) do
      local a = row.results[1]
      local start = levelOf[row.key] or 0
      if two then
        local b = row.results[2]
        print(string.format("%-20s %-30s A %8s %7s %6s exp %-3s | B %8s %7s %6s exp %-3s | dXP %s dT %s",
          row.key, row.label, thousands(a.xp), hms(a.seconds), perHour(a), stepText(a.expiring),
          thousands(b.xp), hms(b.seconds), perHour(b), stepText(b.expiring),
          signed(row.delta.xpPct), signed(row.delta.secondsPct)))
      else
        print(string.format("%-20s %-30s %3d steps %8s xp %7s %6s xp/h  level %-9s lost %7s  expiring at step %s",
          row.key, row.label, a.steps, thousands(a.xp), hms(a.seconds), perHour(a),
          levelText(start, a, need), thousands(a.lost), stepText(a.expiring)))
      end
    end
  end
  local lateAfter = opts.lateAfter or D.lateAfter
  for i, name in ipairs(report.names) do
    local t = report.totals[i]
    print(string.format("total %s: %d cases, %s xp, %s, %s xp/h, %s xp lost to levelling; expiring quests"
      .. " (5-9 levels below) in %d cases, first reached after step %d in %d",
      name, t.cases, thousands(t.xp), hms(t.seconds), perHour(t), thousands(t.lost), t.expiring,
      lateAfter, t.late))
  end
  if two then
    local d = report.delta
    local worstXp, worstT
    for _, row in ipairs(report.rows) do
      if not worstXp or row.delta.xpPct < worstXp.delta.xpPct then worstXp = row end
      if not worstT or row.delta.secondsPct > worstT.delta.secondsPct then worstT = row end
    end
    print(string.format("B against A: xp %s (%s), time %s (%s)", thousands(d.xp), signed(d.xpPct),
      (d.seconds < 0 and "-" or "+") .. hms(math.abs(d.seconds)), signed(d.secondsPct)))
    if worstXp then
      print(string.format("worst case: xp %s (%s), time %s (%s)", signed(worstXp.delta.xpPct), worstXp.key,
        signed(worstT.delta.secondsPct), worstT.key))
    end
    print(string.format("cases over the limits (xp below %s or time above %s): %d%s",
      signed(-(opts.maxXpLoss or D.maxXpLoss)), signed(opts.maxTimeGain or D.maxTimeGain), #report.violations,
      #report.violations > 0 and (": " .. table.concat(report.violations, ", ")) or ""))
  end
end

-- Prints the named cases: per variant the first step that reaches the marked quest levels.
local function printNamed(report)
  for _, row in ipairs(report.rows) do
    local parts = {}
    for i, r in ipairs(row.results) do
      parts[#parts + 1] = string.format("%s: first %d-%d step %s of %d, %s xp, %s", report.names[i],
        row.mark[1], row.mark[2], stepText(r.marked), r.steps, thousands(r.xp), hms(r.seconds))
    end
    print(string.format("%s %s: %s", row.key, row.label, table.concat(parts, "; ")))
  end
end

-- Command line ------------------------------------------------------------------------------

local USAGE = "usage: luajit tools/route-eval.lua [--a-root DIR] [--a-set K=V]... [--b-root DIR] [--b-set K=V]...\n"
  .. "  [--speed N] [--action-s N] [--levels FROM-TO/STEP] [--start-xp F] [--zones a|own] [--late-after N]\n"
  .. "  [--max-xp-loss F] [--max-time-gain F] [--totals]"

local function usageError(msg)
  io.stderr:write("route-eval: " .. msg .. "\n" .. USAGE .. "\n")
  os.exit(2)
end

local function value(s)
  if s == "true" then return true end
  if s == "false" then return false end
  return tonumber(s) or s
end

local function number(name, s)
  local n = tonumber(s)
  if not n or n < 0 then usageError(name .. " must be a non-negative number") end
  return n
end

function RouteEval.parse(argv)
  local o = { a = { name = "A", set = {} }, b = nil }
  local i = 1
  local function nextArg(name)
    i = i + 1
    local v = argv[i]
    if v == nil then usageError(name .. " needs a value") end
    return v
  end
  local function side(which)
    if which == "a" then return o.a end
    o.b = o.b or { name = "B", set = {} }
    return o.b
  end
  while argv[i] ~= nil do
    local a = argv[i]
    local which, what = a:match("^%-%-([ab])%-(%a+)$")
    if which and what == "root" then
      side(which).root = nextArg(a)
    elseif which and what == "set" then
      local k, v = nextArg(a):match("^([%w_%.]+)=(.*)$")
      if not k then usageError(a .. " takes KEY=VALUE") end
      side(which).set[k] = value(v)
    elseif a == "--speed" then
      o.speed = number(a, nextArg(a))
      if o.speed == 0 then usageError("--speed must be above 0") end
    elseif a == "--action-s" then
      o.actionS = number(a, nextArg(a))
    elseif a == "--start-xp" then
      o.startXp = number(a, nextArg(a))
      if o.startXp >= 1 then usageError("--start-xp takes a fraction of the level, 0 to below 1") end
    elseif a == "--late-after" then
      o.lateAfter = number(a, nextArg(a))
    elseif a == "--max-xp-loss" then
      o.maxXpLoss = number(a, nextArg(a))
    elseif a == "--max-time-gain" then
      o.maxTimeGain = number(a, nextArg(a))
    elseif a == "--levels" then
      local from, to, step = nextArg(a):match("^(%d+)%-(%d+)/(%d+)$")
      from, to, step = tonumber(from), tonumber(to), tonumber(step)
      if not from or from < 1 or to > 59 or from > to or step < 1 then usageError("--levels takes FROM-TO/STEP within 1-59") end
      o.levels = { from, to, step }
    elseif a == "--zones" then
      o.zones = nextArg(a)
      if o.zones ~= "a" and o.zones ~= "own" then usageError("--zones takes a or own") end
    elseif a == "--totals" then
      o.totals = true
    else
      usageError("unknown argument " .. a)
    end
    i = i + 1
  end
  return o
end

local function describe(v)
  local parts = {}
  if v.root then parts[#parts + 1] = "engine " .. v.root end
  local keys = {}
  for k in pairs(v.set or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do parts[#parts + 1] = k .. "=" .. tostring(v.set[k]) end
  return v.name .. " (" .. (#parts > 0 and table.concat(parts, ", ") or "today's engine") .. ")"
end

function RouteEval.main(argv)
  local o = RouteEval.parse(argv)
  local variants = { RouteEval.variant(o.a) }
  if o.b then variants[2] = RouteEval.variant(o.b) end
  local model = RouteEval.load(ROOT, true)
  local db = ns.DB.new(model.Data)
  local D = RouteEval.DEFAULTS
  local lv = o.levels or D.levels
  local names = {}
  for i, v in ipairs(variants) do names[i] = describe(o[i == 1 and "a" or "b"]) end
  print(string.format("route-eval: %s; %s yd/s, %s s per action; levels %d-%d step %d, starting %d%% into"
    .. " the level; zones of %s", table.concat(names, " against "), tostring(o.speed or D.speed),
    tostring(o.actionS or D.actionS), lv[1], lv[2], lv[3], math.floor((o.startXp or D.startXp) * 100 + 0.5),
    (o.zones == "own" and #variants > 1) and "each order's own recommendation" or "A's recommendation"))
  local cases = RouteEval.gridCases(variants, o)
  local report = RouteEval.run(db, cases, variants, o)
  RouteEval.print(report, o, cases)
  printNamed(RouteEval.run(db, RouteEval.namedCases(o), variants, o))
end

if MODE == "--lib" then return RouteEval end

local ok, err = xpcall(function() RouteEval.main(arg or {}) end, debug.traceback)
if not ok then
  io.stderr:write("route-eval: " .. tostring(err) .. "\n")
  os.exit(1)
end
