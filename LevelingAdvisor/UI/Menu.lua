local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Menu = ns.UI.Menu or {}
local Menu = ns.UI.Menu
local call, method = ns.Util.call, ns.Util.method
local say = ns.Util.say
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- The quest right-click menu, Link to Chat and Ignore; the two guide modes' items; and (0.9.1) the
-- Leveling Advisor section's step menu, with the abandon confirm and the destroy prompts.
local function quest(db, questID)
  return db and method(db, "quest", questID)
end

-- The quest's title in the client's language, else the data's.
local function questName(questID)
  local A = ns.Advisor
  local q = A and quest(A.db, questID)
  return q and q.name and ns.Util.name("quest", questID, q.name) or Locale.format("quest %s", tostring(questID))
end

-- The quest menu's entries: label, action and tip (what a click does, its tooltip).
function Menu.entries(questID)
  local ignored = ns.chardb and ns.chardb.ignored and ns.chardb.ignored[questID]
  return {
    { label = L["Show on Map"], action = "show", tip = Style.TIP_MAP },
    { label = L["Link to Chat"], action = "link", tip = L["Puts a link to this quest in the chat box."] },
    ignored and { label = L["Stop Ignoring This Quest"], action = "unignore",
      tip = L["The advisor recommends this quest again."] }
      or { label = L["Ignore This Quest"], action = "ignore", tip = L["The advisor stops recommending this quest."] },
    { label = L["Cancel"], action = "cancel", tip = L["Closes this menu."] },
  }
end

function Menu.questLink(db, questID)
  local ok, link = pcall(function() return GetQuestLink and GetQuestLink(questID) end)
  if ok and type(link) == "string" and link ~= "" then return link end
  local q = quest(db, questID)
  if not q then return nil end
  return string.format("|cffffff00|Hquest:%d:%s|h[%s]|h|r", questID, tostring(q.level or 0),
    tostring(q.name and ns.Util.name("quest", questID, q.name)))
end

-- Tries each way to put the link in chat until one works and records the
-- attempts in Menu.lastLink (/advisor debug). On this client ChatEdit_InsertLink
-- returned false without inserting (checked in game), so it comes last of
-- the insert methods and a false return counts as a failure.
function Menu.linkQuest(questID)
  local A = ns.Advisor
  local link = Menu.questLink(A and A.db, questID)
  Menu.lastLink = {}
  if not link then return false end
  local function record(name, result)
    Menu.lastLink[#Menu.lastLink + 1] = { name, result }
  end
  -- A step that returns true on success.
  local function insert(name, fn)
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, link)
    record(name, ok and r or false)
    return ok and r == true
  end
  -- A step that counts as success when it runs without error.
  local function ran(name, fn)
    local ok = pcall(fn)
    record(name, ok and "ran" or false)
    return ok
  end

  if insert("ChatFrameUtil.InsertLink", type(ChatFrameUtil) == "table" and ChatFrameUtil.InsertLink) then return true end

  if type(ChatEdit_GetActiveWindow) == "function" then
    local ok, box = pcall(ChatEdit_GetActiveWindow)
    if ok and type(box) == "table" and type(box.Insert) == "function" then
      if ran("ChatEdit_GetActiveWindow", function() box:Insert(link) end) then return true end
    else
      record("ChatEdit_GetActiveWindow", false)
    end
  end
  if type(ChatEdit_ActivateChat) == "function" and type(ChatEdit_ChooseBoxForSend) == "function" then
    if ran("ChatEdit_ActivateChat", function()
      local box = ChatEdit_ChooseBoxForSend()
      ChatEdit_ActivateChat(box)
      box:Insert(link)
    end) then return true end
  end
  if insert("ChatEdit_InsertLink", ChatEdit_InsertLink) then return true end

  if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.OpenChat) == "function" then
    if ran("ChatFrameUtil.OpenChat", function() ChatFrameUtil.OpenChat(link) end) then return true end
  elseif type(ChatFrame_OpenChat) == "function" then
    if ran("ChatFrame_OpenChat", function() ChatFrame_OpenChat(link) end) then return true end
  end
  say(Locale.format("Quest link: %s", link))
  return false
end

function Menu.ignore(questID)
  ns.Slash.setIgnored(questID, true)
  say(Locale.format("Ignoring %s. Type %s to undo.", questName(questID), "/advisor unignore " .. questID))
end

function Menu.unignore(questID)
  ns.Slash.setIgnored(questID, false)
  say(Locale.format("No longer ignoring %s.", questName(questID)))
