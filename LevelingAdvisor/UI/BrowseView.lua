local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.BrowseView = ns.UI.BrowseView or {}
local UI = ns.UI
local BrowseView = UI.BrowseView
local Style, List = UI.Style, UI.List
local L, Locale = ns.L, ns.Locale

-- The book's page "All zones and dungeons" (1.14.0; the owner, 2026-12-13: "da igrac moze osim
-- recommended dungeons vidjeti i ostale dungeone ... kako bi recimo mogao sada ja kliknuti na neku
-- zonu i pokrenuo guide samo za tu zonu"). Left: every leveling zone of the character's side,
-- lowest level first, with the quests it has for them now. Right: every dungeon of their side.
-- A row opens the zone's or the dungeon's page, where "Guide me here" and "Pick up its quests"
-- are (UI/RouteView.lua). While the player quests in a zone of their own choice, the button at
-- the top goes back to the recommended guide.
local view = {}
local W = Style.CONTENT_W
local ROW_H = 40
local ZONE_TIP = L["Opens this zone's page with your route and its quests."]
local DUNGEON_TIP = L["Opens this dungeon's page."]

-- BrowseView.model(db, state, rec) -> { zones = { { mapID, name, levels, quests, sub } },
-- dungeons = { { key, name, levels, sub } } }: pure but for the names and the choices
-- (Advisor.ownZone, Advisor.dungeonPicked). A zone counts the quests the engine recommends there
-- now (ZoneScore's rule: yellow and green quests and turn-ins, no dungeon quests).
function BrowseView.model(db, state, rec)
  local out = { zones = {}, dungeons = {} }
  if not (db and type(state) == "table") then return out end
  local A, E = ns.Advisor, ns.Eligibility
  local factionID = E.FACTION_ID[state.faction]
  local count = {}
  for _, c in ipairs(ns.Engine.candidates(db, state, rec)) do
    local zone = c.quest.zone
    if zone and ns.Candidates.recommendable(c) and not c.quest.dungeonQuest then
      count[zone] = (count[zone] or 0) + 1
    end
  end
  local own = A.ownZone()
  for _, mapID in ipairs(db:zoneIDs()) do
    local z = db:zone(mapID)
    if z and z.live and z.kind == nil and z.minLevel and z.maxLevel and not E.otherFaction(z.faction, factionID) then
      local n = count[mapID] or 0
      local sub = n > 0 and Locale.plural(n, "%d quests for you now") or L["No quests for you now"]
      if mapID == own then sub = L["Your choice: the guide leads you here"] end
      out.zones[#out.zones + 1] = { mapID = mapID, name = ns.Util.mapName(db, mapID, z.name), min = z.minLevel,
        levels = Style.levels(z.minLevel, z.maxLevel), quests = n, sub = sub, chosen = mapID == own }
    end
  end
  table.sort(out.zones, function(a, b)
    if a.min ~= b.min then return a.min < b.min end
    return a.name < b.name
  end)
  for _, e in ipairs(ns.Dungeons.all(db, state)) do
    local n = #e.open
    local sub = n > 0 and Locale.plural(n, "%d quests to do") or (e.allDone and L["All quests done"] or L["No quests for you now"])
    local picked = A.dungeonPicked(e.key)
    if picked then sub = sub .. Style.SEP .. L["you pick up its quests"] end
    out.dungeons[#out.dungeons + 1] = { key = e.key, name = e.d.name, levels = Style.levels(e.d.minLevel, e.d.maxLevel),
      quests = n, sub = sub, chosen = picked }
  end
  return out
end

local function buildRow(frame)
  local root = CreateFrame("Frame", nil, frame)
  root:SetAllPoints(frame)
  local p = { root = root }
  p.levels = Style.text(root, "QuestFont", Style.INK_SOFT)
  p.levels:SetPoint("TOPRIGHT", root, "TOPRIGHT", -4, -4)
  p.levels:SetJustifyH("RIGHT")
  p.name = Style.text(root, "QuestFont", Style.INK)
  p.name:SetPoint("TOPLEFT", root, "TOPLEFT", 4, -4)
  p.name:SetPoint("RIGHT", p.levels, "LEFT", -8, 0)
  p.name:SetJustifyH("LEFT")
  p.name:SetWordWrap(false)
  p.sub = Style.text(root, "GameFontHighlightSmall", Style.INK_SOFT)
  p.sub:SetPoint("TOPLEFT", p.name, "BOTTOMLEFT", 0, -2)
  p.sub:SetWidth(W - 40)
  p.sub:SetJustifyH("LEFT")
  p.sub:SetWordWrap(false)
  return p
end

local function onRowClick(frame, button)
  if button and button ~= "LeftButton" then return end
  local e = frame.laBrowse and frame.laBrowse.element
  if not e then return end
  if e.kind == "zone" then
    UI.show({ kind = "zone", mapID = e.row.mapID })
  else
    UI.show({ kind = "dungeon", key = e.row.key })
  end
end

local function initRow(frame, e)
  local p = List.part(frame, "browse", buildRow)
  p.element = e
  local row = e.row
  p.name:SetText(row.name)
  p.levels:SetText(row.levels)
  p.sub:SetText(row.sub)
  local ink = (row.quests > 0 or row.chosen) and Style.INK or Style.INK_SOFT
  p.name:SetTextColor(ink[1], ink[2], ink[3])
  frame:SetScript("OnClick", onRowClick)
  Style.tooltip(frame, nil, e.kind == "zone" and ZONE_TIP or DUNGEON_TIP)
end

local function listUnder(list, parent, top)
  if not list then return end
  list.box:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, top)
  list.box:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -20, 0)
  list.bar:SetPoint("TOPLEFT", list.box, "TOPRIGHT", 4, 0)
  list.bar:SetPoint("BOTTOMLEFT", list.box, "BOTTOMRIGHT", 4, 0)
