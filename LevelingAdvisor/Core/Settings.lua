local _, ns = ...

local Settings_ = {}
ns.Settings = Settings_

local L, Locale = ns.L, ns.Locale

local PANEL_NAME = "Leveling Advisor"

-- markerIcon: the raid target marker that Shift+click puts on an NPC (1 Star .. 8 Skull; 7 Cross).
-- taskBox: the waypoint task box (UI/TaskBox.lua); its dragged spot is taskBoxPos (default nil).
Settings_.DEFAULTS = { elite = true, dungeons = true, pinsAll = true, recorder = true, minimap = true,
  giverRibbon = true, guide = true, markerIcon = 7, taskBox = true }

-- Kept per character (LevelingAdvisorCharDB.settings, made on the first write);
-- every other key is per account (LevelingAdvisorDB.settings).
Settings_.PER_CHARACTER = { guide = true }

local OPTIONS = {
  { key = "elite", label = L["Include elite and group quests"] },
  { key = "dungeons", label = L["Recommend dungeons and their quests"] },
  { key = "pinsAll", label = L["Show pins for all recommended quest givers"] },
  { key = "recorder", label = L["Record quest data (local only)"] },
  { key = "minimap", label = L["Show minimap button"] },
  { key = "giverRibbon", label = L["Mark recommended quests at quest givers"] },
  { key = "guide", label = L["Guide: set a waypoint to the next step automatically"] },
  { key = "taskBox", label = L["Show what to do at the waypoint"] },
}

local listeners = {}
local panelFrame, panelCategory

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
  for i = 1, #listeners do
    local ok, err = pcall(listeners[i], key, value)
    if not ok then geterrorhandler()(err) end
  end
end

function Settings_.onChange(fn)
  listeners[#listeners + 1] = fn
end

function Settings_.forEngine()
  return { elite = Settings_.get("elite"), dungeons = Settings_.get("dungeons") }
end

function Settings_.aboutLine()
  local meta = ns.Data and ns.Data.meta
  local game = meta and meta.gameData
  return Locale.format("Leveling Advisor %s — GPL-3.0 — data: QuestieDB Forever (GPL-3.0), outof.games, OpenMap (MIT), an in-game census of map sizes and your own recorder.",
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
  return cb
end

-- The marker picker: the 8 raid target icons in a row, the one in use
-- (Mark.marker) highlighted; a click picks markerIcon.
local MARKER_SIZE, MARKER_GAP = 20, 8
local MARKER_LABEL_H = 20 -- the label above the icons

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

local function buildPanel()
  local frame = CreateFrame("Frame", nil, nil)
  frame.name = PANEL_NAME
  local boxes = {}
  for i, opt in ipairs(OPTIONS) do boxes[i] = addCheckbox(frame, i, opt) end
  local top = -16 - #OPTIONS * 30 - 8
  -- fail-soft: without the picker the panel still has its checkboxes
  local ok, markers, height = pcall(addMarkerRow, frame, top)
  if not ok then
    geterrorhandler()(markers)
    markers, height = nil, 0
  end
  local about = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  about:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, top - height - 4)
  about:SetText(Settings_.aboutLine())
  frame:SetScript("OnShow", function()
    for i, opt in ipairs(OPTIONS) do boxes[i]:SetChecked(Settings_.get(opt.key)) end
    if markers then markers:refresh() end
    about:SetText(Settings_.aboutLine())
  end)
  return frame
end

-- Returns the registered category (or legacy frame), or nil when no API exists.
function Settings_.registerPanel()
  local ok, frame = pcall(buildPanel)
  if not ok then return nil end
  if type(Settings) == "table" and Settings.RegisterCanvasLayoutCategory
      and Settings.RegisterAddOnCategory then
    local ok2, category = pcall(function()
      local c = Settings.RegisterCanvasLayoutCategory(frame, PANEL_NAME)
      Settings.RegisterAddOnCategory(c)
      return c
    end)
    if ok2 and category then
      panelFrame, panelCategory = frame, category
      return category
    end
  end
  if type(InterfaceOptions_AddCategory) == "function" then
    if pcall(InterfaceOptions_AddCategory, frame) then
      panelFrame, panelCategory = frame, frame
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
    pcall(InterfaceOptionsFrame_OpenToCategory, panelFrame)
  end
end
