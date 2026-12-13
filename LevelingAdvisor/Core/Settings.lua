local _, ns = ...

local Settings_ = {}
ns.Settings = Settings_

local L, Locale = ns.L, ns.Locale

local PANEL_NAME = "Leveling Advisor"

-- markerIcon: the raid target marker that Shift+click puts on an NPC (1 Star .. 8 Skull; 7 Cross).
-- taskBox: the Leveling Advisor section next to the quest tracker (UI/Section.lua; the key is the
-- 0.5.0 task box's, kept); its dragged spot is sectionPos (default nil), its fold sectionCollapsed.
-- compass: the on-screen compass to the guide's waypoint (UI/Compass.lua); its dragged spot is
-- compassPos (default nil). wayMap, wayMinimap: the way to the guide's waypoint on the world map
-- and on the minimap (0.10.0; Core/Way.lua looks for it while either is on).
-- trainerStops: the guide's stop at the class trainer when new skills are due (1.8.0, UI/Guide.lua).
-- vendorStops: the guide's stop at a vendor when the bags are nearly full or the gear is worn
-- (1.11.0, UI/Guide.lua).
-- fixedGuide: the guide follows the fixed, step-by-step route written for the character's race and
-- class (1.9.0, Engine/Guided.lua), not the live recommendation; per character, off by default.
-- routeAllDungeons: the optimised route turns to every dungeon with quests, not only the ones
-- whose quests pay (1.10.0, Engine/Guided.lua dungeonWanted); off by default.
-- pinScale, fontScale, windowScale, compassScale: the map icon, text, window and compass sizes
-- (Settings_.RANGES). sectionSteps: how many next steps the section shows (0.9.0); it changes no
-- route, so it is not an engine setting.
Settings_.DEFAULTS = { elite = true, dungeons = true, pinsAll = true, recorder = true, minimap = true,
  giverRibbon = true, guide = true, markerIcon = 7, taskBox = true, sectionCollapsed = false,
  compass = true, pinScale = 1, fontScale = 1, windowScale = 1,
  compassScale = 1, sectionSteps = 5, wayMap = true, wayMinimap = true, trainerStops = true,
  vendorStops = true,
  fixedGuide = false, routeAllDungeons = false }

-- The sizes, each a factor of the normal size: the world map's pins (UI/MapPins.lua), the
-- addon's text (UI/Style.lua font objects), the book window (UI/Window.lua) and the compass
-- (UI/Compass.lua). Their sliders move in steps; the window's resize grip saves any value in
-- the range.
Settings_.RANGES = {
  pinScale = { min = 0.6, max = 1.6, step = 0.1 },
  fontScale = { min = 0.85, max = 1.25, step = 0.05 },
  windowScale = { min = 0.7, max = 1.5, step = 0.05 },
  compassScale = { min = 0.6, max = 2.0, step = 0.1 },
  sectionSteps = { min = 3, max = 10, step = 1 },
}

-- Kept per character (LevelingAdvisorCharDB.settings, made on the first write);
-- every other key is per account (LevelingAdvisorDB.settings).
Settings_.PER_CHARACTER = { guide = true, fixedGuide = true }

-- What each setting does: the tooltip of its control on the Options page, and of the book's footer
-- toggles and resize grip (UI/Window.lua; Settings_.tip).
local TIPS = {
  elite = L["Checked: the guide also gives you elite and group quests, which usually need more than one player. Unchecked: they are left out of your route and your recommendations, so everything can be done alone."],
  dungeons = L["Checked: the advisor recommends dungeons, and the optimised route sends you to a dungeon when its quests are worth the trip. Unchecked: no dungeon and no dungeon quest is part of your route."],
  pinsAll = L["When checked, the world map shows a pin at every quest giver the advisor recommends."],
  recorder = L["When checked, the addon records the quests you meet as you play. The record stays on your computer."],
  minimap = L["Shows the Leveling Advisor button on the minimap."],
  giverRibbon = L["When checked, a quest giver's window says when the advisor recommends the quest."],
  guide = L["When checked, the waypoint moves to your next step on its own."],
  trainerStops = L["When checked, the guide leads you to your class trainer first when new skills are due and one is on your way."],
  vendorStops = L["When checked, the guide leads you to a vendor on your way when your bags are nearly full, and to one who repairs when your gear is badly worn."],
  fixedGuide = L["When checked, the guide follows a fixed route written for your race and class: every quest to pick up, do and hand in, in order, with the flight paths and inns on the way. When unchecked, it plans from your quests and level as you play."],
  routeAllDungeons = L["When checked, the optimised route turns to every dungeon that has quests for you. When unchecked, only to the dungeons whose quests are worth the trip. Type /advisor dungeon to see them and to switch one on or off."],
  taskBox = L["Shows what to do at the waypoint next to the quest tracker."],
  compass = L["Shows an arrow at the top of the screen that points to your waypoint."],
  wayMap = L["When checked, the world map shows gold dots along the walking way to your waypoint: along roads, round cliffs and water. Where the addon does not know the ground, it shows none."],
  wayMinimap = L["When checked, the minimap shows gold dots along the walking way to your waypoint."],
  pinScale = L["Drag to change the size of the addon's pins on the world map."],
  fontScale = L["Drag to change the size of the addon's text."],
  windowScale = L["Drag to make the leveling book bigger or smaller."],
  compassScale = L["Drag to change the size of the compass."],
  sectionSteps = L["Drag to change how many of your next steps are listed, from 3 to 10: in the Leveling Advisor section beside the quest tracker and on the guide page of the book."],
}

-- The tooltip text of setting `key`'s control, or nil.
function Settings_.tip(key)
  return TIPS[key]
end

-- The tooltip of an Options control (UI/Style.lua loads after this file and before the panel is
-- built; nothing without it).
local function tooltip(owner, title, text)
  local Style = ns.UI and ns.UI.Style
  ns.Util.call(Style and Style.tooltip, owner, title, text)
end

local OPTIONS = {
  { key = "elite", label = L["Include elite and group quests"] },
  { key = "dungeons", label = L["Recommend dungeons and their quests"] },
  { key = "pinsAll", label = L["Show pins for all recommended quest givers"] },
  { key = "recorder", label = L["Record quest data (local only)"] },
  { key = "minimap", label = L["Show minimap button"] },
  { key = "giverRibbon", label = L["Mark recommended quests at quest givers"] },
  { key = "guide", label = L["Guide: set a waypoint to the next step automatically"] },
  { key = "trainerStops", label = L["Guide: stop at your class trainer when new skills are due"] },
  { key = "vendorStops", label = L["Guide: stop at a vendor when your bags are full or your gear is worn"] },
  { key = "fixedGuide", label = L["Guide: follow the optimised route for your race and class"] },
  { key = "routeAllDungeons", label = L["Optimised route: run every dungeon that has quests"] },
  { key = "taskBox", label = L["Show the Leveling Advisor section next to the quest tracker"] },
  { key = "compass", label = L["Show the compass"] },
  { key = "wayMap", label = L["Show the way on the world map"] },
  { key = "wayMinimap", label = L["Show the way on the minimap"] },
}

local listeners = {}
local panelCategory -- the registered category (or legacy frame), once registered
local builtPanel -- the panel frame, built once (registered or not)

-- The table that holds key: the character's or the account's settings, or nil
-- before the saved variables are set up. create: make the character's table.
local function store(key, create)
  if not Settings_.PER_CHARACTER[key] then return ns.db and ns.db.settings end
  local c = ns.chardb
  if type(c) ~= "table" then return nil end
  if type(c.settings) ~= "table" then
    if not create then return nil end
    c.settings = {}
  end
  return c.settings
end

function Settings_.get(key)
  local t = store(key, false)
  local v = t and t[key]
  if v == nil then return Settings_.DEFAULTS[key] end
  return v
end

function Settings_.set(key, value)
  local t = store(key, true)
  if not t then return end
  t[key] = value
  for i = 1, #listeners do ns.Util.safe(listeners[i], key, value) end
end

function Settings_.onChange(fn)
  listeners[#listeners + 1] = fn
end

-- A number setting (Settings_.RANGES) as a number in its range: a saved value out of
-- range is clamped, one that is not a number reads as the default.
function Settings_.number(key)
  local v = tonumber(Settings_.get(key))
  if v == nil or v ~= v then v = tonumber(Settings_.DEFAULTS[key]) or 1 end
  local r = Settings_.RANGES[key]
  if r then v = math.min(math.max(v, r.min), r.max) end
  return v
end

-- The settings the engine reads (the player state's `settings`): only a change to one of
-- them asks the advisor for a compute (Core/Advisor.lua).
Settings_.ENGINE = { elite = true, dungeons = true, fixedGuide = true, routeAllDungeons = true }

function Settings_.forEngine()
  local out = {}
  for key in pairs(Settings_.ENGINE) do out[key] = Settings_.get(key) end
  return out
end

function Settings_.aboutLine()
  local meta = ns.Data and ns.Data.meta
  local game = meta and meta.gameData
  return Locale.format("Leveling Advisor %s — GPL-3.0 — data: QuestieDB Forever (GPL-3.0), outof.games, OpenMap (MIT), Blizzard client tables (wago.tools), an in-game census of map sizes and your own recorder; walking maps: Shortest Path Forever (GPL-3.0-or-later); route order: Questfarer (GPL-3.0).",
    tostring(ns.VERSION)) .. " "
    .. (game and Locale.format("Game data %s.", tostring(game)) or L["Game data not built."])
end

local function addCheckbox(frame, index, opt)
  local cb = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -16 - (index - 1) * 30)
  local label = cb.Text or cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  if not cb.Text then label:SetPoint("LEFT", cb, "RIGHT", 4, 0) end
  label:SetText(opt.label)
  cb:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    Settings_.set(opt.key, on)
  end)
  tooltip(cb, opt.label, TIPS[opt.key])
  return cb
end

-- The marker picker: the 8 raid target icons in a row, the one in use
-- (Mark.marker) highlighted; a click picks markerIcon.
local MARKER_SIZE, MARKER_GAP = 20, 8
local MARKER_LABEL_H = 20 -- the label above the icons
local MARKER_TIP = L["Uses this marker when you Shift+click an NPC."]

-- The client's name of raid target marker i ("Skull"), or nil.
local function markerName(i)
  local name = _G["RAID_TARGET_" .. i]
  return type(name) == "string" and name or nil
end

-- Built under the checkboxes at y = top. Returns the row (row:refresh() moves the
-- highlight) and the height it takes; nothing without UI/Mark.lua.
local function addMarkerRow(frame, top)
  local Mark = ns.UI and ns.UI.Mark
  if type(Mark) ~= "table" or type(Mark.icon) ~= "function" then return nil, 0 end
  local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, top)
  label:SetText(L["Marker for Shift+click"])
  local row = { buttons = {} }
  -- behind the chosen icon, a little larger: a gold frame around it
  row.highlight = frame:CreateTexture(nil, "BACKGROUND")
  row.highlight:SetSize(MARKER_SIZE + 6, MARKER_SIZE + 6)
  row.highlight:SetColorTexture(1.0, 0.82, 0.0, 0.45)
  for i = 1, 8 do
    local b = CreateFrame("Button", nil, frame)
    b:SetSize(MARKER_SIZE, MARKER_SIZE)
    b:SetPoint("TOPLEFT", frame, "TOPLEFT", 20 + (i - 1) * (MARKER_SIZE + MARKER_GAP), top - MARKER_LABEL_H)
    b:SetNormalTexture(Mark.icon(i))
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnClick", function() Settings_.set("markerIcon", i) end)
    tooltip(b, markerName(i), MARKER_TIP)
    row.buttons[i] = b
  end
  function row:refresh()
    local b = self.buttons[Mark.marker()]
    self.highlight:ClearAllPoints()
    self.highlight:SetPoint("CENTER", b, "CENTER", 0, 0)
    self.highlight:Show()
  end
  row:refresh()
  Settings_.onChange(function(key)
    if key == "markerIcon" then row:refresh() end
  end)
  return row, MARKER_LABEL_H + MARKER_SIZE + 8
