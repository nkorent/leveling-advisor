-- The two guide modes (0.8.0 Task 1; spec docs/superpowers/specs/2026-11-30-080-clear-guide-modes-
-- design.md, Goals 1 and 4). "Turn in finished quests" starts a Turn-in journey: shown while one
-- can start, greyed out while one runs (its tooltip then gives "Turn-in route · i of n" and the
-- way back). "Resume leveling guide" goes back to the leveling route: it stops a running journey
-- ("Turn-in route stopped."), turns the guide on when off and resumes it when paused; shown while
-- a journey runs or the guide is paused or off. The book, the minimap button's menu and the
-- section's header menu show the same pair; /advisor journey [stop] does the same. "Recalculate
-- route" is gone.
local ui = require("spec.helpers.ui")

local FOUR, withDone = ui.FOUR, ui.withDone
local TURN_IN, RESUME = "Turn in finished quests", "Resume leveling guide"
local TURN_IN_TIP = "Plans the shortest route to hand in your finished quests. The waypoint leads you from stop to stop."
local RUNNING_TIP = "The turn-in route is running. Click Resume leveling guide to go back to your leveling quests."
local RESUME_TIP = "The waypoint leads to your next leveling quest again. A running turn-in route stops."
local CONTINUE = "Continue turn-in route"
local CONTINUE_TIP = "The turn-in route goes on from where you are: the waypoint points at its next stop again."
local NONE_TIP = "You have no quests to turn in."
local PREFIX = "|cffffd100Leveling Advisor:|r "
-- 1.0.0: "Best route from here" (the owner, 2026-12-03), "Recalculate route" since 1.2.0
local BEST = "Recalculate route"
local BEST_TIP = "The guide keeps its plan while you move around, so the waypoint does not jump with every step you take. If you wandered off, used your Hearthstone or did quests on your own, that plan can be out of date. This works your next steps out again from where you stand now. With the optimised route on, the route itself stays the same; only the steps around you are put in order again."
local BEST_OFF_TIP = BEST_TIP .. "\nWorks while the guide runs. Click Resume leveling guide first."
-- 1.2.0: the tour's entry, the last of the modes in both menus (Menu.addModes: Menu.addTour)
local TOUR = "Show the tour"

