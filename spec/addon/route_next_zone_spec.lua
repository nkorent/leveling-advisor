-- 0.9.0 Task 3: the route goes on past the zone. When the zone's route runs out (its plan has no
-- step left) or the zone ranking puts another zone first, the guide follows the next recommended
-- zone's route. Its plan, made away from the zone, starts with the travel steps the Turn-in route
-- uses (Journey.legs: "Take the boat to …", "Use your Hearthstone (…)"), each moving on when the
-- player lands (the Turn-in journey's rule); in the zone the plan is made again from there, once.
-- The fixture: Darkshore (1439) and Ashenvale (1440) on one continent (a walk), Loch Modan (1432)
-- across the sea by the boat from Auberdine (32, 44), which lands at Loch Modan's middle (50, 50).
-- Loch Modan's route is Filthy Paws (1081), picked up at 35, 47.
local ui = require("spec.helpers.ui")

local DARKSHORE, ASHENVALE, LOCH_MODAN, DUROTAR = 1439, 1440, 1432, 1411
-- every quest of the fixture's Darkshore
local DARKSHORE_QUESTS = { 965, 966, 967, 4762, 4763, 4730, 5061, 1000, 1275, 1199, 1486, 7001, 7002, 7003, 7005,
  7006, 7007, 7008 }

-- S18's druid with every Darkshore quest done, at x, y on mapID (Darkshore by default): Darkshore
-- has nothing left to rank.
local function cleared(x, y, mapID)
  local done = {}
  for _, id in ipairs(DARKSHORE_QUESTS) do done[id] = true end
  local s = ui.with("S18", { log = {}, completed = done })
  s.mapID, s.x, s.y = mapID or DARKSHORE, x or 38, y or 41
  return s
end

-- Ashenvale is not live: with Darkshore cleared, Loch Modan is the one zone to go to.
local function noAshenvale(data) data.zones[ASHENVALE].live = false end

describe("The route goes on past the zone (0.9.0 Task 3)", function()
  local ns, env, fake, A, Guide

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or ui.g18()
    -- the fixture's zones are a few hundred XP apart: ranked with a trip at Travel's own cost
    opts.tuning = opts.tuning or { ZONE_TRAVEL_WEIGHT = 1 }
    ns, env, fake = ui.load(opts)
    fake.flush()
    A, Guide = ns.Advisor, ns.UI.Guide
  end

  -- An advisor result for `state`, the frames after it run: the guide's target.
  local function result(state)
    fake.setState(state)
    fake.flush()
    return Guide.target()
  end

  -- The same, read by nothing: the route must go on without a reader (a paused guide reads none).
  local function quiet(state)
    fake.setState(state)
    fake.flush()
  end

  -- Counts the routes made for mapID (a plan made, or a comparison).
  local function routesOf(mapID)
    local spy = ui.spy(ns.Engine, "route")
    return function()
      local n = 0
      for _, c in ipairs(spy.calls) do
        if c[3] == mapID then n = n + 1 end
      end
      return n
    end
  end

  local function waypointAt(mapID, x, y)
    local wp = fake.waypoints[#fake.waypoints]
    assert.same({ mapID, x / 100, y / 100 }, { wp.uiMapID, wp.x, wp.y })
  end

  local function sectionTitle() return ns.UI.Section.frame.title:GetText() end
  local function nextLine(i)
    local fs = ns.UI.Section.frame.next[i]
    return fs and fake.visible(fs) and fs:GetText() or nil
  end

  describe("when the zone's route runs out", function()
    it("the top zone's route with no step left: the guide follows the next recommended zone's route", function()
      -- Darkshore stays first (pinned, its quests counted) but its route has nothing left
      load({ chardb = { settings = { guide = false } } })
      local route = ns.Engine.route
      ui.spy(ns.Engine, "route", function(db, state, mapID, ...)
        if mapID == DARKSHORE then return {} end
        return route(db, state, mapID, ...)
      end)
      assert.equal(DARKSHORE, ns.UI.Model.topZone(A.last.rec).mapID)
      Guide.setEnabled(true)
      fake.flush()
      local plan = A.routePlan()
      assert.equal(ASHENVALE, plan.mapID)
      assert.equal(plan, A.plan(ASHENVALE))
      -- walking is the way to Ashenvale: no ride, the target is its first step, in its zone
      assert.is_nil(A.leg(plan))
      local first = plan.steps[1]
      local t = Guide.target()
      local fx, fy = Guide.pointOf(first)
      assert.same({ ASHENVALE, fx, fy, first.actions[1][1], first.actions[1][2] },
        { t.mapID, t.x, t.y, t.questID, t.kind })
      waypointAt(ASHENVALE, fx, fy)
      -- the step names its zone: the section's place line
      assert.equal("Ashenvale", ns.UI.Section.frame.place:GetText())
      -- the book's "Your route" is the same plan
      assert.equal("Your route · Ashenvale", ns.UI.Model.topRoute(A.last.state, A.db).title)
      -- a walk is a trip too (the coordinator's ruling): Ashenvale holds the pin from the next
      -- result on, so the book's zone list agrees
      result(ui.g18())
      assert.equal(ASHENVALE, A.last.state.travelTo)
      assert.equal(ASHENVALE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(plan, A.routePlan())
      assert.same({}, env.errors)
    end)

    it("a walk to the next zone holds the pin until arrival: a zone crossed on foot does not take over", function()
      -- Loch Modan moved south of Ashenvale (one continent, no landmass: a walk), its quest worth
      -- going for; the way leads through Ashenvale, whose quests pin it while the player is there
      load({ patch = function(data)
        data.zones[DARKSHORE].links = { { to = ASHENVALE, kind = "walk", x = 45, y = 90, label = "walk south" } }
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
        data.quests[1081][17] = 40000
      end })
      result(cleared(38, 41))
      assert.equal(LOCH_MODAN, ns.UI.Model.topZone(A.last.rec).mapID)
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      assert.same({}, plan.legs)
      -- walking south through Ashenvale, on the way: Loch Modan stays first
      local t = result(cleared(24, 70, ASHENVALE))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.same({ LOCH_MODAN, 1081 }, { t.mapID, t.questID })
      result(cleared(22, 85, ASHENVALE))
      assert.equal(LOCH_MODAN, ns.UI.Model.topZone(A.last.rec).mapID)
      -- (without the trip, Ashenvale would be first there: the player's zone with its quests)
      local plain = ns.ZoneScore.rank(A.db, cleared(22, 85, ASHENVALE), ns.Candidates.build(A.db, cleared(22, 85, ASHENVALE)))
      assert.equal(ASHENVALE, plain[1].mapID)
      -- arrived: the trip ends
      result(cleared(36, 46, LOCH_MODAN))
      result(cleared(36, 47, LOCH_MODAN))
      assert.is_nil(A.last.state.travelTo)
      assert.same({}, env.errors)
    end)

    it("takes the boat from the Turn-in route's planner, then the zone's route on arrival, made once", function()
      load({ patch = noAshenvale })
      assert.equal(4763, Guide.target().questID)
      local loch = routesOf(LOCH_MODAN)
      -- the player turns in Darkshore's last quest: Loch Modan is the next zone
      local t = result(cleared(38, 41))
      assert.equal(LOCH_MODAN, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(1, loch())
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      -- the legs are Journey.legs' from where the player stands to the plan's first step
      assert.same(ns.Journey.legs(A.db, A.last.state, A.last.state, plan.steps[1], ns.TravelMemory.opts(A.db)), plan.legs)
      assert.same({ mapID = DARKSHORE, x = 32, y = 44, kind = "travel",
        travel = { kind = "boat", to = LOCH_MODAN, label = "Loch Modan" }, label = "Take the boat to Loch Modan",
        zone = LOCH_MODAN }, t)
      -- 1.14.0 (the owner, 2026-12-13: number 1 on the ride's start, number 2 what comes after
      -- it): the map's numbered route has the ride as a stop that leaves here and lands there, so
      -- its line goes to the landing and the next step is walked to from there
      local stops = ns.UI.JourneyMap.routeStops()
      assert.same({ 1, DARKSHORE, 32, 44, "boat" },
        { stops[1].number, stops[1].mapID, stops[1].x, stops[1].y, stops[1].kind })
      assert.same({ mapID = LOCH_MODAN, x = 50, y = 50 }, stops[1].arrive)
      assert.same({ 2, LOCH_MODAN }, { stops[2].number, stops[2].mapID })
      assert.is_nil(stops[2].kind)
      local pts = ns.UI.JourneyMap.points(LOCH_MODAN, stops, nil, A.db)
      assert.same({ 0.5, 0.5 }, { pts[1][1], pts[1][2] }) -- the landing, then step 2
      assert.is_true(#pts >= 2)
      waypointAt(DARKSHORE, 32, 44)
      assert.equal("Take the boat to Loch Modan", ui.boxModel(ns).title)
      assert.equal("Take the boat to Loch Modan", sectionTitle())
      -- "Next:" is the zone's first step, in the task box's words
      local route = ns.UI.Model.yourRoute(plan, A.last.state, A.db)
      assert.equal(route.steps[1].words or route.steps[1].title, nextLine(1))
      -- walking to the dock: the same step, no plan made
      assert.same(t, result(cleared(34, 43)))
      assert.equal(1, loch())
      -- the boat lands at Loch Modan's middle: the plan is made again from there, once
      local landed = result(cleared(50, 50, LOCH_MODAN))
      assert.equal(2, loch())
      local here = A.routePlan()
      assert.is_nil(A.leg(here))
      assert.same({ LOCH_MODAN, 35, 47, 1081, "pickup" }, { landed.mapID, landed.x, landed.y, landed.questID, landed.kind })
      waypointAt(LOCH_MODAN, 35, 47)
      assert.equal(here, A.routePlan())
      result(cleared(45, 48, LOCH_MODAN))
      result(cleared(40, 47, LOCH_MODAN))
      assert.equal(2, loch())
      assert.equal(here, A.routePlan())
      assert.same({}, env.errors)
    end)

    it("uses the Hearthstone when it wins: \"Use your Hearthstone (Thelsamar)\"", function()
      load({ patch = noAshenvale })
      ui.spy(ns.TravelMemory, "hearth", function()
        return { point = { mapID = LOCH_MODAN, x = 36, y = 46 }, name = "Thelsamar" }
      end)
      local loch = routesOf(LOCH_MODAN)
      local t = result(cleared(38, 41))
      assert.same({ DARKSHORE, 38, 41, "hearth", LOCH_MODAN }, { t.mapID, t.x, t.y, t.travel.kind, t.travel.to })
      assert.equal("Use your Hearthstone (Thelsamar)", t.label)
      assert.equal("Use your Hearthstone (Thelsamar)", sectionTitle())
      -- it lands at the inn, in the zone: the zone's route from there
      local landed = result(cleared(36, 46, LOCH_MODAN))
      assert.equal(2, loch())
      assert.same({ 1081, "pickup" }, { landed.questID, landed.kind })
      assert.same({}, env.errors)
    end)

    -- 0.9.0 Task 2e: the flight reads as the Turn-in route's: to the flight master it leaves from
    -- (the waypoint), then the flight; reaching the flight master is not the flight.
    it("flies there: \"Go to the flight master in Auberdine, Darkshore\", then \"Fly to Thelsamar, Loch Modan\"", function()
      -- Loch Modan moved onto Kalimdor far south-west of Darkshore, no boat: a walk or a flight
      load({ patch = function(data)
        noAshenvale(data)
        data.zones[DARKSHORE].links = { data.zones[DARKSHORE].links[1] }
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
      end })
      ui.spy(ns.TravelMemory, "flights", function()
        return { { nodeID = 26, name = "Auberdine, Darkshore", mapID = DARKSHORE, x = 36, y = 45 },
          { nodeID = 8, name = "Thelsamar, Loch Modan", mapID = LOCH_MODAN, x = 34, y = 50 } }
      end)
      local t = result(cleared(38, 41))
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      assert.same({ "flight", "Auberdine, Darkshore", "Thelsamar, Loch Modan" },
        { plan.legs[1].kind, plan.legs[1].departure, plan.legs[1].label })
      assert.equal(1, #plan.legs)
      assert.same({ DARKSHORE, 36, 45, "Go to the flight master in Auberdine, fly to Thelsamar" }, { t.mapID, t.x, t.y, t.label })
      waypointAt(DARKSHORE, 36, 45)
      assert.equal("Go to the flight master in Auberdine, Darkshore", sectionTitle())
      assert.equal("Fly to Thelsamar, Loch Modan", ns.UI.Section.frame.lines[1].text:GetText())
      -- at the flight master: the same step
      assert.same(t, result(cleared(36, 45)))
      -- on the taxi (1.3.0, the owner): the flight is taken; the guide points at the next point from
      -- the air, not at the town flown from
      env.UnitOnTaxi = function() return true end
      t = result(cleared(36, 45))
      assert.same({ 1081, "pickup" }, { t.questID, t.kind })
      assert.equal(2, plan.leg)
      env.UnitOnTaxi = nil
      -- landed at Thelsamar: the zone's route from there
      t = result(cleared(34, 50, LOCH_MODAN))
      assert.same({ 1081, "pickup" }, { t.questID, t.kind })
      assert.same({}, env.errors)
    end)

    it("follows its legs in order: each moves on when the player lands (the Turn-in journey's rule)", function()
      -- bound at Auberdine, the player in Durotar: the Hearthstone, then the boat
      load({ patch = noAshenvale })
      ui.spy(ns.TravelMemory, "hearth", function()
        return { point = { mapID = DARKSHORE, x = 33, y = 44 }, name = "Auberdine" }
      end)
      local loch = routesOf(LOCH_MODAN)
      local t = result(cleared(50, 50, DUROTAR))
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      assert.same({ "hearth", "boat" }, { plan.legs[1].kind, plan.legs[2].kind })
      assert.same({ DUROTAR, 50, 50, "Use your Hearthstone (Auberdine)" }, { t.mapID, t.x, t.y, t.label })
      -- "Next:" the boat, then the zone's first step
      assert.equal("Take the boat to Loch Modan", nextLine(1))
      local route = ns.UI.Model.yourRoute(plan, A.last.state, A.db)
      assert.equal(route.steps[1].words or route.steps[1].title, nextLine(2))
      -- still in Durotar: the same step
      assert.same(t, result(cleared(49, 50, DUROTAR)))
      -- landed at the inn in Darkshore: the boat is next, in the same plan
      t = result(cleared(33, 44))
      assert.equal(plan, A.routePlan())
      assert.same({ DARKSHORE, 32, 44, "Take the boat to Loch Modan" }, { t.mapID, t.x, t.y, t.label })
      assert.equal("Take the boat to Loch Modan", sectionTitle())
      assert.equal(route.steps[1].words or route.steps[1].title, nextLine(1))
      assert.equal(1, loch())
      -- the boat lands: the zone's route, made once
      t = result(cleared(50, 50, LOCH_MODAN))
      assert.same({ 1081, "pickup" }, { t.questID, t.kind })
      assert.equal(2, loch())
      assert.same({}, env.errors)
    end)

    it("riding the boat off its dock is on the way: the trip goes on (the reviewer's probe)", function()
      load({ patch = noAshenvale })
      local legs = ui.spy(ns.Journey, "legs")
      result(cleared(38, 41))
      local plan = A.routePlan()
      -- at the dock: the ride is boarded, and the guide points ahead, at where it lands
      local t = result(cleared(32.2, 44))
      assert.equal(1, plan.boarded)
      assert.same({ "Take the boat to Loch Modan", LOCH_MODAN, 50, 50 }, { t.label, t.mapID, t.x, t.y })
      waypointAt(LOCH_MODAN, 50, 50)
      local waypoints = #fake.waypoints
      -- the boat sails west on Darkshore's map, 2 results and more: no leg made again, no trip end,
      -- the waypoint never sent back to the dock
      result(cleared(28, 44))
      result(cleared(24, 44))
      t = result(cleared(20, 44))
      assert.equal(1, legs.n)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.same({ "Take the boat to Loch Modan", LOCH_MODAN, 50, 50 }, { t.label, t.mapID, t.x, t.y })
      assert.equal(waypoints, #fake.waypoints)
      -- it lands: the zone's route
      t = result(cleared(50, 50, LOCH_MODAN))
      assert.same({ 1081, "pickup" }, { t.questID, t.kind })
      assert.same({}, env.errors)
    end)

    it("a boat within one continent: along its dock-to-dock line it is ridden; off it on land, it is left", function()
      -- Loch Modan moved onto Kalimdor, south-west of Darkshore, a landmass only the boat reaches
      load({ patch = function(data)
        noAshenvale(data)
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
        data.zones[LOCH_MODAN].landmass, data.zones[LOCH_MODAN].swim = LOCH_MODAN, false
        data.zones[DARKSHORE].landmass = DARKSHORE
      end })
      local legs = ui.spy(ns.Journey, "legs")
      result(cleared(38, 41))
      local plan = A.routePlan()
      assert.same({ "boat" }, { plan.legs[1].kind })
      result(cleared(32.2, 44))
      assert.equal(1, plan.boarded)
      -- the line runs south-west from the dock (32, 44) to Loch Modan's middle: Darkshore at
      -- 25.6, 60.5 and Ashenvale at 32, 33 lie on it
      result(cleared(25.6, 60.5))
      result(cleared(32, 33, ASHENVALE))
      result(cleared(32.5, 34, ASHENVALE))
      assert.equal(1, legs.n)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      -- back on land at Gelkak's camp, off the line, 2 results: the ride was left
      result(cleared(55, 25))
      result(cleared(56, 26))
      assert.equal(2, legs.n)
      assert.same({}, env.errors)
    end)

    it("a ride boarded and not taken: past twice its ride time, walking off on land is noticed", function()
      load({ patch = noAshenvale })
      fake.useClock()
      local legs = ui.spy(ns.Journey, "legs")
      result(cleared(38, 41))
      local plan = A.routePlan()
      result(cleared(32.2, 44))
      assert.equal(1, plan.boarded)
      -- off inland, within twice the leg's seconds: still riding as far as the route can tell
      result(cleared(55, 25))
      result(cleared(56, 26))
      assert.equal(1, legs.n)
      -- past twice the boat's ride (Tuning.JOURNEY.LINK_S: Darkshore to Loch Modan crosses the
      -- sea, the data has no line there): off the way on 2 results, the legs from there
      fake.advance(2 * ns.Tuning.JOURNEY.LINK_S.boat + 1)
      result(cleared(55, 25))
      result(cleared(56, 26))
      assert.equal(2, legs.n)
      assert.same({}, env.errors)
    end)

    it("a pause, results meanwhile, and continue: the trip goes on (the guide does not read it)", function()
      load({ patch = noAshenvale })
      ui.spy(ns.TravelMemory, "hearth", function()
        return { point = { mapID = DARKSHORE, x = 33, y = 44 }, name = "Auberdine" }
      end)
      result(cleared(50, 50, DUROTAR))
      result(cleared(33, 44)) -- the stone landed at the inn: the boat is next
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      Guide.pause()
      quiet(cleared(33, 43.5))
      quiet(cleared(32.8, 43.8))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      Guide.continue()
      fake.flush()
      local t = Guide.target()
      assert.same({ "Take the boat to Loch Modan", LOCH_MODAN }, { t.label, A.routePlan().mapID })
      -- the guide off: the route stays where it was, and the trip with it
      Guide.setEnabled(false)
      quiet(cleared(32.8, 43.9))
      quiet(cleared(32.7, 43.9))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.same({}, env.errors)
    end)

    -- The coordinator's ruling (re-review Minor 1): a running Turn-in route is a pause of the trip.
    it("a Turn-in route mid-trip, then Resume leveling guide: the trip goes on, its legs from there", function()
      load({ patch = noAshenvale })
      result(cleared(38, 41))
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      -- Marine Tidehunter's 4730 done, its turn-in at 37, 44 (Darkshore): the Turn-in route
      local s = cleared(37.5, 43)
      s.log, s.completed[4730] = { [4730] = { complete = true } }, nil
      result(s)
      assert.is_true((ns.UI.Journey.start()))
      local legs = ui.spy(ns.Journey, "legs")
      -- results while it runs, off any line to the dock (Gelkak's camp, then the south-east): no
      -- off-route result counts, no leg is made again, the trip stays
      for _, p in ipairs({ { 55, 25 }, { 56, 26 }, { 70, 60 }, { 71, 61 } }) do
        quiet(cleared(p[1], p[2]))
        assert.equal(LOCH_MODAN, A.last.state.travelTo, p[1] .. "," .. p[2])
      end
      assert.equal(0, legs.n)
      ns.UI.Guide.resumeLeveling()
      fake.flush()
      -- the route's legs made again from where the player stands, to the same zone, the trip kept
      assert.equal(1, legs.n)
      assert.equal(plan, A.routePlan())
      assert.same({ DARKSHORE, 71, 61 }, { plan.legSpot.mapID, plan.legSpot.x, plan.legSpot.y })
      local t = Guide.target()
      assert.same({ "Take the boat to Loch Modan", DARKSHORE, 32, 44 }, { t.label, t.mapID, t.x, t.y })
      result(cleared(70, 60))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.same({}, env.errors)
    end)

    -- The re-review's Minor 2: no result saw the player at the dock (the guide was paused there).
    it("continued at sea after the dock, with no result there: the ride counts as boarded", function()
      load({ patch = noAshenvale })
      local legs = ui.spy(ns.Journey, "legs")
      result(cleared(38, 41))
      local plan = A.routePlan()
      Guide.pause()
      -- the player walked to the dock and sailed: the next result is at sea on Darkshore's map
      quiet(cleared(26, 44))
      Guide.continue()
      fake.flush()
      assert.equal(1, legs.n)
      assert.equal(1, plan.boarded)
      local t = Guide.target()
      assert.same({ "Take the boat to Loch Modan", LOCH_MODAN, 50, 50 }, { t.label, t.mapID, t.x, t.y })
      for _, x in ipairs({ 22, 18, 14 }) do
        t = result(cleared(x, 44))
        assert.equal(LOCH_MODAN, A.last.state.travelTo, "at " .. x)
        assert.same({ LOCH_MODAN, 50, 50 }, { t.mapID, t.x, t.y })
      end
      assert.equal(1, legs.n)
      assert.same({}, env.errors)
    end)

    it("turned on at sea, past the dock on the way into it: the ride counts as boarded", function()
      load({ patch = noAshenvale, chardb = { settings = { guide = false } } })
      Guide.setEnabled(true)
      result(cleared(38, 41))
      local plan = A.routePlan()
      Guide.setEnabled(false)
      quiet(cleared(27, 44))
      local legs = ui.spy(ns.Journey, "legs")
      Guide.setEnabled(true)
      fake.flush()
      assert.equal(0, legs.n)
      assert.equal(1, plan.boarded)
      assert.equal(LOCH_MODAN, Guide.target().mapID)
      result(cleared(23, 44))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(0, legs.n)
      assert.same({}, env.errors)
    end)

    it("within one continent: continued on the dock-to-dock line past the dock counts as boarded", function()
      load({ patch = function(data)
        noAshenvale(data)
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
        data.zones[LOCH_MODAN].landmass, data.zones[LOCH_MODAN].swim = LOCH_MODAN, false
        data.zones[DARKSHORE].landmass = DARKSHORE
      end })
      result(cleared(38, 41))
      local plan = A.routePlan()
      local legs = ui.spy(ns.Journey, "legs")
      Guide.pause()
      quiet(cleared(25.6, 60.5)) -- on the line south-west of the dock (32, 44)
      Guide.continue()
      fake.flush()
      assert.equal(0, legs.n)
      assert.equal(1, plan.boarded)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.same({}, env.errors)
    end)

    -- The re-review's Minor 3: no legs planned from mid-air.
    it("continued on a flight: its legs wait for the landing", function()
      load({ patch = noAshenvale })
      result(cleared(38, 41))
      local plan = A.routePlan()
      Guide.pause()
      local legs = ui.spy(ns.Journey, "legs")
      env.UnitOnTaxi = function() return true end
      quiet(cleared(50, 20))
      Guide.continue()
      fake.flush()
      result(cleared(52, 22))
      assert.equal(0, legs.n)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      -- landed: the legs from there, once
      env.UnitOnTaxi = nil
      result(cleared(36, 43))
      assert.equal(1, legs.n)
      assert.same({ DARKSHORE, 36, 43 }, { plan.legSpot.mapID, plan.legSpot.x, plan.legSpot.y })
      result(cleared(35, 43))
      assert.equal(1, legs.n)
      assert.same({}, env.errors)
    end)

    it("off the way its legs lead on 2 results in a row (not in the air): the legs from there, once", function()
      load({ patch = noAshenvale })
      local legs = ui.spy(ns.Journey, "legs")
      result(cleared(38, 41))
      local plan = A.routePlan()
      assert.equal(1, legs.n)
      -- one result in Ashenvale and back: nothing
      result(cleared(40, 10, ASHENVALE))
      result(cleared(36, 43))
      assert.equal(1, legs.n)
      -- flying over Ashenvale: nothing
      env.UnitOnTaxi = function() return true end
      result(cleared(40, 10, ASHENVALE))
      result(cleared(42, 12, ASHENVALE))
      assert.equal(1, legs.n)
      env.UnitOnTaxi = nil
      -- on the trip Loch Modan is pinned (state.travelTo)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      -- in Ashenvale on 2 results: its legs from there, once; the plan stays, and so does the trip
      -- (1.2.0: the route keeps its zone, Loch Modan still pinned first)
      result(cleared(40, 10, ASHENVALE))
      assert.equal(1, legs.n)
      local t = result(cleared(41, 11, ASHENVALE))
      assert.equal(2, legs.n)
      assert.equal(plan, A.routePlan())
      assert.equal(ASHENVALE, plan.legFrom)
      assert.same({ DARKSHORE, 32, 44, "boat" }, { t.mapID, t.x, t.y, t.travel.kind })
      for _, y in ipairs({ 12, 13 }) do
        result(cleared(41, y, ASHENVALE))
        assert.equal(LOCH_MODAN, A.last.state.travelTo)
        assert.equal(LOCH_MODAN, A.last.rec.zones[1].mapID)
      end
      assert.equal(2, legs.n)
      -- in Darkshore again, but far off the way to the dock (Gelkak's camp): the same, once
      result(cleared(55, 25))
      result(cleared(56, 26))
      assert.equal(3, legs.n)
      result(cleared(56, 27))
      assert.equal(3, legs.n)
      assert.same({}, env.errors)
    end)

    it("pins the zone on the trip, until the player arrives there", function()
      load({ patch = noAshenvale })
      ui.spy(ns.TravelMemory, "hearth", function()
        return { point = { mapID = DARKSHORE, x = 33, y = 44 }, name = "Auberdine" }
      end)
      -- the trip starts with the result the route leads on: until then Darkshore, the zone the
      -- route was on, is the one pinned (it has nothing left to rank)
      result(cleared(50, 50, DUROTAR))
      assert.equal(DARKSHORE, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      result(cleared(49, 50, DUROTAR))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, A.last.rec.zones[1].mapID)
      result(cleared(33, 44))
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      -- landed: the zone the player stands in is no trip's
      result(cleared(50, 50, LOCH_MODAN))
      assert.is_nil(A.last.state.travelTo)
      result(cleared(45, 48, LOCH_MODAN))
      assert.is_nil(A.last.state.travelTo)
      assert.same({}, env.errors)
    end)

    it("leaving the zone mid-route: after 2 results away, its legs lead back", function()
      -- a boat back from Loch Modan, whose quest is done
      load({ patch = function(data)
        noAshenvale(data)
        data.zones[LOCH_MODAN].links = { { to = DARKSHORE, kind = "boat", x = 50, y = 50, label = "boat to Darkshore" } }
      end })
      local p = A.routePlan()
      assert.equal(DARKSHORE, p.mapID)
      assert.is_nil(p.legs)
      -- the boat to Loch Modan: Darkshore is still first; one result there is no way off yet
      local away = ui.g18(nil, { [1081] = true })
      away.mapID, away.x, away.y = LOCH_MODAN, 50, 50
      local t = result(away)
      assert.equal(p, A.routePlan())
      assert.equal(DARKSHORE, t.mapID)
      -- the second: its route now starts with the boat back
      t = result(away)
      assert.equal(p, A.routePlan())
      assert.same({ LOCH_MODAN, 50, 50, "boat", DARKSHORE }, { t.mapID, t.x, t.y, t.travel.kind, t.travel.to })
      -- back in Darkshore: made again from there, once
      local routes = routesOf(DARKSHORE)
      t = result(ui.g18(nil, { [1081] = true }))
      assert.equal(1, routes())
      assert.same({ DARKSHORE, 4763 }, { t.mapID, t.questID })
      assert.same({}, env.errors)
    end)
  end)

  describe("a zone re-rank mid-way", function()
    -- G18 with most of Darkshore done (its breadcrumb 7006 too) and nothing of it in the log, at
    -- 55, 25: one quest left to pick up there (966), so Ashenvale ranks first
    local function mostlyDone(x, y)
      local s = ui.g18(nil, { [4763] = true, [7003] = true, [1000] = true, [7006] = true })
      s.log, s.x, s.y = {}, x or 55, y or 25
      return s
    end

    it("follows the new top zone with one plan made, and stays on it on the next results", function()
      load()
      local first = Guide.target()
      assert.same({ DARKSHORE, 4763 }, { first.mapID, first.questID })
      local ash = routesOf(ASHENVALE)
      local t = result(mostlyDone())
      assert.equal(ASHENVALE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(1, ash())
      local plan = A.routePlan()
      assert.equal(ASHENVALE, plan.mapID)
      assert.same({ ASHENVALE, Guide.pointOf(plan.steps[1]) }, { t.mapID, t.x, t.y })
      -- the next results: no flapping, no plan made
      for i = 1, 3 do
        assert.same(t, result(mostlyDone(55 + i, 25)))
        assert.equal(plan, A.routePlan())
      end
      assert.equal(1, ash())
      assert.same({}, env.errors)
    end)

    it("makes the new zone's plan again once when it was made earlier from elsewhere", function()
      load()
      -- the book's Ashenvale page at Auberdine
      local earlier = A.plan(ASHENVALE)
      fake.flush()
      result(mostlyDone())
      local plan = A.routePlan()
      assert.are_not.equal(earlier, plan)
      assert.equal(ASHENVALE, plan.mapID)
      -- (966 leaving the log made Ashenvale's plan compare its quests too: same quests, kept)
      local ash = routesOf(ASHENVALE)
      result(mostlyDone(56, 26))
      assert.equal(plan, A.routePlan())
      assert.equal(0, ash())
      assert.same({}, env.errors)
    end)
  end)

  -- The coordinator's amended rule: when the top zone moves away while the player is still in the
  -- zone the route went on in, its plan finishes the quests in their log first (their objectives
  -- and turn-ins) and drops the pickups not taken yet; the route goes on once none is left.
  describe("finishing the zone's quests in the log before leaving", function()
    -- G18 with 4763, Either Way and The Lost Mine done, at The Tower of Althalaxx (55, 25): 966
    -- in the log is Darkshore's one quest left, so Ashenvale ranks first
    local function towerLeft(x, y, log, done)
      local s = ui.g18(log, done)
      for _, id in ipairs({ 4763, 7003, 1000 }) do s.completed[id] = true end
      s.x, s.y = x or 55, y or 25
      return s
    end

    local function actionsOf(plan)
      local out = {}
      for _, step in ipairs(plan.steps) do
        for _, a in ipairs(step.actions) do out[#out + 1] = a[1] .. ":" .. a[2] end
      end
      return out
    end

    it("keeps a log quest's objective and turn-in, drops the pickups not taken, then goes on", function()
      load()
      local p = A.routePlan()
      assert.equal(DARKSHORE, p.mapID)
      -- 967 (after 966) is in the plan: its pickup, objective and turn-in
      local before = table.concat(actionsOf(p), " ")
      assert.truthy(before:find("967:pickup", 1, true))
      local t = result(towerLeft())
      assert.equal(ASHENVALE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(p, A.routePlan())
      assert.is_true(p.finishing)
      assert.same({ "966:objective", "966:turnin" }, actionsOf(p))
      assert.same({ DARKSHORE, 966, "objective" }, { t.mapID, t.questID, t.kind })
      assert.equal("Your route · Darkshore", ns.UI.Model.topRoute(A.last.state, A.db).title)
      -- the objective done: its turn-in at Gelkak Gyromast
      t = result(towerLeft(56, 26, { [966] = { complete = true } }))
      assert.same({ DARKSHORE, 966, "turnin" }, { t.mapID, t.questID, t.kind })
      -- handed in: nothing of Darkshore in the log, the route goes on in Ashenvale
      local s = towerLeft(55, 24.9)
      s.log, s.completed[966] = {}, true
      t = result(s)
      local ash = A.routePlan()
      assert.equal(ASHENVALE, ash.mapID)
      assert.same({ ASHENVALE, Guide.pointOf(ash.steps[1]) }, { t.mapID, t.x, t.y })
      -- Darkshore's plan is made again in full when it is read again
      assert.are_not.equal(p, A.plan(DARKSHORE))
      assert.same({}, env.errors)
    end)

    it("a stray result away keeps finishing; 2 results away the route goes on; back, it stays", function()
      load()
      local t = result(towerLeft(50, 50))
      assert.same({ DARKSHORE, 966 }, { t.mapID, t.questID })
      local function ashenvale(x, y)
        local s = towerLeft(x, y)
        s.mapID = ASHENVALE
        return s
      end
      -- one result over the border and back: still finishing 966
      t = result(ashenvale(40, 10))
      assert.same({ DARKSHORE, 966 }, { t.mapID, t.questID })
      assert.is_true(A.routePlan().finishing)
      t = result(towerLeft(55, 25))
      assert.same({ DARKSHORE, 966 }, { t.mapID, t.questID })
      -- 2 results away (2c's away count): the route goes on in Ashenvale
      result(ashenvale(40, 10))
      t = result(ashenvale(41, 11))
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.equal(ASHENVALE, t.mapID)
      -- back at the Tower with 966 still in the log: the route stays on Ashenvale (1.2.0, the owner's
      -- rule: a zone the route went on from is let go, and only the zone prompt takes the route
      -- back; Darkshore, with one quest, asks nothing)
      result(towerLeft(55, 25))
      t = result(towerLeft(55, 25.1))
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.is_nil(ns.Plan.route.finish)
      assert.equal(ASHENVALE, t.mapID)
      assert.is_nil(ns.Plan.question())
      assert.same({}, env.errors)
    end)

    -- 1.2.0 (the coordinator's ruling on the owner's rule): while a zone is being finished the zone
    -- the route goes on to holds the pin, so the zone counting enough again takes the route back
    -- only through "Stay here?"; Stay here makes its whole route again from where the player stands.
    it("its zone counting enough again asks Stay here?; Stay here makes its whole route again", function()
      load()
      local p = A.routePlan()
      result(towerLeft())
      assert.is_true(A.routePlan().finishing)
      -- Either Way not done after all (a state from before): Darkshore counts enough again
      result(ui.g18())
      assert.equal(ASHENVALE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(p, A.routePlan())
      assert.is_true(p.finishing)
      local f = ns.ZonePrompt.frame()
      assert.matches("^Darkshore has %d+ quests for your level now%. Stay here%?$", f.text:GetText())
      fake.click(f.yes)
      local full = A.routePlan()
      assert.equal(DARKSHORE, full.mapID)
      assert.is_nil(full.finishing)
      assert.are_not.equal(p, full)
      result(ui.g18())
      assert.equal(DARKSHORE, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.equal(full, A.routePlan())
      assert.same({}, env.errors)
    end)
  end)

  describe("fail-soft", function()
    it("with no way there (the other faction's zeppelin only), the guide points at the zone's step as before", function()
      load({ patch = function(data)
        noAshenvale(data)
        data.zones[DARKSHORE].links = { { to = ASHENVALE, kind = "walk", x = 45, y = 90, label = "walk south" } }
        data.zones[ASHENVALE].live = true
        for id, q in pairs(data.quests) do
          if q[8] == ASHENVALE then data.quests[id] = nil end
        end
      end })
      local t = result(cleared(38, 41))
      local plan = A.routePlan()
      assert.equal(LOCH_MODAN, plan.mapID)
      assert.is_nil(plan.legs)
      assert.same({ LOCH_MODAN, 35, 47, 1081, "pickup" }, { t.mapID, t.x, t.y, t.questID, t.kind })
      assert.same({}, env.errors)
    end)

    it("without flight points, a bind spot or a readable Hearthstone the legs skip them (the boat is taken)", function()
      load({ patch = noAshenvale })
      ui.spy(ns.TravelMemory, "flights", function() error("no taxi map") end)
      ui.spy(ns.TravelMemory, "hearth", function() error("no cooldown") end)
      ui.spy(ns.TravelMemory, "speed", function() error("no speed") end)
      local t = result(cleared(38, 41))
      assert.same({ "travel", "boat" }, { t.kind, t.travel.kind })
      assert.same({}, env.errors)
    end)

    it("a leg planner that breaks is reported, and the guide points at the zone's step", function()
      load({ patch = noAshenvale })
      ui.spy(ns.Journey, "legs", function() error("broken legs") end)
      local t = result(cleared(38, 41))
      assert.same({ LOCH_MODAN, 1081, "pickup" }, { t.mapID, t.questID, t.kind })
      assert.equal(1, #env.errors)
      assert.matches("broken legs", tostring(env.errors[1]))
    end)
  end)

  describe("an update loaded with a /reload only (Core/Plan*.lua are new in 0.9.0)", function()
    it("has no route until the client restarts, and raises no error", function()
      ns, env, fake = ui.withoutFiles({ "Core/PlanRules.lua", "Core/PlanLegs.lua", "Core/Plan.lua", "Core/PlanRoute.lua" }, ui.load, { state = ui.g18() })
      fake.flush()
      A, Guide = ns.Advisor, ns.UI.Guide
      assert.is_nil(ns.Plan)
      assert.is_nil(Guide.target())
      assert.is_nil(ns.UI.Model.topRoute(A.last.state, A.db))
      fake.setState(cleared(38, 41))
      fake.flush()
      ns.UI.open()
      fake.flush()
      assert.same({}, env.errors)
    end)
  end)

  -- 1.1.1 (the owner: "it recommended going elsewhere for 8 quests instead of Tanaris", "very
  -- confusing"): when the route leads out of the zone the player is in, one dimmed line under the
  -- step says why: the zone counts fewer than Tuning.HERE_MIN_QUESTS quests for their level
  -- (ZoneScore's `here`, once per result), with the level its later quests turn yellow at when
  -- that is at most Tuning.MORE_AT_LEVELS away. A tooltip says the rule.
  describe("why the guide leaves the zone (1.1.1)", function()
    local TIP = "The guide keeps you in your zone while 2 or more of its quests are yellow or green for you. "
      .. "With fewer, it takes you where you get the most XP."

    local function why()
      -- the line is the leaving reason while its tooltip's area shows (1.12.0: else it says why the
      -- step comes now)
      local fs, hit = ns.UI.Section.frame.why, ns.UI.Section.frame.whyHit
      return fake.visible(fs) and hit:IsShown() and fs:GetText() or nil
    end

    -- Darkshore with 967 (Sentinel's quest after 966) left, and 8301, an orange copy of it
    -- (level 21: yellow at 19); Loch Modan's quest worth the boat
    local function oneLeft(data)
      noAshenvale(data)
      local q = data.quests
      q[8301] = { unpack(q[967]) }
      q[8301][19], q[8301][6], q[8301][17] = nil, 21, 5001
      q[1081][17] = 40000
    end

    it("the boat out of a zone with no quest left: \"Darkshore: no quests left for your level\"", function()
      load({ patch = noAshenvale })
      result(cleared(38, 41))
      assert.equal("Take the boat to Loch Modan", ns.UI.Section.frame.title:GetText())
      assert.equal("Darkshore: no quests left for your level", why())
      -- under the place line, inside the block
      local f = ns.UI.Section.frame
      assert.is_true(select(5, f.why:GetPoint(1)) < select(5, f.place:GetPoint(1)))
      -- its tooltip says the rule
      fake.enter(f.whyHit)
      assert.equal(TIP, fake.tooltip.lines[1][1])
      fake.leave(f.whyHit)
      assert.same({}, env.errors)
    end)

    it("one quest left, later ones yellow at 19: \"only 1 quest left for your level, more at level 19\"", function()
      load({ patch = oneLeft })
      local s = cleared(38, 41)
      s.completed[967] = nil
      result(s)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({ mapID = DARKSHORE, quests = 1, moreAt = 19 }, A.last.rec.here)
      assert.equal("Darkshore: only 1 quest left for your level, more at level 19", why())
      assert.same({}, env.errors)
    end)

    it("no line in the route's zone, with the guide paused, or behind a Turn-in route", function()
      load({ patch = noAshenvale })
      result(cleared(38, 41))
      assert.is_not_nil(why())
      Guide.pause()
      fake.flush()
      assert.is_nil(why())
      Guide.continue()
      fake.flush()
      assert.is_not_nil(why())
      -- Marine Tidehunter's 4730 done, its turn-in in Darkshore: the Turn-in route's step
      local s = cleared(37.5, 43)
      s.log, s.completed[4730] = { [4730] = { complete = true } }, nil
      result(s)
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      assert.is_nil(why())
      ns.UI.Guide.resumeLeveling()
      fake.flush()
      result(cleared(38, 41))
      assert.is_not_nil(why())
      -- landed in Loch Modan, the route's zone
      result(cleared(50, 50, LOCH_MODAN))
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(why())
      assert.same({}, env.errors)
    end)

    it("a walk: the line until the zone on the way counts enough quests, none in the other faction's zone", function()
      load({ patch = function(data)
        data.zones[DARKSHORE].links = { { to = ASHENVALE, kind = "walk", x = 45, y = 90, label = "walk south" } }
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
        data.quests[1081][17] = 40000
      end })
      result(cleared(38, 41))
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.equal("Darkshore: no quests left for your level", why())
      -- through Ashenvale, whose quests fit the player: the trip's pin, not the quests, leads on
      result(cleared(24, 70, ASHENVALE))
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_true(A.last.rec.here.quests >= 2)
      assert.is_nil(why())
      -- Durotar is the Horde's: no leveling zone of this Night Elf's
      result(cleared(50, 50, DUROTAR))
      assert.is_nil(A.last.rec.here)
      assert.is_nil(why())
      assert.same({}, env.errors)
    end)
  end)

  describe("the guide on a leg", function()
    it("/advisor guide names the next zone", function()
      load({ patch = noAshenvale })
      result(cleared(38, 41))
      assert.matches("^Guide: on — next: Take the boat to Loch Modan %(Next zone — Loch Modan%), Darkshore",
        Guide.describe())
    end)

    it("asks for a result when the player lands (off the taxi, a new subzone), only while on a leg", function()
      load({ patch = noAshenvale })
      -- a result reads the player's state once
      local computes = ui.spy(ns.Adapter, "snapshot")
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      ns.Events.dispatch("ZONE_CHANGED")
      fake.flush()
      assert.equal(0, computes.n)
      result(cleared(38, 41))
      computes = ui.spy(ns.Adapter, "snapshot")
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      fake.flush()
      assert.equal(1, computes.n)
      ns.Events.dispatch("ZONE_CHANGED_INDOORS")
      fake.flush()
      assert.equal(2, computes.n)
      assert.same({}, env.errors)
    end)
  end)
end)