end

-- The size sliders, under the marker row. The label sits above the slider, the range's
-- ends below it (the template's Low and High) and the value to its right.
local SLIDERS = {
  { key = "pinScale", label = L["Map icon size"] },
  { key = "fontScale", label = L["Text size"] },
  { key = "windowScale", label = L["Window size"] },
  { key = "compassScale", label = L["Compass size"] },
  -- a count, not a size: its value and range ends read as plain numbers
  { key = "sectionSteps", label = L["Steps shown"], count = true },
}
-- The client's labelled slider; the deprecated copy of it if the first one is missing.
local SLIDER_TEMPLATES = { "UISliderTemplateWithLabels", "OptionsSliderTemplate" }
local SLIDER_X, SLIDER_W, SLIDER_H = 24, 200, 17
local SLIDER_LABEL_H = 20 -- the label above the slider
local SLIDER_ROW_H = SLIDER_LABEL_H + SLIDER_H + 22 -- label, slider, the range labels and a gap

local method = ns.Util.method

-- 1.15 -> "115%".
local function percent(v)
  return Locale.format("%d%%", math.floor(v * 100 + 0.5))
end

-- A slider's value or range end: "115%", or the number itself for a count.
local function shownValue(opt, v)
  return opt.count and Locale.number(v) or percent(v)
end

-- v on the slider's steps from its minimum, to two decimals (no float residue).
local function snap(v, r)
  local n = math.floor((v - r.min) / r.step + 0.5)
  return math.floor((r.min + n * r.step) * 100 + 0.5) / 100
end

-- The first slider template the client has, or nil.
local function newSlider(frame)
  for _, template in ipairs(SLIDER_TEMPLATES) do
    local ok, s = pcall(CreateFrame, "Slider", nil, frame, template)
    if ok and type(s) == "table" and type(s.SetMinMaxValues) == "function" then return s end
  end
  return nil
end

-- One labelled slider at y = top for opt.key; returns it (s:laRefresh() shows the saved
-- value), or nil when the client has no slider template. A move saves the setting,
-- snapped to its step; showing the saved value writes nothing.
local function addSlider(frame, top, opt)
  local r = Settings_.RANGES[opt.key]
  local s = newSlider(frame)
  if not s then return nil end
  local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  label:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, top)
  label:SetText(opt.label)
  s:SetPoint("TOPLEFT", frame, "TOPLEFT", SLIDER_X, top - SLIDER_LABEL_H)
  s:SetSize(SLIDER_W, SLIDER_H)
  s:SetMinMaxValues(r.min, r.max)
  s:SetValueStep(r.step)
  method(s, "SetObeyStepOnDrag", true)
  method(s.Text, "SetText", "")
  method(s.Low, "SetText", shownValue(opt, r.min))
  method(s.High, "SetText", shownValue(opt, r.max))
  local value = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  value:SetPoint("LEFT", s, "RIGHT", 10, 0)
  s.laLabel, s.laValue = label, value
  local syncing = false
  -- only a move by the mouse saves: not the value shown (syncing), nor one set from code
  -- (userInput false)
  s:SetScript("OnValueChanged", function(_, v, userInput)
    if syncing or userInput == false or type(v) ~= "number" then return end
    local stepped = snap(v, r)
    if stepped ~= Settings_.number(opt.key) then Settings_.set(opt.key, stepped) end
    value:SetText(shownValue(opt, Settings_.number(opt.key)))
  end)
  function s:laRefresh()
    local v = Settings_.number(opt.key)
    syncing = true
    local ok, err = pcall(self.SetValue, self, v)
    syncing = false
    if not ok then ns.Util.report(err) end
    value:SetText(shownValue(opt, v))
  end
  s:laRefresh()
  tooltip(s, opt.label, TIPS[opt.key])
  return s
