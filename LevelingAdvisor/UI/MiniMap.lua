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

-- Shift+click marking (UI/Mark.lua; design 2026-11-28 section 2): while the mouse
-- is over a marker that names an NPC (QuestInfo.markName) and Shift is held, Mark
-- lays a cover over it; the cover's click targets and marks the NPC and runs the
-- marker's own click.
local function markApi()
  local M = UI.Mark
  if type(M) == "table" and type(M.shiftEnter) == "function" then return M end
  return nil
end

-- The NPC a Shift+click on the marker marks (its name in the client's language), or nil.
local function markName(point)
  local M = markApi()
  if not M then return nil end
  local name, npcID = QuestInfo.markName(ns.Advisor and ns.Advisor.db, point)
  if name and M.markable(name, npcID) then return name end
  return nil
end

-- The marker's NPC, asked for while the mouse is on it: once the name arrives the book
-- refreshes (Names.onChange, UI/Window.lua) and the marker shows it.
local function prefetch(point)
  local _, npcID = QuestInfo.markName(ns.Advisor and ns.Advisor.db, point)
  if npcID ~= nil then ns.Util.prefetchName("npc", npcID) end
end

local function hideTooltipOf(owner)
  if type(GameTooltip) == "table" and method(GameTooltip, "GetOwner") == owner then method(GameTooltip, "Hide") end
end

-- The marker's tooltip, owned by owner: the marker, or the cover over it. A
-- markable marker's tooltip ends with the Shift+click line.
local function showTooltip(mm, b, owner)
  if type(GameTooltip) ~= "table" or not b.point then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if b.point.kind == "objective" then
    local model = mm.model
    local live = QuestInfo.liveObjectives(model and model.questID)
    for i, l in ipairs(QuestInfo.objectiveTooltip(b.point, model, live)) do
      if i == 1 then GameTooltip:SetText(l[1], l[2], l[3], l[4]) else GameTooltip:AddLine(l[1], l[2], l[3], l[4]) end
    end
  else
    GameTooltip:SetText(b.point.label .. " " .. Style.coords(b.point.x, b.point.y), 1, 1, 1)
  end
  local name = markName(b.point)
  if name then GameTooltip:AddLine(markApi().tooltipLine(name)) end
  GameTooltip:Show()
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
        -- a giver marker is for the pickup; one that is the turn-in too follows the quest
        local turnin = p.kind == "turnin" or (p.merged and model.complete)
        task = { actions = { { id, turnin and "turnin" or "pickup" } } }
      end
    end
    UI.Nav.showPlace({ mapID = mm.mapID, x = p.x, y = p.y }, p.label, p.kind, task)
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
    leave = function(cover)
      hideTooltipOf(cover)
      local M = markApi()
      if M then M.shiftLeave(b) end
    end,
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
    prefetch(self.point)
    showTooltip(mm, self, self)
    local name = markName(self.point)
    if name then markApi().shiftEnter(self, name, markHandlers(mm, self, self.point)) end
  end)
  -- a tooltip the cover owns stays: the cover came up under the mouse
  b:SetScript("OnLeave", function(self)
    hideTooltipOf(self)
    local M = markApi()
    if M then M.shiftLeave(self) end
  end)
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
local function refreshHover(mm)
  local tip = GameTooltip
  if type(tip) ~= "table" or not method(tip, "IsShown") then return end
  local owner = method(tip, "GetOwner")
  local M = markApi()
  for _, b in ipairs(mm.markers) do
    local c = M and M.covering(b)
    if b.point and method(b, "IsShown") and (owner == b or (c ~= nil and owner == c)) then
      showTooltip(mm, b, owner)
      local name = markName(b.point)
      if name then
        M.shiftEnter(b, name, markHandlers(mm, b, b.point))
      elseif c then
        M.uncover(c)
      end
      return
    end
  end
end

local function place(mm, w, x, y)
  w:ClearAllPoints()
  w:SetPoint("CENTER", mm.box, "TOPLEFT", x / 100 * MiniMap.W, -y / 100 * MiniMap.H)
end

function MiniMap.new(parent)
  local mm = { markers = {} }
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
