local H = require("spec.helpers.engine")
local synthetic = require("spec.helpers.synthetic")
local ns = H.load()
local db = ns.DB.new(H.data())
local S18, with, stepOf = H.states.S18, H.with, H.stepOf
local RouteImprove, Route, Candidates = ns.RouteImprove, ns.Route, ns.Candidates

-- The synthetic 7,000-quest world, built once on first use.
local bigDb
local function big()
  bigDb = bigDb or ns.DB.new(synthetic(7000, 50))
  return bigDb
end

local function st(x, ...)        -- one step on Darkshore at (x, 50); 1 unit = 60 yd
  local a, args = {}, { ... }
  for i = 1, #args, 2 do a[#a + 1] = { args[i], args[i + 1] } end
  return { mapID = 1439, x = x, y = 50, actions = a, counts = {}, xp = 0 }
end
local START = { 1439, 50, 50 }

-- RouteImprove.improve, with the route's length (yards) before and after added to its stats.
local function improved(d, input, start, opts)
  local steps, stats = RouteImprove.improve(d, input, start, opts)
  stats.before = RouteImprove.length(d, input, start)
  stats.after = RouteImprove.length(d, steps, start)
  return steps, stats
end

describe("RouteImprove", function()
  it("fixes the greedy zig-zag", function()
    -- step 1 (at the start) stays; 51, 53, 48 after it becomes 48, 51, 53
    local steps, stats = improved(db, { st(50, 9000, "turnin"), st(51, 9001, "turnin"), st(53, 9002, "turnin"),
      st(48, 9003, "turnin") }, START, {})
    assert.same({ 50, 48, 51, 53 }, { steps[1].x, steps[2].x, steps[3].x, steps[4].x })
    assert.near(480, stats.before, 0.1); assert.near(420, stats.after, 0.1)
  end)
  -- Instances found by comparing the improver with one that has 2-opt (or
  -- longer Or-opt runs) switched off: each is solved better only with the
  -- feature, so these fail if it stops working. Step 1 stays by default (0.6.1 Task 13), so each
  -- route starts with a step at the start point (turn-in 9000, order 0): the rest is the
  -- same problem as before, with the same lengths.
  local function pt(x, y, id)
    local s = st(x, id, "turnin"); s.y = y
    return s
  end
  local function route(spec, start) -- { {x, y}, ... } -> steps 9000 (at start), 9001, 9002, ...
    local out = { pt(start[2], start[3], 9000) }
    for i, p in ipairs(spec) do out[i + 1] = pt(p[1], p[2], 9000 + i) end
    return out
  end
  local function order(steps)
    local ids = {}
    for i, s in ipairs(steps) do ids[i] = s.actions[1][1] - 9000 end
    return ids
  end

  describe("2-opt and Or-opt", function()
    it("reverses a segment (2-opt)", function()
      local input = route({ { 51, 57 }, { 77, 13 }, { 38, 90 }, { 75, 75 }, { 44, 55 } }, { 1439, 80, 97 })
      local steps, stats = improved(db, input, { 1439, 80, 97 }, {})
      assert.same({ 0, 4, 3, 5, 1, 2 }, order(steps))
      assert.near(7454.3, stats.after, 0.5)
      assert.near(12908.1, stats.before, 0.5)
    end)

    it("moves a run of two steps (Or-opt)", function()
      local input = route({ { 12, 50 }, { 9, 71 }, { 78, 10 }, { 50, 60 }, { 3, 92 } }, { 1439, 30, 79 })
      local steps, stats = improved(db, input, { 1439, 30, 79 }, {})
      assert.near(8401.2, stats.after, 0.5)
      assert.same({ 0, 5, 2, 1, 4, 3 }, order(steps))
    end)

    it("moves a run of three steps (Or-opt)", function()
      local input = route({ { 28, 87 }, { 14, 55 }, { 69, 76 }, { 99, 0 }, { 61, 19 }, { 60, 30 } }, { 1439, 49, 64 })
      local steps, stats = improved(db, input, { 1439, 49, 64 }, {})
      assert.near(10925.7, stats.after, 0.5)
      assert.same({ 0, 2, 1, 3, 6, 5, 4 }, order(steps))
    end)

    it("never needs the length safety net", function()
      local input = route({ { 51, 57 }, { 77, 13 }, { 38, 90 }, { 75, 75 }, { 44, 55 } }, { 1439, 80, 97 })
      local _, stats = improved(db, input, { 1439, 80, 97 }, {})
      assert.is_nil(stats.reverted)
      assert.is_nil(stats.invalidInput)
    end)
  end)

  it("keeps a pickup before its turn-in", function()
    local steps = improved(db, { st(60, 9001, "pickup"), st(52, 9001, "turnin") }, START, {})
    assert.equals("pickup", steps[1].actions[1][2])
  end)
  it("keeps a chain's turn-in before the follow-up pickup", function()   -- 4763 needs 4762
    local steps = improved(db, { st(60, 4762, "turnin"), st(51, 4763, "pickup") }, START, {})
    assert.equals(4762, steps[1].actions[1][1])
  end)
  it("merges steps that end up at the same point", function()
    local steps = improved(db, { st(50, 9001, "pickup"), st(60, 9002, "turnin"), st(50, 9003, "turnin") }, START, {})
    assert.equals(2, #steps); assert.equals(2, #steps[1].actions)
  end)
  it("never moves step 1 by default: the kept step holds (0.6.1 Task 13)", function()
    -- from 50, going 48, 51, 53 would be shorter, but step 1 (51) is the route's choice
    local steps, stats = improved(db, { st(51, 9001, "turnin"), st(53, 9002, "turnin"), st(48, 9003, "turnin") }, START, {})
    assert.equals(51, steps[1].x)
    assert.is_true(stats.after <= stats.before)
  end)
  -- 0.9.0 Task 2f: a route with no kept step leaves step 1 to the optimizer too (opts.fixed = 0),
  -- the leg from the start counted; it starts at the step nearest to the start unless the free
  -- order is Tuning.ROUTE_FIRST_GAIN_S (60 s, 420 yd at 7 yd/s) or more faster.
  it("with opts.fixed = 0 moves step 1 too, the leg from the start counted, when that saves 60 s", function()
    -- from 50: 45 (300 yd, the nearest), 60 and 30; east first (60, 45, 30) is 2400 yd, the best
    -- from 45 is 3000 yd: 86 s
    local input = { st(45, 9001, "turnin"), st(60, 9002, "turnin"), st(30, 9003, "turnin") }
    local steps, stats = improved(db, input, START, { fixed = 0 })
    assert.same({ 60, 45, 30 }, { steps[1].x, steps[2].x, steps[3].x })
    assert.near(2400, stats.after, 0.1); assert.near(3000, stats.before, 0.1)
    assert.is_nil(stats.nearFirst)
    -- held (the default), 45 stays first
    assert.equals(45, improved(db, input, START, {})[1].x)
    -- job.free says whether step 1 may move
    assert.is_true(RouteImprove.job(db, input, START, { fixed = 0 }).free)
    assert.is_false(RouteImprove.job(db, input, START, {}).free)
    assert.is_false(RouteImprove.job(db, input, START, { fixed = 2 }).free)
  end)

  it("with opts.fixed = 0 starts at the nearest step when the free order saves under 60 s", function()
    -- from 50: 48, 51, 53 is 420 yd; from the nearest, 51 (60 yd): 51, 53, 48 is 480 yd (9 s more)
    local input = { st(53, 9002, "turnin"), st(48, 9003, "turnin"), st(51, 9001, "turnin") }
    local steps, stats = improved(db, input, START, { fixed = 0 })
    assert.same({ 51, 53, 48 }, { steps[1].x, steps[2].x, steps[3].x })
    assert.near(480, stats.after, 0.1)
    assert.is_true(stats.nearFirst)
  end)

  it("starts at the nearest step even when that is longer than the input route", function()
    -- the input 56, 48, 20 (2520 yd) is already the free order; from the nearest, 48 (120 yd):
    -- 48, 56, 20 is 2760 yd (34 s more), so that is the route; the length safety net allows it
    local input = { st(56, 9002, "turnin"), st(48, 9001, "turnin"), st(20, 9003, "turnin") }
    local steps, stats = improved(db, input, START, { fixed = 0 })
    assert.same({ 48, 56, 20 }, { steps[1].x, steps[2].x, steps[3].x })
    assert.near(2760, stats.after, 0.1); assert.near(2520, stats.before, 0.1)
    assert.is_true(stats.nearFirst)
    assert.is_nil(stats.reverted)
  end)
  -- 0.6.1 Task 14: the book's "Your route" shows the first Tuning.ROUTE_SHOWN_STEPS steps, so
  -- those keep the greedy's weighed order (opts.fixed); the improver shortens the rest.
  it("keeps the first opts.fixed steps in their order and shortens the rest", function()
    -- 50, 53, 48 stay; 49, 54, 47 after them become 47, 49, 54 (or the like): shorter
    local input = { st(50, 9001, "turnin"), st(53, 9002, "turnin"), st(48, 9003, "turnin"),
      st(54, 9004, "turnin"), st(47, 9005, "turnin"), st(49, 9006, "turnin") }
    local steps, stats = improved(db, input, START, { fixed = 3 })
    assert.same({ 50, 53, 48 }, { steps[1].x, steps[2].x, steps[3].x })
    assert.is_true(stats.after < stats.before)
    -- with step 1 only fixed (the default) the improver moves step 2 or 3 as well
    local free = improved(db, input, START, {})
    assert.are_not.same({ 53, 48 }, { free[2].x, free[3].x })
  end)
  it("with opts.fixed at or past the route's length leaves the order alone", function()
    local input = { st(50, 9001, "turnin"), st(53, 9002, "turnin"), st(48, 9003, "turnin"), st(52, 9004, "turnin") }
    local steps, stats = improved(db, input, START, { fixed = 8 })
    assert.same({ 50, 53, 48, 52 }, { steps[1].x, steps[2].x, steps[3].x, steps[4].x })
    assert.equals(stats.before, stats.after)
  end)
  -- 150 scattered turn-ins: far more moves to evaluate than the cap allows
  local function scattered()
    local rnd, input = H.rng(777), {}
    for i = 1, 150 do
      local s = st(rnd() * 100, 9000 + i, "turnin"); s.y = rnd() * 100
      input[i] = s
    end
    return input
  end
  it("stops at the time budget (Tuning.ROUTE_IMPROVE_MAX_MS in all)", function()
    -- a clock past the budget at every read: the search stops at its first check
    local t = 0
    local _, stats = improved(db, scattered(), START, { clock = function() t = t + 1000; return t end })
    local _, free = improved(db, scattered(), START, {})
    assert.is_true(stats.evaluated <= 100, "evaluated " .. stats.evaluated)
    assert.is_true(free.evaluated > 10 * stats.evaluated)
  end)
  describe("without a clock", function()
    it("still stops at the evaluated-move cap", function()
      local _, stats = improved(db, scattered(), START, {})
      assert.is_true(stats.evaluated <= ns.Tuning.ROUTE_IMPROVE_MAX_EVALUATED)
      -- the cap, not a local optimum, ended it
      assert.is_true(stats.evaluated > ns.Tuning.ROUTE_IMPROVE_MAX_EVALUATED - 1000)
    end)

    it("still improves the route before the cap stops it", function()
      local _, stats = improved(db, scattered(), START, {})
      assert.is_true(stats.moves > 0)
      assert.is_true(stats.after < stats.before)
    end)

    it("leaves a small route alone: the cap does not bite", function()
      local _, stats = improved(db, { st(51, 9001, "turnin"), st(53, 9002, "turnin"), st(48, 9003, "turnin") }, START, {})
      assert.is_true(stats.evaluated < ns.Tuning.ROUTE_IMPROVE_MAX_EVALUATED)
    end)
    -- Engine.route without a clock on the busiest synthetic zone: engine_spec's performance
    -- describe.
  end)
  -- 0.6.1 Task 6 (#29): on a dense zone the 2-opt scan spent the budget on its first rows and
  -- Or-opt never ran; most of what it evaluated were reversals the quest order rules out.
  -- spec/engine/route_improve_budget_spec.lua checks the shipped data against the old improver.
  describe("the budget on dense zones", function()
    it("does not evaluate moves the quest order rules out", function()
      -- a chain: pickup 9101, its turn-in, pickup 9102 (needs 9101), its turn-in, ...; every
      -- reversal and every run moved elsewhere would break the order
      local xs, input, deps = { 50, 80, 20, 90, 10, 70, 30, 60, 40, 55 }, {}, {}
      for i, x in ipairs(xs) do
        local q = 9101 + math.floor((i - 1) / 2)
        input[i] = st(x, q, i % 2 == 1 and "pickup" or "turnin")
        deps[q] = { all = q > 9101 and { q - 1 } or {}, any = {} }
      end
      local steps, stats = improved(db, input, START, { deps = deps })
      assert.equals(0, stats.tried)
      assert.equals(0, stats.moves)
      for i, x in ipairs(xs) do assert.equals(x, steps[i].x) end
    end)

    -- 20 quests, each a pickup, an objective and a turn-in, scattered: 60 steps
    local function triples()
      local rnd, input = H.rng(4242), {}
      for i = 1, 60 do
        local s = st(rnd() * 100, 8000 + math.floor((i - 1) / 3), ({ "pickup", "objective", "turnin" })[(i - 1) % 3 + 1])
        s.y = rnd() * 100
        input[i] = s
      end
      return input
    end

    it("runs Or-opt on a dense route within the in-game budget", function()
      -- the fake clock (0.5 ms per read, a read every 100 moves) allows about 12000 evaluated
      -- moves, the in-game 60 ms; the first 2-opt pass of 0.6.0 used to take them all
      local t = 0
      local steps, stats = improved(db, triples(), START, { clock = function() t = t + 0.5; return t end })
      assert.is_true(stats.evaluated <= 12100)
      assert.is_true(stats.orOptMoves > 0, "Or-opt moves: " .. tostring(stats.orOptMoves))
      assert.is_true(stats.after < 0.6 * stats.before, string.format("%.0f -> %.0f yd", stats.before, stats.after))
      for q = 8000, 8019 do
        assert.is_true(stepOf(steps, q, "pickup") < stepOf(steps, q, "objective"), "quest " .. q)
        assert.is_true(stepOf(steps, q, "objective") < stepOf(steps, q, "turnin"), "quest " .. q)
      end
    end)

    it("leaves a route nothing can shorten as it is", function()
      local steps, stats = improved(db, { st(50, 9001, "turnin"), st(51, 9002, "turnin"), st(52, 9003, "turnin") },
        START, {})
      assert.same({ 50, 51, 52 }, { steps[1].x, steps[2].x, steps[3].x })
      assert.equals(stats.before, stats.after)
    end)
  end)

  it("returns an empty list for an empty route", function()
    local steps, stats = improved(db, {}, START, {})
    assert.same({}, steps); assert.equals(0, stats.before)
  end)
  it("does not mutate its input", function()
    local input = { st(51, 9001, "turnin"), st(53, 9002, "turnin"), st(48, 9003, "turnin") }
    improved(db, input, START, {})
    assert.same({ 51, 53, 48 }, { input[1].x, input[2].x, input[3].x })
  end)
  -- {38, 41} is S18's own position (the fixture route). In the zone with no kept step the route
  -- starts at the ready step nearest to the player unless the free order is
  -- Tuning.ROUTE_FIRST_GAIN_S faster (0.9.0 Task 2f), so it may be up to that much longer than the
  -- greedy route (from 70, 70 it is).
  for _, p in ipairs({ { 38, 41 }, { 60, 20 }, { 45, 80 }, { 70, 70 }, { 20, 30 } }) do
    it("never lengthens the route from player position " .. p[1] .. "," .. p[2] .. " but to start beside it", function()
      local s = with(S18, { mapID = 1439, x = p[1], y = p[2] })
      local c = Candidates.build(db, s)
      local start = { 1439, p[1], p[2] }
      local greedy = Route.forZone(db, s, 1439, c, { improve = false })
      local better = Route.forZone(db, s, 1439, c, {})
      local allowed = ns.Tuning.ROUTE_FIRST_GAIN_S * ns.Tuning.JOURNEY.WALK_YDS
      assert.is_true(RouteImprove.length(db, better, start) < RouteImprove.length(db, greedy, start) + allowed)
      assert.is_true(stepOf(better, 4763, "pickup") <= stepOf(better, 4763, "objective"))
      assert.is_true(stepOf(better, 966, "objective") <= stepOf(better, 966, "turnin"))
      assert.is_true(stepOf(better, 4763, "objective") <= stepOf(better, 4763, "turnin"))
      assert.is_true(stepOf(better, 966, "turnin") <= stepOf(better, 967, "pickup"))
    end)
  end
  it("stops after Tuning.ROUTE_IMPROVE_MAX_KICKS kicks in a row find nothing shorter", function()
    local old = ns.Tuning.ROUTE_IMPROVE_MAX_KICKS
    finally(function() ns.Tuning.ROUTE_IMPROVE_MAX_KICKS = old end)
    ns.Tuning.ROUTE_IMPROVE_MAX_KICKS = 2
    -- the 2-opt case above: its first local optimum is the best there is
    local input = route({ { 51, 57 }, { 77, 13 }, { 38, 90 }, { 75, 75 }, { 44, 55 } }, { 1439, 80, 97 })
    local _, stats = improved(db, input, { 1439, 80, 97 }, {})
    assert.equals(2, stats.kicks)
    assert.near(7454.3, stats.after, 0.5)
  end)
  it("honours opts.deps with an already satisfied any", function()
    local input = { st(50, 7004, "turnin"), st(51, 7003, "pickup"), st(90, 965, "turnin"),
      st(91, 9001, "turnin"), st(95, 9002, "turnin"), st(92, 9003, "turnin") }
    local _, stats = improved(db, input, START, { deps = { [7003] = { all = {}, any = {} } } })
    assert.is_true(stats.moves > 0)
    assert.is_true(stats.after < stats.before)
  end)
  it("requires at least one any turn-in before the pickup", function()
    local input = { st(60, 9001, "turnin"), st(70, 9002, "turnin"), st(51, 9003, "pickup") }
    local steps = improved(db, input, START, { deps = { [9003] = { all = {}, any = { 9001, 9002 } } } })
    local first = math.min(stepOf(steps, 9001, "turnin"), stepOf(steps, 9002, "turnin"))
    assert.is_true(stepOf(steps, 9003, "pickup") > first)
  end)
  -- 1.1.0 final re-review: a short quest's objective of a shared item, the bags holding its own
  -- need, waits for the turn-ins of the quests served ahead of it (Route's waits)
  it("keeps an objective after the turn-ins it waits for (opts.waits), in slices as at once", function()
    -- 9002's objective (51) and turn-in (52) lie by the start, 9001's turn-in (80) far off
    local input = { st(50, 9000, "turnin"), st(80, 9001, "turnin"), st(51, 9002, "objective"),
      st(52, 9002, "turnin") }
    local function xs(steps)
      local out = {}
      for i, s in ipairs(steps) do out[i] = s.x end
      return out
    end
    assert.same({ 50, 51, 52, 80 }, xs((improved(db, input, START, {})))) -- free: it goes first
    local waits = { [9002] = { { after = { 9001 } } } }
    local steps = improved(db, input, START, { waits = waits })
    assert.same({ 50, 80, 51, 52 }, xs(steps))
    local job = RouteImprove.job(db, input, START, { waits = waits, sliceMoves = 1 }, true)
    local slices = 1
    while not job.run() do slices = slices + 1 end
    assert.is_true(slices > 1)
    assert.same(xs(steps), xs(job.result))
    -- step 1 free too
    assert.same({ 50, 80, 51, 52 }, xs((improved(db, input, START, { waits = waits, fixed = 0 }))))
  end)
  it("returns an invalid input unchanged and flags it", function()
    local input = { st(60, 9001, "turnin"), st(51, 9001, "pickup"), st(40, 9002, "turnin") }
    local steps, stats = improved(db, input, START, {})
    assert.is_true(stats.invalidInput)
    assert.same({ 60, 51, 40 }, { steps[1].x, steps[2].x, steps[3].x })
  end)
  it("does not mutate inputs when merging", function()
    local input = { st(50, 9001, "pickup"), st(60, 9002, "turnin"), st(50, 9003, "turnin") }
    input[1].counts = { pickup = 1 }
    improved(db, input, START, {})
    assert.equals(1, #input[1].actions)
    assert.same({ pickup = 1 }, input[1].counts)
    assert.is_nil(input[1].merged)
    assert.equals(3, #input)
  end)
  -- 0.9.0 Task 2b: the whole route is optimized; the steps the book shows no longer keep the
  -- greedy's order (0.6.1 Task 14 is superseded: Task 2c makes the guide follow the plan's order).
  -- Away from the player's zone step 1 is kept (the way there leads to it); in it, with no kept
  -- step, it is the optimizer's too (0.9.0 Task 2f), the leg from the player counted.
  it("Route.forZone optimizes the whole route: steps 2-8 change where that is shorter, step 1 only in the player's zone", function()
    local changed, checked = 0, 0
    local c = Candidates.build(big(), S18)
    for _, id in ipairs(big():zoneIDs()) do
      local greedy = Route.forZone(big(), S18, id, c, { improve = false })
      if #greedy > 10 then
        local better = Route.forZone(big(), S18, id, c, {})
        local start = id == S18.mapID and { id, S18.x, S18.y } or nil
        if not start then
          assert.same({ greedy[1].x, greedy[1].y, greedy[1].actions }, { better[1].x, better[1].y, better[1].actions },
            "zone " .. id .. " step 1")
        end
        assert.is_true(RouteImprove.length(big(), better, start) <= RouteImprove.length(big(), greedy, start) + 1e-6)
        for i = 2, 8 do
          if better[i].x ~= greedy[i].x or better[i].y ~= greedy[i].y then changed = changed + 1; break end
        end
        checked = checked + 1
      end
    end
    assert.is_true(checked > 0)
    assert.is_true(changed > 0)
  end)
  it("Route.forZone passes the clock through: one past the budget at every read stops the improver early", function()
    local id = H.busiestZone(big())
    local c = Candidates.build(big(), S18)
    local t = 0
    local hurried = Route.forZone(big(), S18, id, c, { clock = function() t = t + 1000; return t end })
    local free = Route.forZone(big(), S18, id, c, {})
    local greedy = Route.forZone(big(), S18, id, c, { improve = false })
    local hurriedYd = RouteImprove.length(big(), hurried)
    assert.is_true(hurriedYd > RouteImprove.length(big(), free))
    assert.is_true(hurriedYd <= RouteImprove.length(big(), greedy))
  end)

  -- Only the call shows Route's dependency data: the hook records each call's opts, and busted's
  -- finally puts the real function back even when the test fails.
  it("Route.forZone passes its dependency data to the improver: a chain-extended follow-up's", function()
    local improve, seen = RouteImprove.improve, {}
    RouteImprove.improve = function(d, steps, start, opts)
      seen[#seen + 1] = opts
      return improve(d, steps, start, opts)
    end
    finally(function() RouteImprove.improve = improve end)
    Route.forZone(db, S18, 1439, Candidates.build(db, S18), {})
    assert.equals(1, #seen)
    -- 967 joins the route once 966 is turned in there (Route's chain extension)
    assert.same({ [967] = { all = { 966 }, any = {} } }, seen[1].deps)
  end)
  it("does not lengthen the stale-tail repro", function()
    local function pt(x, y) local s = st(x, 9001, "turnin"); s.y = y; return s end
    -- step 1 at the start point stays (0.6.1 Task 13): the rest is the old repro
    local input = { pt(46, 89), pt(21.0, 7.3), pt(22.3, 77.4), pt(4.6, 89.1), pt(5.8, 73.8) }
    input[1].actions = { { 9000, "turnin" } }
    input[3].actions = { { 9002, "turnin" } }; input[4].actions = { { 9003, "turnin" } }
    input[5].actions = { { 9004, "turnin" } }
    local _, stats = improved(db, input, { 1439, 46, 89 }, {})
    assert.is_true(stats.after < stats.before)
    assert.near(6084.6, stats.after, 0.5)
  end)
  -- Seeded random routes of 4-12 scattered turn-ins. Assertions are
  -- unconditional; `withStart` decides only whether the route has a start.
  local function randomRoutes(seed, count, withStart)
    local rnd = H.rng(seed)
    local routes = {}
    for r = 1, count do
      local n = 4 + math.floor(rnd() * 9)
      local input = {}
      for i = 1, n do input[i] = pt(rnd() * 100, rnd() * 100, 9000 + i) end
      local start = nil
      if withStart then start = { 1439, rnd() * 100, rnd() * 100 } end
      routes[r] = { input = input, start = start, n = n }
    end
    return routes
  end
  local function tally(steps)
    local count = {}
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do count[a[1]] = (count[a[1]] or 0) + 1 end
    end
    return count
  end
  local function onceEach(n)
    local want = {}
    for i = 1, n do want[9000 + i] = 1 end
    return want
  end

  for _, withStart in ipairs({ true, false }) do
    it("never lengthens random routes and keeps every action (fuzz, start " .. tostring(withStart) .. ")", function()
      local gained = 0
      for _, r in ipairs(randomRoutes(12345, 100, withStart)) do
        local out, stats = improved(db, r.input, r.start, {})
        assert.is_true(stats.after <= stats.before + 1e-6)
        assert.is_nil(stats.reverted)
        assert.is_nil(stats.invalidInput)
        assert.same(onceEach(r.n), tally(out))
        assert.same({ r.input[1].x, r.input[1].y, r.input[1].actions[1] }, { out[1].x, out[1].y, out[1].actions[1] })
        gained = gained + (stats.before - stats.after)
      end
      -- an improver that did nothing would pass the checks above
      assert.is_true(gained > 0)
    end)
  end

  -- 0.9.0 Task 2f: the search frees step 1 only after it has done all it does with step 1 held,
  -- so the free order is never longer than the one with step 1 held; the route then starts at the
  -- nearest step unless that costs Tuning.ROUTE_FIRST_GAIN_S or more. So it is never more than that
  -- slower than with step 1 held, and often faster.
  it("with step 1 free is never 60 s slower than with step 1 held, and often faster (fuzz)", function()
    local yd = ns.Tuning.ROUTE_FIRST_GAIN_S * ns.Tuning.JOURNEY.WALK_YDS
    local shorter, near = 0, 0
    for _, r in ipairs(randomRoutes(4242, 100, true)) do
      local held = improved(db, r.input, r.start, {})
      local out, stats = improved(db, r.input, r.start, { fixed = 0 })
      local heldYd, freeYd = RouteImprove.length(db, held, r.start), RouteImprove.length(db, out, r.start)
      assert.is_true(freeYd < heldYd + yd)
      assert.is_nil(stats.reverted)
      assert.same(onceEach(r.n), tally(out))
      if freeYd < heldYd - 1 then shorter = shorter + 1 end
      if stats.nearFirst then near = near + 1 end
    end
    assert.is_true(shorter > 0)
    assert.is_true(near > 0)
  end)
end)
