-- The guide (0.3.0): a waypoint to the next step of the top zone's route, set
-- quietly on each advisor result when the target changes. It pauses when the
-- player removes or replaces its waypoint, and "Resume leveling guide" continues it.
local ui = require("spec.helpers.ui")

local vector, said = ui.vector, ui.said

-- The fixture's Darkshore (1439) plan for G18, S18 with Beached Sea Creature (4730)
-- turned in and Aquatic Form (5061) done: step 1 picks up The Blackwood Corrupted
-- (4763) at 37.4, 40.1; step 2 picks up Either Way (7003) at 40, 40; step 3 is
-- 4763's objectives at 52.5, 33.4. (In S18 itself the route weighs 4730's turn-in
-- and 5061's pickup above the lone pickup at the player's feet, 0.6.1 Task 13.) This state is
-- ui.g18.
local G18 = ui.g18()

-- 4763 picked up: step 1 is done, step 2 is next.
local function took4763() return ui.g18({ [4763] = { complete = false } }) end
-- ... and Either Way done: step 3 is next.
local function did7003() return ui.g18({ [4763] = { complete = false } }, { [7003] = true }) end

local function at(wp, mapID, x, y)
  assert.is_table(wp)
  assert.equal(mapID, wp.uiMapID)
  assert.near(x, wp.x, 1e-9)
  assert.near(y, wp.y, 1e-9)
end

