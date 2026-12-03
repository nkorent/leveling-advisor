-- 1.2.0 Task 3: the first-run welcome window and the guided tour (UI/Tour.lua; spec
-- docs/superpowers/specs/2026-12-03-120-tour-and-prompts-design.md, goal 1). The texts are the
-- approved mockup's. The zone prompt's demo (Contract P, UI/ZonePrompt.lua) is the real one in
-- step 8's first case, a fake in the others.
local ui = require("spec.helpers.ui")

local PEW = "PLAYER_ENTERING_WORLD"
local SEEN = { tourSeen = true } -- the saved variables of a player who has seen the welcome
local NO_GUIDE = { settings = { guide = false } }

local function load(opts)
  opts = opts or {}
  opts.state = opts.state or "S18"
  if opts.minimap == nil then opts.minimap = true end
  if opts.db == nil then opts.db = SEEN end
  local ns, env, fake, out = ui.load(opts)
  fake.flush()
  return ns, env, fake, out, ns.Tour
end

local function welcome(fake) return fake.named("LevelingAdvisorTourWelcome") end
local function card(fake) return fake.named("LevelingAdvisorTourCard") end
local function done(fake) return fake.named("LevelingAdvisorTourDone") end
local function ring(fake) return fake.named("LevelingAdvisorTourRing") end
local function shown(w) return w ~= nil and w:IsShown() == true end

-- "Step N of 8" while a card shows, else nil.
local function counter(fake)
  local c = card(fake)
  return shown(c) and c.counter:GetText() or nil
end

-- The ring's two corners: { point, region, relPoint, x, y } each.
local function corners(r)
  return { r:GetPoint(1) }, { r:GetPoint(2) }
end

-- The card in the screen's centre with no ring.
local function centred(env, fake)
  return not shown(ring(fake)) and card(fake):GetNumPoints() == 1
    and select(2, card(fake):GetPoint(1)) == env.UIParent and (card(fake):GetPoint(1)) == "CENTER"
end

-- Escape: the client hides every shown frame UISpecialFrames names (CloseSpecialWindows).
local function escape(env)
  for _, name in ipairs(env.UISpecialFrames) do
    local f = env[name]
    if f and f:IsShown() then f:Hide() end
  end
end

-- The card's follow tick: dt seconds after the last one.
local function tick(fake, dt)
  local c = card(fake)
  c:GetScript("OnUpdate")(c, dt)
end

local function minimapButton(fake) return fake.named("LevelingAdvisorMinimapButton") end

-- Our waypoint for quest 966's objectives: the section shows its step.
local function sectionStep(ns, fake)
  assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
    task = { actions = { { 966, "objective" } } } }, { quiet = true }))
  fake.flush()
end

