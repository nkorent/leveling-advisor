-- The zone route improver's budget on the shipped data (0.6.1 Task 6, followups #29 #31).
-- Before, on a dense zone the 2-opt scan spent the budget on its first rows: most of the moves
-- it evaluated reverse a pickup and its turn-in (or another pair the quest order fixes), which
-- can never be applied, so Or-opt hardly ever ran within the in-game time budget. The
-- improver now skips those moves without evaluating them: a 2-opt pass is short, and the 2-opt
-- and Or-opt passes alternate within the budget. It makes the same moves as before, sooner.
-- The improver as it was at 3e521f7 is the oracle (spec/fixtures/route_improve_3e521f7.lua):
-- with the same deterministic budget no zone's route may get longer. Deterministic budgets
-- only: no clock (the evaluated-move cap) and fake clocks that advance a fixed step per read.
-- Skipped when the generated data is absent.
-- The 0.6.1 ruling-10 acceptance test: delete this spec together with the oracle fixture when
-- the improver's search (its moves or their order) is redesigned on purpose.
local H = require("spec.helpers.engine")

local DATA = { "Meta", "Zones", "NPCs", "Dungeons", "Quests" }

local function exists(p)
  local f = io.open(p, "r")
  if f then f:close() end
  return f ~= nil
end

local function haveData()
  for _, f in ipairs(DATA) do
    if not exists("LevelingAdvisor/Data/" .. f .. ".lua") then return false end
  end
  return true
end

local function fakeClock(step)
  local t = 0
  return function() t = t + step; return t end
end

-- name, clock factory (nil: no clock). 0.5 ms per read is about the in-game budget (3 ms buys
-- 1200-1400 evaluated moves); 0.2 ms per read about 3000.
local MODES = {
  { "no clock", nil },
  { "fake clock 0.5 ms per read", function() return fakeClock(0.5) end },
  { "fake clock 0.2 ms per read", function() return fakeClock(0.2) end },
}

