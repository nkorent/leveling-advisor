-- Nothing to turn in (0.8.1, the owner's request of 2026-11-30). With no complete quest with a
-- known turn-in place in the log (Journey.available false) the turn-in entry is greyed out in the
-- book, the minimap button's menu and the section's menu, "Continue turn-in route" and "Turn in
-- finished quests" alike, with the tooltip "You have no quests to turn in."; it is hidden only
-- without the journey module (journey_entry_spec). "Resume leveling guide" stays. A start or a
-- continue that still comes with nothing to turn in (/advisor journey, a stale click, a saved
-- route after a /reload whose quests went meanwhile) ends the route quietly, says so once and
-- resumes the leveling guide (Guide.resumeLeveling). "Continue turn-in route" needs a route with
-- steps (Journey.continuable): a saved route not planned again yet never leads to the leveling
-- route. With quests to turn in nothing changes (guide_modes_spec).
local ui = require("spec.helpers.ui")

local FOUR, withDone = ui.FOUR, ui.withDone
local TURN_IN, CONTINUE, RESUME = "Turn in finished quests", "Continue turn-in route", "Resume leveling guide"
local NONE = "You have no quests to turn in."
local NONE_LINE = "|cffffd100Leveling Advisor:|r " .. NONE
local TURN_IN_TIP = "Plans the shortest route to hand in your finished quests. The waypoint leads you from stop to stop."
local CONTINUE_TIP = "The turn-in route goes on from where you are: the waypoint points at its next stop again."
local RUNNING_TIP = "The turn-in route is running. Click Resume leveling guide to go back to your leveling quests."
local TAIL = { "Show the tour", "Open the book", "Reset position", "Hide this section" } -- after the modes (1.2.0: the tour)

-- The four quests of the journey scenario still in the log, none complete any more (an item
-- destroyed, a timer run out): no QUEST_REMOVED, so a running route keeps its steps.
local function undone()
  local s = withDone({})
  for _, id in ipairs(FOUR) do s.log[id] = { complete = false } end
  return s
end

describe("nothing to turn in", function()
  local ns, env, fake, out, Guide, Journey

  local function load(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = withDone(FOUR) end
    ns, env, fake, out = ui.load(opts)
    fake.flush()
    Guide, Journey = ns.UI.Guide, ns.UI.Journey
  end

  -- how many printed lines are exactly `line`
  local function count(line)
    local n = 0
    for _, l in ipairs(out) do if l == line then n = n + 1 end end
    return n
  end
  local function btn(label)
    return fake.find(function(w) return w.kind == "Button" and w.text == label end)
  end
  local function shown(label)
    local b = btn(label)
    return b ~= nil and b:IsShown()
  end
  local function tipOf(b)
    fake.enter(b)
    local lines = {}
    for i, l in ipairs(fake.tooltip.lines) do lines[i] = l[1] end
    fake.leave(b)
    return lines
  end
  local function minimap() ns.UI.Menu.openGuide(nil) end
  local function section()
    local h = ns.UI.Section.frame.header
    h:GetScript("OnMouseUp")(h, "RightButton")
  end
  local function with(...)
    local t = { ... }
    for _, l in ipairs(TAIL) do t[#t + 1] = l end
    return t
  end

  -- A route running from the journey scenario, the guide paused in the middle of it.
  local function pausedRoute(opts)
    load(opts)
    Journey.start()
    fake.flush()
    Guide.pause()
    assert.is_true(Guide.paused())
    assert.is_true(Journey.active())
  end

  -- The route is over and the leveling guide runs: no route, nothing saved, the guide on and not
  -- paused, its waypoint on the leveling route's target (no ride); chat said "You have no quests
  -- to turn in." once and neither "Turn-in route stopped." nor "Turn-in route done.".
  local function backToLeveling()
    assert.is_false(Journey.running())
    assert.is_nil(ns.chardb.journey)
    assert.is_true(Guide.enabled())
    assert.is_false(Guide.paused())
    assert.equal(1, count(NONE_LINE))
    assert.is_false(ui.said(out, "Turn-in route stopped."))
    assert.is_false(ui.said(out, "Turn-in route done."))
    assert.is_false(ui.said(out, "No completed quests"))
    fake.flush()
    local t = Guide.target()
    assert.is_truthy(t)
    assert.is_nil(t.travel)
    assert.is_true(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end

  describe("the entry is greyed out, with the tooltip", function()
    it("Turn in finished quests in the book: shown, greyed out, \"You have no quests to turn in.\"", function()
      load({ state = withDone({}) })
      ns.UI.open()
      local b = btn(TURN_IN)
      assert.is_true(b:IsShown())
      assert.is_false(b:IsEnabled())
      assert.same({ TURN_IN, NONE }, tipOf(b))
      -- Resume leveling guide is offered as before: not while the guide runs, and while it is paused
      assert.is_false(shown(RESUME))
      Guide.pause()
      assert.is_true(shown(RESUME))
      assert.is_true(btn(RESUME):IsEnabled())
      assert.is_false(btn(TURN_IN):IsEnabled())
      -- left of the greyed-out entry, which keeps the row's right end
      assert.equal("RIGHT", (btn(RESUME):GetPoint(1)))
      assert.same({}, env.errors)
    end)

    it("Turn in finished quests in the minimap button's menu and the section's menu", function()
      load({ state = withDone({}) })
      minimap()
      assert.same({ "Guide: On", TURN_IN, "Recalculate route", "Show the tour", "Settings" }, ui.labels(fake))
      local item = ui.button(fake, TURN_IN)
      assert.is_false(item.enabled)
      assert.same({ title = TURN_IN, text = NONE }, item.tooltip)
      section()
      assert.same(with("Pause guide", TURN_IN, "Recalculate route"), ui.labels(fake))
      item = ui.button(fake, TURN_IN)
      assert.is_false(item.enabled)
      assert.same({ title = TURN_IN, text = NONE }, item.tooltip)
      -- paused or off: Resume leveling guide is there, enabled
      Guide.pause()
      minimap()
      assert.same({ "Guide: Paused", TURN_IN, RESUME, "Recalculate route", "Show the tour", "Settings" }, ui.labels(fake))
      assert.is_false(ui.button(fake, TURN_IN).enabled)
      assert.is_true(ui.button(fake, RESUME).enabled)
      Guide.setEnabled(false)
      section()
      assert.same(with(TURN_IN, RESUME, "Recalculate route"), ui.labels(fake))
      assert.is_false(ui.button(fake, TURN_IN).enabled)
      assert.is_true(ui.button(fake, RESUME).enabled)
      assert.same({}, env.errors)
    end)

    it("an incomplete quest or one whose turn-in place is unknown is nothing to turn in", function()
      load({ state = undone() })
      ns.UI.open()
      assert.is_false(btn(TURN_IN):IsEnabled())
      assert.same({ TURN_IN, NONE }, tipOf(btn(TURN_IN)))
      load({ state = withDone({ 965 }), patch = function(data) data.quests[965][12] = nil end })
      ns.UI.open()
      assert.is_false(btn(TURN_IN):IsEnabled())
      assert.same({}, env.errors)
    end)

    it("paused mid-route with nothing left: Continue turn-in route greyed out in the book and both menus", function()
      pausedRoute()
      ns.UI.open()
      assert.is_true(btn(CONTINUE):IsEnabled())
      fake.setState(undone()) -- the advisor's result: the quests are no longer complete
      assert.is_true(Journey.active()) -- the route keeps its steps
      local b = btn(CONTINUE)
      assert.is_true(b:IsShown())
      assert.is_false(b:IsEnabled())
      assert.same({ CONTINUE, NONE }, tipOf(b))
      assert.is_true(btn(RESUME):IsShown())
      assert.is_true(btn(RESUME):IsEnabled())
      minimap()
      assert.same({ "Guide: Paused", CONTINUE, RESUME, "Show the tour", "Settings" }, ui.labels(fake))
      assert.is_false(ui.button(fake, CONTINUE).enabled)
      assert.same({ title = CONTINUE, text = NONE }, ui.button(fake, CONTINUE).tooltip)
      assert.is_true(ui.button(fake, RESUME).enabled)
      section()
      assert.same(with(CONTINUE, RESUME), ui.labels(fake))
      assert.is_false(ui.button(fake, CONTINUE).enabled)
      assert.same({ title = CONTINUE, text = NONE }, ui.button(fake, CONTINUE).tooltip)
      assert.is_true(ui.button(fake, RESUME).enabled)
      -- Resume leveling guide still ends the route
      ui.button(fake, RESUME).fn()
      assert.is_false(Journey.running())
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)

    it("a running route with nothing left: Turn in finished quests greyed out with the tooltip", function()
      load()
      Journey.start()
      fake.flush()
      ns.UI.open()
      assert.same({ "Turn-in route · 1 of 4", RUNNING_TIP }, tipOf(btn(TURN_IN)))
      fake.setState(undone())
      assert.is_false(btn(TURN_IN):IsEnabled())
      assert.same({ TURN_IN, NONE }, tipOf(btn(TURN_IN)))
      assert.same({}, env.errors)
    end)
  end)

  describe("with quests to turn in, nothing changes", function()
    it("Turn in finished quests and Continue turn-in route are enabled with their own tooltips", function()
      load()
      ns.UI.open()
      assert.is_true(btn(TURN_IN):IsEnabled())
      assert.same({ TURN_IN, TURN_IN_TIP }, tipOf(btn(TURN_IN)))
      minimap()
      assert.is_true(ui.button(fake, TURN_IN).enabled)
      assert.same({ title = TURN_IN, text = TURN_IN_TIP }, ui.button(fake, TURN_IN).tooltip)
      section()
      assert.is_true(ui.button(fake, TURN_IN).enabled)
      pausedRoute()
      ns.UI.open()
      assert.is_true(btn(CONTINUE):IsEnabled())
      assert.same({ CONTINUE, CONTINUE_TIP }, tipOf(btn(CONTINUE)))
      minimap()
      assert.is_true(ui.button(fake, CONTINUE).enabled)
      section()
      assert.is_true(ui.button(fake, CONTINUE).enabled)
      -- a click continues the route, as before
      fake.click(btn(CONTINUE), "LeftButton")
      assert.is_false(Guide.paused())
      assert.is_true(Journey.active())
      assert.same({ 965, "turnin" }, { Guide.target().questID, Guide.target().kind })
      assert.equal(0, count(NONE_LINE))
      assert.same({}, env.errors)
    end)
  end)

  describe("a start or a continue that still comes goes back to the leveling guide", function()
    -- the book, then each menu: a stale enabled entry (the advisor's last result still lists the
    -- quests; the log read now does not)
    local CLICKS = {
      book = function(label) fake.click(btn(label), "LeftButton") end,
      minimap = function(label) minimap(); ui.button(fake, label).fn() end,
      section = function(label) section(); ui.button(fake, label).fn() end,
    }

    for _, how in ipairs({ "book", "minimap", "section" }) do
      it("a stale Continue turn-in route (" .. how .. "): the chat line once, the route ends, the guide levels", function()
        pausedRoute()
        ns.UI.open()
        assert.is_true(btn(CONTINUE):IsEnabled())
        local continues = ui.spy(Guide, "continue")
        ns.Adapter.snapshot = function() return undone() end -- no new result yet
        CLICKS[how](CONTINUE)
        assert.equal(0, continues.n)
        backToLeveling()
      end)
    end

    for _, how in ipairs({ "book", "minimap", "section" }) do
      it("a stale Turn in finished quests (" .. how .. "): the chat line once, the paused guide levels again", function()
        load()
        Guide.pause()
        ns.UI.open()
        assert.is_true(btn(TURN_IN):IsEnabled())
        ns.Adapter.snapshot = function() return withDone({}) end -- handed in, no new result yet
        CLICKS[how](TURN_IN)
        backToLeveling()
        -- the next result greys the entry out
        fake.setState(withDone({}))
        assert.is_false(btn(TURN_IN):IsEnabled())
      end)
    end

    it("a click on the greyed-out Continue turn-in route that comes anyway", function()
      pausedRoute()
      ns.UI.open()
      fake.setState(undone())
      local b = btn(CONTINUE)
      assert.is_false(b:IsEnabled())
      b:GetScript("OnClick")(b, "LeftButton") -- the fake's click skips a disabled button
      backToLeveling()
    end)

    it("/advisor journey with nothing to turn in", function()
      load({ state = withDone({}) })
      Guide.pause()
      local plans = ui.spy(ns.Journey, "plan")
      ns.Slash.handle("journey")
      assert.equal(1, plans.n)
      backToLeveling()
      -- with the guide off it turns it on, on the leveling route
      load({ state = withDone({}), chardb = { settings = { guide = false } } })
      ns.Slash.handle("journey")
      backToLeveling()
    end)

    it("/advisor journey while a route runs and its quests went: the route ends quietly", function()
      load()
      Journey.start()
      fake.flush()
      ns.Adapter.snapshot = function() return undone() end
      ns.Slash.handle("journey")
      backToLeveling()
    end)

    it("a route whose last quests can only be turned in by hand: their names, then the leveling guide", function()
      load({ state = withDone({ 840 }), patch = function(data) data.zones[1411].kind = "city" end })
      Guide.pause()
      assert.same({ false, "nothing" }, { Journey.start() })
      assert.is_true(ui.said(out, "Turn in yourself: Conscript of the Horde"))
      assert.equal(0, count(NONE_LINE))
      assert.is_false(Journey.running())
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)
  end)

  describe("a saved route after a /reload whose quests went meanwhile", function()
    local PAUSED = { paused = true, why = "menu" }

    it("a /reload: back to the leveling guide, the chat line once", function()
      load({ state = withDone({}), chardb = { journey = true, guideState = PAUSED } })
      assert.is_true(Guide.paused())
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      backToLeveling()
      for _, e in ipairs({ "QUEST_LOG_UPDATE", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do
        ns.Events.dispatch(e, false, true)
      end
      assert.equal(1, count(NONE_LINE))
      assert.is_false(Journey.running())
    end)

    it("a login: the log is read once more at its first update, then the same, the chat line once", function()
      load({ state = withDone({}), chardb = { journey = true, guideState = PAUSED } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", true, false)
      assert.equal(0, count(NONE_LINE))
      assert.is_true(Journey.running())
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      backToLeveling()
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      assert.equal(1, count(NONE_LINE))
    end)

    it("quests left: the route is planned again as before, quietly", function()
      load({ state = withDone({ 966, 1081 }), chardb = { journey = true } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_true(Journey.active())
      assert.equal(0, count(NONE_LINE))
      assert.same({}, env.errors)
    end)
  end)

  -- The edge parked in 0.8.0: a saved route with no steps yet (not planned again after the
  -- /reload) and the guide paused offered "Continue turn-in route", whose Guide.continue led to
  -- the leveling route.
  describe("Journey.continuable: a route with steps and something to turn in", function()
    it("true only paused mid-route with quests to turn in", function()
      load()
      assert.is_false(Journey.continuable()) -- no route
      Journey.start()
      assert.is_false(Journey.continuable()) -- the guide runs it
      Guide.pause()
      assert.is_true(Journey.continuable())
      fake.setState(undone())
      assert.is_false(Journey.continuable()) -- nothing to turn in
      fake.setState(withDone(FOUR))
      assert.is_true(Journey.continuable())
      Guide.setEnabled(false) -- off ends the route
      assert.is_false(Journey.continuable())
    end)

    it("a quest handed in during the route no longer counts, even in an older result", function()
      pausedRoute()
      local s = withDone({ 965, 966, 4730 })
      s.log[1081] = { complete = false }
      fake.setState(s)
      assert.is_true(Journey.continuable())
      for _, id in ipairs({ 965, 966, 4730 }) do ns.Events.dispatch("QUEST_TURNED_IN", id, 100, 0) end
      assert.is_true(Journey.active()) -- the boat and 1081's stop are left
      assert.is_false(Journey.continuable())
      assert.same({ CONTINUE, false, CONTINUE, NONE }, { Journey.entry() })
      assert.same({}, env.errors)
    end)

    it("a saved route waiting to be planned again, the guide paused: no Continue, a click changes nothing", function()
      load({ state = withDone(FOUR, { mapID = 9999 }), chardb = { journey = true, guideState = { paused = true } } })
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
      assert.is_true(Journey.running())
      assert.is_false(Journey.active())
      assert.is_true(Guide.paused())
      assert.is_false(Journey.continuable())
      local label, enabled, title, text = Journey.entry()
      assert.same({ TURN_IN, false, TURN_IN, RUNNING_TIP }, { label, enabled, title, text })
      local continues, starts = ui.spy(Guide, "continue"), ui.spy(Journey, "start")
      ns.UI.Menu.turnIn()
      assert.equal(0, continues.n)
      assert.equal(0, starts.n)
      assert.is_true(Guide.paused())
      assert.is_true(Journey.running())
      -- Resume leveling guide is the way back
      ns.UI.Menu.resumeLeveling()
      assert.is_false(Journey.running())
      assert.is_false(Guide.paused())
      assert.same({}, env.errors)
    end)
  end)

  describe("no cost per render", function()
    it("Journey.available is read once per refresh of the book and once per menu", function()
      load()
      ns.UI.open()
      fake.flush()
      local reads = ui.spy(Journey, "available")
      Guide.pause() -- one refresh of the book's row
      assert.equal(1, reads.n)
      reads.n = 0
      minimap()
      assert.equal(1, reads.n)
      reads.n = 0
      section()
      assert.equal(1, reads.n)
      assert.same({}, env.errors)
    end)
  end)
end)