describe("the welcome window", function()
  it("shows once, a few seconds after the player enters the world; Not now marks it seen", function()
    local ns, env, fake, _, Tour = load({ db = {} })
    local delays = {}
    local after = env.C_Timer.After
    env.C_Timer.After = function(s, fn)
      delays[#delays + 1] = s
      return after(s, fn)
    end
    assert.is_false(shown(welcome(fake)))
    ns.Events.dispatch(PEW, true, false)
    assert.is_false(shown(welcome(fake))) -- a few seconds later
    assert.is_true(delays[#delays] >= 2)
    fake.flush()
    local w = welcome(fake)
    assert.is_true(shown(w))
    assert.is_true(Tour.active())
    assert.equal("Welcome to Leveling Advisor", w.title:GetText())
    assert.equal("FULLSCREEN_DIALOG", w:GetFrameStrata())
    fake.click(w.notNow)
    assert.is_false(shown(w))
    assert.is_false(Tour.active())
    assert.is_true(env.LevelingAdvisorDB.tourSeen)
    -- the next loading screen: never again
    ns.Events.dispatch(PEW, false, false)
    fake.flush()
    assert.is_false(shown(w))
    assert.same({}, env.errors)
  end)

  it("never shows once seen", function()
    local ns, env, fake, _, Tour = load()
    ns.Events.dispatch(PEW, true, false)
    fake.flush()
    assert.is_false(shown(welcome(fake)))
    assert.is_false(Tour.active())
    assert.same({}, env.errors)
  end)

  it("waits for the end of a fight", function()
    local ns, env, fake, _, Tour = load({ db = {} })
    fake.combat(true)
    ns.Events.dispatch(PEW, true, false)
    fake.flush()
    assert.is_false(shown(welcome(fake)))
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_true(shown(welcome(fake)))
    assert.is_true(Tour.active())
    assert.same({}, env.errors)
  end)

  it("Start the tour marks it seen and shows step 1", function()
    local ns, env, fake = load({ db = {} })
    ns.Events.dispatch(PEW, true, false)
    fake.flush()
    local w = welcome(fake)
    assert.equal("Start the tour", w.start:GetText())
    fake.click(w.start)
    assert.is_true(env.LevelingAdvisorDB.tourSeen)
    assert.is_false(shown(w))
    assert.equal("Step 1 of 8", counter(fake))
    assert.same({}, env.errors)
  end)

  it("has the mockup's three lines, the note and two buttons", function()
    local _, env, fake, _, Tour = load()
    Tour.start(0)
    local w = welcome(fake)
    local texts = {}
    for i, fs in ipairs(w.lines) do texts[i] = fs:GetText() end
    assert.same({
      "|cffffd100Where to level next.|r The best zones and dungeons for your level, with the time they take.",
      "|cffffd100Step by step.|r Your quests in the fastest order, with the way on the map and the minimap.",
      "|cffffd100Always in view.|r Your current step sits beside the quest tracker.",
    }, texts)
    assert.equal("A short tour shows you where everything is. It takes about a minute.", w.note:GetText())
    assert.equal("Not now", w.notNow:GetText())
    assert.same({}, env.errors)
  end)
end)

describe("the tour", function()
  it("Next, Back and Skip tour move between the steps, the welcome and the closing window", function()
    local _, env, fake, _, Tour = load()
    Tour.start(1)
    local c = card(fake)
    assert.equal("Step 1 of 8", counter(fake))
    assert.equal("Your Leveling Advisor button", c.title:GetText())
    assert.equal("The book on the minimap opens the advisor. Right-click it for the menu.", c.body:GetText())
    assert.equal("Click the glowing button, or press Next.", c.hint:GetText())
    assert.is_true(c.hint:IsShown())
    for n = 2, 8 do
      fake.click(c.next)
      assert.equal("Step " .. n .. " of 8", counter(fake))
    end
    assert.equal("Changing zones", c.title:GetText())
    assert.is_false(c.hint:IsShown()) -- only step 1 has a hint
    fake.click(c.next)
    assert.is_false(shown(c))
    assert.is_false(shown(ring(fake)))
    local d = done(fake)
    assert.is_true(shown(d))
    assert.equal("You're ready", d.title:GetText())
    fake.click(d.finish)
    assert.is_false(shown(d))
    assert.is_false(Tour.active())
    -- Back, and Back from step 1: the welcome window
    Tour.start(5)
    fake.click(c.back)
    assert.equal("Step 4 of 8", counter(fake))
    Tour.start(1)
    fake.click(c.back)
    assert.is_false(shown(c))
    assert.is_true(shown(welcome(fake)))
    -- Skip tour: the closing window
    Tour.start(3)
    fake.click(c.skip)
    assert.is_false(shown(c))
    assert.is_true(shown(done(fake)))
    assert.same({}, env.errors)
  end)

  it("a click on the minimap button during step 1 goes on to step 2", function()
    local ns, env, fake, _, Tour = load()
    Tour.start(1)
    fake.click(minimapButton(fake))
    assert.equal("Step 2 of 8", counter(fake))
    assert.is_true(ns.UI.isShown())
    -- on another step a click is the button's own
    Tour.start(4)
    fake.click(minimapButton(fake))
    assert.equal("Step 4 of 8", counter(fake))
    assert.same({}, env.errors)
  end)

  describe("rings its target", function()
    it("step 1: the minimap button; hidden, the card is centred with no ring", function()
      local ns, env, fake, _, Tour = load()
      local btn = minimapButton(fake)
      Tour.start(1)
      local r = ring(fake)
      assert.is_true(shown(r))
      assert.equal("FULLSCREEN_DIALOG", r:GetFrameStrata())
      local tl, br = corners(r)
      assert.same({ "TOPLEFT", btn, "TOPLEFT" }, { tl[1], tl[2], tl[3] })
      assert.same({ "BOTTOMRIGHT", btn, "BOTTOMRIGHT" }, { br[1], br[2], br[3] })
      -- the card beside the ring
      assert.equal(r, select(2, card(fake):GetPoint(1)))
      ns.Settings.set("minimap", false)
      Tour.start(1)
      assert.is_true(centred(env, fake))
      assert.same({}, env.errors)
    end)

    it("steps 2 and 3: the book's cards, then its route page; the tour opens and closes the book", function()
      local ns, env, fake, _, Tour = load()
      local MainView = ns.UI.MainView
      assert.is_false(ns.UI.isShown())
      Tour.start(2)
      assert.is_true(ns.UI.isShown())
      assert.equal("main", ns.UI.current().kind)
      local first, last = MainView.cardFrames()
      assert.is_truthy(first)
      local tl, br = corners(ring(fake))
      assert.equal(first, tl[2])
      assert.equal(last, br[2])
      Tour.start(3)
      assert.is_true(ns.UI.isShown())
      tl, br = corners(ring(fake))
      assert.equal(MainView.routePage(), tl[2])
      assert.equal(MainView.routePage(), br[2])
      Tour.start(4)
      assert.is_false(ns.UI.isShown())
      -- a book the player had open stays open
      ns.UI.open()
      Tour.start(2)
      Tour.start(4)
      assert.is_true(ns.UI.isShown())
      assert.same({}, env.errors)
    end)

    it("step 4: the section's current step; step 5: the section, else the minimap button", function()
      local ns, env, fake, _, Tour = load({ chardb = NO_GUIDE })
      sectionStep(ns, fake)
      local Section = ns.UI.Section
      assert.is_true(Section.frame.block:IsVisible())
      Tour.start(4)
      assert.equal(Section.frame.block, (select(2, ring(fake):GetPoint(1))))
      Tour.start(5)
      assert.equal(Section.frame, (select(2, ring(fake):GetPoint(1))))
      ns.Settings.set("taskBox", false)
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      Tour.start(5)
      assert.equal(minimapButton(fake), (select(2, ring(fake):GetPoint(1))))
      Tour.start(4)
      assert.is_true(centred(env, fake))
      assert.same({}, env.errors)
    end)

    it("step 7: the compass; once it hides, at the next tick the card is centred", function()
      local ns, env, fake, _, Tour = load()
      local compass = ns.UI.Compass.frame
      compass:Show()
      Tour.start(7)
      assert.equal(compass, (select(2, ring(fake):GetPoint(1))))
      compass:Hide()
      tick(fake, 0.2)
      assert.is_true(shown(ring(fake))) -- not yet: at most every 0.5 s
      tick(fake, 0.3)
      assert.is_true(centred(env, fake))
      compass:Show()
      tick(fake, 0.5)
      assert.equal(compass, (select(2, ring(fake):GetPoint(1))))
      assert.same({}, env.errors)
    end)
  end)

  describe("step 6: the world map", function()
    -- the map's scroll container at a screen rect; OpenWorldMap shows the map, HideUIPanel hides it
    local function withMap(env, fake)
      local map = env.WorldMapFrame
      map:Hide()
      local sc = fake.newFrame("Frame", nil, map)
      map.ScrollContainer = sc
      local rect = { 100, 200, 600, 400 }
      function sc:GetRect() return rect[1], rect[2], rect[3], rect[4] end
      function sc:GetEffectiveScale() return 1 end
      function env.UIParent:GetEffectiveScale() return 1 end
      local calls = { open = 0, hide = 0 }
      env.OpenWorldMap = function() calls.open = calls.open + 1; map:Show() end
      env.HideUIPanel = function(f) calls.hide = calls.hide + 1; f:Hide() end
      return map, sc, rect, calls
    end

    it("opens out of combat, rings its scroll container by its rect, and closes on the next step", function()
      local _, env, fake, _, Tour = load({ worldMap = true })
      local map, _, rect, calls = withMap(env, fake)
      Tour.start(6)
      assert.is_true(map:IsShown())
      assert.equal(1, calls.open)
      local r = ring(fake)
      assert.same({ "BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", 94, 194 }, { r:GetPoint(1) })
      assert.same({ 612, 412 }, { r:GetWidth(), r:GetHeight() })
      -- the rect is read again at most every 0.5 s
      rect[1] = 150
      tick(fake, 0.4)
      assert.same({ "BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", 94, 194 }, { r:GetPoint(1) })
      tick(fake, 0.1)
      assert.same({ "BOTTOMLEFT", env.UIParent, "BOTTOMLEFT", 144, 194 }, { r:GetPoint(1) })
      fake.click(card(fake).next)
      assert.equal("Step 7 of 8", counter(fake))
      assert.is_false(map:IsShown())
      assert.equal(1, calls.hide)
      assert.same({}, env.errors)
    end)

    it("leaves a map the player opened open, and opens none in combat", function()
      local ns, env, fake, _, Tour = load({ worldMap = true })
      local map, _, _, calls = withMap(env, fake)
      map:Show()
      Tour.start(6)
      Tour.start(7)
      assert.is_true(map:IsShown())
      assert.same({ open = 0, hide = 0 }, calls)
      map:Hide()
      fake.combat(true)
      Tour.start(6)
      assert.is_false(map:IsShown())
      assert.is_false(shown(card(fake)))
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.is_true(map:IsShown())
      assert.equal("Step 6 of 8", counter(fake))
      assert.same({}, env.errors)
    end)

    it("without a world map the card is centred", function()
      local _, env, fake, _, Tour = load()
      Tour.start(6)
      assert.is_true(centred(env, fake))
      assert.same({}, env.errors)
    end)
  end)

  describe("step 8: the zone prompt's demo", function()
    local DEMO = "You're in Feralas now. Plan your route here?"

    -- UI/ZonePrompt.lua, loaded with the TOC (1.2.0 integration)
    it("with the real zone prompt: the sample question, ringed, its buttons doing nothing", function()
      local ns, env, fake, _, Tour = load()
      local plan = ns.Advisor.routePlan()
      Tour.start(8)
      local prompt = assert(ns.ZonePrompt.frame())
      assert.equal(prompt, fake.named("LevelingAdvisorZonePromptFrame"))
      assert.is_true(fake.visible(prompt))
      assert.equal(DEMO, prompt.text:GetText())
      assert.same({ "Plan here", "Keep my route" }, { prompt.yes:GetText(), prompt.no:GetText() })
      assert.equal(prompt, (select(2, ring(fake):GetPoint(1))))
      assert.is_true(shown(ring(fake)))
      -- inert: the window stays, the tour stays on its step, the route is the same
      fake.click(prompt.yes)
      fake.click(prompt.no)
      assert.is_true(fake.visible(prompt))
      assert.equal("Step 8 of 8", counter(fake))
      assert.equal(plan, ns.Advisor.routePlan())
      -- the next step ends it
      fake.click(card(fake).next)
      assert.is_false(fake.visible(prompt))
      assert.is_true(shown(done(fake)))
      -- so do Back and the end of the tour
      Tour.start(8)
      assert.is_true(fake.visible(prompt))
      fake.click(card(fake).back)
      assert.is_false(fake.visible(prompt))
      assert.equal("Step 7 of 8", counter(fake))
      Tour.start(8)
      Tour.stop()
      assert.is_false(fake.visible(prompt))
      -- Escape closes both windows and ends the tour
      Tour.start(8)
      escape(env)
      assert.is_false(Tour.active())
      assert.is_false(fake.visible(prompt))
      assert.same({}, env.errors)
    end)

    it("with the real zone prompt: a fight hides the demo with the card, and both come back after it", function()
      local ns, env, fake, _, Tour = load()
      Tour.start(8)
      local prompt = assert(ns.ZonePrompt.frame())
      -- PLAYER_REGEN_DISABLED comes just before the lockdown
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      fake.combat(true)
      assert.is_false(fake.visible(prompt))
      assert.is_false(shown(card(fake)))
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.is_true(fake.visible(prompt))
      assert.equal(DEMO, prompt.text:GetText())
      assert.equal("Step 8 of 8", counter(fake))
      assert.equal(prompt, (select(2, ring(fake):GetPoint(1))))
      -- Escape on the demo alone: at the next tick the card is centred, and the tour goes on
      prompt:Hide()
      tick(fake, 0.5)
      assert.is_true(centred(env, fake))
      assert.is_true(Tour.active())
      fake.click(card(fake).next)
      assert.is_true(shown(done(fake)))
      assert.is_false(fake.visible(prompt))
      assert.same({}, env.errors)
    end)

    it("shows the demo and rings it, and ends it on the next step (a fake zone prompt)", function()
      local ns, env, fake, _, Tour = load()
      local prompt = fake.newFrame("Frame", nil, env.UIParent)
      prompt:Hide()
      local calls = {}
      ns.ZonePrompt = {
        demo = function(on)
          calls[#calls + 1] = on
          prompt:SetShown(on)
          return on and prompt or nil
        end,
        frame = function() return prompt end,
      }
      Tour.start(8)
      assert.same({ true }, calls)
      assert.equal(prompt, (select(2, ring(fake):GetPoint(1))))
      fake.click(card(fake).next)
      assert.same({ true, false }, calls)
      assert.is_true(shown(done(fake)))
      Tour.start(8)
      fake.click(card(fake).back)
      assert.same({ true, false, true, false }, calls)
      assert.equal("Step 7 of 8", counter(fake))
      assert.same({}, env.errors)
    end)

    it("without the zone prompt (an update with a /reload only) the card is centred", function()
      local ns, env, fake, _, Tour = load()
      ns.ZonePrompt = nil
      Tour.start(8)
      assert.is_true(centred(env, fake))
      assert.same({}, env.errors)
    end)
  end)

  it("hides in combat and shows the same step after it", function()
    local ns, env, fake, _, Tour = load()
    Tour.start(2)
    assert.is_true(ns.UI.isShown())
    -- PLAYER_REGEN_DISABLED comes just before the lockdown
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    assert.is_false(shown(card(fake)))
    assert.is_false(shown(ring(fake)))
    assert.is_false(ns.UI.isShown()) -- the book the tour opened
    assert.is_true(Tour.active())
    Tour.start(3) -- a start in combat waits too
    assert.is_false(shown(card(fake)))
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal("Step 3 of 8", counter(fake))
    assert.is_true(ns.UI.isShown())
    assert.same({}, env.errors)
  end)

  it("Escape stops the tour, and on the welcome window it is Not now", function()
    local ns, env, fake, _, Tour = load({ db = {} })
    Tour.start(3)
    escape(env)
    assert.is_false(Tour.active())
    assert.is_false(shown(card(fake)))
    assert.is_false(shown(ring(fake)))
    assert.is_false(ns.UI.isShown())
    assert.is_true(env.LevelingAdvisorDB.tourSeen)
    env.LevelingAdvisorDB.tourSeen = nil
    Tour.start(0)
    escape(env)
    assert.is_false(Tour.active())
    assert.is_true(env.LevelingAdvisorDB.tourSeen)
    -- stopped, the frames' own hides do nothing more
    Tour.start(9)
    assert.is_true(shown(done(fake)))
    Tour.stop()
    assert.is_false(shown(done(fake)))
    assert.same({}, env.errors)
  end)
end)

describe("starting the tour again", function()
  it("Show the tour in the minimap button's menu, after the guide's modes", function()
    local _, env, fake, _, Tour = load()
    fake.click(minimapButton(fake), "RightButton")
    local labels = ui.labels(fake)
    assert.equal("Show the tour", labels[#labels - 1])
    assert.equal("Settings", labels[#labels])
    local item = ui.button(fake, "Show the tour")
    assert.same({ title = "Show the tour", text = Tour.TIP }, item.tooltip)
    item.fn()
    assert.is_true(shown(welcome(fake)))
    assert.same({}, env.errors)
  end)

  it("Show the tour in the section's menu", function()
    local ns, env, fake = load({ chardb = NO_GUIDE })
    sectionStep(ns, fake)
    local h = ns.UI.Section.frame.header
    h:GetScript("OnMouseUp")(h, "RightButton")
    local labels = ui.labels(fake)
    local at
    for i, l in ipairs(labels) do
      if l == "Show the tour" then at = i end
    end
    assert.is_truthy(at)
    assert.equal("Open the book", labels[at + 1])
    ui.button(fake, "Show the tour").fn()
    assert.is_true(shown(welcome(fake)))
    assert.same({}, env.errors)
  end)

  it("a Show the tour button in the settings", function()
    local registered = {}
    local _, env, fake = load({ globals = { Settings = {
      RegisterCanvasLayoutCategory = function(frame)
        registered.frame = frame
        return { GetID = function() return 1 end }
      end,
      RegisterAddOnCategory = function() end,
    } } })
    assert.is_truthy(registered.frame)
    local b = fake.find(function(w) return w.kind == "Button" and w.text == "Show the tour" end)
    assert.is_truthy(b)
    assert.equal("Show the tour", b.laTipTitle)
    fake.click(b)
    assert.is_true(shown(welcome(fake)))
    assert.same({}, env.errors)
  end)

  it("/advisor tour, listed in the help", function()
    local ns, env, fake, out = load()
    ns.Slash.handle("tour")
    assert.is_true(shown(welcome(fake)))
    ns.Slash.handle("help")
    local listed = false
    for _, l in ipairs(out) do
      if l:find("/advisor tour", 1, true) then listed = true end
    end
    assert.is_true(listed)
    assert.same({}, env.errors)
  end)
end)

describe("the tour's look", function()
  it("our own frames at FULLSCREEN_DIALOG; the card 300 px wide; every button has a tooltip", function()
    local _, env, fake, _, Tour = load()
    Tour.start(0)
    Tour.start(1)
    Tour.start(9)
    local frames = { welcome(fake), card(fake), done(fake), ring(fake) }
    for _, f in ipairs(frames) do
      assert.equal("FULLSCREEN_DIALOG", f:GetFrameStrata())
      assert.equal(env.UIParent, f:GetParent())
    end
    assert.equal(300, card(fake):GetWidth())
    local special = {}
    for _, name in ipairs(env.UISpecialFrames) do special[name] = true end
    for _, f in ipairs({ welcome(fake), card(fake), done(fake) }) do
      assert.is_true(special[f:GetName()], f:GetName())
      for _, b in ipairs({ f:GetChildren() }) do
        if b.kind == "Button" then
          assert.is_truthy(b.laTipText, tostring(b.text))
          assert.is_truthy(b.laTipTitle, tostring(b.text))
        end
      end
    end
    local c = card(fake)
    assert.same({ "Back", "Next", "Skip tour" }, { c.back:GetText(), c.next:GetText(), c.skip:GetText() })
    assert.equal("Finish", done(fake).finish:GetText())
    assert.same({}, env.errors)
  end)
end)
