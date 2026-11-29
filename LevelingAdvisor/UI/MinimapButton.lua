local _, ns = ...; ns.UI = ns.UI or {}
local QuestLogTab = ns.UI.QuestLogTab -- UI/QuestLogTab.lua: the logo (ICON), the tab's glow (update)
local L = ns.L

-- Minimap button (ns.UI.MinimapButton): a LibDBIcon-style round button on the
-- minimap edge, written by us (no library). Left-click toggles the book,
-- right-click opens the guide menu (Guide on/off, Continue, Settings), drag moves it around the edge.
-- State: the angle (degrees) lives in LevelingAdvisorDB.window.minimap.angle;
-- visibility has ONE source of truth, the "minimap" setting (Settings.get).
-- A file of its own since 0.6.1 (it was part of UI/QuestLogTab.lua): until the client
-- restarts after the update, the client does not load it, and there is no button.
ns.UI.MinimapButton = ns.UI.MinimapButton or {}
local MB = ns.UI.MinimapButton
MB.DEFAULT_ANGLE = 200
MB.MARGIN = 10 -- button centre sits this far outside the minimap's edge
local MM = "Interface\\Minimap\\"
MB.MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local mmButton
local num = ns.Util.methodNumber

local function minimap()
  local m = _G.Minimap
  if type(m) == "table" then return m end
end

function MB.getAngle()
  local w = type(ns.db) == "table" and ns.db.window
  local m = type(w) == "table" and w.minimap
  local a = type(m) == "table" and tonumber(m.angle)
  return a or MB.DEFAULT_ANGLE
end

local function setAngle(a)
  if type(ns.db) ~= "table" then return end
  if type(ns.db.window) ~= "table" then ns.db.window = {} end
  if type(ns.db.window.minimap) ~= "table" then ns.db.window.minimap = {} end
  ns.db.window.minimap.angle = a
end

local function isSquare()
  local ok, shape = pcall(function() return _G.GetMinimapShape and _G.GetMinimapShape() end)
  return ok and shape == "SQUARE"
end

-- Offset from the minimap centre for an angle: on a circle of radius
-- width/2 + MARGIN, or clamped to the square edge for square minimaps.
function MB.position(angle)
  local mm = minimap()
  local w = (mm and num(mm, "GetWidth")) or 140
  local r = w / 2 + MB.MARGIN
  local c, s = math.cos(math.rad(angle)), math.sin(math.rad(angle))
  if isSquare() then
    local d = r * math.sqrt(2)
    return math.max(-r, math.min(r, c * d)), math.max(-r, math.min(r, s * d))
  end
  return c * r, s * r
end

function MB.reposition()
  local mm = minimap()
  if not (mmButton and mm) then return end
  local x, y = MB.position(MB.getAngle())
  mmButton:ClearAllPoints()
  mmButton:SetPoint("CENTER", mm, "CENTER", x, y)
end

function MB.refresh()
  if not mmButton then return end
  local on = true
  if ns.Settings and ns.Settings.get then on = ns.Settings.get("minimap") ~= false end
  mmButton:SetShown(on)
end

local function dragUpdate()
  local mm = minimap()
  if not mm then return end
  local ok, a = pcall(function()
    local cx, cy = _G.GetCursorPosition()
    local scale = mm:GetEffectiveScale()
    local mx, my = mm:GetCenter()
    return math.deg(math.atan2(cy / scale - my, cx / scale - mx)) % 360
  end)
  if not (ok and type(a) == "number") then return end
  setAngle(a)
  MB.reposition()
end

local function mmTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("Leveling Advisor")
  GameTooltip:AddLine(L["Click: open the book"], 0.7, 0.7, 0.7)
  GameTooltip:AddLine(L["Right-click: guide and settings"], 0.7, 0.7, 0.7)
  GameTooltip:AddLine(L["Drag: move"], 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

-- Always builds a new button; attach() is the idempotent entry point.
function MB.build()
  local mm = minimap()
  if not mm then return nil end
  local btn = CreateFrame("Button", "LevelingAdvisorMinimapButton", mm)
  btn:SetSize(31, 31)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel((num(mm, "GetFrameLevel") or 0) + 8)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")

  local bg = btn:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetPoint("CENTER", btn, "CENTER", 0, 0)
  bg:SetTexture(MM .. "UI-Minimap-Background")
  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER", btn, "CENTER", 1, -1)
  icon:SetTexture(QuestLogTab.ICON)
  -- Circular mask when the client supports it; otherwise the plain square icon.
  pcall(icon.SetMask, icon, MB.MASK)
  btn.laIcon = icon
  local border = btn:CreateTexture(nil, "OVERLAY")
  border:SetSize(50, 50)
  border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  border:SetTexture(MM .. "MiniMap-TrackingBorder")
  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetTexture(MM .. "UI-Minimap-ZoomButton-Highlight")
  hl:SetBlendMode("ADD")

  btn:SetScript("OnMouseDown", function() icon:SetPoint("CENTER", btn, "CENTER", 2, -2) end)
  btn:SetScript("OnMouseUp", function() icon:SetPoint("CENTER", btn, "CENTER", 1, -1) end)
  btn:SetScript("OnEnter", mmTooltip)
  btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  btn:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      ns.UI.Menu.openGuide(btn)
    else
      ns.UI.toggle()
      QuestLogTab.update()
    end
  end)
  btn:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", dragUpdate) end)
  btn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

  mmButton = btn
  MB.reposition()
  MB.refresh()
  return btn
end

-- Idempotent; nil without a Minimap. A build error goes to the error handler.
function MB.attach()
  if mmButton then return mmButton end
  if not minimap() then return nil end
  return (ns.Util.safe(MB.build))
end

ns.Init.onReady(function()
  MB.attach()
  ns.Settings.onChange(function(key)
    if key == "minimap" then MB.refresh() end
  end)
end)
