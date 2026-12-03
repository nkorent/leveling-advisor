local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Abandon = ns.UI.Abandon or {}
local Abandon = ns.UI.Abandon
local Menu = ns.UI.Menu
local call, method = ns.Util.call, ns.Util.method
local say = ns.Util.say
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- The step menu's actions with a state of their own (split from UI/Menu.lua, which keeps the menus):
-- "Skip this step", the abandon confirm, the destroy prompts of the abandoned quests' items. Menu
-- reaches it when a menu opens (it loads after Menu, and an update applied with a /reload only
-- has no such file: then the step menu has no skip or abandon entries). All of it is click-driven,
-- on our own frames; the client's own abandon calls are Adapter's.
local questName = Menu.questName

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

-- Whether a quest the player is on now lists item itemID in the data (DB:questsListing: provided
-- or required): true or false; nil when the client cannot tell for one of them. Each quest is
-- asked of the client (inLog), so one under a collapsed log header counts; a quest the data does
-- not know lists none.
local function needed(itemID)
  local db = ns.Advisor and ns.Advisor.db
  local unknown = false
  for _, id in ipairs(method(db, "questsListing", itemID) or {}) do
    local there = inLog(id)
    if there == true then return true end
    if there == nil then unknown = true end
  end
  if unknown then return nil end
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

-- Offers prompt p: "shown" (its dialog is up), "wait" (the cursor holds something), or nil (none of
-- its item is left in the bags).
local function offer(p)
  local _, n = stacksOf(p.itemID)
  if n == 0 then return nil end
  if cursorBusy() then return "wait" end
  ask("destroy", Locale.format("Destroy %s ×%d? %s gave it, and you abandoned the quest.",
    itemName(p.itemID), n, p.quest), function(yes)
    if queue[1] == p then table.remove(queue, 1) end
    if yes then destroy(p) end
    showSoon()
  end)
  return "shown"
end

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
    local shown = out and offer(p)
    if shown == "wait" then
      waiting = true
      return
    end
    if shown == "shown" then return end
    table.remove(queue, 1)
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
function Abandon.confirm(questID)
  ask("abandon", Locale.format("Abandon %s?", questName(questID)), function(yes)
    if yes then abandon(questID) end
  end)
end

-- "Skip this step": every quest of the step is ignored (Menu.ignore, with its chat line), and a
-- result is asked for at once: the plan drops the step (a re-plan keeps the step it is on unless
-- that is the one skipped) and the guide moves on.
function Abandon.skip(quests)
  for _, id in ipairs(quests) do Menu.ignore(id) end
  askResult()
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
