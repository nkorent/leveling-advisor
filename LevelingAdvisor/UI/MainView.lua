local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.MainView = ns.UI.MainView or {}
local UI = ns.UI
local MainView = UI.MainView
local Style, Model, ZoneArt, List, QuestRow = UI.Style, UI.Model, UI.ZoneArt, UI.List, UI.QuestRow
local call, method = ns.Util.call, ns.Util.method
local L = ns.L

-- The main page. Left: character line, XP bar, three recommended
-- zone cards and the dungeon card. Right: the recommended quests in sections.
local W, CARD_H, GAP = Style.CONTENT_W, 88, 8
local BORDER, BORDER_HERE, BORDER_HOVER = { 0.16, 0.11, 0.05 }, Style.GOLD, { 0.66, 0.57, 0.36 }
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local XP_COLOR, RESTED_COLOR = { 0.58, 0.0, 0.55 }, { 0.0, 0.39, 0.88, 0.55 }
local ZONE_CARDS = 3
-- What a click does (Style.tooltip): a card, a heading of the quest list, its "+M more steps".
local ZONE_TIP = L["Opens this zone's page with your route and its quests."]
local DUNGEON_TIP = L["Opens this dungeon's page."]
-- Under a card's click hint when it has an estimate line (1.1.0): what the line assumes.
local ZONE_ESTIMATE_TIP = L["The time is your route here at your running speed, about 30 s for each quest action, and the trip to the zone. Real times vary."]
local DUNGEON_ESTIMATE_TIP = L["The time is a typical run with a group of 5, not a full clear. The XP is your quests here plus your share of most of the creatures. Real times vary with the group and how fast you kill."]
local HEADER_TIP = L["Shows or hides the quests under this heading."]
local MORE_TIP = L["Opens the zone's page with the whole route."]

local function setBorder(card, c)
  for _, t in ipairs(card.border) do t:SetColorTexture(c[1], c[2], c[3], 1) end
end

local function newBorder(over)
  local edges = {}
  for i = 1, 4 do edges[i] = over:CreateTexture(nil, "OVERLAY") end
  edges[1]:SetPoint("TOPLEFT"); edges[1]:SetPoint("TOPRIGHT"); edges[1]:SetHeight(2)
  edges[2]:SetPoint("BOTTOMLEFT"); edges[2]:SetPoint("BOTTOMRIGHT"); edges[2]:SetHeight(2)
  edges[3]:SetPoint("TOPLEFT"); edges[3]:SetPoint("BOTTOMLEFT"); edges[3]:SetWidth(2)
  edges[4]:SetPoint("TOPRIGHT"); edges[4]:SetPoint("BOTTOMRIGHT"); edges[4]:SetWidth(2)
  return edges
end

-- Darkens the art from the left (text side) to the right.
local function shade(over)
  local tex = over:CreateTexture(nil, "BACKGROUND")
  tex:SetAllPoints(over)
  tex:SetColorTexture(1, 1, 1, 1)
  local a, b = call(CreateColor, 0, 0, 0, 0.82), call(CreateColor, 0, 0, 0, 0.08)
  if not (a and b and pcall(tex.SetGradient, tex, "HORIZONTAL", a, b)) then
    tex:SetColorTexture(0, 0, 0, 0.5)
  end
  return tex
end

