-- tools/route-eval.lua (0.9.0 Task 1): the route evaluator's simulation, on a small synthetic
-- world. The grid on the shipped data is the tool's own run (luajit tools/route-eval.lua).
local RE = assert(loadfile("tools/route-eval.lua"))("--lib")

local ns = RE.ns
local T = ns.Tuning

-- A positional quest record (Core/DB.lua): giver = turn-in at (gx, gy) on `zone`; o.objectives
-- is how many objectives it has, each with one point at (gx, gy + index).
local function Q(name, level, zone, gx, gy, xp, o)
  o = o or {}
  local r = {}
  r[1] = name; r[2] = 3; r[5] = math.max(1, level - 2); r[6] = level; r[7] = 1; r[8] = zone; r[9] = 0
  r[11] = { 1, 500, zone, gx, gy }; r[12] = { 1, 500, zone, gx, gy }
  local points, objectives = {}, {}
  for i = 1, o.objectives or 0 do
    points[i] = { zone, gx, gy + i, i }
    objectives[i] = { 1, 600 + i, "Thing " .. i, 5 }
  end
  r[13] = points; r[26] = objectives
  r[17] = xp; r[18] = 1
  return r
end

-- Zone 1 and zone 2: 1000 x 1000 yd, on no continent, joined by a boat (zone 1's dock at
-- 90,90, zone 2's at 10,10).
local function world()
  return {
    zones = {
      [1] = { name = "Zone One", live = true, minLevel = 15, maxLevel = 25, yards = { 1000, 1000 },
        links = { { to = 2, kind = "boat", x = 90, y = 90, label = "boat to Zone Two" } } },
      [2] = { name = "Zone Two", live = true, minLevel = 15, maxLevel = 25, yards = { 1000, 1000 },
        links = { { to = 1, kind = "boat", x = 10, y = 10, label = "boat to Zone One" } } },
    },
    continents = {}, npcs = {}, dungeons = {}, meta = {},
    quests = {
      [101] = Q("Old Bones", 15, 1, 10, 20, 1000),   -- 5 below a level-20 player: full now, 80% at 21
      [102] = Q("Fresh Tracks", 20, 1, 10, 30, 1000), -- full at 20 and 21
      [103] = Q("Big One", 10, 1, 10, 40, 20000),
      [104] = Q("Small One", 6, 1, 10, 50, 1000),
      [105] = Q("Last Gasp", 59, 1, 10, 60, 1000),
    },
  }
end

local function player(level, xp, mapID, x, y)
  return {
    faction = "Alliance", raceMask = 1, classFile = "WARRIOR", classMask = 1,
    level = level, xp = xp, mapID = mapID, x = x, y = y,
    completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = true, dungeons = true },
  }
end

local function step(mapID, x, y, ...)
  local actions = {}
  for i, a in ipairs({ ... }) do actions[i] = a end
  return { mapID = mapID, x = x, y = y, actions = actions }
end

local function turnin(id) return { id, "turnin" } end

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local out = {}
  for k, x in pairs(v) do out[k] = deepCopy(x) end
  return out
end

