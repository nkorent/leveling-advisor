-- Timed quests (1.1.0, the owner's report of 2026-12-03: "it told me to take a timed quest with
-- a 2-hour limit, and then it did not take me to do it first, it sent me around"). Once a timed
-- quest is taken, its actions are done one after the other: its objectives, then its turn-in, with
-- nothing else in between but the actions at the same hub as one of its steps and the steps the
-- way passes within Tuning.ROUTE_NEAR_YD (Route.timed). The client's timer is read for the quests
-- in the log (the log entry's timeLeft, Core/Adapter.lua); no data source says which quests are
-- timed before they are taken.
local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.data())
local S18, with, stepOf = H.states.S18, H.with, H.stepOf
local Candidates, Route = ns.Candidates, ns.Route

local DARKSHORE = 1439 -- 6000 x 4000 yd in the fixture

local function step(x, y, ...)
  local s = { mapID = DARKSHORE, x = x, y = y, actions = {}, counts = { pickup = 0, objective = 0, turnin = 0 }, xp = 0 }
  for i, a in ipairs({ ... }) do
    s.actions[i] = a
    s.counts[a[2]] = s.counts[a[2]] + 1
  end
  return s
end

-- The steps as lists of "id:kind".
local function labels(steps)
  local out = {}
  for i, s in ipairs(steps) do
    local l = {}
    for j, a in ipairs(s.actions) do l[j] = a[1] .. ":" .. a[2] end
    out[i] = l
  end
  return out
end

-- The state with the log's timed quests: { [questID] = seconds left }.
local function timedState(base, left)
  local log = {}
  for id, e in pairs(base.log or {}) do log[id] = e end
  for id, s in pairs(left) do
    local e = {}
    for k, v in pairs(log[id] or { complete = false }) do e[k] = v end
    e.timeLeft = s
    log[id] = e
  end
  return with(base, { log = log })
end

local function route(state, opts)
  return Route.forZone(db, state, DARKSHORE, Candidates.build(db, state), opts or {})
end

describe("Route.timedOf", function()
  it("lists the log's quests with time left, the least left first", function()
    local s = timedState(S18, { [966] = 1800, [4730] = 600 })
    assert.same({ { id = 4730, left = 600 }, { id = 966, left = 1800 } }, Route.timedOf(s))
  end)

  it("is nil without a timer: no time left, none readable, or none left", function()
    assert.is_nil(Route.timedOf(S18))
    assert.is_nil(Route.timedOf(timedState(S18, { [966] = 0 })))
    assert.is_nil(Route.timedOf(timedState(S18, { [966] = "1800" })))
    assert.is_nil(Route.timedOf(with(S18, { log = "secret" })))
    assert.is_nil(Route.timedOf(nil))
  end)

  -- 1.2.0 Task 1: a shared item waits for no other quest's turn-in
  it("lists a quest with a shared item like any other", function()
    local s = timedState(S18, { [966] = 1800 })
    s.log[966].shared = { { itemID = 1, index = 1, have = 3, need = 10, quests = 2 } }
    assert.same({ { id = 966, left = 1800 } }, Route.timedOf(s))
  end)
end)

describe("Route.timed", function()
  -- T (9001) is picked up at step 2 (40, 40); its objective is at step 4 (50, 35) and its turn-in
  -- back at 40, 40 (step 6, with 9200's objective and 9400's pickup there). Step 3 (60, 20) is far
  -- off the way; step 5 (45, 37.5) lies on the way from the objective back to the turn-in.
  local function sample()
    return {
      step(38, 41, { 9100, "pickup" }),
      step(40, 40, { 9001, "pickup" }),
      step(60, 20, { 9200, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }),
      step(45, 37.5, { 9300, "pickup" }),
      step(40, 40, { 9001, "turnin" }, { 9200, "objective", 1 }, { 9400, "pickup" }),
      step(30, 30, { 9200, "turnin" }, { 9300, "objective" }),
    }
  end
  local T = { { id = 9001, left = 1800 } }

  it("a timed quest picked up mid-route: its objectives and turn-in follow its pickup at once", function()
    -- taken at step 2, the route on step 3 now (a plan's current step)
    local steps = sample()
    local out, last = Route.timed(db, steps, T, 3)
    assert.same({
      { "9100:pickup" },
      { "9001:pickup" },
      { "9001:objective" },
      { "9300:pickup" }, -- on the way back
      { "9001:turnin", "9400:pickup" }, -- the same hub
      { "9200:pickup" }, -- off the way: after the turn-in
      { "9200:objective" }, -- its pickup went after the turn-in: it goes too, at its own place
      { "9200:turnin", "9300:objective" },
    }, labels(out))
    assert.equal(5, last) -- the timed quest's last step: the improver holds the steps up to it
    -- the steps that stay whole are the same tables; a split one is two copies at its place
    assert.equal(steps[1], out[1])
    assert.equal(steps[2], out[2])
    assert.equal(steps[4], out[3])
    assert.equal(steps[5], out[4])
    assert.equal(steps[3], out[6])
    assert.equal(steps[7], out[8])
    assert.same({ 40, 40 }, { out[5].x, out[5].y })
    assert.same({ 40, 40 }, { out[7].x, out[7].y })
    assert.same({ pickup = 1, objective = 0, turnin = 1 }, out[5].counts)
    assert.same({ pickup = 0, objective = 1, turnin = 0 }, out[7].counts)
    -- the input is left as it was
    assert.same({ "9001:turnin", "9200:objective", "9400:pickup" }, labels(steps)[6])
  end)

  it("gives the same list back when the order keeps the rule already", function()
    local out = Route.timed(db, sample(), T, 3)
    for fixed = 2, 5 do
      local again, last = Route.timed(db, out, T, fixed)
      assert.equal(out, again)
      assert.equal(5, last)
    end
  end)

  it("the quest's pickup after the steps held: they stay, then its actions (picked up out of order)", function()
    -- in the log, its pickup planned at step 2 but taken already; the plan is on step 1
    local steps = sample()
    local out = Route.timed(db, steps, T, 1)
    assert.same({ "9100:pickup" }, labels(out)[1])
    assert.same({ "9001:pickup" }, labels(out)[2])
    assert.same({ "9001:objective" }, labels(out)[3])
  end)

  it("a quest in the log (no pickup in the steps): its actions right after the held steps", function()
    local steps = {
      step(38, 41, { 9100, "pickup" }),
      step(60, 20, { 9200, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }),
      step(70, 10, { 9300, "pickup" }),
      step(40, 40, { 9001, "turnin" }),
    }
    local out, last = Route.timed(db, steps, T, 1)
    assert.same({ { "9100:pickup" }, { "9001:objective" }, { "9001:turnin" }, { "9200:pickup" }, { "9300:pickup" } },
      labels(out))
    assert.equal(3, last)
    -- nothing held: the timed quest first of all
    out, last = Route.timed(db, steps, T, 0)
    assert.same({ "9001:objective" }, labels(out)[1])
    assert.same({ "9001:turnin" }, labels(out)[2])
    assert.equal(2, last)
  end)

  it("two timed quests: the one with less time left first, the other right after its turn-in", function()
    local steps = {
      step(50, 35, { 9001, "objective", 1 }),
      step(20, 60, { 9002, "objective", 1 }),
      step(40, 40, { 9001, "turnin" }),
      step(80, 80, { 9300, "pickup" }),
      step(25, 65, { 9002, "turnin" }),
    }
    local out, last = Route.timed(db, steps, { { id = 9002, left = 600 }, { id = 9001, left = 1800 } }, 0)
    assert.same({ { "9002:objective" }, { "9002:turnin" }, { "9001:objective" }, { "9001:turnin" }, { "9300:pickup" } },
      labels(out))
    assert.equal(4, last)
  end)

  it("a chain follow-up whose prerequisite's turn-in goes after the block goes with it", function()
    -- 966's turn-in is off the way; 967 (needs 966) is picked up at a step on the way
    local steps = {
      step(40, 40, { 9001, "pickup" }),
      step(80, 10, { 966, "turnin" }),
      step(45, 37.5, { 967, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }),
    }
    local out = Route.timed(db, steps, T, 0)
    assert.same({ { "9001:pickup" }, { "9001:objective" }, { "966:turnin" }, { "967:pickup" } }, labels(out))
  end)

  -- 1.2.0 Task 1: a shared item's objective waits for no other quest's turn-in: on the way, it stays
  it("an objective on the way stays in the block, though another quest's turn-in goes after it", function()
    local steps = {
      step(40, 40, { 9001, "pickup" }),
      step(80, 10, { 9200, "turnin" }),
      step(45, 37.5, { 9500, "objective", 1 }),
      step(50, 35, { 9001, "objective", 1 }),
    }
    local out = Route.timed(db, steps, T, 0)
    assert.same({ { "9001:pickup" }, { "9500:objective" }, { "9001:objective" }, { "9200:turnin" } }, labels(out))
  end)

  it("judges the first steps by the way from the start when nothing is held", function()
    local steps = {
      step(44, 38, { 9100, "pickup" }), -- on the way from the start (38, 41) to the objective
      step(20, 80, { 9200, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }),
      step(40, 40, { 9001, "turnin" }),
    }
    local out = Route.timed(db, steps, T, 0, { DARKSHORE, 38, 41 })
    assert.same({ { "9100:pickup" }, { "9001:objective" }, { "9001:turnin" }, { "9200:pickup" } }, labels(out))
    -- without a start only a step within reach of the quest's first step stays
    out = Route.timed(db, steps, T, 0)
    assert.same({ { "9001:objective" }, { "9001:turnin" }, { "9100:pickup" }, { "9200:pickup" } }, labels(out))
  end)

  it("prices the split steps' XP at `priced`", function()
    -- 4730's turn-in (880 XP at level 17, 18 here) stays at the timed quest's turn-in hub;
    -- 1000's turn-in goes after it (its pickup is off the way)
    local steps = {
      step(40, 40, { 9001, "pickup" }),
      step(80, 10, { 1000, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }),
      step(40, 40, { 9001, "turnin" }, { 4730, "turnin" }, { 1000, "turnin" }),
    }
    local out = Route.timed(db, steps, T, 0, nil, S18)
    local xp = ns.XP.estimate(db:quest(4730), 18, {})
    assert.equal(xp, out[3].xp)
    assert.equal(ns.XP.estimate(db:quest(1000), 18, {}), out[5].xp)
  end)
end)

describe("Route.forZone with a timed quest in the log", function()
  -- S18: 966 in progress (its objective at 56, 26 and turn-in at 55, 24.9), 4730 complete. The
  -- greedy route without a timer does 966 at step 5.
  it("an in-log timed quest with 30 min left comes first: only the steps on the way before it", function()
    local plain = route(S18, { improve = false })
    assert.equal(5, stepOf(plain, 966, "turnin"))
    local s = timedState(S18, { [966] = 1800 })
    for _, opts in ipairs({ { improve = false }, {} }) do
      local steps = route(s, opts)
      assert.same({ "4763:pickup" }, labels(steps)[1]) -- 30 yd off the way
      assert.equal(3, stepOf(steps, 966, "objective"))
      assert.equal(3, stepOf(steps, 966, "turnin"))
      -- 4730's turn-in (184 yd off the way) and 4763's objective (178 yd off) come after it
      assert.is_true(stepOf(steps, 4730, "turnin") > 3)
      assert.is_true(stepOf(steps, 4763, "objective") > 3)
    end
  end)

  it("the optimizer keeps the timed block and orders the rest (sliced the same)", function()
    local s = timedState(S18, { [966] = 1800 })
    local greedy, job = route(s, { sliced = true })
    local whole = route(s, {})
    while not job.run() do end
    assert.same(labels(whole), labels(job.result))
    for i = 1, 3 do assert.same(labels(greedy)[i], labels(whole)[i]) end
  end)

  it("a kept step stays first, the timed quest right after it", function()
    local s = timedState(S18, { [966] = 1800 })
    for _, opts in ipairs({ { improve = false }, {} }) do
      opts.keep = { questID = 4730, kind = "turnin" }
      local steps = route(s, opts)
      -- from 4730's turn-in (36.7, 45.3) to 966 (55.6, 25.5): 4763's pickup (139 yd off the way)
      -- and Either Way (54 yd off) on the way; 4763's objective after it
      assert.same({
        { "4730:turnin", "5061:pickup", "5061:turnin" },
        { "4763:pickup" },
        { "7003:pickup", "7003:turnin" },
        { "966:objective", "966:turnin", "967:pickup", "967:objective", "967:turnin" },
      }, { labels(steps)[1], labels(steps)[2], labels(steps)[3], labels(steps)[4] })
      assert.is_true(stepOf(steps, 4763, "objective") > 4)
    end
  end)

  it("without a timer the route is today's", function()
    assert.same(labels(route(S18, {})), labels(route(with(S18, {}), {})))
    local untimed = timedState(S18, { [966] = 0 })
    assert.same(labels(route(S18, { improve = false })), labels(route(untimed, { improve = false })))
    assert.same(labels(route(S18, {})), labels(route(untimed, {})))
  end)
end)

describe("Estimate.timedNeed", function()
  it("the route's seconds from the player to the timed quest's last action left, done ones not counted", function()
    local steps = {
      step(40, 40, { 9100, "pickup" }),
      step(50, 35, { 9001, "objective", 1 }, { 9300, "pickup" }),
      step(40, 40, { 9001, "turnin" }),
      step(80, 80, { 9200, "pickup" }),
    }
    local state = with(S18, { mapID = DARKSHORE, x = 40, y = 40 })
    local done = function(a) return a[1] == 9100 end
    local per, walk = ns.Tuning.ROUTE_ACTION_S, ns.Tuning.JOURNEY.WALK_YDS
    local leg = math.sqrt(600 ^ 2 + 200 ^ 2) / walk -- 10 % x 6000 yd, 5 % x 4000 yd
    local want = leg + 2 * per + leg + per
    assert.is_true(math.abs(ns.Estimate.timedNeed(db, state, steps, 9001, done) - want) < 1e-6)
    assert.is_nil(ns.Estimate.timedNeed(db, state, steps, 9999, done))
    assert.is_nil(ns.Estimate.timedNeed(db, state, steps, 9001, function() return true end))
  end)
end)
