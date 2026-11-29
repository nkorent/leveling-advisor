local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.data())
local S18, S20, with, stepOf = H.states.S18, H.states.S20, H.with, H.stepOf
local Candidates, Route = ns.Candidates, ns.Route

-- Compact view of a route: per step, "questID:kind" action labels plus counts and xp.
local function summary(steps)
  local out = {}
  for i, st in ipairs(steps) do
    local labels = {}
    for j, a in ipairs(st.actions) do labels[j] = a[1] .. ":" .. a[2] end
    out[i] = { actions = labels, counts = st.counts, xp = st.xp }
  end
  return out
end

-- The distinct map IDs of the steps, sorted.
local function mapsOf(steps)
  local seen, out = {}, {}
  for _, st in ipairs(steps) do
    if not seen[st.mapID] then seen[st.mapID] = true; out[#out + 1] = st.mapID end
  end
  table.sort(out)
  return out
end

local function allNumeric(steps)
  for _, st in ipairs(steps) do
    if type(st.x) ~= "number" or type(st.y) ~= "number" then return false end
  end
  return true
end

describe("Route.forZone", function()
  it("picks up before objectives before turn-in", function()
    local steps = Route.forZone(db, S18, 1439, Candidates.build(db, S18), {})
    assert.is_true(stepOf(steps, 4763, "pickup") < stepOf(steps, 4763, "objective"))
    assert.is_true(stepOf(steps, 4763, "objective") <= stepOf(steps, 4763, "turnin"))
    assert.is_true(stepOf(steps, 966, "objective") <= stepOf(steps, 966, "turnin"))
  end)
  it("first step is the hub at the player's feet when nothing weighs more nearby", function()
    local s = with(S18, { log = { [966] = { complete = false } },
      completed = { [4762] = true, [965] = true, [4730] = true, [5061] = true } })
    local steps = Route.forZone(db, s, 1439, Candidates.build(db, s), { improve = false })
    assert.equals(1, stepOf(steps, 4763, "pickup"))
  end)
  it("first step is the best-scoring hub: a turn-in and a pickup 134 yd off beat a lone pickup at 51 yd", function()
    -- 1.5 / (134 + 150) > 0.5 / (51 + 150) (0.6.1 Task 13)
    local steps = Route.forZone(db, S18, 1439, Candidates.build(db, S18), { improve = false })
    assert.same({ 1, 1, 2 }, { stepOf(steps, 4730, "turnin"), stepOf(steps, 5061, "pickup"), stepOf(steps, 4763, "pickup") })
  end)
  it("extends a chain inside the route", function()
    local s = with(S18, { completed = { [965] = true } })
    local steps = Route.forZone(db, s, 1439, Candidates.build(db, s), {})
    assert.is_true(stepOf(steps, 4762, "turnin") <= stepOf(steps, 4763, "pickup"))
  end)
  it("ignored prerequisite blocks its follow-up", function()
    local s = with(S18, { completed = { [965] = true }, ignored = { [4762] = true } })
    local steps = Route.forZone(db, s, 1439, Candidates.build(db, s), {})
    assert.is_nil(stepOf(steps, 4763, "pickup"))
  end)
  it("includes recommended dungeon pickups only", function()
    -- level 22: 1275 (level 24) is yellow; at 20 it is orange and never routed
    local S22 = H.states.S22
    local c = Candidates.build(db, S22)
    assert.is_nil(stepOf(Route.forZone(db, S22, 1439, c, {}), 1275, "pickup"))
    assert.is_not_nil(stepOf(Route.forZone(db, S22, 1439, c, { dungeonKey = "BFD" }), 1275, "pickup"))
  end)
  it("leaves out another dungeon's quest when BFD is recommended", function()
    -- 1486 (Wailing Caverns) is eligible at S20 and its giver stands in Darkshore
    local c = Candidates.build(db, S20)
    assert.equals("eligible", H.candidateFor(c, 1486).status)
    assert.is_nil(stepOf(Route.forZone(db, S20, 1439, c, { dungeonKey = "BFD" }), 1486, "pickup"))
    assert.is_not_nil(stepOf(Route.forZone(db, S20, 1439, c, { dungeonKey = "WC" }), 1486, "pickup"))
  end)
  -- 0.6.1 #44: a dungeon quest is routed only as a pickup, and only while it can be taken
  it("gives a recommended dungeon's quest in the log no step", function()
    local S22 = H.states.S22
    local log = { [1275] = { complete = false } }
    for id, e in pairs(S22.log) do log[id] = e end
    local s = with(S22, { log = log })
    local c = Candidates.build(db, s)
    assert.equals("progress", H.candidateFor(c, 1275).status)
    local steps = Route.forZone(db, s, 1439, c, { dungeonKey = "BFD" })
    assert.is_nil(stepOf(steps, 1275, "pickup"))
    assert.is_nil(stepOf(steps, 1275, "objective"))
    assert.is_nil(stepOf(steps, 1275, "turnin"))
  end)
  it("lists each step's actions, counts and turn-in XP (greedy order)", function()
    local steps = Route.forZone(db, S18, 1439, Candidates.build(db, S18), { improve = false })
    assert.same({
      { actions = { "4730:turnin", "5061:pickup", "5061:turnin" }, counts = { pickup = 1, objective = 0, turnin = 2 }, xp = 2180 },
      { actions = { "4763:pickup" }, counts = { pickup = 1, objective = 0, turnin = 0 }, xp = 0 },
      { actions = { "7003:pickup", "7003:turnin" }, counts = { pickup = 1, objective = 0, turnin = 1 }, xp = 500 },
      { actions = { "4763:objective" }, counts = { pickup = 0, objective = 1, turnin = 0 }, xp = 0 },
      { actions = { "966:objective", "966:turnin", "967:pickup", "967:objective", "967:turnin" },
        counts = { pickup = 1, objective = 2, turnin = 2 }, xp = 2350 },
      { actions = { "1000:pickup", "1000:objective", "1000:turnin" }, counts = { pickup = 1, objective = 1, turnin = 1 }, xp = 1500 },
      { actions = { "4763:turnin" }, counts = { pickup = 0, objective = 0, turnin = 1 }, xp = 1700 },
    }, summary(steps))
  end)
  it("puts every step on the zone map with numeric coordinates", function()
    local steps = Route.forZone(db, S18, 1439, Candidates.build(db, S18), {})
    assert.same({ 1439 }, mapsOf(steps))
    assert.is_true(allNumeric(steps))
  end)
  it("returns an empty route for a map with no quests", function()
    assert.same({}, Route.forZone(db, S18, 9999, Candidates.build(db, S18), {}))
  end)

  it("gives no turn-in when an objective is off this map", function()
    local d = H.dbWith(ns, function(data) data.quests[4762][13] = { { 1440, 50.0, 35.0 } } end)
    local s = with(S18, { completed = { [965] = true } })
    local steps = Route.forZone(d, s, 1439, Candidates.build(d, s), {})
    assert.is_not_nil(stepOf(steps, 4762, "pickup"))
    assert.is_nil(stepOf(steps, 4762, "objective"))
    assert.is_nil(stepOf(steps, 4762, "turnin"))
    assert.is_nil(stepOf(steps, 4763, "pickup"))
  end)
  it("gives no turn-in for a progress quest without points", function()
    local d = H.dbWith(ns, function(data) data.quests[966][13] = nil end)
    local steps = Route.forZone(d, S18, 1439, Candidates.build(d, S18), {})
    assert.is_nil(stepOf(steps, 966, "turnin"))
    assert.is_nil(stepOf(steps, 967, "pickup"))
  end)
  it("treats an eligible quest without points as a delivery", function()
    local greedy = Route.forZone(db, S18, 1439, Candidates.build(db, S18), { improve = false })
    assert.same({ "4730:turnin", "5061:pickup", "5061:turnin" }, summary(greedy)[1].actions)
    local better = Route.forZone(db, S18, 1439, Candidates.build(db, S18), {})
    assert.equals(stepOf(better, 5061, "pickup"), stepOf(better, 5061, "turnin"))
  end)
  it("drops a breadcrumb whose target is in the route", function()
    local s = with(S18, { log = {}, completed = { [965] = true, [4762] = true } })
    local c = Candidates.build(db, s)
    assert.is_not_nil(H.candidateFor(c, 7006)) -- the breadcrumb is a candidate
    local steps = Route.forZone(db, s, 1439, c, {})
    assert.is_not_nil(stepOf(steps, 966, "pickup"))
    assert.is_nil(stepOf(steps, 7006, "pickup"))
  end)

  it("keeps a breadcrumb that its target requires (363 -> 364 shape)", function()
    -- 966 requires 7006 (all), while 7006 is flagged breadcrumbOf 966
    local d = H.dbWith(ns, function(data) data.quests[966][19] = { all = { 965, 7006 } } end)
    local s = with(S18, { log = {}, completed = { [965] = true } })
    local steps = Route.forZone(d, s, 1439, Candidates.build(d, s), {})
    assert.is_not_nil(stepOf(steps, 7006, "pickup"))
    assert.is_not_nil(stepOf(steps, 966, "pickup"))
    assert.is_true(stepOf(steps, 7006, "turnin") <= stepOf(steps, 966, "pickup"))
  end)
  it("keeps a breadcrumb that its target lists in prereq.any", function()
    local d = H.dbWith(ns, function(data) data.quests[966][19] = { any = { 7006, 4762 } } end)
    local s = with(S18, { log = {}, completed = { [965] = true } })
    local steps = Route.forZone(d, s, 1439, Candidates.build(d, s), {})
    assert.is_not_nil(stepOf(steps, 7006, "pickup"))
    assert.is_not_nil(stepOf(steps, 966, "pickup"))
  end)

  describe("exclusive quests (7005 is exclusive with 965)", function()
    local none = with(S18, { log = {}, completed = {} })
    local function routeWith(xp7005)
      local d = H.dbWith(ns, function(data) data.quests[7005][17] = xp7005 end)
      return Route.forZone(d, none, 1439, Candidates.build(d, none), {})
    end

    it("keeps 965 (675 XP) over 7005 (500 XP)", function()
      local steps = routeWith(500)
      assert.is_not_nil(stepOf(steps, 965, "pickup"))
      assert.is_nil(stepOf(steps, 7005, "pickup"))
    end)
    it("keeps 7005 when it is worth more, and drops 965's chain with it", function()
      local steps = routeWith(900)
      assert.is_not_nil(stepOf(steps, 7005, "pickup"))
      assert.is_nil(stepOf(steps, 965, "pickup"))
      assert.is_nil(stepOf(steps, 966, "pickup"))
      assert.is_nil(stepOf(steps, 967, "pickup"))
    end)
    it("keeps the lower quest ID on a tie", function()
      local steps = routeWith(675)
      assert.is_not_nil(stepOf(steps, 965, "pickup"))
      assert.is_nil(stepOf(steps, 7005, "pickup"))
    end)
  end)
  it("drops quests with cyclic prerequisites without hanging", function()
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      local x, y = H.copyRec(q[7003]), H.copyRec(q[7003])
      x[19] = { all = { 8002 } }; y[19] = { all = { 8001 } }
      q[8001], q[8002] = x, y
    end)
    local steps = Route.forZone(d, S18, 1439, Candidates.build(d, S18), {})
    assert.is_nil(stepOf(steps, 8001, "pickup"))
    assert.is_nil(stepOf(steps, 8002, "pickup"))
  end)
  it("starts at the hub with the most pickups when the player is off-map", function()
    -- 4730 and 5061 share a hub (2 pickups); every other hub has at most 1
    local s = with(S18, { mapID = 1440, x = 50, y = 50, log = {}, ignored = { [966] = true, [7006] = true } })
    local steps = Route.forZone(db, s, 1439, Candidates.build(db, s), { improve = false })
    assert.same({ "4730:pickup", "4730:turnin", "5061:pickup", "5061:turnin" }, summary(steps)[1].actions)
    assert.equals(2, steps[1].counts.pickup)
  end)
  it("starts at the hub made first when the player is off-map and the hubs tie on pickups", function()
    -- one pickup at every hub: the first hub in quest ID order, 1000's at 60.3, 20.3, wins
    local s = with(S18, { mapID = 1440, x = 50, y = 50, log = {}, ignored = { [966] = true, [7006] = true,
      [5061] = true } })
    local steps = Route.forZone(db, s, 1439, Candidates.build(db, s), { improve = false })
    assert.same({ "1000:pickup", "1000:objective", "1000:turnin" }, summary(steps)[1].actions)
    assert.equals(1, steps[1].counts.pickup)
  end)
end)

