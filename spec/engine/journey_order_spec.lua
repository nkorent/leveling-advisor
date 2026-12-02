-- JourneyOrder.job (0.9.0 Task 2d): the Turn-in route's fastest order, the Hearthstone's choice
-- included, on random cost matrices laid out as the planner's (Engine/Journey.lua): points 1..S
-- are the stops, S + 1 the player, S + 2 the bind spot; C[(k - 1) * S + j] is the cost from point
-- k to stop j, one-way (C[k][j] and C[j][k] differ), BIG where nothing leads there. Every order is
-- checked against brute force: every order of the stops, with the stone before each stop or not at
-- all, the stone's gain counted as a cost (the planner's rule: the stone only when it saves at
-- least HEARTH_MIN_GAIN_S over the best order without it).
local H = require("spec.helpers.engine")

local BIG = 1e9

describe("JourneyOrder.job", function()
  local ns, J

  before_each(function()
    ns = H.load()
    J = ns.Tuning.JOURNEY
  end)

  -- A random problem of n stops: { C, S, start, bind, order (today's: a random one), n, at }.
  -- stone: whether the stone is ready (bind spot). big: the share of legs nothing leads along.
  local function problem(rnd, n, stone, big)
    local S = n
    local C = {}
    for k = 1, S + 2 do
      for j = 1, S do
        local v = 30 + math.floor(rnd() * 900)
        if k == j then v = 0 elseif big and rnd() < big then v = BIG end
        C[(k - 1) * S + j] = v
      end
    end
    local order = {}
    for i = 1, n do order[i] = i end
    for i = n, 2, -1 do
      local k = 1 + math.floor(rnd() * i)
      order[i], order[k] = order[k], order[i]
    end
    local at = nil
    if stone and rnd() < 0.5 then at = 1 + math.floor(rnd() * n) end
    return { C = C, S = S, start = S + 1, bind = stone and S + 2 or nil, order = order, n = n, at = at }
  end

  -- An order's cost: its legs, the stone's HEARTH_S, and with `gain` its HEARTH_MIN_GAIN_S.
  local function cost(q, order, at, gain)
    local C, S, total, prev = q.C, q.S, 0, q.start
    for i = 1, q.n do
      if i == at then
        total = total + J.HEARTH_S + (gain and J.HEARTH_MIN_GAIN_S or 0)
        prev = q.bind
      end
      total = total + C[(prev - 1) * S + order[i]]
      prev = order[i]
    end
    return total
  end

  -- Brute force -> the cheapest cost without the stone, and with it (math.huge without a bind spot).
  local function brute(q)
    local C, S, n = q.C, q.S, q.n
    local used, best0, best1 = {}, math.huge, math.huge
    local function go(prev, depth, total, stone)
      if depth == n then
        if stone then best1 = math.min(best1, total) else best0 = math.min(best0, total) end
        return
      end
      for j = 1, n do
        if not used[j] then
          used[j] = true
          go(j, depth + 1, total + C[(prev - 1) * S + j], stone)
          if q.bind and not stone then go(j, depth + 1, total + J.HEARTH_S + C[(q.bind - 1) * S + j], true) end
          used[j] = false
        end
      end
    end
    go(q.start, 0, 0, false)
    return best0, best1
  end

  local function run(q, opts, sliced)
    local job = ns.JourneyOrder.job(q, opts or {}, sliced)
    local runs = 1
    while not job.run() do runs = runs + 1 end
    return job, runs
  end

  it("orders 1 to 7 stops exactly, with the stone and without it, by the stone's rule", function()
    local rnd = H.rng(2026)
    local used, kept = 0, 0
    for n = 1, 7 do
      for trial = 1, 40 do
        for _, stone in ipairs({ false, true }) do
          local q = problem(rnd, n, stone, trial % 4 == 0 and 0.15 or nil)
          local job = run(q)
          local best0, best1 = brute(q)
          local mine = cost(q, job.order, job.at, true)
          local label = string.format("n %d trial %d stone %s", n, trial, tostring(stone))
          -- the cheapest order with the stone's gain counted as a cost
          assert.near(math.min(best0, best1 + J.HEARTH_MIN_GAIN_S), mine, 1e-6, label)
          -- the stone only when it saves HEARTH_MIN_GAIN_S over the best order without it
          if job.at then
            used = used + 1
            assert.is_truthy(q.bind, label)
            assert.is_true(cost(q, job.order, job.at) + J.HEARTH_MIN_GAIN_S <= best0 + 1e-6, label)
          else
            assert.near(best0, cost(q, job.order, nil), 1e-6, label)
            assert.is_true(best1 + J.HEARTH_MIN_GAIN_S > best0 - 1e-6, label)
          end
          -- every stop once
          local seen = {}
          for i = 1, n do seen[job.order[i]] = true end
          for j = 1, n do assert.is_true(seen[j], label) end
          if not job.better then kept = kept + 1 end
        end
      end
    end
    -- both sides of the rule were met
    assert.is_true(used > 50, "stone used " .. used)
    assert.is_true(kept > 50, "today's order kept " .. kept)
  end)

  it("keeps today's order, the same table, when it is the fastest already", function()
    -- C: from stop 1 to 2 100 and back 100; from the player to 1 50, to 2 400; from the bind spot
    -- to 1 300, to 2 40
    local q = { C = { 0, 100, 100, 0, 50, 400, 300, 40 }, S = 2, start = 3, bind = 4, order = { 1, 2 }, n = 2 }
    -- 1 then 2: 150 s. 1, then the stone to 2: 50 + 25 + 40 = 115 s saves 35 s, under 60: not used
    local job = run(q)
    assert.is_false(job.better)
    assert.equal(q.order, job.order)
    assert.is_nil(job.at)
    -- and takes a faster one when there is one: 2 then 1 costs 500 s
    q.order = { 2, 1 }
    job = run(q)
    assert.is_true(job.better)
    assert.same({ 1, 2 }, job.order)
  end)

  it("above EXACT_MAX searches from today's order and is never slower than it", function()
    local rnd = H.rng(77)
    for trial = 1, 12 do
      local n = J.EXACT_MAX + 1 + trial % 6
      local q = problem(rnd, n, trial % 2 == 0, nil)
      local job = run(q)
      assert.is_false(job.stats.exact)
      assert.is_true(cost(q, job.order, job.at, true) <= cost(q, q.order, q.at, true) + 1e-6, "trial " .. trial)
      if job.better then
        assert.is_true(cost(q, job.order, job.at, true) < cost(q, q.order, q.at, true) - 1e-3)
      end
      assert.is_true(job.stats.evaluated <= J.SEARCH_MOVES)
    end
  end)

  it("above EXACT_MAX finds the exact order of the small random cases too (the search on its own)", function()
    J.EXACT_MAX = 0
    local rnd = H.rng(5)
    for trial = 1, 60 do
      local n = 2 + trial % 6
      local q = problem(rnd, n, trial % 2 == 0, nil)
      local job = run(q)
      local best0, best1 = brute(q)
      assert.near(math.min(best0, best1 + J.HEARTH_MIN_GAIN_S), cost(q, job.order, job.at, true), 1e-6,
        "trial " .. trial)
    end
  end)

  it("is deterministic: the same order for the same input, in a fresh engine too", function()
    local function orders(engine)
      local rnd, out = H.rng(9), {}
      for _, n in ipairs({ 5, 9, 11, 14, 20 }) do
        local q = problem(rnd, n, true, 0.05)
        local job = engine.JourneyOrder.job(q, {}, false)
        job.run()
        out[#out + 1] = { order = job.order, at = job.at, evaluated = job.stats.evaluated }
      end
      return out
    end
    local a = orders(ns)
    assert.same(a, orders(ns))
    assert.same(a, orders(H.load()))
  end)

  it("sliced makes exactly the unsliced job's order and moves, no slice past its moves", function()
    local rnd = H.rng(31)
    for _, n in ipairs({ 6, 11, 15 }) do
      local q = problem(rnd, n, true, nil)
      local whole = run(q)
      local job, runs = run(q, { sliceMoves = 97 }, true)
      assert.same(whole.order, job.order)
      assert.equal(whole.at, job.at)
      assert.equal(whole.better, job.better)
      assert.equal(whole.stats.evaluated, job.stats.evaluated)
      assert.equal(runs, job.stats.slices)
      assert.is_true(runs > 1, "n " .. n .. ": one slice")
      -- a set of stops in the dynamic program counts n moves; a slice ends before it would pass them
      assert.is_true(job.stats.largestSlice <= 97, "largest slice " .. job.stats.largestSlice)
      assert.is_true(job.run()) -- done stays done
    end
  end)

  it("sliced with a clock keeps each slice to ROUTE_IMPROVE_SLICE_MS", function()
    local now = 0
    -- each read of the clock moves it 0.5 ms on
    local function clock() now = now + 0.5; return now end
    local q = problem(H.rng(4), 16, true, nil)
    local job = ns.JourneyOrder.job(q, { clock = clock }, true)
    while not job.run() do end
    assert.is_true(job.stats.slices > 1)
    assert.is_true(job.stats.longestSliceMs <= ns.Tuning.ROUTE_IMPROVE_SLICE_MS + 0.5, job.stats.longestSliceMs)
  end)

  it("a sliced search that breaks throws its error once and leaves today's order", function()
    local q = problem(H.rng(8), 6, true, nil)
    q.C[(q.start - 1) * q.S + 3] = nil -- a cost the search reads, missing
    local job = ns.JourneyOrder.job(q, {}, true)
    local ok, err = pcall(job.run)
    assert.is_false(ok)
    assert.is_truthy(tostring(err):find("nil", 1, true), err)
    assert.is_true(job.done)
    assert.equal(err, job.error)
    assert.equal(q.order, job.order)
    assert.equal(q.at, job.at)
    assert.is_false(job.better)
    assert.is_true(job.run()) -- done, and no second error
  end)
end)