-- A 382 x 88 card button for a zone or the dungeon (kind: "zone" or "dungeon"; its tooltip,
-- set once, says what a click opens); card:set(m, kind) fills it from that kind's model.
function MainView.card(parent, kind)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(W, CARD_H)
  local card = { frame = btn, art = ZoneArt.newBox(btn, W, CARD_H) }
  card.art:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
  local base = method(btn, "GetFrameLevel") or 1
  method(card.art, "SetFrameLevel", base + 1)
  method(card.art.canvas, "SetFrameLevel", base + 2)

  local over = CreateFrame("Frame", nil, btn)
  over:SetAllPoints(btn)
  method(over, "SetFrameLevel", base + 5)
  card.shade = shade(over)
  card.border = newBorder(over)
  card.nameText = Style.text(over, "GameFontNormalLarge", Style.GOLD)
  card.nameText:SetPoint("TOPLEFT", over, "TOPLEFT", 10, -8)
  card.levelsText = Style.text(over, "GameFontHighlightSmall")
  card.levelsText:SetPoint("LEFT", card.nameText, "RIGHT", 8, 0)
  card.statsText = Style.text(over, "GameFontHighlightSmall")
  card.statsText:SetPoint("TOPLEFT", over, "TOPLEFT", 10, -34)
  card.estimateText = Style.text(over, "GameFontHighlightSmall")
  card.estimateText:SetPoint("TOPLEFT", card.statsText, "BOTTOMLEFT", 0, -2)
  card.reasonText = Style.text(over, "GameFontHighlightSmall", Style.REASON)
  card.reasonText:SetPoint("BOTTOMLEFT", over, "BOTTOMLEFT", 10, 9)
  card.reasonText:SetWidth(W - 20)
  card.reasonText:SetWordWrap(false)
  card.nameText:SetWordWrap(false)
  -- text over bright art stays legible with a shadow
  for _, fs in ipairs({ card.nameText, card.levelsText, card.statsText, card.estimateText, card.reasonText }) do
    method(fs, "SetShadowColor", 0, 0, 0, 1)
    method(fs, "SetShadowOffset", 1, -1)
  end
  btn.laCard = card

  function card:set(m, kind)
    self.model, self.kind = m, kind
    self.nameText:SetText(m.name or "")
    self.levelsText:SetText(m.group and (m.levels .. Style.SEP .. m.group) or m.levels or "")
    -- a long name is cut with an ellipsis before it reaches the levels text
    local room = W - 20 - 8 - (self.levelsText:GetStringWidth() or 0)
    self.nameText:SetWidth(math.max(40, math.min(self.nameText:GetStringWidth() or 0, room)))
    self.statsText:SetText(m.stats or "")
    self.estimateText:SetText(m.estimate or "")
    local more = m.estimate and (kind == "dungeon" and DUNGEON_ESTIMATE_TIP or ZONE_ESTIMATE_TIP) or nil
    Style.tooltip(btn, nil, kind == "dungeon" and DUNGEON_TIP or ZONE_TIP, nil, more)
    self.reasonText:SetText(m.reason or "")
    self.here = m.isHere and true or false
    setBorder(self, self.here and BORDER_HERE or BORDER)
    ZoneArt.draw(self.art, kind == "dungeon" and m.artMapID or m.mapID, "crop")
  end

  btn:SetScript("OnEnter", function() setBorder(card, BORDER_HOVER) end)
  btn:SetScript("OnLeave", function() setBorder(card, card.here and BORDER_HERE or BORDER) end)
  Style.tooltip(btn, nil, kind == "dungeon" and DUNGEON_TIP or ZONE_TIP)
  btn:SetScript("OnClick", function()
    local m = card.model
    if not m then return end
    if card.kind == "dungeon" then
      UI.show({ kind = "dungeon", key = m.key })
    else
      UI.show({ kind = "zone", mapID = m.mapID })
    end
  end)
  return card
end

local function newBar(parent, color, level)
  local bar = CreateFrame("StatusBar", nil, parent)
  bar:SetSize(W, 12)
  bar:SetStatusBarTexture(BAR_TEXTURE)
  bar:SetStatusBarColor(color[1], color[2], color[3], color[4])
  method(bar, "SetFrameLevel", level)
  return bar
end

local view = {}

-- "Your route": the plan the guide follows (the top recommended zone's, or the next zone's once
-- its route ran out) and the zone page shows (Model.topRoute). nil without one.
local function yourRoute(ctx)
  return Model.topRoute(ctx.state, ctx.db)
end

