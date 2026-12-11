-- 1.2.0 Task 2: the guide asks before its route changes zone (the owner, 2026-12-03: "you switched
-- zone, should we adjust your leveling advisor?"; his rule: the route's zone never changes on its
-- own when the player changes zone or level). Core/PlanRoute.lua keeps the route's zone and makes
-- the question; UI/ZonePrompt.lua asks it in our own window.
-- The fixture: Darkshore (1439) cleared, Loch Modan (1432) across the sea by the boat from
-- Auberdine (32, 44) with its quest (1081) worth the trip, Ashenvale (1440) south of Darkshore with
-- quests for the S18 druid. The route is committed to Loch Modan (the owner's Hinterlands); the
-- player lands in Ashenvale (his Feralas) instead. The level up runs on the shipped data: the owner's
-- Horde character in Tanaris at 46 (spec/addon/horde_tanaris_real_spec.lua), a level later.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local DARKSHORE, ASHENVALE, LOCH_MODAN = 1439, 1440, 1432
local DARKSHORE_QUESTS = { 965, 966, 967, 4762, 4763, 4730, 5061, 1000, 1275, 1199, 1486, 7001, 7002, 7003, 7005,
  7006, 7007, 7008 }
local ASK = "You're in Ashenvale now. Plan your route here?"
local YES_TIP = "Plans your route in this zone from where you stand."
local NO_TIP = "Keeps your route. You are not asked again until you leave this zone and come back."

-- S18's druid with every Darkshore quest done, at x, y on mapID (Darkshore by default).
local function cleared(x, y, mapID, log)
  local done = {}
  for _, id in ipairs(DARKSHORE_QUESTS) do done[id] = true end
  local s = ui.with("S18", { log = log or {}, completed = done })
  s.mapID, s.x, s.y = mapID or DARKSHORE, x or 38, y or 41
  return s
end

-- Loch Modan's quest worth the boat: the route leaves cleared Darkshore for it, not for Ashenvale.
local function worthTheBoat(data) data.quests[1081][17] = 40000 end

describe("The zone prompt (1.2.0)", function()
  local ns, env, fake, A, Guide, P, shows

  local function load(opts)
    opts = opts or {}
    opts.patch = opts.patch or worthTheBoat
    opts.state = opts.state or cleared()
    ns, env, fake = ui.load(opts)
    fake.flush()
    A, Guide, P = ns.Advisor, ns.UI.Guide, ns.Plan
    shows = ui.spy(ns.UI.Style, "showDialog")
  end

  -- A result for `state`, the frames after it run: the guide's target.
  local function result(state)
    fake.setState(state)
    fake.flush()
    return Guide.target()
  end

  local function window() return ns.ZonePrompt.frame() end
  -- The prompt's text while its window shows, else nil.
  local function asked()
    local f = window()
    return f and fake.visible(f) and f.text:GetText() or nil
  end
  -- How many times the prompt's window was put up (Style.showDialog on it).
  local function shown()
    local n = 0
    for _, c in ipairs(shows.calls) do
      if c[1] == window() then n = n + 1 end
    end
    return n
  end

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

  -- The route committed to Loch Modan (the boat from Auberdine), then the player lands in Ashenvale.
  local function landInAshenvale()
    result(cleared(38, 41))
    local plan = A.routePlan()
    assert.equal(LOCH_MODAN, plan.mapID)
    assert.equal("boat", plan.legs[1].kind)
    -- the question shows on the second result there (a step over a border is no entry)
    result(cleared(24, 70, ASHENVALE))
    result(cleared(24, 70, ASHENVALE))
    return plan
  end

  describe("a zone change", function()
    it("committed to Loch Modan, landing in Ashenvale (2 or more quests): no re-plan, one prompt", function()
      load()
      result(cleared(38, 41))
      local plan = A.routePlan()
      local ash, loch = routesOf(ASHENVALE), routesOf(LOCH_MODAN)
      result(cleared(24, 70, ASHENVALE))
      assert.is_nil(asked()) -- one result is no entry yet
      result(cleared(24, 70, ASHENVALE))
      assert.is_true(A.last.rec.here.quests >= ns.Tuning.HERE_MIN_QUESTS)
      -- the route keeps its zone: Loch Modan pinned first, the same plan, none made
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, A.last.rec.zones[1].mapID)
      assert.equal(plan, A.routePlan())
      assert.same({ 0, 0 }, { ash(), loch() })
      -- the prompt: our own window, near the top centre, with the two buttons and their tooltips
      assert.equal(ASK, asked())
      local f = window()
      assert.equal("LevelingAdvisorZonePromptFrame", f:GetName())
      assert.same({ "TOP", env.UIParent, "TOP", 0, -40 }, { f:GetPoint(1) })
      assert.same({ "Plan here", "Keep my route" }, { f.yes:GetText(), f.no:GetText() })
      fake.enter(f.yes)
      assert.same({ "Plan here", YES_TIP }, { fake.tooltip.lines[1][1], fake.tooltip.lines[2][1] })
      fake.leave(f.yes)
      fake.enter(f.no)
      assert.same({ "Keep my route", NO_TIP }, { fake.tooltip.lines[1][1], fake.tooltip.lines[2][1] })
      fake.leave(f.no)
      local listed = false
      for _, name in ipairs(env.UISpecialFrames) do listed = listed or name == f:GetName() end
      assert.is_true(listed)
      -- the next results there: the same prompt, up once; still no re-plan of the route's zone
      result(cleared(24, 71, ASHENVALE))
      result(cleared(25, 72, ASHENVALE))
      assert.equal(ASK, asked())
      assert.equal(1, shown())
      assert.equal(plan, A.routePlan())
      assert.equal(LOCH_MODAN, A.last.rec.zones[1].mapID)
      assert.equal(0, ash())
      assert.same({}, env.errors)
    end)

    it("Plan here: the route is Ashenvale's, from where the player stands", function()
      load()
      landInAshenvale()
      fake.click(window().yes)
      assert.is_nil(asked())
      assert.is_nil(P.question())
      local plan = A.routePlan()
      assert.equal(ASHENVALE, plan.mapID)
      assert.same({ ASHENVALE, 24, 70 }, { plan.origin.mapID, plan.origin.x, plan.origin.y })
      local t = Guide.target()
      assert.same({ ASHENVALE, Guide.pointOf(plan.steps[1]) }, { t.mapID, t.x, t.y })
      -- it holds: the next results keep it, ask nothing, pin nothing
      result(cleared(24.5, 70.5, ASHENVALE))
      result(cleared(25, 71, ASHENVALE))
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.is_nil(A.last.state.travelTo)
      assert.is_nil(asked())
      assert.equal(1, shown())
      assert.same({}, env.errors)
    end)

    it("Keep my route: the route stays; asked again only after leaving Ashenvale and coming back", function()
      load()
      local plan = landInAshenvale()
      fake.click(window().no)
      assert.is_nil(asked())
      assert.is_nil(P.question())
      -- the guide leads on to Loch Modan, from Ashenvale once off its way on 2 results
      for _, p in ipairs({ { 24, 71 }, { 25, 72 }, { 26, 73 } }) do result(cleared(p[1], p[2], ASHENVALE)) end
      assert.equal(plan, A.routePlan())
      assert.equal(LOCH_MODAN, A.last.rec.zones[1].mapID)
      assert.equal(ASHENVALE, plan.legFrom)
      assert.is_nil(asked())
      assert.equal(1, shown())
      -- to Darkshore, far off the way (Gelkak's camp), and back into Ashenvale: asked again
      result(cleared(55, 25))
      result(cleared(56, 26))
      assert.is_nil(asked())
      result(cleared(24, 70, ASHENVALE))
      assert.is_nil(asked())
      result(cleared(24, 70.5, ASHENVALE))
      assert.equal(ASK, asked())
      assert.equal(2, shown())
      assert.equal(plan, A.routePlan())
      assert.same({}, env.errors)
    end)

    it("Escape closes it, which keeps the route", function()
      load()
      local plan = landInAshenvale()
      window():Hide() -- as the client's CloseSpecialWindows does
      assert.is_nil(P.question())
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(asked())
      assert.equal(plan, A.routePlan())
      assert.same({}, env.errors)
    end)

    -- 1.2.0 integration: Escape at the tour's step 8 ends the tour, whose card is listed in
    -- UISpecialFrames before the prompt here (the tour ran before the question was first asked).
    -- The question waiting behind the demo is not the one Escape closes: it is not declined.
    it("Escape at the tour's step 8 ends the tour and keeps a question waiting behind the demo", function()
      load()
      ns.Tour.start(1)
      landInAshenvale()
      assert.equal(ASK, asked())
      ns.Tour.start(8)
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      -- as the client's CloseSpecialWindows does: each listed frame, in order, hidden if shown then
      for _, name in ipairs(env.UISpecialFrames) do
        local f = env[name]
        if f and f:IsShown() then f:Hide() end
      end
      fake.flush()
      assert.is_false(ns.Tour.active())
      assert.is_not_nil(P.question())
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)

    it("no prompt in a zone on the planned way: a walk through Ashenvale", function()
      -- Loch Modan moved south of Ashenvale (one continent: a walk), the way through Ashenvale
      load({ patch = function(data)
        worthTheBoat(data)
        data.zones[DARKSHORE].links = { { to = ASHENVALE, kind = "walk", x = 45, y = 90, label = "walk south" } }
        data.zones[LOCH_MODAN].continent = 1414
        data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
      end })
      result(cleared(38, 41))
      assert.same({}, A.routePlan().legs)
      result(cleared(24, 70, ASHENVALE))
      result(cleared(22, 85, ASHENVALE))
      assert.is_true(A.last.rec.here.quests >= ns.Tuning.HERE_MIN_QUESTS)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.is_nil(window())
      assert.same({}, env.errors)
    end)

    it("no prompt in the trip's own zone: landing in Loch Modan is the plan itself", function()
      load()
      result(cleared(38, 41))
      result(cleared(32.2, 44))
      result(cleared(50, 50, LOCH_MODAN))
      result(cleared(45, 48, LOCH_MODAN))
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.is_nil(window())
      assert.same({}, env.errors)
    end)
  end)

  describe("the prompt waits", function()
    it("in combat: put away at the fight's start, back after it", function()
      load()
      landInAshenvale()
      assert.equal(ASK, asked())
      fake.combat(true)
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      assert.is_nil(asked())
      -- a result during the fight (the guide's own) shows nothing
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(asked())
      assert.is_not_nil(P.question())
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal(ASK, asked())
      -- put away for the fight is no answer
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    -- 1.2.0 integration: PLAYER_REGEN_DISABLED comes just before the lockdown, so InCombatLockdown is
    -- still false while its handlers run. The tour (UI/Tour.lua) ends its demo in one of them, and the
    -- question waiting must not show then.
    it("in combat: a question waiting behind the tour's demo stays away until the fight is over", function()
      load()
      landInAshenvale()
      assert.equal(ASK, asked())
      ns.Tour.start(8)
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      assert.is_nil(asked())
      fake.combat(true)
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(asked())
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      -- the tour is back on step 8, the demo over the question
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      ns.Tour.stop()
      fake.flush() -- the question shows again on the next frame
      assert.equal(ASK, asked())
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    it("on a flight: nothing is judged in the air; landed in Ashenvale, it asks", function()
      load()
      result(cleared(38, 41))
      env.UnitOnTaxi = function() return true end
      result(cleared(30, 60, ASHENVALE))
      result(cleared(27, 66, ASHENVALE))
      assert.is_nil(P.question())
      assert.is_nil(asked())
      env.UnitOnTaxi = nil
      result(cleared(24, 70, ASHENVALE))
      assert.equal(ASK, asked())
      -- a question standing waits through a flight too
      env.UnitOnTaxi = function() return true end
      ns.Events.dispatch("PLAYER_CONTROL_LOST")
      assert.is_nil(asked())
      env.UnitOnTaxi = nil
      ns.Events.dispatch("PLAYER_CONTROL_GAINED")
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)

    it("in an instance", function()
      load()
      landInAshenvale()
      env.IsInInstance = function() return true, "party" end
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(asked())
      env.IsInInstance = function() return false, "none" end
      result(cleared(24, 72, ASHENVALE))
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)

    it("during the Turn-in route, and while the guide is paused", function()
      load()
      result(cleared(38, 41))
      -- Marine Tidehunter's 4730 done, its turn-in in Darkshore: a Turn-in route to run
      local s = cleared(24, 70, ASHENVALE, { [4730] = { complete = true } })
      s.completed[4730] = nil
      result(s)
      result(s)
      assert.equal(ASK, asked())
      -- off the way on 2 results: the legs from here (a resume then makes none: PlanLegs)
      result(s)
      result(s)
      assert.equal(ASHENVALE, A.routePlan().legFrom)
      assert.is_true((ns.UI.Journey.start()))
      fake.flush()
      assert.is_nil(asked())
      result(s)
      assert.is_nil(asked())
      Guide.resumeLeveling()
      fake.flush()
      assert.equal(ASK, asked())
      Guide.pause()
      fake.flush()
      assert.is_nil(asked())
      Guide.continue()
      fake.flush()
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)
  end)

  describe("commits without a prompt", function()
    it("the first plan of a session: the zone the player stands in", function()
      load({ state = cleared(24, 70, ASHENVALE) })
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.is_nil(window())
      assert.same({}, env.errors)
    end)

    it("the first plan away from a zone with too few quests: no prompt for it", function()
      load()
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      result(cleared(38.5, 41))
      assert.is_nil(P.question())
      assert.is_nil(window())
      assert.same({}, env.errors)
    end)

    it("Recalculate route: the zone ranked first from where the player stands; the question goes", function()
      load()
      landInAshenvale()
      assert.equal(ASK, asked())
      Guide.bestRoute()
      assert.is_nil(asked())
      assert.is_nil(P.question())
      local plan = A.routePlan()
      assert.equal(ASHENVALE, plan.mapID)
      assert.same({ ASHENVALE, 24, 70 }, { plan.origin.mapID, plan.origin.x, plan.origin.y })
      result(cleared(24.5, 70.5, ASHENVALE))
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.is_nil(asked())
      assert.same({}, env.errors)
    end)

    it("Recalculate route in a zone with too few quests: the route stays where it leads", function()
      load()
      result(cleared(38, 41))
      local routes = routesOf(LOCH_MODAN)
      Guide.bestRoute()
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.equal(1, routes())
      assert.is_nil(P.question())
      assert.same({}, env.errors)
    end)
  end)

  -- Contract P: the tour's demo (UI/Tour.lua, step 8).
  describe("the demo", function()
    it("shows the sample question with buttons that do nothing; off, a question waiting shows again", function()
      load()
      local f = ns.ZonePrompt.demo(true)
      assert.equal(window(), f)
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      assert.same({ "Plan here", "Keep my route" }, { f.yes:GetText(), f.no:GetText() })
      local plan = A.routePlan()
      fake.click(f.yes)
      fake.click(f.no)
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      assert.equal(plan, A.routePlan())
      -- a real question meanwhile waits for the demo to end
      result(cleared(24, 70, ASHENVALE))
      result(cleared(24, 70, ASHENVALE))
      assert.is_not_nil(P.question())
      assert.equal("You're in Feralas now. Plan your route here?", asked())
      assert.is_nil(ns.ZonePrompt.demo(false))
      assert.is_nil(asked())
      fake.flush() -- on the next frame
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)

    it("names Feralas as the client does; nothing in combat; a fight hides it until it is over", function()
      load()
      fake.zoneNames = { [1444] = "Feralas (client)" }
      assert.is_not_nil(ns.ZonePrompt.demo(true))
      assert.equal("You're in Feralas (client) now. Plan your route here?", asked())
      assert.is_nil(ns.ZonePrompt.demo(false))
      assert.is_nil(asked())
      fake.combat(true)
      assert.is_nil(ns.ZonePrompt.demo(true))
      assert.is_nil(asked())
      fake.combat(false)
      ns.ZonePrompt.demo(true)
      fake.combat(true)
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      assert.is_nil(asked())
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal("You're in Feralas (client) now. Plan your route here?", asked())
      ns.ZonePrompt.demo(false)
      assert.same({}, env.errors)
    end)
  end)

  -- The 1.2.0 final review's findings I1 to I4 (its repro specs, scratchpad/review-120/spec/).
  describe("the final review's findings", function()
    -- S18's druid with every Darkshore quest done but `open`, which is in the log (not complete)
    local function leftOpen(x, y, mapID, open)
      local s = cleared(x, y, mapID, { [open] = { complete = false } })
      s.completed[open] = nil
      return s
    end

    -- the walk patch of "no prompt in a zone on the planned way": Loch Modan south of Ashenvale
    local function walkThroughAshenvale(data)
      worthTheBoat(data)
      data.zones[DARKSHORE].links = { { to = ASHENVALE, kind = "walk", x = 45, y = 90, label = "walk south" } }
      data.zones[LOCH_MODAN].continent = 1414
      data.zones[LOCH_MODAN].rect = { 0.30, 0.37, 0.52, 0.60 }
    end

    -- I1: the route finishes Darkshore's 966 before it goes on; walking on through Ashenvale, a zone
    -- on the way to Loch Modan, is no entry to ask about.
    it("I1: no prompt on the way after leaving a zone with a quest still open in the log", function()
      load({ patch = walkThroughAshenvale, state = leftOpen(38, 41, DARKSHORE, 966) })
      result(leftOpen(38, 41, DARKSHORE, 966))
      assert.same({ DARKSHORE, DARKSHORE, LOCH_MODAN }, { P.route.zone, P.route.finish, P.route.next })
      for _, p in ipairs({ { 24, 70 }, { 22, 85 }, { 22, 88 } }) do
        result(leftOpen(p[1], p[2], ASHENVALE, 966))
        assert.is_true(A.last.rec.here.quests >= ns.Tuning.HERE_MIN_QUESTS)
        assert.is_nil(P.question(), p[2])
      end
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.equal(0, shown())
      assert.same({}, env.errors)
    end)

    -- I2: a step over a border is no entry (Tuning.ROUTE_OFF_RESULTS, as the re-plan's rule).
    it("I2: one-result steps over a border into a zone with quests ask nothing", function()
      load({ state = ui.with("S18", {}) })
      result(ui.with("S18", {}))
      assert.equal(DARKSHORE, A.routePlan().mapID)
      for _ = 1, 3 do
        local s = ui.with("S18", {})
        s.x, s.y = 30, 95
        result(s)
        s = ui.with("S18", {})
        s.mapID, s.x, s.y = ASHENVALE, 30, 2
        result(s)
        assert.is_true(A.last.rec.here.quests >= ns.Tuning.HERE_MIN_QUESTS)
        assert.is_nil(P.question())
      end
      assert.equal(0, shown())
      assert.equal(DARKSHORE, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    it("I2: the question shows on the second result in the zone, not the first", function()
      load()
      result(cleared(38, 41))
      result(cleared(24, 70, ASHENVALE))
      assert.is_nil(asked())
      result(cleared(24, 70.5, ASHENVALE))
      assert.equal(ASK, asked())
      assert.same({}, env.errors)
    end)

    it("I2: Keep my route holds through a step out and back, a city and an instance", function()
      load()
      landInAshenvale()
      fake.click(window().no)
      local function away(mapID, x, y)
        local s = cleared(x, y, DARKSHORE)
        s.mapID = mapID
        result(s)
      end
      -- one result over the border, and back
      result(cleared(40, 95))
      result(cleared(24, 70, ASHENVALE))
      result(cleared(24, 71, ASHENVALE))
      -- Durotar (the Horde's: like a city, no leveling zone of theirs) and a dungeon's map the data
      -- does not know, 3 results each, and back
      for _, m in ipairs({ { 1411, 50, 40 }, { 9999, 50, 50 } }) do
        for i = 1, 3 do away(m[1], m[2], m[3] + i) end
        assert.is_nil(A.last.rec.here)
        result(cleared(24, 70, ASHENVALE))
        result(cleared(24, 71, ASHENVALE))
      end
      assert.is_nil(P.question())
      assert.is_nil(asked())
      assert.equal(1, shown())
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    -- Minors 2 and 4: Alt+Z is no answer; a question is not up while the player is outside its zone.
    it("a hidden parent is no answer; another zone puts the window away until the player is back", function()
      load()
      landInAshenvale()
      local f = window()
      -- Alt+Z hides UIParent: the window's OnHide runs while it is still shown
      f:GetScript("OnHide")(f)
      assert.is_not_nil(P.question())
      assert.equal(ASK, asked())
      -- one result over the border: not up meanwhile, the question kept; back in Ashenvale, up again
      fake.setState(cleared(40, 95))
      assert.is_nil(asked())
      assert.is_not_nil(P.question())
      result(cleared(24, 70, ASHENVALE))
      assert.equal(ASK, asked())
      -- the client says another zone: put away at once, before any result, and no answer
      ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
      assert.is_nil(asked())
      assert.is_not_nil(P.question())
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    -- I3: the revive run. Nothing is entered or left while dead or a ghost, and a question waits.
    it("I3: a ghost entering Ashenvale gets no prompt; alive there, nothing new", function()
      load()
      result(cleared(38, 41))
      env.UnitIsDeadOrGhost = function() return true end
      for i = 1, 3 do result(cleared(24, 69 + i, ASHENVALE)) end
      assert.is_nil(P.question())
      assert.is_nil(asked())
      env.UnitIsDeadOrGhost = nil
      ns.Events.dispatch("PLAYER_UNGHOST")
      result(cleared(24, 72, ASHENVALE))
      result(cleared(24, 72.5, ASHENVALE))
      assert.is_nil(P.question())
      assert.equal(0, shown())
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({}, env.errors)
    end)

    it("I3: a question standing waits while the player is dead; a declined zone is not asked again after the run", function()
      load()
      landInAshenvale()
      assert.equal(ASK, asked())
      env.UnitIsDeadOrGhost = function() return true end
      ns.Events.dispatch("PLAYER_DEAD")
      assert.is_nil(asked())
      assert.is_not_nil(P.question())
      env.UnitIsDeadOrGhost = nil
      ns.Events.dispatch("PLAYER_ALIVE")
      assert.equal(ASK, asked())
      -- Keep my route, then a death: the ghost runs from Darkshore's graveyard back to Ashenvale
      fake.click(window().no)
      env.UnitIsDeadOrGhost = function() return true end
      for i = 1, 3 do result(cleared(40, 80 + i)) end
      result(cleared(24, 70, ASHENVALE))
      env.UnitIsDeadOrGhost = nil
      result(cleared(24, 70.5, ASHENVALE))
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(P.question())
      assert.is_nil(asked())
      assert.same({}, env.errors)
    end)

    -- I4: the route went on from Darkshore to Loch Modan while 966 was still open; walking back
    -- into Darkshore (its dock is on the way) keeps the route on Loch Modan.
    it("I4: back in a zone whose leftover quests the route was finishing, the route stays", function()
      load({ state = leftOpen(38, 41, DARKSHORE, 966) })
      result(leftOpen(38, 41, DARKSHORE, 966))
      assert.same({ DARKSHORE, DARKSHORE, LOCH_MODAN }, { P.route.zone, P.route.finish, P.route.next })
      for i = 1, 3 do result(leftOpen(24, 70 + i, ASHENVALE, 966)) end
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      if P.question() then P.decline() end
      result(leftOpen(33, 44, DARKSHORE, 966))
      local t = result(leftOpen(33, 44.2, DARKSHORE, 966))
      assert.equal(LOCH_MODAN, P.route.zone)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.same({ "travel", "boat" }, { t.kind, t.travel and t.travel.kind })
      assert.is_nil(P.question())
      assert.same({}, env.errors)
    end)

    -- Minor 5 (the owner reloads often): the route's zone is kept for the character.
    local function copy(t)
      if type(t) ~= "table" then return t end
      local out = {}
      for k, v in pairs(t) do out[k] = copy(v) end
      return out
    end

    it("M5: a /reload in Ashenvale keeps the route on Loch Modan, and asks nothing", function()
      load()
      landInAshenvale()
      fake.click(window().no)
      assert.same({ zone = LOCH_MODAN }, ns.chardb.route)
      -- the /reload: the character's saved variables as they were, the first result in Ashenvale
      load({ chardb = copy(ns.chardb), state = cleared(24, 71, ASHENVALE) })
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      result(cleared(24, 72, ASHENVALE))
      result(cleared(24, 73, ASHENVALE))
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.equal(0, shown())
      assert.same({}, env.errors)
    end)

    it("M5: a kept zone that no longer ranks for the character: the first plan chooses afresh", function()
      -- Loch Modan's one quest done since: nothing to rank there
      local s = cleared(24, 70, ASHENVALE)
      s.completed[1081] = true
      load({ chardb = { route = { zone = LOCH_MODAN } }, state = s })
      assert.equal(ASHENVALE, A.routePlan().mapID)
      assert.equal(ASHENVALE, ns.chardb.route.zone)
      assert.is_nil(P.question())
      assert.same({}, env.errors)
    end)

    -- Minor 7: a timed quest taken after "Keep my route" in a zone that is not the route's asks again.
    local function withTimed(s, id)
      s.log[id] = { complete = false, timeLeft = 1800 }
      return s
    end

    it("M7: a timed quest of Ashenvale taken after Keep my route asks again; one of another zone does not", function()
      load()
      landInAshenvale()
      fake.click(window().no)
      result(cleared(24, 71, ASHENVALE))
      assert.is_nil(asked())
      -- Darkshore's 967 as a timed quest: not the zone the player is in, nothing to ask
      local function darkshoreTimed(x, y)
        local s = withTimed(cleared(x, y, ASHENVALE), 967)
        s.completed[967] = nil
        return s
      end
      result(darkshoreTimed(24, 71))
      assert.is_nil(asked())
      -- The Ancient Statuette (1007, Ashenvale) taken with a time limit
      local s = withTimed(darkshoreTimed(24, 71.5), 1007)
      result(s)
      assert.equal(ASK, asked())
      assert.equal(2, shown())
      -- answered no again: the same timed quest asks no more
      fake.click(window().no)
      result(s)
      assert.is_nil(asked())
      assert.same({}, env.errors)
    end)

    it("M7: the timed quests already in the log at login ask nothing", function()
      local s = withTimed(cleared(24, 70, ASHENVALE), 1007)
      load({ chardb = { route = { zone = LOCH_MODAN } }, state = s })
      result(s)
      result(s)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.same({}, env.errors)
    end)

    -- I4, the coordinator's ruling: a level up while a zone is being finished asks "Stay here?".
    -- Darkshore with 966 its last quest for an 18 and 8301 (a copy of 967 at level 21: yellow at 19).
    local function laterQuest(data)
      worthTheBoat(data)
      local q = data.quests
      q[8301] = { unpack(q[967]) }
      q[8301][19], q[8301][6], q[8301][17] = nil, 21, 5001
    end
    local function finishingAt(level)
      local s = leftOpen(38, 41, DARKSHORE, 966)
      s.level = level
      return s
    end

    it("I4: a level up while Darkshore is being finished asks; Stay here makes its whole route", function()
      load({ patch = laterQuest, state = finishingAt(18) })
      result(finishingAt(18))
      assert.same({ DARKSHORE, DARKSHORE, LOCH_MODAN }, { P.route.zone, P.route.finish, P.route.next })
      assert.is_true(A.routePlan().finishing)
      result(finishingAt(19))
      assert.equal(2, A.last.rec.here.quests)
      -- the trip is not dropped on its own: Loch Modan still pinned, Darkshore still finishing
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      assert.same({ DARKSHORE, LOCH_MODAN }, { P.route.finish, P.route.next })
      assert.equal("Darkshore has 2 quests for your level now. Stay here?", asked())
      assert.same({ "Stay here", "Keep going" }, { window().yes:GetText(), window().no:GetText() })
      fake.click(window().yes)
      local plan = A.routePlan()
      assert.equal(DARKSHORE, plan.mapID)
      assert.is_nil(plan.finishing)
      assert.is_nil(P.route.finish)
      result(finishingAt(19))
      assert.equal(DARKSHORE, A.routePlan().mapID)
      assert.is_nil(A.last.state.travelTo)
      assert.is_nil(asked())
      assert.same({}, env.errors)
    end)

    it("I4: Keep going finishes Darkshore's 966, then the route goes on to Loch Modan", function()
      load({ patch = laterQuest, state = finishingAt(18) })
      result(finishingAt(18))
      result(finishingAt(19))
      fake.click(window().no)
      result(finishingAt(19))
      assert.is_nil(asked())
      assert.is_true(A.routePlan().finishing)
      assert.equal(LOCH_MODAN, A.last.state.travelTo)
      -- 966 handed in: the route goes on, asking nothing
      local s = finishingAt(19)
      s.log, s.completed[966] = {}, true
      result(s)
      result(s)
      assert.equal(LOCH_MODAN, A.routePlan().mapID)
      assert.is_nil(P.question())
      assert.same({}, env.errors)
    end)
  end)
end)

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

;(H.haveData() and describe or pending)("The zone prompt after a level up, on the shipped data", function()
  local TANARIS, HINTERLANDS, FERALAS = 1446, 1425, 1444
  local ns, env, fake, A, Guide, db, state, done

  -- the owner's Orc Warrior (spec/addon/horde_tanaris_real_spec.lua): every Horde quest up to 44
  -- done, every Tanaris quest up to 48, no flight point, no Hearthstone
  local function load()
    ns, env, fake = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    A, Guide = ns.Advisor, ns.UI.Guide
    A.db = db
    done = {}
    local function complete(id, depth)
      if done[id] or depth > 30 then return end
      done[id] = true
      local q = db:quest(id)
      if not q then return end
      for _, p in ipairs(q.prereq.all) do complete(p, depth + 1) end
      if q.prereq.any[1] then complete(q.prereq.any[1], depth + 1) end
    end
    local allows = ns.Eligibility.maskAllows
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local horde = (q.faction == 2 or q.faction == 3) and allows(q.raceMask, 2) and allows(q.classMask, 1)
      -- Feralas a little further (1.9.0: The Gordunni Scroll, a quest that starts from an item, opens
      -- a chain there that would outrank the Hinterlands)
      -- and The Ancient Egg (4787, level 50: nothing to fight, so a 46 takes it since 1.3.1), done:
      -- Tanaris keeps one quest for a 46
      if (horde and not q.repeatable and q.level and q.level <= (q.zone == TANARIS and 48 or q.zone == FERALAS and 47 or 44)) or id == 4787 then
        complete(id, 0)
      end
    end
    ns.Adapter.snapshot = function() return copy(state) end
  end

  local function at(level, mapID, x, y)
    state = { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = level, xp = 0,
      xpMax = 1, mapID = mapID, x = x, y = y, completed = copy(done), log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true } }
    A.compute()
    fake.flush()
    return Guide.target()
  end

  local function asked()
    local f = ns.ZonePrompt.frame()
    return f and fake.visible(f) and f.text:GetText() or nil
  end

  -- Level 46 in Gadgetzan, the trip to the Hinterlands; the ding to 47 there.
  local function ding()
    load()
    at(46, TANARIS, 51, 28)
    at(46, TANARIS, 51.2, 28)
    assert.equal(HINTERLANDS, A.routePlan().mapID)
    assert.equal(HINTERLANDS, A.last.state.travelTo)
    assert.is_nil(asked())
    at(47, TANARIS, 51.2, 28)
  end

  it("Tanaris L46 to L47 on a trip to the Hinterlands: \"Tanaris has 3 quests for your level now. Stay here?\"", function()
    ding()
    -- the route has not changed on its own: the Hinterlands still pinned and followed
    assert.equal(HINTERLANDS, A.routePlan().mapID)
    assert.equal(HINTERLANDS, A.last.state.travelTo)
    assert.equal(3, A.last.rec.here.quests)
    assert.equal("Tanaris has 3 quests for your level now. Stay here?", asked())
    local f = ns.ZonePrompt.frame()
    assert.same({ "Stay here", "Keep going" }, { f.yes:GetText(), f.no:GetText() })
    assert.same({}, env.errors)
  end)

  it("Stay here plans Tanaris from where the player stands", function()
    ding()
    fake.click(ns.ZonePrompt.frame().yes)
    assert.is_nil(asked())
    local plan = A.routePlan()
    assert.equal(TANARIS, plan.mapID)
    assert.same({ TANARIS, 51.2, 28 }, { plan.origin.mapID, plan.origin.x, plan.origin.y })
    local t = at(47, TANARIS, 51.3, 28)
    assert.equal(TANARIS, t.mapID)
    assert.equal(TANARIS, A.routePlan().mapID)
    assert.is_nil(A.last.state.travelTo)
    assert.is_nil(asked())
    assert.same({}, env.errors)
  end)

  it("Keep going keeps the trip, and does not ask again in Tanaris", function()
    ding()
    fake.click(ns.ZonePrompt.frame().no)
    assert.is_nil(asked())
    at(47, TANARIS, 51.3, 28)
    at(48, TANARIS, 51.4, 28)
    assert.equal(HINTERLANDS, A.routePlan().mapID)
    assert.equal(HINTERLANDS, A.last.state.travelTo)
    assert.is_nil(ns.Plan.question())
    assert.is_nil(asked())
    assert.same({}, env.errors)
  end)
end)
