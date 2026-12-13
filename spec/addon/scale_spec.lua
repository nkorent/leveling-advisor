-- 0.6.1 Task 12 (owner, 2026-11-28 22:51): map icon size (pinScale), text size
-- (fontScale) and window size (windowScale): the settings, their sliders on the Options
-- page, and what each one scales.
local ui = require("spec.helpers.ui")
local addon = require("spec.helpers.addon")

local KEYS = { "pinScale", "fontScale", "windowScale", "compassScale" }
local LABELS = { "Map icon size", "Text size", "Window size", "Compass size" }

local function near(a, b) return math.abs(a - b) < 1e-9 end

-- The Blizzard font a Font object of the fake comes from (SetFontObject / CopyFontObject).
local function origin(f)
  while type(f) == "table" do
    local up = rawget(f, "parentFont") or rawget(f, "copyOf")
    if not up then return f end
    f = up
  end
  return nil
end

describe("size settings", function()
  local function setup()
    local ns = addon.load({ "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua" })
    ns.db = { settings = {} }
    return ns
  end

  it("are per account, 1 by default, with the owner's ranges and steps", function()
    local ns = setup()
    local sizes = {} -- the four sizes (Steps shown is a count: see "Steps shown" below)
    for _, k in ipairs(KEYS) do sizes[k] = ns.Settings.RANGES[k] end
    assert.same({
      pinScale = { min = 0.6, max = 1.6, step = 0.1 },
      fontScale = { min = 0.85, max = 1.25, step = 0.05 },
      windowScale = { min = 0.7, max = 1.5, step = 0.05 },
      compassScale = { min = 0.6, max = 2.0, step = 0.1 },
    }, sizes)
    for _, k in ipairs(KEYS) do
      assert.equal(1, ns.Settings.number(k))
      assert.is_nil(ns.Settings.PER_CHARACTER[k])
    end
    ns.Settings.set("fontScale", 1.1)
    assert.equal(1.1, ns.db.settings.fontScale)
    assert.equal(1.1, ns.Settings.number("fontScale"))
  end)

  it("number() clamps a saved value to its range; a value that is not a number reads as the default", function()
    local ns = setup()
    ns.db.settings.pinScale = 9
    assert.equal(1.6, ns.Settings.number("pinScale"))
    ns.db.settings.pinScale = 0.1
    assert.equal(0.6, ns.Settings.number("pinScale"))
    ns.db.settings.fontScale = "big"
    assert.equal(1, ns.Settings.number("fontScale"))
    ns.db.settings.windowScale = 0 / 0 -- NaN
    assert.equal(1, ns.Settings.number("windowScale"))
    ns.db.settings.windowScale = "1.2"
    assert.equal(1.2, ns.Settings.number("windowScale"))
  end)
end)