local function setQuestList()
  if not view.list then return end
  local ctx = UI.context()
  local collapsed = ns.chardb and ns.chardb.collapsed or {}
  local ui = ns.chardb and ns.chardb.ui
  -- a route that fails to build costs the section, never the list
  local route = ns.Util.safe(yourRoute, ctx)
  view.list:set(Model.questList(ctx.rec, collapsed, ui and ui.laterOpen, route))
end

local function buildHeader(frame)
  local root = CreateFrame("Frame", nil, frame)
  root:SetAllPoints(frame)
  local p = { root = root }
  p.sign = root:CreateTexture(nil, "ARTWORK")
  p.sign:SetSize(16, 16)
  p.sign:SetPoint("LEFT", root, "LEFT", 2, 0)
  p.title = Style.text(root, "QuestFont", Style.INK)
  p.title:SetPoint("LEFT", root, "LEFT", 22, 0)
  p.count = Style.text(root, "QuestFont", Style.INK_SOFT)
  p.count:SetJustifyH("RIGHT")
  p.count:SetPoint("RIGHT", root, "RIGHT", -4, 0)
  return p
end

local function buildText(frame)
  local root = CreateFrame("Frame", nil, frame)
  root:SetAllPoints(frame)
  local p = { root = root }
  p.text = Style.text(root, "QuestFont", Style.INK_SOFT)
  p.text:SetPoint("TOPLEFT", root, "TOPLEFT", 0, -6)
  p.text:SetWidth(W)
  return p
end

local function toggle(key)
  local c = ns.chardb
  if not c then return end
  if key == "later" then -- collapsed by default: the saved flag is "open"
    c.ui = c.ui or {}
    c.ui.laterOpen = not c.ui.laterOpen
    setQuestList()
    return
  end
  c.collapsed = c.collapsed or {}
  if c.collapsed[key] then c.collapsed[key] = nil else c.collapsed[key] = true end
  setQuestList()
end

-- "+M more steps": a line that opens the zone page.
local function buildMore(frame)
  local root = CreateFrame("Frame", nil, frame)
  root:SetAllPoints(frame)
  local p = { root = root }
  p.text = Style.text(root, "QuestFont", Style.INK_SOFT)
  p.text:SetPoint("LEFT", root, "LEFT", 34, 0)
  p.text:SetWidth(W - 34)
  return p
end