describe("the two guide modes", function()
  local ns, env, fake, out, Guide, Journey

  local function load(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = withDone(FOUR) end
    ns, env, fake, out = ui.load(opts)
    fake.flush()
    Guide, Journey = ns.UI.Guide, ns.UI.Journey
  end

  local function pause()
    Guide.pause()
    assert.is_true(Guide.paused())
  end

  -- the guide's target as { questID, kind, mapID, x, y }
  local function where(t) return t and { t.questID, t.kind, t.mapID, t.x, t.y } end

  describe("Resume leveling guide (Guide.resumeLeveling)", function()
    it("stops a running journey, says so, and the leveling route's target is the guide's again", function()
      load()
      local route = where(Guide.target())
      assert.is_truthy(route)
      Journey.start()
      fake.flush()
      assert.same({ 965, "turnin" }, { Guide.target().questID, Guide.target().kind })
      Guide.resumeLeveling()
      assert.is_false(Journey.running())
      assert.is_nil(ns.chardb.journey)
      assert.is_true(ui.saidExactly(out, "|cffffd100Leveling Advisor:|r Turn-in route stopped."))
      assert.is_false(ui.said(out, "Turn-in journey stopped."))
      fake.flush()
      assert.same(route, where(Guide.target()))
      local wp = fake.waypoints[#fake.waypoints]
      assert.equal(route[3], wp.uiMapID)
      assert.near(route[4] / 100, wp.x, 1e-9)
      assert.near(route[5] / 100, wp.y, 1e-9)
      assert.is_true(Guide.enabled())
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)

    it("turns the guide on when it is off", function()
      load({ chardb = { settings = { guide = false } } })
      Guide.resumeLeveling()
      assert.is_true(Guide.enabled())
      assert.is_false(Guide.paused())
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.is_false(ui.said(out, "Turn-in route stopped."))
      assert.same({}, env.errors)
    end)

    it("resumes the guide when it is paused, and puts its waypoint back", function()
      load()
      pause()
      local n = #fake.waypoints
      Guide.resumeLeveling()
      assert.is_false(Guide.paused())
      assert.equal(n + 1, #fake.waypoints)
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.same({}, env.errors)
    end)

    it("a paused guide with a journey: the journey stops and the guide resumes on the route", function()
      load()
      local route = where(Guide.target())
      Journey.start()
      pause()
      Guide.resumeLeveling()
      fake.flush()
      assert.is_false(Journey.running())
      assert.is_false(Guide.paused())
      assert.same(route, where(Guide.target()))
      assert.same({}, env.errors)
    end)

    it("is offered while a journey runs or the guide is paused or off (Guide.resumable)", function()
      load()
      assert.is_false(Guide.resumable())
      Journey.start()
      assert.is_true(Guide.resumable())
      Journey.stop("user")
      pause()
      assert.is_true(Guide.resumable())
      Guide.continue()
      Guide.setEnabled(false)
      assert.is_true(Guide.resumable())
    end)

    it("a journey saved as running and waiting to be planned again is stopped too", function()
      load({ state = withDone(FOUR, { mapID = 9999 }), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_false(Journey.active())
      assert.is_true(Guide.resumable())
      Guide.resumeLeveling()
      assert.is_false(Journey.running())
      assert.is_true(ui.said(out, "Turn-in route stopped."))
    end)
  end)

  describe("the book", function()
    local function btn(label)
      return fake.find(function(w) return w.kind == "Button" and w.text == label end)
    end
    local function shown(label)
      local b = btn(label)
      return b ~= nil and b:IsShown()
    end
    local function point(w, name)
      for _, p in ipairs(w.points) do if p[1] == name then return p end end
    end
    local function tipOf(b)
      fake.enter(b)
      local lines = {}
      for i, l in ipairs(fake.tooltip.lines) do lines[i] = l[1] end
      fake.leave(b)
      return lines
    end

    -- 0.8.1: greyed out with its tooltip, no longer hidden (no_turnins_spec)
    it("guide on with nothing to hand in: Turn in finished quests greyed out, no Resume", function()
      load({ state = ui.with("S18", { log = {} }) })
      ns.UI.open()
      assert.is_true(shown("Guide: On"))
      assert.is_true(shown(TURN_IN))
      assert.is_false(btn(TURN_IN):IsEnabled())
      assert.same({ TURN_IN, NONE_TIP }, tipOf(btn(TURN_IN)))
      assert.is_false(shown(RESUME))
      assert.same({}, env.errors)
    end)

    it("Turn in finished quests shows while there is something to hand in, with its tooltip", function()
      load()
      ns.UI.open()
      assert.is_true(shown(TURN_IN))
      assert.is_true(btn(TURN_IN):IsEnabled())
      assert.is_false(shown(RESUME))
      assert.same({ TURN_IN, TURN_IN_TIP }, tipOf(btn(TURN_IN)))
    end)

    it("a click starts the journey; the button stays, greyed out, its tooltip gives i of n and the way back", function()
      load()
      ns.UI.open()
      fake.click(btn(TURN_IN), "LeftButton")
      assert.is_true(Journey.active())
      assert.is_true(ui.said(out, "Turn-in route: 3 stops, about 13 min."))
      local b = btn(TURN_IN)
      assert.is_true(b:IsShown())
      assert.is_false(b:IsEnabled())
      assert.same({ "Turn-in route · 1 of 4", RUNNING_TIP }, tipOf(b))
      -- greyed out: the client sends it no click, and its handler starts no second route anyway
      -- (the fake's click skips a disabled button, so the button's own OnClick runs here, and
      -- Menu.turnIn, which the menus' greyed-out item shares)
      local starts, continues = ui.spy(Journey, "start"), ui.spy(Guide, "continue")
      b:GetScript("OnClick")(b, "LeftButton")
      ns.UI.Menu.turnIn()
      assert.equal(0, starts.n)
      assert.equal(0, continues.n)
      assert.is_true(Journey.active())
      assert.is_true(shown(RESUME))
      assert.same({ RESUME, RESUME_TIP }, tipOf(btn(RESUME)))
      -- the next step: the tooltip follows
      ns.Events.dispatch("QUEST_TURNED_IN", 965, 100, 0)
      ns.Events.dispatch("QUEST_TURNED_IN", 966, 100, 0)
      assert.equal("Turn-in route · 2 of 4", tipOf(b)[1])
      assert.same({}, env.errors)
    end)

    it("Resume leveling guide stops the journey; it hides and Turn in finished quests is enabled again", function()
      load()
      ns.UI.open()
      Journey.start()
      fake.click(btn(RESUME), "LeftButton")
      assert.is_false(Journey.running())
      assert.is_true(ui.said(out, "Turn-in route stopped."))
      assert.is_false(shown(RESUME))
      assert.is_true(shown(TURN_IN))
      assert.is_true(btn(TURN_IN):IsEnabled())
      assert.equal(TURN_IN, tipOf(btn(TURN_IN))[1])
      assert.same({}, env.errors)
    end)

    it("shows while the guide is paused or off, and resumes or turns it on", function()
      load()
      ns.UI.open()
      pause()
      assert.is_true(shown(RESUME))
      fake.click(btn(RESUME), "LeftButton")
      assert.is_false(Guide.paused())
      assert.is_false(shown(RESUME))
      Guide.setEnabled(false)
      assert.is_true(shown(RESUME))
      fake.click(btn(RESUME), "LeftButton")
      assert.is_true(Guide.enabled())
      assert.is_true(shown("Guide: On"))
      assert.is_false(shown(RESUME))
      assert.same({}, env.errors)
    end)

    it("the pair sits under the heading's rule, Turn in finished quests at the right", function()
      load()
      ns.UI.open()
      local heading = fake.find(function(w) return w.text == "Recommended Quests" end)
      local turnIn, resume = btn(TURN_IN), btn(RESUME)
      -- sized from the text (the fake measures 6 px a character) + 24
      assert.same({ #TURN_IN * 6 + 24, #RESUME * 6 + 24 }, { turnIn:GetWidth(), resume:GetWidth() })
      local p = point(turnIn, "TOPRIGHT")
      assert.same({ heading.rule, "BOTTOMRIGHT", 0, -4 }, { p[2], p[3], p[4], p[5] })
      -- alone (no journey module), Resume leveling guide takes the right end; beside it, it sits
      -- left of it
      ns, env, fake, out = ui.withoutFiles({ "UI/Journey.lua", "UI/JourneyMap.lua" }, ui.load,
        { state = ui.with("S18", { log = {} }) })
      fake.flush()
      Guide, Journey = ns.UI.Guide, ns.UI.Journey
      assert.is_nil(Journey)
      ns.UI.open()
      pause()
      resume = btn(RESUME)
      heading = fake.find(function(w) return w.text == "Recommended Quests" end)
      assert.equal(1, #resume.points)
      p = point(resume, "TOPRIGHT")
      assert.same({ heading.rule, "BOTTOMRIGHT", 0, -4 }, { p[2], p[3], p[4], p[5] })
      load()
      ns.UI.open()
      Journey.start()
      resume, turnIn = btn(RESUME), btn(TURN_IN)
      assert.equal(1, #resume.points)
      p = point(resume, "RIGHT")
      assert.same({ turnIn, "LEFT", -4, 0 }, { p[2], p[3], p[4], p[5] })
      -- both fit the page's width
      assert.is_true(turnIn:GetWidth() + 4 + resume:GetWidth() <= ns.UI.Style.CONTENT_W)
    end)

    it("the guide toggle sits on the heading's line, right above the rule", function()
      load()
      ns.UI.open()
      local heading = fake.find(function(w) return w.text == "Recommended Quests" end)
      local toggle = btn("Guide: On")
      local p = point(toggle, "BOTTOMRIGHT")
      assert.same({ heading.rule, "TOPRIGHT", 0, 2 }, { p[2], p[3], p[4], p[5] })
      -- the heading stops short of it, on one line
      assert.equal(ns.UI.Style.CONTENT_W - toggle:GetWidth() - 8, heading:GetWidth())
      assert.is_false(heading.wordWrap)
    end)
  end)

  describe("the minimap button's menu", function()
    local function open() ns.UI.Menu.openGuide(nil) end

    it("lists the modes by state, after the guide toggle", function()
      load({ state = ui.with("S18", { log = {} }) })
      open()
      assert.same({ "Guide: On", TURN_IN, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.is_false(ui.button(fake, TURN_IN).enabled)
      load()
      open()
      assert.same({ "Guide: On", TURN_IN, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.is_true(ui.button(fake, TURN_IN).enabled)
      assert.same({ title = TURN_IN, text = TURN_IN_TIP }, ui.button(fake, TURN_IN).tooltip)
      Guide.setEnabled(false)
      open()
      assert.same({ "Guide: Off", TURN_IN, RESUME, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.same({ title = RESUME, text = RESUME_TIP }, ui.button(fake, RESUME).tooltip)
    end)

    it("starts the journey; while it runs Turn in finished quests is greyed out and Resume stops it", function()
      load()
      open()
      ui.button(fake, TURN_IN).fn()
      assert.is_true(Journey.active())
      open()
      assert.same({ "Guide: On", TURN_IN, RESUME, TOUR, "Settings" }, ui.labels(fake))
      local item = ui.button(fake, TURN_IN)
      assert.is_false(item.enabled)
      assert.same({ title = "Turn-in route · 1 of 4", text = RUNNING_TIP }, item.tooltip)
      ui.button(fake, RESUME).fn()
      assert.is_false(Journey.running())
      assert.is_true(ui.said(out, "Turn-in route stopped."))
      assert.same({}, env.errors)
    end)

    it("Resume leveling guide resumes a paused guide", function()
      load()
      pause()
      open()
      ui.button(fake, RESUME).fn()
      assert.is_false(Guide.paused())
    end)
  end)

  describe("the section's header menu", function()
    local function open()
      local h = ns.UI.Section.frame.header
      h:GetScript("OnMouseUp")(h, "RightButton")
    end
    local TAIL = { TOUR, "Open the book", "Reset position", "Hide this section" }
    local function with(...)
      local t = { ... }
      for _, l in ipairs(TAIL) do t[#t + 1] = l end
      return t
    end

    it("lists the modes by state", function()
      load({ state = ui.with("S18", { log = {} }) })
      open()
      assert.same(with("Pause guide", TURN_IN, BEST), ui.labels(fake))
      assert.is_false(ui.button(fake, TURN_IN).enabled)
      load()
      open()
      assert.same(with("Pause guide", TURN_IN, BEST), ui.labels(fake))
      pause()
      open()
      assert.same(with(TURN_IN, RESUME, BEST), ui.labels(fake))
      assert.same({ title = RESUME, text = RESUME_TIP }, ui.button(fake, RESUME).tooltip)
      ui.button(fake, RESUME).fn()
      assert.is_false(Guide.paused())
      Guide.setEnabled(false)
      open()
      assert.same(with(TURN_IN, RESUME, BEST), ui.labels(fake))
      assert.is_true(ui.button(fake, RESUME).enabled)
      ui.button(fake, RESUME).fn()
      assert.is_true(Guide.enabled())
      assert.same({}, env.errors)
    end)

    it("while a journey runs: its header counts the route, and Resume leveling guide stops it", function()
      load()
      Journey.start()
      fake.flush()
      assert.equal("Turn-in route · 1 of 4", ns.UI.Section.frame.header.Text:GetText())
      open()
      assert.same(with("Pause guide", TURN_IN, RESUME), ui.labels(fake))
      assert.is_false(ui.button(fake, TURN_IN).enabled)
      ui.button(fake, RESUME).fn()
      assert.is_false(Journey.running())
      fake.flush()
      assert.equal("Leveling Advisor", ns.UI.Section.frame.header.Text:GetText())
      assert.same({}, env.errors)
    end)
  end)

  -- 1.0.0 (the owner, 2026-12-03 15:24: "mozda bi bilo dobro da na desnom kliku izbornika addona na
  -- minimapi imamo 'optimal questing for my current location'"): the guide keeps its route until
  -- the player changes zones; "Best route from here" (1.2.0: "Recalculate route") plans it again
  -- from where they stand
  -- (spec/addon/follow_plan_spec.lua has the plan). Both menus offer it after the modes while the
  -- leveling guide runs; greyed out with a line on the way on while it is paused or off; not at
  -- all while a Turn-in route runs (paused in the middle of one too).
  describe("Recalculate route", function()
    local function minimap() ns.UI.Menu.openGuide(nil) end
    local function section()
      local h = ns.UI.Section.frame.header
      h:GetScript("OnMouseUp")(h, "RightButton")
    end
    local TAIL = { TOUR, "Open the book", "Reset position", "Hide this section" }
    local function with(...)
      local t = { ... }
      for _, l in ipairs(TAIL) do t[#t + 1] = l end
      return t
    end
    local function item() return ui.button(fake, BEST) end

    it("both menus offer it while the leveling guide runs, with its tooltip; a click plans and says so", function()
      load()
      minimap()
      assert.same({ "Guide: On", TURN_IN, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.is_true(item().enabled)
      assert.same({ title = BEST, text = BEST_TIP }, item().tooltip)
      section()
      assert.same(with("Pause guide", TURN_IN, BEST), ui.labels(fake))
      assert.is_true(item().enabled)
      assert.same({ title = BEST, text = BEST_TIP }, item().tooltip)
      local routes = ui.spy(ns.Engine, "route")
      local n = ns.Advisor.computes
      local plan = ns.Advisor.routePlan()
      assert.is_nil(item().fn()) -- a menu reads a callback's return as its response
      assert.equal(n + 1, ns.Advisor.computes)
      assert.equal(1, routes.n)
      assert.are_not.equal(plan, ns.Advisor.routePlan())
      assert.equal(PREFIX .. "New route from here.", out[#out])
      -- the minimap menu's item does the same
      minimap()
      item().fn()
      assert.equal(2, routes.n)
      assert.same({}, env.errors)
    end)

    it("greyed out while the guide is paused or off, its tooltip naming the way on; a click does nothing", function()
      load()
      pause()
      minimap()
      assert.same({ "Guide: Paused", TURN_IN, RESUME, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.is_false(item().enabled)
      assert.same({ title = BEST, text = BEST_OFF_TIP }, item().tooltip)
      section()
      assert.same(with(TURN_IN, RESUME, BEST), ui.labels(fake))
      assert.is_false(item().enabled)
      assert.same({ title = BEST, text = BEST_OFF_TIP }, item().tooltip)
      local routes = ui.spy(ns.Engine, "route")
      local n = ns.Advisor.computes
      item().fn() -- the client sends a disabled item no click; one that comes anyway does nothing
      assert.equal(n, ns.Advisor.computes)
      Guide.continue()
      Guide.setEnabled(false)
      minimap()
      assert.same({ "Guide: Off", TURN_IN, RESUME, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.is_false(item().enabled)
      assert.same({ title = BEST, text = BEST_OFF_TIP }, item().tooltip)
      section()
      assert.same(with(TURN_IN, RESUME, BEST), ui.labels(fake))
      assert.is_false(item().enabled)
      n = ns.Advisor.computes
      item().fn()
      assert.equal(n, ns.Advisor.computes)
      assert.equal(0, routes.n)
      assert.is_false(ui.said(out, "New route from here."))
      assert.same({}, env.errors)
    end)

    it("not offered while a Turn-in route runs, nor with the guide paused in the middle of one", function()
      load()
      Journey.start()
      fake.flush()
      minimap()
      assert.same({ "Guide: On", TURN_IN, RESUME, TOUR, "Settings" }, ui.labels(fake))
      section()
      assert.same(with("Pause guide", TURN_IN, RESUME), ui.labels(fake))
      pause()
      minimap()
      assert.same({ "Guide: Paused", CONTINUE, RESUME, TOUR, "Settings" }, ui.labels(fake))
      section()
      assert.same(with(CONTINUE, RESUME), ui.labels(fake))
      -- back to the leveling guide: offered again
      Guide.resumeLeveling()
      fake.flush()
      minimap()
      assert.same({ "Guide: On", TURN_IN, BEST, TOUR, "Settings" }, ui.labels(fake))
      assert.same({}, env.errors)
    end)
  end)

  -- Controller ruling (0.8.0 Task 1 fix round): the guide paused while a route runs. The turn-in
  -- entry continues the route (Guide.continue, the route kept); Resume leveling guide still ends it.
  describe("the guide paused while a turn-in route runs", function()
    local function btn(label)
      return fake.find(function(w) return w.kind == "Button" and w.text == label end)
    end
    local function tipOf(b)
      fake.enter(b)
      local lines = {}
      for i, l in ipairs(fake.tooltip.lines) do lines[i] = l[1] end
      fake.leave(b)
      return lines
    end
    local function pausedRoute()
      load()
      Journey.start()
      fake.flush()
      pause()
    end

    it("the pause line names both choices", function()
      pausedRoute()
      assert.equal(PREFIX .. "guide paused — click Continue turn-in route to go on with the turn-in route, "
        .. "or Resume leveling guide to go back to your leveling quests.", out[#out])
    end)

    it("the book: Continue turn-in route, enabled, with its tooltip; Resume leveling guide beside it", function()
      pausedRoute()
      ns.UI.open()
      local b = btn(CONTINUE)
      assert.is_truthy(b)
      assert.is_true(b:IsShown())
      assert.is_true(b:IsEnabled())
      assert.same({ CONTINUE, CONTINUE_TIP }, tipOf(b))
      assert.is_true(btn(RESUME):IsShown())
      assert.is_true(btn(RESUME):GetPoint(1) == "RIGHT")
      -- fits the turn-in button's width (its widest label)
      assert.equal(#TURN_IN * 6 + 24, b:GetWidth())
    end)

    it("Continue turn-in route resumes the guide on the route, which goes on", function()
      pausedRoute()
      ns.UI.open()
      local n = #fake.waypoints
      fake.click(btn(CONTINUE), "LeftButton")
      assert.is_false(Guide.paused())
      assert.is_true(Journey.active())
      assert.is_true(ns.chardb.journey)
      assert.is_false(ui.said(out, "Turn-in route stopped."))
      assert.same({ 965, "turnin" }, { Guide.target().questID, Guide.target().kind })
      assert.equal(n + 1, #fake.waypoints)
      -- the entry is the greyed-out "Turn in finished quests" again
      assert.is_nil(btn(CONTINUE))
      assert.is_false(btn(TURN_IN):IsEnabled())
      assert.equal("Turn-in route · 1 of 4", tipOf(btn(TURN_IN))[1])
      assert.same({}, env.errors)
    end)

    it("Resume leveling guide still ends the route", function()
      pausedRoute()
      ns.UI.open()
      fake.click(btn(RESUME), "LeftButton")
      assert.is_false(Journey.running())
      assert.is_false(Guide.paused())
      assert.is_true(ui.said(out, "Turn-in route stopped."))
    end)

    it("the minimap menu offers both; Continue keeps the route", function()
      pausedRoute()
      ns.UI.Menu.openGuide(nil)
      assert.same({ "Guide: Paused", CONTINUE, RESUME, TOUR, "Settings" }, ui.labels(fake))
      local item = ui.button(fake, CONTINUE)
      assert.is_true(item.enabled)
      assert.same({ title = CONTINUE, text = CONTINUE_TIP }, item.tooltip)
      item.fn()
      assert.is_false(Guide.paused())
      assert.is_true(Journey.active())
      assert.same({}, env.errors)
    end)

    it("the section's menu offers both; Continue keeps the route", function()
      pausedRoute()
      local h = ns.UI.Section.frame.header
      h:GetScript("OnMouseUp")(h, "RightButton")
      assert.same({ CONTINUE, RESUME, TOUR, "Open the book", "Reset position", "Hide this section" }, ui.labels(fake))
      ui.button(fake, CONTINUE).fn()
      assert.is_false(Guide.paused())
      assert.is_true(Journey.active())
      assert.same({}, env.errors)
    end)
  end)

  describe("/advisor journey", function()
    it("starts; stop takes the resume path", function()
      load()
      ns.Slash.handle("journey")
      assert.is_true(Journey.active())
      pause()
      ns.Slash.handle("journey stop")
      assert.is_false(Journey.running())
      assert.is_true(ui.said(out, "Turn-in route stopped."))
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)

    it("stop without a journey says so, and still goes back to the leveling guide", function()
      load({ state = ui.with("S18", { log = {} }) })
      pause()
      ns.Slash.handle("journey stop")
      assert.is_true(ui.said(out, "No turn-in route is running."))
      assert.is_false(Guide.paused())
      ns.Slash.handle("journey now")
      assert.is_true(ui.said(out, "Usage: /advisor journey [stop]"))
      assert.same({}, env.errors)
    end)

    it("the help names the two modes", function()
      load({ state = ui.with("S18", { log = {} }) })
      ns.Slash.handle("help")
      assert.is_true(ui.saidExactly(out, "  /advisor journey — Turn in finished quests"))
      assert.is_true(ui.saidExactly(out, "  /advisor journey stop — Resume leveling guide"))
      assert.is_false(ui.said(out, "/advisor journey [stop]"))
    end)
  end)

  describe("the old words are gone", function()
    local K = assert(loadfile("tools/locale-keys.lua"))("--lib")
    -- "Recalculate route" was an old word (0.8.0) until it named "Best route from here" (1.2.0)
    local OLD = { "Turn-in journey", "Stop journey", "Resume guide", "Turn-in journey stopped.",
      "Turn-in journey · %d of %d", "Best route from here",
      "Plans the most rewarding route from where you stand. Otherwise the guide keeps your route until you change zones." }

    it("no code uses their keys", function()
      local keys = {}
      for _, k in ipairs(K.keys(".")) do keys[k.key] = true end
      for _, old in ipairs(OLD) do assert.is_nil(keys[old], old) end
      assert.is_true(keys[TURN_IN])
      assert.is_true(keys[RESUME])
      assert.is_true(keys["Turn-in route stopped."])
    end)

    it("Recalculate route: no button in the book, only the menus' entry", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      assert.is_nil(fake.find(function(w) return w.text == "Recalculate route" end))
    end)

    it("the pause line names Resume leveling guide", function()
      load()
      pause()
      assert.is_true(ui.saidExactly(out, "|cffffd100Leveling Advisor:|r guide paused — click Resume leveling guide to continue."))
    end)
  end)
end)