end

-- The sliders from y = top down; returns them (by key) and the height they take.
local function addSliders(frame, top)
  local list, y = {}, top
  for _, opt in ipairs(SLIDERS) do
    local s = addSlider(frame, y, opt)
    if s then
      list[opt.key] = s
      y = y - SLIDER_ROW_H
    end
  end
  Settings_.onChange(function(key)
    if list[key] then list[key]:laRefresh() end
  end)
  return list, top - y
end

local TOUR_ROW_H = 30 -- the "Show the tour" button's row

-- "Show the tour" (1.2.0) at y = top, under the sliders: the welcome window again, then the tour
-- (UI/Tour.lua, loaded by now: the panel is built at login). Returns the button.
local function addTourButton(frame, top)
  local T = ns.Tour
  local b = ns.UI.Style.button(frame, T.LABEL, 160)
  b:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, top)
  b:SetScript("OnClick", function() T.start(0) end)
  tooltip(b, T.LABEL, T.TIP)
  return b
end

local ABOUT_INSET = 16 -- the about line's gap to the panel's left and right edges

local SCROLL_BAR_W = 28 -- room kept at the panel's right for the scroll bar
local WHEEL_STEP = 40
local BOTTOM_PAD = 16

-- The scroll area that fills the panel; returns it and its child, which holds every
-- control and is as wide as the area. Fail-soft: without one the controls sit on the panel.
local function addScroll(panel)
  local scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -SCROLL_BAR_W, 0)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(1, 1)
  scroll:SetScrollChild(child)
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local range = self:GetVerticalScrollRange() or 0
    local y = (self:GetVerticalScroll() or 0) - delta * WHEEL_STEP
    self:SetVerticalScroll(math.max(0, math.min(range, y)))
  end)
  return scroll, child
