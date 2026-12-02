-- The zone route optimized for the time to clear the zone (0.9.0 Task 2b): the whole route, step
-- 1 kept; objectives at one area done in one visit when they are ready together; a chain's
-- return visit next to the area visit; the search in slices (in game, one per frame) with the
-- same result; deterministic.
local H = require("spec.helpers.engine")
local ns = H.load()
local RouteImprove, Route, Candidates = ns.RouteImprove, ns.Route, ns.Candidates

-- One step at (x, y) on Darkshore (1439: 6000 x 4000 yd, so 1 unit is 60 yd across, 40 yd down)
-- with the actions given as questID, kind, questID, kind, ...
local function at(x, y, ...)
  local a, args = {}, { ... }
  for i = 1, #args, 2 do a[#a + 1] = { args[i], args[i + 1] } end
  return { mapID = 1439, x = x, y = y, actions = a, counts = {}, xp = 0 }
end

local function stepOf(steps, id, kind) return H.stepOf(steps, id, kind) end

-- How many steps stand at (x, y).
local function visits(steps, x, y)
  local n = 0
  for _, s in ipairs(steps) do
    if s.x == x and s.y == y then n = n + 1 end
  end
  return n
end

local function signature(steps)
  local parts = {}
  for i, s in ipairs(steps) do
    local acts = {}
    for _, a in ipairs(s.actions) do acts[#acts + 1] = a[1] .. ":" .. a[2] .. ":" .. tostring(a[3]) end
    parts[i] = string.format("%s,%.3f,%.3f[%s]%d", tostring(s.mapID), s.x, s.y, table.concat(acts, " "), s.xp or 0)
  end
  return table.concat(parts, " ")
end

describe("Zone route optimizer (0.9.0 Task 2b)", function()
  local db = ns.DB.new(H.data())

  -- A hub at 20,50 gives 9201 and its follow-up 9203; a camp 720 yd east gives 9202; all three
  -- are done at the area 1200 yd south of the hub and turned in where they were given. The player
  -- stands at the hub. The greedy goes hub, area, hub, area, hub for the chain and only then to
  -- the camp, and to the area a third time for 9202 (8319 yd). The best route takes 9202 at the
  -- camp on the way and does its objective in the same visit to the area as another one: 6439 yd.
  local HUB, AREA, CAMP = { 20, 50 }, { 20, 80 }, { 32, 50 }
  local function quest(name, giver, point, prereq)
    return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil,
      { 1, 3001, 1439, giver[1], giver[2] }, { 1, 3001, 1439, giver[1], giver[2] }, { { 1439, point[1], point[2], 1 } },
      "Kill 10 beasts.", nil, nil, 1000, 1, prereq, nil, nil, nil, nil, nil, nil, { { 1, 501, "Beast", 10 } } }
  end
  local function layout()
    local data = H.data()
    data.quests = {
      [9201] = quest("Hub quest", HUB, AREA),
      [9202] = quest("Camp quest", CAMP, AREA),
      [9203] = quest("Hub follow-up", HUB, AREA, { all = { 9201 } }),
    }
    local d = ns.DB.new(data)
    local s = H.with(H.states.S18, { x = HUB[1], y = HUB[2], completed = {}, log = {} })
    return d, s, Candidates.build(d, s)
  end

  describe("on a hub, an area and a camp with a chain", function()
    it("optimizes the whole route: an order of steps 2-8 changes when that saves time", function()
      local d, s, c = layout()
      local greedy = Route.forZone(d, s, 1439, c, { improve = false })
      local best = Route.forZone(d, s, 1439, c, {})
      assert.equals(8, #greedy)
      assert.near(8319, RouteImprove.length(d, greedy, { 1439, HUB[1], HUB[2] }), 1)
      assert.near(6439, RouteImprove.length(d, best, { 1439, HUB[1], HUB[2] }), 1)
      -- step 1 is the greedy's (the guide's target): 9201 at the hub
      assert.same({ HUB[1], HUB[2], { { 9201, "pickup" } } }, { best[1].x, best[1].y, best[1].actions })
      local differ = false
      for i = 2, 8 do
        if not best[i] or best[i].x ~= greedy[i].x or best[i].y ~= greedy[i].y then differ = true end
      end
      assert.is_true(differ)
    end)

    it("does objectives at the area in one visit when they are ready together, the chain's return next to it", function()
      local d, s, c = layout()
      local best = Route.forZone(d, s, 1439, c, {})
      -- the area twice (the greedy: three times), the hub three times, the camp twice
      assert.equals(2, visits(best, AREA[1], AREA[2]))
      assert.equals(3, visits(best, HUB[1], HUB[2]))
      local o2 = stepOf(best, 9202, "objective")
      assert.is_true(o2 == stepOf(best, 9201, "objective") or o2 == stepOf(best, 9203, "objective"))
      -- back at the hub right after 9201's area visit: its turn-in and the follow-up's pickup
      assert.equals(stepOf(best, 9201, "objective") + 1, stepOf(best, 9201, "turnin"))
      assert.equals(stepOf(best, 9201, "turnin"), stepOf(best, 9203, "pickup"))
      -- the order rules
      for _, id in ipairs({ 9201, 9202, 9203 }) do
        assert.is_true(stepOf(best, id, "pickup") < stepOf(best, id, "objective"))
        assert.is_true(stepOf(best, id, "objective") < stepOf(best, id, "turnin"))
      end
    end)

    it("gives each step the XP of its turn-ins", function()
      local d, s, c = layout()
      local best = Route.forZone(d, s, 1439, c, {})
      local xp = ns.XP.estimate(d:quest(9201), s.level, s.recordedXP)
      assert.is_true(xp > 0)
      for _, step in ipairs(best) do
        local want = 0
        for _, a in ipairs(step.actions) do
          if a[2] == "turnin" then want = want + ns.XP.estimate(d:quest(a[1]), s.level, s.recordedXP) end
        end
        assert.equals(want, step.xp)
      end
    end)
  end)

  describe("regroups actions between visits of one hub", function()
    -- H 50,50 (the start), A 50,80 (1200 yd south). 9002's objective at A could be done in the
    -- first visit there with 9001's: both are picked up at step 1. Its visit with 9003's (the
    -- follow-up of 9001, picked up at the hub's return) cannot move: only the action can.
    it("does objectives at one area in one visit when they are ready together (a chain's return at the hub)", function()
      local input = {
        at(50, 50, 9001, "pickup", 9002, "pickup"),
        at(50, 80, 9001, "objective"),
        at(50, 50, 9001, "turnin", 9003, "pickup"),
        at(50, 80, 9002, "objective", 9003, "objective"),
        at(50, 50, 9002, "turnin", 9003, "turnin"),
      }
      local deps = { [9003] = { all = { 9001 }, any = {} } }
      local steps = RouteImprove.improve(db, input, { 1439, 50, 50 }, { deps = deps })
      assert.equals(stepOf(steps, 9001, "objective"), stepOf(steps, 9002, "objective"))
      -- 9002 turned in at the chain's return visit, with 9001's turn-in and 9003's pickup
      assert.equals(stepOf(steps, 9001, "turnin"), stepOf(steps, 9002, "turnin"))
      assert.equals(stepOf(steps, 9001, "turnin"), stepOf(steps, 9003, "pickup"))
      assert.equals(5, #steps)
      assert.is_true(RouteImprove.length(db, steps, { 1439, 50, 50 }) <= RouteImprove.length(db, input, { 1439, 50, 50 }) + 1e-6)
      -- the input is not changed
      assert.same({ { 9002, "objective" }, { 9003, "objective" } }, input[4].actions)
    end)

    -- X 50,50 (the start), B 80,50, A 50,80, C 20,50. Step 3 at X picks up 9002 (ready from the
    -- start: it joins step 1) and 9006 (the follow-up of 9005, turned in at B in step 2). As it
    -- comes, the step cannot move past 9002's objective at A; once 9002's pickup has joined step
    -- 1 it can, and X needs one visit fewer.
    it("needs one visit of a hub fewer once an action has joined the hub's earlier visit", function()
      local input = {
        at(50, 50, 9001, "pickup"),
        at(80, 50, 9005, "objective", 9005, "turnin"),
        at(50, 50, 9002, "pickup", 9006, "pickup"),
        at(50, 80, 9001, "objective", 9002, "objective"),
        at(50, 50, 9001, "turnin", 9002, "turnin"),
        at(20, 50, 9006, "objective"),
        at(50, 50, 9006, "turnin"),
      }
      local deps = { [9006] = { all = { 9005 }, any = {} } }
      local steps = RouteImprove.improve(db, input, { 1439, 50, 50 }, { deps = deps })
      assert.near(9600, RouteImprove.length(db, input, { 1439, 50, 50 }), 1)
      assert.near(8763, RouteImprove.length(db, steps, { 1439, 50, 50 }), 1)
      assert.equals(4, visits(input, 50, 50))
      assert.equals(3, visits(steps, 50, 50))
      assert.equals(1, stepOf(steps, 9002, "pickup"))
      assert.is_true(stepOf(steps, 9005, "turnin") < stepOf(steps, 9006, "pickup"))
    end)

    it("keeps step 1's point and the order rules while it regroups", function()
      local input = {
        at(50, 50, 9001, "pickup"),
        at(50, 80, 9001, "objective"),
        at(30, 50, 9002, "pickup"),
        at(50, 50, 9001, "turnin"),
        at(50, 80, 9002, "objective"),
        at(30, 50, 9002, "turnin"),
      }
      local steps = RouteImprove.improve(db, input, { 1439, 50, 50 }, {})
      assert.same({ 50, 50 }, { steps[1].x, steps[1].y })
      for _, id in ipairs({ 9001, 9002 }) do
        assert.is_true(stepOf(steps, id, "pickup") < stepOf(steps, id, "objective"))
        assert.is_true(stepOf(steps, id, "objective") < stepOf(steps, id, "turnin"))
      end
    end)
  end)

  describe("in slices", function()
    -- 20 quests, each a pickup, an objective and a turn-in, scattered: 60 steps
    local function triples()
      local rnd, input = H.rng(4242), {}
      for i = 1, 60 do
        local s = at(rnd() * 100, rnd() * 100, 8000 + math.floor((i - 1) / 3), ({ "pickup", "objective", "turnin" })[(i - 1) % 3 + 1])
        input[i] = s
      end
      return input
    end

    it("makes exactly the unsliced search's route, no slice past its moves", function()
      local whole, wholeStats = RouteImprove.improve(db, triples(), { 1439, 50, 50 }, {})
      local job = RouteImprove.job(db, triples(), { 1439, 50, 50 }, { sliceMoves = 1000 }, true)
      local runs = 0
      while not job.run() do runs = runs + 1 end
      assert.is_true(runs > 5)
      assert.equals(signature(whole), signature(job.result))
      assert.equals(wholeStats.evaluated, job.stats.evaluated)
      assert.equals(runs + 1, job.stats.slices)
      assert.is_true(job.stats.largestSlice <= 1000, "largest slice " .. job.stats.largestSlice)
      assert.is_true(job.run()) -- done stays done
    end)

    it("with a clock pauses after Tuning.ROUTE_IMPROVE_SLICE_MS and stops at ROUTE_IMPROVE_MAX_MS in all", function()
      local T = ns.Tuning
      local t = 0
      local clock = function() t = t + 0.05; return t end -- 0.05 ms per read: a read every 100 moves
      local job = RouteImprove.job(db, triples(), { 1439, 50, 50 }, { clock = clock }, true)
      local runs = 0
      while not job.run() do
        runs = runs + 1
        t = t + 1000 -- the frames between the slices do not count
      end
      assert.is_true(runs >= 2)
      assert.is_true(job.stats.longestSliceMs <= T.ROUTE_IMPROVE_SLICE_MS + 0.1, job.stats.longestSliceMs)
      assert.is_true(job.stats.usedMs <= T.ROUTE_IMPROVE_MAX_MS + 0.1, job.stats.usedMs)
    end)

    it("a job whose search breaks throws its error once and gives the input back", function()
      local input = triples()
      local job = RouteImprove.job(db, input, { 1439, 50, 50 }, { sliceMoves = 1000 }, true)
      local distance = ns.Geo.distance
      ns.Geo.distance = function() error("boom") end
      local ok, err = pcall(job.run)
      ns.Geo.distance = distance
      assert.is_false(ok)
      assert.matches("boom", err)
      assert.is_true(job.done)
      assert.equals(err, job.error)
      assert.equals(#input, #job.result)
      for i = 1, #input do assert.equals(input[i], job.result[i]) end
      assert.is_true(job.run()) -- done, and no second error
    end)

    it("a job whose search breaks after its first slice gives the input back through its finish", function()
      local input = triples()
      local job = RouteImprove.job(db, input, { 1439, 50, 50 }, { sliceMoves = 1000 }, true)
      assert.is_false(job.run())
      -- the next distance the search asks for throws; the ones after (the finish's) do not
      local distance, calls = ns.Geo.distance, 0
      ns.Geo.distance = function(...)
        calls = calls + 1
        if calls == 1 then error("boom") end
        return distance(...)
      end
      local ok, err = pcall(job.run)
      ns.Geo.distance = distance
      assert.is_false(ok)
      assert.matches("boom", err)
      assert.is_true(job.done)
      assert.equals(#input, #job.result)
      assert.is_true(job.run())
    end)
  end)

  -- 0.9.0 Task 2b fix 3: the search keeps a few search states and reuses their tables for every
  -- restart, kick and rebatch, so it makes little garbage while it runs. The version reviewed
  -- made 0.85-1 MB per job on these zones (2.5-4.2 MB on Riverglades 43). Counted with the JIT
  -- off: LuaJIT's trace compiler keeps its own objects in the same count, and WoW has no JIT.
  it("reuses its search states: under 400 KB of garbage while a job runs, at most 4 states", function()
    local synthetic = require("spec.helpers.synthetic")
    local big = ns.DB.new(synthetic(7000, 50))
    local S18 = H.states.S18
    local c = Candidates.build(big, S18)
    local jitOn = jit and jit.status()
    if jitOn then jit.off() end
    finally(function()
      collectgarbage("restart")
      if jitOn then jit.on() end
    end)
    local checked = 0
    for _, id in ipairs(big:zoneIDs()) do
      local steps, job = Route.forZone(big, S18, id, c, { sliced = true })
      if job and #steps > 30 then
        collectgarbage("collect"); collectgarbage("stop")
        local k0 = collectgarbage("count")
        while not job.run() do end
        local kb = collectgarbage("count") - k0
        collectgarbage("restart")
        assert.is_true(kb < 400, string.format("zone %d (%d steps): %.0f KB", id, #steps, kb))
        assert.is_true(job.stats.states <= 4, "zone " .. id .. ": " .. job.stats.states .. " states")
        checked = checked + 1
      end
    end
    assert.is_true(checked >= 5)
  end)

  it("is deterministic: the same input gives the same route", function()
    local d, s, c = layout()
    assert.equals(signature(Route.forZone(d, s, 1439, c, {})), signature(Route.forZone(d, s, 1439, c, {})))
    local S18 = H.states.S18
    local c18 = Candidates.build(db, S18)
    assert.equals(signature(Route.forZone(db, S18, 1439, c18, {})), signature(Route.forZone(db, S18, 1439, c18, {})))
  end)

  it("Route.forZone sliced: the greedy route at once and the job that optimizes it", function()
    local d, s, c = layout()
    local steps, job = Route.forZone(d, s, 1439, c, { sliced = true })
    assert.equals(signature(Route.forZone(d, s, 1439, c, { improve = false })), signature(steps))
    assert.is_table(job)
    while not job.run() do end
    assert.equals(signature(Route.forZone(d, s, 1439, c, {})), signature(job.result))
  end)

  it("shares its cost model with the route evaluator: run speed and seconds per action", function()
    local T = ns.Tuning
    local steps = { at(50, 50, 9001, "pickup"), at(60, 50, 9001, "objective", 9002, "pickup") }
    -- 600 yd at JOURNEY.WALK_YDS, 3 actions at ROUTE_ACTION_S
    assert.near(600 / T.JOURNEY.WALK_YDS + 3 * T.ROUTE_ACTION_S, H.seconds(ns, db, steps, { 1439, 50, 50 }), 1e-6)
    assert.near(60, RouteImprove.legSeconds(db, { 1439, 50, 50 }, { 1439, 60, 50 }, { speed = 10 }), 1e-6)
  end)
end)