end

local function build(leftParent, rightParent)
  local left = CreateFrame("Frame", nil, leftParent)
  left:SetAllPoints(leftParent)
  local right = CreateFrame("Frame", nil, rightParent)
  right:SetAllPoints(rightParent)
  view.back = Style.button(left, L["Back"], 80)
  view.back:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  view.back:SetScript("OnClick", function() UI.back() end)
  Style.tooltip(view.back, L["Back"], L["Goes back to the page you came from."])
  view.recommended = UI.Guide and UI.Guide.ownButton(left) or nil
  if view.recommended then view.recommended:SetPoint("TOPRIGHT", left, "TOPRIGHT", -20, 0) end
  view.zonesHeading = Style.heading(left, L["Zones"])
  view.zonesHeading:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -34)
  view.zones = List.new(left, initRow)
  listUnder(view.zones, left, -62)
  view.hint = Style.text(right, "GameFontHighlightSmall", Style.INK_SOFT)
  view.hint:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -4)
  view.hint:SetWidth(W)
  view.hint:SetJustifyH("LEFT")
  view.hint:SetText(L["Click a zone or a dungeon to open its page. There you choose to be guided in that zone, or to pick up that dungeon's quests."])
  view.dungeonsHeading = Style.heading(right, L["Dungeons"])
  view.dungeonsHeading:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -34)
  view.dungeons = List.new(right, initRow)
  listUnder(view.dungeons, right, -62)
  if ns.Advisor.onChoice then ns.Advisor.onChoice(function() ns.Util.safe(UI.refresh) end) end
  return left, right
end

local function update(_, ctx)
  local m = BrowseView.model(ctx.db, ctx.state, ctx.rec)
  for _, part in ipairs({ { view.zones, m.zones, "zone" }, { view.dungeons, m.dungeons, "dungeon" } }) do
    if part[1] then
      local elements = {}
      for i, row in ipairs(part[2]) do
        elements[i] = { kind = part[3], row = row, height = Style.fit(ROW_H) }
      end
      part[1]:set(elements, "browse")
    end
  end
  if view.recommended then view.recommended:laRefresh() end
end

function BrowseView.open() UI.show({ kind = "browse" }) end

UI.registerView("browse", { build = build, update = update,
  title = function() return L["All zones and dungeons"] end })
