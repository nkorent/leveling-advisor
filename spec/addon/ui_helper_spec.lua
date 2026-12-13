-- The fake widget toolkit in spec/helpers/ui.lua (later UI tasks rely on it).
local ui = require("spec.helpers.ui")

describe("spec.helpers.ui", function()
  local ns, env, fake
  before_each(function() ns, env, fake = ui.load({ noData = true }) end)

  it("FILES follows the TOC without Data/", function()
    assert.equal("Core/Locale.lua", ui.FILES[1])
    assert.equal("Locales/deDE.lua", ui.FILES[2])
    assert.equal("Locales/zhCN.lua", ui.FILES[9])
    assert.equal("Core/DB.lua", ui.FILES[10])
    assert.equal("Engine/Tuning.lua", ui.FILES[11])
    local pos = {}
    for i, f in ipairs(ui.FILES) do
      pos[f] = i
      assert.falsy(f:match("^Data/"))
    end
    assert.is_true(pos["Engine/Engine.lua"] < pos["Core/Util.lua"])
    assert.is_true(pos["Core/Slash.lua"] < pos["UI/Mark.lua"])
    assert.is_true(pos["UI/Mark.lua"] < pos["UI/MapPins.lua"])
    assert.is_true(pos["UI/MapPins.lua"] < pos["UI/Style.lua"])
    assert.is_true(pos["UI/Style.lua"] < pos["UI/Window.lua"])
    assert.is_true(pos["UI/Abandon.lua"] + 1 == pos["UI/ZonePrompt.lua"]) -- 1.2.0: Style.dialog, shared
    assert.equal("UI/GiverRibbon.lua", ui.FILES[#ui.FILES - 2])
    assert.equal("UI/Tour.lua", ui.FILES[#ui.FILES - 1]) -- 1.2.0: the tour looks its targets up at run time
    assert.equal("UI/WhatsNew.lua", ui.FILES[#ui.FILES]) -- 1.12.0: after the tour (1.2.0), whose panel it uses
  end)

  it("named frames become globals; children belong to their parent", function()
    local f = fake.newFrame("Frame", "LevelingAdvisorTestFrame", env.UIParent)
    assert.equal(f, env.LevelingAdvisorTestFrame)
    assert.equal(f, fake.named("LevelingAdvisorTestFrame"))
    local t = f:CreateTexture(nil, "ARTWORK")
    assert.equal(f, t:GetParent())
    assert.equal("Texture", t:GetObjectType())
  end)

  it("records methods of the widget's type that the fake does not implement", function()
    local f = fake.newFrame("Frame")
    assert.is_nil(f:SetDontSavePosition(true))
    assert.same({ "SetDontSavePosition", true }, f.calls[1])
    assert.is_nil(f.lowercaseField)
  end)

  it("is strict like the client: other methods are nil and calling them raises", function()
    local f = fake.newFrame("Frame")
    assert.is_nil(f.SomethingNew)
    assert.has_error(function() f:SomethingNew(1, 2) end)
    assert.same({}, f.calls)
    -- methods belong to their widget type
    assert.is_nil(f.SetText)                           -- a Frame has no text
    local fs = f:CreateFontString()
    assert.is_function(fs.SetWordWrap)
    assert.is_nil(fs.SetWordWarp)                      -- a typo is an error, not a no-op
    assert.is_nil(fs.SetAtlas)
    local t = f:CreateTexture()
    assert.is_nil(t.SetText)
    assert.is_nil(t.CreateTexture)
    assert.is_function(fake.newFrame("Button").SetText)
    assert.is_nil(fake.newFrame("Button").SetChecked)
    assert.is_function(fake.newFrame("CheckButton").SetChecked)
    -- an unset child frame reads as nil, as on the client
    assert.is_nil(f.Inset)
  end)

  it("CreateFrame refuses unknown frame types and regions", function()
    assert.has_error(function() env.CreateFrame("Bogus") end)
    assert.has_error(function() env.CreateFrame("Texture") end)
    assert.has_error(function() env.CreateFrame("FontString") end)
    assert.equal("StatusBar", env.CreateFrame("StatusBar"):GetObjectType())
  end)

  it("GetAtlasInfo knows only the atlases confirmed on the client (plus opts.atlases)", function()
    assert.is_table(env.C_Texture.GetAtlasInfo("QuestNormal"))
    assert.is_table(env.C_Texture.GetAtlasInfo("QuestBG-Parchment"))
    assert.is_nil(env.C_Texture.GetAtlasInfo("QuestNormalX"))
    assert.is_nil(env.C_Texture.GetAtlasInfo("QuestLog-icon-setting"))
    local _, env2 = ui.load({ noData = true, atlases = { "QuestLog-icon-setting" } })
    assert.is_table(env2.C_Texture.GetAtlasInfo("QuestLog-icon-setting"))
    local _, env3 = ui.load({ noData = true, noAtlas = true })
    assert.is_nil(env3.C_Texture.GetAtlasInfo("QuestNormal"))
  end)

  it("points: SetPoint replaces the same anchor point", function()
    local f = fake.newFrame("Frame", nil, env.UIParent)
    f:SetPoint("TOPLEFT", 3, 4)
    assert.same({ "TOPLEFT", env.UIParent, "TOPLEFT", 3, 4 }, { f:GetPoint(1) })
    f:SetPoint("TOPLEFT", env.UIParent, "CENTER", 5, 6)
    assert.equal(1, f:GetNumPoints())
    assert.same({ "TOPLEFT", env.UIParent, "CENTER", 5, 6 }, { f:GetPoint(1) })
  end)

  it("Show and Hide run OnShow and OnHide; HookScript chains after the script", function()
    local f = fake.newFrame("Frame")
    local seen = {}
    f:SetScript("OnShow", function() seen[#seen + 1] = "script" end)
    f:HookScript("OnShow", function() seen[#seen + 1] = "hook" end)
    f:Show()
    assert.same({}, seen) -- already shown: no event
    f:Hide()
    f:Show()
    assert.same({ "script", "hook" }, seen)
  end)

  it("visible follows the parents; text prefers a visible widget", function()
    local hidden = fake.newFrame("Frame")
    hidden:Hide()
    local a = hidden:CreateFontString()
    a:SetText("Darkshore")
    local b = fake.newFrame("Frame"):CreateFontString()
    b:SetText("Darkshore")
    assert.is_false(fake.visible(a))
    assert.equal(b, fake.text("Darkshore"))
    b:GetParent():Hide()
    assert.equal(a, fake.text("Darkshore"))
  end)

  it("GetStringHeight counts 14 px lines", function()
    local fs = fake.newFrame("Frame"):CreateFontString()
    fs:SetWidth(60)
    fs:SetText(string.rep("x", 25)) -- 150 px of text in 60 px: 3 lines
    assert.equal(42, fs:GetStringHeight())
  end)

  it("click toggles a check button and skips a disabled button", function()
    local cb = fake.newFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
    assert.is_table(cb.Text)
    local clicks = {}
    cb:SetScript("OnClick", function(self, button) clicks[#clicks + 1] = { self:GetChecked(), button } end)
    fake.click(cb)
    assert.same({ { true, "LeftButton" } }, clicks)
    cb:Disable()
    fake.click(cb, "RightButton")
    assert.equal(1, #clicks)
  end)

  it("type sets the text and runs OnTextChanged once, as user input", function()
    local box = fake.newFrame("EditBox", nil, nil, "SearchBoxTemplate")
    assert.is_table(box.Instructions)
    local got = {}
    box:SetScript("OnTextChanged", function(self, user) got[#got + 1] = { self:GetText(), user } end)
    fake.type(box, "tower")
    assert.same({ { "tower", true } }, got)
  end)

  it("EditBox:SetText runs OnTextChanged as no user input, like the client", function()
    local box = fake.newFrame("EditBox", nil, nil, "SearchBoxTemplate")
    local got = {}
    box:HookScript("OnTextChanged", function(self, user) got[#got + 1] = { self:GetText(), user } end)
    box:SetText("")
    assert.same({ { "", false } }, got)
    assert.equal(1, box.templateRan)
    -- other widgets' SetText fires nothing
    local b = fake.newFrame("Button")
    b:SetScript("OnTextChanged", function() error("not an edit box") end)
    b:SetText("x")
    assert.equal("x", b:GetText())
  end)

  it("WowScrollBoxList lays out rows on the box and reuses them in reversed order", function()
    local box = fake.newFrame("Frame", nil, env.UIParent, "WowScrollBoxList")
    local bar = fake.newFrame("EventFrame", nil, env.UIParent, "MinimalScrollBar")
    local view = env.CreateScrollBoxListLinearView()
    view:SetElementInitializer("LevelingAdvisorListRowTemplate", function(frame, e) frame:SetText(e.name) end)
    view:SetElementExtentCalculator(function(i) return 40 + i end)
    env.ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)
    box:SetDataProvider(env.CreateDataProvider({ { name = "a" }, { name = "b" }, { name = "c" } }))
    assert.equal(3, #box.rows)
    local first = box.rows[1].frame
    assert.equal(box, first:GetParent())
    assert.equal("LevelingAdvisorListRowTemplate", first.template)
    assert.equal("b", box.rows[2].frame:GetText())
    assert.equal(42, box.rows[2].extent)
    assert.equal("c", box.rows[3].element.name)
    local second, third = box.rows[2].frame, box.rows[3].frame

    -- the same three elements again: every frame now shows another element
    box:SetDataProvider(env.CreateDataProvider({ { name = "a" }, { name = "b" }, { name = "c" } }))
    assert.same({ third, second, first }, { box.rows[1].frame, box.rows[2].frame, box.rows[3].frame })
    assert.same({ "a", "b", "c" }, { third:GetText(), second:GetText(), first:GetText() })

    local dp = env.CreateDataProvider()
    dp:Insert({ name = "x" })
    box:SetDataProvider(dp, env.ScrollBoxConstants.RetainScrollPosition)
    assert.equal(1, #box.rows)
    assert.equal(first, box.rows[1].frame)
    assert.equal("x", first:GetText())
    assert.is_false(second:IsShown())
    assert.is_false(third:IsShown())
    box:Hide()
    assert.is_false(fake.visible(first))
  end)

  it("WowScrollBoxList supports an element factory", function()
    local box = fake.newFrame("Frame", nil, env.UIParent, "WowScrollBoxList")
    local view = env.CreateScrollBoxListLinearView()
    view:SetElementFactory(function(factory, e)
      factory("LevelingAdvisorListRowTemplate", function(frame) frame:SetText(e.kind) end)
    end)
    view:SetElementExtent(30)
    env.ScrollUtil.InitScrollBoxListWithScrollBar(box, nil, view)
    box:SetDataProvider(env.CreateDataProvider({ { kind = "header" }, { kind = "row" } }))
    assert.equal("row", box.rows[2].frame:GetText())
    assert.equal(30, box.rows[1].extent)
  end)

  it("tooltip records the owner and lines", function()
    local owner = fake.newFrame("Button")
    env.GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    env.GameTooltip:SetText("Title", 1, 1, 1)
    env.GameTooltip:AddLine("Body", 0.5, 0.5, 0.5, true)
    env.GameTooltip:SetItemByID(7750)
    env.GameTooltip:Show()
    assert.same({ owner = owner, lines = { { "Title", 1, 1, 1 }, { "Body", 0.5, 0.5, 0.5 } }, itemID = 7750, shown = true },
      { owner = fake.tooltip.owner, lines = fake.tooltip.lines, itemID = fake.tooltip.itemID, shown = fake.tooltip.shown })
  end)

  it("setState hands out a fresh copy on every snapshot", function()
    local ns2, _, fake2 = ui.load({ state = "S18" })
    local a = ns2.Adapter.snapshot()
    a.level = 60
    assert.equal(18, ns2.Adapter.snapshot().level)
    assert.equal(18, ns2.Advisor.last.state.level)
    fake2.setState({ level = 5, completed = {}, log = {}, ignored = {}, settings = {} })
    assert.equal(5, ns2.Adapter.snapshot().level)
  end)

  it("spy counts calls, keeps the args and passes through", function()
    local t = { add = function(a, b) return a + b end }
    local spy = ui.spy(t, "add")
    assert.equal(5, t.add(2, 3))
    assert.equal(1, spy.n)
    assert.same({ n = 2, 2, 3 }, spy.calls[1])
    local stub = ui.spy(t, "add", function() return 0 end)
    assert.equal(0, t.add(1, 1))
    assert.equal(1, stub.n)
  end)

  it("click runs PreClick, OnClick and PostClick, in that order", function()
    local b = fake.newFrame("Button")
    local seen = {}
    for _, s in ipairs({ "PreClick", "OnClick", "PostClick" }) do
      b:SetScript(s, function(self, button, down) seen[#seen + 1] = { s, self, button, down } end)
    end
    fake.click(b, "RightButton")
    assert.same({ { "PreClick", b, "RightButton", false }, { "OnClick", b, "RightButton", false },
      { "PostClick", b, "RightButton", false } }, seen)
  end)

  it("SecureActionButtonTemplate makes a protected frame; attributes read back", function()
    local b = env.CreateFrame("Button", "LevelingAdvisorTestSecure", env.UIParent, "SecureActionButtonTemplate")
    local plain = fake.newFrame("Button")
    assert.same({ true, true }, { b:IsProtected() })
    assert.same({ false, false }, { plain:IsProtected() })
    local changed = {}
    b:SetScript("OnAttributeChanged", function(_, k, v) changed[#changed + 1] = { k, v } end)
    b:SetAttribute("type", "raidtarget")
    b:SetAttribute("useOnKeyDown", false)
    assert.equal("raidtarget", b:GetAttribute("type"))
    assert.is_false(b:GetAttribute("useOnKeyDown"))
    assert.is_nil(b:GetAttribute("unit"))
    assert.same({ { "type", "raidtarget" }, { "useOnKeyDown", false } }, changed)
    plain:SetAttribute("x", 1)
    assert.equal(1, plain:GetAttribute("x"))
  end)

  it("in combat a protected frame's guarded methods are blocked and recorded", function()
    assert.same({ "Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetSize",
      "SetWidth", "SetHeight", "SetAttribute", "SetParent" }, ui.PROTECTED_METHODS)
    local b = env.CreateFrame("Button", nil, env.UIParent, "SecureActionButtonTemplate")
    local plain = fake.newFrame("Button", nil, env.UIParent)
    local other = fake.newFrame("Frame")
    b:SetSize(10, 10)
    b:SetPoint("CENTER")
    b:SetAttribute("type", "macro")
    assert.same({}, fake.blocked)
    fake.combat(true)
    b:Hide()
    b:SetShown(false)
    b:SetPoint("TOPLEFT")
    b:ClearAllPoints()
    b:SetAllPoints(other)
    b:SetSize(20, 20)
    b:SetWidth(30)
    b:SetHeight(30)
    b:SetAttribute("type", "spell")
    b:SetParent(other)
    b:Show()
    local names = {}
    for i, e in ipairs(fake.blocked) do
      assert.equal(b, e.widget)
      names[i] = e.method
    end
    assert.same({ "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints", "SetSize", "SetWidth",
      "SetHeight", "SetAttribute", "SetParent", "Show" }, names)
    -- nothing was applied
    assert.is_true(b:IsShown())
    assert.same({ { "CENTER", env.UIParent, "CENTER", 0, 0 } }, b.points)
    assert.same({ 10, 10 }, { b:GetSize() })
    assert.equal("macro", b:GetAttribute("type"))
    assert.equal(env.UIParent, b:GetParent())
    -- a plain frame is not protected
    plain:Hide()
    assert.is_false(plain:IsShown())
    assert.equal(11, #fake.blocked)
    -- out of combat the calls go through
    fake.combat(false)
    b:Hide()
    assert.is_false(b:IsShown())
    assert.equal(11, #fake.blocked)
  end)

  it("InsecureActionButtonTemplate frames are not protected: combat blocks nothing", function()
    local b = env.CreateFrame("Button", nil, env.UIParent, "InsecureActionButtonTemplate")
    assert.same({ false, false }, { b:IsProtected() })
    b:SetAttribute("type1", "macro")
    assert.equal("macro", b:GetAttribute("type1"))
    fake.combat(true)
    b:SetAttribute("macrotext1", "/cleartarget")
    b:Hide()
    assert.equal("/cleartarget", b:GetAttribute("macrotext1"))
    assert.is_false(b:IsShown())
    assert.same({}, fake.blocked)
  end)

  it("enter puts the mouse over a widget until leave; hiding it under the mouse runs OnLeave", function()
    local b = fake.newFrame("Button", nil, env.UIParent)
    local seen = {}
    b:SetScript("OnEnter", function() seen[#seen + 1] = "enter" end)
    b:SetScript("OnLeave", function() seen[#seen + 1] = "leave" end)
    assert.is_false(b:IsMouseOver())
    fake.enter(b)
    assert.is_true(b:IsMouseOver())
    fake.leave(b)
    assert.is_false(b:IsMouseOver())
    b:Hide()
    assert.same({ "enter", "leave" }, seen) -- not under the mouse: no OnLeave
    b:Show()
    fake.enter(b)
    b:Hide()
    assert.same({ "enter", "leave", "enter", "leave" }, seen)
    assert.is_false(b:IsMouseOver())
    b:Hide()
    assert.equal(4, #seen)
  end)

  it("shift, unit and raid drive the input and unit APIs", function()
    assert.is_false(env.IsShiftKeyDown())
    fake.shift = true
    assert.is_true(env.IsShiftKeyDown())
    assert.is_false(env.UnitExists("target"))
    assert.is_nil(env.UnitName("target"))
    fake.unit = { exists = true, dead = true, name = "Grull Hawkwind" }
    assert.is_true(env.UnitExists("target"))
    assert.is_true(env.UnitIsDead("target"))
    assert.equal("Grull Hawkwind", env.UnitName("target"))
    assert.is_false(env.issecretvalue(env.UnitName("target")))
    assert.is_false(env.UnitExists("focus"))
    assert.is_nil(env.UnitName("player"))
    fake.unit.secret = true
    local name = env.UnitName("target")
    assert.is_true(env.issecretvalue(name))
    assert.are_not.equal("Grull Hawkwind", name)
    assert.has_error(function() return name .. "" end)
    assert.is_false(env.IsInRaid())
    assert.is_false(env.UnitIsGroupLeader("player"))
    fake.raid = { inRaid = true, leader = false, assistant = true }
    assert.is_true(env.IsInRaid())
    assert.is_false(env.UnitIsGroupLeader("player"))
    assert.is_true(env.UnitIsGroupAssistant("player"))
    fake.raid.leader = true
    assert.is_true(env.UnitIsGroupLeader("player"))
  end)

  it("wrap replaces a global with a wrapper of the fake's own", function()
    local made = {}
    local _, env2 = ui.load({ noData = true, wrap = { CreateFrame = function(create)
      return function(kind, ...)
        made[#made + 1] = kind
        return create(kind, ...)
      end
    end } })
    local n = #made
    assert.equal("Slider", env2.CreateFrame("Slider"):GetObjectType())
    assert.equal(n + 1, #made)
    assert.is_true(n > 0) -- the addon files made their frames through it
  end)

  it("combat and flush", function()
    local ran = false
    env.C_Timer.After(0.4, function() ran = env.InCombatLockdown() end)
    fake.combat(true)
    fake.flush()
    assert.is_true(ran)
    assert.same({}, env.errors)
    assert.is_table(ns.Events)
  end)
end)

describe("List.pooled", function()
  it("makes a widget once per slot and hands the same one back", function()
    local ns = ui.load({ noData = true })
    local list, made = {}, 0
    local function make() made = made + 1; return { n = made } end
    local a = ns.UI.List.pooled(list, 1, make)
    assert.equal(a, ns.UI.List.pooled(list, 1, make))
    assert.equal(2, ns.UI.List.pooled(list, 2, make).n)
    assert.equal(2, made)
  end)
end)