describe("size sliders on the Options page", function()
  -- The panel frame as the client's Settings API receives it at login.
  local function panel(opts)
    opts = opts or {}
    local registered = {}
    opts.state = opts.state or "S18"
    opts.globals = opts.globals or {}
    opts.globals.Settings = {
      RegisterCanvasLayoutCategory = function(frame)
        registered.frame = frame
        return { GetID = function() return 1 end }
      end,
      RegisterAddOnCategory = function() end,
    }
    local ns, env, fake = ui.load(opts)
    return ns, env, fake, assert(registered.frame)
  end

  local function sliders(fake, frame)
    return fake.findAll(function(w) return w.kind == "Slider" and w.parent == fake.content(frame) end)
  end

  local function y(w) return select(5, w:GetPoint(1)) end

  -- A CreateFrame that errors for the named templates, as a client without them does.
  local function without(...)
    local names = {}
    for _, n in ipairs({ ... }) do names[n] = true end
    return { CreateFrame = function(orig)
      return function(kind, name, parent, template)
        if template and names[template] then error("Couldn't find inherited node '" .. template .. "'") end
        return orig(kind, name, parent, template)
      end
    end }
  end

  it("five labelled sliders under the marker row, with their ranges and steps, then the about line", function()
    local ns, env, fake, frame = panel()
    frame:GetScript("OnShow")(frame)
    local list = sliders(fake, frame)
    assert.equal(5, #list) -- the four sizes, then "Steps shown" (below)
    local markerY = select(5, fake.find(function(w)
      return w.kind == "Button" and w.parent == fake.content(frame) and w.normal ~= nil
    end):GetPoint(1))
    local lastY = markerY
    for i, s in ipairs(list) do
      if i > 4 then break end
      local r = ns.Settings.RANGES[KEYS[i]]
      assert.equal("UISliderTemplateWithLabels", s.template)
      assert.equal(LABELS[i], s.laLabel:GetText())
      assert.equal(fake.content(frame), s.laLabel:GetParent())
      assert.same({ r.min, r.max }, { s:GetMinMaxValues() })
      assert.equal(r.step, s:GetValueStep())
      assert.equal(1, s:GetValue())
      assert.equal("100%", s.laValue:GetText())
      assert.equal(math.floor(r.min * 100 + 0.5) .. "%", s.Low:GetText())
      assert.equal(math.floor(r.max * 100 + 0.5) .. "%", s.High:GetText())
      assert.is_true(y(s.laLabel) < lastY - 20) -- below the previous control
      lastY = y(s)
    end
    -- 0.9.0 Task 4b: "Steps shown" right after "Compass size": a count, not a percentage
    local steps = list[5]
    assert.equal("Steps shown", steps.laLabel:GetText())
    assert.same({ 3, 10 }, { steps:GetMinMaxValues() }) -- 1.12.0: from 3
    assert.equal(1, steps:GetValueStep())
    assert.equal(5, steps:GetValue()) -- 1.5.0: 5 by default (a step is a card now)
    assert.equal("5", steps.laValue:GetText())
    assert.equal("3", steps.Low:GetText())
    assert.equal("10", steps.High:GetText())
    assert.is_true(y(steps.laLabel) < lastY - 20)
    lastY = y(steps)
    local about = fake.find(function(w)
      return w.kind == "FontString" and w.parent == fake.content(frame) and w.text == ns.Settings.aboutLine()
    end)
    assert.is_true(y(about) < lastY - 17 - 12) -- below the last slider and its range labels
    assert.same({}, env.errors)
  end)

  it("Steps shown saves the whole number, shows it, and has a tooltip", function()
    local ns, env, fake, frame = panel()
    frame:GetScript("OnShow")(frame)
    local s = sliders(fake, frame)[5]
    fake.slide(s, 6.4)
    assert.equal(6, ns.db.settings.sectionSteps)
    assert.equal("6", s.laValue:GetText())
    ns.Settings.set("sectionSteps", 3) -- changed elsewhere: the slider follows
    assert.equal(3, s:GetValue())
    assert.equal("3", s.laValue:GetText())
    assert.equal("Drag to change how many of your next steps are listed, from 3 to 10: in the Leveling Advisor section beside the quest tracker and on the guide page of the book.", ns.Settings.tip("sectionSteps"))
    assert.same({}, env.errors)
  end)

  it("moving a slider saves its setting, snapped to the step, and shows the value", function()
    local ns, env, fake, frame = panel()
    frame:GetScript("OnShow")(frame)
    local list = sliders(fake, frame)
    fake.slide(list[1], 1.44)
    assert.equal(1.4, ns.db.settings.pinScale)
    assert.equal("140%", list[1].laValue:GetText())
    fake.slide(list[2], 1.13)
    assert.equal(1.15, ns.db.settings.fontScale)
    assert.equal("115%", list[2].laValue:GetText())
    fake.slide(list[3], 0.72)
    assert.equal(0.7, ns.db.settings.windowScale)
    assert.equal("70%", list[3].laValue:GetText())
    assert.same({}, env.errors)
  end)

  it("follows a change made elsewhere without writing the setting back", function()
    local ns, env, fake, frame = panel()
    frame:GetScript("OnShow")(frame)
    local s = sliders(fake, frame)[3]
    local writes = {}
    ns.Settings.onChange(function(k, v) writes[#writes + 1] = { k, v } end)
    ns.Settings.set("windowScale", 1.23) -- the window's resize grip saves any value
    assert.equal(1.23, s:GetValue())
    assert.equal("123%", s.laValue:GetText())
    assert.same({ { "windowScale", 1.23 } }, writes)
    assert.equal(1.23, ns.db.settings.windowScale)
    assert.same({}, env.errors)
  end)

  it("a value set from code, not by the mouse, is not saved", function()
    local ns, env, fake, frame = panel()
    frame:GetScript("OnShow")(frame)
    local s = sliders(fake, frame)[2]
    s:SetValue(1.2) -- the client runs OnValueChanged(self, 1.2, false)
    assert.is_nil(ns.db.settings.fontScale)
    assert.equal(1, ns.Settings.number("fontScale"))
    assert.equal("100%", s.laValue:GetText())
    assert.same({}, env.errors)
  end)

  it("shows a saved value out of range clamped", function()
    local _, _, fake, frame = panel({ db = { settings = { pinScale = 5 } } })
    frame:GetScript("OnShow")(frame)
    local s = sliders(fake, frame)[1]
    assert.equal(1.6, s:GetValue())
    assert.equal("160%", s.laValue:GetText())
  end)

  it("falls back to OptionsSliderTemplate", function()
    local ns, env, fake, frame = panel({ wrap = without("UISliderTemplateWithLabels") })
    local list = sliders(fake, frame)
    assert.equal(5, #list)
    assert.equal("OptionsSliderTemplate", list[1].template)
    fake.slide(list[2], 1.2)
    assert.equal(1.2, ns.Settings.get("fontScale"))
    assert.same({}, env.errors)
  end)

  it("without a slider template: no sliders, no error, the about line under the markers; the settings still work", function()
    local ns, env, fake, frame = panel({ wrap = without("UISliderTemplateWithLabels", "OptionsSliderTemplate") })
    frame:GetScript("OnShow")(frame)
    assert.same({}, sliders(fake, frame))
    for _, label in ipairs(LABELS) do assert.is_nil(fake.text(label)) end
    local about = fake.find(function(w)
      return w.kind == "FontString" and w.parent == fake.content(frame) and w.text == ns.Settings.aboutLine()
    end)
    local markerY = select(5, fake.find(function(w)
      return w.kind == "Button" and w.parent == fake.content(frame) and w.normal ~= nil
    end):GetPoint(1))
    assert.is_true(y(about) < markerY - 20)
    ns.Settings.set("fontScale", 1.1)
    assert.equal(1.1, ns.Settings.number("fontScale"))
    assert.same({}, env.errors)
  end)
end)

describe("map icon size (pinScale)", function()
  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.worldMap = true
    local ns, env, fake = ui.load(opts)
    local wm = env.WorldMapFrame
    wm:SetMapID(opts.mapID or 1439)
    wm:Show()
    return ns, env, fake, wm
  end

  local function check(pin, s)
    assert.is_true(near(s, pin.laHolder:GetScale()), "holder scale " .. tostring(pin.laHolder:GetScale()))
    assert.is_true(near(16 * s, pin:GetWidth()) and near(18 * s, pin:GetHeight()), "pin size")
    -- the canvas still scales the pin itself with the map's zoom, from the same limits
    assert.same({ 1, 1.0, 1.2 }, pin.scaling)
  end

  it("1 by default: pins as before", function()
    local _, env, _, wm = open()
    assert.is_true(#wm.pins >= 2)
    for _, pin in ipairs(wm.pins) do check(pin, 1) end
    assert.same({}, env.errors)
  end)

  it("a change redraws the shown pins at once, at the new size, and is saved", function()
    local ns, env, _, wm = open()
    local n = #wm.pins
    ns.Settings.set("pinScale", 1.4)
    assert.equal(1.4, ns.db.settings.pinScale)
    assert.equal(n, #wm.pins)
    for _, pin in ipairs(wm.pins) do check(pin, 1.4) end
    -- the hover look grows from the new size
    local pin = wm.pins[1]
    pin:GetScript("OnEnter")(pin)
    assert.is_true(near(1.35 * 1.4, pin.laHolder:GetScale()))
    pin:GetScript("OnLeave")(pin)
    assert.is_true(near(1.4, pin.laHolder:GetScale()))
    ns.Settings.set("pinScale", 0.6)
    for _, p in ipairs(wm.pins) do check(p, 0.6) end
    assert.same({}, env.errors)
  end)

  it("a saved size draws the pins and the focus pin at that size", function()
    local ns, env, _, wm = open({ db = { settings = { pinScale = 1.2 } } })
    for _, pin in ipairs(wm.pins) do check(pin, 1.2) end
    ns.MapPins.setFocus({ mapID = 1439, x = 12, y = 34, quests = { { id = 999001, name = "A focus quest" } } })
    local focus
    for _, pin in ipairs(wm.pins) do
      if pin.entry.quests[1].sectionKey == "focus" then focus = pin end
    end
    assert.is_truthy(focus)
    check(focus, 1.2)
    assert.same({}, env.errors)
  end)
end)

describe("text size (fontScale)", function()
  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.fonts = true
    local ns, env, fake = ui.load(opts)
    return ns, env, fake, env.CreateFrame("Frame", nil, env.UIParent)
  end

  it("Style.text draws with the addon's copy of the Blizzard font: one per font, the same font at 1", function()
    local ns, env, _, parent = load()
    local Style = ns.UI.Style
    local a, b = Style.text(parent, "QuestFont"), Style.text(parent, nil)
    local f = a:GetFontObject()
    assert.equal("Font", f:GetObjectType())
    assert.equal(env.LevelingAdvisorFontQuestFont, f)
    assert.equal(f, b:GetFontObject())
    assert.same({ env.QuestFont:GetFont() }, { f:GetFont() })
    assert.equal("QuestFont", a.laFont) -- the ink rules still read the Blizzard name
    local small = Style.text(parent, "GameFontNormalSmall", Style.INK)
    assert.are_not.equal(f, small:GetFontObject())
    assert.equal(10, small:GetFontObject():GetFontHeight())
    assert.same({}, env.errors)
  end)

  it("a change re-sizes every addon font (never the Blizzard ones), and text measures again", function()
    local ns, env, _, parent = load()
    local Style = ns.UI.Style
    local a = Style.text(parent, "QuestFont")
    local small = Style.text(parent, "GameFontNormalSmall")
    a:SetWidth(100)
    a:SetText(string.rep("x", 40))
    local h1 = a:GetStringHeight()
    ns.Settings.set("fontScale", 1.2)
    assert.is_true(near(13 * 1.2, a:GetFontObject():GetFontHeight()))
    assert.is_true(near(10 * 1.2, small:GetFontObject():GetFontHeight()))
    assert.equal(13, env.QuestFont:GetFontHeight())
    assert.is_true(a:GetStringHeight() > h1)
    ns.Settings.set("fontScale", 1)
    assert.equal(13, a:GetFontObject():GetFontHeight())
    assert.equal(h1, a:GetStringHeight())
    assert.same({}, env.errors)
  end)

  it("a saved text size applies from the first font string", function()
    local ns, env, _, parent = load({ db = { settings = { fontScale = 1.25 } } })
    local a = ns.UI.Style.text(parent, "QuestTitleFont")
    assert.is_true(near(18 * 1.25, a:GetFontObject():GetFontHeight()))
    assert.same({}, env.errors)
  end)

  it("our fonts inherit from the Blizzard ones; a change keeps each string's own colour and shadow", function()
    local ns, env, _, parent = load()
    local Style = ns.UI.Style
    local ink = Style.text(parent, "GameFontNormalSmall", Style.INK) -- ink drops the shadow
    local gold = Style.text(parent, "GameFontNormal")
    gold:SetTextColor(1, 0.82, 0)
    gold:SetShadowOffset(1, -1)
    local f = ink:GetFontObject()
    assert.equal(env.GameFontNormalSmall, f:GetFontObject()) -- by reference, not a snapshot
    ns.Settings.set("fontScale", 1.2)
    ns.Settings.set("fontScale", 1)
    ns.Settings.set("fontScale", 0.9)
    assert.same({ Style.INK[1], Style.INK[2], Style.INK[3] }, { ink:GetTextColor() })
    assert.same({ 0, 0 }, { ink:GetShadowOffset() })
    assert.same({ 0, 0, 0, 0 }, { ink:GetShadowColor() })
    assert.same({ 1, 0.82, 0 }, { gold:GetTextColor() })
    assert.same({ 1, -1 }, { gold:GetShadowOffset() })
    -- size 1 is the Blizzard font again: a later change to it (a font addon) reaches our text
    ns.Settings.set("fontScale", 1)
    env.GameFontNormalSmall:SetFont("Fonts\\ARIALN.TTF", 11, "")
    assert.same({ "Fonts\\ARIALN.TTF", 11, "" }, { f:GetFont() })
    assert.same({}, env.errors)
  end)

  it("the section (built at login) takes the saved size", function()
    local ns, env, fake = load({ db = { settings = { fontScale = 1.25 } } })
    local header = fake.text("Leveling Advisor")
    assert.equal(ns.UI.Section.frame.header, header:GetParent())
    assert.is_true(near(12 * 1.25, header:GetFontObject():GetFontHeight()))
    assert.is_true(near(12 * 1.25, ns.UI.Section.frame.title:GetFontObject():GetFontHeight()))
    -- with the tracker's fonts too
    local ns2, env2, fake2 = load({ trackerTemplates = true, db = { settings = { fontScale = 1.25 } } })
    assert.is_true(near(14 * 1.25, fake2.text("Leveling Advisor"):GetFontObject():GetFontHeight()))
    assert.is_true(near(12 * 1.25, ns2.UI.Section.frame.title:GetFontObject():GetFontHeight()))
    assert.same({}, env.errors)
    assert.same({}, env2.errors)
  end)

  it("without CreateFont the Blizzard font names stay", function()
    local ns, env = ui.load({ state = "S18" })
    local a = ns.UI.Style.text(env.CreateFrame("Frame", nil, env.UIParent), "QuestFont")
    assert.equal("QuestFont", a:GetFontObject())
    ns.Settings.set("fontScale", 1.2) -- nothing to re-size, no error
    assert.same({}, env.errors)
  end)

  it("fixed heights that hold text grow with it: list rows, quest rows, route steps", function()
    local ns = load()
    local UI, Model = ns.UI, ns.UI.Model
    local rec = { sections = { { key = "here", title = "Here", rows = { { questID = 1 } } } } }
    local step = { quests = { {}, {} } }
    local function heights()
      local out = {}
      for _, e in ipairs(Model.questList(rec, {})) do out[#out + 1] = e.height end
      return out
    end
    assert.same({ 26, 44 }, heights())
    assert.equal(44, UI.QuestRow.height())
    assert.equal(30 + 2 * 18 + 18, Model.stepHeight(step))
    assert.equal(40, Model.questList({ sections = {} }, {})[1].height)
    ns.Settings.set("fontScale", 1.25)
    assert.same({ 33, 55 }, heights())
    assert.equal(55, UI.QuestRow.height())
    assert.equal(38 + 2 * 23 + 23, Model.stepHeight(step))
    assert.equal(50, Model.questList({ sections = {} }, {})[1].height)
  end)

  it("a change refreshes the open book: the list rows measure again", function()
    local ns, env, fake = load()
    ns.UI.open()
    local box = fake.scrollBoxes[1]
    local function extents()
      local out = {}
      for _, r in ipairs(box.rows) do out[r.extent] = true end
      return out
    end
    -- headers, quest rows, and "Your route"'s steps with one and two quest lines (0.6.1 Task 14)
    assert.same({ [26] = true, [44] = true, [30 + 18 + 18] = true, [30 + 2 * 18 + 18] = true }, extents())
    local quest
    for _, r in ipairs(box.rows) do if r.element.kind == "quest" then quest = r end end
    assert.equal(-25, select(5, quest.frame.laQuest.sub:GetPoint(1)))
    ns.Settings.set("fontScale", 1.2)
    assert.same({ [31] = true, [53] = true, [36 + 22 + 22] = true, [36 + 2 * 22 + 22] = true }, extents())
    for _, r in ipairs(box.rows) do if r.element.kind == "quest" then quest = r end end
    assert.equal(-30, select(5, quest.frame.laQuest.sub:GetPoint(1)))
    assert.same({}, env.errors)
  end)

  it("a change refreshes the section, which grows with its text", function()
    local KILL = "Marine Tidehunter"
    local ns, env, fake = load({ chardb = { settings = { guide = false } },
      patch = function(data) data.quests[966][26] = { { 1, 3371, KILL, 10 } } end })
    fake.flush()
    fake.setLog(966, { objectives = { { text = KILL .. " slain: 3/10", type = "monster", finished = false,
      numFulfilled = 3, numRequired = 10 } } })
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56, y = 26, quests = {},
      task = { actions = { { 966, "objective" } } } }, { quiet = true }))
    fake.flush()
    local box = ns.UI.Section.frame
    assert.is_true(box:IsShown())
    local header = fake.text("Leveling Advisor")
    assert.equal(env.LevelingAdvisorFontGameFontNormal, header:GetFontObject())
    local h1 = box:GetHeight()
    ns.Settings.set("fontScale", 1.25)
    fake.flush()
    assert.is_true(box:GetHeight() > h1)
    assert.same({}, env.errors)
  end)
end)

describe("text size on the quest detail page and the giver ribbon", function()
  it("the unlock rows, the blocks under their headings and the giver lines move down with the text", function()
    local ns, env = ui.load({ state = "S18", fonts = true })
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 967 }) -- a 2-step unlock path
    local d = ns.UI.RouteView.detail
    local up = d.parts.unlock
    local function shownRows()
      local out = {}
      for _, r in ipairs(up.rows) do if r:IsShown() then out[#out + 1] = r end end
      return out
    end
    local rows = shownRows()
    assert.equal(3, #rows)
    assert.equal(36, rows[1]:GetHeight())
    assert.equal(-20, select(5, rows[1].sub:GetPoint(1)))
    local unlockH = d.byName.unlock.height
    local why = d.parts.why
    assert.equal(-24, select(5, why.body:GetPoint(1)))
    local g = d.parts.giver
    assert.same({ -23, -38 }, { select(5, g.coords:GetPoint(1)), select(5, g.status:GetPoint(1)) })

    ns.Settings.set("fontScale", 1.25) -- the open book renders again
    rows = shownRows()
    assert.equal(3, #rows)
    assert.equal(45, rows[1]:GetHeight())
    assert.equal(-25, select(5, rows[1].sub:GetPoint(1)))
    assert.is_true(d.byName.unlock.height >= unlockH + 3 * 9)
    assert.equal(-30, select(5, why.body:GetPoint(1)))
    assert.same({ -29, -48 }, { select(5, g.coords:GetPoint(1)), select(5, g.status:GetPoint(1)) })
    assert.same({}, env.errors)
  end)

  it("the Unlock Path's Show all fits its label at the text size", function()
    -- Fold Target (8207) needs a line of six (8201 .. 8206); five are done and fold into one row
    local function Q(name, all)
      local r = {}
      r[1] = name; r[2] = 1; r[5] = 15; r[6] = 18; r[7] = 1
      r[8] = 1439; r[9] = 0; r[11] = { 1, 3649, 1439, 37.4, 40.1 }; r[12] = { 1, 3649, 1439, 37.4, 40.1 }
      r[14] = "Objective of " .. name; r[17] = 1000; r[18] = 1
      if all then r[19] = { all = all } end
      return r
    end
    local done = { [4762] = true, [965] = true }
    for i = 1, 5 do done[8200 + i] = true end
    local ns, env, fake = ui.load({ fonts = true, state = ui.with("S18", { completed = done }),
      patch = function(data)
        data.quests[8201] = Q("Fold Step 1")
        for i = 2, 6 do data.quests[8200 + i] = Q("Fold Step " .. i, { 8200 + i - 1 }) end
        data.quests[8207] = Q("Fold Target", { 8206 })
      end })
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 8207 })
    local up = ns.UI.RouteView.detail.parts.unlock
    assert.is_true(fake.visible(up.showAll))
    assert.equal("Show all", up.showAll:GetText())
    assert.same({ 48, 16 }, { up.showAll:GetSize() })
    ns.Settings.set("fontScale", 1.25)
    assert.is_true(fake.visible(up.showAll))
    assert.same({ 60, 20 }, { up.showAll:GetSize() })
    assert.same({}, env.errors)
  end)

  it("the giver ribbon grows with the text", function()
    local ns, env, fake = ui.load({ state = "S18", fonts = true, questFrame = true,
      db = { settings = { fontScale = 1.25 } } })
    fake.questID = 4763
    ns.Events.dispatch("QUEST_DETAIL")
    env.QuestFrame:Show()
    local r = fake.named("LevelingAdvisorGiverRibbon")
    assert.is_true(fake.visible(r))
    assert.same({ 260, 45 }, { r:GetSize() })
    assert.same({}, env.errors)
  end)
end)

-- The defaults change nothing: with the client's font objects (our copies at size 1) every
-- widget the book, the detail page and the section make has the same text, place, size and
-- look as with the Blizzard font names, and the chat output is the same.
describe("the default sizes", function()
  local KILL = "Marine Tidehunter"

  local function run(fonts)
    local ns, env, fake, out = ui.load({ state = "S18", fonts = fonts, worldMap = true,
      chardb = { settings = { guide = false } },
      patch = function(data) data.quests[966][26] = { { 1, 3371, KILL, 10 } } end })
    fake.flush()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 967 })
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local d = ns.Advisor.last.rec.dungeon
    if d then ns.UI.show({ kind = "dungeon", key = d.key }) end
    ns.UI.back()
    ns.UI.back()
    fake.setLog(966, { objectives = { { text = KILL .. " slain: 3/10", type = "monster", finished = false,
      numFulfilled = 3, numRequired = 10 } } })
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56, y = 26, quests = {},
      task = { actions = { { 966, "objective" } } } }, { quiet = true }))
    fake.flush()
    env.WorldMapFrame:SetMapID(1439)
    env.WorldMapFrame:Show()
    return fake, out, env
  end

  local function snapshot(fake)
    local index = {}
    for i, w in ipairs(fake.widgets) do index[w] = i end
    local rows = {}
    for i, w in ipairs(fake.widgets) do
      local points = {}
      for j, p in ipairs(w.points) do
        points[j] = { p[1], p[2] and (index[p[2]] or tostring(p[2].kind)) or false, p[3], p[4], p[5] }
      end
      local text = w.text
      if type(text) == "table" then text = "(a field)" end -- a frame's own field named text
      rows[i] = { kind = w.kind, text = text, shown = w.shown, points = points,
        width = w.width, height = w.height, scale = w.scale, textColor = w.textColor,
        wordWrap = w.wordWrap, justifyH = w.justifyH, stringH = w.kind == "FontString" and w:GetStringHeight() or nil,
        stringW = w.kind == "FontString" and w:GetStringWidth() or nil,
        font = type(w.font) == "table" and origin(w.font).name or w.font }
    end
    return rows
  end

  it("lay out and say exactly what the Blizzard fonts do", function()
    local plainFake, plainOut, plainEnv = run(false)
    local fontFake, fontOut, fontEnv = run(true)
    assert.same({}, plainEnv.errors)
    assert.same({}, fontEnv.errors)
    -- our copies were used, at the Blizzard sizes
    local copies = 0
    for name, f in pairs(fontFake.fonts) do
      if name:find("^LevelingAdvisorFont") then
        copies = copies + 1
        assert.equal(origin(f):GetFontHeight(), f:GetFontHeight())
      end
    end
    assert.is_true(copies >= 4)
    local a, b = snapshot(plainFake), snapshot(fontFake)
    assert.equal(#a, #b)
    for i = 1, #a do assert.same(a[i], b[i], "widget " .. i .. " (" .. tostring(a[i].kind) .. ")") end
    assert.same(plainOut, fontOut)
  end)
end)