end

local ACTIONS = {
  show = function(id) ns.UI.Nav.showQuest(id) end,
  link = function(id) Menu.linkQuest(id) end,
  ignore = function(id) Menu.ignore(id) end,
  unignore = function(id) Menu.unignore(id) end,
  cancel = function() end,
}

function Menu.open(owner, questID)
  local entries = Menu.entries(questID)
  Style.contextMenu(owner, questName(questID), function(root)
    for _, e in ipairs(entries) do
      if e.action == "cancel" then method(root, "CreateDivider") end
      Style.menuButton(root, e.label, function() ACTIONS[e.action](questID) end, e.tip)
    end
  end)
end

-- The shared click handling of quest rows, route lines and the detail title.
-- Returns true when the click was a menu or link click (the caller stops).
function Menu.handleClick(owner, questID, button)
  if not questID then return false end
  if button == "RightButton" then
    Menu.open(owner, questID)
    return true
  end
  if (button == nil or button == "LeftButton") and type(IsModifiedClick) == "function"
    and select(2, pcall(IsModifiedClick, "CHATLINK")) == true then
    Menu.linkQuest(questID)
    return true
  end
  return false
end

-- The two modes' clicks, shared by the menus' items and the book's buttons (UI/MainView.lua).
-- The modules are looked up when clicked (Journey is a 0.7.0 file: missing after an update
-- followed by a /reload only), and nothing is returned: a menu reads a callback's return as its
-- response. The turn-in entry starts a Turn-in journey, or with the guide paused in the middle of
-- one ("Continue turn-in route") resumes the guide on it; with nothing to turn in either goes
-- back to the leveling guide (Journey.click). Greyed out while one runs (Journey.entry), it does
-- nothing: the client sends a disabled button no click, and a click that comes anyway starts no
-- second route.
function Menu.turnIn()
  local J = ns.UI.Journey
  if type(J) == "table" then J.click() end
end

function Menu.resumeLeveling()
  local G = ns.UI.Guide
  if type(G) == "table" then G.resumeLeveling() end
end

-- The two guide modes (0.8.0), as the book shows them, each with its tooltip: the turn-in entry
-- whenever the journey module is there (Journey.entry gives its label, state and tooltip; greyed
-- out with "You have no quests to turn in." when there is nothing to hand in), and "Resume
-- leveling guide" while a journey runs or the guide is paused or off (Guide.resumable). The
-- minimap button's menu and the Leveling Advisor section's menu share them. Every item goes
-- through Style.menuButton.
function Menu.addModes(root)
  local G, J = ns.UI.Guide, ns.UI.Journey
  if type(J) == "table" then
    local label, enabled, title, text = J.entry()
    local item = Style.menuButton(root, label, Menu.turnIn, text, title)
    if not enabled then method(item, "SetEnabled", false) end
  end
  if type(G) == "table" and G.resumable() then
    local label, text = G.resumeTip()
    Style.menuButton(root, label, Menu.resumeLeveling, text)
  end
end

local function openSettings() ns.Settings.open() end

-- The minimap button's right-click menu: the guide switch ("Guide: On", "Guide: Paused" or
-- "Guide: Off"; on or paused, it turns the guide off), the two modes (Menu.addModes) and
-- Settings, each with its tooltip. Fail-soft: no MenuUtil means no menu; no guide module means
-- no switch.
function Menu.openGuide(owner)
  local Guide = ns.UI.Guide
  Style.contextMenu(owner, Style.TITLE, function(root)
    if Guide then
      local on = Guide.enabled()
      local label, text = Guide.toggleTip()
      Style.menuButton(root, label, function() Guide.setEnabled(not on) end, text)
    end
    Menu.addModes(root)
    Style.menuButton(root, L["Settings"], openSettings, Style.TIP_SETTINGS)
  end)
end

