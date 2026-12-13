-- UI/Journey.lua: the Turn-in journey at run time (0.7.0 Task 5; spec
-- docs/superpowers/specs/2026-11-29-turnin-journey-design.md, Goals 5 and 7). The plan is
-- Engine/Journey.lua's (spec/engine/journey_spec.lua); here it is followed: turn-ins take their
-- quests out, travel steps move on when the player lands, a zone off the path plans again, the
-- last turn-in ends it, and a reload plans again from the saved flag. The guide's waypoint and the
-- Leveling Advisor section follow it.
local ui = require("spec.helpers.ui")

-- The journey scenario (ui.FOUR, ui.withDone): S18's druid in Darkshore (1439) at 38, 41 with
-- 965, 966, 4730 and 1081 complete in the log.
local FOUR, withDone = ui.FOUR, ui.withDone
local vector, said = ui.vector, ui.said

describe("the Turn-in journey", function()
  local ns, env, fake, out, Journey, Guide

  local function load(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = withDone(FOUR) end
    ns, env, fake, out = ui.load(opts)
    fake.flush()
    Journey, Guide = ns.UI.Journey, ns.UI.Guide
  end

  -- The player's map, position (0-100) and taxi state as the client reports them.
  local function stand(mapID, x, y, taxi)
    env.C_Map.GetBestMapForUnit = function(unit)
      assert.equal("player", unit)
      return mapID
    end
    env.C_Map.GetPlayerMapPosition = function(m)
      if m == mapID and x then return vector(x / 100, y / 100) end
    end
    env.UnitOnTaxi = function() return taxi == true end
  end

  local function current() return Journey.steps(1, 1)[1] end
  local function kinds()
    local t = {}
    for i, s in ipairs(Journey.steps(1)) do t[i] = s.kind end
    return t
  end
  local function lastWaypoint(mapID, x, y)
    local wp = fake.waypoints[#fake.waypoints]
    assert.equal(mapID, wp.uiMapID)
    assert.near(x / 100, wp.x, 1e-9)
    assert.near(y / 100, wp.y, 1e-9)
  end
  local function turnIn(...)
    for i = 1, select("#", ...) do ns.Events.dispatch("QUEST_TURNED_IN", (select(i, ...)), 100, 0) end
  end

  describe("start", function()
    it("with nothing to hand in, or from a map the data does not know, says why and stays off", function()
      load({ state = withDone({}) })
      local plans = ui.spy(ns.Journey, "plan")
      assert.same({ false, "nothing" }, { Journey.start() })
      assert.is_true(said(out, "You have no quests to turn in."))
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      ns.Adapter.snapshot = function() return withDone(FOUR, { mapID = 9999 }) end
      assert.same({ false, "nowhere" }, { Journey.start() })
      assert.is_true(said(out, "Can't plan a turn-in route from here."))
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.equal(2, plans.n)
      assert.same({ 0, 0 }, { Journey.progress() })
      assert.is_nil(Journey.target())
      assert.same({}, Journey.steps(1))
      assert.same({}, env.errors)
    end)

    it("turns the guide on, continues it at the first stop and says the stops and minutes", function()
      load({ chardb = { settings = { guide = false } } })
      assert.equal(0, #fake.waypoints)
      assert.same({ true }, { Journey.start() })
      assert.is_true(Journey.active())
      assert.is_true(ns.chardb.journey)
      assert.is_true(said(out, "Turn-in route: 3 stops, about 13 min."))
      assert.is_false(said(out, "Turn in yourself"))
      assert.is_true(Guide.enabled())
      assert.is_false(Guide.paused())
      assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
      assert.same({ 1, 4 }, { Journey.progress() })
      lastWaypoint(1439, 55, 24.9)
      assert.same({ actions = { { 965, "turnin" }, { 966, "turnin" } } }, ns.MapPins.task())
      fake.flush()
      assert.same({ 1, 4 }, { Journey.progress() }) -- the guide's own result changes nothing
      lastWaypoint(1439, 55, 24.9)
      assert.same({}, env.errors)
    end)

    -- The wiring between the player's memory and the planner: a dropped or renamed field would
    -- take the flights, the Hearthstone or the swimming out of every journey.
    describe("hands the planner TravelMemory's travel facts", function()
      local FLIGHTS = { { nodeID = 7, name = "Auberdine", mapID = 1439, x = 37, y = 44 } }
      local HEARTH = { point = { mapID = 1439, x = 37, y = 44 }, name = "Auberdine" }

      it("its run speed, swim speed, known flight points and Hearthstone", function()
        load()
        local flights = ui.spy(ns.TravelMemory, "flights", function() return FLIGHTS end)
        ui.spy(ns.TravelMemory, "speed", function() return 11 end)
        ui.spy(ns.TravelMemory, "swimSpeed", function() return 6.5 end)
        ui.spy(ns.TravelMemory, "hearth", function() return HEARTH end)
        local plans = ui.spy(ns.Journey, "plan")
        assert.is_true((Journey.start()))
        assert.equal(1, plans.n)
        local opts = plans.calls[1][3]
        assert.equal(11, opts.speed)
        assert.equal(6.5, opts.swim)
        assert.equal(FLIGHTS, opts.flights)
        assert.equal(HEARTH, opts.hearth)
        assert.equal(ns.Advisor.db, flights.calls[1][1]) -- the flights are read against the same data
        assert.same({}, env.errors)
      end)

      it("without them (no flights, no stone, no readable swim speed) as empty fields", function()
        load()
        ui.spy(ns.TravelMemory, "flights", function() return {} end)
        ui.spy(ns.TravelMemory, "swimSpeed", function() return nil end)
        ui.spy(ns.TravelMemory, "hearth", function() return nil end)
        local plans = ui.spy(ns.Journey, "plan")
        assert.is_true((Journey.start()))
        local opts = plans.calls[1][3]
        assert.same({}, opts.flights)
        assert.is_nil(opts.swim)
        assert.is_nil(opts.hearth)
        assert.is_number(opts.speed)
        assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
      end)

      it("a failing TravelMemory read costs only its own field; no TravelMemory at all plans without opts", function()
        load()
        ui.spy(ns.TravelMemory, "hearth", function() error("boom") end)
        ui.spy(ns.TravelMemory, "speed", function() return 9 end)
        local plans = ui.spy(ns.Journey, "plan")
        assert.is_true((Journey.start()))
        assert.is_nil(plans.calls[1][3].hearth)
        assert.equal(9, plans.calls[1][3].speed)
        assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
        Journey.stop()
        ns.TravelMemory = nil
        assert.is_true((Journey.start()))
        assert.is_nil(plans.calls[#plans.calls][3])
        assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
        assert.same({}, env.errors)
      end)
    end)

    it("resumes a paused guide", function()
      load()
      Guide.pause()
      assert.is_true(Guide.paused())
      assert.is_true((Journey.start()))
      assert.is_false(Guide.paused())
      lastWaypoint(1439, 55, 24.9)
    end)

    it("names the quests left to the player: a turn-in in the other faction's capital", function()
      load({ state = withDone({ 4730, 840 }), patch = function(data) data.zones[1411].kind = "city" end })
      assert.is_true((Journey.start()))
      assert.is_true(said(out, "Turn-in route: 1 stop, about 1 min."))
      assert.is_true(said(out, "Turn in yourself: Conscript of the Horde"))
      assert.same({ "turnin" }, kinds())
      assert.same({ 4730 }, current().quests)
      assert.same({}, env.errors)
    end)

    -- Final review A1 M2 / A2 m2: when every completed quest is out of reach, the button still
    -- names them instead of claiming no turn-in is known.
    it("names them when they are all it has, and stays off", function()
      load({ state = withDone({ 840 }), patch = function(data) data.zones[1411].kind = "city" end })
      assert.same({ false, "nothing" }, { Journey.start() })
      assert.is_true(said(out, "Turn in yourself: Conscript of the Horde"))
      assert.is_false(said(out, "You have no quests to turn in."))
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (ruling B): the names are joined by the language's list separator.
    it("joins the quests left to the player with the language's list separator", function()
      local function noTurnIn(data)
        data.zones[1411].kind = "city"
        data.quests[1081][12] = nil -- no turn-in place
      end
      load({ state = withDone({ 4730, 840, 1081 }), patch = noTurnIn })
      assert.is_true((Journey.start()))
      assert.is_true(said(out, "Turn in yourself: Conscript of the Horde, Filthy Paws"))
      load({ state = withDone({ 4730, 840, 1081 }), patch = noTurnIn,
        globals = { GetLocale = function() return "zhCN" end } })
      assert.is_true((Journey.start()))
      assert.is_true(said(out, "需自行交还：Conscript of the Horde、Filthy Paws"))
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (review M-2): the journey moves the waypoint itself; no route compute to start it.
    for _, on in ipairs({ true, false }) do
      it("starting it costs no route re-plan (the guide " .. (on and "on" or "off") .. ")", function()
        load(not on and { chardb = { settings = { guide = false } } } or nil)
        local asks = ui.spy(ns.Advisor, "progressed")
        local n = ns.Advisor.computes or 0
        assert.is_true((Journey.start()))
        fake.flush()
        assert.equal(0, asks.n)
        assert.equal(n, ns.Advisor.computes or 0)
        lastWaypoint(1439, 55, 24.9)
        assert.same({}, env.errors)
      end)
    end

    -- Fix round 1 (review M-3): the target's label is the quest's name in the client's language.
    it("the turn-in target's label is the client's quest name", function()
      load({ globals = { GetLocale = function() return "deDE" end } })
      fake.useQuestTitles()
      fake.questTitles[965] = "Der Turm von Althalaxx"
      assert.is_true((Journey.start()))
      assert.equal("Der Turm von Althalaxx", Journey.target().label)
      assert.same({}, env.errors)
    end)

    it("in combat the waypoint waits for the end of the fight", function()
      load({ chardb = { settings = { guide = false } } })
      fake.combat(true)
      assert.is_true((Journey.start()))
      assert.equal(0, #fake.waypoints)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      lastWaypoint(1439, 55, 24.9)
      assert.same({}, env.errors)
    end)
  end)

  describe("turn-ins", function()
    it("take their quest out of the step; the emptied step goes and the next is the target", function()
      load()
      Journey.start()
      turnIn(965)
      assert.same({ "turnin", { 966 } }, { current().kind, current().quests })
      assert.same({ 1, 4 }, { Journey.progress() })
      assert.same({ actions = { { 966, "turnin" } } }, ns.MapPins.task())
      turnIn(966)
      assert.same({ "turnin", { 4730 } }, { current().kind, current().quests })
      assert.same({ 2, 4 }, { Journey.progress() })
      lastWaypoint(1439, 37, 44)
      -- a quest the journey does not hold changes nothing
      turnIn(4763)
      assert.same({ 2, 4 }, { Journey.progress() })
      assert.same({}, env.errors)
    end)

    it("an abandoned quest drops its stop, and the rides that only led there", function()
      load()
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      -- 1081 abandoned: the log read now may still list it, the plan leaves it out all the same
      ns.Events.dispatch("QUEST_REMOVED", 1081)
      assert.equal(1, plans.n)
      assert.is_nil(plans.calls[1][2].log[1081])
      assert.same({ "turnin", "turnin" }, kinds())
      assert.same({ 1, 2 }, { Journey.progress() })
      -- the current stop's quests abandoned: the next stop is the target
      ns.Events.dispatch("QUEST_REMOVED", 965)
      ns.Events.dispatch("QUEST_REMOVED", 966)
      assert.same({ "turnin", { 4730 } }, { current().kind, current().quests })
      lastWaypoint(1439, 37, 44)
      -- QUEST_REMOVED after QUEST_TURNED_IN for the same quest is no second removal
      ns.Events.dispatch("QUEST_REMOVED", 966)
      assert.is_true(Journey.active())
      assert.same({}, env.errors)
    end)

    it("the last turn-in ends it: done in chat, the flag cleared, the guide asks for a result", function()
      load({ state = withDone({ 4730 }) })
      Journey.start()
      fake.flush()
      lastWaypoint(1439, 37, 44)
      local n = ns.Advisor.computes
      ns.Adapter.snapshot = function() return ui.g18() end
      turnIn(4730)
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.is_true(said(out, "Turn-in route done."))
      assert.same({ 0, 0 }, { Journey.progress() })
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      -- the route's step again: the guide stays on
      assert.is_true(Guide.enabled())
      assert.same({ 4763, "pickup" }, { Guide.target().questID, Guide.target().kind })
      lastWaypoint(1439, 37.4, 40.1)
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (review M-6): the last stop abandoned is no "done".
    it("the last stop abandoned ends it quietly; handed in (flagged completed), it is done", function()
      load({ state = withDone({ 4730 }) })
      Journey.start()
      fake.flush()
      local n = ns.Advisor.computes
      ns.Events.dispatch("QUEST_REMOVED", 4730)
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.is_false(said(out, "Turn-in route done."))
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes) -- the guide still takes the route back
      -- the client may report the removal of a quest it has just flagged completed first
      load({ state = withDone({ 4730 }) })
      Journey.start()
      env.C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 4730 end }
      ns.Events.dispatch("QUEST_REMOVED", 4730)
      assert.is_false(Journey.active())
      assert.is_true(said(out, "Turn-in route done."))
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (ruling A): off ends the journey; a pause keeps it, and Resume continues it.
    it("turning the guide off stops it; a pause keeps it and Resume goes on with it", function()
      load()
      Journey.start()
      Guide.pause()
      assert.is_true(Journey.active())
      turnIn(965, 966)
      assert.same({ 2, 4 }, { Journey.progress() })
      assert.equal("set", (Guide.continue()))
      lastWaypoint(1439, 37, 44)
      assert.same({ 4730, "turnin" }, { Guide.target().questID, Guide.target().kind })
      Guide.setEnabled(false)
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.is_false(said(out, "Turn-in route done."))
      fake.flush()
      assert.equal("Leveling Advisor", ns.UI.Section.frame.header.Text:GetText())
      -- a saved journey waiting to be planned again is dropped too
      load({ state = withDone(FOUR, { mapID = 9999 }), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_true(ns.chardb.journey)
      Guide.setEnabled(false)
      assert.is_nil(ns.chardb.journey)
      ns.Adapter.snapshot = function() return withDone(FOUR) end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.is_false(Journey.active())
      assert.same({}, env.errors)
    end)

    it("stop() ends it without the done line, and the route's step comes back", function()
      load()
      Journey.start()
      Journey.stop("user")
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.is_false(said(out, "Turn-in route done."))
      fake.flush()
      assert.is_nil(ns.MapPins.task().travel)
      assert.is_true(Guide.target().kind ~= "travel")
      Journey.stop("user") -- twice: nothing
      assert.same({}, env.errors)
    end)
  end)

  describe("travel steps", function()
    -- A plan of exactly these steps, whatever the state (the planner is specced on its own).
    local function planned(steps)
      ns.Journey.plan = function()
        local copy = {}
        for i, s in ipairs(steps) do
          local c = {}
          for k, v in pairs(s) do c[k] = v end
          if s.quests then c.quests = { unpack(s.quests) } end
          copy[i] = c
        end
        return { steps = copy, seconds = 300, skipped = {} }
      end
    end
    local ASTRANAAR = { mapID = 1440, x = 50, y = 50 }
    local FLIGHT = { kind = "flight", mapID = 1439, x = 40, y = 40, to = 1440, label = "Astranaar", seconds = 120,
      arrive = ASTRANAAR }
    local STATUETTE = { kind = "turnin", mapID = 1440, x = 34, y = 48, quests = { 1007 }, seconds = 80 }

    it("arriving in the boat's zone moves on to the stop there", function()
      load()
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      turnIn(965, 966, 4730)
      assert.equal("boat", current().kind)
      assert.same({ 3, 4 }, { Journey.progress() })
      lastWaypoint(1439, 32, 44)
      assert.same({ travel = { kind = "boat", to = 1432, label = "Loch Modan" } }, ns.MapPins.task())
      -- at the dock: still the boat
      stand(1439, 32, 44)
      ns.Events.dispatch("ZONE_CHANGED")
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("boat", current().kind)
      -- landed in Loch Modan
      stand(1432, 50, 50)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.same({ "turnin", { 1081 } }, { current().kind, current().quests })
      assert.same({ 4, 4 }, { Journey.progress() })
      lastWaypoint(1432, 35, 47)
      assert.equal(0, plans.n) -- the boat's zone is on the path
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (review I-2): where the player is comes from TravelMemory.playerSpot, the walk up
    -- to the nearest map the data knows (an inn's or a city's own map).
    it("lands on a sub-map of the ride's zone (TravelMemory.playerSpot)", function()
      load()
      Journey.start()
      turnIn(965, 966, 4730)
      local spots = ui.spy(ns.TravelMemory, "playerSpot")
      env.C_Map.GetBestMapForUnit = function() return 9999 end -- the harbour's own map
      env.C_Map.GetMapInfo = function(id) return { mapID = id, parentMapID = id == 9999 and 1432 or 0 } end
      env.C_Map.GetPlayerMapPosition = function(m) if m == 1432 then return vector(0.5, 0.5) end end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.is_true(spots.n >= 1)
      assert.same({ "turnin", { 1081 } }, { current().kind, current().quests })
      assert.same({}, env.errors)
    end)

    -- Fix round 2: the map alone lands a ride in its `to`; only the end point's distance needs the
    -- position.
    it("without a position a ride lands by the map alone; the zone off the path still plans", function()
      for _, pos in ipairs({ "none", "secret" }) do
        load()
        Journey.start()
        turnIn(965, 966, 4730)
        local plans = ui.spy(ns.Journey, "plan")
        env.C_Map.GetBestMapForUnit = function() return 1432 end
        env.C_Map.GetPlayerMapPosition = function() if pos == "secret" then return fake.SECRET end end
        ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
        assert.same({ "turnin", { 1081 } }, { current().kind, current().quests })
        lastWaypoint(1432, 35, 47)
        assert.equal(0, plans.n)
        -- a zone off the path, read without a position, plans again
        env.C_Map.GetBestMapForUnit = function() return 1440 end
        ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
        assert.equal(1, plans.n)
        assert.same({}, env.errors)
      end
    end)

    it("without a position a flight is taken on the taxi, and lands only in its end's zone off it", function()
      load()
      planned({ FLIGHT, STATUETTE })
      Journey.start()
      env.C_Map.GetPlayerMapPosition = function() return nil end
      -- on the taxi over its end's zone: the flight is taken (1.3.0), whatever the distance
      env.C_Map.GetBestMapForUnit = function() return 1440 end
      env.UnitOnTaxi = function() return true end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("turnin", current().kind)
      -- a flight within one zone never lands without its end point's distance
      load()
      planned({ { kind = "flight", mapID = 1439, x = 40, y = 40, to = 1439, label = "Auberdine", seconds = 60,
        arrive = { mapID = 1439, x = 32, y = 44 } }, STATUETTE })
      Journey.start()
      env.C_Map.GetPlayerMapPosition = function() return nil end
      env.C_Map.GetBestMapForUnit = function() return 1439 end
      env.UnitOnTaxi = function() return false end
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("flight", current().kind)
      -- off the taxi in its end's zone: the brief's zone rule
      load()
      planned({ FLIGHT, STATUETTE })
      Journey.start()
      env.C_Map.GetPlayerMapPosition = function() return nil end
      env.C_Map.GetBestMapForUnit = function() return 1440 end
      env.UnitOnTaxi = function() return false end
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal("turnin", current().kind)
      assert.same({}, env.errors)
    end)

    it("a flight within the zone one stands in moves on off the taxi only near its end", function()
      load()
      planned({ { kind = "flight", mapID = 1439, x = 40, y = 40, to = 1439, label = "Auberdine", seconds = 60,
        arrive = { mapID = 1439, x = 32, y = 44 } }, STATUETTE })
      Journey.start()
      -- off the taxi, far from its end: not flown yet
      stand(1439, 50, 50, false)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("flight", current().kind)
      -- off the taxi at its end
      stand(1439, 32.2, 44, false)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("turnin", current().kind)
      assert.same({}, env.errors)
    end)

    it("on the taxi the flight is taken at once: the waypoint goes to the next stop (the owner, 2026-12-05)", function()
      load()
      planned({ FLIGHT, STATUETTE })
      Journey.start()
      lastWaypoint(1439, 40, 40)
      assert.same({ 1, 2 }, { Journey.progress() })
      -- boarding at the flight master: the control is lost, the taxi starts
      stand(1439, 40, 40, true)
      ns.Events.dispatch("PLAYER_CONTROL_LOST")
      assert.equal("turnin", current().kind)
      assert.same({ 2, 2 }, { Journey.progress() })
      lastWaypoint(1440, 34, 48)
      -- the steps the map draws start at the next stop: the flight's town is behind
      assert.same({ "turnin" }, { Journey.steps(1, 1)[1].kind })
      assert.same({}, env.errors)
    end)

    it("a flight moves on in its end's zone once off the taxi; nowhere else", function()
      load()
      planned({ FLIGHT, STATUETTE })
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      -- flying over Durotar: the flight is taken (1.3.0), and no plan from the air
      stand(1411, 20, 50, true)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      -- in Ashenvale far from the flight point, on the taxi: the next stop stays current
      stand(1440, 80, 80, true)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      -- off the taxi there: landed where the flight goes, on the path
      stand(1440, 80, 80, false)
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal("turnin", current().kind)
      assert.equal(0, plans.n)
      assert.same({}, env.errors)
    end)

    it("a swim points the waypoint at its landing, never at where the leg starts", function()
      load()
      -- the leg starts inland (a stop, a dock or the player): the whole leg is priced as a swim
      planned({ { kind = "swim", mapID = 1439, x = 40, y = 40, to = 1440, label = "Ashenvale", seconds = 60,
        arrive = { mapID = 1440, x = 45, y = 10 } }, STATUETTE })
      local before = #fake.waypoints
      Journey.start()
      local t = Guide.target()
      assert.same({ 1440, 45, 10, "travel" }, { t.mapID, t.x, t.y, t.kind })
      lastWaypoint(1440, 45, 10)
      for i = before + 1, #fake.waypoints do
        assert.is_false(fake.waypoints[i].uiMapID == 1439 and math.abs(fake.waypoints[i].x - 0.40) < 1e-9)
      end
      assert.same({ travel = { kind = "swim", to = 1440, label = "Ashenvale" } }, ns.MapPins.task())
      fake.flush()
      assert.equal("Swim to Ashenvale", ns.UI.Section.frame.title:GetText())
      -- ashore
      stand(1440, 45, 10)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      assert.same({}, env.errors)
    end)

    it("a zone off the path plans again from there, once", function()
      load()
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      -- the current stop's zone
      stand(1439, 50, 30)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal(0, plans.n)
      -- Ashenvale is none of the current step's zone, its `to` or the next step's zone (a
      -- Hearthstone used early lands the same way)
      ns.Adapter.snapshot = function() return withDone(FOUR, { mapID = 1440, x = 40, y = 10 }) end
      stand(1440, 40, 10)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal(1, plans.n)
      assert.equal(1440, plans.calls[1][2].mapID)
      -- the same zone again, or a sub-zone: no second plan
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      ns.Events.dispatch("ZONE_CHANGED")
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
      assert.equal(1, plans.n)
      assert.is_true(Journey.active())
      assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
      assert.same({}, env.errors)
    end)

    -- Fix round 1 (review I-1): the zone a ride lands in is on the path, wherever the next stop is.
    it("a ride landing in its zone moves on with no new plan, the next stop in another zone", function()
      local RAZOR = { kind = "turnin", mapID = 1411, x = 52, y = 43, quests = { 840 }, seconds = 200 }
      load()
      planned({ { kind = "boat", mapID = 1439, x = 32, y = 44, to = 1440, label = "Ashenvale", seconds = 300,
        arrive = { mapID = 1440, x = 40, y = 12 } }, RAZOR })
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      stand(1440, 40, 12)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      ns.Events.dispatch("ZONE_CHANGED")
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
      assert.equal(0, plans.n)
      -- a flight landing near its end while still on the taxi, then off it in that zone
      load()
      planned({ FLIGHT, RAZOR })
      Journey.start()
      plans = ui.spy(ns.Journey, "plan")
      stand(1440, 51.5, 50, true)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      stand(1440, 51.5, 50, false)
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal(0, plans.n)
      -- on to the stop's zone: still none; a zone off the path afterwards: one
      stand(1411, 10, 50)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal(0, plans.n)
      stand(1439, 50, 50)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal(1, plans.n)
      assert.same({}, env.errors)
    end)

    -- A flight from Durotar whose end point (Ashenvale 50, 1) lies by the Darkshore border: the
    -- client may put the player in Darkshore at the landing (68 yd short), then in Ashenvale.
    it("a flight landing across a zone border plans nothing, on the taxi or off it", function()
      local RAZOR = { kind = "turnin", mapID = 1411, x = 52, y = 43, quests = { 840 }, seconds = 200 }
      local BORDER = { kind = "flight", mapID = 1411, x = 50, y = 50, to = 1440, label = "Astranaar", seconds = 120,
        arrive = { mapID = 1440, x = 50, y = 1 } }
      for _, taxi in ipairs({ true, false }) do
        load()
        planned({ BORDER, RAZOR })
        ns.Adapter.snapshot = function() return withDone(FOUR, { mapID = 1411, x = 50, y = 50 }) end
        Journey.start()
        local plans = ui.spy(ns.Journey, "plan")
        stand(1439, 32.1, 99.5, taxi)
        ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
        assert.equal("turnin", current().kind)
        stand(1439, 32.1, 99.5, false)
        ns.Events.dispatch("PLAYER_CONTROL_GAINED")
        stand(1440, 50, 1)
        ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
        assert.equal(0, plans.n)
        assert.same({}, env.errors)
      end
    end)

    -- Final review I2: a ride back into the zone the player stands in (a flight from across the
    -- border) lands by the zone only once they have been outside it; a sub-zone change is no landing.
    it("a ride into the zone the player stands in waits until they have left it", function()
      local BACK = { kind = "flight", mapID = 1440, x = 50, y = 50, to = 1439, label = "Auberdine", seconds = 120,
        arrive = { mapID = 1439, x = 37, y = 44 } }
      local THUNDRIS = { kind = "turnin", mapID = 1439, x = 37.4, y = 40.1, quests = { 965 }, seconds = 30 }
      -- walking out and back in, without the position: lands by the zone
      load()
      planned({ BACK, THUNDRIS })
      Journey.start()
      env.C_Map.GetPlayerMapPosition = function() return nil end
      env.UnitOnTaxi = function() return false end
      env.C_Map.GetBestMapForUnit = function() return 1439 end
      ns.Events.dispatch("ZONE_CHANGED")
      ns.Events.dispatch("ZONE_CHANGED_INDOORS")
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal("flight", current().kind)
      lastWaypoint(1440, 50, 50)
      env.C_Map.GetBestMapForUnit = function() return 1440 end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("flight", current().kind)
      env.C_Map.GetBestMapForUnit = function() return 1439 end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.same({ "turnin", { 965 } }, { current().kind, current().quests })
      -- flown: on the taxi it is taken (1.3.0), wherever the player is
      load()
      planned({ BACK, THUNDRIS })
      Journey.start()
      stand(1439, 60, 20)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("flight", current().kind)
      stand(1440, 50, 50)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("flight", current().kind)
      stand(1440, 50, 50, true)
      ns.Events.dispatch("PLAYER_CONTROL_LOST")
      assert.equal("turnin", current().kind)
      stand(1439, 37, 44.5, true)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("turnin", current().kind)
      -- with the position, its end point lands it wherever the player was
      load()
      planned({ BACK, THUNDRIS })
      Journey.start()
      stand(1439, 37, 44)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("turnin", current().kind)
      assert.same({}, env.errors)
    end)

    it("so does such a ride when it becomes current after a turn-in or a landing in its zone", function()
      local BACK = { kind = "flight", mapID = 1411, x = 50, y = 50, to = 1440, label = "Astranaar", seconds = 120,
        arrive = { mapID = 1440, x = 50, y = 50 } }
      local RAZOR = { kind = "turnin", mapID = 1440, x = 80, y = 80, quests = { 1007 }, seconds = 30 }
      -- handed in at a stop in Ashenvale, the flight back into Ashenvale is next
      load()
      planned({ STATUETTE, BACK, RAZOR })
      ns.Adapter.snapshot = function() return withDone(FOUR, { mapID = 1440, x = 34, y = 48 }) end
      Journey.start()
      stand(1440, 34, 48)
      turnIn(1007)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("flight", current().kind)
      -- a boat lands in Ashenvale, the flight back into it is next
      load()
      planned({ { kind = "boat", mapID = 1439, x = 32, y = 44, to = 1440, label = "Ashenvale", seconds = 300,
        arrive = { mapID = 1440, x = 40, y = 12 } }, BACK, RAZOR })
      Journey.start()
      stand(1440, 40, 12)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("flight", current().kind)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("flight", current().kind)
      assert.same({}, env.errors)
    end)

    -- The Darnassus portal down to Rut'theran, planned from Teldrassil's tree top: the walk into
    -- Darnassus leaves Teldrassil, the portal lands in it.
    it("the portal down to Rut'theran, taken from Teldrassil, lands only at the portal's end", function()
      local DOWN = { kind = "portal", mapID = 1457, x = 29.1, y = 41.2, to = 1438, label = "Teldrassil", seconds = 250,
        arrive = { mapID = 1438, x = 55.9, y = 89.3 } }
      local ERELAS = { kind = "turnin", mapID = 1438, x = 55.5, y = 92.1, quests = { 965 }, seconds = 13 }
      load({ patch = function(data)
        data.zones[1438] = { name = "Teldrassil", continent = 1414, faction = 1, live = true, complete = true,
          yards = { 5091.7, 3393.75 }, rect = { 0.36, 0.4985, 0.0395, 0.1778 }, links = {} }
        data.zones[1457] = { name = "Darnassus", continent = 1414, faction = 1, live = true, complete = true,
          yards = { 1058.3, 705.7 }, rect = { 0.3839, 0.4127, 0.1044, 0.1332 }, links = {}, kind = "city" }
      end })
      planned({ DOWN, ERELAS })
      ns.Adapter.snapshot = function() return withDone(FOUR, { mapID = 1438, x = 56, y = 60 }) end
      Journey.start()
      local plans = ui.spy(ns.Journey, "plan")
      -- Dolanaar's sub-zones
      stand(1438, 56, 60)
      ns.Events.dispatch("ZONE_CHANGED")
      stand(1438, 50, 50)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("portal", current().kind)
      -- into Darnassus, to the portal
      stand(1457, 29, 41)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("portal", current().kind)
      -- through it: Rut'theran Village
      stand(1438, 55.9, 89.3)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.same({ "turnin", { 965 } }, { current().kind, current().quests })
      assert.equal(0, plans.n)
      assert.same({}, env.errors)
    end)

    it("a new step at the same spot is a new target: the waypoint carries its task", function()
      load()
      -- a Hearthstone within the zone, used at the dock, then the boat from that dock
      local HEARTH = { kind = "hearth", mapID = 1439, x = 32, y = 44, to = 1439, label = "Auberdine", seconds = 25,
        arrive = { mapID = 1439, x = 60, y = 20 } }
      local DOCK = { kind = "boat", mapID = 1439, x = 32, y = 44, to = 1432, label = "Loch Modan", seconds = 300,
        arrive = { mapID = 1432, x = 50, y = 50 } }
      planned({ HEARTH, DOCK, { kind = "turnin", mapID = 1432, x = 35, y = 47, quests = { 1081 }, seconds = 60 } })
      Journey.start()
      local n = #fake.waypoints
      lastWaypoint(1439, 32, 44)
      assert.same({ travel = { kind = "hearth", to = 1439, label = "Auberdine" } }, ns.MapPins.task())
      -- still at the dock, in the bind's zone: not there yet
      stand(1439, 32, 44)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal("hearth", current().kind)
      -- landed at the inn
      stand(1439, 60, 20)
      ns.Events.dispatch("ZONE_CHANGED")
      assert.equal(n + 1, #fake.waypoints)
      lastWaypoint(1439, 32, 44)
      assert.same({ travel = { kind = "boat", to = 1432, label = "Loch Modan" } }, ns.MapPins.task())
      assert.same({}, env.errors)
    end)
  end)

  describe("across a reload", function()
    local function quests()
      local ids = {}
      for _, s in ipairs(Journey.steps(1)) do
        for _, id in ipairs(s.quests or {}) do ids[#ids + 1] = id end
      end
      table.sort(ids)
      return ids
    end

    it("plans again from the saved flag, without the quests handed in meanwhile", function()
      -- 965 and 4730 were handed in before the reload
      load({ state = withDone({ 966, 1081 }), chardb = { journey = true } })
      assert.is_false(Journey.active())
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_true(Journey.active())
      assert.same({ 966, 1081 }, quests())
      assert.same({ "turnin", "boat", "turnin" }, kinds())
      assert.same({ 1, 3 }, { Journey.progress() })
      assert.is_true(ns.chardb.journey)
      assert.is_false(said(out, "Turn-in route:")) -- quietly
      assert.same({ 966, "turnin" }, { Guide.target().questID, Guide.target().kind })
      lastWaypoint(1439, 55, 24.9)
      fake.flush()
      assert.equal("Turn-in route · 1 of 3", ns.UI.Section.frame.header.Text:GetText())
      assert.same({}, env.errors)
    end)

    -- 0.8.1: it says so and the leveling guide resumes (no_turnins_spec)
    it("stops when nothing is left, says so once, and the leveling guide goes on", function()
      load({ state = withDone({}), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_false(Journey.active())
      assert.is_nil(ns.chardb.journey)
      assert.is_true(ui.saidExactly(out, "|cffffd100Leveling Advisor:|r You have no quests to turn in."))
      assert.is_false(said(out, "Turn-in route stopped."))
      assert.is_false(said(out, "Turn-in route done."))
      assert.same({}, env.errors)
    end)

    it("from a map the data does not know it waits for the next zone", function()
      load({ state = withDone(FOUR, { mapID = 9999 }), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_false(Journey.active())
      assert.is_true(ns.chardb.journey)
      ns.Adapter.snapshot = function() return withDone(FOUR) end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.is_true(Journey.active())
      assert.same({ 965, 966, 1081, 4730 }, quests())
      assert.same({}, env.errors)
    end)

    -- Final review A2 m1: a journey waiting to be planned again is still the player's to stop.
    it("waiting to be planned again Resume leveling guide is offered, and stopping it keeps it stopped", function()
      for _, how in ipairs({ "slash", "button" }) do
        load({ state = withDone(FOUR, { mapID = 9999 }), chardb = { journey = true } })
        ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
        assert.is_false(Journey.active())
        assert.is_true(Journey.running())
        assert.is_false((select(2, Journey.entry()))) -- greyed out: no steps to continue yet
        assert.is_true(Guide.resumable())
        -- no progress yet: the tooltip's title is the entry's own label
        assert.equal("Turn in finished quests", (select(3, Journey.entry())))
        assert.is_nil(Journey.headline())
        if how == "slash" then ns.Slash.handle("journey stop") else Guide.resumeLeveling() end
        assert.is_true(said(out, "Turn-in route stopped."), how)
        assert.is_false(said(out, "No turn-in route is running."), how)
        assert.is_nil(ns.chardb.journey)
        assert.is_false(Guide.resumable())
        -- the next zone does not bring it back
        ns.Adapter.snapshot = function() return withDone(FOUR) end
        ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
        assert.is_false(Journey.active())
        assert.same({}, env.errors)
      end
    end)

    it("at login an empty quest log is read once more at its first update", function()
      load({ state = withDone({}), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", true, false)
      assert.is_false(Journey.active())
      assert.is_true(ns.chardb.journey)
      ns.Adapter.snapshot = function() return withDone(FOUR) end
      local plans = ui.spy(ns.Journey, "plan")
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      assert.equal(1, plans.n)
      assert.is_true(Journey.active())
      assert.same({}, env.errors)
    end)
  end)

  describe("the Leveling Advisor section", function()
    it("its header counts the steps and Next: names the two after the current one; both go back after", function()
      load()
      local words = ui.spy(ns.UI.Model, "boxWords") -- a turn-in's words are Your route's
      Journey.start()
      fake.flush()
      assert.is_true(words.n >= 1)
      local f = ns.UI.Section.frame
      assert.equal("Turn-in route · 1 of 4", f.header.Text:GetText())
      assert.equal("2 quests", f.title:GetText())
      assert.equal("Turn in to Gelkak Gyromast", f.lines[1].text:GetText())
      assert.equal("Turn in to Marine Tidehunter", f.next[1]:GetText())
      assert.equal("Take the boat to Loch Modan", f.next[2]:GetText())
      turnIn(965, 966)
      fake.flush()
      assert.equal("Turn-in route · 2 of 4", f.header.Text:GetText())
      assert.equal("Beached Sea Creature", f.title:GetText())
      assert.equal("Take the boat to Loch Modan", f.next[1]:GetText())
      assert.equal("Filthy Paws", f.next[2]:GetText()) -- the data names no NPC there: the quest's name
      -- a travel step: its title, then the place it starts from
      turnIn(4730)
      fake.flush()
      assert.equal("Take the boat to Loch Modan", f.title:GetText())
      assert.is_false(fake.visible(f.lines[1]))
      assert.equal("Darkshore", f.place:GetText())
      assert.is_true(fake.visible(f.place))
      assert.equal("Filthy Paws", f.next[1]:GetText())
      assert.is_false(fake.visible(f.next[2]))
      local nexts = ui.spy(ns.UI.Section, "setNext")
      Journey.stop("user")
      fake.flush()
      assert.equal("Leveling Advisor", f.header.Text:GetText())
      assert.equal(1, nexts.n)
      assert.is_nil(nexts.calls[1][1]) -- the guide's own "Next:" again
      assert.same({}, env.errors)
    end)
  end)

  describe("the Leveling Advisor section, more steps (0.9.0 Task 4b)", function()
    it("Next: names every step left up to Steps shown, and follows the setting at once", function()
      load()
      Journey.start()
      fake.flush()
      local f = ns.UI.Section.frame
      -- 4 steps: the 3 after the current one (the section used to cut them to 2)
      assert.equal("Turn in to Marine Tidehunter", f.next[1]:GetText())
      assert.equal("Take the boat to Loch Modan", f.next[2]:GetText())
      assert.equal("Filthy Paws", f.next[3]:GetText())
      assert.is_true(fake.visible(f.next[3]))
      local steps = ui.spy(Journey, "steps")
      ns.Settings.set("sectionSteps", 3) -- 1.12.0: the least
      fake.flush()
      assert.is_false(fake.visible(f.next[4]))
      assert.is_true(fake.visible(f.next[3]))
      -- the journey is not asked again: its lines are the same, only fewer show
      assert.equal(0, steps.n)
      ns.Settings.set("sectionSteps", 10)
      fake.flush()
      assert.is_true(fake.visible(f.next[3]))
      assert.same({}, env.errors)
    end)
  end)

  -- 0.9.0 Task 2d: the route is today's order at once; the order job (Engine/JourneyOrder.lua)
  -- finds the fastest order, one slice per frame through the scheduler.
  describe("the fastest order", function()
    -- Journey.plan's sliced plan with a stand-in job: done on its `runs`-th slice (its slice
    -- `failAt` throws), its result the same steps with the first two swapped, 600 s. -> the jobs
    -- made, each { n = its slices run }
    local function standIn(runs, failAt)
      local real, jobs = ns.Journey.plan, {}
      ns.Journey.plan = function(...)
        local plan, reason, skipped = real(...)
        if plan then
          local steps = {}
          for i, st in ipairs(plan.steps) do
            local c = {}
            for k, v in pairs(st) do c[k] = v end
            if c.quests then c.quests = { unpack(st.quests) } end
            steps[i] = c
          end
          steps[1], steps[2] = steps[2], steps[1]
          local rec = { n = 0 }
          jobs[#jobs + 1] = rec
          plan.job = {
            run = function()
              rec.n = rec.n + 1
              if rec.n == failAt then error("the search broke") end
              if rec.n < runs then return false end
              plan.job.result = { steps = steps, seconds = 600, skipped = plan.skipped }
              return true
            end,
          }
        end
        return plan, reason, skipped
      end
      return jobs
    end

    it("is the fastest order at once when its job is done in the first slice, with its minutes", function()
      load()
      local jobs = standIn(1)
      assert.is_true((Journey.start()))
      assert.equal(1, jobs[1].n)
      assert.same({ "turnin", { 4730 } }, { current().kind, current().quests })
      assert.same({ 1, 4 }, { Journey.progress() })
      lastWaypoint(1439, 37, 44)
      assert.is_true(said(out, "Turn-in route: 3 stops, about 10 min."))
      fake.flush()
      assert.equal(1, jobs[1].n)
      assert.same({ 4730 }, current().quests)
      assert.same({}, env.errors)
    end)

    it("is today's order at once, and the fastest order once its job is done on a later frame", function()
      load()
      local jobs = standIn(3)
      local changes = {}
      Journey.onChange(function(why) changes[#changes + 1] = why end)
      assert.is_true((Journey.start()))
      assert.equal(1, jobs[1].n)
      assert.same({ 965, 966 }, current().quests)
      lastWaypoint(1439, 55, 24.9)
      assert.is_true(said(out, "Turn-in route: 3 stops, about 13 min."))
      fake.flush()
      assert.equal(3, jobs[1].n)
      assert.same({ "turnin", { 4730 } }, { current().kind, current().quests })
      assert.same({ 1, 4 }, { Journey.progress() })
      assert.equal("step", changes[#changes])
      lastWaypoint(1439, 37, 44)
      -- and is followed as any route: its turn-in takes its quest out
      turnIn(4730)
      assert.same({ 965, 966 }, current().quests)
      assert.same({ 2, 4 }, { Journey.progress() })
      assert.same({}, env.errors)
    end)

    it("keeps today's order once a quest of the route is handed in before the job is done", function()
      load()
      local jobs = standIn(3)
      Journey.start()
      turnIn(965)
      fake.flush()
      assert.equal(3, jobs[1].n)
      assert.same({ 966 }, current().quests)
      assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
      assert.same({}, env.errors)
    end)

    it("keeps today's order once a ride has landed before the job is done", function()
      -- 1081 only: the boat across the sea first, then its turn-in
      load({ state = withDone({ 1081 }) })
      local jobs = standIn(3)
      Journey.start()
      assert.same({ "boat", "turnin" }, kinds())
      local boat = current()
      stand(boat.to, boat.arrive.x, boat.arrive.y)
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.same({ "turnin" }, kinds())
      fake.flush()
      assert.equal(3, jobs[1].n)
      assert.same({ "turnin", { 1081 } }, { current().kind, current().quests })
      assert.same({}, env.errors)
    end)

    it("drops the job of a route stopped or planned again", function()
      load()
      local jobs = standIn(2)
      Journey.start()
      Journey.stop("manual")
      fake.flush()
      assert.equal(1, jobs[1].n)
      assert.is_false(Journey.active())
      -- started again while the first route's job waits: only the new one's order is taken
      Journey.start()
      Journey.start()
      fake.flush()
      assert.same({ 1, 1, 2 }, { jobs[1].n, jobs[2].n, jobs[3].n })
      assert.same({ 4730 }, current().quests)
      assert.same({}, env.errors)
    end)

    it("runs no slice at once in combat: the job waits for the fight's end", function()
      load()
      local jobs = standIn(1)
      fake.combat(true)
      assert.is_true((Journey.start()))
      assert.equal(0, jobs[1].n)
      assert.same({ 965, 966 }, current().quests)
      fake.flush()
      assert.equal(0, jobs[1].n)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      fake.flush()
      assert.equal(1, jobs[1].n)
      assert.same({ 4730 }, current().quests)
      assert.same({}, env.errors)
    end)

    -- A /reload-only update does not load a new TOC file (Engine/JourneyOrder.lua): today's order.
    it("without the order search (a /reload after the update) follows today's order, without an error", function()
      load()
      ns.JourneyOrder = nil
      assert.is_true((Journey.start()))
      assert.same({ "turnin", "turnin", "boat", "turnin" }, kinds())
      assert.same({ 965, 966 }, current().quests)
      assert.is_true(said(out, "Turn-in route: 3 stops, about 13 min."))
      fake.flush()
      turnIn(965, 966)
      assert.same({ 4730 }, current().quests)
      assert.same({}, env.errors)
    end)

    it("a job that breaks leaves today's order, its error reported once", function()
      load()
      local jobs = standIn(1, 1)
      Journey.start()
      assert.same({ 965, 966 }, current().quests)
      assert.equal(1, #env.errors)
      fake.flush()
      assert.equal(1, jobs[1].n)
      -- on a later slice: the scheduler reports it once and drops the job
      Journey.stop()
      jobs = standIn(3, 2)
      Journey.start()
      fake.flush()
      assert.equal(2, jobs[1].n)
      assert.same({ 965, 966 }, current().quests)
      assert.equal(2, #env.errors)
    end)
  end)

  describe("fail-soft", function()
    it("costs nothing while no journey runs: no plan, no position read", function()
      load()
      local plans = ui.spy(ns.Journey, "plan")
      local maps = 0
      env.C_Map.GetBestMapForUnit = function() maps = maps + 1; return 1439 end
      for _, e in ipairs({ "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_CONTROL_GAINED",
          "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE", "PLAYER_ENTERING_WORLD" }) do
        ns.Events.dispatch(e, 4730)
      end
      fake.flush()
      assert.equal(0, plans.n)
      assert.equal(0, maps)
      assert.same({}, env.errors)
    end)

    it("without the map API or with secret answers it neither moves on nor errors", function()
      load()
      Journey.start()
      turnIn(965, 966, 4730)
      env.C_Map.GetBestMapForUnit = nil
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("boat", current().kind)
      env.C_Map.GetBestMapForUnit = function() return fake.SECRET end
      env.UnitOnTaxi = function() return fake.SECRET end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal("boat", current().kind)
      -- fix round 2: a readable map with a secret position is enough for a boat (its `to`)
      env.C_Map.GetBestMapForUnit = function() return 1432 end
      env.C_Map.GetPlayerMapPosition = function() return fake.SECRET end
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.equal("turnin", current().kind)
      ns.Events.dispatch("QUEST_TURNED_IN", fake.SECRET)
      assert.is_true(Journey.active())
      assert.same({}, env.errors)
    end)
  end)
end)
