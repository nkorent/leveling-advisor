-- 0.9.0 Task 2c: the guide follows the plan in order. Progress marks the plan's actions done in
-- place: the plan is not made again and its order does not change, so the book's list and the
-- section do not jump, and the guide's target is always the plan's current step (its first step
-- with something left to do). The plan is made again only when
--   * the player is in another zone on Tuning.ROUTE_OFF_RESULTS results in a row (made again once
--     they are back). Where they walk inside the zone never makes it again (1.0.0: before, being
--     nearer to a later step than to the current one by more than Tuning.ROUTE_OFF_YD and that
--     much off the way to it did); "Recalculate route" plans again from where they stand;
--   * a quest comes into the log that the plan does not have, and the route would take it;
--   * a quest the plan has leaves the log without being turned in (abandoned);
--   * a planned quest is ruled out (spec/addon/ui_route_spec.lua);
--   * a level up changes the route's quests.
-- Each of them makes it again once.
local ui = require("spec.helpers.ui")

-- The fixture's Darkshore (1439, 6000 x 4000 yd) plan for G18 (ui.g18: the player at 38, 41),
-- the optimizer's order: 1 The Blackwood Corrupted (4763) picked up at 37.4, 40.1; 2 Either Way
-- (7003) at 40, 40; 3 4763's objective at 52.5, 33.4; 4 The Lost Mine (1000) at 60.3, 20.3;
-- 5 The Tower of Althalaxx (966, 967) at 55.6, 25.5; 6 4763's turn-in at 37.4, 40.1. The greedy
-- route has 4 and 5 the other way round.
local DARKSHORE, ASHENVALE = 1439, 1440

local function at(s, x, y, mapID)
  s.x, s.y = x, y
  if mapID then s.mapID = mapID end
  return s
end

-- G18 with extra log entries and completed quests, the player at x, y.
local function g18(x, y, log, done)
  return at(ui.g18(log, done), x or 38, y or 41)
end
local function took4763(x, y) return g18(x or 37.4, y or 40.1, { [4763] = { complete = false } }) end
local function level(n)
  local s = g18()
  s.level = n
  return s
end
local function did7003(x, y) return g18(x or 40, y or 40, { [4763] = { complete = false } }, { [7003] = true }) end

local function planned(plan, id)
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions) do if a[1] == id then return true end end
  end
  return false
end