---------------------------------------------------------------------------
-- Our own small dialogs (0.9.1): the abandon confirm and the destroy prompt. Never StaticPopup:
-- its shared tables taint (docs/superpowers/notes/research-091-abandon-delete.md). The book's
-- look, as the quest giver ribbon has it: a leather edge round a parchment page, the logo and
-- "Leveling Advisor", the question in ink and two red buttons, each with its tooltip. Made on
-- first use, on UIParent at FULLSCREEN_DIALOG, one under the other; ESC closes one
-- (UISpecialFrames), which is a no, as [Cancel] and [Keep] are.
---------------------------------------------------------------------------
local DIALOG_W, PAD, LOGO, BUTTON_W, BUTTON_H, GAP = 300, 10, 20, 120, 22, 12
local DIALOGS = {
  abandon = { name = "LevelingAdvisorAbandonFrame", y = -150,
    yes = L["Abandon"], yesTip = L["Abandons this quest. The advisor stops recommending it."],
    no = L["Cancel@@keeps the quest"], noTip = L["Keeps the quest."] },
  destroy = { name = "LevelingAdvisorDestroyFrame", y = -270,
    yes = L["Destroy"], yesTip = L["Destroys every stack of this item in your bags."],
    no = L["Keep"], noTip = L["Keeps the item in your bags."] },
}
local dialogs = {} -- kind -> its frame, once made

-- The answer: the dialog hides and its question's callback runs once, fn(yes). A hide with no
-- question pending (answered already, or put away for a fight) does nothing more.
local function answer(f, yes)
  local fn = f.laAnswer
  f.laAnswer = nil
  f:Hide()
  if fn then fn(yes) end
end

local function onHide(f) answer(f, false) end

local function newButton(f, label, tip, yes)
  local b = Style.button(f, label, BUTTON_W)
  b:SetScript("OnClick", function() answer(f, yes) end)
  Style.tooltip(b, label, tip)
  return b
end

local function newDialog(kind)
  local d = DIALOGS[kind]
  local f = CreateFrame("Frame", d.name, UIParent)
  f:Hide()
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:SetWidth(DIALOG_W)
  f:SetPoint("TOP", UIParent, "TOP", 0, d.y)
  local edge = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  edge:SetAllPoints(f)
  edge:SetColorTexture(Style.LEATHER[1], Style.LEATHER[2], Style.LEATHER[3], 1)
  local page = Style.texture(f, "BACKGROUND", Style.PARCHMENT_ATLAS, Style.PARCHMENT_FILE)
  page:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
  page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  local logo = f:CreateTexture(nil, "ARTWORK")
  logo:SetSize(LOGO, LOGO)
  logo:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PAD)
  local Q = ns.UI.QuestLogTab -- loads after this file
  if type(Q) == "table" and Q.ICON then logo:SetTexture(Q.ICON) end
  local head = Style.text(f, "GameFontNormalSmall", Style.INK_SOFT)
  head:SetPoint("LEFT", logo, "RIGHT", 6, 0)
  head:SetText(Style.TITLE)
  f.text = Style.text(f, "QuestFont", Style.INK, "CENTER")
  f.text:SetPoint("TOP", f, "TOP", 0, -(PAD + LOGO + GAP / 2))
  f.text:SetWidth(DIALOG_W - 2 * PAD)
  f.text:SetWordWrap(true)
  f.yes = newButton(f, d.yes, d.yesTip, true)
  f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, PAD)
  f.no = newButton(f, d.no, d.noTip, false)
  f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, PAD)
  f:SetScript("OnHide", onHide)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, d.name) end
  return f
end

-- Asks `text` in the dialog of `kind` ("abandon", "destroy"); fn(yes) gets the answer. A question
-- the dialog shows already is replaced, unanswered. Nothing without the frame.
local function ask(kind, text, fn)
  local f = dialogs[kind]
  if not f then
    f = ns.Util.safe(newDialog, kind)
    if not f then return end
    dialogs[kind] = f
  end
  f.laAnswer = nil
  f.text:SetText(text)
  local h = math.ceil(tonumber(f.text:GetStringHeight()) or 0)
  f:SetHeight(PAD + LOGO + GAP / 2 + h + GAP + BUTTON_H + PAD)
  f.laAnswer = fn
  f:Show()
  f:Raise()
end

