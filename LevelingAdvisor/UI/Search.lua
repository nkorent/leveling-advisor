local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Search = ns.UI.Search or {}
local UI = ns.UI
local Search = UI.Search
local Style, List, QuestInfo, QuestRow, QuestDetail = UI.Style, UI.List, UI.QuestInfo, UI.QuestRow, UI.QuestDetail
local method = ns.Util.method
local L, Locale = ns.L, ns.Locale

-- Quest search: a box in the book's title strip; the matches fill
-- the left page, the picked quest's detail the right.
Search.LIMIT = 50
local HINT = L["Type at least 2 letters."]
local PROMPT = L["Pick a quest to see its details."]
local W = Style.CONTENT_W

-- Names are matched in lower case, Util.fold's: Latin-1 and Cyrillic capitals fold too
-- ("über" finds "Über", "кровь" finds "Кровь").
local fold = ns.Util.fold

-- db -> { ids = {...}, names = { folded name per id }, client = { folded client title
-- per id } }, built once per db; client titles are added as the game has them.
local cache = setmetatable({}, { __mode = "k" })
local RESCAN = 2 -- seconds: titles the client did not have are read again at most this often

local function index(db)
  local c = cache[db]
  if c then return c end
  c = { ids = {}, names = {}, client = {} }
  for _, id in ipairs(method(db, "questIDs") or {}) do
    -- the name straight from the record: no quest is decoded to build the index
    local name = method(db, "questName", id)
    if type(name) == "string" then
      c.ids[#c.ids + 1] = id
      c.names[#c.ids] = fold(name)
    end
  end
  cache[db] = c
  return c
end

-- On a non-English client a quest also matches by its title in the client's language
-- (UI/Names.lua). Only titles the game has are read (Names.cached): a search never asks
-- the game to load thousands of quests. A title it does not have yet is read again on
-- a later search, at most every RESCAN seconds. The function, or nil on an English
-- client (and without UI/Names.lua).
local function clientTitles(idx)
  local N = UI.Names
  if ns.Locale.code == "enUS" or type(N) ~= "table" or type(N.cached) ~= "function" then return nil end
  local now = ns.Util.call(GetTime)
  local rescan = not (now and idx.scannedAt and now - idx.scannedAt < RESCAN)
  if rescan then idx.scannedAt = now end
  return function(i, id)
    local t = idx.client[i]
    if t == nil and rescan then
      local title = ns.Util.call(N.cached, "quest", id)
      if type(title) == "string" then
        t = fold(title)
        idx.client[i] = t
      end
    end
    return t
  end
end

-- A match's status group, for the order. Completed, ignored and a quest its raw record rules
-- out (Eligibility.mayPass: faction, race, class, a prerequisite not done) are grouped as
-- QuestInfo.availability would, without decoding the quest; only the rest is decoded.
local function groupOf(db, id, state)
  local E, G = ns.Eligibility, QuestInfo.STATUS_GROUP
  if state.completed and state.completed[id] then return G.done end
  if not E.logState(state, id) and not E.mayPass(db, id, state) then return G.unavailable end
  return G[QuestInfo.availability(db, method(db, "quest", id), state)] or 3
end

-- -> rows (at most `limit` QuestInfo rows), total matches, hint.
-- The group of every match is computed (the sort needs it: groupOf); rows are
-- built only for the shown ones. A match by either name counts; the order uses the
-- name shown (the client's title when it has one).
function Search.find(db, query, state, limit)
  limit = limit or Search.LIMIT
  local q = fold(tostring(query or ""):match("^%s*(.-)%s*$"))
  local numeric = q:match("^%d+$") ~= nil
  if not numeric and #q < 2 then return {}, 0, HINT end
  if type(db) ~= "table" or type(state) ~= "table" then return {}, 0, nil end
  local idx = index(db)
  local titleOf = clientTitles(idx)
  local exactID = numeric and tonumber(q) or nil
  local level = tonumber(state.level) or 0
  local matches = {}
  for i, name in ipairs(idx.names) do
    local id = idx.ids[i]
    local byName = string.find(name, q, 1, true)
    local client = titleOf and titleOf(i, id)
    local byClient = client and string.find(client, q, 1, true)
    if byName or byClient or id == exactID then
      matches[#matches + 1] = {
        id = id, name = client or name,
        exact = id == exactID and 0 or 1,
        prefix = (byName == 1 or byClient == 1) and 0 or 1,
        group = groupOf(db, id, state),
        dist = math.abs((tonumber(db:questLevel(id)) or 0) - level),
      }
    end
  end
  table.sort(matches, function(a, b)
    if a.exact ~= b.exact then return a.exact < b.exact end
    if a.prefix ~= b.prefix then return a.prefix < b.prefix end
    if a.group ~= b.group then return a.group < b.group end
    if a.dist ~= b.dist then return a.dist < b.dist end
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  local rows = {}
  for i = 1, math.min(limit, #matches) do
    rows[#rows + 1] = QuestInfo.row(db, matches[i].id, state)
  end
  return rows, #matches, nil
end

function Search.summary(query, shown, total)
  if total == 0 then return Locale.format('No quests match "%s".', query) end
  -- the noun agrees with the total; "Showing 50 of 1234" has always shown its numbers
  -- ungrouped, the count of a full list is grouped ("1,234 quests")
  if total > shown then
    return Locale.plural(total, 'Showing %d of %d quests for "%s"', shown, total, query)
  end
  return Locale.plural(total, '%d quests for "%s"', Locale.number(total), query)
end

---------------------------------------------------------------------------
-- The view.
---------------------------------------------------------------------------
local view = {}
local lastResults = {}

local function initRow(frame, e)
  local zone = e.zone
  QuestRow.render(frame, e.row, {
    selected = UI.current() and UI.current().questID == e.row.questID,
    sub = zone and (zone .. Style.SEP .. (e.row.short or "")) or e.row.short,
    onClick = QuestRow.selectRow,
  })
end

local function build(leftParent, rightParent)
  local left = CreateFrame("Frame", nil, leftParent)
  left:SetAllPoints(leftParent)
  local right = CreateFrame("Frame", nil, rightParent)
  right:SetAllPoints(rightParent)

  view.heading = Style.text(left, "QuestTitleFont", Style.INK)
  view.heading:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  view.heading:SetText(L["Search"])
  view.summary = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.summary:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -34)
  view.summary:SetWidth(W)
  view.summary:SetWordWrap(false)

  view.list = List.new(left, initRow)
  if view.list then
    view.list.box:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -60)
    view.list.box:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -20, 0)
    view.list.bar:SetPoint("TOPLEFT", view.list.box, "TOPRIGHT", 4, 0)
    view.list.bar:SetPoint("BOTTOMLEFT", view.list.box, "BOTTOMRIGHT", 4, 0)
  end
  view.detail = QuestDetail.new(right)
  return left, right
end

local function update(v, ctx)
  local query = tostring(v.query or ""):match("^%s*(.-)%s*$")
  local rows, total, hint = Search.find(ctx.db, query, ctx.state, Search.LIMIT)
  lastResults = rows
  view.summary:SetText(hint or Search.summary(query, #rows, total))
  if view.list then
    local elements = {}
    for i, row in ipairs(rows) do
      local q = method(ctx.db, "quest", row.questID)
      elements[i] = { kind = "quest", row = row, height = QuestRow.height(),
        zone = type(q) == "table" and QuestInfo.zoneName(ctx.db, q.zone) or nil }
    end
    view.list:set(elements, "search:" .. query:lower())
  end
  if v.questID then
    view.detail:show(v.questID, v.source)
  else
    view.detail:clear(PROMPT)
  end
end

UI.registerView("search", { build = build, update = update, title = function() return L["Search"] end })

---------------------------------------------------------------------------
-- The box.
---------------------------------------------------------------------------
UI.onBuild(function(frame)
  local box = CreateFrame("EditBox", "LevelingAdvisorSearchBox", frame, "SearchBoxTemplate")
  box:SetSize(200, 20)
  box:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -40, -34)
  if type(box.Instructions) == "table" then box.Instructions:SetText(L["Search quests"]) end
  method(box, "SetAutoFocus", false)
  -- Hooked, not replaced: the template's own handler hides the placeholder
  -- and shows the clear button.
  local function onText(self, userInput)
    local text = self:GetText() or ""
    local inSearch = UI.current().kind == "search"
    if text == "" then
      -- also the clear (x) button, which does not report user input
      if inSearch then UI.back() end
    elseif userInput then
      UI.show({ kind = "search", query = text }, inSearch)
    end
  end
  if type(box.HookScript) == "function" then
    box:HookScript("OnTextChanged", onText)
  else
    box:SetScript("OnTextChanged", onText)
  end
  -- Build the name index before the first keystroke when possible.
  method(box, "HookScript", "OnEditFocusGained", function()
    local db = ns.Advisor and ns.Advisor.db
    if db then index(db) end
  end)
  box:SetScript("OnEnterPressed", function(self)
    local first = lastResults[1]
    if first and UI.current().kind == "search" then UI.select(first.questID) end
    self:ClearFocus()
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  Style.tooltip(box, L["Search quests"], L["Type part of a quest's name to find it. Enter opens the first result."])
  function Search.clearBox()
    if (box:GetText() or "") ~= "" then box:SetText("") end
  end
end)