-- A step of "Your route", drawn as on the zone page: its quest opens that quest on the zone
-- page (the element's mapID), its pin shows the place on the map.
local ROUTE_STEP = {
  onQuest = function(id, e) UI.show({ kind = "zone", mapID = e.mapID, questID = id }) end,
  onPin = function(step) UI.RouteView.showStep(step) end,
}

local function stepRow(frame, e)
  UI.RouteView.stepElement(frame, e.step, ROUTE_STEP, e)
end

-- The clicks of the header and "+M more steps" rows, one function each for every row: the
-- section key and the zone are the frame's part's, from its last render.
local function onHeaderClick(frame) toggle(frame.laHeader.key) end

local function onMoreClick(frame, button)
  if button and button ~= "LeftButton" then return end
  UI.show({ kind = "zone", mapID = frame.laMore.mapID })
end

-- Fills a pooled row frame for one list element (header, quest, step, more or text).
function MainView.initRow(frame, e)
  if e.kind == "step" then
    stepRow(frame, e)
  elseif e.kind == "more" then
    local p = List.part(frame, "more", buildMore)
    p.mapID = e.mapID
    p.text:SetText(e.text or "")
    frame:SetScript("OnClick", onMoreClick)
    Style.tooltip(frame, nil, MORE_TIP)
  elseif e.kind == "header" then
    local p = List.part(frame, "header", buildHeader)
    p.key = e.key
    Style.setTexture(p.sign, nil, e.collapsed and "Interface\\Buttons\\UI-PlusButton-Up"
      or "Interface\\Buttons\\UI-MinusButton-Up")
    p.title:SetText(e.title or "")
    p.count:SetText(tostring(e.count or 0))
    frame:SetScript("OnClick", onHeaderClick)
    Style.tooltip(frame, nil, HEADER_TIP)
  elseif e.kind == "quest" then
    local cur = UI.current()
    QuestRow.render(frame, e.row, { sectionKey = e.sectionKey,
      selected = cur and cur.questID == e.row.questID })
  else
    local p = List.part(frame, "text", buildText)
    p.text:SetText(e.text or "")
    frame:SetScript("OnClick", nil)
    Style.tooltip(frame, nil, nil) -- a pooled frame: no click, no tooltip
  end
end

-- The guide's controls. "Guide: On/Paused/Off" sits at the right of the "Recommended Quests"
-- heading, above its rule: on or paused it turns the guide off. The two guide modes (0.8.0) sit
-- on their own row under the rule, as the minimap and section menus have them (Menu.addModes):
--   * "Turn in finished quests" at the right end (Journey.entry): greyed out while one runs, its
--     tooltip then giving "Turn-in route · 5 of 12" and the way back; "Continue turn-in route"
--     while one runs with the guide paused; greyed out, "You have no quests to turn in.", when
--     there is nothing to hand in (0.8.1);
--   * "Resume leveling guide" left of it (at the right end without it), while a journey runs or
--     the guide is paused or off (Guide.resumable).
-- They follow Guide.onChange and Journey.onChange. The toggle and the resume button are hidden
-- without the guide module, the turn-in button without the journey module (a new file in 0.7.0:
-- missing after an update followed by a /reload only).
local LIST_TOP = 28 -- the list's offset below the heading
local GUIDE_GAP = 4 -- between the rule and the modes' row, the row and the list, two buttons
local GUIDE_ROW = 22 + GUIDE_GAP -- button height + the gap below it
local resumeBeside -- the resume button is placed left of the turn-in button (nil: not placed yet)

-- "Resume leveling guide" left of "Turn in finished quests" (beside), else at the row's right end.
local function placeResume(beside)
  if resumeBeside == beside then return end
  resumeBeside = beside
  local b = view.resume
  b:ClearAllPoints()
  if beside then
    b:SetPoint("RIGHT", view.turnIn, "LEFT", -GUIDE_GAP, 0)
  else
    b:SetPoint("TOPRIGHT", view.questsHeading.rule, "BOTTOMRIGHT", 0, -GUIDE_GAP)
  end
end

local function refreshGuide()
  local G, J = ns.UI.Guide, ns.UI.Journey
  if view.guideToggle then
    view.guideToggle:SetShown(G ~= nil)
    view.guideToggle:SetText(G and G.label() or L["Guide: Off"])
    if G then Style.tooltip(view.guideToggle, G.toggleTip()) end
  end
  if not view.turnIn then return end
  local offered = J ~= nil
  view.turnIn:SetShown(offered)
  if offered then
    local label, enabled, title, text = J.entry()
    view.turnIn:SetText(label)
    view.turnIn:SetEnabled(enabled)
    Style.tooltip(view.turnIn, title, text)
  end
  -- one slot: "Resume leveling guide" while the guide does not lead; else, while the player
  -- quests in a zone of their own choice, "Recommended guide" (1.14.0)
  local resumable = G ~= nil and G.resumable() and true or false
  local own, ownTitle, ownText
  if G and not resumable then own, ownTitle, ownText = G.ownEntry() end
  view.resume:SetShown(resumable or own ~= nil)
  view.resume:SetText(own or L["Resume leveling guide"])
  if own then Style.tooltip(view.resume, ownTitle, ownText) elseif G then Style.tooltip(view.resume, G.resumeTip()) end
  view.resume.laOwn = own ~= nil
  placeResume(offered)
end

-- Sizes a button to its widest label: the text width + 24 (the template's
-- ends), at least min; fallback when the client cannot measure the text.
local function fitWidth(b, labels, min, fallback)
  local fs = method(b, "GetFontString")
  local widest
  for _, label in ipairs(labels) do
    b:SetText(label)
    local w = method(fs, "GetStringWidth")
    if type(w) == "number" and w > 0 then widest = math.max(widest or 0, w) end
  end
  b:SetWidth(widest and math.max(min, widest + 24) or fallback)
end

function MainView.buildGuideControls(right)
  view.guideToggle = Style.button(right, L["Guide: On"], 100)
  fitWidth(view.guideToggle, { L["Guide: On"], L["Guide: Paused"], L["Guide: Off"] }, 80, 100)
  view.guideToggle:SetPoint("BOTTOMRIGHT", view.questsHeading.rule, "TOPRIGHT", 0, 2)
  -- a long heading at a large text size stops short of the toggle
  view.questsHeading:SetWidth(W - view.guideToggle:GetWidth() - 8)
  view.questsHeading:SetWordWrap(false)
  view.guideToggle:SetScript("OnClick", function()
    local G = ns.UI.Guide
    if G then G.setEnabled(not G.enabled()) end
  end)
  -- the two modes: "Turn in finished quests" at the row's right end
  view.turnIn = Style.button(right, L["Turn in finished quests"], 170)
  fitWidth(view.turnIn, { L["Turn in finished quests"], L["Continue turn-in route"] }, 100, 170)
  view.turnIn:SetPoint("TOPRIGHT", view.questsHeading.rule, "BOTTOMRIGHT", 0, -GUIDE_GAP)
  view.turnIn:SetScript("OnClick", UI.Menu.turnIn)
  view.resume = Style.button(right, L["Resume leveling guide"], 160)
  fitWidth(view.resume, { L["Resume leveling guide"], L["Recommended guide"] }, 100, 160)
  view.resume:SetScript("OnClick", function(self)
    if self.laOwn then UI.Menu.recommended() else UI.Menu.resumeLeveling() end
  end)
  if ns.UI.Guide then
    Style.tooltip(view.resume, ns.UI.Guide.resumeTip())
    ns.UI.Guide.onChange(refreshGuide)
  end
  if ns.UI.Journey then ns.UI.Journey.onChange(refreshGuide) end
  if ns.Advisor.onChoice then ns.Advisor.onChoice(refreshGuide) end
  refreshGuide()
end

local function build(leftParent, rightParent)
  local left = CreateFrame("Frame", nil, leftParent)
  left:SetAllPoints(leftParent)
  local right = CreateFrame("Frame", nil, rightParent)
  right:SetAllPoints(rightParent)
  view.right = right
  view.questsHeading = Style.heading(right, L["Recommended Quests"])
  view.questsHeading:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  MainView.buildGuideControls(right)
  view.list = List.new(right, function(frame, e) MainView.initRow(frame, e) end)
  if view.list then
    local top = LIST_TOP + (ns.UI.Guide and GUIDE_ROW or 0)
    view.list.box:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -top)
    view.list.box:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
    view.list.bar:SetPoint("TOPLEFT", view.list.box, "TOPRIGHT", 4, 0)
    view.list.bar:SetPoint("BOTTOMLEFT", view.list.box, "BOTTOMRIGHT", 4, 0)
  else
    view.noList = Style.text(right, "QuestFont", Style.INK_SOFT)
    view.noList:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -34)
    view.noList:SetText(L["The quest list is not available on this client."])
  end

  view.charLeft = Style.text(left, "QuestFont", Style.INK)
  view.charLeft:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  view.charRight = Style.text(left, "QuestFont", Style.INK)
  view.charRight:SetJustifyH("RIGHT")
  view.charRight:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)
  view.charLeft:SetPoint("RIGHT", view.charRight, "LEFT", -8, 0)
  view.charLeft:SetWordWrap(false)

  local base = method(left, "GetFrameLevel") or 1
  view.rested = newBar(left, RESTED_COLOR, base + 1)
  view.rested:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -22)
  local back = view.rested:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints(view.rested)
  back:SetColorTexture(0, 0, 0, 0.45)
  view.xp = newBar(left, XP_COLOR, base + 2)
  view.xp:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -22)

  view.zonesHeading = Style.heading(left, L["Recommended Zones"])
  view.zonesHeading:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -46)
  -- the Leveling Guide page (1.8.0, UI/GuideView.lua): at the heading's right end
  -- 1.14.0 (the owner, 2026-12-13): a cog, for it is the guide's switches
  local used = 0
  if UI.GuideView then
    view.guidePage = Style.cogButton(left)
    view.guidePage:SetPoint("BOTTOMRIGHT", view.zonesHeading.rule, "TOPRIGHT", 0, 2)
    view.guidePage:SetScript("OnClick", UI.GuideView.open)
    Style.tooltip(view.guidePage, L["Guide settings"],
      L["Opens the guide's page: its switches, your next step, your class training and the zones ahead."])
    used = view.guidePage:GetWidth() + GUIDE_GAP
  end
  -- every zone and dungeon (1.14.0, UI/BrowseView.lua): left of the cog
  if UI.BrowseView then
    view.browse = Style.button(left, L["All zones and dungeons"], 170)
    fitWidth(view.browse, { L["All zones and dungeons"] }, 100, 170)
    view.browse:SetPoint("BOTTOMRIGHT", view.zonesHeading.rule, "TOPRIGHT", -used, 2)
    view.browse:SetScript("OnClick", UI.BrowseView.open)
    Style.tooltip(view.browse, L["All zones and dungeons"],
      L["Lists every zone and dungeon, not only the recommended ones. Open one to be guided in that zone, or to pick up that dungeon's quests."])
    used = used + view.browse:GetWidth() + 8
  end
  if used > 0 then
    view.zonesHeading:SetWidth(W - used)
    view.zonesHeading:SetWordWrap(false)
  end
  view.cards = {}
  for i = 1, ZONE_CARDS do
    local c = MainView.card(left, "zone")
    c.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -(72 + (i - 1) * (CARD_H + GAP)))
    view.cards[i] = c
  end
  view.empty = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.empty:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -82)
  view.empty:SetText(L["No zones to recommend right now."])

  view.dungeonHeading = Style.heading(left, L["Recommended Dungeon"])
  view.dungeonHeading:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -366)
  view.dungeon = MainView.card(left, "dungeon")
  view.dungeon.frame:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -392)
  return left, right
