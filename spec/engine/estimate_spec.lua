-- Engine/Estimate.lua (1.1.0 Task 1): the time and the XP of a zone route or a dungeon run, and
-- the level and the share of it the player reaches. A synthetic world for the model's numbers,
-- the shipped data for the spot check.
local H = require("spec.helpers.engine")

local ns = H.load()
local T, E = ns.Tuning, ns.Estimate

-- A positional quest record (Core/DB.lua): giver and turn-in at (gx, gy) on `zone`.
local function Q(name, level, zone, gx, gy, xp)
  local r = {}
  r[1] = name; r[2] = 3; r[5] = math.max(1, level - 2); r[6] = level; r[7] = 1; r[8] = zone; r[9] = 0
  r[11] = { 1, 500, zone, gx, gy }; r[12] = { 1, 500, zone, gx, gy }
  r[13] = {}; r[26] = {}
  r[17] = xp; r[18] = 1
  return r
end

local function world()
  return {
    zones = { [1] = { name = "Zone One", live = true, minLevel = 15, maxLevel = 25, yards = { 1000, 1000 }, links = {} } },
    continents = {}, npcs = {}, meta = {},
    dungeons = {
      MOBS = { name = "Mob Hold", run = 1200, minLevel = 18, maxLevel = 24, quests = { 102 },
        mobs = { { 20, 10, false }, { 21, 1, true } } },
      FLAT = { name = "Flat Hold", run = 900, minLevel = 18, maxLevel = 24, quests = {}, killXP = { [20] = 1000 } },
      QONLY = { name = "Quest Hold", run = 600, minLevel = 18, maxLevel = 24, quests = { 102 } },
      EMPTY = { name = "Empty Hold", run = 600, minLevel = 18, maxLevel = 24, quests = {} },
      NORUN = { name = "No Run Hold", minLevel = 18, maxLevel = 24, quests = { 102 }, killXP = { [20] = 1000 } },
    },
    quests = {
      [101] = Q("Old Bones", 15, 1, 10, 20, 1000),     -- 5 below a level-20 player: full now, 80% at 21
      [102] = Q("Fresh Tracks", 20, 1, 10, 30, 1000),
      [103] = Q("Big One", 10, 1, 10, 40, 20000),
    },
  }
end

local function player(level, xp, xpMax)
  return {
    faction = "Alliance", raceMask = 1, classFile = "WARRIOR", classMask = 1,
    level = level, xp = xp, xpMax = xpMax, mapID = 1, x = 10, y = 10,
    completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = true, dungeons = true },
  }
end

local function step(y, ...)
  return { mapID = 1, x = 10, y = y, actions = { ... } }
end
local function turnin(id) return { id, "turnin" } end

describe("Estimate.killXP (classic formula, warcraft.wiki.gg 'Mob experience')", function()
  it("a same-level mob gives 5 x level + 45", function()
    assert.equals(95, E.killXP(10, 10))
    assert.equals(145, E.killXP(20, 20))
    assert.equals(345, E.killXP(60, 60))
  end)

  it("a higher mob adds 5% per level, up to 4 levels", function()
    assert.equals(159, E.killXP(22, 20))   -- 145 x 1.10
    assert.equals(174, E.killXP(24, 20))   -- 145 x 1.20
    assert.equals(174, E.killXP(30, 20))   -- capped
  end)

  it("a lower mob scales by the zero difference and is gray at the threshold", function()
    assert.equals(79, E.killXP(15, 20))    -- 145 x (1 - 5/11)
    assert.equals(243, E.killXP(55, 60))   -- 345 x (1 - 5/17)
    assert.equals(0, E.killXP(13, 20))     -- gray at 20
    assert.equals(0, E.killXP(51, 60))     -- gray at 60
    assert.equals(0, E.killXP(1, 10))
  end)

  it("an elite gives double", function()
    assert.equals(290, E.killXP(20, 20, true))
    assert.equals(0, E.killXP(13, 20, true))
  end)

  it("no level gives nothing", function()
    assert.equals(0, E.killXP(nil, 20))
    assert.equals(0, E.killXP(20, nil))
  end)
end)