---------------------------------------------------------------------------
-- Abandon (0.9.1): our confirm, the client's own abandon calls (Adapter.abandonQuest), the quest
-- ignored once it has left the log, then a prompt for each of its items still in the bags.
---------------------------------------------------------------------------
local ABANDON_WAIT_S = 5 -- not out of the log by then: chat says to abandon it by hand
local ABANDON_KEEP_S = 60 -- a late removal until then still counts (the server may be slow)
local TURN_IN_WAIT_S = 1 -- a removal counts as the abandon unless a turn-in shows by then
local BAG_WAIT_S = 1 -- without a bag update by then, the bags are read all the same
-- The abandons waiting for their quest to leave the log, by quest ID: { questID, name, items, removed,
-- left (its quest has left the log: took decides) }
local pending = {}
local bagsWait = {} -- the abandons (pending's tables) whose items wait for the next bag update
-- The destroy prompts to come, the first one on show: { itemID, quests = { [questID] = true } (every
-- abandoned quest that lists the item), quest = the first one's name }
local queue = {}
local soon = false -- a showNext is on its way
local waiting = false -- the next prompt waits: the cursor holds something, or the log cannot be read
local after = ns.Util.after

local inLog = ns.Adapter.inLog -- true, false, or nil when the client cannot tell

-- A fresh result now, with the book closed too (as the guide asks for one: the scheduler's
-- "open"): the plan drops what was just ignored, and the guide moves on.
local function askResult()
  local S = ns.Advisor and ns.Advisor.scheduler
  if S then pcall(S.request, S, "open") end
end

-- The client's name of an item when it gives one readably (C_Item.GetItemNameByID, else
-- GetItemInfo: an item in the bags is always known to the client), else "item 7628".
local function itemName(itemID)
  local I = type(C_Item) == "table" and C_Item or nil
  local nonEmpty, readable = ns.Util.nonEmpty, ns.Util.readable
  local name = nonEmpty(readable(call(I and I.GetItemNameByID, itemID)))
    or nonEmpty(readable((call(I and I.GetItemInfo or GetItemInfo, itemID))))
  return name or Locale.format("item %d", itemID)
end

-- The stacks of item itemID in the bags (Adapter.questItemsInBags) and how many items they hold.
local function stacksOf(itemID)
  local stacks, n = ns.Adapter.questItemsInBags({ itemID }), 0
  for _, s in ipairs(stacks) do n = n + s.count end
  return stacks, n
end

-- The cursor holds something (or the client will not say what): a prompt waits.
local function cursorBusy()
  local v = call(GetCursorInfo)
  return v ~= nil or ns.Util.isSecret(v)
end

-- Whether a quest of the log now lists item itemID in the data (DB:questItems: provided or
-- required): true or false; nil when the log cannot be read. A quest the data does not know lists
-- none.
local function needed(itemID)
  local ids = ns.Adapter.logQuestIDs()
  if not ids then return nil end
  local db = ns.Advisor and ns.Advisor.db
  for _, id in ipairs(ids) do
    for _, item in ipairs(method(db, "questItems", id) or {}) do
      if item == itemID then return true end
    end
  end
  return false
end

-- Whether prompt p's item may be offered and destroyed now: true when every abandoned quest that
-- lists it is out of the log and no quest of the log lists it; false when one is back in the log or
-- a quest of the log lists it (an active quest's items are never offered nor destroyed); nil when
-- the client cannot tell (then neither, until it can).
local function allOut(p)
  local out = true
  for id in pairs(p.quests) do
    local there = inLog(id)
    if there == true then return false end
    if there == nil then out = nil end
  end
  local need = needed(p.itemID)
  if need == true then return false end
  if need == nil then return nil end
  return out
end

-- [Destroy] on prompt p: every stack of its item, each picked up and deleted from this click
-- (Adapter.destroyAt); one that does not go says to destroy it by hand. Nothing unless each of its
-- quests is out of the log now (allOut).
local function destroy(p)
  if allOut(p) ~= true then return end
  local failed = false
  for _, s in ipairs((stacksOf(p.itemID))) do
    if not ns.Adapter.destroyAt(s.bag, s.slot, p.itemID) then failed = true end
  end
  if failed then say(Locale.format("Destroy %s yourself.", itemName(p.itemID))) end
end

local showSoon -- defined below

-- The first prompt of the queue whose item is still in the bags (the count read now), unless one
-- shows already; a prompt whose item is gone, one of whose quests is back in the log, or whose
-- item a quest of the log lists, is dropped (allOut). Out of combat only, and it waits (waiting:
-- CURSOR_CHANGED or a bag update tries again) while the cursor holds something or the log cannot
-- be read.
local function showNext()
  local f = dialogs.destroy
  if f and f:IsShown() then return end
  if ns.Util.inCombat() then
    showSoon()
    return
  end
  waiting = false
  while queue[1] do
    local p = queue[1]
    local out = allOut(p)
    if out == nil then
      waiting = true
      return
    end
    if out == false then
      table.remove(queue, 1)
    else
      local _, n = stacksOf(p.itemID)
      if n > 0 then
        if cursorBusy() then
          waiting = true
          return
        end
        ask("destroy", Locale.format("Destroy %s ×%d? %s gave it, and you abandoned the quest.",
          itemName(p.itemID), n, p.quest), function(yes)
          if queue[1] == p then table.remove(queue, 1) end
          if yes then destroy(p) end
          showSoon()
        end)
        return
      end
      table.remove(queue, 1)
    end
  end
end

-- showNext on a coming frame, out of combat: a job of the advisor's scheduler, which waits for the
-- end of a fight (Scheduler:onCombatEnd). Without the scheduler, at once.
function showSoon()
  if soon or #queue == 0 then return end
  local S = ns.Advisor and ns.Advisor.scheduler
  soon = true
  local job = function()
    soon = false
    showNext()
    return true
  end
  if not (S and pcall(S.addJob, S, job)) then
    soon = false
    if not ns.Util.inCombat() then showNext() end
  end
end

-- The bags after the abandons waiting for them: each of their items still there, but for those
-- the game said it removes itself, joins the prompts; an item queued already gains the quest.
local function collect()
  if #bagsWait == 0 then return end
  local abandons = bagsWait
  bagsWait = {}
  local queued = {}
  for _, p in ipairs(queue) do queued[p.itemID] = p end
  for _, w in ipairs(abandons) do
    local wanted = {}
    for _, id in ipairs(w.items) do
      if not w.removed[id] then wanted[#wanted + 1] = id end
    end
    local there = {}
    for _, s in ipairs(ns.Adapter.questItemsInBags(wanted)) do there[s.itemID] = true end
    for _, id in ipairs(wanted) do
      if queued[id] then
        queued[id].quests[w.questID] = true
      elseif there[id] then
        queued[id] = { itemID = id, quests = { [w.questID] = true }, quest = w.name }
        queue[#queue + 1] = queued[id]
      end
    end
  end
  showSoon()
end

-- Whether the client flags quest questID completed (read readably): it was handed in.
local function handedIn(questID)
  local Q = C_QuestLog
  return type(Q) == "table" and ns.Util.readable(call(Q.IsQuestFlaggedCompleted, questID)) == true
end

-- The quest of abandon w has left the log: unless it was handed in (flagged completed, or a
-- QUEST_TURNED_IN dropped w meanwhile), the abandon took: the quest is ignored (the chat line says
-- how to undo it), a result is asked for, and its items wait for the bags (the next
-- BAG_UPDATE_DELAYED, else BAG_WAIT_S).
local function took(w)
  if pending[w.questID] ~= w then return end
  pending[w.questID] = nil
  if handedIn(w.questID) then return end
  Menu.ignore(w.questID)
  askResult()
  if #w.items == 0 then return end
  bagsWait[#bagsWait + 1] = w
  after(BAG_WAIT_S, collect)
end

-- The abandons waiting whose quest has left the log: each is decided TURN_IN_WAIT_S later (took), as
-- a turn-in's QUEST_TURNED_IN may come after its QUEST_REMOVED. removedID (QUEST_REMOVED's quest
-- ID): the client said that quest left; it counts unless the log still shows it.
local function settle(removedID)
  for id, w in pairs(pending) do
    local there = inLog(id)
    if not w.left and (there == false or (there == nil and id == removedID)) then
      w.left = true
      if not after(TURN_IN_WAIT_S, function() took(w) end) then took(w) end
    end
  end
end

-- [Abandon]: a quest no longer in the log does nothing. Else its leftover items are noted first
-- (DB:leftoverItems: what it provides, and its required items of the quest class), then it is
-- abandoned (Adapter.abandonQuest, which also tells which items the game removes itself) and
-- waits until it leaves the log (settle). A client that refuses says to abandon it by hand, and so
-- does a quest still in the log ABANDON_WAIT_S later; a removal until ABANDON_KEEP_S still counts.
local function abandon(questID)
  if inLog(questID) ~= true then return end
  local A = ns.Advisor
  local items = method(A and A.db, "leftoverItems", questID, ns.Adapter.itemClass)
  if type(items) ~= "table" then items = {} end
  local name = questName(questID)
  local ok, gone = ns.Adapter.abandonQuest(questID)
  if not ok then
    say(L["Abandon it from the quest log."])
    return
  end
  local removed = {}
  for _, id in ipairs(type(gone) == "table" and gone or {}) do
    local n = ns.Util.readableNumber(id)
    if n then removed[n] = true end
  end
  local w = { questID = questID, name = name, items = items, removed = removed }
  pending[questID] = w
  after(ABANDON_WAIT_S, function()
    if pending[questID] == w and inLog(questID) ~= false then say(L["Abandon it from the quest log."]) end
    settle()
  end)
  after(ABANDON_KEEP_S, function()
    if pending[questID] == w and not w.left then pending[questID] = nil end -- left: took decides
  end)
  settle()
end

-- "Abandon <quest>": our confirm, "Abandon <quest>?" with [Abandon] and [Cancel].
function Menu.confirmAbandon(questID)
  ask("abandon", Locale.format("Abandon %s?", questName(questID)), function(yes)
    if yes then abandon(questID) end
  end)
end

-- "Skip this step": every quest of the step is ignored (Menu.ignore, with its chat line), and a
-- result is asked for at once: the plan drops the step (a re-plan keeps the step it is on unless
-- that is the one skipped) and the guide moves on.
function Menu.skip(quests)
  for _, id in ipairs(quests) do Menu.ignore(id) end
  askResult()
end

-- "Skip this turn-in": the stop that hands in these quests leaves the running route (Journey.skip,
-- by its quests: a route planned again since keeps them in a new stop).
local function skipTurnIn(quests)
  local J = ns.UI.Journey
  if type(J) == "table" and type(J.skip) == "function" then J.skip(quests) end
end

-- The step menu of the Leveling Advisor section (Ctrl+Right-click on a step, UI/Section.lua) on
-- owner, titled `title`, for `step`:
--   * { kind = "step", quests } (a leveling step): "Skip this step" (Menu.skip);
--   * { kind = "turnin", quests } (a stop of the Turn-in route): "Skip this turn-in" (that stop
--     leaves the running route: Journey.skip; its quests are not ignored);
--   * then "Abandon <quest>" for each of its quests in the log (Menu.confirmAbandon), and "Cancel";
--   * { kind = "travel" } (a ride): only "Cancel".
-- In combat there is no menu, and chat says so. Every item has its tooltip; a click returns
-- nothing (a menu reads a callback's return as its response).
function Menu.openStep(owner, step, title)
  if ns.Util.inCombat() then
    say(L["Not in combat."])
    return
  end
  if type(step) ~= "table" then return end
  local item = Style.menuButton
  local quests = type(step.quests) == "table" and step.quests or {}
  Style.contextMenu(owner, type(title) == "string" and title ~= "" and title or Style.TITLE, function(root)
    if step.kind == "step" then
      item(root, L["Skip this step"], function() Menu.skip(quests) end,
        L["The advisor stops recommending this step's quests, and the guide moves on."])
    elseif step.kind == "turnin" then
      item(root, L["Skip this turn-in"], function() skipTurnIn(quests) end,
        L["Leaves this stop out of the turn-in route. Its quests stay in your log to turn in later."])
    end
    if step.kind ~= "travel" then
      for _, id in ipairs(quests) do
        if inLog(id) == true then
          item(root, Locale.format("Abandon %s", questName(id)), function() Menu.confirmAbandon(id) end,
            L["Asks before abandoning this quest. Once it is gone, the advisor stops recommending it."])
        end
      end
    end
    method(root, "CreateDivider")
    item(root, L["Cancel"], ACTIONS.cancel, L["Closes this menu."])
  end)
end

-- An abandon waiting leaves the log (QUEST_REMOVED, a log update), the bags settle after it, the
-- cursor is put down, and a fight puts the destroy prompt away until it is over. Each returns at
-- once with nothing to do.
ns.Events.on("QUEST_REMOVED", function(questID)
  if next(pending) then settle(ns.Util.readableNumber(questID)) end
end)
ns.Events.on("QUEST_LOG_UPDATE", function()
  if next(pending) then settle() end
end)
-- a quest handed in is no abandon
ns.Events.on("QUEST_TURNED_IN", function(questID)
  local id = next(pending) and ns.Util.readableNumber(questID)
  if id then pending[id] = nil end
end)
ns.Events.on("BAG_UPDATE_DELAYED", function()
  collect()
  if waiting then showSoon() end
end)
ns.Events.on("CURSOR_CHANGED", function()
  if waiting then showSoon() end
end)
ns.Events.on("PLAYER_REGEN_DISABLED", function()
  local f = dialogs.destroy
  if f and f:IsShown() then
    f.laAnswer = nil -- not answered: it comes back after the fight
    f:Hide()
    showSoon()
  end
end)
