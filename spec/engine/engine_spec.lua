local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.data())
local S18, S20, H20, with = H.states.S18, H.states.S20, H.states.H20, H.with
local Engine = ns.Engine

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

describe("Engine.compute", function()
  it("returns exactly zones, dungeon and sections", function()
    -- no dungeon's level range holds 14 (WC starts at 15)
    assert.same({ "sections", "zones" }, sortedKeys(Engine.compute(db, with(S18, { level = 14 }))))
    assert.same({ "dungeon", "sections", "zones" }, sortedKeys(Engine.compute(db, H.states.S22)))
  end)

  it("Horde state sees only Horde content", function()
    -- level 22: the Horde quest 6382 (level 24) in Ashenvale is orange at 20
    local r = Engine.compute(db, with(H20, { level = 22 }))
    -- Darkshore (1439) and Loch Modan (1432) are Alliance-only
    assert.same({ 1440 }, { r.zones[1].mapID })
    assert.equals(1, #r.zones)
    -- every fixture dungeon quest is Alliance only: nothing for the Horde; the best by level
    -- is shown (BFD and WC tie at gap 3: the lower key) with the level fit alone
    assert.same({ "BFD", 0, false, "Best at 25" },
      { r.dungeon.key, r.dungeon.questCount, r.dungeon.allDone, r.dungeon.reason })
    assert.same({}, r.dungeon.pickups)
  end)

  it("level extremes do not error", function()
    assert.has_no.errors(function() Engine.compute(db, with(S18, { level = 1, completed = {}, log = {} })) end)
    assert.has_no.errors(function() Engine.compute(db, with(S18, { level = 60 })) end)
  end)

  it("level 60 with an empty log yields no quest sections", function()
    local r = Engine.compute(db, with(S18, { level = 60, log = {} }))
    assert.same({}, r.sections)
    assert.is_nil(r.dungeon)
  end)
end)

describe("Engine.route candidate reuse", function()
  local builds, realBuild
  before_each(function()
    builds, realBuild = 0, ns.Candidates.build
    ns.Candidates.build = function(...)
      builds = builds + 1
      return realBuild(...)
    end
  end)
  after_each(function() ns.Candidates.build = realBuild end)

  it("reuses the candidates compute built for the same db and state", function()
    local rec = Engine.compute(db, S18)
    Engine.route(db, S18, 1439, rec)
    Engine.route(db, S18, 1440, rec)
    assert.equals(1, builds)
  end)

  it("rebuilds when the state is a different snapshot", function()
    local rec = Engine.compute(db, S18)
    local later = with(S18, { completed = { [4762] = true, [965] = true, [4763] = true } })
    local steps = Engine.route(db, later, 1439, rec)
    assert.equals(2, builds)
    assert.is_nil(H.stepOf(steps, 4763, "pickup")) -- done in the newer state
  end)

  it("rebuilds when the state is mutated in place", function()
    local s = with(S18, { completed = { [4762] = true, [965] = true } })
    local rec = Engine.compute(db, s)
    s.completed[4763] = true
    local steps = Engine.route(db, s, 1439, rec)
    assert.equals(2, builds)
    assert.is_nil(H.stepOf(steps, 4763, "pickup"))
  end)

  it("still reuses when the state is unchanged", function()
    local s = with(S18, { completed = { [4762] = true, [965] = true } })
    local rec = Engine.compute(db, s)
    Engine.route(db, s, 1439, rec)
    assert.equals(1, builds)
  end)

  it("rebuilds when a log entry completes in place", function()
    local s = with(S18, { log = { [966] = { complete = false } } })
    local rec = Engine.compute(db, s)
    s.log[966].complete = true
    Engine.route(db, s, 1439, rec)
    assert.equals(2, builds)
  end)

  it("rebuilds when the db is a different one", function()
    local rec = Engine.compute(db, S18)
    Engine.route(ns.DB.new(H.data()), S18, 1439, rec)
    assert.equals(2, builds)
  end)

  it("rebuilds without a recommendation", function()
    Engine.compute(db, S18)
    Engine.route(db, S18, 1439, nil)
    assert.equals(2, builds)
  end)

  it("gives the same route whether or not the candidates were reused", function()
    local rec = Engine.compute(db, S20)
    local reused = Engine.route(db, S20, 1439, rec)
    local fresh = Engine.route(db, S20, 1439, { dungeon = rec.dungeon })
    assert.same(fresh, reused)
  end)
end)

-- 0.6.1 #13: the deterministic guards are operation counts (the quest lookups, distances and
-- improver moves the engine makes); the timings are a coarse check with a wide margin (the
-- best of several runs), so a loaded machine or a slow CI runner does not decide them.
describe("Engine performance", function()
  local synthetic = require("spec.helpers.synthetic")
  local big = ns.DB.new(synthetic(7000, 50))

  -- Counts quests and how many share a giver position with an earlier quest.
  local function giverStats(data)
    local n, dup, seen = 0, 0, {}
    for _, r in pairs(data.quests) do
      n = n + 1
      local g = r[11]
      local k = g[3] .. ":" .. g[4] .. ":" .. g[5]
      if seen[k] then dup = dup + 1 end
      seen[k] = true
    end
    return n, dup
  end

  -- The best of `runs` timings of fn (seconds), each after a collection; warm-up calls first,
  -- so LuaJIT's trace compilation is not timed (WoW has no JIT and never pays it).
  local function bestOf(runs, warmup, fn)
    for _ = 1, warmup do fn() end
    local best = math.huge
    for _ = 1, runs do
      collectgarbage()
      local t = os.clock()
      fn()
      best = math.min(best, os.clock() - t)
    end
    return best
  end

  -- How many quest lookups and distances Engine.compute makes on synthetic data of n quests.
  -- The counters sit on this db and on this spec's own Geo; `distance` is the real
  -- Geo.distance, which the caller puts back.
  local function computeCounts(n, distance)
    local d = ns.DB.new(synthetic(n, 50))
    local lookups, distances = 0, 0
    local quest = d.quest
    d.quest = function(...) lookups = lookups + 1; return quest(...) end
    ns.Geo.distance = function(...) distances = distances + 1; return distance(...) end
    Engine.compute(d, S18)
    return lookups, distances
  end

  it("synthetic data is deterministic and varied", function()
    assert.same(synthetic(7000, 50), synthetic(7000, 50))
    local n, dup = giverStats(synthetic(7000, 50))
    assert.equals(7000, n)
    assert.is_true(dup <= 5)
  end)

  it("synthetic data gives S18 real work", function()
    local r = Engine.compute(big, S18)
    assert.is_true(#r.zones > 0)
    assert.is_true(#r.sections > 0)
  end)

  it("compute's quest lookups and distances grow linearly with the quest count", function()
    local distance = ns.Geo.distance
    finally(function() ns.Geo.distance = distance end)
    local l1, d1 = computeCounts(3500, distance)
    local l2, d2 = computeCounts(7000, distance)
    assert.is_true(l1 > 0 and d1 > 0)
    -- twice the quests (in as many zones): at most 2.2 times the work, never a square
    assert.is_true(l2 <= 2.2 * l1, ("quest lookups %d -> %d"):format(l1, l2))
    assert.is_true(d2 <= 2.2 * d1, ("distances %d -> %d"):format(d1, d2))
  end)

  -- Coarse: the count test above carries the guarantee. About 3 ms with LuaJIT on a desktop
  -- (the design's goal is 10 ms); the bound passes a machine 5 times slower.
  it("computes 7,000 quests under 15 ms (best of 5 batches of 5)", function()
    local batch = bestOf(5, 4, function()
      for _ = 1, 5 do Engine.compute(big, S18) end
    end)
    assert.is_true(batch / 5 < 0.015, ("best %.2f ms"):format(batch / 5 * 1000))
  end)

  -- Without a clock only the evaluated-move cap stops the improver: the same work on every
  -- machine. (The hook on RouteImprove.improve reads its stats; finally puts it back.)
  it("routes the busiest synthetic zone within the improver's move cap, without a clock", function()
    local improve, seen = ns.RouteImprove.improve, nil
    ns.RouteImprove.improve = function(...)
      local steps, stats = improve(...)
      seen = stats
      return steps, stats
    end
    finally(function() ns.RouteImprove.improve = improve end)
    local steps = Engine.route(big, S18, H.busiestZone(big), Engine.compute(big, S18))
    assert.is_true(#steps > 0)
    assert.is_true(seen.evaluated <= ns.Tuning.ROUTE_IMPROVE_MAX_EVALUATED)
    assert.is_true(seen.passes <= ns.Tuning.ROUTE_IMPROVE_MAX_PASSES)
  end)

  -- Coarse: the move-cap test above carries the guarantee. About 9 ms with LuaJIT on a desktop
  -- (the greedy, then the improver until its 3 ms budget); the bound passes a machine 5 times
  -- slower.
  it("routes the busiest synthetic zone under 45 ms (best of 5)", function()
    local busiest = H.busiestZone(big)
    local rec = Engine.compute(big, S18)
    local clock = function() return os.clock() * 1000 end
    local steps
    local best = bestOf(5, 1, function() steps = Engine.route(big, S18, busiest, rec, clock) end)
    assert.is_true(best < 0.045, ("best %.2f ms"):format(best * 1000))
    assert.is_true(#steps > 0)
  end)
end)