describe("window size (windowScale)", function()
  local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

  -- The book open, its top-left corner at (left, top) in UIParent's units (the fake has no
  -- layout: GetLeft / GetTop answer in the book's own units, as the client does).
  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    local mouse = { x = 0, y = 0, down = false }
    opts.globals = {
      GetCursorPosition = function() return mouse.x, mouse.y end,
      IsMouseButtonDown = function(button) return button == "LeftButton" and mouse.down end,
    }
    local ns, env, fake = ui.load(opts)
    ns.UI.open()
    local f = ns.UI.frame
    return ns, env, fake, f, mouse
  end

  local function place(f, left, top)
    f.GetLeft = function(self) return left / self:GetScale() end
    f.GetTop = function(self) return top / self:GetScale() end
  end

  -- The book's top-left corner in UIParent's units, from its TOPLEFT/BOTTOMLEFT anchor.
  local function corner(env, f)
    local point, rel, relPoint, x, y = f:GetPoint(1)
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT" }, { point, rel, relPoint })
    return x * f:GetScale(), y * f:GetScale()
  end

  -- The grip's centre in UIParent's units, the book at size s with its top-left corner at
  -- (left, top): the 16 px grip sits 1 px in from the bottom-right corner.
  local function gripAt(left, top, s)
    return left + (860 - 9) * s, top - (620 - 9) * s
  end

  -- Presses the grip at its centre (the book at its size now), moves the cursor through
  -- `to` (one OnUpdate at each point), and releases it there.
  local function drag(f, mouse, left, top, to)
    local grip = f.laGrip
    mouse.x, mouse.y = gripAt(left, top, f:GetScale())
    mouse.down = true
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    for _, c in ipairs(to) do
      mouse.x, mouse.y = c[1], c[2]
      grip:GetScript("OnUpdate")(grip, 0.016)
    end
    mouse.down = false
    grip:GetScript("OnMouseUp")(grip, "LeftButton")
  end

  it("1 by default: the book as before, with a resize grip at its bottom-right corner", function()
    local _, env, _, f = open()
    assert.equal(1, f:GetScale())
    assert.same({ "CENTER", env.UIParent, "CENTER", 0, 0 }, { f:GetPoint(1) })
    local grip = f.laGrip
    assert.equal(f, grip:GetParent())
    assert.same({ 16, 16 }, { grip:GetSize() })
    local point, rel, relPoint = grip:GetPoint(1)
    assert.same({ "BOTTOMRIGHT", f, "BOTTOMRIGHT" }, { point, rel, relPoint })
    assert.equal(GRIP .. "Up", grip.normal)
    assert.equal(GRIP .. "Highlight", grip.highlight)
    assert.equal(GRIP .. "Down", grip.pushed)
    assert.same({}, env.errors)
  end)

  it("dragging the grip scales the whole book, keeps its top-left corner and saves the size", function()
    local ns, env, _, f, mouse = open()
    place(f, 100, 700)
    drag(f, mouse, 100, 700, { { gripAt(100, 700, 1.1) }, { gripAt(100, 700, 1.2) } })
    assert.is_true(near(1.2, f:GetScale()))
    local x, y = corner(env, f)
    assert.is_true(near(100, x) and near(700, y))
    assert.same({ 860, 620 }, { f:GetWidth(), f:GetHeight() }) -- a proportional resize: no reflow
    assert.equal(1.2, ns.Settings.get("windowScale"))
    assert.equal(1.2, ns.db.settings.windowScale)
    local w = ns.db.window
    assert.same({ "TOPLEFT", "BOTTOMLEFT", 1.2 }, { w.point, w.relPoint, w.scale })
    assert.is_true(near(100 / 1.2, w.x) and near(700 / 1.2, w.y))
    assert.is_nil(f.laGrip:GetScript("OnUpdate")) -- the drag is over
    assert.same({}, env.errors)
  end)

  it("a drag stays within the range, and within the screen", function()
    local ns, env, _, f, mouse = open()
    place(f, 0, 2000)
    drag(f, mouse, 0, 2000, { { 5000, -5000 } })
    assert.equal(1.5, ns.Settings.get("windowScale"))
    drag(f, mouse, 0, 2000, { { 10, 1990 } })
    assert.equal(0.7, ns.Settings.get("windowScale"))
    -- a screen 1000 x 700 holds the 860 x 620 book up to 700 / 620
    env.UIParent:SetSize(1000, 700)
    place(f, 0, 700)
    drag(f, mouse, 0, 700, { { 5000, -5000 } })
    assert.is_true(near(math.floor(700 / 620 * 100) / 100, f:GetScale())) -- 1.12: whole hundredths, within
    assert.is_true(f.clamped)
    assert.same({}, env.errors)
  end)

  it("a click on the grip without a move changes and saves nothing", function()
    local ns, env, _, f, mouse = open()
    place(f, 100, 700)
    local before = { f:GetPoint(1) }
    drag(f, mouse, 100, 700, { { gripAt(100, 700, 1) }, { gripAt(100, 700, 1) } })
    assert.equal(1, f:GetScale())
    assert.same(before, { f:GetPoint(1) })
    assert.is_nil(ns.db.settings.windowScale)
    assert.same({}, ns.db.window)
    assert.is_nil(f.laGrip:GetScript("OnUpdate"))
    -- a move of a pixel that settles back to the same size writes nothing either
    local x, y = gripAt(100, 700, 1)
    drag(f, mouse, 100, 700, { { x + 1, y } })
    assert.equal(1, f:GetScale())
    assert.is_nil(ns.db.settings.windowScale)
    assert.same({}, ns.db.window)
    -- nor a click at a size the grip never set (capped by the screen: not whole hundredths)
    env.UIParent:SetSize(1000, 700)
    ns.Settings.set("windowScale", 1.5)
    local capped = f:GetScale()
    assert.is_true(near(700 / 620, capped))
    local window = { f:GetPoint(1) }
    drag(f, mouse, 100, 700, { { gripAt(100, 700, capped) } })
    assert.equal(capped, f:GetScale())
    assert.same(window, { f:GetPoint(1) })
    assert.equal(1.5, ns.db.settings.windowScale)
    assert.same({}, env.errors)
  end)

  it("a drag whose release was lost ends at the next update with the button up", function()
    local ns, env, _, f, mouse = open()
    place(f, 100, 700)
    local grip = f.laGrip
    mouse.x, mouse.y = gripAt(100, 700, 1)
    mouse.down = true
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    mouse.x, mouse.y = gripAt(100, 700, 1.1)
    grip:GetScript("OnUpdate")(grip, 0.016)
    mouse.down = false -- released outside the game window: no OnMouseUp
    mouse.x, mouse.y = gripAt(100, 700, 1.3)
    grip:GetScript("OnUpdate")(grip, 0.016)
    assert.is_nil(grip:GetScript("OnUpdate"))
    assert.is_true(near(1.1, f:GetScale()))
    assert.equal(1.1, ns.db.settings.windowScale)
    grip:GetScript("OnMouseUp")(grip, "LeftButton") -- a late release does nothing more
    assert.is_true(near(1.1, f:GetScale()))
    assert.equal(1.1, ns.db.settings.windowScale)
    assert.same({}, env.errors)
  end)

  it("the slider's change scales the open book the same way", function()
    local ns, env, _, f = open()
    place(f, 100, 700)
    ns.Settings.set("windowScale", 0.8)
    assert.is_true(near(0.8, f:GetScale()))
    local x, y = corner(env, f)
    assert.is_true(near(100, x) and near(700, y))
    assert.equal(0.8, ns.db.window.scale)
    ns.Settings.set("windowScale", 1)
    assert.equal(1, f:GetScale())
    assert.is_nil(ns.db.window.scale) -- size 1 saves the position as before
    assert.same({}, env.errors)
  end)

  it("a book with no layout yet keeps its anchor point in place", function()
    local ns, env, _, f = open({ db = { window = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 120, y = -80 } } })
    ns.Settings.set("windowScale", 1.25)
    assert.equal(1.25, f:GetScale())
    assert.same({ "TOPLEFT", env.UIParent, "TOPLEFT", 96, -64 }, { f:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("opens at the saved size; a position saved at another size keeps its place", function()
    local _, env, _, f = open({ db = { settings = { windowScale = 1.25 },
      window = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 80, y = 400, scale = 1 } } })
    assert.equal(1.25, f:GetScale())
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 64, 320 }, { f:GetPoint(1) })
    assert.same({}, env.errors)
  end)
end)
