local ui = require("spec.helpers.ui")

local PREFIX = "|cffffd100Leveling Advisor:|r "
-- The guide (on by default) sets a waypoint on every result: off where a spec
-- counts the waypoints Nav sets.
local NO_GUIDE = { settings = { guide = false } }

local function pinsFor(ns, mapID) return ns.MapPins.model(mapID) end

local function questIDs(pin)
  local ids = {}
  for _, q in ipairs(pin.quests) do ids[#ids + 1] = q.id end
  return ids
end

describe("Nav.placeFor", function()
  it("picks giver, turn-in or objective by log state", function()
    local ns = ui.load({ state = "S18" })
    local db, s = ns.Advisor.db, ns.Advisor.last.state
    local p, k = ns.UI.Nav.placeFor(db, 4763, s)
    assert.same({ 1439, 37.4, 40.1, "giver" }, { p.mapID, p.x, p.y, k })
    p, k = ns.UI.Nav.placeFor(db, 4730, s)
    assert.same({ 1439, 37.0, 44.0, "turnin" }, { p.mapID, p.x, p.y, k })
    p, k = ns.UI.Nav.placeFor(db, 966, s)
    assert.same({ 1439, 56.0, 26.0, "objective" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(ns.UI.Nav.placeFor(db, 999999, s))
  end)

  -- 0.6.1 Task 8 fix: a quest in the log whose data has no turn-in place (19 shipped quests)
  -- is the turn-in at its giver's spot, the one place known; no one is named there.
  it("a quest in the log without a turn-in place: kind turnin at the giver's spot, no who", function()
    local ns = ui.load({ state = "S18", patch = function(d) d.quests[4730][12] = nil; d.quests[965][12] = nil end })
    local db, s = ns.Advisor.db, ns.Advisor.last.state
    local p, k = ns.UI.Nav.placeFor(db, 4730, s) -- complete
    assert.same({ 1439, 36.0, 45.0, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
    s.log[965] = { complete = false } -- in progress, no points
    p, k = ns.UI.Nav.placeFor(db, 965, s)
    assert.same({ 1439, 39.1, 43.6, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
  end)

  -- 0.6.1 final review: a turn-in place without coordinates (21 shipped quests) is unknown too,
  -- exactly like no turn-in place.
  it("a turn-in place without coordinates: kind turnin at the giver's spot, no who", function()
    local ns = ui.load({ state = "S18", patch = function(d) d.quests[4730][12] = { 1, 3371 }; d.quests[965][12] = { 1, 3965 } end })
    local db, s = ns.Advisor.db, ns.Advisor.last.state
    local p, k = ns.UI.Nav.placeFor(db, 4730, s) -- complete
    assert.same({ 1439, 36.0, 45.0, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
    s.log[965] = { complete = false } -- in progress, no points
    p, k = ns.UI.Nav.placeFor(db, 965, s)
    assert.same({ 1439, 39.1, 43.6, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
  end)

  it("an in-progress quest without points falls back to its turn-in", function()
    local ns = ui.load({ state = "S18" })
    local db, s = ns.Advisor.db, ns.Advisor.last.state
    s.log[965] = { complete = false }
    local p, k = ns.UI.Nav.placeFor(db, 965, s)
    assert.same({ 1439, 55.0, 24.9, "turnin" }, { p.mapID, p.x, p.y, k })
  end)
end)

describe("Nav.showQuest", function()
  it("sets the waypoint (no focus pin of ours), closes the book and opens the map", function()
    local ns, _, fake, out = ui.load({ state = "S18" })
    ns.Settings.set("pinsAll", false)
    ns.UI.open()
    assert.is_true(ns.UI.Nav.showQuest(4763))
    assert.same({ uiMapID = 1439, x = 0.374, y = 0.401 }, fake.waypoints[#fake.waypoints])
    assert.is_true(fake.superTracked)
    assert.same({ 1439 }, fake.openedMaps)
    assert.is_false(ns.UI.isShown())
    assert.equal(PREFIX .. "Waypoint set: The Blackwood Corrupted (Darkshore 37.4, 40.1)", out[#out])
    -- the game's super-track pinpoint is the one marker
    assert.equal(0, #pinsFor(ns, 1439))
  end)

  it("Show on Map passes the quest's task", function()
    local ns, env = ui.load({ state = "S18", chardb = NO_GUIDE })
    ns.UI.Nav.showQuest(4763) -- a giver
    assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
    env.C_SuperTrack.SetSuperTrackedQuestID = nil -- no super-track: the waypoint
    ns.UI.Nav.showQuest(966) -- in the log: an objective
    assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
    ns.UI.Nav.showQuest(4730) -- complete in the log: its turn-in
    assert.same({ actions = { { 4730, "turnin" } } }, ns.MapPins.task())
  end)

  it("no turn-in place: a complete quest's turn-in task is at the giver's spot; the box: Go to the waypoint", function()
    local ns, _, fake = ui.load({ state = "S18", chardb = NO_GUIDE, patch = function(d) d.quests[4730][12] = nil end })
    assert.is_true(ns.UI.Nav.showQuest(4730))
    assert.same({ uiMapID = 1439, x = 0.36, y = 0.45 }, fake.waypoints[#fake.waypoints])
    assert.same({ actions = { { 4730, "turnin" } } }, ns.MapPins.task())
    assert.same({ title = "Beached Sea Creature", lines = { { text = "Go to the waypoint", done = false } },
      fallback = true }, ui.boxModel(ns))
  end)

  it("a turn-in place without coordinates: the turn-in task is at the giver's spot, not 'No map position known'", function()
    local ns, _, fake, out = ui.load({ state = "S18", chardb = NO_GUIDE, patch = function(d) d.quests[4730][12] = { 1, 3371 } end })
    assert.is_true(ns.UI.Nav.showQuest(4730))
    assert.same({ uiMapID = 1439, x = 0.36, y = 0.45 }, fake.waypoints[#fake.waypoints])
    assert.same({ actions = { { 4730, "turnin" } } }, ns.MapPins.task())
    -- the box names the turn-in NPC the data knows
    assert.same({ title = "Beached Sea Creature", lines = { { text = "Turn in to Marine Tidehunter",
      mark = "Marine Tidehunter", markID = 3371, done = false } } }, ui.boxModel(ns))
    for _, line in ipairs(out) do assert.is_nil(line:find("No map position known", 1, true)) end
  end)

  it("adds the focus pin when the waypoint fails", function()
    local ns, env, fake, out = ui.load({ state = "S18" })
    ns.Settings.set("pinsAll", false)
    env.C_SuperTrack.SetSuperTrackedUserWaypoint = function() error("blocked") end
    assert.is_true(ns.UI.Nav.showQuest(4763))
    assert.equal(PREFIX .. "Waypoints are not available on this client.", out[#out])
    local pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.same({ 4763 }, questIDs(pins[1]))
    assert.same({ 1439 }, fake.openedMaps)
    assert.same({}, env.errors)
  end)

  it("a working waypoint clears an earlier focus pin", function()
    local ns, env = ui.load({ state = "S18" })
    ns.Settings.set("pinsAll", false)
    local point = env.UiMapPoint
    env.UiMapPoint = nil
    ns.UI.Nav.showQuest(1010) -- Ashenvale giver, no waypoint: focus pin
    assert.equal(1, #pinsFor(ns, 1440))
    env.UiMapPoint = point
    ns.UI.Nav.showQuest(4763)
    assert.equal(0, #pinsFor(ns, 1440))
    assert.equal(0, #pinsFor(ns, 1439))
  end)

  it("super-tracks an in-progress quest, with no user waypoint", function()
    local ns, env, fake, out = ui.load({ state = "S18", chardb = NO_GUIDE })
    assert.is_true(ns.UI.Nav.showQuest(966))
    assert.equal(966, fake.superTrackedQuest)
    assert.same({}, fake.waypoints)
    assert.same({ 1439 }, fake.openedMaps)
    assert.equal(PREFIX .. "Tracking The Tower of Althalaxx on the map.", out[#out])
    assert.same({}, env.errors)
  end)

  it("Show on Map for a quest in the log fills the box", function()
    local ns, _, fake = ui.load({ state = "S18", chardb = NO_GUIDE })
    assert.is_true(ns.UI.Nav.showQuest(966))
    assert.equal(966, fake.superTrackedQuest)
    assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
  end)

  it("falls back to a waypoint without the quest super-track API", function()
    local ns, env, fake = ui.load({ state = "S18", chardb = NO_GUIDE })
    env.C_SuperTrack.SetSuperTrackedQuestID = nil
    assert.is_true(ns.UI.Nav.showQuest(966))
    assert.same({ uiMapID = 1439, x = 0.56, y = 0.26 }, fake.waypoints[1])
    assert.is_nil(fake.superTrackedQuest)
  end)

  it("says when no position is known", function()
    local ns, _, fake, out = ui.load({ state = "S18", chardb = NO_GUIDE,
      patch = function(d) d.quests[7007][11] = nil end })
    assert.is_false(ns.UI.Nav.showQuest(7007))
    assert.equal(PREFIX .. "No map position known for Broken Record.", out[#out])
    assert.same({}, fake.openedMaps)
    assert.same({}, fake.waypoints)
  end)

  it("in combat the waypoint is set now and the map opens once after the fight", function()
    local ns, _, fake, out = ui.load({ state = "S18", chardb = NO_GUIDE })
    fake.combat(true)
    ns.UI.Nav.showQuest(1010)
    ns.UI.Nav.showQuest(4763)
    assert.equal(2, #fake.waypoints)
    assert.same({}, fake.openedMaps)
    local n = 0
    for _, l in ipairs(out) do if l == PREFIX .. "The map opens after the fight." then n = n + 1 end end
    assert.equal(1, n)
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same({ 1439 }, fake.openedMaps)
  end)

  it("falls back to WorldMapFrame without OpenWorldMap, and to nothing without either", function()
    local ns, env, fake = ui.load({ state = "S18", worldMap = true, without = { "OpenWorldMap" } })
    ns.UI.Nav.showQuest(4763)
    assert.is_true(env.WorldMapFrame:IsShown())
    assert.equal(1439, env.WorldMapFrame.mapID)

    local ns2, env2, fake2, out2 = ui.load({ state = "S18", without = { "OpenWorldMap" } })
    assert.is_true(ns2.UI.Nav.showQuest(4763))
    assert.same({}, fake2.openedMaps)
    assert.same({}, env2.errors)
    assert.is_nil(fake.superTrackedQuest)
  end)

  it("uses ShowUIPanel for the map when the client has it", function()
    local shown
    local ns, env = ui.load({ state = "S18", worldMap = true, without = { "OpenWorldMap" },
      globals = { ShowUIPanel = function(f) shown = f; f:Show() end } })
    ns.UI.Nav.showQuest(4763)
    assert.equal(env.WorldMapFrame, shown)
    assert.equal(1439, env.WorldMapFrame.mapID)
  end)
end)

-- The focus pin is the fallback for a client without working waypoints.
describe("focus pin (no waypoints)", function()
  local NO_WAYPOINT = { "UiMapPoint" }

  it("shows with pinsAll off and only on its own map", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(1010) -- Ashenvale giver
    local a, d = pinsFor(ns, 1440), pinsFor(ns, 1439)
    assert.equal(1, #a)
    assert.same({ 1010 }, questIDs(a[1]))
    assert.equal("Shown on map", a[1].quests[1].section)
    assert.equal("pickup", a[1].kind)
    assert.equal(0, #d)
  end)

  it("does not duplicate a recommended quest's pin", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", true)
    local before = #pinsFor(ns, 1439)
    ns.UI.Nav.showQuest(4763)
    local pins = pinsFor(ns, 1439)
    assert.equal(before, #pins)
    local count = 0
    for _, p in ipairs(pins) do
      for _, id in ipairs(questIDs(p)) do if id == 4763 then count = count + 1 end end
    end
    assert.equal(1, count)
  end)

  it("count and describe read the model, focus included", function()
    local ns, env = ui.load({ state = "S18", worldMap = true, without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(1010)
    env.WorldMapFrame:SetMapID(1440)
    env.WorldMapFrame:Show()
    assert.equal(1440, ns.MapPins.model(1440)[1].mapID)
    assert.equal(1, ns.MapPins.count())
    assert.truthy(ns.MapPins.describe():find(": 1", 1, true))
  end)

  it("is dropped once its quest is completed, or a pickup is in the log (F26)", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(1010)
    assert.equal(1, #pinsFor(ns, 1440))
    ns.Advisor.last.state.log[1010] = { complete = false }
    assert.equal(0, #pinsFor(ns, 1440))

    ns.Advisor.last.state.log[1010] = nil
    ns.UI.Nav.showQuest(1010)
    assert.equal(1, #pinsFor(ns, 1440))
    ns.Advisor.last.state.completed[1010] = true
    assert.equal(0, #pinsFor(ns, 1440))
  end)

  it("names who is at its place: the giver for a pickup, the turn-in NPC for a turn-in", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(4763) -- picked up from Sentinel Shaya
    local pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.same({ kind = 1, id = 3649, name = "Sentinel Shaya" }, pins[1].who)
    ns.UI.Nav.showQuest(4730) -- complete: turned in to Marine Tidehunter
    pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.same({ kind = 1, id = 3371, name = "Marine Tidehunter" }, pins[1].who)
    -- a bare place names no one
    ns.UI.Nav.showPlace({ mapID = 1440, x = 30, y = 40 }, "Somewhere", "turnin")
    assert.is_nil(pinsFor(ns, 1440)[1].who)
  end)

  it("is markable on the world map: Shift+click line and cover for its NPC", function()
    local ns, env, fake = ui.load({ state = "S18", worldMap = true, without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    ns.UI.Nav.showQuest(4763)
    local pin
    for _, p in ipairs(wm.pins) do
      if p.entry.quests[1].id == 4763 then pin = p end
    end
    assert.is_truthy(pin)
    assert.equal("Shown on map", pin.entry.quests[1].section)
    fake.enter(pin)
    local last = fake.tooltip.lines[#fake.tooltip.lines]
    assert.equal("Shift+click: mark Sentinel Shaya " .. ns.UI.Mark.iconText(7), last[1])
    fake.shift = true
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    local cover = ns.UI.Mark.covering(pin)
    assert.is_truthy(cover)
    assert.equal(ns.UI.Mark.macro("Sentinel Shaya"), cover:GetAttribute("*macrotext1"))
    assert.same({}, env.errors)
  end)

  it("a mini map marker's focus pin names the marker's NPC; a merged shield of two NPCs names no one", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT,
      patch = function(d) d.quests[965][12] = { 1, 3371, 1439, 39.2, 43.7 } end })
    ns.Settings.set("pinsAll", false)
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1] -- Sentinel Shaya, giver and turn-in
    g:GetScript("OnClick")(g, "LeftButton")
    assert.same({ kind = 1, id = 3649, name = "Sentinel Shaya" }, pinsFor(ns, 1439)[1].who)
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 965 }) -- giver 39.1, 43.6 and turn-in 3371 merged
    g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.is_true(g.point.merged)
    g:GetScript("OnClick")(g, "LeftButton")
    local pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.is_nil(pins[1].who)
  end)

  it("no turn-in place: a complete quest still gets a pin, a turn-in at the giver's spot naming no one", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT, patch = function(d) d.quests[4730][12] = nil end })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(4730)
    local pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.same({ 36.0, 45.0, "turnin", { 4730 } }, { pins[1].x, pins[1].y, pins[1].kind, questIDs(pins[1]) })
    assert.is_nil(pins[1].who)
  end)

  it("a turn-in focus stays while its quest is in the log", function()
    local ns = ui.load({ state = "S18", without = NO_WAYPOINT })
    ns.Settings.set("pinsAll", false)
    ns.UI.Nav.showQuest(4730) -- complete in the log
    local pins = pinsFor(ns, 1439)
    assert.equal(1, #pins)
    assert.equal("turnin", pins[1].kind)
  end)
end)

describe("Nav.showPlace", function()
  it("sets a waypoint for a bare place and no focus pin", function()
    local ns, _, fake, out = ui.load({ state = "S18", chardb = NO_GUIDE })
    ns.Settings.set("pinsAll", false)
    ns.UI.open()
    assert.is_true(ns.UI.Nav.showPlace({ mapID = 1440, x = 30, y = 40 }, "Somewhere", "turnin"))
    assert.same({ uiMapID = 1440, x = 0.3, y = 0.4 }, fake.waypoints[1])
    assert.same({ 1440 }, fake.openedMaps)
    assert.is_false(ns.UI.isShown())
    assert.equal(0, #pinsFor(ns, 1440))
    assert.equal(PREFIX .. "Waypoint set: Somewhere (Ashenvale 30.0, 40.0)", out[#out])
  end)

  -- the mini map's markers come this way (UI/MiniMap.lua clickMarker)
  it("passes its task to the waypoint", function()
    local ns = ui.load({ state = "S18", chardb = NO_GUIDE })
    local task = { actions = { { 4730, "turnin" } } }
    assert.is_true(ns.UI.Nav.showPlace({ mapID = 1439, x = 37.0, y = 44.0 }, "Marine Tidehunter", "turnin", task))
    assert.same(task, ns.MapPins.task())
  end)

  it("sets a focus pin when the waypoint fails", function()
    local ns, env, fake = ui.load({ state = "S18" })
    ns.Settings.set("pinsAll", false)
    env.C_Map.SetUserWaypoint = function() error("blocked") end
    assert.is_true(ns.UI.Nav.showPlace({ mapID = 1440, x = 30, y = 40 }, "Somewhere", "turnin"))
    assert.equal("turnin", pinsFor(ns, 1440)[1].kind)
    assert.same({ 1440 }, fake.openedMaps)
    assert.same({}, env.errors)
  end)
end)

describe("/advisor map", function()
  it("shows the quest, and prints usage for a bad argument", function()
    local ns, _, fake, out = ui.load({ state = "S18" })
    ns.Slash.handle("map 4763")
    assert.same({ 1439 }, fake.openedMaps)
    ns.Slash.handle("map x")
    assert.equal(PREFIX .. "Usage: /advisor map <questID>", out[#out])
    ns.Slash.handle("help")
    local found
    for _, l in ipairs(out) do
      if l == "  /advisor map <questID> — show a quest on the map" then found = true end
    end
    assert.is_true(found)
  end)
end)

-- 0.6.1 final review, on the shipped data: 1098 Deathstalkers in Shadowfang (turned in to NPC 4444,
-- a record without a spot) complete, and 3446 Into the Depths (the Altar of Hakkar, no spot; no
-- objective points) in progress. Skipped without the data.
local DATA = { "Meta", "Zones", "NPCs", "Dungeons", "Quests" }
local function haveData()
  for _, f in ipairs(DATA) do
    local h = io.open("LevelingAdvisor/Data/" .. f .. ".lua", "r")
    if not h then return false end
    h:close()
  end
  return true
end

;(haveData() and describe or pending)("turn-in place unknown on the shipped data", function()
  local ns, db
  local state = { log = { [1098] = { complete = true }, [3446] = { complete = false } } }

  setup(function()
    ns = ui.load({ noData = true, state = false })
    for _, f in ipairs(DATA) do
      assert(loadfile("LevelingAdvisor/Data/" .. f .. ".lua"))("LevelingAdvisor", ns)
    end
    db = ns.DB.new(ns.Data)
  end)

  it("Show on Map: the turn-in at the giver's spot, naming no one", function()
    local p, k = ns.UI.Nav.placeFor(db, 1098, state)
    assert.same({ 1421, 43.4, 40.9, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
    p, k = ns.UI.Nav.placeFor(db, 3446, state)
    assert.same({ 1446, 52.7, 45.9, "turnin" }, { p.mapID, p.x, p.y, k })
    assert.is_nil(p.who)
  end)

  it("the mini map: the giver marker is the turn-in (turninUnknown), complete or with no objective point", function()
    local QI = ns.UI.QuestInfo
    local m = QI.miniMap(db, db:quest(1098), state)
    assert.same({ true, true }, { m.complete, m.turninUnknown })
    m = QI.miniMap(db, db:quest(3446), state)
    assert.same({ false, true }, { m.complete, m.turninUnknown })
    assert.is_nil(QI.miniMap(db, db:quest(1098), { log = {} }).turninUnknown) -- not in the log
  end)
end)
