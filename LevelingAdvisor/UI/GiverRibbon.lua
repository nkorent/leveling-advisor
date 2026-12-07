local _, ns = ...; ns.UI = ns.UI or {}
local QuestLogTab = ns.UI.QuestLogTab -- UI/QuestLogTab.lua: the logo (ICON)
local L, Locale = ns.L, ns.Locale

-- Quest giver ribbon (ns.UI.GiverRibbon): "Recommended — take it" under
-- the quest giver's quest page (QuestFrame) when the quest is in the last
-- recommendation: a pickup in a step of the book's "Your route", an eligible section
-- row (not soon, not a turn-in), a pickup of the current zone's frozen route plan, or
-- a pickup for the recommended dungeon. Reads the last
-- result only and never computes in the event: with no usable result it asks
-- the scheduler for one and shows the ribbon when it arrives. Says nothing for
-- other quests. Setting: "giverRibbon". Fail-soft without QuestFrame or
-- GetQuestID. A file of its own since 0.6.1 (it was part of UI/QuestLogTab.lua): until
-- the client restarts after the update, the client does not load it, and there is no ribbon.
ns.UI.GiverRibbon = ns.UI.GiverRibbon or {}
local Ribbon = ns.UI.GiverRibbon
Ribbon.W, Ribbon.H = 260, 36
Ribbon.TITLE = L["Recommended — take it"]
Ribbon.GREEN = { 0.25, 0.75, 0.25 }
local ribbonFrame
local waitingFor -- questID whose dialog waits for a result

local function ribbonOn()
  return not (ns.Settings and ns.Settings.get and ns.Settings.get("giverRibbon") == false)
end

local function questFrame()
  local f = _G.QuestFrame
  if type(f) == "table" then return f end
end

local function shownQuestID()
  local id = ns.Util.call(_G.GetQuestID)
  if type(id) == "number" and id > 0 then return id end
end

local function withXP(text, xp)
  if type(xp) == "number" and xp > 0 then
    return text .. ns.UI.Style.SEP .. Locale.format("~%s XP", ns.UI.Style.number(xp))
  end
  return text
end

local function estimate(db, questID, state)
  local q = ns.Util.method(db, "quest", questID)
  if type(q) ~= "table" or not (ns.XP and ns.XP.estimate) then return nil end
  local ok, xp = pcall(ns.XP.estimate, q, state.level, state.recordedXP)
  return ok and xp or nil
end

-- The last result, or nil when it is missing or stale for questID: the quest is
-- in its log or done there, or the player's level is not its level.
local function usableLast(questID)
  local A = ns.Advisor
  local last = A and A.last
  local state = last and last.state
  if not (last and last.rec and type(state) == "table") then return nil end
  if type(state.log) == "table" and state.log[questID] then return nil end
  if type(state.completed) == "table" and state.completed[questID] then return nil end
  local level = ns.Util.call(_G.UnitLevel, "player")
  if type(level) == "number" and level ~= state.level then return nil end
  return last
end

-- A row the player can pick up now: the engine's "eligible" status, which a
-- section row carries as state "available" without `soon` (turn-ins are
-- "complete"). A Later row (too high for now) is never one.
local function eligibleRow(row)
  return row.state == "available" and not row.soon and not row.later
end

-- The Later section lists quests too high for now: not recommendations.
local LATER_SECTION = "later"

