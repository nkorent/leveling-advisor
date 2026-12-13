local addon = require("spec.helpers.addon")

local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua" }

-- Fake frame that records text and checked state, like a retail check button.
local function fakeFrames(created)
  local function newFS()
    local fs = {}
    function fs:SetText(t) self.text = t end
    function fs:SetPoint() end
    function fs:SetFontObject() end
    function fs:SetWordWrap(v) self.wordWrap = v end
    function fs:SetJustifyH(v) self.justifyH = v end
    return fs
  end
  local function newFrame(kind, name, parent, template)
    local f = { kind = kind, template = template, scripts = {} }
    function f:RegisterEvent() end
    function f:SetPoint() end
    function f:SetSize() end
    function f:SetText(t) self.text = t end
    function f:SetChecked(v) self.checked = v end
    function f:GetChecked() return self.checked end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    function f:CreateFontString() local fs = newFS(); self.fontStrings = self.fontStrings or {}; self.fontStrings[#self.fontStrings + 1] = fs; return fs end
    if template == "UICheckButtonTemplate" then f.Text = newFS() end
    created[#created + 1] = f
    return f
  end
  return newFrame
end

local function setup(extra)
  local created = {}
  local e = { CreateFrame = fakeFrames(created) }
  for k, v in pairs(extra or {}) do e[k] = v end
  local ns, env, out = addon.load(FILES, e)
  ns.db = { settings = {} }
  return ns, env, out, created
end

local function checkboxes(created)
  local list = {}
  for _, f in ipairs(created) do
    if f.template == "UICheckButtonTemplate" then list[#list + 1] = f end
  end
  return list
end

describe("Settings", function()
  it("returns defaults when unset", function()
    local ns = setup()
    for _, k in ipairs({ "elite", "dungeons", "pinsAll", "recorder", "minimap", "giverRibbon", "guide", "taskBox",
        "compass", "wayMap", "wayMinimap", "trainerStops", "vendorStops" }) do
      assert.is_true(ns.Settings.get(k))
    end
    assert.equal(7, ns.Settings.get("markerIcon"))
    assert.is_nil(ns.Settings.get("sectionPos"))
    assert.is_false(ns.Settings.get("sectionCollapsed"))
    assert.is_nil(ns.Settings.get("compassPos"))
    assert.same({ elite = true, dungeons = true, pinsAll = true, recorder = true, minimap = true,
      giverRibbon = true, guide = true, markerIcon = 7, taskBox = true, sectionCollapsed = false,
      compass = true, pinScale = 1, fontScale = 1, windowScale = 1, compassScale = 1, sectionSteps = 5,
      wayMap = true, wayMinimap = true, trainerStops = true, vendorStops = true, fixedGuide = false, routeAllDungeons = false },
      ns.Settings.DEFAULTS)
    assert.is_nil(ns.Settings.PER_CHARACTER.markerIcon) -- per account
    assert.is_nil(ns.Settings.PER_CHARACTER.taskBox)
    assert.is_nil(ns.Settings.PER_CHARACTER.sectionPos)
    assert.is_nil(ns.Settings.PER_CHARACTER.sectionCollapsed)
    -- the compass: per account, and no compute when it changes
    assert.is_nil(ns.Settings.PER_CHARACTER.compass)
    assert.is_nil(ns.Settings.PER_CHARACTER.compassPos)
    assert.is_nil(ns.Settings.ENGINE.compass)
    assert.is_nil(ns.Settings.ENGINE.compassPos)
    assert.same({ min = 0.6, max = 2.0, step = 0.1 }, ns.Settings.RANGES.compassScale)
    assert.is_nil(ns.Settings.ENGINE.compassScale) -- no advisor compute
    for _, k in ipairs({ "pinScale", "fontScale", "windowScale", "compassScale" }) do
      assert.equal(1, ns.Settings.get(k))
      assert.is_nil(ns.Settings.PER_CHARACTER[k])
    end
  end)

  it("keeps the guide per character, in a table made on the first write", function()
    local ns = setup()
    local seen = {}
    ns.Settings.onChange(function(k, v) seen[#seen + 1] = { k, v } end)
    ns.Settings.set("guide", false) -- no character saved variables yet: nothing happens
    assert.same({}, seen)
    assert.is_true(ns.Settings.get("guide"))
    ns.chardb = { ignored = {}, collapsed = {} }
    assert.is_true(ns.Settings.get("guide"))
    assert.is_nil(ns.chardb.settings)
    ns.Settings.set("guide", false)
    assert.same({ { "guide", false } }, seen)
    assert.is_false(ns.Settings.get("guide"))
    assert.same({ guide = false }, ns.chardb.settings)
    assert.is_nil(ns.db.settings.guide)
    ns.Settings.set("elite", false)
    assert.is_false(ns.db.settings.elite)
    assert.is_nil(ns.chardb.settings.elite)
  end)

  it("set then get, including false", function()
    local ns = setup()
    ns.Settings.set("elite", false)
    assert.is_false(ns.Settings.get("elite"))
    assert.is_false(ns.db.settings.elite)
  end)

  it("calls onChange listeners with key and value, protected", function()
    local ns = setup()
    local seen = {}
    ns.Settings.onChange(function() error("boom") end)
    ns.Settings.onChange(function(k, v) seen[#seen + 1] = { k, v } end)
    ns.Settings.set("elite", false)
    assert.same({ { "elite", false } }, seen)
    assert.is_false(ns.Settings.get("elite"))
  end)

  it("forEngine returns a fresh table each call", function()
    local ns = setup()
    ns.Settings.set("dungeons", false)
    local a, b = ns.Settings.forEngine(), ns.Settings.forEngine()
    assert.are_not.equal(a, b)
    assert.same({ elite = true, dungeons = false, fixedGuide = false, routeAllDungeons = false }, a)
  end)

  -- spec 5.9: every data source is credited in the About line (final review).
  local SOURCES = "data: QuestieDB Forever (GPL-3.0), outof.games, OpenMap (MIT), Blizzard client tables (wago.tools),"
    .. " an in-game census of map sizes and your own recorder; walking maps: Shortest Path Forever (GPL-3.0-or-later); route order: Questfarer (GPL-3.0)."

  it("aboutLine with and without data meta", function()
    local ns = setup()
    assert.equals("Leveling Advisor 1.12.0 — GPL-3.0 — " .. SOURCES .. " Game data not built.",
      ns.Settings.aboutLine())
    ns.Data = { meta = { gameData = "1.60.1" } }
    assert.equals("Leveling Advisor 1.12.0 — GPL-3.0 — " .. SOURCES .. " Game data 1.60.1.",
      ns.Settings.aboutLine())
  end)

  it("the README names the same data sources and promises no step distance", function()
    local f = assert(io.open("README.md", "r"))
    local readme = f:read("*a")
    f:close()
    local status = readme:match("\nStatus: ([^\n]*)")
    for _, name in ipairs({ "QuestieDB Forever", "outof.games", "OpenMap", "wago.tools", "in-game census" }) do
      assert.truthy(status:find(name, 1, true), name)
    end
    assert.falsy(readme:find("distance to the next", 1, true))
  end)

  describe("registerPanel", function()
    local LABELS = {
      "Include elite and group quests",
      "Recommend dungeons and their quests",
      "Show pins for all recommended quest givers",
      "Record quest data (local only)",
      "Show minimap button",
      "Mark recommended quests at quest givers",
      "Guide: set a waypoint to the next step automatically",
      "Guide: stop at your class trainer when new skills are due",
      "Guide: stop at a vendor when your bags are full or your gear is worn",
      "Guide: follow the optimised route for your race and class",
      "Optimised route: run every dungeon that has quests",
      "Show the Leveling Advisor section next to the quest tracker",
      "Show the compass",
      "Show the way on the world map",
      "Show the way on the minimap",
    }

    it("uses Settings when present and builds fifteen labelled checkboxes", function()
      local registered = {}
      local cat = { GetID = function() return 42 end }
      local ns, _, _, created = setup({
        Settings = {
          RegisterCanvasLayoutCategory = function(frame, name) registered.frame, registered.name = frame, name; return cat end,
          RegisterAddOnCategory = function(c) registered.cat = c end,
        },
      })
      ns.Settings.set("pinsAll", false)
      local got = ns.Settings.registerPanel()
      assert.equals(cat, got)
      assert.equals(cat, registered.cat)
      assert.equals("Leveling Advisor", registered.name)
      local boxes = checkboxes(created)
      assert.equals(15, #boxes)
      for i, b in ipairs(boxes) do assert.equals(LABELS[i], b.Text.text) end
      -- OnShow reflects settings
      registered.frame.scripts.OnShow(registered.frame)
      assert.is_true(boxes[1].checked)
      assert.is_false(boxes[3].checked)
      -- clicking stores the value
      boxes[1].checked = false
      boxes[1].scripts.OnClick(boxes[1])
      assert.is_false(ns.Settings.get("elite"))
      -- about line below the checkboxes
      local found
      for _, fs in ipairs(registered.frame.fontStrings or {}) do
        if fs.text == ns.Settings.aboutLine() then found = true end
      end
      assert.is_true(found)
    end)

    it("falls back to InterfaceOptions_AddCategory when Settings is nil", function()
      local added
      local ns = setup({ InterfaceOptions_AddCategory = function(f) added = f end })
      local got = ns.Settings.registerPanel()
      assert.is_truthy(added)
      assert.equals("Leveling Advisor", added.name)
      assert.equals(added, got)
    end)

    it("returns nil without error when both are missing", function()
      local ns = setup()
      assert.is_nil(ns.Settings.registerPanel())
    end)

    it("fails soft when registration calls error", function()
      local ns = setup({ Settings = { RegisterCanvasLayoutCategory = function() error("x") end } })
      assert.is_nil(ns.Settings.registerPanel())
    end)
  end)

  describe("open", function()
    it("refuses in combat", function()
      local opened = false
      local ns, _, out = setup({
        InCombatLockdown = function() return true end,
        Settings = {
          RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end,
          RegisterAddOnCategory = function() end,
          OpenToCategory = function() opened = true end,
        },
      })
      ns.Settings.registerPanel()
      ns.Settings.open()
      assert.is_false(opened)
      assert.same({ "|cffffd100Leveling Advisor:|r Not in combat: try again after the fight." }, out)
    end)

    it("opens by category id", function()
      local id
      local ns = setup({
        Settings = {
          RegisterCanvasLayoutCategory = function() return { GetID = function() return 7 end } end,
          RegisterAddOnCategory = function() end,
          OpenToCategory = function(i) id = i end,
        },
      })
      ns.Settings.registerPanel()
      ns.Settings.open()
      assert.equals(7, id)
    end)

    it("reuses one panel frame on a client without a panel API", function()
      local ns, _, _, created = setup()
      ns.Settings.open()
      ns.Settings.open()
      assert.is_nil(ns.Settings.registerPanel())
      local panels = 0
      for _, f in ipairs(created) do
        if f.name == "Leveling Advisor" then panels = panels + 1 end
      end
      assert.equals(1, panels)
      assert.equals(15, #checkboxes(created))
    end)

    it("registers its panel once", function()
      local registered = 0
      local cat = { GetID = function() return 3 end }
      local ns, _, _, created = setup({
        Settings = {
          RegisterCanvasLayoutCategory = function() return cat end,
          RegisterAddOnCategory = function() registered = registered + 1 end,
          OpenToCategory = function() end,
        },
      })
      assert.equals(cat, ns.Settings.registerPanel())
      ns.Settings.open()
      assert.equals(cat, ns.Settings.registerPanel())
      assert.equals(1, registered)
      assert.equals(15, #checkboxes(created))
    end)

    it("falls back to the legacy opener", function()
      local opened
      local ns = setup({
        InterfaceOptions_AddCategory = function() end,
        InterfaceOptionsFrame_OpenToCategory = function(f) opened = f end,
      })
      local frame = ns.Settings.registerPanel()
      ns.Settings.open()
      assert.equals(frame, opened)
    end)
  end)
end)

describe("Settings pinStyle removal", function()
  it("is not a default and has no checkbox", function()
    local ns, _, _, created = setup()
    assert.is_nil(ns.Settings.DEFAULTS.pinStyle)
    ns.Settings.registerPanel()
    for _, b in ipairs(checkboxes(created)) do
      assert.is_nil(b.Text.text:find("Green pins", 1, true))
    end
  end)
end)

-- 0.5.0 (Task 3): the marker picker below the checkboxes, on the strict widget fake with
-- the whole addon loaded (UI/Mark.lua gives the icons).
describe("Settings marker row", function()
  local ui = require("spec.helpers.ui")

  -- The panel frame as the client's Settings API receives it at login.
  local function panel(opts)
    opts = opts or {}
    local registered = {}
    opts.state = "S18"
    opts.globals = { Settings = {
      RegisterCanvasLayoutCategory = function(frame)
        registered.frame = frame
        return { GetID = function() return 1 end }
      end,
      RegisterAddOnCategory = function() end,
    } }
    local ns, env, fake = ui.load(opts)
    return ns, env, fake, assert(registered.frame)
  end

  -- the marker row's buttons: every button on the panel but Show the tour (1.2.0, under the sliders)
  local function row(fake, frame)
    local buttons = fake.findAll(function(w)
      return w.kind == "Button" and w.parent == fake.content(frame) and w.text ~= "Show the tour"
    end)
    local highlight = fake.find(function(w) return w.kind == "Texture" and w.parent == fake.content(frame) and w.color ~= nil end)
    return buttons, highlight
  end

  local function on(highlight)
    return highlight.points[1] and highlight.points[1][2]
  end

  it("the marker row sets markerIcon", function()
    local ns, env, fake, frame = panel()
    local Mark = ns.UI.Mark
    local label = fake.find(function(w) return w.text == "Marker for Shift+click" end)
    assert.is_truthy(label)
    assert.equal(fake.content(frame), label:GetParent())
    local buttons, highlight = row(fake, frame)
    assert.equal(8, #buttons)
    for i, b in ipairs(buttons) do
      assert.equal(Mark.icon(i), b.normal)
      assert.same({ 20, 20 }, { b:GetSize() })
    end
    assert.is_truthy(highlight)
    frame:GetScript("OnShow")(frame)
    assert.equal(buttons[7], on(highlight)) -- the default, Cross
    assert.is_true(highlight:IsShown())
    fake.click(buttons[8])
    assert.equal(8, ns.Settings.get("markerIcon"))
    assert.equal(8, ns.db.settings.markerIcon) -- per account
    assert.equal(buttons[8], on(highlight))
    assert.equal(8, fake.named("LevelingAdvisorMarkButton"):GetAttribute("marker"))
    -- a change made elsewhere moves the highlight too
    ns.Settings.set("markerIcon", 2)
    assert.equal(buttons[2], on(highlight))
    assert.same({}, env.errors)
  end)

  it("the highlight shows the saved marker, and the about line sits below the row", function()
    local _, env, fake, frame = panel({ db = { settings = { markerIcon = 3 } } })
    local buttons, highlight = row(fake, frame)
    frame:GetScript("OnShow")(frame)
    assert.equal(buttons[3], on(highlight))
    local about = fake.find(function(w)
      return w.kind == "FontString" and w.parent == fake.content(frame) and tostring(w.text):find("^Leveling Advisor ") ~= nil
    end)
    local _, _, _, _, aboutY = about:GetPoint(1)
    local _, _, _, _, buttonY = buttons[1]:GetPoint(1)
    assert.is_true(aboutY < buttonY - 20)
    assert.same({}, env.errors)
  end)

  it("a saved marker out of range highlights the one in use", function()
    local _, _, fake, frame = panel({ db = { settings = { markerIcon = 12 } } })
    local buttons, highlight = row(fake, frame)
    frame:GetScript("OnShow")(frame)
    assert.equal(buttons[7], on(highlight))
  end)

  -- 0.6.1 (owner): the About line wraps at the panel's width instead of running past it.
  it("the about line wraps: anchored to both top corners of the panel, 16 px in, left-justified", function()
    local ns, env, fake, frame = panel()
    local about = fake.find(function(w)
      return w.kind == "FontString" and w.parent == fake.content(frame) and w.text == ns.Settings.aboutLine()
    end)
    assert.is_truthy(about)
    assert.is_true(about.wordWrap)
    assert.equal("LEFT", about.justifyH)
    assert.equal(2, about:GetNumPoints())
    -- the top edge and both side edges, from the same y: its height is its text's (a RIGHT
    -- anchor would fix its vertical centre to the panel's too)
    local p1, rel1, relP1, x1, y1 = about:GetPoint(1)
    local content = fake.content(frame)
    assert.same({ "TOPLEFT", content, "TOPLEFT", 16 }, { p1, rel1, relP1, x1 })
    assert.same({ "TOPRIGHT", content, "TOPRIGHT", -16, y1 }, { about:GetPoint(2) })
    -- OnShow sets the text again (a data build may have changed it): still wrapped
    frame:GetScript("OnShow")(frame)
    assert.is_true(about.wordWrap)
    assert.same({}, env.errors)
  end)
end)

-- 1.1.0 (owner): with many settings the list ran past the window and could not scroll.
describe("Settings scroll area", function()
  local ui = require("spec.helpers.ui")

  local function panel()
    local registered = {}
    local ns, env, fake = ui.load({ state = "S18", globals = { Settings = {
      RegisterCanvasLayoutCategory = function(frame) registered.frame = frame; return { GetID = function() return 1 end } end,
      RegisterAddOnCategory = function() end,
    } } })
    return ns, env, fake, assert(registered.frame)
  end

  it("a scroll frame fills the panel, its child holds every control and covers the last one", function()
    local ns, env, fake, frame = panel()
    local scroll = fake.find(function(w) return w.kind == "ScrollFrame" and w.parent == frame end)
    assert.is_truthy(scroll)
    assert.equal("UIPanelScrollFrameTemplate", scroll.template)
    assert.equal("TOPLEFT", scroll:GetPoint(1))
    assert.equal(frame, select(2, scroll:GetPoint(1)))
    assert.equal(frame, select(2, scroll:GetPoint(2)))
    local content = scroll.scrollChild
    assert.is_truthy(content)
    local boxes = fake.findAll(function(w) return w.template == "UICheckButtonTemplate" end)
    assert.is_true(#boxes > 0)
    for _, b in ipairs(boxes) do assert.equal(content, b.parent) end
    local about = fake.find(function(w) return w.kind == "FontString" and w.text == ns.Settings.aboutLine() end)
    assert.equal(content, about.parent)
    -- the child's height reaches below the about line's top
    local aboutY = select(5, about:GetPoint(1))
    assert.is_true(content:GetHeight() > -aboutY)
    assert.same({}, env.errors)
  end)

  it("the child follows the scroll area's width", function()
    local _, _, fake, frame = panel()
    local scroll = fake.find(function(w) return w.kind == "ScrollFrame" and w.parent == frame end)
    scroll:SetWidth(500)
    scroll.scripts.OnSizeChanged(scroll, 500, 400)
    assert.equal(500, scroll.scrollChild:GetWidth())
  end)

  it("the mouse wheel scrolls it, within its range", function()
    local _, _, fake, frame = panel()
    local scroll = fake.find(function(w) return w.kind == "ScrollFrame" and w.parent == frame end)
    assert.is_true(scroll:IsMouseWheelEnabled())
    scroll.scrollRange = 100
    scroll.scripts.OnMouseWheel(scroll, -1)
    assert.equal(40, scroll:GetVerticalScroll())
    for _ = 1, 5 do scroll.scripts.OnMouseWheel(scroll, -1) end
    assert.equal(100, scroll:GetVerticalScroll())
    scroll.scripts.OnMouseWheel(scroll, 1)
    scroll.scripts.OnMouseWheel(scroll, 5)
    assert.equal(0, scroll:GetVerticalScroll())
  end)

  it("the scroll bar shows only when there is something to scroll", function()
    local _, _, fake, frame = panel()
    local scroll = fake.find(function(w) return w.kind == "ScrollFrame" and w.parent == frame end)
    local hook = scroll.scripts.OnScrollRangeChanged
    assert.is_truthy(hook)
    hook(scroll, 0, 0)
    assert.is_false(scroll.ScrollBar:IsShown())
    hook(scroll, 0, 80)
    assert.is_true(scroll.ScrollBar:IsShown())
  end)
end)