end

local function buildPanel()
  local panel = CreateFrame("Frame", nil, nil)
  panel.name = PANEL_NAME
  local okScroll, scroll, frame = pcall(addScroll, panel)
  if not okScroll then scroll, frame = nil, panel end
  local boxes = {}
  for i, opt in ipairs(OPTIONS) do boxes[i] = addCheckbox(frame, i, opt) end
  local top = -16 - #OPTIONS * 30 - 8
  -- fail-soft: without the picker the panel still has its checkboxes
  local markers, height = ns.Util.safe(addMarkerRow, frame, top)
  top = top - (height or 0)
  -- fail-soft too: without the sliders the sizes still work, set from code
  local sliders, sliderH = ns.Util.safe(addSliders, frame, top - 4)
  sliders, sliderH = sliders or {}, sliderH or 0
  if sliderH > 0 then top = top - 4 - sliderH end
  if type(ns.Tour) == "table" and ns.Util.safe(addTourButton, frame, top - 4) then top = top - 4 - TOUR_ROW_H end
  -- Below the last control, as wide as the child less 16 px on each side: the long
  -- line wraps at the panel's edge. Both top corners at the same y, so the line's height
  -- is its text's.
  local about = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  about:SetPoint("TOPLEFT", frame, "TOPLEFT", ABOUT_INSET, top - 4)
  about:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -ABOUT_INSET, top - 4)
  about:SetJustifyH("LEFT")
  about:SetWordWrap(true)
  about:SetText(Settings_.aboutLine())
  -- The child follows the area's width and covers the controls down to the about line.
  local function fit()
    if not scroll then return end
    local w = scroll:GetWidth()
    if w and w > 1 then frame:SetWidth(w) end
    frame:SetHeight(4 - top + (about:GetStringHeight() or 0) + BOTTOM_PAD)
  end
  if scroll then
    scroll:SetScript("OnSizeChanged", fit)
    -- the bar shows only when there is something to scroll
    local function bar(self, _, yrange)
      if self.ScrollBar then self.ScrollBar:SetShown((yrange or self:GetVerticalScrollRange() or 0) > 0) end
    end
    scroll:HookScript("OnScrollRangeChanged", bar)
  end
  fit()
  panel:SetScript("OnShow", function()
    for i, opt in ipairs(OPTIONS) do boxes[i]:SetChecked(Settings_.get(opt.key)) end
    if markers then markers:refresh() end
    for _, s in pairs(sliders) do s:laRefresh() end
    about:SetText(Settings_.aboutLine())
    fit()
  end)
  return panel