-- Level fit (0.3.0): the zone route visits yellow and green quests only (complete quests are
-- turned in at any level).
describe("Route.forZone level fit", function()
  local function route(d, s)
    return Route.forZone(d, s, 1439, Candidates.build(d, s), {})
  end
  local function routedIDs(steps)
    local seen = {}
    for _, st in ipairs(steps) do
      for _, a in ipairs(st.actions) do seen[a[1]] = true end
    end
    return seen
  end

  it("leaves out an orange quest at the player's feet", function()
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[8501] = H.copyRec(q[4763]); q[8501][19] = nil; q[8501][6] = 21
    end)
    local steps = route(d, S18)
    assert.is_nil(routedIDs(steps)[8501])
    assert.is_not_nil(stepOf(steps, 4763, "pickup"))
  end)

  it("leaves out an orange chain follow-up (the chain extension)", function()
    -- 965 done, 4762 open: 4763 (now level 21) would follow 4762's turn-in
    local d = H.dbWith(ns, function(data) data.quests[4763][6] = 21 end)
    local steps = route(d, with(S18, { completed = { [965] = true } }))
    assert.is_not_nil(stepOf(steps, 4762, "turnin"))
    assert.is_nil(stepOf(steps, 4763, "pickup"))
  end)

  it("leaves out an orange in-progress quest; a yellow one stays", function()
    local steps = route(db, S18)
    assert.is_not_nil(stepOf(steps, 966, "objective")) -- 966 is level 18, in the log
    local d = H.dbWith(ns, function(data) data.quests[966][6] = 21 end)
    local ids = routedIDs(route(d, S18))
    assert.is_nil(ids[966])
    assert.is_nil(ids[967]) -- its follow-up waits too
  end)

  it("still turns in a complete orange quest", function()
    local d = H.dbWith(ns, function(data) data.quests[4730][6] = 22 end) -- 4730 is complete in S18's log
    assert.is_not_nil(stepOf(route(d, S18), 4730, "turnin"))
  end)

  it("no step has a quest that is not yellow or green, apart from turn-ins", function()
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[8501] = H.copyRec(q[4763]); q[8501][19] = nil; q[8501][6] = 21
      q[5061][5] = 19
    end)
    for id in pairs(routedIDs(route(d, S18))) do
      local q = d:quest(id)
      local fit = ns.Difficulty.color(q.level, S18.level, S18.greyAtOrBelow)
      assert.is_true(fit == "yellow" or fit == "green" or id == 4730, id .. " is " .. fit)
    end
  end)