describe("Estimate.replay", function()
  local db
  before_each(function() db = ns.DB.new(world()) end)

  it("seconds are the engine's leg and action seconds", function()
    local steps = { step(20, turnin(101)), step(30, { 102, "pickup" }, turnin(102)) }
    local s, xp = E.replay(db, player(20, 0, 5000), steps)
    local RI = ns.RouteImprove
    local want = RI.legSeconds(db, { 1, 10, 10 }, steps[1]) + RI.legSeconds(db, steps[1], steps[2])
      + 3 * RI.actionSeconds()
    assert.is_near(want, s, 1e-9)
    assert.equals(2000, xp)
  end)

  it("matches the shared spec helper's seconds", function()
    local steps = { step(20, turnin(101)), step(30, turnin(102)) }
    local s = E.replay(db, player(20, 0, 5000), steps)
    assert.is_near(H.seconds(ns, db, steps, { 1, 10, 10 }), s, 1e-9)
  end)

  it("opts.speed and opts.actionS override Tuning, startSeconds adds to the time", function()
    local steps = { step(20, turnin(101)) }
    local base = E.replay(db, player(20, 0, 5000), steps)
    local custom = E.replay(db, player(20, 0, 5000), steps, { speed = 1, actionS = 100, startSeconds = 50 })
    assert.is_near(100 + 100 + 50, custom, 1e-9)  -- 100 yd at 1 yd/s
    assert.is_true(base < custom)
  end)

  it("levels across a boundary and reports the level and the share of it", function()
    -- 500 short of 21 (the state's xpMax 5000 holds for its own level): two 1000 XP turn-ins
    local _, xp, level, frac = E.replay(db, player(20, 4500, 5000), { step(20, turnin(101)), step(30, turnin(102)) })
    assert.equals(2000, xp)
    assert.equals(21, level)
    assert.is_near(1500 / T.XP_TO_LEVEL[21], frac, 1e-9)
  end)

  it("pays the later turn-ins at the new level: the XP factor drops after a level-up", function()
    local first = { step(20, turnin(101)), step(30, turnin(102)) }
    local last = { step(30, turnin(102)), step(20, turnin(101)) }
    local s = player(20, T.XP_TO_LEVEL[20] - 500)
    local _, xpFirst = E.replay(db, s, first)
    local _, xpLast = E.replay(db, s, last)
    assert.equals(2000, xpFirst)
    assert.equals(1800, xpLast)  -- the level-15 quest is 6 below 21: 80%
  end)

  it("levels through the table, several levels at once", function()
    local _, xp, level, frac = E.replay(db, player(10, 0), { step(40, turnin(103)) })
    assert.equals(20000, xp)
    assert.equals(12, level)
    assert.is_near((20000 - T.XP_TO_LEVEL[10] - T.XP_TO_LEVEL[11]) / T.XP_TO_LEVEL[12], frac, 1e-9)
  end)

  it("takes no XP past level 60", function()
    local _, xp, level, frac = E.replay(db, player(59, T.XP_TO_LEVEL[59] - 100), { step(40, turnin(103)) })
    assert.equals(60, level)
    assert.equals(0, frac)
    assert.equals(100, xp)
  end)

  it("a state without a position has no first leg", function()
    local s = player(20, 0)
    s.mapID, s.x, s.y = nil, nil, nil
    local sec = E.replay(db, s, { step(20, turnin(101)) })
    assert.is_near(ns.RouteImprove.actionSeconds(), sec, 1e-9)
  end)

  it("an empty route takes startSeconds and gains nothing", function()
    local s, xp, level, frac = E.replay(db, player(20, 2500, 5000), {}, { startSeconds = 90 })
    assert.equals(90, s)
    assert.equals(0, xp)
    assert.equals(20, level)
    assert.is_near(0.5, frac, 1e-9)
  end)
end)

describe("Estimate.zone", function()
  local db
  before_each(function() db = ns.DB.new(world()) end)

  it("replays opts.steps (the guide's plan) instead of building a route", function()
    local steps = { step(20, turnin(101)) }
    local a = { E.zone(db, player(20, 0, 5000), 1, {}, { steps = steps }) }
    local b = { E.replay(db, player(20, 0, 5000), steps) }
    assert.same(b, a)
  end)

  it("builds the greedy route without the optimizer when there are no steps", function()
    local called
    local real = ns.Route.forZone
    ns.Route.forZone = function(_, _, _, _, o) called = o; return { step(20, turnin(101)) } end
    local ok, sec, xp = pcall(E.zone, db, player(20, 0, 5000), 1, {})
    ns.Route.forZone = real
    assert.is_true(ok)
    assert.is_false(called.improve)
    assert.equals(1000, xp)
    assert.is_true(sec > 0)
  end)
end)

describe("Estimate.dungeon", function()
  local db
  before_each(function() db = ns.DB.new(world()) end)

  it("time is the run; XP is the quests' turn-in XP plus 0.9 x a group of 5's share of the kills", function()
    local s, xp, level = E.dungeon(db, player(20, 0, 5000), "MOBS", 1000)
    assert.equals(1200, s)
    local kills = 10 * E.killXP(20, 20) + E.killXP(21, 20, true)
    assert.equals(0.28, T.DUNGEON_PARTY_SHARE)
    assert.equals(1000 + math.floor(0.9 * 0.28 * kills + 0.5), xp)
    assert.equals(20, level)
  end)

  it("takes a curated killXP per player level", function()
    local _, xp = E.dungeon(db, player(20, 0, 5000), "FLAT")
    assert.equals(252, xp) -- 0.9 x 0.28 x 1000
  end)

  it("a dungeon with quests but no kills pays the quests: the card's quest XP", function()
    local s, xp = E.dungeon(db, player(20, 0, 5000), "QONLY", 1000)
    assert.equals(600, s)
    assert.equals(1000, xp)
    -- none of its quests for this player (the other side's, or done): no estimate
    assert.is_nil(E.dungeon(db, player(20, 0, 5000), "QONLY", 0))
    assert.is_nil(E.dungeon(db, player(20, 0, 5000), "QONLY"))
  end)

  it("levels the player with the XP", function()
    local _, xp, level, frac = E.dungeon(db, player(20, 4900, 5000), "FLAT")
    assert.equals(252, xp)
    assert.equals(21, level)
    assert.is_near(152 / T.XP_TO_LEVEL[21], frac, 1e-9)
  end)

  it("is nil without data", function()
    assert.is_nil(E.dungeon(db, player(20, 0, 5000), "EMPTY"))
    assert.is_nil(E.dungeon(db, player(20, 0, 5000), "NORUN", 1000))
    assert.is_nil(E.dungeon(db, player(20, 0, 5000), "MISSING", 1000))
  end)
end)

;(H.haveData() and describe or pending)("Estimate on the shipped data", function()
  it("Riverglades at 43 for an Alliance Human Warrior takes 3 to 4 hours, like route-eval's greedy run", function()
    local RE = assert(loadfile("tools/route-eval.lua"))("--lib")
    local real = H.loadData(RE.ns)
    local rdb = real.DB.new(real.Data)
    local state = {
      faction = "Alliance", raceMask = 1, classFile = "WARRIOR", classMask = 1, level = 43,
      xp = 0, xpMax = real.Tuning.XP_TO_LEVEL[43], mapID = 2548, x = 50, y = 50,
      completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
    local cands = real.Candidates.build(rdb, state)
    local steps = real.Route.forZone(rdb, state, 2548, cands, { improve = false })
    assert.is_true(#steps > 0)
    local sim = RE.simulate(rdb, state, steps)
    local seconds, xp, level = real.Estimate.zone(rdb, state, 2548, cands)
    assert.is_near(sim.seconds, seconds, 1)
    assert.equals(sim.xp, xp)
    assert.equals(sim.levelEnd, level)
    assert.is_true(seconds > 3 * 3600 and seconds < 4 * 3600)  -- greedy: 3h37m (the optimized route: 2h55m)
  end)
end)
