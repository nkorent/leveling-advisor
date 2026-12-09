-- The Turn-in route's fastest order on the shipped data (0.9.0 Task 2d), on the cases of
-- tools/journey-eval.lua (its header defines them: 546 real logs of 3 to 24 finished quests,
-- levels 10-58, both factions, the Hearthstone ready at the capital or the top zone's inn, or on
-- cooldown). Skipped when the generated data is absent.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("Journey.plan on the Turn-in evaluator's cases", function()
  local JE, ns, db, cases, report

  setup(function()
    JE = assert(loadfile("tools/journey-eval.lua"))("--lib", ".")
    local RE = assert(loadfile("tools/route-eval.lua"))("--lib", ".")
    ns = RE.load(".", true)
    db = ns.DB.new(ns.Data)
    cases = JE.cases(ns, db)
    report = JE.run(ns, ns, db, cases)
  end)

  local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
  end

  it("is never slower than today's order on any case, and the exact optimum where brute force reaches", function()
    assert.equal(546, #cases)
    assert.equal(546, #report.rows)
    local gain = ns.Tuning.JOURNEY.HEARTH_MIN_GAIN_S
    local brute, faster, kept = 0, 0, 0
    for _, r in ipairs(report.rows) do
      -- never slower with the stone's gain counted (the planner's rule) ...
      assert.is_true(r.new + (r.newStone and gain or 0) <= r.now + (r.nowStone and gain or 0) + 1e-6, r.key)
      -- ... and in seconds, but where it keeps a stone today's order used: the stone would save
      -- less than its gain over the best order without it (two cases: L26 A q24 inn, 35 s; L34 H
      -- q12 inn, 44 s, since 1.1.1 closed the Alliance boats to the Horde)
      if r.new > r.now + 1e-6 then
        assert.is_true(r.nowStone and not r.newStone and r.new - r.now < gain, r.key)
        kept = kept + 1
      end
      if r.new < r.now - 0.01 then faster = faster + 1 end
      if r.opt then
        brute = brute + 1
        assert.near(r.opt, r.new, 1e-6, r.key)
        assert.equal(r.optStone, r.newStone, r.key)
      end
    end
    assert.is_true(brute >= 240, brute .. " brute-forced")
    -- today's order is beaten often: by the exact order and by the search above EXACT_MAX
    assert.is_true(faster >= 250, faster .. " faster")
    assert.is_true(kept <= 2, kept .. " slower in seconds")
  end)

  it("gives today's very plan wherever today's order is the fastest", function()
    local gain, same = ns.Tuning.JOURNEY.HEARTH_MIN_GAIN_S, 0
    for _, r in ipairs(report.rows) do
      -- the fastest by the planner's rule: the stone's gain counted
      if not (r.new + (r.newStone and gain or 0) < r.now + (r.nowStone and gain or 0) - 1e-3) then
        assert.same(r.nowSteps, r.newSteps, r.key)
        same = same + 1
      end
    end
    -- (the cases start in each character's top zone: 211 of them since 1.8.0's zone ranking)
    assert.is_true(same >= 200, same .. " the same")
  end)

  it("sliced (a slice of 500 moves) gives the unsliced plan, for the exact order and for the search", function()
    local J, sizes = ns.Tuning.JOURNEY, {}
    for _, c in ipairs(cases) do
      local o = { hearth = c.hearth }
      local _, _, n = ns.Journey.graph(db, c.state, o)
      -- one case per stop count up to 24, both sides of EXACT_MAX
      if n and not sizes[n] and n >= 5 then
        sizes[n] = true
        local whole = ns.Journey.plan(db, copy(c.state), copy(o))
        local so = copy(o)
        so.sliceMoves = 500
        local plan = ns.Journey.plan(db, copy(c.state), so, true)
        local job, runs = plan.job, 1
        while not job.run() do runs = runs + 1 end
        plan.job = nil -- the result is the plan itself where today's order is the fastest
        assert.same(whole, job.result, c.key)
        assert.equal(n <= J.EXACT_MAX, job.stats.exact, c.key)
        if n > 8 then assert.is_true(runs > 1, c.key .. ": one slice") end
      end
    end
    assert.is_true(sizes[J.EXACT_MAX] and sizes[J.EXACT_MAX + 1] and sizes[24])
  end)

  it("above EXACT_MAX the search finds the exact order on the cases of up to 14 stops", function()
    -- the dynamic program up to 14 stops, offline (its tables are too big for the game: 2^14 x 14
    -- x 2 numbers), as the reference
    local RE = assert(loadfile("tools/route-eval.lua"))("--lib", ".")
    local exact = RE.load(".", true)
    exact.Tuning.JOURNEY.EXACT_MAX = 14
    local J, checked = ns.Tuning.JOURNEY, 0
    for _, c in ipairs(cases) do
      local o = { hearth = c.hearth }
      local g, _, n = ns.Journey.graph(db, c.state, o)
      if g and n > J.EXACT_MAX and n <= 14 then
        local mine = ns.Journey.plan(db, copy(c.state), copy(o))
        local best = exact.Journey.plan(db, copy(c.state), copy(o))
        local order, at, k = JE.orderOf(g, mine)
        local bOrder, bAt, bk = JE.orderOf(g, best)
        local gain = J.HEARTH_MIN_GAIN_S
        assert.near(JE.priceOf(g, bOrder, bk, bAt, J.HEARTH_S) + (bAt and gain or 0),
          JE.priceOf(g, order, k, at, J.HEARTH_S) + (at and gain or 0), 1e-6, c.key)
        checked = checked + 1
      end
    end
    assert.is_true(checked >= 50, checked .. " checked")
  end)

  it("is deterministic: the same plans on a fresh engine", function()
    local RE = assert(loadfile("tools/route-eval.lua"))("--lib", ".")
    local again = RE.load(".", true)
    for i = 1, #cases, 13 do
      local c = cases[i]
      local o = { hearth = c.hearth }
      assert.same(ns.Journey.plan(db, copy(c.state), copy(o)), again.Journey.plan(db, copy(c.state), copy(o)), c.key)
    end
  end)
end)