describe("RouteEval: the XP-to-level table (RouteEval.XP_TO_LEVEL)", function()
  it("is the Classic 1-60 table: 59 levels, rising, 400 at 1 and 209,800 at 59", function()
    local t = RE.XP_TO_LEVEL
    assert.equals(59, #t)
    assert.equals(400, t[1])
    assert.equals(7600, t[10])
    assert.equals(106300, t[43])
    assert.equals(209800, t[59])
    for L = 2, #t do assert.is_true(t[L] > t[L - 1], "level " .. L) end
  end)
end)

describe("RouteEval.simulate", function()
  local db
  before_each(function() db = ns.DB.new(world()) end)

  it("a soon-to-expire quest done first gains more XP than done last", function()
    -- 500 XP short of 21: the first turn-in levels up, the second is paid at 21, where the
    -- level-15 quest is worth 80% (XP.factor 21, 15) and the level-20 quest still 100%
    local s = player(20, RE.XP_TO_LEVEL[20] - 500, 1, 10, 10)
    local first = RE.simulate(db, s, { step(1, 10, 20, turnin(101)), step(1, 10, 30, turnin(102)) })
    local last = RE.simulate(db, s, { step(1, 10, 30, turnin(102)), step(1, 10, 20, turnin(101)) })
    assert.equals(2000, first.xp)
    assert.equals(1800, last.xp)
    assert.is_true(first.xp > last.xp)
    assert.equals(21, first.levelEnd)
    assert.equals(21, last.levelEnd)
    -- what levelling cost: the 200 XP the level-15 quest lost
    assert.equals(0, first.lost)
    assert.equals(200, last.lost)
  end)

  it("levels up through the table, several levels at once, and pays later turn-ins at the new level", function()
    -- 20,000 XP at 10: 7,600 (10 -> 11) + 8,800 (11 -> 12), 3,600 into 12; the level-6 quest
    -- is then 6 levels below: 80%
    local r = RE.simulate(db, player(10, 0, 1, 10, 10),
      { step(1, 10, 40, turnin(103)), step(1, 10, 50, turnin(104)) })
    assert.equals(20800, r.xp)
    assert.equals(12, r.levelEnd)
    assert.equals(3600 + 800, r.xpInto)
  end)

  it("stops at level 60: XP past the cap does not count", function()
    local r = RE.simulate(db, player(59, RE.XP_TO_LEVEL[59] - 100, 1, 10, 10),
      { step(1, 10, 60, turnin(105)), step(1, 10, 20, turnin(101)) })
    assert.equals(100, r.xp)
    assert.equals(60, r.levelEnd)
    assert.equals(0, r.xpInto)
  end)

  it("counts the walk at 7 yd/s and 30 s per action; opts.speed and opts.actionS change them", function()
    -- 100 yd, then 500 yd (300 x 400); 3 actions
    local steps = {
      step(1, 10, 20, { 101, "pickup" }, { 101, "objective", 1 }),
      step(1, 40, 60, turnin(101)),
    }
    local r = RE.simulate(db, player(20, 0, 1, 10, 10), steps)
    assert.near(600 / 7 + 90, r.seconds, 1e-9)
    local fast = RE.simulate(db, player(20, 0, 1, 10, 10), steps, { speed = 10, actionS = 20 })
    assert.near(60 + 60, fast.seconds, 1e-9)
  end)

  it("reads keyed actions too ({ questID = , kind = })", function()
    local r = RE.simulate(db, player(20, 0, 1, 10, 20),
      { { mapID = 1, x = 10, y = 20, actions = { { questID = 102, kind = "turnin" } } } })
    assert.equals(1000, r.xp)
    assert.near(30, r.seconds, 1e-9)
  end)

  it("travels between zones in seconds: the walk to the dock, the boat's Tuning.JOURNEY.LINK_S, the walk on", function()
    -- standing on zone 1's dock; zone 2's step is 100 yd from its dock
    local r = RE.simulate(db, player(20, 0, 1, 90, 90), { step(2, 10, 20, { 101, "pickup" }) })
    assert.near(T.JOURNEY.LINK_S.boat + 100 / 7 + 30, r.seconds, 1e-9)
    -- the evaluator's travel left the engine's Tuning as it was
    assert.equals(0.2, ns.Tuning.TRAVEL_XP_PER_YD)
    assert.equals(T, ns.Tuning)
  end)

  it("is deterministic and leaves its inputs alone", function()
    local s = player(20, RE.XP_TO_LEVEL[20] - 500, 1, 10, 10)
    local steps = { step(1, 10, 30, turnin(102)), step(1, 10, 20, turnin(101)), step(2, 10, 20, turnin(104)) }
    local s0, steps0 = deepCopy(s), deepCopy(steps)
    local a = RE.simulate(db, s, steps)
    local b = RE.simulate(db, s, steps)
    assert.same(a, b)
    assert.same(s0, s)
    assert.same(steps0, steps)
  end)
end)

describe("RouteEval.partLog", function()
  it("picks up every third of the zone's quests (ascending IDs) and does every second objective", function()
    local data = world()
    data.quests = {
      [200] = Q("Grey One", 10, 1, 20, 20, 100, { objectives = 1 }), -- grey at 20: not the zone's
      [201] = Q("A", 20, 1, 20, 20, 100, { objectives = 2 }),
      [202] = Q("B", 20, 1, 20, 20, 100, { objectives = 1 }),
      [203] = Q("C", 20, 1, 20, 20, 100, { objectives = 1 }),
      [204] = Q("D", 20, 1, 20, 20, 100, { objectives = 1 }),
      [205] = Q("E", 20, 1, 20, 20, 100, { objectives = 2 }),
      [206] = Q("F", 20, 1, 20, 20, 100, { objectives = 1 }),
      [207] = Q("G", 20, 1, 20, 20, 100),                    -- a delivery: no objective
      [208] = Q("Elsewhere", 20, 2, 20, 20, 100, { objectives = 1 }),
    }
    local db = ns.DB.new(data)
    local log = RE.partLog(ns, db, player(20, 0, 1, 50, 50), 1)
    assert.same({
      [201] = { complete = false, objectives = { [1] = { finished = true } } },
      [204] = { complete = true, objectives = { [1] = { finished = true } } },
      [207] = { complete = true, objectives = {} },
    }, log)
  end)
end)

describe("RouteEval.expiringStep", function()
  it("is the first step with an action on a quest that loses value at the next level, or of levels lo..hi", function()
    local db = ns.DB.new(world())
    local steps = { step(1, 10, 30, turnin(102)), step(1, 10, 40, turnin(103)), step(1, 10, 20, turnin(101)) }
    -- at 20: 101 (level 15) drops from 100% to 80% at 21; 103 (level 10) is at the 10% floor
    -- already, 102 (level 20) keeps 100%
    assert.equals(3, RE.expiringStep(db, steps, 20))
    assert.equals(2, RE.expiringStep(db, steps, 20, 10, 10))
    assert.is_nil(RE.expiringStep(db, steps, 20, 16, 19))
  end)
end)

describe("RouteEval.run: order A against order B", function()
  it("compares two route builders on the same cases, per case and in total", function()
    local db = ns.DB.new(world())
    local s = player(20, RE.XP_TO_LEVEL[20] - 500, 1, 10, 10)
    local cases = { { key = "L20 test", label = "L20 test", state = s, mapID = 1 } }
    local function A() return { step(1, 10, 30, turnin(102)), step(1, 10, 20, turnin(101)) } end
    local function B() return { step(1, 10, 20, turnin(101)), step(1, 10, 30, turnin(102)) } end
    local report = RE.run(db, cases, { { name = "A", route = A }, { name = "B", route = B } })
    local row = report.rows[1]
    assert.equals(1800, row.results[1].xp)
    assert.equals(2000, row.results[2].xp)
    assert.equals(200, row.delta.xp)
    assert.near(200 / 1800, row.delta.xpPct, 1e-9)
    -- A walks 200 + 100 yd, B 100 + 100 yd
    assert.near(-100 / 7, row.delta.seconds, 1e-9)
    assert.near((-100 / 7) / (300 / 7 + 60), row.delta.secondsPct, 1e-9)
    assert.equals(1800, report.totals[1].xp)
    assert.equals(2000, report.totals[2].xp)
    -- the same run again gives the same report
    assert.same(report, RE.run(db, cases, { { name = "A", route = A }, { name = "B", route = B } }))
  end)
end)