-- The actions of a step as "id:kind" strings.
local function acts(step)
  local out = {}
  for _, a in ipairs(step.actions) do out[#out + 1] = a[1] .. ":" .. a[2] end
  return out
end

describe("Following the plan (0.9.0 Task 2c)", function()
  local ns, env, fake, out, A

  -- The guide is off unless guide = true: these specs read the plan themselves.
  local function load(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = g18() end
    if not opts.guide then opts.chardb = { settings = { guide = false } } end
    -- the fixture's zones are a few hundred XP apart: ranked with a trip at Travel's own cost
    opts.tuning = opts.tuning or { ZONE_TRAVEL_WEIGHT = 1 }
    ns, env, fake, out = ui.load(opts)
    A = ns.Advisor
  end

  -- The plan of Darkshore, its optimizer's frames run.
  local function plan()
    local p = A.plan(DARKSHORE)
    fake.flush()
    return p
  end

  -- An advisor result for `state`, and Darkshore's plan read for it.
  local function result(state)
    fake.setState(state)
    return A.plan(DARKSHORE)
  end

  local function current(p)
    return ns.UI.Model.route(p, A.last.state, A.db).current
  end

  -- Engine.route's calls from here on: the target each was asked to keep first (its 6th argument)
  -- and the job each gave (0.9.0 Task 2f).
  local function watch()
    local seen, route = {}, ns.Engine.route
    ns.Engine.route = function(...)
      local steps, job = route(...)
      seen[#seen + 1] = { keep = (select(6, ...)), job = job }
      return steps, job
    end
    return seen
  end

  describe("progress", function()
    it("marks the plan's actions done in place: the same plan in the same order, the next step current", function()
      load()
      local p = plan()
      local steps = p.steps
      local routes = ui.spy(ns.Engine, "route")
      assert.same({ "4763:pickup" }, acts(steps[1]))
      assert.equal(1, current(p))
      assert.equal(p, result(took4763()))
      assert.equal(steps, p.steps)
      assert.equal(2, current(p))
      assert.equal(p, result(did7003()))
      assert.equal(3, current(p))
      -- standing where step 2 was done: step 6 (4763's turn-in, 156 yd) is far nearer than step 3
      -- (795 yd), but the player is at the step just done, on the way on: not off the route
      assert.equal(p, result(did7003()))
      assert.equal(p, result(did7003()))
      assert.equal(steps, p.steps)
      assert.equal(0, routes.n)
      assert.same({}, env.errors)
    end)

    it("on a later step marks it done in place; the current step and the order of the rest stay", function()
      load()
      local p = plan()
      local steps = p.steps
      local routes = ui.spy(ns.Engine, "route")
      -- on the way to step 1 the player turns in The Lost Mine (1000, all of step 4) and finishes
      -- 966's objective (part of step 5)
      assert.equal(p, result(g18(37.8, 40.6, { [966] = { complete = true } }, { [1000] = true })))
      assert.equal(steps, p.steps)
      local route = ns.UI.Model.route(p, A.last.state, A.db)
      assert.equal(1, route.current)
      assert.is_true(route.steps[4].done)
      assert.is_false(route.steps[5].done)
      -- the book's "Your route" leaves the emptied step out and keeps the others in order
      local shown = {}
      for _, step in ipairs(ns.UI.Model.yourRoute(p, A.last.state, A.db).steps) do shown[#shown + 1] = step.index end
      assert.same({ 1, 2, 3, 5, 6 }, shown)
      assert.equal(0, routes.n)
    end)

    -- The guide's plan in Darkshore (six steps) with the player standing at the start.
    local function guided()
      load({ guide = true })
      fake.flush()
      local p = A.plan(DARKSHORE)
      assert.equal(6, #p.steps)
      return p, p.steps, g18()
    end

    -- The player goes to the step and does all of it.
    local function doStep(s, step)
      at(s, step.x, step.y)
      for _, a in ipairs(step.actions) do
        if a[2] == "pickup" then s.log[a[1]] = { complete = false }
        elseif a[2] == "objective" then s.log[a[1]].complete = true
        else s.log[a[1]], s.completed[a[1]] = nil, true end
      end
      fake.setState(s)
      fake.flush()
    end

    local function assertGuideAt(step, label)
      local t = ns.UI.Guide.target()
      -- at the first action's own point, not the cluster's (1.8.4)
      local x, y = ns.UI.Guide.pointOf(step)
      assert.same({ x, y, step.actions[1][1], step.actions[1][2] }, { t.x, t.y, t.questID, t.kind }, label)
      local wp = fake.waypoints[#fake.waypoints]
      assert.near(x / 100, wp.x, 1e-9, label)
      assert.near(y / 100, wp.y, 1e-9, label)
    end

    it("the guide's target is the plan's current step before each step but the last", function()
      local p, steps, s = guided()
      for i = 1, #steps - 1 do
        assert.equal(i, current(p), "before step " .. i)
        assert.equal(DARKSHORE, ns.UI.Model.topZone(A.last.rec).mapID, "top zone before step " .. i)
        assertGuideAt(steps[i], "the target before step " .. i)
        doStep(s, steps[i])
        assert.equal(p, A.plan(DARKSHORE), "the plan after step " .. i)
      end
      assert.same({}, env.errors)
    end)

    it("the last step finishes the quest in the log while another zone ranks first", function()
      local p, steps, s = guided()
      for i = 1, #steps - 1 do doStep(s, steps[i]) end
      local last = steps[#steps]
      -- with one quest left Darkshore no longer ranks first (Ashenvale does), but the player is
      -- still there with 4763 in the log: the plan finishes it first (0.9.0 Task 3,
      -- spec/addon/route_next_zone_spec.lua), its last step all that is left of it
      assert.equal(ASHENVALE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.is_true(p.finishing)
      assert.same({ last }, p.steps)
      assertGuideAt(last, "the target before the last step")
    end)

    it("after the last step the route goes on in Ashenvale and Darkshore's plan is made again", function()
      local p, steps, s = guided()
      for _, step in ipairs(steps) do doStep(s, step) end
      -- all done: the route goes on in Ashenvale, a walk away
      local next1 = A.routePlan().steps[1]
      local t = ns.UI.Guide.target()
      local nx, ny = ns.UI.Guide.pointOf(next1)
      assert.same({ ASHENVALE, nx, ny, next1.actions[1][1] }, { t.mapID, t.x, t.y, t.questID })
      assert.are_not.equal(p, A.plan(DARKSHORE))
      assert.same({}, env.errors)
    end)
  end)

  -- 1.0.0, the owner (2026-12-03 15:24): "ruta se rekalkulira krivo. isao sam prema questu koji
  -- mi je pokazivao. onda sam se slucajno malo udaljio ... i ruta mi se resetirala ... u protivnom
  -- zadrzava tvoju rutu osim ako se bas znacajno ne maknes, tipa odes u drugu zonu." Inside the
  -- plan's zone, where the player walks never makes the plan again; another zone does (below).
  describe("never for where the player walks inside the zone (1.0.0)", function()
    it("drifting far off the route, nearer later steps, for many results: the plan and the target stay", function()
      load({ guide = true })
      fake.flush()
      local p = A.plan(DARKSHORE)
      local function assertTarget(label)
        local t = ns.UI.Guide.target()
        assert.same({ 4763, "pickup", 37.4, 40.1 }, { t.questID, t.kind, t.x, t.y }, label)
        local wp = fake.waypoints[#fake.waypoints]
        assert.near(0.374, wp.x, 1e-9, label)
        assert.near(0.401, wp.y, 1e-9, label)
      end
      assertTarget("at the start")
      local routes = ui.spy(ns.Engine, "route")
      -- from 38, 41 the player drifts east and north: 4763's objective (step 3, 945 yd from step 1,
      -- 922 yd off the way to it), 966's objectives (56, 26), The Lost Mine (step 4, 1585 yd away):
      -- before 1.0.0 the second of these results made the plan again, starting beside the player
      local spots = { { 46, 37 }, { 52.5, 33.4 }, { 52.5, 33.4 }, { 56, 26 }, { 56, 26 }, { 60.3, 20.3 },
        { 60.3, 20.3 }, { 60.5, 20.6 }, { 60.3, 20.3 } }
      for i, spot in ipairs(spots) do
        assert.equal(p, result(g18(spot[1], spot[2])), "result " .. i)
        fake.flush()
        assertTarget("result " .. i)
      end
      assert.equal(0, routes.n)
      assert.equal(1, current(p))
      assert.equal(0, p.strikes)
      assert.same({}, env.errors)
    end)
  end)

  describe("re-plans once", function()
    it("not when one result alone is off the route", function()
      load()
      local p = plan()
      assert.equal(p, result(g18(60.3, 20.3)))
      assert.equal(p, result(g18(38.2, 40.8)))
      assert.equal(p, result(g18(60.3, 20.3)))
      assert.equal(p, result(g18(38.2, 40.8)))
    end)

    it("not when walking from one step to the next passes a later step", function()
      load()
      local p = plan()
      local routes = ui.spy(ns.Engine, "route")
      -- from step 2 (40, 40) to step 3 (52.5, 33.4): at 41.25, 39.34 step 6 is 233 yd away and step 3
      -- 716 yd, 483 yd nearer, but the player is on the way from step 2 to step 3
      assert.equal(p, result(did7003(41.25, 39.34)))
      assert.equal(p, result(did7003(41.25, 39.34)))
      assert.equal(p, result(did7003(46, 37)))
      assert.equal(0, routes.n)
    end)

    it("when the player was in another zone on two results in a row: once back, from where they stand", function()
      load()
      local p = plan()
      local routes = ui.spy(ns.Engine, "route")
      -- one result over the border and back: a crossing, no re-plan
      assert.equal(p, result(at(g18(), 50, 10, ASHENVALE)))
      assert.equal(p, result(g18(38.5, 41)))
      -- away on two results: not made again while away (no place to start it from) ...
      assert.equal(p, result(at(g18(), 50, 10, ASHENVALE)))
      assert.equal(p, result(at(g18(), 50, 12, ASHENVALE)))
      assert.equal(p, result(at(g18(), 50, 14, ASHENVALE)))
      assert.equal(0, routes.n)
      -- ... but on the first result back, keeping nothing: the plan was left (0.9.0 Task 2f)
      local seen = watch()
      local q = result(g18(45, 90))
      assert.are_not.equal(p, q)
      assert.is_nil(seen[1].keep)
      assert.is_true(seen[1].job.free)
      assert.equal(q, result(g18(45, 89)))
      assert.equal(1, routes.n)
    end)

    it("when the player arrives in the zone of a plan made while they were elsewhere", function()
      load({ state = at(g18(), 50, 10, ASHENVALE) })
      local p = plan()
      local target = p.steps[1].actions[1]
      assert.equal(p, result(at(g18(), 50, 12, ASHENVALE)))
      assert.equal(p, result(at(g18(), 50, 14, ASHENVALE)))
      -- arrived: made again from where they stand, once, the step its way led to kept first (an
      -- arrival is no leaving the route: 0.9.0 Task 2f)
      local seen = watch()
      local q = result(g18(45, 90))
      assert.are_not.equal(p, q)
      assert.same({ target[1], target[2] }, { seen[1].keep.questID, seen[1].keep.kind })
      assert.same({ target[1], target[2] }, { q.steps[1].actions[1][1], q.steps[1].actions[1][2] })
      assert.is_false(seen[1].job.free)
      assert.equal(q, result(g18(45, 89)))
    end)

    it("when a quest comes into the log that the route takes, not one it does not take", function()
      -- Bathran's Hair (1010), given in Ashenvale, has its objective in Darkshore
      load({ patch = function(data) data.quests[1010][13] = { { DARKSHORE, 45.0, 30.0 } } end })
      local p = plan()
      assert.is_false(planned(p, 1010))
      -- The Ancient Statuette (1007): an Ashenvale quest
      assert.equal(p, result(g18(nil, nil, { [1007] = { complete = false } })))
      local q = result(g18(nil, nil, { [1007] = { complete = false }, [1010] = { complete = false } }))
      assert.are_not.equal(p, q)
      assert.is_true(planned(q, 1010))
      -- the log update after the accept is no second re-plan
      assert.equal(q, result(g18(nil, nil, { [1007] = { complete = false }, [1010] = { complete = false } })))
      assert.same({}, env.errors)
    end)

    it("when a quest the plan has is abandoned, not another quest", function()
      load()
      local p = plan()
      assert.equal(p, result(g18(nil, nil, { [1007] = { complete = false } })))
      assert.equal(p, result(g18())) -- 1007 abandoned: not the plan's
      local s = g18()
      s.log[966] = nil -- The Tower of Althalaxx part 2 (step 5) abandoned
      local q = result(s)
      assert.are_not.equal(p, q)
      assert.equal(q, result(s))
      -- a quest turned in (complete before it left the log) is no abandon, even before the
      -- completed list has it
      local r = result(g18(nil, nil, { [7003] = { complete = true } }))
      assert.equal(q, r)
      assert.equal(q, result(g18()))
    end)

    it("when a level up changes the route's quests, not when it does not", function()
      load({ state = level(19) })
      local p = plan()
      assert.equal(p, result(level(19)))
      -- 20 and 21: the same quests (and the same dungeon)
      assert.equal(p, result(level(20)))
      assert.equal(p, result(level(21)))
      assert.equal(p, result(level(21)))
      load()
      p = plan()
      assert.is_false(planned(p, 1486))
      -- 19: Deviate Hides (1486, level 21) is no longer orange
      local q = result(level(19))
      assert.are_not.equal(p, q)
      assert.is_true(planned(q, 1486))
      assert.equal(q, result(level(19)))
    end)

    -- The coordinator's ruling: the steps' XP follows the level without a re-plan.
    it("not when a level up keeps the route's quests: the steps' XP is priced again in place, the views told once", function()
      -- Either Way (7003) made level 14 here: full XP at 19 (5 below), 80% at 20
      load({ state = level(19), patch = function(data) data.quests[7003][6] = 14 end })
      local p = plan()
      local steps = p.steps
      -- at 19 Deviate Hides (1486) joins 4763 and 7003 at Sentinel Shaya's hub: step 1
      local at7003 = steps[1]
      assert.same({ "1486:pickup", "4763:pickup", "7003:pickup", "7003:turnin" }, acts(at7003))
      assert.equal(500, at7003.xp)
      local heard = {}
      A.onPlan(function(mapID, plan) heard[#heard + 1] = { mapID, plan } end)
      assert.equal(p, result(level(20)))
      assert.equal(steps, p.steps)
      assert.equal(400, at7003.xp)
      -- told on the next frame, never from inside the plan read (the readers redraw then)
      assert.same({}, heard)
      fake.flush()
      assert.same({ { DARKSHORE, p } }, heard)
      assert.matches("~400 XP", ns.UI.Model.route(p, A.last.state, A.db).steps[1].sub, 1, true)
      assert.equal(p, result(level(20)))
      fake.flush()
      assert.equal(1, #heard)
      assert.same({}, env.errors)
    end)

    -- The review's I2: the map's refresh reading the plan first must not be refreshed again from
    -- inside that read (every pin was acquired twice).
    it("a level up that keeps the quests, first read by the world map's refresh: each pin once", function()
      local TEMPLATE = "LevelingAdvisorMapPinTemplate"
      load({ state = level(19), worldMap = true, patch = function(data) data.quests[7003][6] = 14 end })
      local wm = env.WorldMapFrame
      wm:SetMapID(DARKSHORE)
      wm:Show()
      fake.flush()
      local p = A.plan(DARKSHORE)
      local function active()
        local n = 0
        for _ in wm:EnumeratePinsByTemplate(TEMPLATE) do n = n + 1 end
        return n
      end
      local before = active()
      assert.is_true(before > 0)
      fake.setState(level(20))
      fake.flush()
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(400, p.steps[1].xp)
      assert.equal(#ns.MapPins.model(DARKSHORE), active())
      assert.equal(before, active())
      assert.same({}, env.errors)
    end)

    it("a level up that keeps the quests, first read by the book's render: no render inside it", function()
      load({ state = level(19), patch = function(data) data.quests[7003][6] = 14 end })
      ns.UI.open()
      fake.flush()
      local plan, depth, deepest = A.plan, 0, 0
      A.plan = function(...)
        depth = depth + 1
        if depth > deepest then deepest = depth end
        local r = plan(...)
        depth = depth - 1
        return r
      end
      fake.setState(level(20))
      fake.flush()
      A.plan = plan
      assert.equal(1, deepest)
      assert.equal(400, A.plan(DARKSHORE).steps[1].xp)
      assert.same({}, env.errors)
    end)

    -- The review's I1: the recommended dungeon (Wailing Caverns to Blackfathom Deeps at 22) is no
    -- key of the plan; it re-plans only when it changes the route's quests, as here (BFD's
    -- pickups in Darkshore join).
    it("when the recommended dungeon changes the route's quests, once", function()
      load({ state = level(21) })
      local p = plan()
      assert.equal("WC", A.last.rec.dungeon.key)
      local q = result(level(22))
      assert.equal("BFD", A.last.rec.dungeon.key)
      assert.are_not.equal(p, q)
      assert.is_true(planned(q, 1199))
      assert.equal(q, result(level(22)))
    end)

    it("a level up changing the route's quests in combat is compared after the fight", function()
      load()
      local p = plan()
      local routes = ui.spy(ns.Engine, "route")
      fake.combat(true)
      local s = g18()
      s.level = 19
      assert.equal(p, result(s))
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(0, routes.n)
      fake.combat(false)
      local q = A.plan(DARKSHORE)
      assert.are_not.equal(p, q)
      assert.is_true(planned(q, 1486))
      assert.equal(1, routes.n)
      assert.equal(q, A.plan(DARKSHORE))
    end)
  end)

  -- 0.9.0 Task 2f (the owner: "it switched me to another quest before I had finished the one I
  -- was doing"): a re-plan from any trigger but leaving the route keeps the step the player is
  -- doing first while it can be done, whatever another stop scores, and the optimizer leaves it
  -- there. Here the plan is on step 3, 4763's objective at 52.5, 33.4 (4763 picked up, Either Way
  -- done), and the player stands at 55, 27: 297 yd from it, 69 yd from 966's objective (55.6, 25.5,
  -- a later step), on the route still. Until 0.9.0 the re-plan went to 966 there, scoring 2 times
  -- more.
  describe("a re-plan keeps the step the player is doing first", function()
    local TOWER_X, TOWER_Y = 55, 27
    local function onStep3(opts)
      load(opts)
      local p = plan()
      assert.equal(p, result(took4763()))
      assert.equal(p, result(did7003()))
      assert.same({ "4763:objective" }, acts(p.steps[current(p)]))
      return p
    end
    local function nearTower() return did7003(TOWER_X, TOWER_Y) end
    -- one re-plan, asked to keep 4763's objective, which is its step 1, and its optimizer keeps it
    local function keptFirst(p, q, seen)
      assert.are_not.equal(p, q)
      assert.equal(1, #seen)
      assert.same({ 4763, "objective" }, { seen[1].keep.questID, seen[1].keep.kind })
      assert.same({ "4763:objective" }, acts(q.steps[1]))
      fake.flush()
      assert.same({ "4763:objective" }, acts(q.steps[1]))
      assert.same({ 52.5, 33.4 }, { q.steps[1].x, q.steps[1].y })
      assert.is_false(seen[1].job.free)
      assert.same({}, env.errors)
    end

    it("when a quest comes into the log that the route takes", function()
      local p = onStep3({ patch = function(data) data.quests[1010][13] = { { DARKSHORE, 45.0, 30.0 } } end })
      local seen = watch()
      local s = nearTower()
      s.log[1010] = { complete = false }
      local q = result(s)
      keptFirst(p, q, seen)
      assert.is_true(planned(q, 1010))
    end)

    it("when a level up changes the route's quests", function()
      local p = onStep3()
      local seen = watch()
      local s = nearTower()
      s.level = 19
      local q = result(s)
      keptFirst(p, q, seen)
      assert.is_true(planned(q, 1486))
    end)

    it("when another quest the plan has is abandoned", function()
      local p = onStep3()
      local seen = watch()
      local s = nearTower()
      s.log[966] = nil
      keptFirst(p, result(s), seen)
    end)

    it("when a later step's quest is ruled out", function()
      -- The Lost Mine (1000, step 4) is ruled out once Bathran's Hair (1010) is taken
      local p = onStep3({ patch = function(data) data.quests[1000][20] = { 1010 } end })
      local seen = watch()
      local s = nearTower()
      s.log[1010] = { complete = false }
      local q = result(s)
      keptFirst(p, q, seen)
      assert.is_false(planned(q, 1000))
    end)

    it("not when the step's own quest is ruled out: nothing is kept, step 1 is free", function()
      local p = onStep3({ patch = function(data) data.quests[1000][20] = { 1010 } end })
      -- 4763's objective done at 52.5, 33.4: the plan is on step 4, The Lost Mine (1000)
      local s = did7003(52.5, 33.4)
      s.log[4763].complete = true
      assert.equal(p, result(s))
      assert.same({ "1000:pickup", "1000:objective", "1000:turnin" }, acts(p.steps[current(p)]))
      local seen = watch()
      s = did7003(52.5, 33.4)
      s.log[4763].complete = true
      s.log[1010] = { complete = false }
      local q = result(s)
      assert.are_not.equal(p, q)
      assert.equal(1, #seen)
      assert.is_nil(seen[1].keep)
      assert.is_true(seen[1].job.free)
      assert.is_false(planned(q, 1000))
    end)

    it("not when the step's own quest is abandoned: step 1 is free", function()
      local p = onStep3()
      local seen = watch()
      local s = nearTower()
      s.log[4763] = nil
      local q = result(s)
      assert.are_not.equal(p, q)
      assert.equal(1, #seen)
      assert.is_true(seen[1].job.free)
      assert.same({}, env.errors)
    end)

    -- Task 2f fix round 1: a step with two quests' objectives at one place (Bathran's Hair, 1010,
    -- here at 4763's objective, 52.5, 33.4), both in the log; the plan, made at 52, 34, is on it.
    -- Abandoning one of them keeps the step on the other: the keep names an action still doable
    -- there.
    it("when one quest of the step is abandoned, on its other quest", function()
      local function both(x, y, with1010)
        local s = did7003(x, y)
        if with1010 then s.log[1010] = { complete = false } end
        return s
      end
      load({ patch = function(data) data.quests[1010][13] = { { DARKSHORE, 52.5, 33.4 } } end,
        state = both(52, 34, true) })
      local p = plan()
      assert.same({ "1010:objective", "4763:objective" }, acts(p.steps[current(p)]))
      local seen = watch()
      local q = result(both(TOWER_X, TOWER_Y)) -- 1010 abandoned, near the Tower
      assert.are_not.equal(p, q)
      assert.equal(1, #seen)
      assert.same({ 4763, "objective" }, { seen[1].keep.questID, seen[1].keep.kind })
      assert.same({ "4763:objective" }, acts(q.steps[1]))
      assert.is_false(seen[1].job.free)
      assert.same({}, env.errors)
    end)

    -- Task 2f fix round 1: the plan's key (the ignored quests, the elite and dungeons settings)
    -- changing makes the plan again too, and it keeps the step the plan is on.
    local function keyChange(change)
      local p = onStep3()
      local seen = watch()
      local s = nearTower()
      change(s)
      local q = result(s)
      keptFirst(p, q, seen)
      return q
    end

    it("when the player ignores another quest", function()
      local q = keyChange(function(s) s.ignored = { [1000] = true } end)
      assert.is_false(planned(q, 1000))
    end)

    it("when the elite setting changes", function()
      keyChange(function(s) s.settings.elite = false end)
    end)

    it("when the dungeons setting changes", function()
      keyChange(function(s) s.settings.dungeons = false end)
    end)
  end)

  -- 2b's optimizer runs a few frames after the plan is made; progress made meanwhile is kept.
  describe("the optimizer's order arriving after progress", function()
    -- Engine.route's job gives `order` (indexes into the greedy steps; a step whose index is in
    -- `copies` as a step of its own, a copy), its step 1 free to move with `free` (a plan with no
    -- kept step: 0.9.0 Task 2f); its frames wait in `held`.
    local held
    local function jobOrder(order, copies, free)
      local route = ns.Engine.route
      ns.Engine.route = function(...)
        local steps, job = route(...)
        if job then
          local out = {}
          for i, k in ipairs(order) do
            out[i] = steps[k]
            if copies and copies[k] then
              out[i] = {}
              for f, v in pairs(steps[k]) do out[i][f] = v end
            end
          end
          job = { run = function() return true end, result = out, free = free == true }
        end
        return steps, job
      end
      held = {}
      local after = env.C_Timer.After
      env.C_Timer.After = function(d, fn)
        if d == 0 then held[#held + 1] = fn else after(d, fn) end
      end
    end
    local function runJob()
      for _, fn in ipairs(held) do fn() end
    end

    it("leaves out the actions done meanwhile and keeps the step the plan is on first", function()
      load()
      jobOrder({ 1, 3, 2, 4, 5, 6 })
      local heard = 0
      A.onPlan(function() heard = heard + 1 end)
      local p = A.plan(DARKSHORE)
      local greedy = p.steps
      assert.is_true(p.improving)
      -- meanwhile: 4763 picked up (step 1 done: the plan is on step 2, Either Way), 966's objective
      -- finished (part of step 4) and The Lost Mine turned in (all of step 5)
      assert.equal(p, result(took4763(37.4, 40.1)))
      assert.equal(p, result(g18(37.4, 40.1, { [4763] = { complete = false }, [966] = { complete = true } },
        { [1000] = true })))
      assert.equal(2, current(p))
      runJob()
      assert.is_nil(p.improving)
      assert.equal(1, heard)
      -- the job's order (1, 3, 2, ...) would put 4763's objective before Either Way: the plan
      -- stays on Either Way, the job's order follows
      assert.equal(4, #p.steps)
      assert.equal(greedy[2], p.steps[1])
      assert.equal(greedy[3], p.steps[2])
      assert.same({ "966:turnin", "967:pickup", "967:objective", "967:turnin" }, acts(p.steps[3]))
      assert.same({ pickup = 1, objective = 1, turnin = 2 }, p.steps[3].counts)
      assert.equal(2350, p.steps[3].xp)
      assert.same({ greedy[4].x, greedy[4].y }, { p.steps[3].x, p.steps[3].y })
      assert.equal(greedy[6], p.steps[4])
      assert.equal(1, current(p))
      assert.same({}, env.errors)
    end)

    it("arriving after a level up that kept the quests, it is priced at the new level", function()
      load({ state = level(19), patch = function(data) data.quests[7003][6] = 14 end })
      -- the job builds its own step 1 (Sentinel Shaya's hub, with 7003's turn-in), priced at 19 as
      -- the job prices it
      jobOrder({ 1, 3, 2, 4, 5 }, { [1] = true })
      local p = A.plan(DARKSHORE)
      local greedy = p.steps
      assert.same({ "1486:pickup", "4763:pickup", "7003:pickup", "7003:turnin" }, acts(greedy[1]))
      assert.equal(500, greedy[1].xp)
      assert.equal(p, result(level(20)))
      assert.equal(400, greedy[1].xp)
      runJob()
      assert.are_not.equal(greedy[1], p.steps[1])
      assert.same(acts(greedy[1]), acts(p.steps[1]))
      assert.equal(400, p.steps[1].xp)
      assert.equal(greedy[3], p.steps[2])
      assert.same({}, env.errors)
    end)

    it("takes the job's order as it is when its first open step is the plan's current one", function()
      load()
      jobOrder({ 1, 2, 3, 5, 4, 6 })
      local p = A.plan(DARKSHORE)
      local greedy = p.steps
      assert.equal(p, result(took4763(37.4, 40.1)))
      runJob()
      assert.same({ greedy[2], greedy[3], greedy[5], greedy[4], greedy[6] }, p.steps)
    end)

    it("with no progress meanwhile is the job's order itself", function()
      load()
      jobOrder({ 1, 2, 3, 5, 4, 6 })
      local p = A.plan(DARKSHORE)
      local greedy = p.steps
      runJob()
      assert.same({ greedy[1], greedy[2], greedy[3], greedy[5], greedy[4], greedy[6] }, p.steps)
    end)

    -- 0.9.0 Task 2f: a plan with no kept step (a fresh one, or made again off the route) shows the
    -- greedy order at once; the optimizer's order, step 1 included, replaces it a few frames later
    -- while nothing on the plan has been done since it was made (Task 2d's rule for the Turn-in
    -- route). After progress the step the plan is on stays first, as above.
    describe("with step 1 free", function()
      it("with nothing done meanwhile is the job's order, step 1 included", function()
        load()
        jobOrder({ 2, 1, 3, 4, 5, 6 }, nil, true)
        local heard = 0
        A.onPlan(function() heard = heard + 1 end)
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        assert.same({ "4763:pickup" }, acts(greedy[1]))
        runJob()
        assert.same({ greedy[2], greedy[1], greedy[3], greedy[4], greedy[5], greedy[6] }, p.steps)
        assert.equal(1, current(p))
        assert.equal(1, heard)
        assert.same({}, env.errors)
      end)

      it("after the plan's step 1 was done, the step it is on stays first", function()
        load()
        jobOrder({ 3, 1, 2, 4, 5, 6 }, nil, true)
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        assert.equal(p, result(took4763(37.4, 40.1)))
        runJob()
        assert.same({ greedy[2], greedy[3], greedy[4], greedy[5], greedy[6] }, p.steps)
      end)

      it("after progress on a later step, the plan's step 1 stays first", function()
        load()
        jobOrder({ 2, 1, 3, 4, 5, 6 }, nil, true)
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        -- on the way to step 1 the player turns in The Lost Mine (1000, all of a later step)
        assert.equal(p, result(g18(37.8, 40.6, nil, { [1000] = true })))
        runJob()
        assert.equal(greedy[1], p.steps[1])
        assert.equal(greedy[2], p.steps[2])
        assert.equal(1, current(p))
      end)

      it("the guide's waypoint follows the new step 1", function()
        -- no state at login: the first result (and plan) comes after the job is faked
        load({ guide = true, state = false })
        jobOrder({ 2, 1, 3, 4, 5, 6 }, nil, true)
        fake.setState(g18())
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        local t = ns.UI.Guide.target()
        assert.same({ 4763, "pickup" }, { t.questID, t.kind })
        runJob()
        assert.equal(greedy[2], p.steps[1])
        t = ns.UI.Guide.target()
        assert.same({ 7003, "pickup", 40, 40 }, { t.questID, t.kind, t.x, t.y })
        local wp = fake.waypoints[#fake.waypoints]
        assert.near(0.40, wp.x, 1e-9)
        assert.near(0.40, wp.y, 1e-9)
        assert.same({}, env.errors)
      end)

      it("a kept step is never moved", function()
        load()
        jobOrder({ 2, 1, 3, 4, 5, 6 })
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        runJob()
        assert.equal(greedy[1], p.steps[1])
      end)

      -- Task 2f fix round 1: the job waited (a fight) while the player left the zone: the plan's
      -- legs lead back to its step 1, which stays first.
      it("after the player left the zone, the step its legs lead to stays first", function()
        load()
        jobOrder({ 2, 1, 3, 4, 5, 6 }, nil, true)
        local p = A.plan(DARKSHORE)
        local greedy = p.steps
        assert.equal(p, result(at(g18(), 50, 10, ASHENVALE)))
        assert.equal(p, result(at(g18(), 50, 12, ASHENVALE)))
        assert.is_nil(p.origin)
        runJob()
        assert.equal(greedy[1], p.steps[1])
        assert.equal(greedy[2], p.steps[2])
        assert.same({}, env.errors)
      end)
    end)
  end)

  -- Caves, mines and buildings have maps of their own (the coordinator's ruling): one under the
  -- plan's zone counts as the zone, read through the snapshot (Adapter.spot: the player's spot on
  -- the nearest parent map the data knows); another zone still counts as away.
  describe("a sub-map under the zone", function()
    local CAVE = 9999 -- a cave map under Darkshore, unknown to the data
    local PARENTS = { [CAVE] = DARKSHORE, [DARKSHORE] = 1414, [ASHENVALE] = 1414 }
    local where -- { map = the client's map, spots = { [mapID] = { x, y } (0-100) } }

    -- The client as Adapter.snapshot reads it (Advisor.api): G18's character on where.map.
    local function client()
      return {
        faction = function() return "Alliance" end,
        race = function() return 4 end,
        class = function() return "DRUID", 11 end,
        level = function() return 18 end,
        xp = function() return 0 end,
        xpMax = function() return 1 end,
        mapID = function() return where.map end,
        position = function(m)
          local p = where.spots[m]
          if p then return p[1] / 100, p[2] / 100 end
        end,
        parent = function(m) return PARENTS[m] end,
        completed = function() return { 4762, 965, 4730, 5061 } end,
        logEntries = function() return { [966] = { complete = false } } end,
        greyAtOrBelow = function() return nil end,
      }
    end
    local function at(map, spots)
      where = { map = map, spots = spots }
      A.compute()
      fake.flush()
      return A.plan(DARKSHORE)
    end
    local function loadClient()
      ns, env, fake = ui.load({ state = false })
      A = ns.Advisor
      A.api = client()
      local p = at(DARKSHORE, { [DARKSHORE] = { 38, 41 } })
      assert.same({ 4763, "pickup" }, { ns.UI.Guide.target().questID, ns.UI.Guide.target().kind })
      return p
    end

    it("in a cave of the zone for several results and out again: no re-plan, the guide stays on its step", function()
      local p = loadClient()
      local routes = ui.spy(ns.Engine, "route")
      for i = 1, 4 do
        assert.equal(p, at(CAVE, { [CAVE] = { 50, 40 + i }, [DARKSHORE] = { 38.5, 41.2 } }))
        assert.same({ DARKSHORE, 38.5, 41.2 }, { A.last.state.mapID, A.last.state.x, A.last.state.y })
        local t = ns.UI.Guide.target()
        assert.same({ 4763, "pickup", 37.4, 40.1 }, { t.questID, t.kind, t.x, t.y })
      end
      assert.equal(p, at(DARKSHORE, { [DARKSHORE] = { 38.6, 41.1 } }))
      assert.equal(p, at(DARKSHORE, { [DARKSHORE] = { 38.4, 41 } }))
      assert.equal(0, routes.n)
      assert.same({}, env.errors)
    end)

    -- 1.0.0: before, the zone's off-the-way rule made the plan again here on the second result
    it("in a cave far off the way: the zone, so no re-plan for the distance, the guide stays on its step", function()
      local p = loadClient()
      local routes = ui.spy(ns.Engine, "route")
      -- the cave's entrance is at The Lost Mine (step 4), 1585 yd from step 1
      for i = 1, 4 do
        assert.equal(p, at(CAVE, { [CAVE] = { 20 + i, 20 }, [DARKSHORE] = { 60.3, 20.3 } }))
        assert.same({ DARKSHORE, 60.3, 20.3 }, { A.last.state.mapID, A.last.state.x, A.last.state.y })
        local t = ns.UI.Guide.target()
        assert.same({ 4763, "pickup", 37.4, 40.1 }, { t.questID, t.kind, t.x, t.y })
      end
      assert.equal(0, routes.n)
      assert.same({}, env.errors)
    end)

    it("another zone still counts as away: made again once, on the first result back", function()
      local p = loadClient()
      local routes = ui.spy(ns.Engine, "route")
      assert.equal(p, at(ASHENVALE, { [ASHENVALE] = { 50, 10 } }))
      assert.equal(p, at(ASHENVALE, { [ASHENVALE] = { 50, 12 } }))
      assert.equal(p, at(ASHENVALE, { [ASHENVALE] = { 50, 14 } }))
      local routesAway = 0
      for _, c in ipairs(routes.calls) do if c[3] == DARKSHORE then routesAway = routesAway + 1 end end
      assert.equal(0, routesAway)
      local q = at(DARKSHORE, { [DARKSHORE] = { 45, 90 } })
      assert.are_not.equal(p, q)
      assert.equal(q, at(DARKSHORE, { [DARKSHORE] = { 45, 89 } }))
    end)
  end)

  -- 1.0.0 (the owner's ask, 2026-12-03): "Recalculate route" in the minimap button's and the
  -- section's menus (spec/addon/guide_modes_spec.lua) plans the route again from where the player
  -- stands now: a fresh result, then the route's plan made again keeping nothing (step 1 free: the
  -- ready step nearest to the player unless the optimizer's order saves Tuning.ROUTE_FIRST_GAIN_S,
  -- 0.9.0 Task 2f), the guide's target on its step 1, one chat line.
  describe("Recalculate route (1.0.0)", function()
    local NEW = "|cffffd100Leveling Advisor:|r New route from here."
    local function count(line)
      local n = 0
      for _, l in ipairs(out) do if l == line then n = n + 1 end end
      return n
    end

    it("plans from where the player stands now: a fresh result, step 1 free, the target moved", function()
      load({ guide = true })
      fake.flush()
      local p = A.plan(DARKSHORE)
      assert.same({ 4763, "pickup" }, { ns.UI.Guide.target().questID, ns.UI.Guide.target().kind })
      -- the player has drifted to The Lost Mine (step 4, 1585 yd from step 1); no result saw it yet
      ns.Adapter.snapshot = function() return g18(60.3, 20.3) end
      local seen = watch()
      local n = A.computes
      ns.UI.Guide.bestRoute()
      assert.equal(n + 1, A.computes)
      assert.same({ DARKSHORE, 60.3, 20.3 }, { A.last.state.mapID, A.last.state.x, A.last.state.y })
      local q = A.plan(DARKSHORE)
      assert.are_not.equal(p, q)
      assert.equal(q, A.routePlan())
      -- keeping nothing: step 1 is free for the nearest-first rule and the optimizer
      assert.equal(1, #seen)
      assert.is_nil(seen[1].keep)
      assert.is_true(seen[1].job.free)
      assert.equal(1, count(NEW))
      fake.flush() -- the optimizer's order (step 1 included: nothing done since)
      assert.equal(q, A.plan(DARKSHORE))
      assert.same({ "1000:pickup", "1000:objective", "1000:turnin" }, acts(q.steps[1]))
      local t = ns.UI.Guide.target()
      -- the giver's own spot: the step's place is the middle of its three actions
      assert.same({ 1000, "pickup", 60, 20 }, { t.questID, t.kind, t.x, t.y })
      assert.same({ 60, 20 }, { ns.UI.Guide.pointOf(q.steps[1]) })
      local wp = fake.waypoints[#fake.waypoints]
      assert.near(0.60, wp.x, 1e-9)
      assert.near(0.20, wp.y, 1e-9)
      -- the new plan is followed as any: the next results keep it
      local routes = ui.spy(ns.Engine, "route")
      assert.equal(q, result(g18(60.5, 20.6)))
      assert.equal(q, result(g18(45, 37)))
      assert.equal(0, routes.n)
      assert.equal(1, count(NEW))
      assert.same({}, env.errors)
    end)

    it("the waypoint follows the optimizer's step 1 when it differs from the greedy one", function()
      load({ guide = true, state = false })
      -- the optimizer's job gives the greedy steps 2, 1, 3, ... (step 1 free)
      local route = ns.Engine.route
      ns.Engine.route = function(...)
        local steps, job = route(...)
        if job then
          local order = { steps[2], steps[1] }
          for i = 3, #steps do order[i] = steps[i] end
          job = { run = function() return true end, result = order, free = job.free }
        end
        return steps, job
      end
      fake.setState(g18())
      fake.flush()
      local p = A.plan(DARKSHORE)
      ns.UI.Guide.bestRoute()
      local q = A.plan(DARKSHORE)
      assert.are_not.equal(p, q)
      local greedy = q.steps
      fake.flush()
      assert.equal(greedy[2], q.steps[1])
      local t = ns.UI.Guide.target()
      assert.same({ greedy[2].actions[1][1], greedy[2].x, greedy[2].y }, { t.questID, t.x, t.y })
      assert.same({}, env.errors)
    end)

    it("does nothing while the guide is paused or off, or a Turn-in route runs", function()
      load({ guide = true, state = g18(nil, nil, { [966] = { complete = true } }) })
      fake.flush()
      local p = A.plan(DARKSHORE)
      local routes = ui.spy(ns.Engine, "route")
      local function click(label)
        local n = A.computes
        ns.UI.Guide.bestRoute()
        assert.equal(n, A.computes, label)
      end
      ns.UI.Guide.pause()
      click("paused")
      ns.UI.Guide.continue()
      fake.flush()
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      click("a Turn-in route")
      ns.UI.Journey.stop("user")
      fake.flush()
      ns.UI.Guide.setEnabled(false)
      click("off")
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(0, routes.n)
      assert.equal(0, count(NEW))
      assert.same({}, env.errors)
    end)

    it("in combat chat says to wait; nothing is planned", function()
      load({ guide = true })
      fake.flush()
      local p = A.plan(DARKSHORE)
      local routes = ui.spy(ns.Engine, "route")
      local n = A.computes
      fake.combat(true)
      ns.UI.Guide.bestRoute()
      fake.combat(false)
      assert.equal(n, A.computes)
      assert.equal(0, routes.n)
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(1, count("|cffffd100Leveling Advisor:|r Not in combat: try again after the fight."))
      assert.equal(0, count(NEW))
    end)
  end)

  describe("the guide", function()
    it("Resume leveling guide resumes the plan's current step: no re-plan", function()
      load({ guide = true })
      fake.flush()
      local p = A.plan(DARKSHORE)
      ns.UI.Guide.pause()
      assert.is_true(ns.UI.Guide.paused())
      local routes = ui.spy(ns.Engine, "route")
      -- paused, the player took 4763 and walked to 966's objective (56, 26), a later step
      ns.Adapter.snapshot = function() return took4763(56, 26) end
      ns.UI.Guide.resumeLeveling()
      fake.flush()
      assert.is_false(ns.UI.Guide.paused())
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(0, routes.n)
      local t = ns.UI.Guide.target()
      assert.same({ 7003, "pickup", 40, 40 }, { t.questID, t.kind, t.x, t.y })
      assert.same({}, env.errors)
    end)

    it("after a Turn-in journey, Resume leveling guide resumes the plan's current step", function()
      load({ guide = true, state = g18(nil, nil, { [966] = { complete = true } }) })
      fake.flush()
      local p = A.plan(DARKSHORE)
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return took4763(39, 40.5) end
      ns.UI.Guide.resumeLeveling()
      fake.flush()
      assert.equal(p, A.plan(DARKSHORE))
      assert.equal(0, routes.n)
      local t = ns.UI.Guide.target()
      assert.same({ 7003, "pickup" }, { t.questID, t.kind })
      assert.same({}, env.errors)
    end)
  end)
end)

-- The review's I1 on the shipped data: a level up that changes only the recommended dungeon keeps
-- the plan. Duskwood (1431) at 19 and at 20 (Wailing Caverns, then The Deadmines): the route's
-- quests are the same, and the plan is not made again. Skipped without the data.
local H = require("spec.helpers.engine")
;(H.haveData() and describe or pending)("Following the plan on the shipped data: a dungeon-only level up", function()
  local DUSKWOOD = 1431

  local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
  end

  local function questSet(steps)
    local ids, seen = {}, {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if not seen[a[1]] then seen[a[1]] = true; ids[#ids + 1] = a[1] end
      end
    end
    table.sort(ids)
    return table.concat(ids, ",")
  end

  for _, case in ipairs({ { 19, 20 }, { 29, 30 } }) do
    it("Duskwood " .. case[1] .. " to " .. case[2] .. ": another dungeon, the same quests, the same plan", function()
      local ns, env, fake = ui.load({ noData = true, state = false, chardb = { settings = { guide = false } } })
      H.loadData(ns)
      local db = ns.DB.new(ns.Data)
      ns.Advisor.db = db
      local state
      ns.Adapter.snapshot = function() return copy(state) end
      local function at(level)
        state = { faction = "Alliance", raceMask = 1, classFile = "PALADIN", classMask = 2, level = level, xp = 0,
          xpMax = 1, mapID = DUSKWOOD, x = 50, y = 50, completed = {}, log = {}, ignored = {}, recordedXP = {},
          settings = { elite = true, dungeons = true } }
        ns.Advisor.compute()
        local p = ns.Advisor.plan(DUSKWOOD)
        fake.flush()
        return p, ns.Advisor.last.rec.dungeon and ns.Advisor.last.rec.dungeon.key
      end
      local p, before = at(case[1])
      assert.is_true(#p.steps > 0)
      local routes = ui.spy(ns.Engine, "route")
      local q, after = at(case[2])
      assert.are_not.equal(before, after)
      -- the route made now for the new level has the plan's quests
      local last = ns.Advisor.last
      local now = ns.Route.forZone(db, last.state, DUSKWOOD, ns.Candidates.build(db, last.state),
        { improve = false, dungeonKey = after })
      assert.equal(questSet(p.steps), questSet(now))
      assert.equal(p, q)
      assert.equal(1, routes.n) -- the comparison's route only
      assert.equal(p, (at(case[2])))
      assert.same({}, env.errors)
    end)
  end
end)

-- 0.9.0 Task 2f, the owner's case on the shipped data (on 0.8.1 in Stranglethorn: "I'm doing a
-- quest and suddenly it switches me to The Offense of Grom'gol, and I hadn't even finished the
-- quest I was doing, the one right next to me"). A Horde orc warrior in Stranglethorn Vale (1434)
-- at 46.5, 31.6 has Speaking with Nezzliok (585) in progress, its objective 1 (46.1, 32.3, 39 yd
-- away) left, and The Offense of Grom'gol (97386, level 44) in the log, its objectives at the
-- Mosh'Ogg Ogre Mount (three of them in one hub at 50.2, 28.6, 269 yd away). At 41 Offense is
-- orange and not on the route: the plan is on 585's objective. A kill takes the player to 42:
-- Offense joins the route, a re-plan, and its three objectives score 1.36 times 585's (the
-- re-plan went there until 0.9.0). Then a party member shares Pearl Diving (705, its objective in
-- Stranglethorn), another re-plan. Both keep 585's objective first. Skipped without the data.
;(H.haveData() and describe or pending)("Following the plan on the shipped data: the owner's Stranglethorn case (0.9.0 Task 2f)", function()
  local STV, NEZZLIOK, OFFENSE, PEARL = 1434, 585, 97386, 705

  local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
  end

  local function stepOf(steps, id, kind, index)
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id and a[2] == kind and (index == nil or a[3] == index) then return i end
      end
    end
    return nil
  end

  it("a level up and a quest accepted re-plan with 585's last objective kept first, done before Mosh'Ogg", function()
    local ns, env, fake = ui.load({ noData = true, state = false, chardb = { settings = { guide = false } } })
    H.loadData(ns)
    local db = ns.DB.new(ns.Data)
    ns.Advisor.db = db
    local state
    ns.Adapter.snapshot = function() return copy(state) end
    local function at(level, extraLog, done585)
      state = { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = level, xp = 0,
        xpMax = 1, mapID = STV, x = 46.5, y = 31.6,
        completed = { [581] = true, [582] = true, [584] = true, [568] = true, [569] = true },
        log = {
          [NEZZLIOK] = { complete = done585 == true, objectives = { { finished = done585 == true },
            { finished = true }, { finished = true } } },
          [OFFENSE] = { complete = false, objectives = { { finished = false }, { finished = false },
            { finished = false }, { finished = false } } },
        },
        ignored = {}, recordedXP = {}, settings = { elite = true, dungeons = true } }
      for id, e in pairs(extraLog or {}) do state.log[id] = e end
      ns.Advisor.compute()
      local p = ns.Advisor.plan(STV)
      fake.flush()
      return p
    end
    local function offenseFirst(steps)
      local first
      for i = 1, 4 do
        local s = stepOf(steps, OFFENSE, "objective", i)
        if s and (first == nil or s < first) then first = s end
      end
      return first
    end

    local p = at(41)
    assert.is_nil(offenseFirst(p.steps))
    assert.equal(1, stepOf(p.steps, NEZZLIOK, "objective", 1))
    -- 42: Offense joins the route, the plan is made again, 585's objective still first
    local q = at(42)
    assert.are_not.equal(p, q)
    assert.equal(1, stepOf(q.steps, NEZZLIOK, "objective", 1))
    assert.is_true(offenseFirst(q.steps) > 1)
    -- Pearl Diving shared: made again, the same step first
    local r = at(42, { [PEARL] = { complete = false } })
    assert.are_not.equal(q, r)
    assert.is_not_nil(stepOf(r.steps, PEARL, "objective"))
    assert.equal(1, stepOf(r.steps, NEZZLIOK, "objective", 1))
    assert.is_true(offenseFirst(r.steps) > 1)
    -- 585's objective done: the same plan goes on to its next step
    assert.equal(r, at(42, { [PEARL] = { complete = false } }, true))
    assert.equal(2, ns.UI.Model.route(r, ns.Advisor.last.state, db).current)
    assert.same({}, env.errors)
  end)
end)
