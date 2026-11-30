local addonName, ns = ...; ns.UI = ns.UI or {}; ns.UI.MiniMap = ns.UI.MiniMap or {}
local MiniMap = ns.UI.MiniMap
local UI = ns.UI
local Style, QuestInfo, ZoneArt = UI.Style, UI.QuestInfo, UI.ZoneArt
local method = ns.Util.method
local L, Locale = ns.L, ns.Locale

-- The zone mini map of the detail page: the quest's giver, turn-in and
-- objectives on the zone art; hover names a marker, click sets a waypoint.
-- An objective dot's tooltip says what it is (QuestInfo.objectiveTooltip: name,
-- kind and count, where an item drops, live progress from the quest log).
-- No player dot.
MiniMap.W, MiniMap.H = 300, 200

local SHIELD = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\PinShield"
local GREY = 0.62 -- the click line, as the objective dots' and the world map pins' have it
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local CAPTION_H = 16

local function level(frame, plus)
  return (method(frame, "GetFrameLevel") or 1) + plus
end

local function disc(parent, size, color, layer)
  local t = Style.texture(parent, layer or "ARTWORK", nil, DISC)
  t:SetSize(size, size)
  t:SetPoint("CENTER", parent, "CENTER", 0, 0)
  t:SetVertexColor(color[1], color[2], color[3])
  return t
end

-- Shift+click marking (UI/Mark.lua): while the mouse
-- is over a marker that names an NPC (QuestInfo.markName) and Shift is held, Mark
-- lays a cover over it; the cover's click targets and marks the NPC and runs the
-- marker's own click.
local markApi = Style.markApi

-- The marker's NPC, from one QuestInfo.markName: the name a Shift+click marks (the
-- client's; nil when it cannot be marked) and the NPC's ID (nil without one).
local function markTarget(point)
  local name, npcID = QuestInfo.markName(ns.Advisor and ns.Advisor.db, point)
  local M = markApi()
  if not (M and name and M.markable(name, npcID)) then name = nil end
  return name, npcID
end

-- The marker's tooltip, owned by owner: the marker, or the cover over it. A giver's or
-- turn-in's shield says what a click does under its label (an objective dot's last line
-- does: QuestInfo.objectiveTooltip). A markable marker's tooltip ends with the Shift+click
-- line. Returns markTarget's name and NPC ID (nil, nil without a tooltip).
local function showTooltip(mm, b, owner)
  if type(GameTooltip) ~= "table" or not b.point then return nil, nil end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if b.point.kind == "objective" then
    local model = mm.model
    local live = QuestInfo.liveObjectives(model and model.questID)
    for i, l in ipairs(QuestInfo.objectiveTooltip(b.point, model, live)) do
      if i == 1 then GameTooltip:SetText(l[1], l[2], l[3], l[4]) else GameTooltip:AddLine(l[1], l[2], l[3], l[4]) end
    end
  else
    GameTooltip:SetText(b.point.label .. " " .. Style.coords(b.point.x, b.point.y), 1, 1, 1)
    GameTooltip:AddLine(L["Click: set waypoint"], GREY, GREY, GREY)
  end
  local name, npcID = markTarget(b.point)
  if name then GameTooltip:AddLine(markApi().tooltipLine(name)) end
  GameTooltip:Show()
  return name, npcID
end

local function clickMarker(mm, b)
  local p = b.point
  if p and mm.mapID then
    local model = mm.model
    local id = model and model.questID
    local task
    if id ~= nil then
      if p.kind == "objective" then
        task = { actions = { { id, "objective" } },
          objectiveIndex = type(p.objective) == "table" and p.objective.index or nil }
      elseif p.kind == "giver" or p.kind == "turnin" then
        -- a giver marker is for the pickup; one that is the turn-in too follows the quest, and
        -- so does the giver of a quest due for its turn-in at an unknown place (the turn-in at
        -- the one spot known; turninUnknown)
        local turnin = p.kind == "turnin" or (p.merged and model.complete) or model.turninUnknown
        task = { actions = { { id, turnin and "turnin" or "pickup" } } }
      end
    end
    -- who is at the marker, for the focus pin Nav adds when the waypoint fails: the NPC
    -- a Shift+click on the marker marks, or no one
    -- (the data's name, as the world map's pins carry it)
    local npc, npcID = QuestInfo.markName(ns.Advisor and ns.Advisor.db, p, QuestInfo.dataName)
    local who = npc and { kind = 1, id = npcID, name = npc } or nil
    UI.Nav.showPlace({ mapID = mm.mapID, x = p.x, y = p.y }, p.label, p.kind, task, who)
  end