describe("Guide", function()
  local ns, env, fake, out, Guide

  local function load(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = G18 end
    ns, env, fake, out = ui.load(opts)
    Guide = ns.UI.Guide
  end

  describe("target", function()
    it("is the current step of the top zone's route, with its first open quest", function()
      load()
      assert.same({ mapID = 1439, x = 37.4, y = 40.1, questID = 4763, kind = "pickup",
        label = "The Blackwood Corrupted", actions = { { 4763, "pickup" } } }, Guide.target())
    end)

    it("follows the route", function()
      load()
      fake.setState(took4763())
      -- the step's open actions come along (the waypoint's task)
      assert.same({ mapID = 1439, x = 40, y = 40, questID = 7003, kind = "pickup", label = "Either Way",
        actions = { { 7003, "pickup" }, { 7003, "turnin" } } }, Guide.target())
      fake.setState(did7003())
      local t = Guide.target()
      assert.same({ 1439, 52.5, 33.4, 4763, "objective" }, { t.mapID, t.x, t.y, t.questID, t.kind })
    end)

    -- 0.7.0 Task 5: a running Turn-in journey (UI/Journey.lua) takes precedence over the route.
    it("is the Turn-in journey's step while it runs, and the route's once it stops", function()
      load({ state = ui.g18({ [966] = { complete = true } }) })
      local route = Guide.target()
      assert.same({ 4763, "pickup" }, { route.questID, route.kind })
      assert.is_true((ns.UI.Journey.start()))
      assert.same({ mapID = 1439, x = 55, y = 24.9, questID = 966, kind = "turnin", label = "The Tower of Althalaxx",
        actions = { { 966, "turnin" } } }, Guide.target())
      assert.same(Guide.target(), ns.UI.Journey.target())
      at(fake.waypoints[#fake.waypoints], 1439, 0.55, 0.249)
      assert.matches("^Guide: on — next: The Tower of Althalaxx %(turn in%), Darkshore", Guide.describe())
      ns.UI.Journey.stop("user")
      assert.same(route, Guide.target())
      fake.flush()
      at(fake.waypoints[#fake.waypoints], 1439, 0.374, 0.401)
      assert.same({}, env.errors)
    end)

    it("a journey's travel step: kind travel, its ride, no quest; /advisor guide names it", function()
      load({ state = ui.g18({ [1081] = { complete = true } }) })
      assert.is_true((ns.UI.Journey.start()))
      local t = Guide.target()
      assert.same({ mapID = 1439, x = 32, y = 44, kind = "travel", label = "Take the boat to Loch Modan",
        travel = { kind = "boat", to = 1432, label = "Loch Modan" } }, t)
      assert.is_nil(t.questID)
      at(fake.waypoints[#fake.waypoints], 1439, 0.32, 0.44)
      assert.equal("Guide: on — next: Take the boat to Loch Modan (Turn-in route), Darkshore (32.0, 44.0).",
        Guide.describe())
      assert.is_truthy(Guide.debugLine():find("nil travel 1439 32.0,44.0", 1, true))
      assert.same({}, env.errors)
    end)

    it("is nil without a result or without a recommended zone", function()
      load({ state = false })
      assert.is_nil(Guide.target())
      fake.setState("H20")
      assert.same({}, ns.Advisor.last.rec.zones)
      assert.is_nil(Guide.target())
      assert.equal(0, #fake.waypoints)
      assert.same({}, env.errors)
    end)
  end)

  -- the target reads one route model per result, plan and arrived name, not one per ask
  describe("the route model", function()
    local builds
    local function countBuilds()
      builds = 0
      local route = ns.UI.Model.route
      ns.UI.Model.route = function(...)
        builds = builds + 1
        return route(...)
      end
    end

    it("is not built again for the asks of an update with nothing changed", function()
      load()
      countBuilds()
      local t = Guide.target()
      assert.same(t, Guide.target())
      Guide.describe()
      Guide.debugLine()
      assert.equal(0, builds)
    end)

    it("is built once for a new result", function()
      load()
      countBuilds()
      fake.setState(took4763())
      assert.equal(40, Guide.target().x)
      Guide.describe()
      assert.equal(1, builds)
    end)

    it("is built again when a name arrives: the target carries it", function()
      load({ globals = { GetLocale = function() return "deDE" end } })
      fake.useQuestTitles()
      fake.useClock()
      fake.flush() -- the plan's full order arrives
      assert.equal("The Blackwood Corrupted", Guide.target().label)
      fake.questTitles[4763] = "Der verdorbene Schwarzwald"
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 4763, true)
      fake.flush()
      assert.equal("Der verdorbene Schwarzwald", Guide.target().label)
    end)
  end)

  describe("on each advisor result", function()
    it("the guide's waypoint carries its step", function()
      load()
      local t = Guide.target()
      assert.same({ t.questID, t.kind }, ns.MapPins.task().actions[1])
    end)

    it("a turn-in target: the box names the turn-in NPC, then the step's next open action", function()
      -- S18: step 1 turns in Beached Sea Creature (4730) and picks up Aquatic Form (5061) there
      load({ state = "S18" })
      assert.same({ 4730, "turnin" }, { Guide.target().questID, Guide.target().kind })
      assert.same({ actions = { { 4730, "turnin" }, { 5061, "pickup" }, { 5061, "turnin" } } }, ns.MapPins.task())
      assert.same({ title = "Beached Sea Creature", lines = { { text = "Turn in to Marine Tidehunter",
        mark = "Marine Tidehunter", markID = 3371, done = false } } }, ui.boxModel(ns))
      -- 4730 turned in: Aquatic Form's giver is next (the data names no NPC there)
      local done = ui.with("S18", { log = { [966] = { complete = false } },
        completed = { [4762] = true, [965] = true, [4730] = true } })
      assert.same({ title = "Aquatic Form", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
        ui.boxModel(ns, done))
    end)

    it("sets a waypoint on the first result, without a chat line", function()
      load()
      assert.equal(1, #fake.waypoints)
      at(fake.waypoints[1], 1439, 0.374, 0.401)
      assert.is_true(fake.superTracked)
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.is_false(said(out, "Waypoint set"))
      assert.is_true(Guide.enabled())
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)

    it("does not set it again for the same target", function()
      load()
      ns.Advisor.compute()
      ns.Advisor.compute()
      assert.equal(1, #fake.waypoints)
    end)

    it("sets a new one when the step changes", function()
      load()
      fake.setState(took4763())
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.40, 0.40)
      fake.setState(did7003())
      assert.equal(3, #fake.waypoints)
      at(fake.waypoints[3], 1439, 0.525, 0.334)
      assert.is_false(said(out, "Waypoint set"))
    end)

    it("sets nothing when it is off", function()
      load({ chardb = { settings = { guide = false } } })
      assert.is_false(Guide.enabled())
      fake.setState(took4763())
      assert.equal(0, #fake.waypoints)
    end)

    it("off stops it and removes its own waypoint", function()
      load()
      assert.is_true(ns.MapPins.isOurWaypoint())
      Guide.setEnabled(false)
      assert.equal(1, fake.cleared)
      assert.is_nil(fake.userWaypoint)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED") -- the game reports the clear
      fake.setState(took4763())
      assert.equal(1, #fake.waypoints)
      assert.is_nil(fake.userWaypoint)
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)

    it("never replaces a waypoint the player placed before it set one", function()
      load({ state = false })
      fake.setUserWaypoint(1439, 0.5, 0.5)
      fake.setState(G18)
      assert.equal(0, #fake.waypoints)
      assert.is_true(Guide.paused())
      assert.equal(0.5, fake.userWaypoint.position.x)
    end)

    it("after a reload its own waypoint (the saved spot) is still its own", function()
      load({ state = false, chardb = { guideState = { spot = { mapID = 1439, x = 37.4, y = 40.1 } } } })
      fake.setUserWaypoint(1439, 0.374, 0.401)
      fake.setState(G18)
      assert.is_false(Guide.paused())
      assert.equal(1, #fake.waypoints)
      assert.is_true(ns.MapPins.isOurWaypoint())
    end)
  end)

  describe("the player's waypoint", function()
    it("pauses when the player removes the guide's waypoint", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      fake.setState(took4763())
      assert.equal(1, #fake.waypoints)
      assert.is_nil(fake.userWaypoint)
    end)

    it("pauses when the player places a waypoint of their own", function()
      load()
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      fake.setState(took4763())
      assert.equal(1, #fake.waypoints)
      assert.equal(0.5, fake.userWaypoint.position.x)
    end)

    it("pauses for a Show on Map waypoint too (the player chose it)", function()
      load()
      ns.MapPins.setWaypoint({ mapID = 1440, x = 10, y = 10, quests = { { name = "Elsewhere" } } })
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      fake.setState(took4763())
      at(fake.waypoints[#fake.waypoints], 1440, 0.1, 0.1)
    end)

    it("does not pause for its own waypoint", function()
      load()
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.setState(took4763())
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
    end)

    it("does not pause when it has set nothing", function()
      load({ state = "H20" })
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
    end)

    it("a login-time update with no waypoint restored does not pause it (it set none this session)", function()
      load({ state = false, chardb = { guideState = { spot = { mapID = 1439, x = 37.4, y = 40.1 } } } })
      assert.is_nil(fake.userWaypoint)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
      fake.setState(G18)
      assert.equal(1, #fake.waypoints)
      at(fake.waypoints[1], 1439, 0.374, 0.401)
      -- from now on a removal pauses it
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
    end)

    it("a waypoint the game clears on arrival does not pause it", function()
      load()
      env.C_Map.GetPlayerMapPosition = function(mapID, unit)
        assert.equal("player", unit)
        if mapID == 1439 then return vector(0.375, 0.402) end
      end
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
      fake.setState(took4763())
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.40, 0.40)
    end)

    it("a removal far from the waypoint is the player's: it pauses", function()
      load()
      env.C_Map.GetPlayerMapPosition = function() return vector(0.6, 0.6) end
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
    end)

    it("arrival means within 40 yards: a removal 38 yards away is an arrival, 42 yards a pause", function()
      -- the waypoint is 4763's giver at 37.4, 40.1; the player stands due east of it
      local function removedFrom(yards)
        load()
        local perPercent = ns.Geo.distance(ns.Advisor.db, { 1439, 37.4, 40.1 }, { 1439, 38.4, 40.1 })
        env.C_Map.GetPlayerMapPosition = function() return vector((37.4 + yards / perPercent) / 100, 0.401) end
        fake.setUserWaypoint(nil)
        ns.Events.dispatch("USER_WAYPOINT_UPDATED")
        return Guide.paused()
      end
      assert.is_false(removedFrom(38))
      assert.is_true(removedFrom(42))
    end)

    -- The game cleared it on arrival and the guide forgot the spot; after a
    -- /reload the same step must not put it back under the player's feet.
    local function reachAndReload()
      load()
      env.C_Map.GetPlayerMapPosition = function(mapID)
        if mapID == 1439 then return vector(0.375, 0.402) end
      end
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
      load({ chardb = env.LevelingAdvisorCharDB })
    end

    it("after a reload, a waypoint reached before is not placed again for the same step", function()
      reachAndReload()
      assert.equal(0, #fake.waypoints)
      ns.Advisor.compute()
      assert.equal(0, #fake.waypoints)
      assert.is_false(Guide.paused())
      -- the step changes: the guide moves on, and forgets the reached one
      fake.setState(took4763())
      assert.equal(1, #fake.waypoints)
      at(fake.waypoints[1], 1439, 0.40, 0.40)
      assert.is_nil(env.LevelingAdvisorCharDB.guideState.reached)
      assert.same({}, env.errors)
    end)

    it("after a reload, Resume still places the reached step: the player asked", function()
      reachAndReload()
      assert.equal("set", Guide.continue())
      assert.equal(1, #fake.waypoints)
      at(fake.waypoints[1], 1439, 0.374, 0.401)
    end)

    it("says once in chat that it paused, and how to resume", function()
      load()
      local line = "|cffffd100Leveling Advisor:|r guide paused — click Resume leveling guide to continue."
      local function count()
        local n = 0
        for _, l in ipairs(out) do if l == line then n = n + 1 end end
        return n
      end
      assert.equal(0, count())
      ns.MapPins.setWaypoint({ mapID = 1440, x = 10, y = 10, quests = { { name = "Elsewhere" } } })
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.equal(1, count())
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.setState(took4763())
      assert.equal(1, count())
      Guide.continue()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.equal(2, count())
      -- a pause kept from an earlier session is not a new one
      local saved = env.LevelingAdvisorCharDB
      load({ chardb = saved })
      assert.is_true(Guide.paused())
      assert.is_false(said(out, "guide paused"))
    end)

    it("the pause is kept per character", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(env.LevelingAdvisorCharDB.guideState.paused)
      local saved = env.LevelingAdvisorCharDB
      load({ chardb = saved })
      assert.is_true(Guide.paused())
      assert.equal(0, #fake.waypoints)
    end)
  end)

  describe("continue", function()
    it("resumes and sets the current target at once", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.equal("set", Guide.continue())
      assert.is_false(Guide.paused())
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.374, 0.401)
      fake.setState(took4763())
      assert.equal(3, #fake.waypoints)
    end)

    it("replaces the player's own waypoint: they asked for it", function()
      load()
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.continue()
      at(fake.waypoints[#fake.waypoints], 1439, 0.374, 0.401)
      assert.is_true(ns.MapPins.isOurWaypoint())
    end)

    it("waits for the end of combat", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.combat(true)
      assert.equal("combat", Guide.continue())
      assert.equal(1, #fake.waypoints)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal(2, #fake.waypoints)
      assert.is_false(Guide.paused())
    end)

    it("does nothing while the guide is off", function()
      load()
      Guide.setEnabled(false)
      assert.equal("off", Guide.continue())
      assert.equal(1, #fake.waypoints)
    end)

    it("says when there is no next step", function()
      load({ state = "H20" })
      assert.equal("none", Guide.continue())
    end)

    -- The book computes only while it is open, so the last result may be older
    -- than the quest log: Resume asks for a fresh one, which moves the waypoint on.
    it("asks for a fresh result, so a step done since the last one moves on", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
      ns.Adapter.snapshot = function() return took4763() end -- picked up with the book closed
      local n = ns.Advisor.computes
      assert.equal("set", Guide.continue())
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      at(fake.waypoints[#fake.waypoints], 1439, 0.40, 0.40)
      assert.is_false(Guide.paused())
    end)

    it("turning it on asks for a fresh result too", function()
      load()
      Guide.setEnabled(false)
      fake.flush()
      ns.Adapter.snapshot = function() return took4763() end
      local n = ns.Advisor.computes
      Guide.setEnabled(true)
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      at(fake.waypoints[#fake.waypoints], 1439, 0.40, 0.40)
    end)
  end)

  describe("combat", function()
    it("defers the update to the end of combat, then sets the latest target once", function()
      load()
      fake.combat(true)
      fake.setState(took4763())
      fake.setState(did7003())
      assert.equal(1, #fake.waypoints)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.525, 0.334)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      ns.Advisor.compute()
      assert.equal(2, #fake.waypoints)
    end)

    it("a removal during the fight still wins over the deferred update", function()
      load()
      fake.combat(true)
      fake.setState(took4763())
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal(1, #fake.waypoints)
      assert.is_true(Guide.paused())
    end)
  end)

  describe("on and off", function()
    it("is kept per character, on by default", function()
      load()
      assert.is_true(ns.Settings.get("guide"))
      Guide.setEnabled(false)
      assert.is_false(env.LevelingAdvisorCharDB.settings.guide)
      assert.is_nil(env.LevelingAdvisorDB.settings.guide)
      assert.is_false(ns.Settings.get("guide"))
    end)

    it("turning it back on resumes and sets the current target", function()
      load()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.setEnabled(false)
      fake.setState(took4763())
      Guide.setEnabled(true)
      assert.is_false(Guide.paused())
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.40, 0.40)
    end)

    it("the settings checkbox drives it", function()
      load()
      ns.Settings.set("guide", false)
      assert.is_false(Guide.enabled())
      fake.setState(took4763())
      assert.equal(1, #fake.waypoints)
    end)

    it("label says Guide: On, Guide: Paused or Guide: Off", function()
      load()
      assert.equal("Guide: On", Guide.label())
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.equal("Guide: Paused", Guide.label())
      Guide.setEnabled(false)
      assert.equal("Guide: Off", Guide.label())
    end)

    it("off clears the failed note from the debug line", function()
      load({ state = false })
      env.C_Map.SetUserWaypoint = function(p) fake.waypoints[#fake.waypoints + 1] = p end
      fake.setState(G18)
      assert.matches("the last waypoint did not take", Guide.debugLine(), 1, true)
      Guide.setEnabled(false)
      assert.is_nil(Guide.debugLine():find("did not take", 1, true))
    end)

    it("onChange listeners hear on/off, pause/resume and a new waypoint (protected)", function()
      load()
      local seen = {}
      Guide.onChange(function() error("boom") end)
      Guide.onChange(function(reason) seen[#seen + 1] = reason end)
      fake.setState(took4763())
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.continue()
      Guide.setEnabled(false)
      assert.same({ "target", "paused", "paused", "target", "enabled" }, seen)
      assert.equal(5, #env.errors)
      assert.matches("boom", env.errors[1])
    end)

    it("off and on without a pause tell listeners enabled and target, never paused", function()
      load()
      local seen = {}
      Guide.onChange(function(reason) seen[#seen + 1] = reason end)
      Guide.setEnabled(false)
      Guide.setEnabled(true)
      assert.same({ "enabled", "target", "enabled" }, seen)
    end)
  end)

  describe("off and the waypoint", function()
    local SHARING = "WaypointLocationPinTemplate"
    local function mapLoad(opts)
      opts = opts or {}
      opts.worldMap, opts.waypointPin = true, true
      load(opts)
      env.WorldMapFrame:SetMapID(1439)
      env.WorldMapFrame:Show()
    end
    local function sharingPin()
      for _, pin in ipairs(env.WorldMapFrame.pins) do
        if pin.pinTemplate == SHARING then return pin end
      end
    end

    it("off with its own waypoint: cleared, and nothing of ours is left", function()
      mapLoad()
      assert.is_false(sharingPin():IsShown())
      Guide.setEnabled(false)
      assert.equal(1, fake.cleared)
      assert.is_nil(fake.userWaypoint)
      assert.is_false(ns.MapPins.isOurWaypoint())
      assert.same({}, env.errors)
    end)

    it("off while another waypoint is current: it stays, and shows the game's pin", function()
      mapLoad()
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.setEnabled(false)
      assert.is_nil(fake.cleared)
      assert.equal(0.5, fake.userWaypoint.position.x)
      -- a Show on Map waypoint (ours, its pin hidden) stays too, and gets its pin back
      Guide.setEnabled(true)
      ns.MapPins.setWaypoint({ mapID = 1439, x = 60, y = 60, quests = { { name = "Elsewhere" } } })
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      assert.is_false(sharingPin():IsShown())
      Guide.setEnabled(false)
      assert.is_nil(fake.cleared)
      at(fake.waypoints[#fake.waypoints], 1439, 0.6, 0.6)
      assert.equal(0.6, fake.userWaypoint.position.x)
      assert.is_false(ns.MapPins.isOurWaypoint())
      assert.is_true(sharingPin():IsShown())
      assert.same({}, env.errors)
    end)

    it("off keeps a waypoint the player placed even when the game did not report it", function()
      load()
      fake.setUserWaypoint(1439, 0.5, 0.5) -- no USER_WAYPOINT_UPDATED: the guide still thinks it is its own
      Guide.setEnabled(false)
      assert.is_nil(fake.cleared)
      assert.equal(1439, fake.userWaypoint.uiMapID)
      assert.equal(0.5, fake.userWaypoint.position.x)
      assert.equal(0.5, fake.userWaypoint.position.y)
      assert.same({}, env.errors)
    end)

    it("pause keeps the waypoint as it is", function()
      mapLoad()
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      assert.is_nil(fake.cleared)
      assert.equal(0.5, fake.userWaypoint.position.x)
    end)

    it("without C_Map.ClearUserWaypoint: no error; its waypoint stays and shows the game's pin", function()
      mapLoad()
      env.C_Map.ClearUserWaypoint = nil
      assert.is_false(sharingPin():IsShown())
      Guide.setEnabled(false)
      assert.same({}, env.errors)
      at(fake.waypoints[1], 1439, 0.374, 0.401)
      assert.equal(0.374, fake.userWaypoint.position.x)
      assert.is_false(ns.MapPins.isOurWaypoint())
      assert.is_true(sharingPin():IsShown())
    end)

    it("the slash, the settings checkbox, the minimap menu and the book's toggle all clear it", function()
      load()
      ns.Slash.handle("guide off")
      assert.equal(1, fake.cleared)
      Guide.setEnabled(true)
      ns.Settings.set("guide", false) -- the settings checkbox
      assert.equal(2, fake.cleared)
      Guide.setEnabled(true)
      ns.UI.Menu.openGuide(nil)
      for _, b in ipairs(fake.menu.buttons) do
        if b.label == "Guide: On" then b.fn() end
      end
      assert.equal(3, fake.cleared)
      Guide.setEnabled(true)
      ns.UI.open()
      fake.click(fake.find(function(w) return w.kind == "Button" and w.text == "Guide: On" end), "LeftButton")
      assert.is_false(Guide.enabled())
      assert.equal(4, fake.cleared)
      assert.is_nil(fake.userWaypoint)
      assert.same({}, env.errors)
    end)
  end)

  describe("results while the book is closed", function()
    local function questLog(inLog, complete)
      env.C_QuestLog = {
        GetLogIndexForQuestID = function(id) return inLog[id] end,
        IsComplete = function(id) return complete[id] or false end,
        IsQuestFlaggedCompleted = function() return false end,
      }
    end

    it("asks for one when the target's quest is picked up, and sets the next step", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, {})
      ns.Adapter.snapshot = function() return took4763() end
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(2, #fake.waypoints)
      at(fake.waypoints[2], 1439, 0.40, 0.40)
    end)

    it("asks for one when the target's objectives are complete", function()
      load()
      fake.setState(did7003())
      assert.equal("objective", Guide.target().kind)
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, { [4763] = true })
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
    end)

    it("asks for nothing while the target is not done, paused or off", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({}, {})
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.equal(n, ns.Advisor.computes)
      questLog({ [4763] = 5 }, {})
      Guide.setEnabled(false)
      fake.flush()
      n = ns.Advisor.computes
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.equal(n, ns.Advisor.computes)
    end)

    it("asks at most twice for the same target", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, {}) -- the result never agrees: no loop
      for _ = 1, 5 do
        ns.Events.dispatch("QUEST_LOG_UPDATE")
        fake.flush()
      end
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("a burst of quest log updates in one debounce window uses up one ask, not both", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, {}) -- the result never agrees
      for _ = 1, 3 do ns.Events.dispatch("QUEST_LOG_UPDATE") end
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      for _ = 1, 3 do ns.Events.dispatch("QUEST_LOG_UPDATE") end
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
      ns.Events.dispatch("QUEST_LOG_UPDATE") -- the cap still holds
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("asks made in combat join the one compute after the fight: they use up one ask", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, {}) -- the result never agrees
      fake.combat(true)
      for _ = 1, 3 do ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush() end
      assert.equal(n, ns.Advisor.computes) -- nothing computes in combat
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush() -- the second ask is still there
      assert.equal(n + 2, ns.Advisor.computes)
      ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush() -- and then the cap holds
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("a new target gets its own two asks after the old one used up its asks", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, {}) -- the result never agrees
      for _ = 1, 3 do ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush() end
      assert.equal(n + 2, ns.Advisor.computes)
      fake.setState(took4763()) -- the target is now 7003's pickup
      assert.equal(7003, Guide.target().questID)
      n = ns.Advisor.computes
      questLog({ [4763] = 5, [7003] = 6 }, {})
      ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
    end)

    it("asks nothing while the target's objectives are not complete", function()
      load()
      fake.setState(did7003())
      assert.equal("objective", Guide.target().kind)
      fake.flush()
      local n = ns.Advisor.computes
      questLog({ [4763] = 5 }, { [4763] = false }) -- in the log, objectives not done
      ns.Events.dispatch("QUEST_LOG_UPDATE"); fake.flush()
      assert.equal(n, ns.Advisor.computes)
    end)

    it("asks for one at login while on, none while off", function()
      local function askedAtLogin(chardb)
        load({ state = false, chardb = chardb })
        local n = ns.Advisor.computes or 0
        ns.Adapter.snapshot = function() return ui.with("S18", {}) end
        fake.flush()
        return (ns.Advisor.computes or 0) - n
      end
      assert.equal(1, askedAtLogin(nil))
      assert.equal(0, askedAtLogin({ settings = { guide = false } }))
    end)

    it("asks for one on a level up", function()
      load()
      fake.flush()
      local n = ns.Advisor.computes
      ns.Events.dispatch("PLAYER_LEVEL_UP", 19)
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
    end)
  end)

  -- 0.6.1 Task 13 (owner bug): an objective is done once that objective is finished.
  describe("per objective", function()
    -- 9201 "Two Places", in the log: objective 1 at 35, 43 (197 yd from the player at 38, 41,
    -- clear of every other stop), objective 2 at 33, 47; its turn-in far off at 80, 80.
    -- 9202 "Three Dens": one objective at three points, 35, 43 and 33, 47 and 31, 40.
    local function rec(name, points, objectives)
      return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 80.0, 80.0 },
        { 1, 3002, 1439, 80.0, 80.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
        nil, nil, nil, objectives }
    end
    local function patch(data)
      data.quests[9201] = rec("Two Places", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 2 } },
        { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
      data.quests[9202] = rec("Three Dens", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 1 }, { 1439, 31.0, 40.0, 1 } },
        { { 1, 603, "Den Wolf", 10 } })
    end
    local FIRST = { [1] = { have = 8, need = 8, finished = true }, [2] = { have = 0, need = 6, finished = false } }
    -- 9206 "Same Spot": two objectives at one point, 35, 43 (52 shipped quests are like it)
    local function patchSame(data)
      patch(data)
      data.quests[9206] = rec("Same Spot", { { 1439, 35.0, 43.0, 1 }, { 1439, 35.0, 43.0, 2 } },
        { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
    end

    -- Review I1: the target's key holds the objective index, and the waypoint's task lists
    -- every open action of the step, so the box shows what is left there.
    it("two objectives at one point: after objective 1 the task is objective 2's and the box stays", function()
      load({ patch = patchSame, state = ui.g18({ [9206] = { complete = false } }) })
      assert.same({ { 9206, "objective", 1 }, { 9206, "objective", 2 } }, ns.MapPins.task().actions)
      assert.equal(1, ns.MapPins.task().objectiveIndex)
      fake.setLog(9206, { complete = false, objectives = {
        { text = "Thistle Boar slain: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
        { text = "Grell slain: 0/6", type = "monster", finished = false, numFulfilled = 0, numRequired = 6 } } })
      fake.setState(ui.g18({ [9206] = { complete = false, objectives = FIRST } }))
      local t = Guide.target()
      assert.same({ 9206, "objective", 2, 35, 43 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })
      assert.same({ { 9206, "objective", 2 } }, ns.MapPins.task().actions)
      assert.equal(2, ns.MapPins.task().objectiveIndex)
      ns.UI.Section.refresh()
      fake.flush()
      assert.is_true(ns.UI.Section.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("an objective target: the box lists the quest's objectives with the live counts, the target's first", function()
      load({ patch = patch, state = ui.g18({ [9201] = { complete = false } }) })
      fake.setLog(9201, { complete = false, objectives = {
        { text = "Thistle Boar slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 },
        { text = "Grell slain: 0/6", type = "monster", finished = false, numFulfilled = 0, numRequired = 6 } } })
      assert.same({ actions = { { 9201, "objective", 1 } }, objectiveIndex = 1 }, ns.MapPins.task())
      assert.same({ title = "Two Places", lines = {
        { text = "Kill Thistle Boar", progress = "3/8", mark = "Thistle Boar", markID = 601, done = false,
          questID = 9201, objectiveIndex = 1 },
        { text = "Kill Grell", progress = "0/6", mark = "Grell", markID = 602, done = false,
          questID = 9201, objectiveIndex = 2 } } }, ui.boxModel(ns))
      -- objective 1 finished: the guide moves to objective 2, and the box shows what is left
      fake.setLog(9201, { complete = false, objectives = {
        { text = "Thistle Boar slain: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
        { text = "Grell slain: 0/6", type = "monster", finished = false, numFulfilled = 0, numRequired = 6 } } })
      fake.setState(ui.g18({ [9201] = { complete = false, objectives = FIRST } }))
      assert.same({ actions = { { 9201, "objective", 2 } }, objectiveIndex = 2 }, ns.MapPins.task())
      assert.same({ title = "Two Places", lines = {
        { text = "Kill Grell", progress = "0/6", mark = "Grell", markID = 602, done = false,
          questID = 9201, objectiveIndex = 2 } } }, ui.boxModel(ns))
    end)

    it("finishing objective 1 moves the guide to objective 2's place, the quest still open", function()
      load({ patch = patch, state = ui.g18({ [9201] = { complete = false } }) })
      local t = Guide.target()
      assert.same({ 9201, "objective", 1, 35, 43 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })
      assert.same({ { 9201, "objective", 1 } }, ns.MapPins.task().actions)
      fake.setState(ui.g18({ [9201] = { complete = false, objectives = FIRST } }))
      t = Guide.target()
      assert.same({ 9201, "objective", 2, 33, 47 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })
      at(fake.waypoints[#fake.waypoints], 1439, 0.33, 0.47)
      assert.equal(2, ns.MapPins.task().objectiveIndex)
    end)

    it("one objective at three points: finishing it skips the other two", function()
      load({ patch = patch, state = ui.g18({ [9202] = { complete = false } }) })
      local t = Guide.target()
      assert.same({ 9202, "objective", 1 }, { t.questID, t.kind, t.objectiveIndex })
      fake.setState(ui.g18({ [9202] = { complete = false, objectives = { [1] = { have = 10, need = 10, finished = true } } } }))
      t = Guide.target()
      assert.is_false(t.questID == 9202 and t.kind == "objective")
      local r = ns.UI.Model.route(ns.Advisor.plan(1439), ns.Advisor.last.state, ns.Advisor.db)
      for _, step in ipairs(r.steps) do
        for _, a in ipairs(step.actions) do
          if a[1] == 9202 and a[2] == "objective" then assert.is_true(step.done) end
        end
      end
    end)

    it("asks for a result when the live log finishes the target's objective", function()
      -- at objective 1's place: it is step 1 for time too (a fresh plan's step 1 is the
      -- optimizer's, 0.9.0 Task 2f), so the guide's target once the optimizer's order is in
      local s = ui.g18({ [9201] = { complete = false } })
      s.x, s.y = 35.0, 43.0
      load({ patch = patch, state = s })
      fake.flush()
      assert.same({ 9201, "objective", 1 }, { Guide.target().questID, Guide.target().kind, Guide.target().objectiveIndex })
      local n = ns.Advisor.computes
      fake.setLog(9201, { complete = false, objectives = {
        { text = "Thistle Boar slain: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
        { text = "Grell slain: 0/6", type = "monster", finished = false, numFulfilled = 0, numRequired = 6 } } })
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
    end)
  end)

  -- 0.6.1 Task 13 (owner bug): the guide follows progress, not only its own target. While on
  -- and not paused it asks for a result on an objective count change (QUEST_LOG_UPDATE against
  -- a light snapshot of the log), QUEST_ACCEPTED, QUEST_TURNED_IN, QUEST_REMOVED and
  -- ZONE_CHANGED_NEW_AREA, at most once per PROGRESS_ASK_S; that result re-plans the top zone
  -- from where the player stands.
  describe("reactive", function()
    -- A live quest log for the light snapshot: entries { [questID] = { complete, counts } }.
    local function liveLog(entries)
      local ids = {}
      for id in pairs(entries) do ids[#ids + 1] = id end
      table.sort(ids)
      env.C_QuestLog = {
        GetNumQuestLogEntries = function() return #ids end,
        GetInfo = function(i) return ids[i] and { questID = ids[i] } or nil end,
        GetLogIndexForQuestID = function(id) return entries[id] and 1 or nil end,
        IsComplete = function(id) return entries[id] ~= nil and entries[id].complete == true end,
        IsQuestFlaggedCompleted = function() return false end,
        GetQuestObjectives = function(id)
          local e = entries[id]
          if not e then return nil end
          local out = {}
          for i, n in ipairs(e.counts or {}) do
            out[i] = { text = "Thing " .. i .. ": " .. n .. "/10", type = "monster", numFulfilled = n, numRequired = 10,
              finished = n >= 10 }
          end
          return out
        end,
      }
    end
    local function log966(kills) return { [966] = { complete = false, counts = { kills } } } end
    -- The player walked to 966's objectives (56, 26) and killed one there.
    local function walked()
      local s = ui.g18()
      s.x, s.y = 56.0, 26.0
      return s
    end
    local function update() ns.Events.dispatch("QUEST_LOG_UPDATE") end

    -- 0.9.0 Task 2c: progress marks the plan in place, and the plan is made again only off its
    -- route (spec/addon/follow_plan_spec.lua has every trigger): here on the second result there.
    it("progress far off the route: the plan's step stays the target; on the next result the plan is made from there", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update() -- the first snapshot of the log
      fake.flush()
      assert.same({ 4763, "pickup" }, { Guide.target().questID, Guide.target().kind })
      local n = ns.Advisor.computes
      local routes = ui.spy(ns.Engine, "route")
      liveLog(log966(1))
      ns.Adapter.snapshot = function() return walked() end
      update()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(0, routes.n)
      assert.same({ 4763, "pickup" }, { Guide.target().questID, Guide.target().kind })
      fake.advance(3)
      liveLog(log966(2))
      update()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
      assert.equal(1, routes.n)
      -- made again from here, keeping nothing (the player left the route, 0.9.0 Task 2f): it starts
      -- with the ready step beside the player, 966's objective (30 yd); The Lost Mine first would
      -- save only 5 s, under Tuning.ROUTE_FIRST_GAIN_S
      local t = Guide.target()
      assert.same({ 966, "objective" }, { t.questID, t.kind })
      at(fake.waypoints[#fake.waypoints], 1439, t.x / 100, t.y / 100)
      -- the book shows the same plan: built from here, its step 1 is the guide's
      local r = ns.UI.Model.route(ns.Advisor.plan(1439), ns.Advisor.last.state, ns.Advisor.db)
      assert.equal(1, r.current)
      assert.matches("^Your route · step 1 of %d+$", r.progress)
      assert.same({ 966, "objective" }, { r.steps[1].actions[1][1], r.steps[1].actions[1][2] })
    end)

    -- 0.6.1 final review: the log is read once per burst of updates (a quarter second after the
    -- first), and a progress ask takes that read as its baseline: no second walk of the log.
    it("a burst of updates reads the log once; a progress ask does not read it again", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local reads = ui.spy(env.C_QuestLog, "GetNumQuestLogEntries")
      for _ = 1, 5 do update() end
      assert.equal(0, reads.n) -- read a moment later, once
      fake.flush()
      assert.equal(1, reads.n)
      fake.advance(3)
      liveLog(log966(1)) -- progress
      reads = ui.spy(env.C_QuestLog, "GetNumQuestLogEntries")
      local progressed, readsAtAsk = ns.Advisor.progressed, nil
      ns.Advisor.progressed = function(...)
        readsAtAsk = reads.n
        return progressed(...)
      end
      local n = ns.Advisor.computes
      update()
      fake.flush()
      assert.equal(1, readsAtAsk)
      assert.equal(n + 1, ns.Advisor.computes)
    end)

    it("an event's argument is no read of the log", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      fake.combat(true) -- no result comes to take a new baseline
      ns.Events.dispatch("QUEST_ACCEPTED", 7003) -- asks; the log as it reads it now is the baseline
      local asks = ui.spy(ns.Advisor, "progressed")
      fake.advance(3)
      update() -- the log has not moved since: no progress
      fake.flush()
      assert.equal(0, asks.n)
    end)

    it("without C_Timer each update reads the log at once", function()
      load({ without = { "C_Timer" } })
      fake.useClock()
      liveLog(log966(0))
      update()
      liveLog(log966(1)) -- progress
      local reads = ui.spy(env.C_QuestLog, "GetNumQuestLogEntries")
      local asks = ui.spy(ns.Advisor, "progressed")
      update()
      assert.equal(1, reads.n)
      assert.equal(1, asks.n)
    end)

    it("several updates within 2 s give one ask; the progress in between asks once the window ends", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      local routes = ui.spy(ns.Engine, "route")
      for i = 1, 3 do
        liveLog(log966(i))
        update()
        fake.flush()
        fake.advance(0.5)
      end
      assert.equal(n + 1, ns.Advisor.computes) -- t = 0, 0.5, 1: one ask
      assert.equal(0, routes.n) -- progress marks the plan in place: no re-plan (0.9.0 Task 2c)
      fake.advance(0.6) -- t = 2.1: the progress seen at 0.5 and 1 asks now
      update()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
      assert.equal(0, routes.n)
      update() -- nothing new: no ask
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("the window's timer asks for the progress seen inside it", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      liveLog(log966(1)); update(); fake.flush() -- t = 0: asks
      fake.advance(0.5)
      liveLog(log966(2)); update() -- t = 0.5: waits for the end of the window (a timer)
      fake.advance(1.5)
      fake.flush() -- t = 2: the timer fires
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA" }) do
      it(event .. " asks for a result; one result off the route keeps the plan and its step", function()
        load()
        fake.useClock()
        fake.flush()
        local n = ns.Advisor.computes
        local routes = ui.spy(ns.Engine, "route")
        ns.Adapter.snapshot = function() return walked() end
        ns.Events.dispatch(event, 966)
        fake.flush()
        assert.equal(n + 1, ns.Advisor.computes)
        assert.equal(0, routes.n)
        assert.equal(4763, Guide.target().questID)
      end)
    end

    it("a result not driven by progress keeps the frozen plan", function()
      load()
      fake.flush()
      local plan = ns.Advisor.plan(1439)
      ns.Adapter.snapshot = function() return walked() end
      ns.Events.dispatch("PLAYER_LEVEL_UP", 18)
      fake.flush()
      assert.equal(plan, ns.Advisor.plan(1439))
      assert.same({ 4763, "pickup" }, { Guide.target().questID, Guide.target().kind })
    end)

    it("asks nothing for progress while paused or off", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      liveLog(log966(1)); update()
      ns.Events.dispatch("QUEST_ACCEPTED", 7003)
      fake.flush()
      assert.equal(n, ns.Advisor.computes)
      Guide.setEnabled(false)
      fake.flush()
      n = ns.Advisor.computes
      fake.advance(5)
      liveLog(log966(2)); update()
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes) -- only the advisor's own zone request
    end)

    -- 0.6.1 parked N1: a result that is not progress-driven, landing while the read of a burst of
    -- updates waits (LOG_READ_S), keeps the baseline that read compares against.
    it("a result landing during the log read's delay still yields the progress ask", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      fake.advance(3)
      liveLog(log966(1)) -- progress
      update() -- read a moment later
      local asks = ui.spy(ns.Advisor, "progressed")
      ns.Advisor.compute() -- a result not driven by progress lands meanwhile
      assert.equal(0, asks.n)
      fake.flush()
      assert.equal(1, asks.n)
      -- a progress-driven result takes the log it saw as the baseline: no second ask
      fake.advance(3)
      update()
      fake.flush()
      assert.equal(1, asks.n)
      assert.same({}, env.errors)
    end)

    -- 0.7.0 Task 5: the Turn-in journey moves the waypoint itself; the route's re-plans wait.
    it("asks nothing for progress while a Turn-in journey runs; its end asks for one", function()
      load({ state = ui.g18({ [966] = { complete = true } }) })
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      local asks = ui.spy(ns.Advisor, "progressed")
      fake.advance(3)
      liveLog(log966(1)); update()
      ns.Events.dispatch("QUEST_ACCEPTED", 7003)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      fake.flush()
      assert.equal(0, asks.n)
      ns.UI.Journey.stop("user")
      assert.equal(1, asks.n)
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (review M-1): the guide follows nothing of the route during a journey, so the
    -- book opened then asks for a fresh result for "Your route".
    it("opening the book while a Turn-in journey runs counts as progress", function()
      load({ state = ui.g18({ [966] = { complete = true } }) })
      fake.useClock()
      fake.flush()
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      fake.advance(3)
      local asks = ui.spy(ns.Advisor, "progressed")
      ns.UI.open()
      fake.flush()
      assert.equal(1, asks.n)
      -- the journey's step stays the target
      assert.same({ 966, "turnin" }, { Guide.target().questID, Guide.target().kind })
      assert.same({}, env.errors)
    end)

    it("the per-target cap still stops a done-check loop", function()
      load()
      fake.useClock()
      fake.flush()
      local n = ns.Advisor.computes
      -- 4763 is in the live log (its pickup looks done) but the result never agrees
      liveLog({ [966] = { complete = false, counts = { 0 } }, [4763] = { complete = false } })
      for _ = 1, 5 do
        update()
        fake.flush()
        fake.advance(3)
      end
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("in combat the ask waits for the end of the fight", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      fake.combat(true)
      liveLog(log966(1))
      ns.Adapter.snapshot = function() return took4763() end
      update()
      fake.flush()
      assert.equal(n, ns.Advisor.computes)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(7003, Guide.target().questID)
    end)

    -- Minor 4: an accept is one ask and one re-plan, not a second one from the log update
    -- that follows it inside the window. Since 0.9.0 Task 2c an accept re-plans only for a quest
    -- the plan did not have that the route takes: Bathran's Hair (1010), given in Ashenvale, has
    -- its objective in Darkshore here.
    it("an accept and the log update after it are one ask and one re-plan", function()
      load({ patch = function(data) data.quests[1010][13] = { { 1439, 45.0, 30.0 } } end })
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return ui.g18({ [1010] = { complete = false } }) end
      liveLog({ [966] = { complete = false, counts = { 0 } }, [1010] = { complete = false } })
      ns.Events.dispatch("QUEST_ACCEPTED", 1010)
      update()
      fake.flush()
      fake.advance(2.5)
      fake.flush()
      update()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(1, routes.n)
    end)

    it("a change the result had already seen asks nothing more; one after the result asks once", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      local n = ns.Advisor.computes
      -- the log shows the accepted quest only on the update after the event (late)
      ns.Adapter.snapshot = function() return ui.g18({ [7003] = { complete = false } }) end
      ns.Events.dispatch("QUEST_ACCEPTED", 7003)
      liveLog({ [966] = { complete = false, counts = { 0 } }, [7003] = { complete = false } })
      update()
      fake.flush() -- the result sees 7003
      fake.advance(2.5)
      fake.flush()
      update()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      -- a change after that result (966's count) asks again
      fake.advance(0.5)
      liveLog({ [966] = { complete = false, counts = { 1 } }, [7003] = { complete = false } })
      update()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    -- Minor 5: the window's timer may fire a little early; far too early, it waits again.
    local function holdTimers()
      local held, after = {}, env.C_Timer.After
      env.C_Timer.After = function(d, fn)
        if d >= 0.5 then held[#held + 1] = { d, fn } else after(d, fn) end
      end
      return held
    end

    it("a timer firing a little early still asks", function()
      load()
      fake.useClock()
      liveLog(log966(0)); update(); fake.flush()
      local held = holdTimers()
      local n = ns.Advisor.computes
      liveLog(log966(1)); update(); fake.flush() -- t = 0: asks
      fake.advance(0.5)
      liveLog(log966(2)); update(); fake.flush() -- t = 0.5: a timer for the window's end
      assert.equal(1, #held)
      assert.near(1.5, held[1][1], 1e-9)
      fake.advance(1.47) -- 30 ms early
      held[1][2]()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("a timer firing far too early waits again for the window's end", function()
      load()
      fake.useClock()
      liveLog(log966(0)); update(); fake.flush()
      local held = holdTimers()
      local n = ns.Advisor.computes
      liveLog(log966(1)); update(); fake.flush()
      fake.advance(0.5)
      liveLog(log966(2)); update(); fake.flush()
      fake.advance(0.5) -- t = 1: a second early
      held[1][2]()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(2, #held)
      assert.near(1.0, held[2][1], 1e-9)
      fake.advance(1.0)
      held[2][2]()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    -- Minor 6: the log listing its quests in another order is no progress.
    it("a reordered log asks nothing", function()
      load()
      fake.useClock()
      liveLog({ [966] = { complete = false, counts = { 0 } }, [7003] = { complete = false } })
      update()
      fake.flush()
      local n = ns.Advisor.computes
      local info = env.C_QuestLog.GetInfo
      env.C_QuestLog.GetInfo = function(i) return info(3 - i) end
      fake.advance(3)
      update()
      fake.flush()
      assert.equal(n, ns.Advisor.computes)
    end)

    -- Minor 8: progress near another stop does not move the guide off the plan's step (since 0.9.0
    -- Task 2c progress never re-plans; Task 2f dropped the 25% switch gain of a re-plan).
    it("progress elsewhere does not pull the guide off its objective for a slightly better stop", function()
      local function rec(name, points, objectives)
        return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 80.0, 80.0 },
          { 1, 3002, 1439, 80.0, 80.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
          nil, nil, nil, objectives }
      end
      load({ patch = function(data)
        data.quests[9201] = rec("Two Places", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 2 } },
          { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
      end, state = ui.g18({ [9201] = { complete = false } }) })
      fake.useClock()
      liveLog({ [966] = { complete = false, counts = { 0 } }, [9201] = { complete = false, counts = { 0, 0 } } })
      update()
      fake.flush()
      -- the plan's step 1 (the optimizer's for time, 0.9.0 Task 2f: Sentinel Shaya's 4763)
      local first = { Guide.target().questID, Guide.target().kind }
      assert.same({ 4763, "pickup" }, first)
      -- the player moved to 33.8, 45.2: 9201's objective 2 is 86 yd away, step 1 297 yd
      ns.Adapter.snapshot = function()
        local s = ui.g18({ [9201] = { complete = false } })
        s.x, s.y = 33.8, 45.2
        return s
      end
      liveLog({ [966] = { complete = false, counts = { 1 } }, [9201] = { complete = false, counts = { 0, 0 } } })
      update()
      fake.flush()
      assert.same(first, { Guide.target().questID, Guide.target().kind })
    end)

    -- 0.9.0 Task 2c: Resume goes on with the plan's current step; one result off its route is no
    -- re-plan.
    it("Resume goes on with the plan's current step", function()
      load()
      fake.flush()
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_true(Guide.paused())
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return walked() end
      Guide.continue()
      fake.flush()
      assert.equal(0, routes.n)
      assert.equal(4763, Guide.target().questID)
    end)

    it("without GetQuestObjectives the snapshot still sees quests come and go", function()
      load()
      fake.useClock()
      liveLog(log966(0))
      env.C_QuestLog.GetQuestObjectives = nil
      update()
      fake.flush()
      local n = ns.Advisor.computes
      liveLog({ [966] = { complete = true } })
      env.C_QuestLog.GetQuestObjectives = nil
      update()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      assert.same({}, env.errors)
    end)
  end)

  describe("without client APIs", function()
    it("no C_Map: no error and no chat line", function()
      load({ without = { "C_Map" } })
      assert.equal(1439, Guide.target().mapID)
      fake.setState(took4763())
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.continue()
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      ns.Slash.handle("guide")
      ns.Slash.handle("debug")
      assert.same({}, env.errors)
      assert.is_false(said(out, "Waypoints are not available"))
      assert.is_false(Guide.paused())
    end)

    it("no C_SuperTrack, UiMapPoint or C_QuestLog: no error", function()
      load({ without = { "C_SuperTrack", "UiMapPoint", "C_QuestLog" } })
      fake.setState(took4763())
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      Guide.continue()
      assert.same({}, env.errors)
    end)

    it("a waypoint the client silently ignores is a failed set: no pause later, it tries again", function()
      load({ state = false })
      local real = env.C_Map.SetUserWaypoint
      env.C_Map.SetUserWaypoint = function(p) fake.waypoints[#fake.waypoints + 1] = p end
      fake.setState(G18)
      assert.equal(1, #fake.waypoints)
      assert.is_nil(fake.userWaypoint)
      assert.is_nil((env.LevelingAdvisorCharDB.guideState or {}).spot)
      assert.matches("the last waypoint did not take", Guide.debugLine(), 1, true)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
      env.C_Map.SetUserWaypoint = real
      ns.Advisor.compute()
      assert.equal(2, #fake.waypoints)
      assert.is_true(ns.MapPins.isWaypointAt({ mapID = 1439, x = 37.4, y = 40.1 }))
      assert.is_nil(Guide.debugLine():find("did not take", 1, true))
      assert.same({}, env.errors)
    end)

    it("a client that cannot read the user waypoint never pauses it", function()
      load()
      env.C_Map.GetUserWaypoint = nil
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_false(Guide.paused())
      fake.setState(took4763())
      assert.equal(2, #fake.waypoints)
    end)
  end)
end)

describe("MapPins waypoint helpers", function()
  local ENTRY = { mapID = 1439, x = 37.4, y = 40.1, quests = { { id = 4763, name = "The Blackwood Corrupted" } } }

  it("setWaypoint with quiet prints nothing", function()
    local ns, _, fake, out = ui.load({ state = G18, chardb = { settings = { guide = false } } })
    local n = #out
    assert.is_true(ns.MapPins.setWaypoint(ENTRY, { quiet = true }))
    assert.equal(n, #out)
    assert.equal(1, #fake.waypoints)
    assert.is_true(ns.MapPins.setWaypoint(ENTRY))
    assert.matches("Waypoint set: The Blackwood Corrupted", out[#out])
  end)

  it("hasUserWaypoint: true, false, or nil when the client cannot tell", function()
    local ns, env, fake = ui.load({ state = G18, chardb = { settings = { guide = false } } })
    assert.is_false(ns.MapPins.hasUserWaypoint())
    fake.setUserWaypoint(1439, 0.5, 0.5)
    assert.is_true(ns.MapPins.hasUserWaypoint())
    env.C_Map.GetUserWaypoint = nil
    assert.is_nil(ns.MapPins.hasUserWaypoint())
  end)

  it("releaseOurs: the waypoint is no longer ours; no error without a world map", function()
    local ns, env = ui.load({ state = G18, chardb = { settings = { guide = false } } })
    ns.MapPins.setWaypoint(ENTRY, { quiet = true })
    assert.is_true(ns.MapPins.isOurWaypoint())
    ns.MapPins.releaseOurs()
    assert.is_false(ns.MapPins.isOurWaypoint())
    assert.is_true(ns.MapPins.hasUserWaypoint())
    assert.same({}, env.errors)
  end)

  it("isWaypointAt: the same map and within 0.002", function()
    local ns, _, fake = ui.load({ state = G18, chardb = { settings = { guide = false } } })
    local spot = { mapID = 1439, x = 37.4, y = 40.1 }
    assert.is_false(ns.MapPins.isWaypointAt(spot))
    fake.setUserWaypoint(1439, 0.3755, 0.4025)
    assert.is_true(ns.MapPins.isWaypointAt(spot))
    fake.setUserWaypoint(1440, 0.374, 0.401)
    assert.is_false(ns.MapPins.isWaypointAt(spot))
    assert.is_false(ns.MapPins.isWaypointAt(nil))
  end)
end)

describe("/advisor guide", function()
  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or G18
    local ns, env, fake, out = ui.load(opts)
    return ns, env, fake, out
  end

  it("off and on", function()
    local ns, env, fake, out = load()
    ns.Slash.handle("guide off")
    assert.is_false(ns.UI.Guide.enabled())
    assert.equal("|cffffd100Leveling Advisor:|r Guide off.", out[#out])
    assert.is_nil(fake.userWaypoint)
    fake.setState(took4763())
    ns.Slash.handle("guide on")
    assert.is_true(ns.UI.Guide.enabled())
    assert.equal("|cffffd100Leveling Advisor:|r Guide on: a waypoint marks your next step.", out[#out])
    at(fake.waypoints[#fake.waypoints], 1439, 0.40, 0.40)
    assert.same({}, env.errors)
  end)

  it("continue", function()
    local ns, _, fake, out = load()
    fake.setUserWaypoint(nil)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    ns.Slash.handle("guide continue")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: waypoint set to The Blackwood Corrupted.", out[#out])
    fake.combat(true)
    ns.Slash.handle("guide continue")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: the waypoint is set after the fight.", out[#out])
    fake.combat(false)
    ns.Slash.handle("guide off")
    ns.Slash.handle("guide continue")
    assert.equal("|cffffd100Leveling Advisor:|r The guide is off. Type /advisor guide on to turn it on.", out[#out])
  end)

  it("resume is the same as continue", function()
    local ns, _, fake, out = load()
    fake.setUserWaypoint(nil)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    ns.Slash.handle("guide resume")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: waypoint set to The Blackwood Corrupted.", out[#out])
    fake.setUserWaypoint(nil)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    ns.Slash.handle("guide continue")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: waypoint set to The Blackwood Corrupted.", out[#out])
  end)

  it("continue without a next step", function()
    local ns, _, _, out = load({ state = "H20" })
    ns.Slash.handle("guide continue")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: no next step right now.", out[#out])
  end)

  it("status, and usage for anything else", function()
    local ns, _, fake, out = load()
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: on — next: The Blackwood Corrupted (pick up),"
      .. " Darkshore (37.4, 40.1).", out[#out])
    fake.setUserWaypoint(1439, 0.5, 0.5)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: paused — another waypoint was set."
      .. " Type /advisor guide resume to continue.", out[#out])
    ns.Slash.handle("guide continue")
    fake.setUserWaypoint(nil)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: paused — you removed its waypoint."
      .. " Type /advisor guide resume to continue.", out[#out])
    ns.Slash.handle("guide off")
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: off. Type /advisor guide on to turn it on.", out[#out])
    ns.Slash.handle("guide sideways")
    assert.equal("|cffffd100Leveling Advisor:|r Usage: /advisor guide on|off|resume", out[#out])
  end)

  it("without UI/Guide.lua (an update applied with /reload only) it says so and nothing errors", function()
    local all, keep = ui.FILES, {}
    for _, f in ipairs(all) do
      if f ~= "UI/Guide.lua" then keep[#keep + 1] = f end
    end
    assert.equal(#all - 1, #keep) -- the TOC lists it
    ui.FILES = keep
    local ok, ns, env, _, out = pcall(load)
    ui.FILES = all
    assert.is_true(ok, tostring(ns))
    ns.Slash.handle("guide resume")
    assert.equal("|cffffd100Leveling Advisor:|r The guide is not available.", out[#out])
    ns.Slash.handle("debug")
    assert.same({}, env.errors)
  end)

  it("help lists it and debug shows its state and target", function()
    local ns, env, _, out = load()
    ns.Slash.handle("help")
    assert.is_true(said(out, "/advisor guide [on|off|resume] — a waypoint to your next step"))
    ns.Slash.handle("debug")
    assert.is_true(said(out, "guide: on, not paused, target 4763 pickup 1439 37.4,40.1, waypoint guide"))
    assert.same({}, env.errors)
  end)
end)

describe("Guide and a super-tracked quest", function()
  local ns, env, fake, out, Guide
  local LINE = "|cffffd100Leveling Advisor:|r guide paused — click Resume leveling guide to continue."

  local function count()
    local n = 0
    for _, l in ipairs(out) do if l == LINE then n = n + 1 end end
    return n
  end

  -- the client fires SUPER_TRACKING_CHANGED from inside its own calls (the fake's call
  -- already stops tracking a quest when it tracks the waypoint)
  local function wire()
    local st = env.C_SuperTrack
    local setWp, setQuest = st.SetSuperTrackedUserWaypoint, st.SetSuperTrackedQuestID
    st.SetSuperTrackedUserWaypoint = function(v)
      setWp(v)
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    end
    st.SetSuperTrackedQuestID = function(id)
      setQuest(id)
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    end
  end

  local now = 100
  local function load(opts)
    opts = opts or {}
    opts.state = G18
    opts.globals = opts.globals or { GetTime = function() return now end }
    ns, env, fake, out = ui.load(opts)
    Guide = ns.UI.Guide
    wire()
  end

  it("pauses when the player tracks a quest, and says so once", function()
    load()
    assert.is_false(Guide.paused())
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    assert.is_true(Guide.paused())
    assert.equal(1, count())
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    assert.equal(1, count())
    assert.same({}, env.errors)
  end)

  it("says why in /advisor debug", function()
    load()
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    assert.is_truthy(Guide.debugLine():find("you are tracking a quest", 1, true))
  end)

  it("says why in /advisor guide", function()
    load()
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: paused — you are tracking a quest."
      .. " Type /advisor guide resume to continue.", out[#out])
  end)

  it("its own waypoint does not pause it", function()
    load()
    fake.setState(took4763())
    assert.is_false(Guide.paused())
    assert.is_true(fake.superTracked)
    assert.equal(0, count())
  end)

  it("the quest id 0 (the waypoint is tracked) does not pause it", function()
    load()
    fake.superTrackedQuest = 0
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    assert.is_false(Guide.paused())
  end)

  it("Resume sets and super-tracks the waypoint again", function()
    load()
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    fake.superTracked = false
    assert.equal("set", Guide.continue())
    assert.is_false(Guide.paused())
    assert.is_true(fake.superTracked)
    at(fake.waypoints[#fake.waypoints], 1439, 0.374, 0.401)
  end)

  it("a tracked quest does not pause a guide that is off", function()
    load()
    Guide.setEnabled(false)
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    assert.is_false(Guide.paused())
    assert.equal(0, count())
  end)

  it("without C_SuperTrack nothing errors", function()
    load()
    env.C_SuperTrack = nil
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    assert.is_false(Guide.paused())
    env.C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    assert.is_false(Guide.paused())
    assert.same({}, env.errors)
  end)

  -- The game super-tracks a quest by itself right after the player
  -- accepts, turns in or abandons one, and after a loading screen. Those are not
  -- the player's choice; their own tracking outside the windows still pauses.
  for event, window in pairs({ QUEST_ACCEPTED = 2, QUEST_TURNED_IN = 2, QUEST_REMOVED = 2,
      PLAYER_ENTERING_WORLD = 5 }) do
    it("ignores the auto-tracking within " .. window .. " s after " .. event .. ", not later", function()
      now = 100
      load()
      ns.Events.dispatch(event, 4763)
      now = 100 + window - 0.1
      env.C_SuperTrack.SetSuperTrackedQuestID(4763)
      assert.is_false(Guide.paused())
      assert.equal(0, count())
      now = 100 + window + 0.1
      env.C_SuperTrack.SetSuperTrackedQuestID(1081)
      assert.is_true(Guide.paused())
      assert.equal(1, count())
      assert.same({}, env.errors)
    end)
  end

  it("a quest event does not shorten a loading screen's window", function()
    now = 100
    load()
    ns.Events.dispatch("PLAYER_ENTERING_WORLD")
    now = 101
    ns.Events.dispatch("QUEST_ACCEPTED", 4763)
    now = 104
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    assert.is_false(Guide.paused())
  end)

  it("without GetTime there is no window: tracking pauses it, and nothing errors", function()
    load({ globals = {} })
    ns.Events.dispatch("QUEST_ACCEPTED", 4763)
    env.C_SuperTrack.SetSuperTrackedQuestID(4763)
    assert.is_true(Guide.paused())
    assert.same({}, env.errors)
  end)
end)

-- On the client, C_Map.SetUserWaypoint and ClearUserWaypoint fire
-- USER_WAYPOINT_UPDATED, and C_SuperTrack.SetSuperTrackedUserWaypoint fires
-- SUPER_TRACKING_CHANGED, from inside the call: the guide's own calls must never
-- read as the player's.
describe("Guide and the client's synchronous waypoint events", function()
  local ns, env, fake, out, Guide

  local function load()
    ns, env, fake, out = ui.load({ state = false })
    Guide = ns.UI.Guide
    local map, st = env.C_Map, env.C_SuperTrack
    local setWp, clearWp, track = map.SetUserWaypoint, map.ClearUserWaypoint, st.SetSuperTrackedUserWaypoint
    map.SetUserWaypoint = function(p)
      setWp(p)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    end
    map.ClearUserWaypoint = function()
      clearWp()
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    end
    st.SetSuperTrackedUserWaypoint = function(v)
      track(v)
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    end
  end

  it("its own sets, moves and Resume never pause it", function()
    load()
    fake.setState(G18)
    fake.setState(took4763())
    fake.setState(did7003())
    assert.equal(3, #fake.waypoints)
    at(fake.waypoints[3], 1439, 0.525, 0.334)
    assert.is_false(Guide.paused())
    assert.is_false(said(out, "guide paused"))
    -- the player's own waypoint pauses it; Resume puts the guide's back without a new pause
    fake.setUserWaypoint(1439, 0.5, 0.5)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_true(Guide.paused())
    assert.equal("set", Guide.continue())
    assert.is_false(Guide.paused())
    assert.is_true(ns.MapPins.isOurWaypoint())
    fake.setState(took4763())
    assert.is_false(Guide.paused())
    assert.same({}, env.errors)
  end)

  it("off clears its waypoint without a pause", function()
    load()
    fake.setState(G18)
    Guide.setEnabled(false)
    assert.equal(1, fake.cleared)
    assert.is_false(Guide.paused())
    Guide.setEnabled(true)
    assert.is_false(Guide.paused())
    assert.is_true(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end)
end)
