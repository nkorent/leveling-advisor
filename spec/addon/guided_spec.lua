-- The optimised leveling guide in the addon (1.9.0): the setting, the guide's target and stops,
-- what is kept for the character, and the task box's words for a stop. On the shipped data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

if not H.haveData() then
  describe("the optimised guide (addon)", function() pending("the generated data is not built", function() end) end)
  return
end

describe("the optimised guide (addon)", function()
  local real
  setup(function()
    real = {}
    H.loadData(real)
  end)

  -- a new Undead mage at the first quest giver of Deathknell
  local function load(settings)
    local ns, _, fake = ui.load({ state = false, chardb = { settings = settings }, patch = function(data)
      for k in pairs(data) do data[k] = nil end
      for k, v in pairs(real.Data) do data[k] = v end
    end })
    local who = { map = 1420, x = 30.2, y = 71.7, level = 1, completed = {}, log = {} }
    local api = {
      faction = function() return "Horde" end, race = function() return 5 end,
      class = function() return "MAGE", 8 end, level = function() return who.level end,
      xp = function() return 0 end, xpMax = function() return 400 end,
      mapID = function() return who.map end, position = function() return who.x / 100, who.y / 100 end,
      completed = function() return who.completed end, logEntries = function() return who.log end,
      greyAtOrBelow = function() return nil end, itemCount = function() return 0 end,
    }
    local snap = ns.Adapter.snapshot
    local function result()
      fake.setState(snap(api, ns.db, ns.chardb, ns.Advisor.db))
      fake.flush()
    end
    ns.UI.Guide.setEnabled(true)
    return ns, who, result, fake
  end

  it("is off by default: the live guide leads and nothing is kept", function()
    local ns, _, result = load({ guide = true })
    result()
    assert.is_false(ns.Settings.get("fixedGuide"))
    assert.is_nil(ns.chardb.guided)
    assert.is_nil(ns.Advisor.last.rec.zones[1].guided)
  end)

  it("leads a new Undead to the first quest of the fixed route and keeps the part", function()
    local ns, who, result = load({ guide = true, fixedGuide = true })
    result()
    local t = ns.UI.Guide.target()
    assert.same({ 1420, 363, "pickup" }, { t.mapID, t.questID, t.kind })
    assert.equals("Undead 1-6 Deathknell", ns.chardb.guided.part)
    assert.is_true(ns.Advisor.last.rec.zones[1].guided)
    -- taken and done: the next quest's objective
    who.completed, who.log = { 363 }, { [364] = {} }
    result()
    t = ns.UI.Guide.target()
    assert.same({ 364, "objective" }, { t.questID, t.kind })
  end)

  it("goes back to the live guide when the setting is turned off", function()
    local ns, _, result, fake = load({ guide = true, fixedGuide = true })
    result()
    ns.Settings.set("fixedGuide", false)
    fake.flush()
    result()
    assert.is_nil(ns.Advisor.last.rec.zones[1].guided)
    assert.is_nil(ns.Advisor.last.state.guided)
  end)

  it("shows a stop of the route before the route's step, and marks it visited", function()
    local ns, _, result = load({ guide = true, fixedGuide = true })
    result()
    local stop = { kind = "f", text = "Brill", mapID = 1420, x = 30.3, y = 71.8, key = "Part#9" }
    local realStop = ns.Advisor.guidedStop
    ns.Advisor.guidedStop = function() return stop end
    local t = ns.UI.Guide.target()
    assert.same({ "travel", "flightpath", "Part#9" }, { t.kind, t.travel.kind, t.stop })
    assert.equals("Get the flight path: Brill", t.label)
    assert.is_true(ns.UI.Guide.trainStop())
    -- the flight map opened beside it: visited
    assert.is_false(ns.Advisor.guidedVisited("h"))
    assert.is_true(ns.Advisor.guidedVisited("f"))
    assert.is_true(ns.chardb.guided.done["Part#9"])
    -- an inn on another map waits for the route to lead there
    stop = { kind = "h", text = "Brill", mapID = 1458, x = 50, y = 50, key = "Part#10" }
    assert.is_nil(ns.UI.Guide.target().stop)
    ns.Advisor.guidedStop = realStop
  end)

  it("skips a dungeon run and finds its place again on request", function()
    local ns, _, result = load({ guide = true, fixedGuide = true })
    result()
    ns.chardb.guided.dungeon = "WC"
    ns.Advisor.guidedSkipDungeon()
    assert.is_nil(ns.chardb.guided.dungeon)
    assert.is_true(ns.chardb.guided.dungeons.WC)
    -- 1.12.0: the place is forgotten, what was visited or skipped is kept
    ns.chardb.guided.part, ns.chardb.guided.done.f1 = "Some part", true
    ns.Advisor.guidedRestart()
    assert.is_nil(ns.chardb.guided.part)
    assert.is_true(ns.chardb.guided.done.f1)
    assert.is_true(ns.chardb.guided.dungeons.WC)
  end)

  it("words a quest that starts from an item: what to loot, from what, and what it starts", function()
    local ns = load({ guide = true })
    local db = ns.Advisor.db
    local m = ns.UI.TaskBox.model({ actions = { { 2, "pickup" } } }, db, { completed = {}, log = {}, level = 30 })
    assert.equals("Loot Sharptalon's Claw from Sharptalon and use it to start Sharptalon's Claw", m.lines[1].text)
    assert.equals("Loot Sharptalon's Claw from Sharptalon", m.words)
  end)

  it("turns the optimised route on and off with /advisor route", function()
    local ns = load({ guide = true })
    ns.Slash.handle("route on")
    assert.is_true(ns.Settings.get("fixedGuide"))
    ns.Slash.handle("route")
    assert.is_false(ns.Settings.get("fixedGuide"))
  end)

  it("switches one dungeon of the route on or off with /advisor dungeon, and keeps it over a restart", function()
    local ns, _, result = load({ guide = true, fixedGuide = true })
    result()
    ns.Slash.handle("dungeon s on")
    ns.Slash.handle("dungeon RC off")
    assert.same({ S = true, RC = false }, ns.chardb.routeDungeons)
    ns.Advisor.guidedRestart()
    result()
    assert.same({ S = true, RC = false }, ns.chardb.guided.pick)
    ns.Slash.handle("dungeon S auto")
    assert.same({ RC = false }, ns.chardb.routeDungeons)
    ns.Slash.handle("dungeon nonsense on") -- an unknown key changes nothing
    ns.Slash.handle("dungeon")             -- the list
    assert.same({ RC = false }, ns.chardb.routeDungeons)
  end)

  it("words the stops in the task box", function()
    local ns = load({ guide = true })
    local db = ns.Advisor.db
    local function model(travel) return ns.UI.TaskBox.model({ travel = travel }, db, nil, nil, ns.Util.name) end
    local m = model({ kind = "level", to = 1420, level = 6 })
    assert.equals("Reach level 6", m.title)
    assert.equals("Reach level 6: fight the creatures around here", m.words)
    assert.equals("Set your Hearthstone in Brill", model({ kind = "bind", to = 1420, label = "Brill" }).title)
    assert.equals("Talk to the flight master", model({ kind = "flightpath", to = 1420, label = "Brill" }).lines[1].text)
    local d = model({ kind = "dungeon", to = 1413, label = "Wailing Caverns", quests = { 1486, 1487 } })
    assert.equals("Go into Wailing Caverns", d.title)
    assert.equals(2, #d.lines)
    assert.truthy(d.lines[1].text:find("Deviate Hides", 1, true))
  end)
end)