;(haveData() and describe or pending)("RouteImprove budget on the shipped data (0.6.1 Task 6)", function()
  local ns, db, T, NEW, OLD, states

  local function character(faction, raceMask, classFile, classMask, level, mapID, x, y)
    return {
      faction = faction, raceMask = raceMask, classFile = classFile, classMask = classMask,
      level = level, xp = 0, xpMax = 7300, mapID = mapID, x = x, y = y,
      completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
  end

  -- Mid progress: every quest up to level `upTo` this character could take is done (to a
  -- fixed point, so chains resolve), except IDs divisible by 4; then the first 6 quests eligible
  -- now near its level go in the log, every second one complete.
  local function progressed(s, upTo)
    local ids = db:questIDs()
    table.sort(ids)
    local changed = true
    while changed do
      changed = false
      for _, id in ipairs(ids) do
        local q = db:quest(id)
        if q and q.level and q.level <= upTo and id % 4 ~= 0 and not s.completed[id] then
          local tmp = {}
          for k, v in pairs(s) do tmp[k] = v end
          tmp.level = math.max(q.level, q.requiredLevel or 1); tmp.greyAtOrBelow = 0
          if ns.Eligibility.check(db, q, tmp) == "eligible" then
            s.completed[id] = true; changed = true
          end
        end
      end
    end
    local n = 0
    for _, id in ipairs(ids) do
      local q = db:quest(id)
      if n < 6 and q and q.level and q.level >= s.level - 2 and q.level <= s.level + 1
          and ns.Eligibility.check(db, q, s) == "eligible" then
        n = n + 1
        s.log[id] = { complete = (n % 2 == 0) }
      end
    end
    return s
  end

  -- Engine.route for one zone with the given improver; returns the steps and its stats.
  local function routeWith(improve, entry, mapID, clock)
    local orig, seen = ns.RouteImprove.improve, nil
    ns.RouteImprove.improve = function(...)
      local r, st = improve(...)
      seen = st
      return r, st
    end
    local ok, steps = pcall(ns.Engine.route, db, entry.state, mapID, entry.rec, clock)
    ns.RouteImprove.improve = orig
    assert(ok, steps)
    return steps, seen
  end

  local function signature(steps)
    local parts = {}
    for i, s in ipairs(steps) do
      local acts = {}
      for _, a in ipairs(s.actions) do acts[#acts + 1] = a[1] .. ":" .. a[2] end
      parts[i] = string.format("%s,%.3f,%.3f[%s]", tostring(s.mapID), s.x, s.y, table.concat(acts, " "))
    end
    return table.concat(parts, " ")
  end

  setup(function()
    ns = H.load()
    for _, f in ipairs(DATA) do
      assert(loadfile("LevelingAdvisor/Data/" .. f .. ".lua"))("LevelingAdvisor", ns)
    end
    db = ns.DB.new(ns.Data)
    T = ns.Tuning
    NEW = ns.RouteImprove.improve
    local oldNs = setmetatable({}, { __index = ns })
    assert(loadfile("spec/fixtures/route_improve_3e521f7.lua"))("LevelingAdvisor", oldNs)
    OLD = oldNs.RouteImprove.improve
    -- Darkshore and Riverglades are the densest zones on today's data: 59 and 84 greedy steps.
    states = {
      { name = "A18 Night Elf Druid, fresh, Darkshore",
        state = character("Alliance", 8, "DRUID", 1024, 18, 1439, 45, 50) },
      { name = "H24 Skyborne Priest, mid-progress, Hillsbrad",
        state = progressed(character("Horde", 2 ^ 33, "PRIEST", 16, 24, 1424, 50, 50), 20) },
      { name = "A45 Human Warrior, fresh, Riverglades",
        state = character("Alliance", 1, "WARRIOR", 1, 45, 2548, 50, 50) },
    }
    for _, e in ipairs(states) do e.rec = ns.Engine.compute(db, e.state) end
  end)

  it("no zone's route is longer than with the 3e521f7 improver, for 3 characters and 3 budgets", function()
    local compared, shorter = 0, 0
    for _, e in ipairs(states) do
      for _, mode in ipairs(MODES) do
        for _, mapID in ipairs(db:zoneIDs()) do
          local _, o = routeWith(OLD, e, mapID, mode[2] and mode[2]())
          local _, nw = routeWith(NEW, e, mapID, mode[2] and mode[2]())
          if o then
            assert.is_truthy(nw)
            assert.near(o.before, nw.before, 1e-6)
            assert.is_true(nw.after <= o.after + 1e-6, string.format("%s, %s, zone %d: %.1f yd, was %.1f yd",
              e.name, mode[1], mapID, nw.after, o.after))
            assert.is_nil(nw.reverted)
            compared = compared + 1
            if nw.after < o.after - 1e-6 then shorter = shorter + 1 end
          end
        end
      end
    end
    assert.is_true(compared > 30)
    -- an improver identical to the old one would pass the checks above
    assert.is_true(shorter > 0)
  end)

  it("with a budget that does not bind, makes exactly the moves the 3e521f7 improver made", function()
    -- the skipped moves are only those the quest order rules out, so the search is the same
    local cap = T.ROUTE_IMPROVE_MAX_EVALUATED
    T.ROUTE_IMPROVE_MAX_EVALUATED = 1e9
    local ok, err = pcall(function()
      local compared = 0
      for _, e in ipairs(states) do
        for _, mapID in ipairs(db:zoneIDs()) do
          local oldSteps, o = routeWith(OLD, e, mapID, nil)
          local newSteps = routeWith(NEW, e, mapID, nil)
          if o and o.moves > 0 then
            assert.equals(signature(oldSteps), signature(newSteps), e.name .. ", zone " .. mapID)
            compared = compared + 1
          end
        end
      end
      assert.is_true(compared > 10)
    end)
    T.ROUTE_IMPROVE_MAX_EVALUATED = cap
    assert.is_true(ok, err)
  end)

  it("on the densest zone Or-opt runs within the in-game budget", function()
    -- the zone with the most greedy steps for these characters (Riverglades, 84, on today's data)
    local densest, most, entry = nil, -1, nil
    for _, e in ipairs(states) do
      local c = ns.Candidates.build(db, e.state)
      for _, mapID in ipairs(db:zoneIDs()) do
        local n = #ns.Route.forZone(db, e.state, mapID, c, { improve = false })
        if n > most then densest, most, entry = mapID, n, e end
      end
    end
    local _, st = routeWith(NEW, entry, densest, fakeClock(0.5))
    local label = string.format("zone %d (%d steps)", densest, most)
    assert.is_true(st.evaluated <= T.ROUTE_IMPROVE_MAX_EVALUATED, label)
    assert.is_true(st.orOptMoves > 0, label .. ": Or-opt moves " .. tostring(st.orOptMoves))
    -- and the route gains at least what the 3e521f7 improver's gained under the same budget
    local _, o = routeWith(OLD, entry, densest, fakeClock(0.5))
    assert.is_true(st.before - st.after >= o.before - o.after - 1e-6,
      string.format("%s: gain %.0f yd, was %.0f yd", label, st.before - st.after, o.before - o.after))
  end)
end)
