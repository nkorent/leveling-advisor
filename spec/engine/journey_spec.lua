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

  -- 0.9.1: an ignored quest leaves the zone route (Candidates.build), but the Turn-in route reads
  -- the log itself: a finished quest is still handed in.
  it("still hands in a finished quest the player ignores", function()
    local s = player("Alliance", 101, 50, 50, { 3 })
    s.ignored = { [3] = true }
    local plan = ns.Journey.plan(db, s, {})
    assert.same({ "turnin" }, kinds(plan))
    assert.same({ 3 }, plan.steps[1].quests)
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
      -- W2 W4 W5 W1. That is today's order (0.7.0), the one the route shows at once (the sliced
      -- plan); the fastest order (0.9.0 Task 2d) hands in I3 first, on the player's island, and
      -- then takes the stone: no boat.
      local s = player("Alliance", 201, 95, 55, { 31, 32, 33, 34, 35 })
      local function order(plan)
        local out = {}
        for _, step in ipairs(plan.steps) do
          if step.quests then out[#out + 1] = step.quests[1] end
        end
        return out
      end
      local today = ns.Journey.plan(db, s, { hearth = hearth(101, 35, 30) }, true)
      assert.same({ "hearth", "turnin", "turnin", "turnin", "turnin", "boat", "turnin" }, kinds(today))
      assert.same({ 32, 34, 35, 31, 33 }, order(today))
      local fastest = ns.Journey.plan(db, s, { hearth = hearth(101, 35, 30) })
      assert.same({ "turnin", "hearth", "turnin", "turnin", "turnin", "turnin" }, kinds(fastest))
      assert.equal(33, order(fastest)[1])
      assert.is_true(fastest.seconds < today.seconds - T.LINK_S.boat)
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
      -- 0.9.0 Task 2e: the flight master it leaves from, by its name
      assert.equal("West Roost", f.departure)
      local yards = ns.Geo.distance(db, { 101, 50, 45 }, { 102, 50, 50 })
      local walkTo = ns.Geo.distance(db, { 101, 50, 50 }, { 101, 50, 45 }) / T.WALK_YDS
      assert.near(walkTo + yards * T.FLIGHT_DETOUR / T.FLIGHT_YDS + T.FLIGHT_OVERHEAD_S, f.seconds, 1e-6)
      assert.is_true(plan.seconds < walk.seconds)
      assert.near(plan.seconds, sumSeconds(plan), 1e-6)
    end)

    -- 0.9.0 Task 2e: "Go to the flight master in West Roost", then "Fly to East Roost": the client's
    -- names of both flight points, each its zone's name when the client gave none.
    it("names both flight points, each its zone's name without the client's", function()
      local s = player("Alliance", 101, 50, 50, { 11 })
      local nameless = { node(1, nil, 101, 50, 45), node(2, nil, 102, 50, 50) }
      local f = ns.Journey.plan(db, s, { flights = nameless }).steps[1]
      assert.same({ "flight", "West Vale", "East Vale" }, { f.kind, f.departure, f.label })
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

  -- 0.9.0 Task 2d: the fastest order over the whole world, the stone's choice included.
  describe("the fastest order", function()
    local function hearth(mapID, x, y)
      return { point = { mapID = mapID, x = x, y = y }, name = "North Inn" }
    end

    -- The plan's order as stops of g (Journey.graph's), the stone's place, and its cost with the
    -- stone's gain counted (the planner's rule).
    local function priced(g, plan)
      local byPoint = {}
      for j = 1, g.S do
        local st = g.stops[j]
        byPoint[st.mapID .. ":" .. st.x .. ":" .. st.y] = j
      end
      local order, at = {}, nil
      for _, st in ipairs(plan.steps) do
        if st.kind == "hearth" then at = #order + 1 end
        if st.kind == "turnin" then order[#order + 1] = byPoint[st.mapID .. ":" .. st.x .. ":" .. st.y] end
      end
      local total, prev = 0, g.PLAYER
      for i, j in ipairs(order) do
        if i == at then total, prev = total + T.HEARTH_S + T.HEARTH_MIN_GAIN_S, g.BIND end
        total = total + g.C[(prev - 1) * g.S + j]
        prev = j
      end
      return total, order, at
    end

    -- Brute force over every order of cand[1..n], with the stone before each stop or not at all,
    -- its gain counted as a cost.
    local function brute(g, cand, n)
      local C, S, used, best = g.C, g.S, {}, math.huge
      local function go(prev, depth, total, stone)
        if total >= best then return end
        if depth == n then best = total; return end
        for m = 1, n do
          local j = cand[m]
          if not used[j] then
            used[j] = true
            go(j, depth + 1, total + C[(prev - 1) * S + j], stone)
            if g.BIND and not stone then
              go(j, depth + 1, total + T.HEARTH_S + T.HEARTH_MIN_GAIN_S + C[(g.BIND - 1) * S + j], true)
            end
            used[j] = false
          end
        end
      end
      go(g.PLAYER, 0, 0, false)
      return best
    end

    local SPOTS = { { "Alliance", 101, 50, 50 }, { "Alliance", 201, 95, 55 }, { "Horde", 102, 70, 50 },
      { "Horde", 202, 50, 50 } }
    local BINDS = { false, hearth(101, 35, 30), hearth(201, 89, 83), hearth(202, 50, 50) }
    local QUESTS = { 1, 3, 4, 5, 10, 11, 12, 13, 14, 19, 20, 21, 22, 31, 32, 33, 34, 35 }

    it("equals brute force over every order and stone place, with the stone and without it", function()
      local rnd, checked, faster, stones = H.rng(42), 0, 0, 0
      for trial = 1, 48 do
        local spot, bind = SPOTS[1 + trial % #SPOTS], BINDS[1 + math.floor(trial / #SPOTS) % #BINDS]
        local done, pool = {}, {}
        for i, id in ipairs(QUESTS) do pool[i] = id end
        for _ = 1, 2 + trial % 6 do done[#done + 1] = table.remove(pool, 1 + math.floor(rnd() * #pool)) end
        local s = player(spot[1], spot[2], spot[3], spot[4], done)
        local opts = { hearth = bind or nil }
        local g, cand, n = ns.Journey.graph(db, s, opts)
        local plan = ns.Journey.plan(db, s, opts)
        local today = ns.Journey.plan(db, s, opts, true)
        if g then
          assert.is_true(n <= 7)
          local label = "trial " .. trial
          local mine, order, at = priced(g, plan)
          assert.equal(n, #order, label)
          assert.near(brute(g, cand, n), mine, 1e-6, label)
          assert.is_true(mine <= priced(g, today) + 1e-6, label)
          checked = checked + 1
          if mine < priced(g, today) - 1e-3 then faster = faster + 1 end
          if at then stones = stones + 1 end
        end
      end
      assert.is_true(checked >= 40 and faster >= 3 and stones >= 5,
        string.format("%d checked, %d faster than today's, %d with the stone", checked, faster, stones))
    end)

    it("still skips the other faction's capital and the turn-ins with no place or no way", function()
      -- 6: Red Keep (the Horde's capital), 7: no turn-in, 8: no point, 9: Lost Isle (no link)
      local s = player("Alliance", 201, 95, 55, { 6, 7, 8, 9, 31, 32, 33, 34, 35 })
      local opts = { hearth = hearth(101, 35, 30) }
      local plan = ns.Journey.plan(db, s, opts)
      assert.same({ 6, 7, 8, 9 }, plan.skipped)
      local planned = {}
      for _, st in ipairs(plan.steps) do
        for _, id in ipairs(st.quests or {}) do planned[#planned + 1] = id end
      end
      table.sort(planned)
      assert.same({ 31, 32, 33, 34, 35 }, planned)
      -- the order is not today's here (the stone after I3: see "as the first leg, also tries ...")
      local today = ns.Journey.plan(db, s, opts, true)
      assert.is_true(plan.seconds < today.seconds)
      assert.same({ 6, 7, 8, 9 }, today.skipped)
    end)

    it("sliced: today's order at once, and its job's result is the unsliced plan", function()
      local s = player("Alliance", 201, 95, 55, { 31, 32, 33, 34, 35 })
      local opts = { hearth = hearth(101, 35, 30) }
      local whole = ns.Journey.plan(db, s, opts)
      local today = ns.Journey.plan(db, s, { hearth = hearth(101, 35, 30), sliceMoves = 20 }, true)
      assert.equal("hearth", today.steps[1].kind) -- today's order (placeHearth's)
      local runs = 1
      while not today.job.run() do runs = runs + 1 end
      assert.is_true(runs > 1)
      assert.same(whole, today.job.result)
      assert.is_true(today.job.run()) -- done stays done
      -- today's order the fastest already: the result is the plan itself
      local s2 = player("Alliance", 101, 50, 50, { 1, 2, 3, 4, 5 })
      local p2 = ns.Journey.plan(db, s2, {}, true)
      local job = p2.job
      while not job.run() do end
      assert.equal(p2, job.result)
      p2.job = nil
      assert.same(ns.Journey.plan(db, s2, {}), p2)
    end)

    it("sliced: a search that breaks throws once, and the job is then done with today's plan", function()
      local real = ns.JourneyOrder.job
      ns.JourneyOrder.job = function(...)
        local job = real(...)
        job.run = function()
          job.done = true
          job.run = function() return true end
          error("the search broke", 0)
        end
        return job
      end
      local plan = ns.Journey.plan(db, player("Alliance", 201, 95, 55, { 31, 32, 33, 34, 35 }),
        { hearth = hearth(101, 35, 30) }, true)
      local ok, err = pcall(plan.job.run)
      assert.same({ false, "the search broke" }, { ok, err })
      assert.is_nil(plan.job.result)
      assert.is_true(plan.job.run())
      assert.equal(plan, plan.job.result)
    end)

    -- A /reload after an update that added Engine/JourneyOrder.lua does not load it (a new TOC
    -- file needs a client restart): the plan is today's order, without an error.
    it("without Engine/JourneyOrder.lua is today's order (nearest neighbour, 2-opt, one stone)", function()
      local s = player("Alliance", 201, 95, 55, { 31, 32, 33, 34, 35 })
      local opts = { hearth = hearth(101, 35, 30) }
      local today = ns.Journey.plan(db, s, opts, true)
      today.job = nil
      ns.JourneyOrder = nil
      local plan = ns.Journey.plan(db, s, opts)
      assert.same(today, plan)
      assert.same({ "hearth", "turnin", "turnin", "turnin", "turnin", "boat", "turnin" }, kinds(plan))
      -- sliced too: today's order, and no job
      local sliced = ns.Journey.plan(db, s, opts, true)
      assert.same(today, sliced)
      assert.is_nil(sliced.job)
      -- the stops left to the player as before
      assert.same({ 6, 7, 8, 9 }, ns.Journey.plan(db, player("Alliance", 201, 95, 55, { 6, 7, 8, 9, 31 }), opts).skipped)
    end)

    it("is the same plan as today's where today's order is the fastest", function()
      -- every trial whose order did not get faster gives today's very steps
      local rnd, same = H.rng(7), 0
      for trial = 1, 24 do
        local spot, bind = SPOTS[1 + trial % #SPOTS], BINDS[1 + trial % #BINDS]
        local done, pool = {}, {}
        for i, id in ipairs(QUESTS) do pool[i] = id end
        for _ = 1, 2 + trial % 5 do done[#done + 1] = table.remove(pool, 1 + math.floor(rnd() * #pool)) end
        local s = player(spot[1], spot[2], spot[3], spot[4], done)
        local opts = { hearth = bind or nil }
        local plan, today = ns.Journey.plan(db, s, opts), ns.Journey.plan(db, s, opts, true)
        if plan and not (plan.seconds < today.seconds - 1e-3) then
          today.job = nil
          assert.same(today, plan)
          same = same + 1
        end
      end
      assert.is_true(same >= 10, same .. " the same")
    end)
  end)
end)

-- 0.9.0 Task 3: the zone route goes on into the next zone with the Turn-in journey's legs.
describe("Journey.legs", function()
  local ns, db, T

  local function load(edit)
    db = ns.DB.new(world(edit))
  end

  before_each(function()
    ns = H.load()
    T = ns.Tuning.JOURNEY
    load()
  end)

  local function legKinds(legs)
    local out = {}
    for i, s in ipairs(legs) do out[i] = s.kind end
    return out
  end

  local function hearth(mapID, x, y, name)
    return { point = { mapID = mapID, x = x, y = y }, name = name or "North Inn" }
  end

  local function node(id, name, mapID, x, y)
    local continent, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
    return { nodeID = id, name = name, mapID = mapID, x = x, y = y, continent = continent, cx = cx, cy = cy }
  end

  it("takes the boat to another continent: the Turn-in journey's ride step", function()
    local legs = ns.Journey.legs(db, player("Alliance", 101, 50, 50), { 101, 50, 50 }, { mapID = 201, x = 50, y = 50 })
    assert.same({ "boat" }, legKinds(legs))
    local boat = legs[1]
    assert.same({ 101, 20, 50, 201, "North Isle" }, { boat.mapID, boat.x, boat.y, boat.to, boat.label })
    assert.same({ 201, 80, 50 }, { boat.arrive.mapID, boat.arrive.x, boat.arrive.y })
    -- 30 % of West Vale's 7200 yd to the dock, then the ride
    assert.near(2160 / T.WALK_YDS + T.LINK_S.boat, boat.seconds, 1e-6)
  end)

  it("is the Turn-in journey's plan to a turn-in at `to` without its turn-in: one planner", function()
    local cases = {
      { player("Alliance", 101, 50, 50, { 4 }), {} },
      { player("Alliance", 102, 50, 50, { 4 }), { hearth = hearth(201, 45, 52) } },
      { player("Horde", 102, 80, 52, { 10 }), {} },
      { player("Alliance", 101, 50, 50, { 11 }), { flights = { node(1, "West Roost", 101, 50, 45), node(2, "East Roost", 102, 50, 50) } } },
    }
    for i, c in ipairs(cases) do
      local s, opts = c[1], c[2]
      local plan = ns.Journey.plan(db, s, opts)
      local stop = plan.steps[#plan.steps]
      assert.equals("turnin", stop.kind, "case " .. i)
      local rides = {}
      for k = 1, #plan.steps - 1 do rides[k] = plan.steps[k] end
      local legs, seconds = ns.Journey.legs(db, s, s, stop, opts)
      assert.same(rides, legs, "case " .. i)
      -- the whole trip's seconds (1.1.0, the cards' estimates): the plan's to its one turn-in
      assert.near(plan.seconds, seconds, 1e-6, "case " .. i)
    end
  end)

  it("is {} when walking is the way, across zones of one continent too", function()
    assert.same({}, (ns.Journey.legs(db, player("Alliance", 101, 50, 50), { 101, 50, 50 }, { 101, 60, 40 })))
    local legs, seconds = ns.Journey.legs(db, player("Alliance", 101, 50, 50), { 101, 50, 50 }, { 102, 52, 50 })
    assert.same({}, legs)
    -- the walk's seconds are the trip's
    local walk = ns.Geo.distance(db, { mapID = 101, x = 50, y = 50 }, { mapID = 102, x = 52, y = 50 }) / T.WALK_YDS
    assert.near(walk, seconds, 1e-6)
  end)

  it("uses the Hearthstone where the player stands when it saves enough, and lands at the bind spot", function()
    local s = player("Alliance", 102, 50, 50)
    local legs = ns.Journey.legs(db, s, s, { 201, 50, 50 }, { hearth = hearth(201, 45, 52, "North Inn") })
    assert.same({ "hearth" }, legKinds(legs))
    local h = legs[1]
    assert.same({ 102, 50, 50, 201, "North Inn" }, { h.mapID, h.x, h.y, h.to, h.label })
    assert.same({ 201, 45, 52 }, { h.arrive.mapID, h.arrive.x, h.arrive.y })
    -- not when it saves under HEARTH_MIN_GAIN_S: a bind spot beside the player
    assert.same({}, ns.Journey.legs(db, player("Alliance", 101, 50, 50), { 101, 50, 50 }, { 101, 60, 50 },
      { hearth = hearth(101, 58, 50) }))
  end)

  it("follows the Hearthstone with the rides from the bind spot", function()
    -- bound in East Vale beside the Horde zeppelin; the Horde player stands on North Isle's far west
    local s = player("Horde", 201, 5, 50)
    local legs = ns.Journey.legs(db, s, s, { 202, 50, 50 }, { hearth = hearth(102, 79, 50, "East Inn") })
    assert.same({ "hearth", "zeppelin" }, legKinds(legs))
    assert.same({ 201, 5, 50, 102 }, { legs[1].mapID, legs[1].x, legs[1].y, legs[1].to })
    assert.same({ 102, 80, 50, 202 }, { legs[2].mapID, legs[2].x, legs[2].y, legs[2].to })
  end)

  it("flies between known flight points", function()
    local s = player("Alliance", 101, 50, 50)
    local legs = ns.Journey.legs(db, s, s, { 102, 52, 50 },
      { flights = { node(1, "West Roost", 101, 50, 45), node(2, "East Roost", 102, 50, 50) } })
    assert.same({ "flight" }, legKinds(legs))
    assert.same({ 101, 50, 45, 102, "East Roost" }, { legs[1].mapID, legs[1].x, legs[1].y, legs[1].to, legs[1].label })
    -- the leveling guide's way to the next zone words it as the Turn-in route does (0.9.0 Task 2e)
    assert.equal("West Roost", legs[1].departure)
  end)

  it("never takes the other faction's zeppelin", function()
    local alliance = player("Alliance", 102, 80, 52)
    assert.same({ "boat" }, legKinds(ns.Journey.legs(db, alliance, alliance, { 202, 50, 50 })))
    local horde = player("Horde", 102, 80, 52)
    assert.same({ "zeppelin" }, legKinds(ns.Journey.legs(db, horde, horde, { 202, 50, 50 })))
  end)

  it("says unreachable when no way leads there, and nowhere for a point it cannot use", function()
    local s = player("Alliance", 101, 50, 50)
    -- Lost Isle has no link at all; with the Hearthstone bound there it is reached
    assert.same({ nil, "unreachable" }, { ns.Journey.legs(db, s, s, { 301, 50, 50 }) })
    assert.same({ "hearth" }, legKinds(ns.Journey.legs(db, s, s, { 301, 50, 50 }, { hearth = hearth(301, 40, 40) })))
    -- the only way to South Isle is the Horde's zeppelin once the boat is gone
    load(function(data) data.zones[101].links, data.zones[201].links = {}, {} end)
    assert.same({ nil, "unreachable" }, { ns.Journey.legs(db, s, s, { 202, 50, 50 }) })
    assert.same({ nil, "nowhere" }, { ns.Journey.legs(db, s, { 999999, 50, 50 }, { 101, 60, 50 }) })
    assert.same({ nil, "nowhere" }, { ns.Journey.legs(db, s, { 101 }, { 101, 60, 50 }) })
    assert.same({ nil, "nowhere" }, { ns.Journey.legs(db, s, s, { 101, nil, 50 }) })
    -- the other faction's capital is no place to go
    assert.same({ nil, "nowhere" }, { ns.Journey.legs(db, s, s, { 103, 50, 50 }) })
  end)

  it("keeps the transit part for the same inputs and builds it again for new flight points or speeds", function()
    local s = player("Alliance", 101, 50, 50)
    local to = { 102, 52, 50 }
    -- one known flight point flies nowhere; a second one, in a new list, makes the flight
    local one = { node(1, "West Roost", 101, 50, 45) }
    local near = { node(1, "West Roost", 101, 50, 45), node(2, "East Roost", 102, 50, 50) }
    assert.same({}, ns.Journey.legs(db, s, s, to, { flights = one }))
    assert.same({}, ns.Journey.legs(db, s, s, to, { flights = one }))
    assert.same({ "flight" }, legKinds(ns.Journey.legs(db, s, s, to, { flights = near })))
    -- fast enough on foot, the flight is no longer worth it
    assert.same({}, ns.Journey.legs(db, s, s, to, { flights = near, speed = 60 }))
    assert.same({ "flight" }, legKinds(ns.Journey.legs(db, s, s, to, { flights = near })))
    -- the Turn-in journey shares it and plans as before
    local plan = ns.Journey.plan(db, player("Alliance", 101, 50, 50, { 11 }), { flights = near })
    assert.same({ "flight", "turnin" }, kinds(plan))
  end)
end)

describe("Journey.landed (the Turn-in journey's arrival rule, the zone route's legs too)", function()
  local ns, db
  before_each(function()
    ns = H.load()
    db = ns.DB.new(world())
  end)

  local boat = { kind = "boat", mapID = 101, x = 20, y = 50, to = 201, arrive = { mapID = 201, x = 80, y = 50 } }
  local flight = { kind = "flight", mapID = 101, x = 50, y = 45, to = 101, arrive = { mapID = 101, x = 70, y = 45 } }

  it("lands in the ride's `to` zone off the taxi, unless the player stood there when it became current", function()
    assert.is_true(ns.Journey.landed(db, boat, 201, 10, 10, false, false))
    assert.is_true(ns.Journey.landed(db, boat, 201, nil, nil, false, false))
    assert.is_false(ns.Journey.landed(db, boat, 201, 10, 10, true, false))
    assert.is_false(ns.Journey.landed(db, boat, 201, 10, 10, false, true))
    assert.is_false(ns.Journey.landed(db, boat, 101, 20, 50, false, false))
  end)

  it("lands within ARRIVE_YDS of where it lands (a ride within one zone), only with a position", function()
    local yd = ns.Tuning.JOURNEY.ARRIVE_YDS
    assert.equals(150, yd)
    -- 1 % of West Vale is 72 yd east-west
    assert.is_true(ns.Journey.landed(db, flight, 101, 72, 45, false, true))
    assert.is_false(ns.Journey.landed(db, flight, 101, 73, 45, false, false))
    assert.is_false(ns.Journey.landed(db, flight, 101, nil, nil, false, false))
    assert.is_true(ns.Journey.landed(db, boat, 201, 81, 50, true, true))
  end)

  -- 0.9.0 Task 2e: a flight's step points at the flight master it leaves from; reaching him is not
  -- the flight (it lands only where it lands, or in its `to` zone off the taxi).
  it("never lands a flight at the flight master it leaves from", function()
    local across = { kind = "flight", mapID = 101, x = 50, y = 45, to = 102, arrive = { mapID = 102, x = 50, y = 50 } }
    assert.is_false(ns.Journey.landed(db, across, 101, 50, 45, false, false))
    assert.is_false(ns.Journey.landed(db, across, 101, 50, 45, true, false))
    assert.is_false(ns.Journey.landed(db, flight, 101, 50, 45, false, false))
    assert.is_true(ns.Journey.landed(db, across, 102, 50, 50, false, false))
  end)

  it("never lands a turn-in", function()
    assert.is_false(ns.Journey.landed(db, { kind = "turnin", mapID = 101, x = 40, y = 50 }, 101, 40, 50, false, false))
  end)
end)