end

-- The cover's handlers while the marker shows point. The marker takes the left
-- button only (a Button's default), so a right click on the cover does nothing.
local function markHandlers(mm, b, point)
  return {
    click = function(button)
      if button == "LeftButton" then clickMarker(mm, b) end
    end,
    enter = function(cover) showTooltip(mm, b, cover) end,
    leave = function(cover) Style.leaveMarkable(b, cover) end,
    -- the marker still shows point, is visible and is under the mouse
    valid = function()
      return b.point == point and method(b, "IsVisible") and method(b, "IsMouseOver") and true or false
    end,
  }
end

local function newMarker(mm)
  local b = CreateFrame("Button", nil, mm.box)
  method(b, "SetFrameLevel", level(mm.box, 4))
  b.shield = Style.texture(b, "ARTWORK", nil, SHIELD)
  b.shield:SetSize(16, 18)
  b.shield:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.glyph = Style.texture(b, "OVERLAY", "QuestNormal", QuestInfo.MARKER_FILES.QuestNormal)
  b.glyph:SetSize(9, 9)
  b.glyph:SetPoint("CENTER", b, "CENTER", 0, 1)
  b.rim = disc(b, 11, { 0, 0, 0 }, "BACKGROUND")
  b.dot = disc(b, 9, { 0.9, 0.25, 0.15 }, "ARTWORK")
  b:SetScript("OnEnter", function(self)
    local name, npcID = showTooltip(mm, self, self)
    -- the marker's NPC, asked for while the mouse is on it: once the name arrives the book
    -- refreshes (Names.onChange, UI/Window.lua) and the marker shows it
    if npcID ~= nil then ns.Util.prefetchName("npc", npcID) end
    if name then markApi().shiftEnter(self, name, markHandlers(mm, self, self.point)) end
  end)
  -- a tooltip the cover owns stays: the cover came up under the mouse
  b:SetScript("OnLeave", function(self) Style.leaveMarkable(self, self) end)
  b:SetScript("OnClick", function(self) clickMarker(mm, self) end)
  return b
end

-- The same quest's markers at the same places: a refresh of what is shown (an advisor
-- result, a name that arrived in the client's language), not another quest.
local function sameMarkers(old, new)
  if not (old and new) or old.questID ~= new.questID or old.mapID ~= new.mapID then return false end
  if #old.points ~= #new.points then return false end
  for i, p in ipairs(new.points) do
    local o = old.points[i]
    if o.kind ~= p.kind or o.x ~= p.x or o.y ~= p.y or (o.merged and true) ~= (p.merged and true) then return false end
  end
  return true
end

-- After a refresh that kept the markers shown: the marker whose tooltip is up (the
-- mouse is on it or on its cover) shows its point's new tooltip, and is marked by
-- its new point: a name now known in the client's language gets its Shift+click line
-- and, with Shift held, its cover; a cover already up keeps going for the new point.
-- `tooltipOnly` (combat starting) redraws the tooltip and leaves the covers alone.
local function refreshHover(mm, tooltipOnly)
  local tip = GameTooltip
  if type(tip) ~= "table" or not method(tip, "IsShown") then return end
  local owner = method(tip, "GetOwner")
  local M = markApi()
  for _, b in ipairs(mm.markers) do
    local c = M and M.covering(b)
    if b.point and method(b, "IsShown") and (owner == b or (c ~= nil and owner == c)) then
      local name = showTooltip(mm, b, owner)
      if tooltipOnly then return end
      if name then
        M.shiftEnter(b, name, markHandlers(mm, b, b.point))
      elseif c then
        M.uncover(c)
      end
      return
    end
  end
end

-- Every mini map made, for the combat redraw below.
local maps = {}

-- Combat starts: the hovered marker's line says marking is off (Mark has let the covers
-- go; no new one now, InCombatLockdown() is still false). It ends: the Shift+click line
-- and, with Shift held, the cover come back.
local function redrawAll(tooltipOnly)
  for _, mm in ipairs(maps) do
    if mm.model and method(mm.frame, "IsShown") then refreshHover(mm, tooltipOnly) end
  end
