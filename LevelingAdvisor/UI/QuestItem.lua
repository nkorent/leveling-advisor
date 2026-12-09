local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.QuestItem = ns.UI.QuestItem or {}
local QuestItem = ns.UI.QuestItem
local call, method = ns.Util.call, ns.Util.method
local inCombat = ns.Util.inCombat
local readable, number = ns.Util.readable, ns.Util.readableNumber
local Style = ns.UI.Style

-- The quest item button (1.1.0): when the section's step (UI/Section.lua's block) has a quest in
-- the log with a quest item to use, the item sits left of the block, clickable, as Blizzard's
-- quest tracker shows one beside a quest (Blizzard_ObjectiveTrackerShared.lua, forever branch:
-- the log entry's special item, GetQuestLogSpecialItemInfo, shown unless the quest is complete or
-- with showItemWhenComplete). Its tooltip is the item's; it shows the item's count and cooldown.
-- 1.6.3 (the owner: the item to use left of the numbered quest): each "Next:" card with such a
-- quest gets one too, left of the card's number, at the card's top.
--   * Our own buttons: SecureActionButtonTemplate, type "item" (the item by ID), on UIParent, one
--     per slot: the block's LevelingAdvisorQuestItemButton, card "2."'s ...Button2 and so on.
--     Blizzard's tracker and its item buttons are never touched.
--   * The section stays a plain frame that lays itself out in combat: no button is its child,
--     and they are anchored on the block only out of combat. At PLAYER_REGEN_DISABLED (just before
--     the lockdown) they let go of the block and stay where they are, on UIParent.
--   * In combat a secure frame can't be made, shown, hidden, moved or given attributes: what the
--     section asks for (QuestItem.follow) waits for PLAYER_REGEN_ENABLED. A shown button keeps
--     working, and its count and cooldown follow the bags (no protected call).
--   * Each is made at its slot's first item, out of combat. Without the API, the template or an
--     item: no button.

local NAME = "LevelingAdvisorQuestItemButton"
local SECURE = "SecureActionButtonTemplate"
local SIZE = 26 -- Blizzard's quest item button
local GAP = 4 -- between a button and the block, and between two buttons
local SLOTS = 1 + ns.Settings.RANGES.sectionSteps.max -- the block, then each "Next:" card
local BORDER, BORDER_SIZE = "UI-QuestTrackerButton-QuestItem-Frame", 42 -- the tracker's item frame
local HIGHLIGHT = "Interface\\Buttons\\ButtonHilight-Square"

local buttons = {} -- slot -> its button, made at the slot's first item (build)
local unavailable = false -- the client refused the secure button
local wantBlock, wantTask, wantCards -- what the section asked for last (QuestItem.follow)

-- questID's index in the quest log, or nil.
local function logIndex(questID)
  local Q = C_QuestLog
  local i = number(type(Q) == "table" and call(Q.GetLogIndexForQuestID, questID) or nil)
  return i and i > 0 and i or nil
end

-- Log entry `index`'s special item: link, icon, charges, showItemWhenComplete (each nil when the
-- client gives none or a secret value).
local function itemInfo(index)
  local link, icon, charges, whenComplete = call(GetQuestLogSpecialItemInfo, index)
  return readable(link), readable(icon), number(charges), readable(whenComplete)
end

-- The button's item: "item:<id>" from the item's link, or nil.
local function itemOf(link)
  local id = type(link) == "string" and link:match("item:(%d+)")
  return id and "item:" .. id or nil
end

-- Whether quest id is complete as the guide counts it: the client's flag, unless the quest still
-- collects an item it shares with another (Adapter.shortNow).
local function isComplete(id)
  if call(C_QuestLog.IsComplete, id) ~= true then return false end
  local state = ns.Advisor and ns.Advisor.last and ns.Advisor.last.state
  return not ns.Adapter.shortNow(state, id)
end

