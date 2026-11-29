-- Journey.plan (0.7.0 Task 4) on a small synthetic world of three continents:
--   Westland (A): West Vale 101 and East Vale 102 (neutral), Red Keep 103 (the Horde's capital).
--   Eastland (B): North Isle 201 and South Isle 202.
--   Farland (C): Lost Isle 301, with no link at all.
--   A boat 101 (20, 50) <-> 201 (80, 50) for everyone; a Horde zeppelin 102 (80, 50) <-> 202 (20, 50).
-- Every zone's yards are its rect times its continent's yards (36000 x 24000), so walking
-- within a zone and across zones measure alike: 1% of a 0.2-wide zone is 72 yd east-west.
local H = require("spec.helpers.engine")

local A, B, C = 1414, 1415, 9001
local CW, CH = 36000, 24000

local function zone(name, continent, rect, extra)
  local z = {
    name = name, continent = continent, faction = 3, minLevel = 1, maxLevel = 60, live = true, complete = true,
    yards = { (rect[2] - rect[1]) * CW, (rect[4] - rect[3]) * CH }, rect = rect, links = {},
  }
  for k, v in pairs(extra or {}) do z[k] = v end
  return z
end

local function link(to, kind, x, y, faction)
  return { to = to, kind = kind, x = x, y = y, label = kind .. " to " .. to, faction = faction }
end

-- A quest row whose turn-in is `t` = { kind, id, mapID, x, y, name } (nil: none).
local function quest(name, t)
  return { name, 3, nil, nil, 1, 10, 1, t and t[3] or 101, 0, nil, { 1, 1, 101, 50, 50, "Giver" }, t }
end

local function world(edit)
  local data = {
    npcs = {}, dungeons = {}, meta = {},
    continents = {
      [A] = { name = "Westland", yards = { CW, CH } },
      [B] = { name = "Eastland", yards = { CW, CH } },
      [C] = { name = "Farland", yards = { CW, CH } },
    },
    zones = {
      [101] = zone("West Vale", A, { 0.10, 0.30, 0.40, 0.60 }),
      [102] = zone("East Vale", A, { 0.60, 0.80, 0.40, 0.60 }),
      [103] = zone("Red Keep", A, { 0.40, 0.50, 0.10, 0.20 }, { kind = "city", faction = 2 }),
      [201] = zone("North Isle", B, { 0.10, 0.30, 0.10, 0.30 }),
      [202] = zone("South Isle", B, { 0.60, 0.80, 0.60, 0.80 }),
      [301] = zone("Lost Isle", C, { 0.40, 0.60, 0.40, 0.60 }),
    },
    quests = {
      [1] = quest("Ada's first", { 1, 5001, 101, 40, 50, "Ada" }),
      [2] = quest("Ada's second", { 1, 5001, 101, 40, 50, "Ada" }),
      [3] = quest("Bo's", { 1, 5002, 101, 60, 40, "Bo" }),
      [4] = quest("Cy's", { 1, 6001, 201, 50, 50, "Cy" }),
      [5] = quest("The chest", { 2, 7001, 201, 30, 60, "Old Chest" }),
      [6] = quest("The herald's", { 1, 8001, 103, 50, 50, "Red Herald" }),
      [7] = quest("No turn-in"),
      [8] = quest("Nowhere", { 1, 5009, nil, nil, nil, "Lost NPC" }),
      [9] = quest("Far away", { 1, 9101, 301, 50, 50, "Hermit" }),
      [10] = quest("South", { 1, 6002, 202, 50, 50, "Dee" }),
      [11] = quest("East", { 1, 5003, 102, 52, 50, "Eve" }),
      [12] = quest("Close by", { 1, 5004, 101, 60, 50, "Flo" }),
      [13] = quest("Far west isle", { 1, 6003, 201, 10, 50, "Gus" }),
      [14] = quest("Far west isle too", { 1, 6004, 201, 15, 55, "Hal" }),
      [19] = quest("Ned's", { 1, 5005, 101, 65, 50, "Ned" }),
      [20] = quest("Ike's", { 1, 6005, 201, 60, 50, "Ike" }),
      [21] = quest("Jo's", { 1, 6006, 201, 30, 50, "Jo" }),
      -- Ada again, moved to East Vale
      [22] = quest("Ada's last", { 1, 5001, 102, 40, 50, "Ada" }),
      -- five stops where the Hearthstone's first leg needs the nearest-neighbour start
      [31] = quest("West 1", { 1, 5101, 101, 10, 55, "W1" }),
      [32] = quest("West 2", { 1, 5102, 101, 80, 10, "W2" }),
      [33] = quest("Isle 3", { 1, 6103, 201, 40, 5, "I3" }),
      [34] = quest("West 4", { 1, 5104, 101, 80, 25, "W4" }),
      [35] = quest("West 5", { 1, 5105, 101, 55, 30, "W5" }),
    },
  }
  data.zones[101].links = { link(201, "boat", 20, 50) }
  data.zones[201].links = { link(101, "boat", 80, 50) }
  data.zones[102].links = { link(202, "zeppelin", 80, 50, 2) }
  data.zones[202].links = { link(102, "zeppelin", 20, 50, 2) }
  if edit then edit(data) end
  return data
end

local function player(faction, mapID, x, y, done)
  local log = {}
  for _, id in ipairs(done or {}) do log[id] = { complete = true } end
  return {
    faction = faction, raceMask = 1, classMask = 1, level = 30, mapID = mapID, x = x, y = y,
    completed = {}, log = log, ignored = {},
  }
end

local function kinds(plan)
  local out = {}
  for i, s in ipairs(plan.steps) do out[i] = s.kind end
  return out
end

local function stepsOf(plan, kind)
  local out = {}
  for _, s in ipairs(plan.steps) do
    if s.kind == kind then out[#out + 1] = s end
  end
  return out
end

local function sumSeconds(plan)
  local t = 0
  for _, s in ipairs(plan.steps) do t = t + s.seconds end
  return t
end

describe("Journey.plan", function()
  local ns, db, T

  local function load(edit)
    db = ns.DB.new(world(edit))
  end

  before_each(function()
    ns = H.load()
    T = ns.Tuning.JOURNEY
    load()
  end)

  it("takes one boat between the turn-ins on two continents, and groups the turn-ins by NPC", function()
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 1, 2, 3, 4, 5 }), {})
    assert.same({ "turnin", "turnin", "boat", "turnin", "turnin" }, kinds(plan))
    -- 2-opt over the open path: Bo (60, 40) first, then Ada (40, 50) on the way to the dock
    assert.same({ 3 }, plan.steps[1].quests)
    assert.same({ 1, 2 }, plan.steps[2].quests)
    assert.equals(5001, plan.steps[2].npcID)
    assert.equals("Ada", plan.steps[2].label)
    local boat = plan.steps[3]
    assert.same({ 101, 20, 50, 201 }, { boat.mapID, boat.x, boat.y, boat.to })
    assert.equals("North Isle", boat.label)
    assert.same({ 201, 80, 50 }, { boat.arrive.mapID, boat.arrive.x, boat.arrive.y })
    assert.same({ 4 }, plan.steps[4].quests)
    assert.same({ 201, 50, 50 }, { plan.steps[4].mapID, plan.steps[4].x, plan.steps[4].y })
    -- an object turn-in has no npcID
    assert.same({ 5 }, plan.steps[5].quests)
    assert.is_nil(plan.steps[5].npcID)
    assert.equals("Old Chest", plan.steps[5].label)
    assert.same({}, plan.skipped)
    assert.is_true(plan.seconds > T.LINK_S.boat)
    assert.near(plan.seconds, sumSeconds(plan), 1e-6)
  end)

  it("groups an object's turn-ins by point, and what stands at one point into one step", function()
    load(function(data)
      data.quests[17] = quest("Another chest", { 2, 7001, 201, 70, 40, "Old Chest" })
      data.quests[18] = quest("The crate", { 2, 7002, 201, 30, 60, "Crate" })
    end)
    local plan = ns.Journey.plan(db, player("Alliance", 201, 50, 50, { 5, 17, 18 }), {})
    assert.same({ "turnin", "turnin" }, kinds(plan))
    local quests = { plan.steps[1].quests, plan.steps[2].quests }
    table.sort(quests, function(a, b) return a[1] < b[1] end)
    assert.same({ { 5, 18 }, { 17 } }, quests)
  end)

  it("plans an NPC who moved at each of its points (one stop per point)", function()
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 1, 2, 22 }), {})
    assert.same({ "turnin", "turnin" }, kinds(plan))
    assert.same({ { 1, 2 }, { 22 } }, { plan.steps[1].quests, plan.steps[2].quests })
    assert.same({ 101, 40, 50, 5001 }, { plan.steps[1].mapID, plan.steps[1].x, plan.steps[1].y, plan.steps[1].npcID })
    assert.same({ 102, 40, 50, 5001 }, { plan.steps[2].mapID, plan.steps[2].x, plan.steps[2].y, plan.steps[2].npcID })
  end)

  it("labels an NPC turn-in without a name in the quest data with the NPC's data name", function()
    load(function(data)
      data.npcs[5010] = { "Ivy", 3, 20, { { 101, 45, 50 } } }
      data.quests[16] = quest("Ivy's", { 1, 5010, 101, 45, 50 })
    end)
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 16 }), {})
    assert.same({ "Ivy", 5010 }, { plan.steps[1].label, plan.steps[1].npcID })
  end)

  it("costs a walk as Geo.distance / speed, across zones of one continent", function()
    local s = player("Alliance", 101, 50, 50, { 11 })
    local yards = ns.Geo.distance(db, { 101, 50, 50 }, { 102, 52, 50 })
    local plan = ns.Journey.plan(db, s, {})
    assert.same({ "turnin" }, kinds(plan))
    assert.near(yards / T.WALK_YDS, plan.seconds, 1e-6)
    assert.near(yards / 14, ns.Journey.plan(db, s, { speed = 14 }).seconds, 1e-6)
  end)

  it("never plans a turn-in in the other faction's capital, and lists it as skipped", function()
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 3, 6 }), {})
    assert.same({ 6 }, plan.skipped)
    for _, s in ipairs(plan.steps) do assert.are_not.equal(103, s.mapID) end
    -- the Horde hands it in
    local horde = ns.Journey.plan(db, player("Horde", 101, 50, 50, { 3, 6 }), {})
    assert.same({}, horde.skipped)
    assert.equals(103, horde.steps[#horde.steps].mapID)
  end)

  it("skips a turn-in with no place or no point", function()
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 7, 3, 8 }), {})
    assert.same({ 7, 8 }, plan.skipped)
    assert.same({ "turnin" }, kinds(plan))
    assert.same({ 3 }, plan.steps[1].quests)
  end)

  it("skips a turn-in on a continent no link reaches", function()
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 9, 12 }), {})
    assert.same({ 9 }, plan.skipped)
    assert.same({ { 12 } }, { plan.steps[1].quests })
  end)

  it("skips a turn-in in a zone that is not live, or unknown to the data", function()
    load(function(data)
      data.zones[202].live = false
      data.quests[15] = quest("Unknown map", { 1, 1234, 777777, 50, 50, "Ghost" })
    end)
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 10, 12, 15 }), {})
    assert.same({ 10, 15 }, plan.skipped)
  end)

  describe("the Hearthstone", function()
    local function hearth(mapID, x, y, name)
      return { point = { mapID = mapID, x = x, y = y }, name = name or "North Inn" }
    end

    it("is used once when its bind spot is next to the far cluster, saving at least 60 s", function()
      local s = player("Alliance", 101, 50, 50, { 3, 4, 5 })
      local without = ns.Journey.plan(db, s, {})
      local with = ns.Journey.plan(db, s, { hearth = hearth(201, 45, 52) })
      assert.equals(1, #stepsOf(with, "hearth"))
      assert.same({ "turnin", "hearth", "turnin", "turnin" }, kinds(with))
      local h = with.steps[2]
      -- used where the player stands after Bo's turn-in; it lands in the bind zone
      assert.same({ 101, 60, 40, 201 }, { h.mapID, h.x, h.y, h.to })
      assert.equals("North Inn", h.label)
      assert.same({ 201, 45, 52 }, { h.arrive.mapID, h.arrive.x, h.arrive.y })
      assert.equals(T.HEARTH_S, h.seconds)
      assert.is_true(with.seconds <= without.seconds - T.HEARTH_MIN_GAIN_S)
      assert.near(with.seconds, sumSeconds(with), 1e-6)
      assert.same({}, stepsOf(with, "boat"))
    end)

    it("can be the first leg, used where the player stands", function()
      local s = player("Alliance", 102, 50, 50, { 4, 5 })
      local plan = ns.Journey.plan(db, s, { hearth = hearth(201, 45, 52) })
      assert.same({ "hearth", "turnin", "turnin" }, kinds(plan))
      assert.same({ 102, 50, 50, 201 }, { plan.steps[1].mapID, plan.steps[1].x, plan.steps[1].y, plan.steps[1].to })
      -- from the bind spot Cy (50, 50) comes before the chest (30, 60)
      assert.same({ 4 }, plan.steps[2].quests)
      assert.is_true(plan.seconds <= ns.Journey.plan(db, s, {}).seconds - T.HEARTH_MIN_GAIN_S)
    end)

    it("is not used without a bind spot", function()
      local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 3, 4, 5 }), { hearth = nil })
      assert.same({}, stepsOf(plan, "hearth"))
      assert.equals(1, #stepsOf(plan, "boat"))
    end)

    it("is not used when it saves under 60 s, and is at 60 s or more", function()
      -- Flo at (60, 50) is 720 yd away (102.9 s). From a bind spot at (58, 50): 25 s + 144 yd
      -- (20.6 s) saves 57.3 s; at (59, 50): 25 s + 72 yd (10.3 s) saves 67.6 s.
      local s = player("Alliance", 101, 50, 50, { 12 })
      assert.same({ "turnin" }, kinds(ns.Journey.plan(db, s, { hearth = hearth(101, 58, 50) })))
      assert.same({ "hearth", "turnin" }, kinds(ns.Journey.plan(db, s, { hearth = hearth(101, 59, 50) })))
    end)

    it("reaches turn-ins only the bind spot leads to, from an island with no boat", function()
      -- Lost Isle has no link: Bo and Flo in West Vale are out of reach without the stone
      local bind = hearth(101, 55, 45, "West Inn")
      local s = player("Alliance", 301, 40, 40, { 3, 12 })
      local plan = ns.Journey.plan(db, s, { hearth = bind })
      assert.same({ "hearth", "turnin", "turnin" }, kinds(plan))
      assert.same({ 301, 40, 40, 101 }, { plan.steps[1].mapID, plan.steps[1].x, plan.steps[1].y, plan.steps[1].to })
      assert.same({}, plan.skipped)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
      -- the stone not ready: nothing to plan, both left to the player
      assert.same({ nil, "nothing", { 3, 12 } }, { ns.Journey.plan(db, s, {}) })
      -- the island's own turn-in first, then the stone
      s = player("Alliance", 301, 40, 40, { 3, 9, 12 })
      plan = ns.Journey.plan(db, s, { hearth = bind })
      assert.same({ "turnin", "hearth", "turnin", "turnin" }, kinds(plan))
      assert.same({ 9 }, plan.steps[1].quests)
      assert.same({ 301, 50, 50 }, { plan.steps[2].mapID, plan.steps[2].x, plan.steps[2].y })
      assert.same({}, plan.skipped)
      plan = ns.Journey.plan(db, s, {})
      assert.same({ "turnin" }, kinds(plan))
      assert.same({ 3, 12 }, plan.skipped)
    end)

    it("shortens both halves again after a stone mid-way", function()
      -- Without the stone: Ned (65, 50), Ada (40, 50), the boat, Ike (60, 50), Jo (30, 50). With
      -- it after West Vale, the West Vale half ends anywhere (Ada first is shorter) and the isle's
      -- half starts at the bind spot (25, 50), so Jo comes before Ike.
      local s = player("Alliance", 101, 50, 50, { 1, 19, 20, 21 })
      local without = ns.Journey.plan(db, s, {})
      assert.same({ { 19 }, { 1 }, { 20 }, { 21 } }, { without.steps[1].quests, without.steps[2].quests,
        without.steps[4].quests, without.steps[5].quests })
      local plan = ns.Journey.plan(db, s, { hearth = hearth(201, 25, 50) })
      assert.same({ "turnin", "turnin", "hearth", "turnin", "turnin" }, kinds(plan))
      assert.same({ { 1 }, { 19 }, { 21 }, { 20 } }, { plan.steps[1].quests, plan.steps[2].quests,
        plan.steps[4].quests, plan.steps[5].quests })
      -- the stone is used where the player stands after Ned's turn-in
      assert.same({ 101, 65, 50 }, { plan.steps[3].mapID, plan.steps[3].x, plan.steps[3].y })
    end)

    it("as the first leg, also tries the nearest-neighbour order from the bind spot", function()
      -- Found by a search over this world: 2-opt from the order planned from the player gives
      -- W5 W2 W4 W1 (10 s longer); the nearest neighbour from the bind spot, then 2-opt, gives
      -- W2 W4 W5 W1.
      local s = player("Alliance", 201, 95, 55, { 31, 32, 33, 34, 35 })
      local plan = ns.Journey.plan(db, s, { hearth = hearth(101, 35, 30) })
      assert.same({ "hearth", "turnin", "turnin", "turnin", "turnin", "boat", "turnin" }, kinds(plan))
      local order = {}
      for _, step in ipairs(plan.steps) do
        if step.quests then order[#order + 1] = step.quests[1] end
      end
      assert.same({ 32, 34, 35, 31, 33 }, order)
    end)

    it("as the first leg, also shortens the order planned from the player again from the bind spot", function()
      -- Found by a search over this world. On Lost Isle (no boat) every stop is out of reach, so
      -- the order from the player is Ned, W1, I3 (the stop list's order, then nearest). 2-opt
      -- from the bind spot turns it into I3, W1, Ned (2249 s); the nearest neighbour from the bind
      -- spot gives Ned, W1, I3 (2522 s).
      local plan = ns.Journey.plan(db, player("Alliance", 301, 50, 50, { 19, 31, 33 }), { hearth = hearth(201, 89, 83) })
      assert.same({ "hearth", "turnin", "boat", "turnin", "turnin" }, kinds(plan))
      assert.same({ { 33 }, { 31 }, { 19 } }, { plan.steps[2].quests, plan.steps[4].quests, plan.steps[5].quests })
      assert.near(2249.37, plan.seconds, 0.01)
    end)

    -- Five islands with no continent, joined only by one-way boats:
    --   Start Rock 505 (the player) -> Ferry Rock 501 (p1, a dead end) and -> East Vale 102 (p2);
    --   Ash Isle 502 (X) -> East Vale; Bay Isle 503 (Y) -> Ash Isle;
    --   Inn Isle 504 (the bind spot) -> Ash Isle (from its far shore) and -> Bay Isle.
    -- From the player the order is p1, X, p2, Y: two legs nothing leads along (p1 -> X, p2 -> Y).
    -- The stone saves the most before Y; X and p2, before it, are out of the player's reach.
    it("plans the stops before a mid-way stone that only the bind spot reaches after it", function()
      load(function(data)
        local function isle(id, name, links)
          data.zones[id] = zone(name, nil, { 0.10, 0.30, 0.40, 0.60 })
          data.zones[id].links = links
        end
        isle(501, "Ferry Rock", {})
        isle(502, "Ash Isle", { link(102, "boat", 60, 50) })
        isle(503, "Bay Isle", { link(502, "boat", 50, 50) })
        isle(504, "Inn Isle", { link(502, "boat", 10, 50), link(503, "boat", 50, 52) })
        isle(505, "Start Rock", { link(501, "boat", 52, 50), link(102, "boat", 48, 50) })
        data.quests[60] = quest("p1", { 1, 5060, 501, 52, 50, "Pia" })
        data.quests[61] = quest("X", { 1, 5061, 502, 20, 50, "Xan" })
        data.quests[62] = quest("p2", { 1, 5062, 102, 70, 50, "Pat" })
        data.quests[63] = quest("Y", { 1, 5063, 503, 50, 50, "Yul" })
      end)
      local s = player("Alliance", 505, 50, 50, { 60, 61, 62, 63 })
      local plan = ns.Journey.plan(db, s, { hearth = hearth(504, 50, 50) })
      assert.same({}, plan.skipped)
      assert.same({ "boat", "turnin", "hearth", "boat", "turnin", "boat", "turnin", "boat", "turnin" }, kinds(plan))
      local order = {}
      for _, step in ipairs(plan.steps) do
        if step.quests then order[#order + 1] = step.quests[1] end
      end
      assert.same({ 60, 63, 61, 62 }, order)
      assert.equals(501, plan.steps[3].mapID)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    it("is not used with a bind spot the data does not know, and raises no error", function()
      local s = player("Alliance", 101, 50, 50, { 3, 4, 5 })
      local plan
      assert.has_no.errors(function()
        plan = ns.Journey.plan(db, s, { hearth = { point = { mapID = 424242, x = 10, y = 10 }, name = "?" } })
      end)
      assert.same({}, stepsOf(plan, "hearth"))
      assert.has_no.errors(function() plan = ns.Journey.plan(db, s, { hearth = { name = "No point" } }) end)
      assert.same({}, stepsOf(plan, "hearth"))
    end)
  end)

  describe("flights", function()
    local function node(id, name, mapID, x, y)
      local continent, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
      return { nodeID = id, name = name, mapID = mapID, x = x, y = y, continent = continent, cx = cx, cy = cy }
    end

    it("flies between two known flight points far apart on one continent", function()
      local s = player("Alliance", 101, 50, 50, { 11 })
      local flights = {
        node(1, "West Roost", 101, 50, 45), node(2, "East Roost", 102, 50, 50), node(3, "Isle Roost", 201, 50, 50),
      }
      local walk = ns.Journey.plan(db, s, {})
      local plan = ns.Journey.plan(db, s, { flights = flights })
      assert.same({ "flight", "turnin" }, kinds(plan))
      local f = plan.steps[1]
      assert.same({ 101, 50, 45, 102, "East Roost" }, { f.mapID, f.x, f.y, f.to, f.label })
      assert.same({ 102, 50, 50 }, { f.arrive.mapID, f.arrive.x, f.arrive.y })
      local yards = ns.Geo.distance(db, { 101, 50, 45 }, { 102, 50, 50 })
      local walkTo = ns.Geo.distance(db, { 101, 50, 50 }, { 101, 50, 45 }) / T.WALK_YDS
      assert.near(walkTo + yards * T.FLIGHT_DETOUR / T.FLIGHT_YDS + T.FLIGHT_OVERHEAD_S, f.seconds, 1e-6)
      assert.is_true(plan.seconds < walk.seconds)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    it("never flies without known flight points, with one known point, or to another continent", function()
      local s = player("Alliance", 101, 50, 50, { 11 })
      assert.same({}, stepsOf(ns.Journey.plan(db, s, {}), "flight"))
      assert.same({}, stepsOf(ns.Journey.plan(db, s, { flights = { node(1, "West Roost", 101, 50, 45) } }), "flight"))
      local isle = player("Alliance", 101, 50, 50, { 4 })
      local plan = ns.Journey.plan(db, isle, { flights = { node(1, "West Roost", 101, 21, 50), node(3, "Isle Roost", 201, 50, 50) } })
      assert.same({ "boat", "turnin" }, kinds(plan))
    end)

    it("walks when walking is faster", function()
      local s = player("Alliance", 101, 50, 50, { 12 })
      local plan = ns.Journey.plan(db, s, { flights = { node(1, "West Roost", 101, 50, 45), node(2, "Near Roost", 101, 70, 50) } })
      assert.same({ "turnin" }, kinds(plan))
    end)
  end)

  it("never takes the other faction's zeppelin", function()
    -- beside the Horde zeppelin to South Isle
    local alliance = ns.Journey.plan(db, player("Alliance", 102, 80, 52, { 10 }), {})
    assert.same({}, stepsOf(alliance, "zeppelin"))
    assert.same({ "boat", "turnin" }, kinds(alliance))
    local horde = ns.Journey.plan(db, player("Horde", 102, 80, 52, { 10 }), {})
    assert.same({ "zeppelin", "turnin" }, kinds(horde))
    local z = horde.steps[1]
    assert.same({ 102, 80, 50, 202 }, { z.mapID, z.x, z.y, z.to })
    -- 96 yd to the dock (2% of 4800 yd), then the ride
    assert.near(96 / T.WALK_YDS + T.LINK_S.zeppelin, z.seconds, 1e-6)
  end)

  it("takes a tram or a portal like any other link", function()
    load(function(data)
      data.zones[101].links[#data.zones[101].links + 1] = link(202, "portal", 50, 52)
      data.zones[102].links[#data.zones[102].links + 1] = link(201, "tram", 52, 50)
    end)
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 10 }), {})
    assert.same({ "portal", "turnin" }, kinds(plan))
    -- no link back: the portal lands at the zone's middle, where Dee stands
    assert.same({ 101, 50, 52, 202 }, { plan.steps[1].mapID, plan.steps[1].x, plan.steps[1].y, plan.steps[1].to })
    assert.near(96 / T.WALK_YDS + T.LINK_S.portal, plan.steps[1].seconds, 1e-6)
    assert.near(0, plan.steps[2].seconds, 1e-9)
    local tram = ns.Journey.plan(db, player("Alliance", 102, 50, 50, { 4 }), {})
    assert.same({ "tram", "turnin" }, kinds(tram))
  end)

  it("ignores walk links: walking needs no step", function()
    load(function(data)
      data.zones[101].links[#data.zones[101].links + 1] = link(102, "walk", 99, 50)
    end)
    assert.same({ "turnin" }, kinds(ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 11 }), {})))
  end)

  it("visits what a one-way boat leaves behind before taking it", function()
    -- no boat from West Vale to North Isle; the player stands at the North Isle dock
    load(function(data) data.zones[101].links = {} end)
    local plan = ns.Journey.plan(db, player("Alliance", 201, 80, 50, { 3, 13, 14 }), {})
    assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds(plan))
    assert.same({ 3 }, plan.steps[4].quests)
    assert.same({}, plan.skipped)
    assert.is_true(plan.seconds < 1e5)
    -- from West Vale the isle is out of reach
    local stuck = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 3, 13 }), {})
    assert.same({ 13 }, stuck.skipped)
  end)

  -- Swimming (0.7.0 Task 4b, the owner's "only when it is clearly faster"). A fourth
  -- continent, the Isles (36000 x 24000 yd like the others), all at y = 50 so distances run
  -- east-west (1 % of the continent is 360 yd):
  --   West Isle 401 (0.10-0.30) and the Cape 402 (0.30-0.40) touch: one landmass, 401;
  --   East Isle 403 (0.41-0.61), landmass 403, 360 yd of strait east of the Cape;
  --   a boat between the Cape (50, 50) and East Isle (50, 50), 300 s.
  -- farIsle adds Far Isle 404 (0.70-0.80, landmass 404) and a boat to it from East Isle's west
  -- shore (5, 50).
  describe("between landmasses", function()
    local D = 9002

    local function islands(data)
      data.continents[D] = { name = "Isles", yards = { CW, CH } }
      data.zones[401] = zone("West Isle", D, { 0.10, 0.30, 0.40, 0.60 }, { landmass = 401 })
      data.zones[402] = zone("The Cape", D, { 0.30, 0.40, 0.40, 0.60 }, { landmass = 401 })
      data.zones[403] = zone("East Isle", D, { 0.41, 0.61, 0.40, 0.60 }, { landmass = 403 })
      data.zones[402].links = { link(403, "boat", 50, 50) }
      data.zones[403].links = { link(402, "boat", 50, 50) }
      data.quests[41] = quest("Across the strait", { 1, 4101, 403, 2, 50, "Sal" })
      data.quests[42] = quest("Inland", { 1, 4102, 403, 30, 50, "Tam" })
      data.quests[43] = quest("On the cape", { 1, 4103, 402, 60, 50, "Uma" })
      data.quests[44] = quest("Far isle", { 1, 4104, 404, 60, 50, "Val" })
    end

    local function farIsle(data)
      data.zones[404] = zone("Far Isle", D, { 0.70, 0.80, 0.40, 0.60 }, { landmass = 404 })
      data.zones[403].links[2] = link(404, "boat", 5, 50)
      data.zones[404].links = { link(403, "boat", 50, 50) }
    end

    local function yards(a, b) return ns.Geo.distance(db, a, b) end
    -- a swim as the planner weighs it (with the effort), and its own time (a step's seconds)
    local function swimSeconds(yd, speed) return yd / (speed or T.SWIM_YDS) * T.SWIM_EFFORT end
    local function swimTime(yd, speed) return yd / (speed or T.SWIM_YDS) end

    it("swims a short strait rather than wait for the boat, as its own step", function()
      load(islands)
      local plan = ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 41 }), {})
      assert.same({ "swim", "turnin" }, kinds(plan))
      local swim = plan.steps[1]
      -- 576 yd: 183 s swum (with the effort) against 1041 s by boat; the step says its 122 s
      local yd = yards({ 402, 98, 50 }, { 403, 2, 50 })
      assert.near(576, yd, 1e-6)
      assert.is_true(swimSeconds(yd) < 1041)
      assert.same({ 402, 98, 50, 403, "East Isle" }, { swim.mapID, swim.x, swim.y, swim.to, swim.label })
      assert.same({ 403, 2, 50 }, { swim.arrive.mapID, swim.arrive.x, swim.arrive.y })
      assert.near(swimTime(yd), swim.seconds, 1e-6)
      assert.equals(0, plan.steps[2].seconds)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    it("takes the boat when swimming is only a little faster (the effort counts)", function()
      load(islands)
      local plan = ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 42 }), {})
      assert.same({ "boat", "turnin" }, kinds(plan))
      -- 2592 yd: 549 s in the water, 753 s by boat, 824 s swum with the effort
      local yd = yards({ 402, 98, 50 }, { 403, 30, 50 })
      assert.is_true(yd / T.SWIM_YDS < plan.seconds and plan.seconds < swimSeconds(yd))
    end)

    it("swims when the player swims faster (opts.swim), and reads a bad opts.swim as 4.72", function()
      load(islands)
      local s = player("Alliance", 402, 98, 50, { 42 })
      local plan = ns.Journey.plan(db, s, { swim = 7 })
      assert.same({ "swim", "turnin" }, kinds(plan))
      assert.near(swimTime(yards({ 402, 98, 50 }, { 403, 30, 50 }), 7), plan.seconds, 1e-6)
      for _, bad in ipairs({ 0, -2, 0 / 0, math.huge, "fast" }) do
        assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, s, { swim = bad })), tostring(bad))
      end
      -- and the other way: a slow swimmer takes the boat over the short strait too
      assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 41 }),
        { swim = 0.5 })))
    end)

    it("walks between zones of one landmass as before", function()
      load(islands)
      local s = player("Alliance", 401, 50, 50, { 43 })
      local plan = ns.Journey.plan(db, s, {})
      assert.same({ "turnin" }, kinds(plan))
      assert.near(yards({ 401, 50, 50 }, { 402, 60, 50 }) / T.WALK_YDS, plan.seconds, 1e-6)
      assert.near(yards({ 401, 50, 50 }, { 402, 60, 50 }) / 14, ns.Journey.plan(db, s, { speed = 14 }).seconds, 1e-6)
    end)

    it("counts everything on one continent as one landmass where the data has none", function()
      local s = player("Alliance", 402, 98, 50, { 41 })
      local walk = 576 / T.WALK_YDS
      load(function(data)
        islands(data)
        for id = 401, 403 do data.zones[id].landmass = nil end
      end)
      local plan = ns.Journey.plan(db, s, {})
      assert.same({ "turnin" }, kinds(plan))
      assert.near(walk, plan.seconds, 1e-6)
      -- one side without it is enough
      load(function(data)
        islands(data)
        data.zones[403].landmass = nil
      end)
      plan = ns.Journey.plan(db, s, {})
      assert.same({ "turnin" }, kinds(plan))
      assert.near(walk, plan.seconds, 1e-6)
    end)

    it("reaches a zone with no continent (Riverglades) by its links only, never on foot, swimming or flying", function()
      local s = player("Alliance", 402, 98, 50, { 41 })
      local flights = {
        { nodeID = 1, name = "Cape Roost", mapID = 402, x = 98, y = 50 },
        { nodeID = 2, name = "Isle Roost", mapID = 403, x = 3, y = 50 },
      }
      -- with a landmass of its own, and with none in the data
      for _, own in ipairs({ 403, false }) do
        load(function(data)
          islands(data)
          data.zones[403].continent = nil
          data.zones[403].landmass = own or nil
        end)
        assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, s, { flights = flights })), tostring(own))
        -- within it the walk stays
        local home = ns.Journey.plan(db, player("Alliance", 403, 50, 50, { 41 }), {})
        assert.same({ "turnin" }, kinds(home), tostring(own))
        assert.near(48 * 72 / T.WALK_YDS, home.seconds, 1e-6)
      end
    end)

    it("swims to a dock, and swims on from a flight point, each its own step", function()
      load(function(data)
        islands(data)
        farIsle(data)
      end)
      -- the Cape to East Isle's west dock (792 yd), then the boat to Far Isle
      local plan = ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 44 }), {})
      assert.same({ "swim", "boat", "turnin" }, kinds(plan))
      local swim = plan.steps[1]
      assert.same({ 402, 98, 50, 403 }, { swim.mapID, swim.x, swim.y, swim.to })
      assert.same({ 403, 5, 50 }, { swim.arrive.mapID, swim.arrive.x, swim.arrive.y })
      assert.near(swimTime(792), swim.seconds, 1e-6)
      assert.same({ 403, 5, 50, 404 }, { plan.steps[2].mapID, plan.steps[2].x, plan.steps[2].y, plan.steps[2].to })
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
      -- from inland West Isle: fly to the Cape's tip, swim from there, then the boat
      local flights = {
        { nodeID = 1, name = "Isle Roost", mapID = 401, x = 10, y = 50 },
        { nodeID = 2, name = "Cape Roost", mapID = 402, x = 98, y = 50 },
      }
      plan = ns.Journey.plan(db, player("Alliance", 401, 10, 50, { 44 }), { flights = flights })
      assert.same({ "flight", "swim", "boat", "turnin" }, kinds(plan))
      swim = plan.steps[2]
      assert.same({ 402, 98, 50, 403 }, { swim.mapID, swim.x, swim.y, swim.to })
      assert.same({ 403, 5, 50 }, { swim.arrive.mapID, swim.arrive.x, swim.arrive.y })
      assert.near(swimTime(792), swim.seconds, 1e-6)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    it("swims on from a turn-in, after walking to it", function()
      load(islands)
      local plan = ns.Journey.plan(db, player("Alliance", 401, 50, 50, { 41, 43 }), {})
      assert.same({ "turnin", "swim", "turnin" }, kinds(plan))
      assert.same({ 43 }, plan.steps[1].quests)
      local swim = plan.steps[2]
      assert.same({ 402, 60, 50, 403 }, { swim.mapID, swim.x, swim.y, swim.to })
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    -- Teldrassil's shape (zones.toml `swim`, `areas`): East Isle's top takes no swim (swim =
    -- false), and its west shore (x 0-10, Sal at 2, 50) is a landmass of its own that does. The
    -- boat from the Cape lands on the top (50, 50); nothing joins the shore and the top.
    local function cliffs(data)
      islands(data)
      data.zones[403].swim = false
      data.zones[403].areas = { { rect = { 0, 10, 0, 100 }, landmass = 4030 } }
    end

    it("swims to a zone's shore area, a landmass of its own", function()
      load(cliffs)
      local plan = ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 41 }), {})
      assert.same({ "swim", "turnin" }, kinds(plan))
      assert.same({ 403, 2, 50 }, { plan.steps[1].arrive.mapID, plan.steps[1].arrive.x, plan.steps[1].arrive.y })
    end)

    it("never swims onto or off a landmass that takes no swim, however fast: only its links reach it", function()
      load(cliffs)
      local fast = { swim = 50 }
      -- onto the top: the boat, where a fast swimmer swims without the flag (above)
      assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 42 }), fast)))
      -- off it to the Cape's turn-in
      assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, player("Alliance", 403, 30, 50, { 43 }), fast)))
      -- the shore and the top: no walk up, no swim between them; round by the Cape and its boat
      assert.same({ "swim", "boat", "turnin" },
        kinds(ns.Journey.plan(db, player("Alliance", 403, 2, 50, { 42 }), fast)))
      assert.same({ "boat", "swim", "turnin" },
        kinds(ns.Journey.plan(db, player("Alliance", 403, 30, 50, { 41 }), fast)))
      -- a zone with no landmass in the data walks to its continent, but not onto the top
      load(function(data)
        cliffs(data)
        data.zones[402].landmass = nil
      end)
      assert.same({ "boat", "turnin" }, kinds(ns.Journey.plan(db, player("Alliance", 402, 98, 50, { 42 }), fast)))
    end)

    it("walks on such a landmass as before", function()
      load(cliffs)
      local plan = ns.Journey.plan(db, player("Alliance", 403, 50, 50, { 42 }), {})
      assert.same({ "turnin" }, kinds(plan))
      assert.near(20 * 72 / T.WALK_YDS, plan.seconds, 1e-6)
    end)
  end)

  -- The oracle: the plan's graph exactly as the brief has it (the player, every stop, every
  -- link's departure and arrival, every known flight point; walks by Geo.distance between any
  -- two nodes on one continent), solved by Floyd-Warshall. Each leg of the plan (the steps up
  -- to and with a turn-in) costs that leg's shortest path.
  it("costs each leg its shortest path in the full graph (Floyd-Warshall oracle)", function()
    local function node(id, name, mapID, x, y)
      return { nodeID = id, name = name, mapID = mapID, x = x, y = y }
    end
    local flights = {
      node(1, "West Roost", 101, 50, 45), node(2, "East Roost", 102, 50, 50), node(3, "Dock Roost", 101, 25, 50),
      node(4, "Keep Roost", 103, 50, 50), node(5, "Isle Roost", 201, 50, 50), node(6, "South Roost", 202, 40, 40),
    }
    for _, faction in ipairs({ "Alliance", "Horde" }) do
      local s = player(faction, 102, 30, 70, { 1, 2, 3, 4, 5, 10, 11, 12, 13, 14 })
      local fid = ns.Eligibility.FACTION_ID[faction]
      local pts, edges = { { 102, 30, 70 } }, {}
      local function add(p) pts[#pts + 1] = p; return #pts end
      for _, id in ipairs({ 1, 3, 4, 5, 10, 11, 12, 13, 14 }) do
        local t = db:quest(id).turnIn
        add({ t.mapID, t.x, t.y })
      end
      for _, id in ipairs(db:zoneIDs()) do
        for _, l in ipairs(db:zone(id).links) do
          if T.LINK_S[l.kind] and (l.faction == nil or l.faction == fid) and ns.Travel.enterable(db:zone(id), fid)
              and ns.Travel.enterable(db:zone(l.to), fid) then
            local a = ns.Travel.arrivalPoint(db, l.to, id, l.kind)
            edges[#edges + 1] = { add({ id, l.x, l.y }), add(a), T.LINK_S[l.kind] }
          end
        end
      end
      local flightIdx = {}
      for _, f in ipairs(flights) do
        if ns.Travel.enterable(db:zone(f.mapID), fid) then flightIdx[#flightIdx + 1] = add({ f.mapID, f.x, f.y }) end
      end
      local n, D = #pts, {}
      for i = 1, n do
        D[i] = {}
        for j = 1, n do
          local yd = ns.Geo.distance(db, pts[i], pts[j])
          D[i][j] = (i == j) and 0 or (yd and yd / T.WALK_YDS or math.huge)
        end
      end
      for _, e in ipairs(edges) do D[e[1]][e[2]] = math.min(D[e[1]][e[2]], e[3]) end
      for _, i in ipairs(flightIdx) do
        for _, j in ipairs(flightIdx) do
          local yd, same = ns.Geo.distance(db, pts[i], pts[j])
          if i ~= j and same then
            D[i][j] = math.min(D[i][j], yd * T.FLIGHT_DETOUR / T.FLIGHT_YDS + T.FLIGHT_OVERHEAD_S)
          end
        end
      end
      for k = 1, n do
        for i = 1, n do
          for j = 1, n do
            if D[i][k] + D[k][j] < D[i][j] then D[i][j] = D[i][k] + D[k][j] end
          end
        end
      end
      local function index(mapID, x, y)
        for i, p in ipairs(pts) do
          if p[1] == mapID and p[2] == x and p[3] == y then return i end
        end
      end
      local plan = ns.Journey.plan(db, s, { flights = flights })
      local from, leg, legs = 1, 0, 0
      for _, step in ipairs(plan.steps) do
        leg = leg + step.seconds
        if step.kind == "turnin" then
          local to = index(step.mapID, step.x, step.y)
          assert.near(D[from][to], leg, 1e-6, faction)
          from, leg, legs = to, 0, legs + 1
        end
      end
      assert.equals(9, legs)
      assert.is_true(#stepsOf(plan, "flight") >= 1, faction)
    end
  end)

  it("says nowhere without a known map or a position", function()
    local s = player("Alliance", 999999, 50, 50, { 3 })
    assert.same({ nil, "nowhere" }, { ns.Journey.plan(db, s, {}) })
    s = player("Alliance", 101, nil, nil, { 3 })
    assert.same({ nil, "nowhere" }, { ns.Journey.plan(db, s, {}) })
    s = player("Alliance", nil, 50, 50, { 3 })
    assert.same({ nil, "nowhere" }, { ns.Journey.plan(db, s, {}) })
  end)

  it("says nothing without a completed quest with a reachable turn-in, with the ones left to the player", function()
    assert.same({ nil, "nothing", {} }, { ns.Journey.plan(db, player("Alliance", 101, 50, 50, {}), {}) })
    local s = player("Alliance", 101, 50, 50, {})
    s.log[3] = { complete = false }
    assert.same({ nil, "nothing", {} }, { ns.Journey.plan(db, s, {}) })
    -- the Horde's capital, no turn-in, and an isle nothing leads to (ascending)
    assert.same({ nil, "nothing", { 6, 7, 9 } },
      { ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 9, 7, 6 }), {}) })
    -- nothing to hand in comes before a position the data does not know
    assert.same({ nil, "nothing", {} }, { ns.Journey.plan(db, player("Alliance", 999999, 50, 50, {}), {}) })
    s = player("Alliance", 101, 50, 50, {})
    s.log = nil
    assert.same({ nil, "nothing", {} }, { ns.Journey.plan(db, s) })
  end)

  it("gives the same plan for the same input", function()
    local done = { 1, 2, 3, 4, 5, 10, 11, 12, 13, 14 }
    local opts = { hearth = { point = { mapID = 201, x = 45, y = 52 }, name = "North Inn" } }
    local first = ns.Journey.plan(db, player("Horde", 101, 50, 50, done), opts)
    local again = ns.Journey.plan(db, player("Horde", 101, 50, 50, done), opts)
    assert.same(first, again)
    -- the log built in another order
    local s = player("Horde", 101, 50, 50, {})
    for i = #done, 1, -1 do s.log[done[i]] = { complete = true } end
    assert.same(first, ns.Journey.plan(db, s, opts))
  end)
end)