-- The plan number of the step "Your route" shows (the book's main page) that
-- picks questID up: the plan the route goes on with (Advisor.routePlan, a read: nothing is planned
-- here), the steps the book shows of it (Model.shownSteps); nil when none does. The number is the
-- step's disc in the book.
local function routeStep(last, questID)
  local A, Model = ns.Advisor, ns.UI.Model
  if type(A.routePlan) ~= "function" then return nil end
  local plan = A.routePlan()
  if not plan then return nil end
  local steps = Model.shownSteps(Model.route(plan, last.state, A.db))
  for _, step in ipairs(steps) do
    for _, a in ipairs(step.actions or {}) do
      if a[1] == questID and a[2] == "pickup" then return step.index end
    end
  end
  return nil
end

-- The ribbon's second line for questID in `last`, or nil when not recommended:
-- a pickup in a step of "Your route" (as the book shows it, before the sections, which leave
-- those quests out there), an eligible row of a recommended section, a pickup of the zone's
-- frozen route, or a pickup for the recommended dungeon.
function Ribbon.reason(last, questID)
  local rec, state = last.rec, last.state
  local step = ns.Util.safe(routeStep, last, questID)
  if step then
    return withXP(Locale.format("Your route · step %d", step), estimate(ns.Advisor.db, questID, state))
  end
  for _, section in ipairs(rec.sections or {}) do
    if section.key ~= LATER_SECTION then
      for _, row in ipairs(section.rows or {}) do
        if row.questID == questID and eligibleRow(row) then return withXP(tostring(section.title), row.xp) end
      end
    end
  end
  local A, db = ns.Advisor, ns.Advisor.db
  local plan = type(A.cachedPlan) == "function" and A.cachedPlan(state.mapID) or nil
  for i, step in ipairs(plan and plan.steps or {}) do
    for _, a in ipairs(step.actions or {}) do
      if a[1] == questID and a[2] == "pickup" then
        return withXP(Locale.format("Zone route step %d", i), estimate(db, questID, state))
      end
    end
  end
  local d = rec.dungeon
  for _, p in ipairs(type(d) == "table" and d.pickups or {}) do
    if p.questID == questID then
      return withXP(Locale.format("%s: pick up before you go", tostring(d.name)), estimate(db, questID, state))
    end
  end
  return nil
end

local function buildRibbon(host)
  local f = CreateFrame("Frame", "LevelingAdvisorGiverRibbon", host)
  f:SetSize(Ribbon.W, Ribbon.H)
  f:SetPoint("TOP", host, "BOTTOM", 0, -2)
  local Style = ns.UI.Style
  local border = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  border:SetAllPoints(f)
  border:SetColorTexture(Style.LEATHER[1], Style.LEATHER[2], Style.LEATHER[3], 1)
  local page = Style.texture(f, "BACKGROUND", Style.PARCHMENT_ATLAS, Style.PARCHMENT_FILE)
  page:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
  page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  local logo = f:CreateTexture(nil, "ARTWORK")
  logo:SetSize(20, 20)
  logo:SetPoint("LEFT", f, "LEFT", 8, 0)
  logo:SetTexture(QuestLogTab.ICON)
  local title = Style.text(f, "GameFontNormal")
  Style.setTextColor(title, Ribbon.GREEN[1], Ribbon.GREEN[2], Ribbon.GREEN[3])
  title:SetPoint("TOPLEFT", f, "TOPLEFT", 34, -4)
  title:SetText(Ribbon.TITLE)
  local reason = Style.text(f, "GameFontNormalSmall", Style.INK_SOFT)
  reason:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
  reason:SetWidth(Ribbon.W - 34 - 8)
  reason:SetWordWrap(false)
  f.laLogo, f.laTitle, f.laReason = logo, title, reason
  f:Hide()
  host:HookScript("OnHide", function() Ribbon.hide() end)
  return f
end

-- The ribbon frame on QuestFrame, built once; nil without QuestFrame.
local function ensureRibbon()
  if ribbonFrame then return ribbonFrame end
  local host = questFrame()
  if not host then return nil end
  local f = ns.Util.safe(buildRibbon, host)
  if not f then return nil end
  ribbonFrame = f
  return f
end

function Ribbon.hide()
  waitingFor = nil
  if ribbonFrame then ribbonFrame:Hide() end
end

-- The reward page (QUEST_COMPLETE, 1.6.0, the owner: which reward is an upgrade): with a choice of
-- rewards, the ribbon names the one that is an upgrade for the player with the most gain (UI/Upgrades.lua),
-- "Best reward for you" over its icon, name and slot; none an upgrade, or the setting off: no ribbon.
function Ribbon.reward()
  waitingFor = nil
  local U = ns.UI.Upgrades
  local n = ns.Util.readableNumber(ns.Util.call(GetNumQuestChoices)) or 0
  if not (ribbonOn() and questFrame() and type(U) == "table" and n > 1) then Ribbon.hide(); return end
  local links = {}
  for i = 1, n do
    local link = ns.Util.call(GetQuestItemLink, "choice", i)
    links[i] = type(link) == "string" and link or false
  end
  local i = U.best(links)
  local _, slot, info = U.check(i and links[i] or nil)
  if not (i and info) then Ribbon.hide(); return end
  local f = ensureRibbon()
  if not f then return end
  f.laTitle:SetText(L["Best reward for you"])
  local icon = info.icon and ("|T" .. tostring(info.icon) .. ":0|t") or nil
  f.laReason:SetText((icon and (icon .. " ") or "") .. tostring(info.name) .. ns.UI.Style.SEP .. tostring(slot))
  f:SetHeight(ns.UI.Style.fit(Ribbon.H))
  f:Show()
end

-- Shows the ribbon for the quest on the dialog's page, or hides it.
function Ribbon.update()
  waitingFor = nil
  local id = shownQuestID()
  if not (id and ribbonOn() and questFrame()) then Ribbon.hide(); return end
  local last = usableLast(id)
  if not last then
    Ribbon.hide()
    waitingFor = id
    local s = ns.Advisor and ns.Advisor.scheduler
    if s then pcall(s.request, s, "open") end -- a compute later, never here
    return
  end
  local text = Ribbon.reason(last, id)
  if not text then Ribbon.hide(); return end
  local f = ensureRibbon()
  if not f then return end
  f.laTitle:SetText(Ribbon.TITLE)
  f.laReason:SetText(text)
  -- the title and the reason line take more room at a larger text size
  f:SetHeight(ns.UI.Style.fit(Ribbon.H))
  f:Show()
end

-- A new result while a dialog waits: show the ribbon if that quest is still up.
local function onResult()
  local id = waitingFor
  if not id then return end
  local host = questFrame()
  if not (host and ns.Util.method(host, "IsShown") and shownQuestID() == id) then
    waitingFor = nil
    return
  end
  if usableLast(id) then Ribbon.update() else waitingFor = nil end
end

ns.Events.on("QUEST_DETAIL", Ribbon.update)
for _, e in ipairs({ "QUEST_FINISHED", "QUEST_PROGRESS", "QUEST_GREETING" }) do
  ns.Events.on(e, Ribbon.hide)
end
ns.Events.on("QUEST_COMPLETE", function() ns.Util.safe(Ribbon.reward) end)
if ns.Advisor and type(ns.Advisor.onUpdate) == "function" then ns.Advisor.onUpdate(onResult) end

ns.Init.onReady(function()
  ns.Settings.onChange(function(key)
    if key == "giverRibbon" and not ribbonOn() then Ribbon.hide() end
  end)
end)