end

local function setHeading(h, shown)
  h:SetShown(shown)
  h.rule:SetShown(shown)
end

local function update(_, ctx)
  setQuestList()
  refreshGuide()
  local m = Model.left(ctx.rec, ctx.state, ctx.db, UI.playerInfo())
  view.charLeft:SetText(m.char.left)
  view.charRight:SetText(m.char.right)
  local max = m.char.xpMax > 0 and m.char.xpMax or 1
  view.xp:SetMinMaxValues(0, max)
  view.xp:SetValue(m.char.xp)
  view.rested:SetMinMaxValues(0, max)
  view.rested:SetValue(math.min(m.char.xp + m.char.rested, max))

  setHeading(view.zonesHeading, true)
  for i, c in ipairs(view.cards) do
    local z = m.zones[i]
    if z then c:set(z, "zone") end
    c.frame:SetShown(z ~= nil)
  end
  view.empty:SetShown(#m.zones == 0)
  setHeading(view.dungeonHeading, m.dungeon ~= nil)
  if m.dungeon then view.dungeon:set(m.dungeon, "dungeon") end
  view.dungeon.frame:SetShown(m.dungeon ~= nil)
end

-- What the tour rings (UI/Tour.lua, 1.2.0). The first and the last card the page shows (the zone
-- cards, then the dungeon card), or nil while it shows none.
function MainView.cardFrames()
  local first = view.cards and view.cards[1]
  if not (first and first.frame:IsShown()) then return nil end
  local last = first.frame
  for _, c in ipairs(view.cards) do
    if c.frame:IsShown() then last = c.frame end
  end
  if view.dungeon.frame:IsShown() then last = view.dungeon.frame end
  return first.frame, last
end

-- The right page: "Your route" under the guide's buttons; nil before the page is built.
function MainView.routePage()
  return view.right
end

UI.registerView("main", { build = build, update = update })