end

-- Returns the registered category (or legacy frame), or nil when no API exists. The panel
-- frame is built once: a client without a panel API (where Settings.open tries again on
-- every call) or a second call reuses it, and a registered panel is not registered again.
function Settings_.registerPanel()
  if panelCategory then return panelCategory end
  if not builtPanel then
    local ok, built = pcall(buildPanel)
    if not ok then return nil end
    builtPanel = built
  end
  local frame = builtPanel
  if type(Settings) == "table" and Settings.RegisterCanvasLayoutCategory
      and Settings.RegisterAddOnCategory then
    local ok2, category = pcall(function()
      local c = Settings.RegisterCanvasLayoutCategory(frame, PANEL_NAME)
      Settings.RegisterAddOnCategory(c)
      return c
    end)
    if ok2 and category then
      panelCategory = category
      return category
    end
  end
  if type(InterfaceOptions_AddCategory) == "function" then
    if pcall(InterfaceOptions_AddCategory, frame) then
      panelCategory = frame
      return frame
    end
  end
  return nil
end

function Settings_.open()
  if ns.Util.inCombat() then
    ns.Util.say(ns.Util.COMBAT_MSG)
    return
  end
  if not panelCategory then Settings_.registerPanel() end
  if not panelCategory then return end
  if type(panelCategory.GetID) == "function" and type(Settings) == "table"
      and Settings.OpenToCategory then
    pcall(Settings.OpenToCategory, panelCategory:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    pcall(InterfaceOptionsFrame_OpenToCategory, builtPanel)
  end
end