end

ns.Events.on("PLAYER_REGEN_DISABLED", function() redrawAll(true) end)
ns.Events.on("PLAYER_REGEN_ENABLED", function() redrawAll(false) end)

local function place(mm, w, x, y)
  w:ClearAllPoints()
  w:SetPoint("CENTER", mm.box, "TOPLEFT", x / 100 * MiniMap.W, -y / 100 * MiniMap.H)
end

function MiniMap.new(parent)
  local mm = { markers = {} }
  maps[#maps + 1] = mm
  mm.frame = CreateFrame("Frame", nil, parent)
  mm.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  mm.frame:SetSize(MiniMap.W, MiniMap.H + CAPTION_H)
  mm.box = ZoneArt.newBox(mm.frame, MiniMap.W, MiniMap.H)
  mm.box:SetPoint("TOPLEFT", mm.frame, "TOPLEFT", 0, 0)
  mm.caption = Style.text(mm.frame, "GameFontNormalSmall", Style.INK_SOFT)
  mm.caption:SetPoint("TOPLEFT", mm.frame, "TOPLEFT", 0, -(MiniMap.H + 4))
  mm.caption:SetWidth(MiniMap.W)
  mm.caption:SetWordWrap(true)

  -- Hides the map; shows it for `model` (QuestInfo.miniMap). `quest` is the
  -- detail model. Returns the height the section needs, 0 when hidden.
  -- A refresh of the same markers keeps them shown, so the one under the mouse keeps
  -- its tooltip (refreshHover); another quest's markers are each hidden first, which
  -- lets a cover and a tooltip go with the old point.
  function mm:show(model, quest)
    if not model then self:hide(); return 0 end
    local same = sameMarkers(self.model, model) and method(self.frame, "IsShown") and true or false
    self.mapID, self.model = model.mapID, model
    ZoneArt.draw(self.box, model.mapID, "fit")
    if not same then
      for _, m in ipairs(self.markers) do m:Hide() end
    end
    for i, p in ipairs(model.points) do
      local m = self.markers[i]
      if not m then m = newMarker(self); self.markers[i] = m end
      m.point = p
      if p.kind == "objective" then
        m:SetSize(11, 11)
        m.shield:Hide(); m.glyph:Hide(); m.rim:Show(); m.dot:Show()
      else
        m:SetSize(16, 18)
        local turnin = p.kind == "turnin" or model.complete
        local atlas = turnin and "QuestTurnin" or "QuestNormal"
        Style.setTexture(m.glyph, atlas, QuestInfo.MARKER_FILES[atlas], false)
        m.shield:Show(); m.glyph:Show(); m.rim:Hide(); m.dot:Hide()
      end
      place(self, m, p.x, p.y)
      m:Show()
    end
    local lines = { model.mapName and Locale.format("%s — click a marker for a waypoint", model.mapName)
      or L["Map — click a marker for a waypoint"] }
    for _, o in ipairs(model.others) do
      lines[#lines + 1] = Locale.plural(o.count, "+%d points in %s", Locale.number(o.count), o.name)
    end
    self.caption:SetText(table.concat(lines, "\n"))
    self.frame:Show()
    local h = MiniMap.H + 4 + math.max(self.caption:GetStringHeight() or 0, CAPTION_H - 4)
    self.frame:SetHeight(h)
    if same then refreshHover(self) end
    return h
  end

  function mm:hide()
    self.mapID, self.model = nil, nil
    self.frame:Hide()
  end
  return mm
end