end)

-- The owner's addition (0.6.1 Task 13): the next stop is weighed. A ready hub scores the
-- weights of its ready actions (Tuning.ROUTE_WEIGHT) over its distance plus ROUTE_NEAR_YD;
-- the best score wins, so objectives clustered at one place go first when it makes sense.
describe("Route.forZone: the weighed next stop", function()
  -- Darkshore (1439) is 6000 x 4000 yd: one map unit across is 60 yd. The player stands at
  -- 10, 50. Each quest is in the log with one kill objective at one point; its giver and
  -- turn-in are far off at 90, 90.
  local function dbOf(points)
    local data = H.data()
    data.quests = {}
    for i, p in ipairs(points) do
      data.quests[9100 + i] = { "Hunt " .. i, 1, nil, nil, 15, 18, 1, 1439, 0, nil,
        { 1, 3001, 1439, 90.0, 90.0 }, { 1, 3001, 1439, 90.0, 90.0 }, { { 1439, p[1], p[2], 1 } },
        "Kill 10 beasts.", nil, nil, 1000, 1, nil, nil, nil, nil, nil, nil, nil,
        { { 1, 500 + i, "Beast " .. i, 10 } } }
    end
    return ns.DB.new(data)
  end
  local function stateOf(n)
    local log = {}
    for i = 1, n do log[9100 + i] = { complete = false } end
    return with(S18, { x = 10.0, y = 50.0, completed = {}, log = log })
  end
  local function firstIDs(steps)
    local ids = {}
    for _, a in ipairs(steps[1].actions) do ids[#ids + 1] = a[1] end
    table.sort(ids)
    return ids
  end

  it("goes to 3 ready objectives 400 yd away before 1 at 150 yd", function()
    -- 400 yd = 6.67 units east; 150 yd = 2.5 units west
    local d = dbOf({ { 16.67, 50.0 }, { 16.67, 50.5 }, { 16.67, 49.5 }, { 7.5, 50.0 } })
    local s = stateOf(4)
    for _, improve in ipairs({ false, true }) do
      local steps = Route.forZone(d, s, 1439, Candidates.build(d, s), { improve = improve })
      assert.same({ 9101, 9102, 9103 }, firstIDs(steps))
      assert.same({ 9104 }, firstIDs({ steps[2] }))
    end
  end)

  it("goes to 1 ready objective 150 yd away before 3 at 3000 yd", function()
    -- 3000 yd = 50 units east
    local d = dbOf({ { 60.0, 50.0 }, { 60.0, 50.5 }, { 60.0, 49.5 }, { 7.5, 50.0 } })
    local s = stateOf(4)
    local steps = Route.forZone(d, s, 1439, Candidates.build(d, s), {})
    assert.same({ 9104 }, firstIDs(steps))
    assert.same({ 9101, 9102, 9103 }, firstIDs({ steps[2] }))
  end)

  it("weighs a pickup at half an objective", function()
    local T = ns.Tuning
    assert.same({ objective = 1.0, turnin = 1.0, pickup = 0.5 }, T.ROUTE_WEIGHT)
    assert.equals(150, T.ROUTE_NEAR_YD)
  end)
end)

-- 0.6.1 Task 13 (owner bug): an objective is done when that objective is finished, not
-- only with its whole quest. Each objective action carries its point's objective index
-- (field 13), and the route is built from the remaining actions only.
describe("Route.forZone: per-objective progress", function()
  -- 9201 "Two Places": objective 1 at 70, 70 and objective 2 at 20, 80; giver and turn-in
  -- at 45, 45. 9202 "Three Dens": one objective at three points. Both in S18's log.
  local function dbOf(edit)
    local data = H.data()
    local function rec(name, points, objectives)
      return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 45.0, 45.0 },
        { 1, 3002, 1439, 45.0, 45.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
        nil, nil, nil, objectives }
    end
    data.quests[9201] = rec("Two Places", { { 1439, 70.0, 70.0, 1 }, { 1439, 20.0, 80.0, 2 } },
      { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
    data.quests[9202] = rec("Three Dens", { { 1439, 60.0, 60.0, 1 }, { 1439, 30.0, 70.0, 1 }, { 1439, 50.0, 85.0, 1 } },
      { { 1, 603, "Den Wolf", 10 } })
    if edit then edit(data.quests) end
    return ns.DB.new(data)
  end
  local function stateWith(log9201, log9202)
    local log = { [966] = { complete = false }, [4730] = { complete = true } }
    log[9201], log[9202] = log9201, log9202
    return with(S18, { log = log })
  end
  local function objectives(steps, questID)
    local out = {}
    for _, st in ipairs(steps) do
      for _, a in ipairs(st.actions) do
        if a[1] == questID and a[2] == "objective" then out[#out + 1] = a[3] or "-" end
      end
    end
    table.sort(out, function(x, y) return tostring(x) < tostring(y) end)
    return out
  end
  local function route(d, s) return Route.forZone(d, s, 1439, Candidates.build(d, s), {}) end

  it("an objective action carries its point's objective index", function()
    local d = dbOf()
    local steps = route(d, stateWith({ complete = false }, { complete = false }))
    assert.same({ 1, 2 }, objectives(steps, 9201))
    assert.same({ 1, 1, 1 }, objectives(steps, 9202))
    -- a point that names no objective has no index
    assert.same({ "-" }, objectives(steps, 966))
  end)

  it("leaves out a finished objective's points; the other objective and the turn-in stay", function()
    local d = dbOf()
    local s = stateWith({ complete = false, objectives = { [1] = { have = 8, need = 8, finished = true },
      [2] = { have = 1, need = 6, finished = false } } }, nil)
    local steps = route(d, s)
    assert.same({ 2 }, objectives(steps, 9201))
    assert.is_not_nil(stepOf(steps, 9201, "turnin"))
    assert.is_true(stepOf(steps, 9201, "objective") <= stepOf(steps, 9201, "turnin"))
  end)

  it("one objective at three points: finished, all three are left out", function()
    local d = dbOf()
    local s = stateWith(nil, { complete = false, objectives = { [1] = { have = 10, need = 10, finished = true } } })
    local steps = route(d, s)
    assert.same({}, objectives(steps, 9202))
    -- no point left and the game does not call it complete yet: no turn-in (review I2); the
    -- complete flag, which comes with the last objective, makes it one
    assert.is_nil(stepOf(steps, 9202, "turnin"))
    s = stateWith(nil, { complete = true, objectives = { [1] = { have = 10, need = 10, finished = true } } })
    assert.is_not_nil(stepOf(route(d, s), 9202, "turnin"))
  end)

  it("a complete quest has only its turn-in left", function()
    local d = dbOf()
    local steps = route(d, stateWith({ complete = true }, nil))
    assert.same({}, objectives(steps, 9201))
    assert.is_not_nil(stepOf(steps, 9201, "turnin"))
  end)

  it("a finished objective off this map no longer keeps the turn-in out", function()
    local d = dbOf(function(q) q[9201][13][1] = { 1440, 70.0, 70.0, 1 } end)
    local open = route(d, stateWith({ complete = false }, nil))
    assert.is_nil(stepOf(open, 9201, "turnin"))
    local s = stateWith({ complete = false, objectives = { [1] = { have = 8, need = 8, finished = true } } }, nil)
    local steps = route(d, s)
    assert.same({ 2 }, objectives(steps, 9201))
    assert.is_not_nil(stepOf(steps, 9201, "turnin"))
  end)

  it("without per-objective progress the whole-quest rule stays", function()
    local d = dbOf()
    local steps = route(d, stateWith({ complete = false }, { complete = false }))
    assert.same({ 1, 2 }, objectives(steps, 9201))
    assert.same({ 1, 1, 1 }, objectives(steps, 9202))
  end)
end)

-- 0.6.1 Task 13 fix round 1.
describe("Route.forZone: fix round 1", function()
  local function rec(name, giver, points, objectives)
    return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, giver[1], giver[2] },
      { 1, 3002, 1439, giver[1], giver[2] }, points, "Do it.", nil, nil, 1000, 1, nil, nil, nil, nil,
      nil, nil, nil, objectives }
  end

  -- Review I2: a quest still in progress gets no turn-in once its pointed objectives are
  -- done while another objective (without a point) is open: the NPC would not take it.
  describe("the turn-in of a quest in progress", function()
    local function dbOf()
      local data = H.data()
      data.quests[9203] = rec("Pelts and Thread", { 45.0, 45.0 }, { { 1439, 70.0, 70.0, 1 } },
        { { 3, 701, "Duskbat Pelt", 5 }, { 3, 702, "Coarse Thread" } })
      return ns.DB.new(data)
    end
    local function stateWith(entry)
      return with(S18, { log = { [966] = { complete = false }, [4730] = { complete = true }, [9203] = entry } })
    end
    local function route(d, s) return Route.forZone(d, s, 1439, Candidates.build(d, s), {}) end

    it("is routed after its remaining points, as before", function()
      local d = dbOf()
      local steps = route(d, stateWith({ complete = false }))
      assert.is_true(stepOf(steps, 9203, "objective") <= stepOf(steps, 9203, "turnin"))
    end)

    it("is left out once no point is left and the quest is not complete", function()
      local d = dbOf()
      local steps = route(d, stateWith({ complete = false, objectives = {
        [1] = { have = 5, need = 5, finished = true }, [2] = { have = 0, need = 1, finished = false } } }))
      assert.is_nil(stepOf(steps, 9203, "objective"))
      assert.is_nil(stepOf(steps, 9203, "turnin"))
      -- even with every data objective finished: only the game's complete flag counts
      steps = route(d, stateWith({ complete = false, objectives = {
        [1] = { have = 5, need = 5, finished = true }, [2] = { have = 1, need = 1, finished = true } } }))
      assert.is_nil(stepOf(steps, 9203, "turnin"))
      assert.is_not_nil(stepOf(route(d, stateWith({ complete = true })), 9203, "turnin"))
    end)
  end)

  -- Minor 8: hysteresis. A re-plan keeps the current target (opts.keep: its quest, kind and
  -- objective index) while it is ready, unless another stop scores ROUTE_SWITCH_GAIN (1.25)
  -- times better.
  describe("keeping the current target", function()
    -- The player at 10, 50; 9204's objective A at 15, 50 (300 yd east), 9205's objective B at
    -- x west of the player (B's distance sets its score). Turn-ins far off at 90, 90.
    local function dbOf(bx)
      local data = H.data()
      data.quests = {}
      data.quests[9204] = rec("Hunt A", { 90.0, 90.0 }, { { 1439, 15.0, 50.0, 1 } }, { { 1, 801, "Boar", 10 } })
      data.quests[9205] = rec("Hunt B", { 90.0, 90.0 }, { { 1439, bx, 50.0, 1 } }, { { 1, 802, "Wolf", 10 } })
      return ns.DB.new(data)
    end
    local function state(objectives)
      return with(S18, { x = 10.0, y = 50.0, completed = {},
        log = { [9204] = { complete = false, objectives = objectives }, [9205] = { complete = false } } })
    end
    local KEEP_A = { questID = 9204, kind = "objective", objectiveIndex = 1 }
    local function first(d, s, keep)
      return Route.forZone(d, s, 1439, Candidates.build(d, s), { keep = keep })[1].actions[1][1]
    end

    it("keeps it when another stop is less than 25% better", function()
      -- A: 1 / (300 + 150); B at 240 yd: 1 / (240 + 150), 15% better
      local d, s = dbOf(6.0), state()
      assert.equals(9205, first(d, s))
      assert.equals(9204, first(d, s, KEEP_A))
    end)

    it("switches when another stop is at least 25% better", function()
      -- B at 204 yd: 1 / 354, 27% better than 1 / 450
      local d, s = dbOf(6.6), state()
      assert.equals(9205, first(d, s, KEEP_A))
    end)

    it("switches when the kept target is no longer ready", function()
      local d = dbOf(6.0)
      assert.equals(9205, first(d, state({ [1] = { have = 10, need = 10, finished = true } }), KEEP_A))
    end)

    it("has the gain in Tuning", function()
      assert.equals(1.25, ns.Tuning.ROUTE_SWITCH_GAIN)
    end)
  end)
end)