-- The first quest of list (a task's actions, { questID, ... }, or quest IDs) in the log whose item
-- shows (as on Blizzard's tracker: an item, and the quest not complete or showing it when
-- complete): questID, link, icon, charges; nil without one.
local function pick(list)
  if type(list) ~= "table" or type(GetQuestLogSpecialItemInfo) ~= "function" then return nil end
  for _, e in ipairs(list) do
    local id = type(e) == "table" and e[1] or e
    local index = type(id) == "number" and logIndex(id)
    if index then
      local link, icon, charges, whenComplete = itemInfo(index)
      if icon ~= nil and itemOf(link) and (whenComplete or not isComplete(id)) then
        return id, link, icon, charges
      end
    end
  end
  return nil
end

-- The count, above 1 only (as Blizzard's item buttons show it).
local function showCount(b, charges)
  if charges and charges > 1 then
    b.Count:SetText(tostring(charges))
    b.Count:Show()
  else
    b.Count:Hide()
  end
end

-- The cooldown swipe of the item (GetQuestLogSpecialItemCooldown), cleared when none runs.
local function showCooldown(b, index)
  local cd = b.cooldown
  if not cd then return end
  local start, duration, enable = call(GetQuestLogSpecialItemCooldown, index)
  start, duration, enable = number(start), number(duration), readable(enable)
  if start and duration and start > 0 and duration > 0 and enable and enable ~= 0 then
    method(cd, "SetCooldown", start, duration)
  else
    method(cd, "Clear")
  end
end

-- The shown buttons' counts and cooldowns (in combat too: nothing protected).
local function refreshShown()
  for _, b in pairs(buttons) do
    local index = b:IsShown() and logIndex(b.laQuest)
    if index then
      local _, _, charges = itemInfo(index)
      showCount(b, charges)
      showCooldown(b, index)
    end
  end
end

-- The item's own tooltip: the client's for the log entry's item, else the item's link.
local function onEnter(b)
  local tip = GameTooltip
  method(tip, "SetOwner", b, Style.TIP_LEFT)
  local index = logIndex(b.laQuest)
  if index and ns.Util.hasMethod(tip, "SetQuestLogSpecialItem") then
    method(tip, "SetQuestLogSpecialItem", index)
  else
    method(tip, "SetHyperlink", b.laLink)
  end
  method(tip, "Show")
end

-- Slot's button, out of combat; nil when the client refuses it. Its item comes with each apply.
local function build(slot)
  local ok, b = pcall(CreateFrame, "Button", slot == 1 and NAME or NAME .. slot, UIParent, SECURE)
  if not (ok and type(b) == "table") then return nil end
  b:Hide()
  b:SetSize(SIZE, SIZE)
  b:RegisterForClicks("AnyUp")
  -- acts on the up click whatever ActionButtonUseKeyDown says (a /click sends one too)
  b:SetAttribute("useOnKeyDown", false)
  b:SetAttribute("type", "item")
  b.icon = b:CreateTexture(nil, "BORDER")
  b.icon:SetAllPoints(b)
  local border = b:CreateTexture(nil, "ARTWORK")
  border:SetSize(BORDER_SIZE, BORDER_SIZE)
  border:SetPoint("CENTER", b, "CENTER", 0, 0)
  border:SetShown(Style.setTexture(border, BORDER, nil))
  method(b, "SetHighlightTexture", HIGHLIGHT, "ADD")
  b.Count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
  b.Count:SetJustifyH("RIGHT")
  b.Count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 2)
  local cdOk, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
  if cdOk and type(cd) == "table" then
    cd:SetAllPoints(b)
    b.cooldown = cd
  end
  b:SetScript("OnEnter", onEnter)
  b:SetScript("OnLeave", Style.hideTooltipOf)
  return b
end

-- Slot's button on quest id's item (nil: hidden and let go of the block, as a hidden frame keeps
-- its anchors in combat), its top y below the block's top. -> the shown button's bottom, or nil.
local function place(slot, y, id, link, icon, charges)
  local b = buttons[slot]
  if not id then
    if b then
      b:Hide()
      b:ClearAllPoints()
    end
    return nil
  end
  if not (b or unavailable) then
    b = build(slot)
    buttons[slot] = b
    unavailable = b == nil
  end
  if not b then return nil end
  b.laQuest, b.laLink = id, link
  local item = itemOf(link)
  if b:GetAttribute("item") ~= item then b:SetAttribute("item", item) end
  b.icon:SetTexture(icon)
  showCount(b, charges)
  b:ClearAllPoints()
  b:SetPoint("TOPRIGHT", wantBlock, "TOPLEFT", -GAP, y)
  b:Show()
  showCooldown(b, logIndex(id))
  return y - SIZE
end

-- What the section asked for last (out of combat only): the block's step's item left of the block,
-- each card's left of the card (a button that would overlap the one above goes under it), or
-- none.
local function apply()
  local bottom -- the button above's bottom
  for slot = 1, SLOTS do
    local list, y
    if wantBlock then
      if slot == 1 then
        list, y = type(wantTask) == "table" and wantTask.actions or nil, 0
      else
        local card = type(wantCards) == "table" and wantCards[slot - 1] or nil
        if type(card) == "table" and type(card.y) == "number" then list, y = card.quests, card.y end
      end
    end
    local id, link, icon, charges = pick(list)
    if id and bottom then y = math.min(y, bottom - GAP) end
    bottom = place(slot, y, id, link, icon, charges) or bottom
  end
end

-- The section's block while it shows (else nil), the task it shows and its "Next:" cards (cards[i]:
-- { y = the card's top below the block's top, quests = its quest IDs }, or nil), at each section
-- update: the buttons follow now, or at PLAYER_REGEN_ENABLED in combat.
function QuestItem.follow(block, task, cards)
  wantBlock, wantTask, wantCards = block, task, cards
  if not inCombat() then apply() end
end

-- Just before the lockdown: the buttons let go of the section's block and stay where they are on
-- UIParent, so the section keeps laying itself out in combat. A place one can't read hides it. A
-- hidden button is let go of the block too (its anchor would count in combat).
ns.Events.on("PLAYER_REGEN_DISABLED", function()
  if inCombat() then return end
  for _, b in pairs(buttons) do
    local shown = b:IsShown()
    local left, top = number(method(b, "GetLeft")), number(method(b, "GetTop"))
    b:ClearAllPoints()
    if shown then
      if left and top then
        b:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
      else
        b:Hide()
      end
    end
  end
end)
-- after the fight: what the section asked for in it, beside the block again
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if not inCombat() then apply() end
end)
ns.Events.on("BAG_UPDATE_COOLDOWN", refreshShown)
ns.Events.on("BAG_UPDATE_DELAYED", refreshShown)
