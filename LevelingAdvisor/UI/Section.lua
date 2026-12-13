local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Section = ns.UI.Section or {}
local Section = ns.UI.Section
local call, method = ns.Util.call, ns.Util.method
local inCombat = ns.Util.inCombat
local L, Locale = ns.L, ns.Locale
local Style = ns.UI.Style
local Mark = ns.UI.Mark

-- The Leveling Advisor section (0.7.0): what to do at the waypoint, beside the game's quest
-- tracker and in its look. It replaces the 0.5.0–0.6.x task box and shows the same content:
-- the task box's model (UI/TaskBox.lua, pure) of the task MapPins.task() names, the place, then
-- the "Next:" label on a line of its own (1.13.0) and under it
-- up to Settings sectionSteps (3 to 10, default 5) dimmed "Next:" lines, one per step (the
-- guide's following steps, or Section.setNext's); fewer when they would run past the bottom of
-- the screen. The
-- header bar reads "Leveling Advisor", or Section.setHeader's text while one is set.
--   * While a Turn-in journey runs (UI/Journey.lua) the header reads "Turn-in route · 5 of 12"
--     and "Next:" names its next steps; the block is its step (the guide's waypoint task).
--   * One plain insecure frame on UIParent, never protected: it shows, hides and lays its lines
--     out in combat too. Only its place on the screen and the [✖] covers (Mark.cover) wait for
--     the end of combat. The step's quest item (1.1.0) is UI/QuestItem.lua's own secure button
--     on UIParent beside the block, never a child of the section (each update: followItem); a
--     "Next:" card's (1.6.3) is one more beside the card's number (itemCards).
--   * The quest tracker (ObjectiveTrackerFrame) is only read: its corners give the default spot
--     (Section.defaultSpot). Nothing is added to it, hooked, moved or anchored on it.
--   * Blizzard's tracker header and line templates, fonts and colours are used where the client
--     has them (checked at run time); otherwise our own regions with the box's fonts and colours.
--     The text size (UI/Style.lua font objects) applies either way.
--   * No other addon is read or called: one that draws at the same spot is dragged away from.
--   * A click (0.8.0) shows a place on the world map with a pulsing ring (UI/MapPulse.lua): the
--     block's title and place the step's place, a line its objective's own place (else the
--     step's), a "Next:" line its step's. The waypoint and the guide stay as they are. The part
--     under the mouse brightens, as a line of Blizzard's tracker does. Shift+click on a line that
--     names an NPC marks it (Mark's cover, out of combat only).
--   * Ctrl+Right-click (0.9.1) on the block, its lines or a "Next:" line opens the step menu for
--     that step (UI/Menu.lua, Menu.openStep: skip it, abandon its quest); a plain right-click on
--     them does nothing (the header's opens the section's menu). Each part knows its step: the
--     block the task it shows (blockStep), a "Next:" line the step it names (guideNext,
--     journeyNext, or Section.setNext's).

Section.GAP = 35 -- px between the section and the quest tracker (its background sticks out 30)

local NAME = "LevelingAdvisorSection"
local WIDTH = 260 -- a tracker module's width
local HEADER_H = 26 -- the tracker module header's height
local FROM_HEADER = 10 -- from the header down to the first line (the tracker's fromHeaderOffsetY)
local INDENT = 20 -- the lines' indent under the header (the tracker's blockOffsetX)
local CONTENT_W = WIDTH - INDENT
local ICON = 20 -- the [✖] icon, px at text size 1 (Style.fit: it grows with the text)
local DASH_W = 8 -- a line's "- " is its own font string, as on the tracker: wraps keep the indent
local PAD = 4 -- between a line's text, its count and its icon; after the "Next:" label
local LINE_GAP = 4 -- between lines (the tracker's lineSpacing)
-- The "Next:" cards (1.13.0, the owner: the cards stood "skuceno", "teksta je malo ... samo prvih
-- nekoliko slova", "ikone male"): GAP more px between two cards (as the tracker sets its quests
-- apart); a card's text wraps instead of being cut, its lines SPACING apart; an objective's item
-- icon is ITEM px and a reward's REWARD px (at text size 1: Style.fit), the rewards on a clear
-- line of their own (SPACER: a clear texture as high as they are). One table: the file is near
-- Lua's 200 locals.
local CARD = { GAP = 8, SPACING = 2, ITEM = 16, REWARD = 26, SPACER = "Interface\\Common\\spacer" }
local LINE_H = 12 -- the least height of a line
local NEXT_MAX = ns.Settings.RANGES.sectionSteps.max -- the most "Next:" lines (the setting's largest)
local coord = ns.Util.readableNumber
local THROTTLE = 0.25 -- one pending refresh at a time: about 4 per second
local DIM = 0.4 -- the [✖] icons' alpha in combat
local FALLBACK_X, FALLBACK_Y = -80, -260 -- from UIParent's top right: under the minimap
local HEADER_TEMPLATE = "ObjectiveTrackerModuleHeaderTemplate"
local LINE_TEMPLATE = "ObjectiveTrackerLineTemplate"
local COMBAT_TIP = L["Marking is off in combat"]
-- What a click does (Style.tooltip, left of the section: it sits near the screen's right edge):
-- the map; the map and the quest log for a part whose click opens a quest there (1.1.0: openInLog).
-- Each alone, with a markable NPC's Shift+click, and that marking off in combat (clickTip).
local MAP_TIPS = { L["Click: show on the map."], L["Click: show on the map. Shift+click: mark the NPC."],
  L["Click: show on the map. Shift+click marking is off in combat."] }
local LOG_TIPS = { L["Click: show on the map and the quest log."],
  L["Click: show on the map and the quest log. Shift+click: mark the NPC."],
  L["Click: show on the map and the quest log. Shift+click marking is off in combat."] }
local MAP_TIP = MAP_TIPS[1]
local HEADER_TIP = L["Drag to move this section. Right-click opens its menu."]
-- under the click line of every part (Style.tooltip's `more`)
local STEP_MENU_TIP = L["Ctrl+Right-click: skip this step or abandon its quest."]
local FOLD_TIP = L["Folds or unfolds this section."]
-- The collapse button without the template, { atlas, file }: while open (a click folds), folded
local COLLAPSE = { "ui-questtrackerbutton-secondary-collapse", "Interface\\Buttons\\UI-MinusButton-Up" }
local EXPAND = { "ui-questtrackerbutton-secondary-expand", "Interface\\Buttons\\UI-PlusButton-Up" }
-- The box's colours: the fallback without OBJECTIVE_TRACKER_COLOR; done lines are always green.
local GOLD, LIGHT, GREY = { 1.0, 0.82, 0.0 }, { 0.8, 0.8, 0.8 }, { 0.62, 0.62, 0.62 }
local DONE = { 0.1, 1, 0.1 }
local WARN = { 1, 0.125, 0.125 } -- a timed quest's warning line (RED_FONT_COLOR)
local EMPTY = {}
local TRAVEL = { kind = "travel" } -- a ride's step: nothing to skip or abandon (Menu.openStep)
local LIT = {} -- a text colour -> its highlight under the mouse (made at build)

local frame -- Section.frame, made at login (build)
local rows = {} -- frame.lines: row frames { dash, text, progress, sub, iconFrame, icon, markName, ... }
local shownLines = 0
local fighting = false -- from PLAYER_REGEN_DISABLED (just before the lockdown) to PLAYER_REGEN_ENABLED
local pending = false -- a refresh is queued
local headline -- Section.setHeader's text, or nil ("Leveling Advisor")
local nextLines, nextPlaces, nextSteps -- Section.setNext's lines, places and steps, or nil (the guide's own)
local fonts, colors = {}, {} -- the look, chosen at build
local dash = "-" -- a line's dash: QUEST_DASH when the client has it

local function noMarking() return fighting or inCombat() end
local function collapsed() return ns.Settings.get("sectionCollapsed") == true end
local function color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function height(fs, least)
  return math.max(least, math.ceil(tonumber(fs:GetStringHeight()) or 0))
end

local function markable(name, npcID)
  return type(name) == "string" and type(Mark) == "table" and call(Mark.markable, name, npcID) == true
end

local useFont = Style.useFont
local hideTip = Style.hideTooltipOf

---------------------------------------------------------------------------
-- The step: what to do, where, and a click that shows it on the map.
---------------------------------------------------------------------------
-- Whether the live quest log shows the quest gone (abandoned): not in the log (Adapter.inLog) and
-- not flagged completed. False when it cannot tell (no API, it fails, a secret value).
local function abandoned(questID)
  if ns.Adapter.inLog(questID) ~= false then return false end
  return call(C_QuestLog.IsQuestFlaggedCompleted, questID) ~= true
end

-- The task without the actions the live quest log shows done (Advisor.liveActionDone)
-- or gone (a turn-in or objective of an abandoned quest): the advisor's state only
-- moves on a compute, which may not run while the book and the map are closed. The task
-- itself when nothing is dropped; nil when no action is left. The model itself stays pure.
local function openTask(task)
  if type(task) ~= "table" or type(task.actions) ~= "table" then return task end
  local index = ns.UI.TaskBox.actionIndex
  local open -- the actions left, made at the first dropped one
  for i, a in ipairs(task.actions) do
    local closed = type(a) == "table" and (call(ns.Advisor.liveActionDone, a[1], a[2], index(a)) == true
      or ((a[2] == "turnin" or a[2] == "objective") and abandoned(a[1])))
    if closed and not open then
      open = {}
      for j = 1, i - 1 do open[j] = task.actions[j] end
    elseif not closed and open then
      open[#open + 1] = a
    end
  end
  if not open then return task.actions[1] ~= nil and task or nil end
  if #open == 0 then return nil end
  return { actions = open, objectiveIndex = task.objectiveIndex }
end

-- What the section shows: our waypoint's task with what is still open, or nil (no task, all
-- done, or the setting off).
local function currentTask()
  if not ns.Settings.get("taskBox") then return nil end
  return openTask(call(ns.MapPins and ns.MapPins.task))
end

-- A tracked quest's place (no waypoint of ours): where Show on Map would point (Nav.placeFor).
local function questPlace(task)
  local a = type(task) == "table" and type(task.actions) == "table" and task.actions[1]
  local A, Nav = ns.Advisor, ns.UI.Nav
  if type(a) ~= "table" or type(A) ~= "table" or not A.db or type(Nav) ~= "table" then return nil end
  return (call(Nav.placeFor, A.db, a[1], A.last and A.last.state))
end

-- The task's place: { mapID, x, y } (0-100), or nil.
local function placeOf(task)
  return call(ns.MapPins.taskPlace) or questPlace(task)
end

local hasPoint = ns.UI.QuestInfo.hasPoint

-- Objective `index` of quest questID: its point (data field 13, a point that names the objective)
-- nearest to `near` on near's map, else its first point; nil when the data has none.
local function objectivePlace(questID, index, near)
  local A = ns.Advisor
  local q = index ~= nil and method(A and A.db, "quest", questID) or nil
  local best, bestD
  for _, p in ipairs(type(q) == "table" and type(q.points) == "table" and q.points or EMPTY) do
    local o = p.objective
    if type(o) == "table" and o.index == index and hasPoint(p) then
      local d = math.huge
      if near and p.mapID == near.mapID then d = (p.x - near.x) ^ 2 + (p.y - near.y) ^ 2 end
      if not best or d < bestD then best, bestD = p, d end
    end
  end
  return best
end

-- Shows the place ({ mapID, x, y }) on the world map with the pulsing ring (UI/MapPulse.lua; an
-- update loaded with a /reload only lacks it, and the map opens there alone). Neither the
-- waypoint nor the guide changes.
local function showPlace(p)
  if not hasPoint(p) then return end
  local P = ns.UI.MapPulse
  if type(P) == "table" and type(P.show) == "function" then
    P.show(p.mapID, p.x, p.y)
  else
    ns.UI.Nav.openMap(p.mapID)
  end
end

local stepMenu -- Ctrl+Right-click: the step menu (defined with the "Next:" lines below)
local blockStep -- the block's step (defined with the step menu below)

-- The quest a click on part opens in the quest log: a line's own quest when it is in the log;
-- else the first quest in the log of the part's step (a "Next:" line's, none without one; or the
-- block's). nil when none is in the log (a pickup): the map alone.
local function logQuestOf(part)
  local id = part.laQuest
  if id ~= nil then return ns.Adapter.inLog(id) == true and id or nil end
  local step
  if part.laNext then step = part.laStep else step = ns.Util.safe(blockStep) end
  for _, q in ipairs(type(step) == "table" and step.quests or EMPTY) do
    if ns.Adapter.inLog(q) == true then return q end
  end
end

-- Opens the quest's details in the Map & Quest Log (Blizzard's QuestMapFrame_OpenToQuestDetails:
-- it opens the log, shows the details and sets the map to the quest's). Fail-soft: without the
-- function, or when it errors, the map alone stays. Not in combat: the map itself waits then.
local function openInLog(part)
  if inCombat() then return end
  local id = logQuestOf(part)
  if id then call(QuestMapFrame_OpenToQuestDetails, id) end
end

-- What a click on part, which has a place, says: the map, and the quest log when it opens a quest
-- there (logQuestOf). The block, and a line of no quest of its own, open one of the block's step:
-- block.laLog, set at layout from the task's quests (the Turn-in route's stop is not asked for a
-- tooltip). markName: a markable NPC on it, whose Shift+click (off in combat) follows.
local function clickTip(part, markName)
  local log
  if part.laQuest == nil and not part.laNext then log = frame.block.laLog else log = logQuestOf(part) ~= nil end
  local tips = log and LOG_TIPS or MAP_TIPS
  if not markName then return tips[1] end
  return noMarking() and tips[3] or tips[2]
end

-- Whether one of the task's quests is in the log (the block's step, for clickTip).
local function taskInLog(task)
  for _, a in ipairs(type(task) == "table" and not task.travel and task.actions or EMPTY) do
    if type(a) == "table" and a[1] ~= nil and ns.Adapter.inLog(a[1]) == true then return true end
  end
  return false
end

-- A left click on a part (the block, a line or a "Next:" line) shows its place (part.laSpot, set at
-- layout). Shift held on a line that names an NPC is a mark click, which Mark's cover takes out of
-- combat; in combat marking is off, so it does nothing (no map either). Ctrl+Right-click opens the
-- step menu; a plain right-click does nothing.
local function onPartMouseUp(part, button)
  if button == "RightButton" then
    if call(IsControlKeyDown) then stepMenu(part) end
    return
  end
  if button ~= "LeftButton" or (part.markName and call(IsShiftKeyDown)) then return end
  -- the quest's details first: Blizzard's call moves the map to the quest's own map, and the place
  -- with its ring is shown last
  if hasPoint(part.laSpot) then openInLog(part) end
  showPlace(part.laSpot)
end

---------------------------------------------------------------------------
-- Hover: the part under the mouse (the block's title and place, a line, a "Next:" line) brightens,
-- as a line of Blizzard's tracker does. A part lists its texts (part.laTexts); each text keeps its
-- colour (fs.laColor), which shows as LIT[colour] while part.laLit. Only a part with a place to
-- show (part.laSpot) brightens.
---------------------------------------------------------------------------
-- fs, a text of part, in colour c (its highlight while the mouse is over part).
local function tint(part, fs, c)
  fs.laColor = c
  color(fs, part.laLit and LIT[c] or c)
end

local function light(part, on)
  part.laLit = on and part.laSpot ~= nil
  for _, fs in ipairs(part.laTexts) do
    if fs.laColor then tint(part, fs, fs.laColor) end
  end
end

-- The place a click on part shows ({ mapID, x, y }), or nil: then it neither brightens nor offers
-- the click (its tooltip says so: lineTip, layout, layoutNext).
local function setSpot(part, spot)
  part.laSpot = spot
  if spot == nil and part.laLit then light(part, false) end
end

local function onPartEnter(part) light(part, true) end
local function onPartLeave(part) light(part, false) end

---------------------------------------------------------------------------
-- Rows: a dash, the text, its count on the right, a sub line, and the [✖] of a markable NPC.
-- Shift+click on a row that names an NPC marks it too (Mark.shiftEnter's cover).
---------------------------------------------------------------------------
-- The [✖] tooltip: what a click does, or that marking waits for the end of combat.
local function iconTip(owner, name)
  local tip = GameTooltip
  method(tip, "SetOwner", owner, "ANCHOR_LEFT")
  if noMarking() then
    method(tip, "SetText", COMBAT_TIP, GREY[1], GREY[2], GREY[3])
  else
    method(tip, "SetText", Locale.format("Click: mark %s %s", tostring(name), Mark.iconText()), 1, 1, 1)
  end
  method(tip, "Show")
end

-- The tooltip of Mark's cover over a row (Shift held): the line, then the Shift+click line
-- (Mark.tooltipLine: off in combat).
local function rowTip(r, owner)
  local tip = GameTooltip
  method(tip, "SetOwner", owner, "ANCHOR_LEFT")
  method(tip, "SetText", tostring(r.text:GetText() or ""), 1, 1, 1)
  method(tip, "AddLine", Mark.tooltipLine(r.markName))
  method(tip, "Show")
end

-- A part's tooltip (Style.tooltip, left of the section): `text`, what a click does, then what
-- Ctrl+Right-click does; only the latter without a text (no place to show).
local function partTip(part, text)
  Style.tooltip(part, nil, text or STEP_MENU_TIP, Style.TIP_LEFT, text and STEP_MENU_TIP or nil)
end

-- The row's own tooltip (partTip): what a click does; a line that names an NPC a click can mark
-- adds that Shift+click marks it, or in combat that marking is off. A line with no place to show
-- says only the Shift+click (Mark.tooltipLine), or nothing about a click.
local function lineTip(r)
  local text
  if r.laSpot then
    text = clickTip(r, r.markName)
  elseif r.markName then
    text = (Mark.tooltipLine(r.markName))
  end
  partTip(r, text)
end

local function onRowEnter(r)
  light(r, true)
  if r.markName then Mark.shiftEnter(r, r.markName, r.shiftHandlers) end
end

-- a tooltip the cover owns stays: the cover came up under the mouse
local function onRowLeave(r)
  light(r, false)
  Style.leaveMarkable(r, r)
end

-- A Frame on parent from Blizzard template `name` when the client has it (C_XMLUtil) and the
-- frame has the regions a and b; else nil (a frame made without them is hidden).
local function fromTemplate(parent, name, a, b)
  local X = C_XMLUtil
  if type(X) ~= "table" or call(X.GetTemplateInfo, name) == nil then return nil end
  local ok, f = pcall(CreateFrame, "Frame", nil, parent, name)
  if not (ok and type(f) == "table") then return nil end
  if type(f[a]) == "table" and type(f[b]) == "table" then return f end
  method(f, "Hide")
  return nil
end

local function newRow()
  local block = frame.block
  local r = fromTemplate(block, LINE_TEMPLATE, "Dash", "Text")
  if not r then
    r = CreateFrame("Frame", nil, block)
    r.Dash = r:CreateFontString(nil, "ARTWORK", fonts.line)
    r.Text = r:CreateFontString(nil, "ARTWORK", fonts.line)
  end
  r.dash, r.text = r.Dash, r.Text
  useFont(r.dash, fonts.line)
  useFont(r.text, fonts.line)
  r.dash:SetJustifyH("LEFT")
  r.dash:SetText(dash)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(true)
  r.progress = Style.text(r, fonts.line, nil, "RIGHT")
  r.sub = Style.text(r, fonts.line)
  r.sub:SetWordWrap(true)
  r.laTexts = { r.dash, r.text, r.progress, r.sub }
  tint(r, r.sub, colors.dim)
  -- "Drops from" and its targets (1.5.0, layoutDroppers)
  r.dropLabel = Style.text(r, fonts.line)
  r.dropLabel:SetWordWrap(false)
  color(r.dropLabel, colors.dim)
  r.dropLabel:Hide()
  r.chips = {}
  -- The [✖] sits on its own small frame (sized at layout): in combat there is no cover, and the
  -- icon itself tells why.
  local holder = CreateFrame("Frame", nil, r)
  holder:EnableMouse(true)
  -- the icon is part of its line: the line stays bright while the mouse is on the icon or its cover
  local function enterIcon(owner)
    light(r, true)
    iconTip(owner, r.markName)
  end
  local function leaveIcon(owner)
    light(r, false)
    hideTip(owner)
  end
  holder:SetScript("OnEnter", enterIcon)
  holder:SetScript("OnLeave", leaveIcon)
  r.iconFrame = holder
  r.icon = holder:CreateTexture(nil, "ARTWORK")
  r.icon:SetAllPoints(holder)
  -- the [✖] cover's hover (Mark.cover handlers), with the row's name when it runs
  r.handlers = { enter = enterIcon, leave = leaveIcon }
  -- Mark's Shift cover over the row: its click marks, nothing else; the row stays bright under it
  r.shiftHandlers = {
    enter = function(cover)
      light(r, true)
      rowTip(r, cover)
    end,
    leave = function(cover)
      light(r, false)
      Style.leaveMarkable(r, cover)
    end,
    valid = function() return r.markName ~= nil and r:IsVisible() and r:IsMouseOver() and true or false end,
  }
  r:EnableMouse(true)
  -- the gap below the line is the line's too: the mouse moves from line to line without the block
  r:SetHitRectInsets(0, 0, 0, -LINE_GAP)
  r:SetScript("OnMouseUp", onPartMouseUp)
  r:SetScript("OnEnter", onRowEnter)
  r:SetScript("OnLeave", onRowLeave)
  return r
end

-- A row's "Drops from" targets (layoutDroppers, below) let go.
local function hideDroppers(r)
  if not r.dropLabel then return end
  r.dropLabel:Hide()
  for _, c in ipairs(r.chips) do
    c:Hide()
    c.markName = nil
  end
end

local function hideRow(r)
  r:Hide()
  r.markName = nil
  hideDroppers(r)
end

---------------------------------------------------------------------------
-- Drops from (1.5.0, the owner: "drops from bi trebala biti lista targeta sa ikonama da mogu
-- kliknut na svaku da ju targetam i markam"): under a "Collect …" line, the creatures it drops from
-- as small targets, each with the chosen marker's icon. A click (Mark's cover, out of combat, when
-- the client knows the name) targets it and puts the marker over its head; in combat they dim.
---------------------------------------------------------------------------
local CHIP_GAP, CHIP_PAD = 4, 3

-- Target k of row r, made once.
local function chipOf(r, k)
  local c = r.chips[k]
  if c then return c end
  c = CreateFrame("Frame", nil, r)
  c:EnableMouse(true)
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints(c)
  method(c.bg, "SetColorTexture", 0.12, 0.10, 0.06, 0.85)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.name = Style.text(c, fonts.line)
  c.name:SetWordWrap(false)
  local function enter(owner)
    light(r, true)
    iconTip(owner, c.markName or c.laName)
  end
  local function leave(owner)
    light(r, false)
    hideTip(owner)
  end
  c:SetScript("OnEnter", enter)
  c:SetScript("OnLeave", leave)
  c.handlers = { enter = enter, leave = leave }
  r.chips[k] = c
  return c
end

-- The label and the targets of `names` (NPC ids `ids`) from (x, y) in row r, flowing onto more
-- rows within the column; returns their height.
local function layoutDroppers(r, names, ids, x, y, dim)
  local label = r.dropLabel
  label:SetText((Locale.format("Drops from: %s", ""):gsub("%s+$", "")))
  label:ClearAllPoints()
  label:SetPoint("TOPLEFT", r, "TOPLEFT", x, y)
  label:Show()
  local lineH = Style.fit(LINE_H)
  local icon = Style.fit(ICON) - 6
  local start = x + math.ceil(tonumber(label:GetStringWidth()) or 0) + PAD
  local cx, top, chipH = start, y, math.max(lineH, icon) + 2
  for k, name in ipairs(names) do
    local c = chipOf(r, k)
    c.laName = name
    c.markName = markable(name, ids and ids[k]) and name or nil
    c.icon:SetTexture(Mark.icon(Mark.marker()))
    c.icon:SetSize(icon, icon)
    c.icon:ClearAllPoints()
    c.icon:SetPoint("LEFT", c, "LEFT", CHIP_PAD, 0)
    c.name:SetText(name)
    c.name:ClearAllPoints()
    c.name:SetPoint("LEFT", c.icon, "RIGHT", CHIP_PAD, 0)
    color(c.name, colors.line)
    local w = CHIP_PAD + icon + CHIP_PAD + math.ceil(tonumber(c.name:GetStringWidth()) or 0) + CHIP_PAD * 2
    if cx > start and cx + w > CONTENT_W then
      cx, top = start, top - chipH - CHIP_GAP
    end
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", r, "TOPLEFT", cx, top + 1)
    c:SetSize(w, chipH)
    c:SetAlpha((dim or not c.markName) and DIM or 1)
    c:Show()
    cx = cx + w + CHIP_GAP
  end
  for k = #names + 1, #r.chips do
    r.chips[k]:Hide()
    r.chips[k].markName = nil
  end
  return (y - top) + chipH
end

-- Lays one model line out from y (<= 0) down in the block; returns the y below it and where
-- the line's text starts (right of its dash). step: the step's place (or nil); an objective's
-- line shows its own place (objectivePlace) when the data has one.
local function layoutLine(r, line, y, dim, step)
  local c = line.done and DONE or line.warn and WARN or colors.line
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", frame.block, "TOPLEFT", 0, y)
  r:SetWidth(CONTENT_W)
  r:Show()
  r.laQuest = line.questID
  setSpot(r, line.place or (line.objectiveIndex ~= nil and objectivePlace(line.questID, line.objectiveIndex, step))
    or step)
  r.dash:ClearAllPoints()
  r.dash:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  tint(r, r.dash, c)
  r.dash:Show()
  local left = math.max(DASH_W, math.ceil(tonumber(r.dash:GetStringWidth()) or 0))
  local right = 0
  -- [✖] only for a name a click can mark, at the text size, centred on the text's first line
  r.markName = markable(line.mark, line.markID) and line.mark or nil
  lineTip(r)
  local icon = Style.fit(ICON)
  local raise = math.floor((icon - Style.fit(LINE_H)) / 2)
  if r.markName then
    r.icon:SetTexture(Mark.icon(Mark.marker()))
    r.icon:SetAlpha(dim and DIM or 1)
    r.iconFrame:SetSize(icon, icon)
    r.iconFrame:ClearAllPoints()
    r.iconFrame:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, raise)
    r.iconFrame:Show()
    right = icon + PAD
  else
    r.iconFrame:Hide()
  end
  if line.progress ~= nil then
    r.progress:SetText(tostring(line.progress))
    tint(r, r.progress, c)
    r.progress:ClearAllPoints()
    r.progress:SetPoint("TOPRIGHT", r, "TOPRIGHT", -right, 0)
    r.progress:Show()
    right = right + math.ceil(tonumber(r.progress:GetStringWidth()) or 0) + PAD
  else
    r.progress:Hide()
  end
  r.text:SetText(tostring(line.text or ""))
  tint(r, r.text, c)
  r.text:ClearAllPoints()
  r.text:SetPoint("TOPLEFT", r, "TOPLEFT", left, 0)
  r.text:SetWidth(CONTENT_W - left - right)
  r.text:Show()
  local h = height(r.text, LINE_H)
  if r.markName then h = math.max(h, icon - raise) end
  if type(line.droppers) == "table" and line.droppers[1] then
    r.sub:Hide()
    h = h + LINE_GAP + layoutDroppers(r, line.droppers, line.dropperIds, left, -(h + LINE_GAP), dim)
  elseif type(line.sub) == "string" and line.sub ~= "" then
    hideDroppers(r)
    r.sub:SetText(line.sub)
    r.sub:ClearAllPoints()
    r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", left, -(h + LINE_GAP))
    r.sub:SetWidth(CONTENT_W - left)
    r.sub:Show()
    h = h + LINE_GAP + height(r.sub, LINE_H)
  else
    hideDroppers(r)
    r.sub:Hide()
  end
  r:SetHeight(h)
  return y - h - LINE_GAP, left
end

-- One text line of the block (the title, the place, a "Next:" line) at x, y; returns the y
-- below it, or y itself for no text (the line hides).
local function layoutText(fs, text, x, y)
  if text == nil then
    fs:Hide()
    return y
  end
  fs:SetText(text)
  fs:SetWidth(CONTENT_W - x)
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", frame.block, "TOPLEFT", x, y)
  fs:Show()
  return y - height(fs, LINE_H) - LINE_GAP
end

---------------------------------------------------------------------------
-- "Next:": the guide's following steps, or what Section.setNext gives.
---------------------------------------------------------------------------
local guideLines, guidePlaces, guideSteps = {}, {}, {} -- the guide's next steps' words, places and steps, reused
local guideTitles, guideTips = {}, {} -- each line's tooltip: its quest's name and objectives (1.4.0)
-- each card's rewards (1.6.2): { { line, ids }, ... } a "Rewards" line's place in the card and its items
local guideRewards = {}
local layoutRewards -- below: a card's reward icons
-- each shown card's top and quests for its quest item button (1.6.3, UI/QuestItem.lua):
-- { y = below the block's top, quests = its step's quest IDs or nil }, reused
local itemCards = {}

-- An item's icon (a file ID or path), or nil (no API, an unknown item).
local function itemIcon(id)
  local C = C_Item
  local icon = type(C) == "table" and call(C.GetItemIconByID, id) or nil
  if icon == nil and type(C) == "table" then icon = select(5, call(C.GetItemInfoInstant, id)) end
  if icon == nil then icon = call(GetItemIcon, id) end
  icon = ns.Util.readable(icon)
  if type(icon) == "number" or (type(icon) == "string" and icon ~= "") then return icon end
  return nil
end

-- An icon as a text escape, CARD.ITEM px (the line grows to it).
local function iconText(icon)
  local size = math.floor(Style.fit(CARD.ITEM) + 0.5)
  return "|T" .. tostring(icon) .. ":" .. size .. ":" .. size .. "|t"
end

-- A text in the tracker's title colour (an escape the line's own colour returns after).
local function titled(text)
  local c = colors.title or GOLD
  return string.format("|cff%02x%02x%02x%s|r", math.floor((c[1] or 1) * 255 + 0.5), math.floor((c[2] or 1) * 255 + 0.5),
    math.floor((c[3] or 1) * 255 + 0.5), text)
end

-- A quest's name in the client's words.
local function questName(id)
  local A = ns.Advisor
  local q = method(A and A.db, "quest", id)
  return ns.Util.name("quest", id, type(q) == "table" and q.name or nil) or tostring(id)
end

-- A "Next:" card of route step s (its number, Model.stepRows' rows, its open actions): the number
-- and where (a pickup's or turn-in's NPC, else the step's zone), then per quest its name in gold
-- and, under it, what to do there: its objectives with the item's icon and the count, else "Turn
-- in" with the XP it gives, else "Pick up". Without rows, the step's title.
-- -> the card's text (lines joined with "\n"), and its tooltip's title and text.
-- 1.13.0 (the owner: "zasto ne moze biti jednostavno ... kao na wowovom Quests banneru"): a card
-- reads like a quest in the game's tracker: the place in white, each quest's name in gold flush
-- under it, and what to do as a dashed line under the name. No indents by spaces.
local DO_INDENT = "- "
local REWARDS_MAX = 6 -- reward icons on a line

-- The items quest id gives (the data's choice, then its fixed items, at most REWARDS_MAX), or nil.
local function rewardIDs(db, id)
  local q = method(db, "quest", id)
  local r = type(q) == "table" and q.rewards
  if type(r) ~= "table" then return nil end
  local ids = {}
  for _, list in ipairs({ r.choice, r.fixed }) do
    for _, e in ipairs(type(list) == "table" and list or EMPTY) do
      local item = type(e) == "table" and e[1] or e
      if type(item) == "number" and #ids < REWARDS_MAX then ids[#ids + 1] = item end
    end
  end
  return ids[1] and ids or nil
end
local function stepCard(s, number, rows, open, state)
  local A = ns.Advisor
  local first = open[1]
  local where
  if type(first) == "table" and first[2] == "objective" then
    where = s.place and ns.Util.mapName(A.db, s.place.mapID) or s.title
  else
    where = s.title
  end
  local lines = { number .. ". " .. "|cffffffff" .. tostring(where or "") .. "|r" }
  if not rows[1] then
    lines[1] = number .. ". " .. tostring(s.line or s.words or s.title)
    return lines[1], nil, nil
  end
  local tips, rewards = {}, nil
  for _, row in ipairs(rows) do
    -- what the quest has to do here: its objectives' words with the count, else its turn-in (with
    -- its XP) or its pickup; under its name in gold
    local kinds = {}
    for _, a in ipairs(open) do
      if a[1] == row.questID then kinds[a[2]] = true end
    end
    local doing
    if kinds.objective then
      local count = ""
      if row.count then
        local icon = row.itemID and itemIcon(row.itemID)
        count = "  " .. (icon and (iconText(icon) .. " ") or "") .. row.count
      end
      doing = row.words .. count
    elseif kinds.turnin then
      local q = A.db:quest(row.questID)
      local n = q and ns.XP.estimate(q, state and state.level, state and state.recordedXP)
      doing = L["Turn in"] .. ((n and n > 0) and ("  " .. Locale.format("~%s XP", Style.number(n))) or "")
    else
      doing = L["Pick up"]
    end
    lines[#lines + 1] = titled(questName(row.questID))
    lines[#lines + 1] = DO_INDENT .. doing
    tips[#tips + 1] = questName(row.questID) .. ": " .. doing
    -- 1.6.2 (the owner: the quest's rewards, to choose for himself): under a turn-in, "Rewards" and
    -- the items it gives (its choice, then its fixed items), as icons the section lays over the
    -- clear line under it (1.13.0: a line of their own, so they can be large)
    if kinds.turnin and not kinds.objective then
      local ids = rewardIDs(A.db, row.questID)
      if ids then
        local size = math.floor(Style.fit(CARD.REWARD) + 0.5)
        lines[#lines + 1] = DO_INDENT .. L["Rewards"]
        lines[#lines + 1] = "|T" .. CARD.SPACER .. ":" .. size .. ":1|t"
        rewards = rewards or {}
        rewards[#rewards + 1] = { line = #lines, ids = ids, size = size }
      end
    end
  end
  return table.concat(lines, "\n"), tostring(where or ""), table.concat(tips, "\n"), rewards
end
-- the advisor result, plan, plan steps, current leg and name change guideLines were read for
local readFor = {}
local namesSeen = 0 -- names that arrived (Names.onChange)

-- A step of "Your route" (Model.yourRoute's) for the step menu: { kind = "step", quests } with the
-- quests it has something left to do for.
local function routeStep(s)
  local ids = {}
  for _, q in ipairs(s.quests or EMPTY) do
    if not q.done then ids[#ids + 1] = q.questID end
  end
  return { kind = "step", quests = ids }
end

-- While the guide runs: the steps of its route after its target (NEXT_MAX of them; the lines
-- show as many as Settings sectionSteps asks, so a change of it reads nothing again) (the plan the route goes on
-- with, never planned here: Advisor.routePlan is a read), and their places. On the way to the
-- route's zone (0.9.0 Task 3) its legs left after the current one come first, in the task box's
-- ride words (Journey.targetOf), then "Your route"'s steps from its first; else "Your route"'s
-- steps after the current one, each in the task box's words (Model.yourRoute's `line`: a step's
-- several things to do joined with " + ", else its `words`), else the route's own title. Read once per advisor result, plan, plan steps (the optimizer's full order
-- replaces them in place: Advisor.onPlan), leg and arrived name; nil while the guide is off or
-- paused (the section then shows another task). Third: each line's step for the step menu (a
-- leg's TRAVEL, a route step's open quests: routeStep).
local function guideNext()
  local G, A, Model = ns.UI.Guide, ns.Advisor, ns.UI.Model
  if not (type(G) == "table" and G.enabled() and not G.paused()) then return nil end
  local last = A.last
  local plan = last and type(A.routePlan) == "function" and A.routePlan()
  if not plan then return nil end
  -- a trainer stop (1.8.0) is the guide's target: the route's own current leg and step come next
  local train = type(G.trainStop) == "function" and G.trainStop() == true
  if readFor.last ~= last or readFor.plan ~= plan or readFor.steps ~= plan.steps or readFor.leg ~= plan.leg
      or readFor.names ~= namesSeen or readFor.train ~= train then
    readFor.last, readFor.plan, readFor.steps, readFor.leg, readFor.names, readFor.train = last, plan, plan.steps,
      plan.leg, namesSeen, train
    local route = Model.yourRoute(plan, last.state, A.db, NEXT_MAX + 1) -- the target and NEXT_MAX after it
    local steps = route and route.steps or EMPTY
    -- the next leg left and "Your route" step to show
    local leg, step = train and 1 or 2, (train or A.leg(plan)) and 1 or 2
    -- 1.5.0 (the owner: "Next" should be clearer, a rough overview of the quests): one card per
    -- step, numbered from the current step (1): its place, then each quest in gold with what to do
    -- there, the item's icon and the count (stepCard)
    local k, number = 0, 1
    while k < NEXT_MAX do
      local l = A.leg(plan, leg)
      local t = l and ns.UI.Journey.targetOf(l)
      k, number = k + 1, number + 1
      if t then
        t.leg = l -- the ride itself, for the map's line (UI/JourneyMap.lua)
        guideLines[k], guidePlaces[k], guideSteps[k], guideTitles[k], guideTips[k], guideRewards[k] =
          number .. ". " .. tostring(t.label), t, TRAVEL, nil, nil, nil
        leg = leg + 1
      else
        local s = steps[step]
        if not s then
          k = k - 1
          break
        end
        local open = Model.openActions(plan.steps[s.index], last.state, A.db)
        -- the quest log's live counts (1.6.2: a card's "3/7" grows as the player collects)
        local rows = Model.stepRows(open, last.state, A.db, ns.UI.QuestInfo.liveObjectives)
        local text, tipTitle, tipText, rewards = stepCard(s, number, rows, open, last.state)
        guideLines[k], guidePlaces[k], guideSteps[k], guideTitles[k], guideTips[k], guideRewards[k] =
          text, s.place, routeStep(s), tipTitle, tipText, rewards
        step = step + 1
      end
    end
    -- 1.12.0: the route's steps ran out before the list is full: the zones the optimised route
    -- goes on in (Guide.aheadZones; the live forecast is the guide page's, it is not run here)
    local ahead = k < NEXT_MAX and type(G.aheadZones) == "function" and G.aheadZones(NEXT_MAX - k, true) or EMPTY
    for _, z in ipairs(ahead) do
      k, number = k + 1, number + 1
      guideLines[k], guidePlaces[k], guideSteps[k], guideTitles[k], guideTips[k], guideRewards[k] =
        number .. ". " .. z.name .. " \226\128\148 " .. z.what, nil, nil, nil, nil, nil
    end
    for i = k + 1, NEXT_MAX do
      guideLines[i], guidePlaces[i], guideSteps[i], guideTitles[i], guideTips[i], guideRewards[i] =
        nil, nil, nil, nil, nil, nil
    end
  end
  return guideLines, guidePlaces, guideSteps
end

-- The guide's next steps for the world map's numbers (1.13.0, UI/JourneyMap.lua): guideNext's
-- lines and places (card i is step i + 1), or nil while the guide is off or paused.
function Section.guideNext()
  return ns.Util.safe(guideNext)
end

-- A card's reward icons (1.6.2): small frames over its "Rewards" lines, each the item's icon; hover
-- shows the game's tooltip of the item. card i's icons, made once each.
local function rewardIcon(i, k)
  frame.nextIcons = frame.nextIcons or {}
  local list = frame.nextIcons[i]
  if not list then
    list = {}
    frame.nextIcons[i] = list
  end
  local b = list[k]
  if b then return b end
  b = CreateFrame("Frame", nil, frame.block)
  b:EnableMouse(true)
  b:SetFrameLevel((frame.nextHits[i]:GetFrameLevel() or 0) + 2)
  b.tex = b:CreateTexture(nil, "ARTWORK")
  b.tex:SetAllPoints(b)
  b:SetScript("OnEnter", function(self)
    local tip = GameTooltip
    method(tip, "SetOwner", self, "ANCHOR_LEFT")
    if self.laItem then method(tip, "SetItemByID", self.laItem) end
    method(tip, "Show")
  end)
  b:SetScript("OnLeave", function(self) hideTip(self) end)
  list[k] = b
  return b
end

-- Card i's reward icons over the clear line under each "Rewards" line (rewards: guideRewards[i];
-- nil hides them), the card's text `text` at (x, y). A line's top is the height of the text
-- before it, measured as the card is drawn (the same font, width, wrap and spacing).
layoutRewards = function(i, rewards, text, x, y)
  local used = 0
  if rewards and text then
    local measure = frame.measure
    measure:SetWidth(CONTENT_W - x)
    for _, r in ipairs(rewards) do
      -- the text before the icons' line: up to the newline that ends line r.line - 1
      local at = 0
      for _ = 1, r.line - 1 do
        at = text:find("\n", at + 1, true)
        if not at then break end
      end
      if at then
        measure:SetText(text:sub(1, at - 1))
        local top = y - height(measure, LINE_H) - CARD.SPACING
        for k, id in ipairs(r.ids) do
          local icon = itemIcon(id)
          if icon then
            used = used + 1
            local b = rewardIcon(i, used)
            b.laItem = id
            b.tex:SetTexture(icon)
            b:SetSize(r.size, r.size)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", frame.block, "TOPLEFT", x + (k - 1) * (r.size + 3), top)
            b:Show()
          end
        end
      end
    end
  end
  local list = frame.nextIcons and frame.nextIcons[i]
  for k = used + 1, list and #list or 0 do
    list[k]:Hide()
    list[k].laItem = nil
  end
end

-- The "Next:" label and up to Settings sectionSteps dimmed lines, one line each, from y down;
-- returns the y below them. A line that would end below the screen's bottom (the section's top,
-- GetTop, with the lines so far; the bottom is 0) is left out, and so are the ones after it: no
-- other frame moves for it. Each line's click area (frame.nextHits) keeps the line's place and
-- step, and shows with the line when it has either. A route that fails to build costs these lines
-- only.
local function layoutNext(y)
  local list, places, steps = nextLines, nextPlaces, nextSteps
  if not list then list, places, steps = ns.Util.safe(guideNext) end
  local label, x = frame.nextLabel, 0
  local top = coord(method(frame, "GetTop"))
  local n = 0
  for i = 1, ns.Settings.number("sectionSteps") do
    local text = type(list) == "table" and list[i]
    if type(text) ~= "string" or text == "" then break end
    -- 1.13.0: the label stands on a line of its own, so a card has the section's whole width
    if i == 1 then
      label:ClearAllPoints()
      label:SetPoint("TOPLEFT", frame.block, "TOPLEFT", 0, y)
      label:Show()
      y = y - height(label, LINE_H) - LINE_GAP
    end
    -- 1.12.0: a step's number stands in a round badge left of its card, not in the text
    local number, rest = text:match("^(%d+)%. (.*)$")
    local badge, tx = frame.nextBadges[i], x
    if number then
      text, tx = rest, x + Style.STEP_BADGE_SIZE + PAD
    end
    local below = layoutText(frame.next[i], text, tx, y)
    if top and top - (HEADER_H + FROM_HEADER - below) < 0 then
      frame.next[i]:Hide() -- past the bottom of the screen
      break
    end
    badge.number:SetText(number or "")
    badge:ClearAllPoints()
    badge:SetPoint("TOPLEFT", frame.block, "TOPLEFT", x, y + 2)
    badge:SetShown(number ~= nil)
    layoutRewards(i, not nextLines and guideRewards[i] or nil, text, tx, y)
    local card, step = itemCards[i] or {}, type(steps) == "table" and steps[i] or nil
    itemCards[i], card.y, card.quests = card, y, type(step) == "table" and step.quests or nil
    y = below - CARD.GAP
    -- its click area only with a place to show (a click) or a step (Ctrl+Right-click)
    local hit = frame.nextHits[i]
    setSpot(hit, type(places) == "table" and places[i] or nil)
    hit.laStep = type(steps) == "table" and steps[i] or nil
    local tipTitle = not nextLines and guideTitles[i] or nil
    -- the step menu's title: the line's quest, else its words without the step's number
    hit.laMenuTitle = tipTitle or text
    if tipTitle then
      -- the quest's name and its things to do, then what a click and Ctrl+Right-click do
      local click = hit.laSpot and clickTip(hit) or nil
      Style.tooltip(hit, tipTitle, guideTips[i] .. (click and ("\n\n" .. click) or ""), Style.TIP_LEFT, STEP_MENU_TIP)
    else
      partTip(hit, hit.laSpot and clickTip(hit) or nil)
    end
    hit:SetShown(hit.laSpot ~= nil or hit.laStep ~= nil)
    n = i
  end
  if n == 0 then label:Hide() end
  for i = n + 1, NEXT_MAX do
    frame.next[i]:Hide()
    frame.nextBadges[i]:Hide()
    frame.nextHits[i]:Hide()
    layoutRewards(i, nil)
    if itemCards[i] then itemCards[i].quests = nil end
  end
  return y
end

---------------------------------------------------------------------------
-- A timed quest (1.1.0, the owner's report of 2026-12-03): the time left under the step's title
-- when the step is a timed quest's ("29:41 left", the client's own timer: Adapter.timeLeft, read
-- at each refresh), counted down by the clock's OnUpdate. The text is set at most once a second, by
-- SetFormattedText with the formats made here once: no string or table is made per tick. Without
-- GetTime it shows what the refresh read. A warning line goes under the step's lines when the route
-- needs more than Tuning.TIMED_WARN_SHARE of a timed quest's time left (addTimed).
---------------------------------------------------------------------------
-- "%d:%02d left" and "%d:%02d:%02d left" in the client's language
local LEFT_MS, LEFT_HMS = Locale.format("%s left", "%d:%02d"), Locale.format("%s left", "%d:%02d:%02d")
local TICK = 0.2 -- how often the clock reads the time
local clockEnds -- GetTime() when the shown timer runs out, or nil
local clockShown -- the whole seconds shown, or nil

-- Shows `left` seconds (rounded up: the read second first), only when that changed.
local function showLeft(left)
  left = math.max(0, math.ceil(left))
  if left == clockShown then return end
  clockShown = left
  local h, m = math.floor(left / 3600), math.floor(left % 3600 / 60)
  if h > 0 then
    frame.timeLeft:SetFormattedText(LEFT_HMS, h, m, left % 60)
  else
    frame.timeLeft:SetFormattedText(LEFT_MS, m, left % 60)
  end
end

-- The clock's OnUpdate: every TICK seconds the time left now.
local function tick(clock, elapsed)
  clock.laWait = clock.laWait - elapsed
  if clock.laWait > 0 then return end
  clock.laWait = TICK
  local now = coord(call(GetTime))
  if now and clockEnds then showLeft(clockEnds - now) end
end

-- The seconds left of the first quest of the task with a timer running, or nil.
local function taskLeft(task)
  for _, a in ipairs(type(task) == "table" and type(task.actions) == "table" and task.actions or EMPTY) do
    local left = type(a) == "table" and ns.Adapter.timeLeft(a[1])
    if left then return left end
  end
  return nil
end

-- The time left line from y (under the title) when the task is a timed quest's; returns the y
-- below it (y itself without one: the line and the clock hide).
local function layoutLeft(task, y)
  local fs, clock = frame.timeLeft, frame.clock
  local left = taskLeft(task)
  if not left then
    clockEnds, clockShown = nil, nil
    clock:Hide()
    fs:Hide()
    return y
  end
  local now = coord(call(GetTime))
  clockEnds, clockShown = now and now + left, nil
  showLeft(left)
  clock.laWait = TICK
  clock:SetShown(clockEnds ~= nil)
  fs:SetWidth(CONTENT_W)
  fs:ClearAllPoints()
  fs:SetPoint("TOPLEFT", frame.block, "TOPLEFT", 0, y)
  fs:Show()
  return y - height(fs, LINE_H) - LINE_GAP
end

-- The warning lines: for each timed quest of the log the route's plan still has actions of, when
-- the route needs more than Tuning.TIMED_WARN_SHARE of its time left now (Estimate.timedNeed from
-- the player's place, in the route's own seconds), "Timed: about 6 min needed, 1 min left"
-- (TaskBox.timedLine), added to the model's lines.
local function addTimed(model)
  -- a /reload-only update from 1.0.0 has no Engine/Estimate.lua: no warning, no error (1.1.1 review M8)
  if type(ns.Estimate) ~= "table" then return end
  local A = ns.Advisor
  local state = A.last and A.last.state
  local timed = state and ns.Route.timedOf(state)
  local plan = timed and call(A.routePlan)
  if type(plan) ~= "table" then return end
  local function done(a) return A.actionDone(a[1], a[2], state, a[3]) end
  for _, t in ipairs(timed) do
    local left = ns.Adapter.timeLeft(t.id)
    local need = left and ns.Estimate.timedNeed(A.db, state, plan.steps, t.id, done)
    local line = need and ns.UI.TaskBox.timedLine(t.id, need, left)
    if line then model.lines[#model.lines + 1] = line end
  end
end

---------------------------------------------------------------------------
-- Why the guide leaves the zone (1.1.1): while the guide runs the route out of the zone the player
-- is in (its plan is another zone's), one dimmed line under the step when that zone counts fewer
-- than Tuning.HERE_MIN_QUESTS quests for the player's level ("Tanaris: only 1 quest left for your
-- level, more at level 47"; the result's `here`, from ZoneScore). Its tooltip says the rule. The
-- text is made once per result and name change.
---------------------------------------------------------------------------
local WHY_TIP = Locale.format(
  "The guide keeps you in your zone while %d or more of its quests are yellow or green for you. With fewer, it takes you where you get the most XP.",
  ns.Tuning.HERE_MIN_QUESTS)
local whyFor = {} -- the result and name change the text was made for, and the text

local function whyText(here)
  local name = ns.Util.mapName(ns.Advisor.db, here.mapID)
  if here.quests == 0 then
    if here.moreAt then return Locale.format("%s: no quests left for your level, more at level %d", name, here.moreAt) end
    return Locale.format("%s: no quests left for your level", name)
  end
  if here.moreAt then
    return Locale.plural(here.quests, "%s: only %d quests left for your level, more at level %d", name, here.quests,
      here.moreAt)
  end
  return Locale.plural(here.quests, "%s: only %d quests left for your level", name, here.quests)
end

-- The line's text; nil while the guide does not run the route (off, paused, behind a Turn-in
-- route), while the route is in the player's zone, and where that zone is no leveling zone of
-- theirs or counts enough quests.
local function whyLeave()
  local G, J, A = ns.UI.Guide, ns.UI.Journey, ns.Advisor
  if not (type(G) == "table" and G.enabled() and not G.paused()) then return nil end
  if type(J) == "table" and J.active() then return nil end
  local last = A.last
  local here = last and type(last.rec) == "table" and last.rec.here
  if type(here) ~= "table" or here.quests >= ns.Tuning.HERE_MIN_QUESTS then return nil end
  local plan = call(A.routePlan)
  if type(plan) ~= "table" or plan.mapID == here.mapID then return nil end
  if whyFor.last ~= last or whyFor.names ~= namesSeen then
    whyFor.last, whyFor.names, whyFor.text = last, namesSeen, whyText(here)
  end
  return whyFor.text
end

---------------------------------------------------------------------------
-- All the time (1.4.0, the owner: "all the time: - look for crystals", with the items' icons and
-- counts): one dimmed line under the step naming what the log's quests ask for that stands all
-- over the zone the player is in (Along.anywhere: Data/Spawns.lua), each an item's icon (or the
-- object's name) and its count. Its tooltip lists them with their quests.
---------------------------------------------------------------------------
local ANYWHERE_TIP = L["Pick these up wherever you see them in this zone."]

local function anywhereRows()
  local A, Al = ns.Advisor, ns.Along
  local state = A.last and A.last.state
  if not (type(Al) == "table" and type(Al.anywhere) == "function" and type(state) == "table") then return nil end
  local found, n = Al.anywhere(A.db, state, state.mapID)
  if n == 0 then return nil end
  local rows = ns.UI.TaskBox.anywhere(found, n, A.db, ns.UI.QuestInfo.liveObjectives, ns.Util.name, state)
  return rows[1] and rows or nil
end

-- The line from y down at x (its hover area with it); returns the y below it.
local function layoutAnywhere(x, y)
  local rows = ns.Util.safe(anywhereRows)
  local text
  if rows then
    local parts, tips = {}, { ANYWHERE_TIP, "" }
    for _, r in ipairs(rows) do
      local icon = r.itemID and itemIcon(r.itemID)
      parts[#parts + 1] = (icon and (iconText(icon) .. " ") or (r.name .. " ")) .. (r.count or "")
      tips[#tips + 1] = r.name .. (r.count and (" " .. r.count) or "") .. " (" .. questName(r.questID) .. ")"
    end
    text = L["All the time:"] .. " " .. table.concat(parts, "   ")
    Style.tooltip(frame.anywhereHit, L["All the time:"], table.concat(tips, "\n"), Style.TIP_LEFT)
  end
  frame.anywhereHit:SetShown(text ~= nil)
  return layoutText(frame.anywhere, text, x, y)
end

-- The line from y down at x (its hover area with it); returns the y below it.
-- 1.12.0 (the owner, 2026-12-13: the step "ne pise zasto"): without that line, why the guide's step
-- comes now (Guide.why), while the guide runs.
local function layoutWhy(x, y)
  local text = ns.Util.safe(whyLeave)
  frame.whyHit:SetShown(text ~= nil) -- its tooltip is the leaving rule's
  local G = ns.UI.Guide
  if not text and type(G) == "table" and G.enabled() and not G.paused() and type(G.why) == "function" then
    local why = G.why()
    text = why and Locale.format("Why: %s", why) or nil
  end
  return layoutText(frame.why, text, x, y)
end

---------------------------------------------------------------------------
-- Keep them (1.2.0, the owner: "you need 30 waters, keep them", short): while the step's quest
-- needs an item other quests of the log need too (its log entry's `shared`,
-- Adapter.shareItems), one dimmed line under the step: "Keep them: 2 quests need 10." Its tooltip
-- says not to sell or destroy them. The text is made again only when the numbers change.
---------------------------------------------------------------------------
local KEEP_TIP = L["Other quests in your log need these too. Don't sell or destroy them."]
local keepFor = {} -- the quests and the need the text was made for, and the text

-- The line's text for the task's first action whose quest shares an item (an objective's own item,
-- else the quest's first), or nil when none does.
local function keepText(task)
  local A = ns.Advisor
  local state = A.last and A.last.state
  local log = type(state) == "table" and state.log
  if type(log) ~= "table" then return nil end
  for _, a in ipairs(type(task) == "table" and type(task.actions) == "table" and task.actions or EMPTY) do
    local entry = type(a) == "table" and log[a[1]]
    local shared = type(entry) == "table" and type(entry.shared) == "table" and entry.shared
    local s = shared and (a[2] == "objective" and ns.Adapter.sharedOf(state, a[1], a[3]) or shared[1])
    if s then
      if keepFor.quests ~= s.quests or keepFor.need ~= s.need then
        keepFor.quests, keepFor.need = s.quests, s.need
        keepFor.text = Locale.plural(s.quests, "Keep them: %d quests need %d.", s.quests, s.need)
      end
      return keepFor.text
    end
  end
  return nil
end

-- The line from y down at x (its hover area with it); returns the y below it.
local function layoutKeep(task, x, y)
  local text = ns.Util.safe(keepText, task)
  frame.keepHit:SetShown(text ~= nil)
  return layoutText(frame.keep, text, x, y)
end

-- The title, the time left, one row per line, the place, the keep note, why the guide leaves the
-- zone, and "Next:"; the heights follow. The block (its title and place: a click shows the step's
-- place) ends with that line.
local function layout(model, task)
  local dim = noMarking()
  local place = placeOf(task)
  local block = frame.block
  setSpot(block, place)
  block.laLog = taskInLog(task)
  partTip(block, place and clickTip(block) or nil)
  local y = layoutText(frame.title, tostring(model.title or ""), 0, 0)
  y = layoutLeft(task, y)
  local lines = type(model.lines) == "table" and model.lines or EMPTY
  local left = DASH_W -- the lines' text column: the place line lines up with it
  for i, line in ipairs(lines) do
    rows[i] = rows[i] or newRow()
    y, left = layoutLine(rows[i], line, y, dim, place)
  end
  for i = #lines + 1, #rows do hideRow(rows[i]) end
  shownLines = #lines
  local A = ns.Advisor
  y = layoutText(frame.place, place and ns.Util.mapName(A and A.db, place.mapID) or nil, left, y)
  y = layoutKeep(task, left, y)
  y = layoutWhy(left, y)
  y = layoutAnywhere(left, y)
  frame.block:SetHeight(-y)
  y = layoutNext(y)
  frame:SetHeight(HEADER_H + FROM_HEADER - y)
end

-- Out of combat each shown [✖] gets its cover (a region keeps its own cover); every other icon
-- lets its cover go. A cover is a child of the icon's frame, so it moves and hides with the
-- section: a drag needs no new cover.
local function placeCovers()
  if type(Mark) ~= "table" then return end
  local marking = frame:IsShown() and not noMarking()
  for i, r in ipairs(rows) do
    if marking and i <= shownLines and r.markName then
      Mark.cover(r.icon, r.markName, r.handlers)
    else
      local c = Mark.covering(r.icon)
      if c then Mark.uncover(c) end
    end
    -- the line's targets (1.5.0)
    for _, chip in ipairs(r.chips or EMPTY) do
      if marking and i <= shownLines and chip.markName and chip:IsShown() then
        Mark.cover(chip, chip.markName, chip.handlers)
      else
        local c = Mark.covering(chip)
        if c then Mark.uncover(c) end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Its place: sectionPos (per account, a drag saves it), else the default spot from the quest
-- tracker's corners. Placed out of combat only (Style.mover).
---------------------------------------------------------------------------
local mover -- Style.mover, made with the frame
local spot = "none" -- the default spot placed last: "left", "under" or "fallback" (debug)
local rect = {} -- the tracker's rectangle, reused
local rectShown = false -- rect was read while the tracker showed

-- trackerRect: { left, top, right, bottom } in UIParent's units (right and bottom may be nil),
-- or nil. Pure. Returns point, relPoint (on UIParent), x, y: the section's top right corner
-- Section.GAP left of the tracker's top left, top edges level; under the tracker (its top at the
-- tracker's bottom, centred, kept on a screen screenW wide) when the left side has no room; under
-- the minimap without the tracker.
function Section.defaultSpot(trackerRect, screenW, sectionW)
  local r = trackerRect
  if type(r) == "table" and type(r.left) == "number" and type(r.top) == "number" then
    if r.left - sectionW - Section.GAP >= 0 then
      return "TOPRIGHT", "BOTTOMLEFT", r.left - Section.GAP, r.top
    end
    if type(r.bottom) == "number" then
      local x = type(r.right) == "number" and (r.left + r.right) / 2 or r.left + sectionW / 2
      if type(screenW) == "number" and screenW >= sectionW then
        x = math.min(math.max(x, sectionW / 2), screenW - sectionW / 2)
      end
      return "TOP", "BOTTOMLEFT", x, r.bottom
    end
  end
  return "TOPRIGHT", "TOPRIGHT", FALLBACK_X, FALLBACK_Y
end

-- A readable coordinate: a finite number, never a secret value (not even compared).

local function scaleOf(f)
  local s = coord(method(f, "GetEffectiveScale"))
  return (s and s > 0) and s or 1
end

-- The quest tracker's rectangle in our frame's units, read only; nil without its top left.
-- While the tracker is hidden (nothing tracked) its rectangle drifts: the one read while it
-- showed is kept until it shows again.
local function trackerRect()
  local t = ObjectiveTrackerFrame
  if type(t) ~= "table" then
    rectShown = false
    return nil
  end
  local shown = method(t, "IsShown")
  local hidden = not ns.Util.isSecret(shown) and shown == false
  if hidden and rectShown then return rect end
  local left, top = coord(method(t, "GetLeft")), coord(method(t, "GetTop"))
  if not (left and top) then return nil end
  rectShown = not hidden
  local k = scaleOf(t) / scaleOf(frame)
  local right, bottom = coord(method(t, "GetRight")), coord(method(t, "GetBottom"))
  rect.left, rect.top = left * k, top * k
  rect.right, rect.bottom = right and right * k, bottom and bottom * k
  return rect
end

-- The default spot (Style.mover's): from the quest tracker's corners. settled: it was worked out
-- from a tracker that showed.
local settled = false
local function defaultPlace()
  local r = trackerRect()
  local point, relPoint, x, y = Section.defaultSpot(r, coord(method(UIParent, "GetWidth")), WIDTH)
  spot = point == "TOP" and "under" or (relPoint == "BOTTOMLEFT" and "left" or "fallback")
  settled = r ~= nil and rectShown and spot ~= "fallback"
  return point, relPoint, x, y
end

-- Now, or at PLAYER_REGEN_ENABLED when in combat. True when placed now, false when it waits for
-- the end of the fight, nil without the frame.
local function placeSoon()
  if not mover then return nil end
  return mover.place()
end

-- The default spot again (the tracker may have moved, grown or loaded), unless a spot is saved
-- or a drag is on.
local function follow()
  if mover then mover.follow() end
end

local function startDrag()
  if mover then mover.startDrag() end
end

-- A drop moves the top: how many lines fit above the screen's bottom is worked out again.
local function stopDrag()
  if mover then mover.stopDrag() end
  Section.refresh()
end

-- "Reset position", /advisor tracker reset (and /advisor box reset): forgets the dragged spot
-- and goes back to the default spot. True when moved now, false when the move waits for the
-- end of the fight, nil without the frame.
function Section.resetPosition()
  return Style.resetSpot(mover, "sectionPos")
end

---------------------------------------------------------------------------
-- "Collect … along the way" (1.1.0): under the step's lines, the log's objectives gathered from
-- objects by the way ahead (Engine/Along.lua; an update applied with a /reload only lacks it, and
-- there are none), counted live like the step's own (TaskBox.addAlong). The way is the way on the
-- map (Core/Way.lua) when there is one and it is not the way back to the corpse (w.corpse), else
-- the straight line from the player to the step's place.
-- Made with each refresh (a new step, quest progress, a new way: never per frame); walking on the
-- way makes them again every Tuning.ALONG_AGAIN_YD while some show (the ones passed go).
---------------------------------------------------------------------------
local alongOpts = { world = ns.Util.placeWorld } -- Along.near's opts, reused
local alongX, alongY -- the player's place on the way when the shown lines were made, or nil

local function addAlong(model, task)
  alongX, alongY = nil, nil
  local Al, A, Util = ns.Along, ns.Advisor, ns.Util
  if type(Al) ~= "table" or type(task) ~= "table" or type(task.actions) ~= "table" then return end
  local w = type(ns.Way) == "table" and ns.Way.current() or nil
  if w and w.corpse == true then w = nil end -- the way back to the corpse (1.1.1) is not the step's
  local fx, fy, tx, ty, here
  if w then
    here = w.mapID
  else
    fx, fy, here = Util.playerWorld()
    local c
    c, tx, ty = Util.placeWorld(placeOf(task))
    if not (fx and c == here) then return end
  end
  local plan = call(A.routePlan)
  alongOpts.own, alongOpts.continent = task.actions, here
  local found, n = Al.near(A.db, A.last and A.last.state, type(plan) == "table" and plan.steps or nil,
    fx, fy, tx, ty, w, alongOpts)
  alongOpts.own = nil
  local before = #model.lines
  ns.UI.TaskBox.addAlong(model, found, n, A.db, ns.UI.QuestInfo.liveObjectives, Util.name,
    A.last and A.last.state)
  if w and #model.lines > before then alongX, alongY = w.x[w.first], w.y[w.first] end
end

-- The way walked on: the lines are made again once the player is ALONG_AGAIN_YD from where they
-- were made.
local function alongWalked()
  local w = alongX and ns.Way.current()
  if w and ns.Util.dist(w.x[w.first], w.y[w.first], alongX, alongY) >= ns.Tuning.ALONG_AGAIN_YD then
    alongX = nil
    Section.refresh()
  end
end

---------------------------------------------------------------------------
-- Refresh.
---------------------------------------------------------------------------
-- The quest item buttons left of the block and of the "Next:" cards (UI/QuestItem.lua, its own
-- secure frames; an update loaded with a /reload only lacks it): the block while it shows, else
-- nil, the task and the cards (itemCards).
local function followItem(block, task)
  local Q = ns.UI.QuestItem
  if type(Q) == "table" then ns.Util.safe(Q.follow, block, task, itemCards) end
end

local function update()
  if not frame then return end
  local task = currentTask()
  local A, QI = ns.Advisor, ns.UI.QuestInfo
  local model = task and ns.UI.TaskBox.model(task, A.db, A.last and A.last.state, QI and QI.liveObjectives,
    ns.Util.name)
  if type(model) ~= "table" then
    shownLines = 0
    placeCovers() -- first: a cover hidden under the mouse takes its tooltip along
    frame:Hide()
    followItem(nil)
    return
  end
  if collapsed() then
    frame.block:Hide()
    shownLines = 0
    frame:SetHeight(HEADER_H)
  else
    frame.block:Show()
    ns.Util.safe(addAlong, model, task)
    ns.Util.safe(addTimed, model)
    layout(model, task)
  end
  frame:Show()
  placeCovers()
  -- The top stays put and the lines fill downwards (the owner, 2026-12-05). The default spot is
  -- worked out again at login, after Edit Mode, a scale or screen change and when the tracker
  -- loads; a refresh places it only until a shown tracker gave it (at login the tracker may not be
  -- there yet), so the tracker growing and shrinking with its quests never moves the section. A
  -- spot saved by its middle (before 1.3.0) is saved by its top from now on.
  if not settled then follow() end
  if mover then mover.keepTop() end
  followItem(not collapsed() and frame.block or nil, task)
end

local function run()
  pending = false
  ns.Util.safe(update)
end

-- Updates the section a moment later: one pending C_Timer.After at a time, and a refresh asked
-- for while one is pending is dropped. Without the timer it updates at once.
function Section.refresh()
  if pending then return end
  pending = true
  local after = type(C_Timer) == "table" and C_Timer.After or nil
  if not (type(after) == "function" and pcall(after, THROTTLE, run)) then run() end
end

-- The header bar's text while one is set (the Turn-in journey's "Turn-in route · 5 of 12"):
-- it replaces "Leveling Advisor" and stays in sight with the section folded. nil gives
-- "Leveling Advisor" back.
function Section.setHeader(text)
  headline = type(text) == "string" and text ~= "" and text or nil
  if frame then frame.header.Text:SetText(headline or Style.TITLE) end
end

-- The "Next:" lines: a list of strings (the first sectionSteps show, one line each; {} shows none),
-- or nil for the guide's own next steps. places (optional): each line's place ({ mapID, x, y }),
-- which a click on the line shows on the map; a line without one does nothing. steps (optional):
-- each line's step for the step menu (Menu.openStep's); a line without one opens none.
function Section.setNext(lines, places, steps)
  nextLines = type(lines) == "table" and lines or nil
  nextPlaces = nextLines and type(places) == "table" and places or nil
  nextSteps = nextLines and type(steps) == "table" and steps or nil
  Section.refresh()
end

---------------------------------------------------------------------------
-- The Turn-in journey: the header counts its steps, "Next:" names the ones after the current.
---------------------------------------------------------------------------
local journeyLines, journeyPlaces, journeySteps = {}, {}, {} -- the journey's next steps' words, places, steps
local journeyShown = false -- the header and "Next:" are the journey's

-- A journey step in the words "Your route" uses (Model.boxWords): a ride's title, a turn-in's
-- "Turn in to Gelkak Gyromast", else the quest's name (the data names no NPC there).
local function journeyWords(t)
  if t.travel then return t.label end
  local A = ns.Advisor
  return ns.UI.Model.boxWords(t.actions, A.last and A.last.state, A.db) or t.label
end

-- A stop of the journey for the step menu: { kind = "turnin", quests } (the stop's own list, read
-- when the menu opens: a turn-in takes one out; Journey.skip finds the stop by them), a ride TRAVEL.
local function journeyStep(s)
  if s.kind == "turnin" then return { kind = "turnin", quests = s.quests } end
  return TRAVEL
end

-- The journey's next steps in those words, their places (Journey.targetOf: a ride's start) and
-- their steps for the step menu.
local function journeyNext(J)
  local list = J.steps(2, NEXT_MAX)
  for i = 1, NEXT_MAX do
    local t = list[i] and J.targetOf(list[i])
    journeyLines[i] = t and journeyWords(t) or nil
    journeyPlaces[i] = t or nil
    journeySteps[i] = t and journeyStep(list[i]) or nil
  end
  return journeyLines, journeyPlaces, journeySteps
end

-- The journey's header and "Next:" while it runs; the section's own back once it stops.
local function syncJourney()
  local J = ns.UI.Journey
  if type(J) == "table" and J.active() then
    journeyShown = true
    Section.setHeader(J.headline())
    local lines, places, steps = ns.Util.safe(journeyNext, J)
    Section.setNext(lines or EMPTY, places, steps)
  elseif journeyShown then
    journeyShown = false
    Section.setHeader(nil)
    Section.setNext(nil)
  end
end

---------------------------------------------------------------------------
-- The step menu (Ctrl+Right-click, 0.9.1): UI/Menu.lua's Menu.openStep for the part's step.
---------------------------------------------------------------------------
-- The quests of a list of actions ({ questID, kind, ... }), each once, in order.
local function questsOf(actions)
  local ids, seen = {}, {}
  for _, a in ipairs(type(actions) == "table" and actions or EMPTY) do
    local id = type(a) == "table" and a[1]
    if id and not seen[id] then
      seen[id] = true
      ids[#ids + 1] = id
    end
  end
  return ids
end

-- The block's step: a ride's TRAVEL; the running Turn-in route's current stop when the block shows
-- it (journeyStep); else the quests of the task the block shows. nil without a task.
function blockStep()
  local task = currentTask()
  if type(task) ~= "table" then return nil end
  if task.travel then return TRAVEL end
  local quests = questsOf(task.actions)
  local J = ns.UI.Journey
  local s = journeyShown and type(J) == "table" and J.steps(1, 1)[1] or nil
  if s and s.kind == "turnin" then
    for _, id in ipairs(s.quests) do
      if id == quests[1] then return journeyStep(s) end
    end
  end
  return { kind = "step", quests = quests }
end

-- A "Next:" line's click area (part.laStep, set at layout) or the block and its lines (blockStep),
-- titled with the line's or the block's text. Menu.lua loads after this file: looked up when used.
function stepMenu(part)
  local M = ns.UI.Menu
  if type(M) ~= "table" or type(M.openStep) ~= "function" then return end
  if part.laNext then
    M.openStep(part, part.laStep, part.laMenuTitle or part.laTexts[1]:GetText())
  else
    M.openStep(part, ns.Util.safe(blockStep), frame.title:GetText())
  end
end

function Section.debugLine()
  if not frame then return "section: unavailable" end
  local shown = frame:IsShown() and true or false
  local covers = 0
  for i = 1, shown and shownLines or 0 do
    if type(Mark) == "table" and Mark.covering(rows[i].icon) then covers = covers + 1 end
  end
  local status = shown and "shown" or (ns.Settings.get("taskBox") and "hidden" or "off")
  local where = mover and mover.where == "saved" and "saved" or spot
  return string.format("section: %s, lines %d, covers %d, spot %s, look %s", status, shown and shownLines or 0,
    covers, where, frame.header.laNative and "tracker" or "own")
end

---------------------------------------------------------------------------
-- The header: "Leveling Advisor", the collapse button, a drag moves the section, a right-click
-- opens its menu.
---------------------------------------------------------------------------
local function toggleCollapsed()
  if type(SOUNDKIT) == "table" then call(PlaySound, SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
  ns.Settings.set("sectionCollapsed", not collapsed())
end

-- The collapse button's look: the template's own (SetCollapsed), else ours.
local function collapsedLook(folded)
  local h = frame.header
  if h.laNative then
    call(h.SetCollapsed, h, folded)
  else
    local look = folded and EXPAND or COLLAPSE
    Style.setTexture(h.MinimizeButton.icon, look[1], look[2])
  end
end

local function resetFromMenu()
  if Section.resetPosition() == false then
    ns.Util.say(L["The Leveling Advisor section goes back to its default spot after the fight."])
  end
end

local function hideSection()
  ns.Settings.set("taskBox", false)
  ns.Util.say(Locale.format("The Leveling Advisor section is hidden. Turn it back on in %s.", "/advisor settings"))
end

local function openBook() ns.Util.safe(ns.UI.open) end

-- Pause guide (while the guide runs), the two guide modes as the minimap menu has them
-- (Menu.addModes: the turn-in entry, "Resume leveling guide", "Recalculate route", "Show the
-- tour"), Open the book, Reset position, Hide this section, each with its tooltip
-- (Style.menuButton). Without MenuUtil there is no menu.
local function openMenu(owner)
  local G, M = ns.UI.Guide, ns.UI.Menu
  local item = Style.menuButton
  Style.contextMenu(owner, Style.TITLE, function(root)
    if type(G) == "table" and G.enabled() and not G.paused() then
      item(root, L["Pause guide"], G.pause, L["The waypoint stays where it is until you resume the guide."])
    end
    if type(M) == "table" then M.addModes(root) end
    item(root, L["Open the book"], openBook, L["Opens the leveling book."])
    item(root, L["Reset position"], resetFromMenu, L["Moves this section back next to the quest tracker."])
    item(root, L["Hide this section"], hideSection,
      L["Turns this section off. You can turn it back on in the settings."])
  end)
end

local function onHeaderMouseUp(self, button)
  if button == "RightButton" then openMenu(self) end
end

-- The tracker's module header when the client has it, else our own: Text and a 16 px
-- MinimizeButton (with an icon texture).
local function newHeader(f)
  local h = fromTemplate(f, HEADER_TEMPLATE, "Text", "MinimizeButton")
  if h then
    h.laNative = true
  else
    h = CreateFrame("Frame", nil, f)
    h:SetSize(WIDTH, HEADER_H)
    h.Text = h:CreateFontString(nil, "ARTWORK", fonts.header)
    h.Text:SetPoint("LEFT", h, "LEFT", 7, 0)
    h.Text:SetWidth(200) -- the template's: clear of the button
    h.Text:SetJustifyH("LEFT")
    h.Text:SetWordWrap(false)
    local b = CreateFrame("Button", nil, h)
    b:SetSize(16, 16)
    b:SetPoint("RIGHT", h, "RIGHT", 1, 0)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    h.MinimizeButton = b
  end
  useFont(h.Text, fonts.header)
  h.Text:SetText(headline or Style.TITLE)
  h:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  h:EnableMouse(true)
  h:RegisterForDrag("LeftButton")
  h:SetScript("OnDragStart", startDrag)
  h:SetScript("OnDragStop", stopDrag)
  h:SetScript("OnMouseUp", onHeaderMouseUp)
  Style.tooltip(h, nil, HEADER_TIP, Style.TIP_LEFT)
  -- ours replaces the template's click, which asks its parent module to ToggleCollapsed()
  h.MinimizeButton:SetScript("OnClick", toggleCollapsed)
  Style.tooltip(h.MinimizeButton, nil, FOLD_TIP, Style.TIP_LEFT)
  return h
end

---------------------------------------------------------------------------
-- Build and wiring.
---------------------------------------------------------------------------
-- Blizzard's tracker font `name` when the client has it, else `fallback` (the box's).
local function fontName(name, fallback)
  return type(_G[name]) == "table" and name or fallback
end

-- OBJECTIVE_TRACKER_COLOR[key] as { r, g, b } when the client has it, else `fallback`.
local function trackerColor(key, fallback)
  local t = type(OBJECTIVE_TRACKER_COLOR) == "table" and OBJECTIVE_TRACKER_COLOR[key]
  if type(t) == "table" and type(t.r) == "number" and type(t.g) == "number" and type(t.b) == "number" then
    return { t.r, t.g, t.b }
  end
  return fallback
end

-- c halfway to white: the highlight of a colour the tracker has none for.
local function brighter(c)
  return { c[1] + (1 - c[1]) / 2, c[2] + (1 - c[2]) / 2, c[3] + (1 - c[3]) / 2 }
end

-- The tracker's colour `key` and its highlight (key .. "Highlight", else halfway to white) when
-- the client has the colour; else `fallback` and its highlight halfway to white.
local function trackerColors(key, fallback)
  local c = trackerColor(key, nil)
  if not c then return fallback, brighter(fallback) end
  return c, trackerColor(key .. "Highlight", brighter(c))
end

-- A part's mouse scripts (before Style.tooltip, which hooks after them): a click shows its place,
-- the mouse over it brightens its texts.
local function partScripts(part)
  part:EnableMouse(true)
  part:SetScript("OnMouseUp", onPartMouseUp)
  part:SetScript("OnEnter", onPartEnter)
  part:SetScript("OnLeave", onPartLeave)
  partTip(part, MAP_TIP)
end

-- Made at login: Blizzard_ObjectiveTracker (its templates and fonts) has loaded by then.
-- A dimmed note under the step's place (the keep note, why the guide leaves the zone) and the area
-- over it that shows its tooltip. The area's clicks go on to the block (the step's place,
-- Ctrl+Right-click's menu), and the block stays lit while the mouse is over it (1.1.1 review M9).
local function noteLine(block, tip)
  local fs = Style.text(block, fonts.line)
  color(fs, colors.dim)
  local hit = CreateFrame("Frame", nil, block)
  hit:SetAllPoints(fs)
  hit:EnableMouse(true)
  hit:Hide()
  Style.tooltip(hit, nil, tip, Style.TIP_LEFT)
  method(hit, "SetPropagateMouseClicks", true)
  method(hit, "HookScript", "OnEnter", function() light(block, true) end)
  method(hit, "HookScript", "OnLeave", function() light(block, false) end)
  return fs, hit
end

local function build()
  fonts.header = fontName("ObjectiveTrackerHeaderFont", "GameFontNormal")
  fonts.title = fontName("ObjectiveTrackerLineFont", "GameFontNormal")
  fonts.line = fontName("ObjectiveTrackerLineFont", "GameFontHighlightSmall")
  local lit
  colors.title, lit = trackerColors("Header", GOLD)
  LIT[colors.title] = lit
  colors.line, lit = trackerColors("Normal", LIGHT)
  LIT[colors.line] = lit
  colors.dim, lit = trackerColors("Complete", GREY)
  LIT[colors.dim] = lit
  LIT[DONE] = brighter(DONE)
  LIT[WARN] = brighter(WARN)
  if type(QUEST_DASH) == "string" and QUEST_DASH ~= "" then dash = QUEST_DASH end

  local f = CreateFrame("Frame", NAME, UIParent)
  f:Hide()
  f:SetSize(WIDTH, HEADER_H)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  method(f, "SetDontSavePosition", true) -- the spot lives in sectionPos
  f.header = newHeader(f)
  -- The block: the step's title and place (a click shows the step's place); its lines are rows
  -- of their own.
  local block = CreateFrame("Frame", nil, f)
  block:SetPoint("TOPLEFT", f, "TOPLEFT", INDENT, -(HEADER_H + FROM_HEADER))
  block:SetWidth(CONTENT_W)
  partScripts(block)
  f.block = block
  f.title = Style.text(block, fonts.title)
  f.place = Style.text(block, fonts.line)
  block.laTexts = { f.title, f.place }
  tint(block, f.title, colors.title)
  tint(block, f.place, colors.dim)
  -- a timed quest's time left under the title, and the clock that counts it down (layoutLeft)
  f.timeLeft = Style.text(block, fonts.line)
  f.timeLeft:SetWordWrap(false)
  color(f.timeLeft, colors.line)
  f.timeLeft:Hide()
  f.clock = CreateFrame("Frame", nil, block)
  f.clock:Hide()
  f.clock.laWait = TICK
  f.clock:SetScript("OnUpdate", tick)
  -- under the place: the keep note (layoutKeep), then why the guide leaves the zone (layoutWhy)
  f.keep, f.keepHit = noteLine(block, KEEP_TIP)
  f.why, f.whyHit = noteLine(block, WHY_TIP)
  -- then what the log's quests ask for all over the zone (layoutAnywhere, 1.4.0)
  f.anywhere, f.anywhereHit = noteLine(block, ANYWHERE_TIP)
  -- measures a card's text up to its reward icons (layoutRewards), never shown
  f.measure = Style.text(block, fonts.line)
  f.measure:SetWordWrap(true)
  call(f.measure.SetSpacing, f.measure, CARD.SPACING)
  f.measure:Hide()
  f.nextLabel = Style.text(block, fonts.line)
  f.nextLabel:SetText(L["Next:"])
  color(f.nextLabel, colors.dim)
  -- each "Next:" line with its click area over it (shown with a line that has a place: layoutNext)
  f.next, f.nextHits, f.nextBadges = {}, {}, {}
  for i = 1, NEXT_MAX do
    local fs = Style.text(block, fonts.line)
    fs:SetWordWrap(true) -- 1.13.0: a long name wraps, it is not cut
    call(fs.SetSpacing, fs, CARD.SPACING)
    local hit = CreateFrame("Frame", nil, block)
    hit:SetAllPoints(fs)
    hit:Hide()
    hit.laTexts = { fs }
    hit.laNext = true -- its step is hit.laStep (layoutNext)
    partScripts(hit)
    tint(hit, fs, colors.dim)
    f.next[i], f.nextHits[i] = fs, hit
    -- the step's number in a round badge (1.12.0)
    local badge = CreateFrame("Frame", nil, block)
    badge:SetSize(Style.STEP_BADGE_SIZE, Style.STEP_BADGE_SIZE)
    badge.tex = badge:CreateTexture(nil, "ARTWORK")
    badge.tex:SetAllPoints(badge)
    badge.tex:SetTexture(Style.STEP_BADGE)
    badge.number = Style.text(badge, "GameFontNormal", GOLD, "CENTER")
    badge.number:SetPoint("CENTER", badge, "CENTER", 0, 0)
    badge:Hide()
    f.nextBadges[i] = badge
  end
  for _, fs in ipairs({ f.title, f.place, f.keep, f.why, f.anywhere }) do fs:SetWordWrap(true) end
  f.place:Hide()
  f.keep:Hide()
  f.why:Hide()
  f.anywhere:Hide()
  f.nextLabel:Hide()
  for i = 1, NEXT_MAX do f.next[i]:Hide() end
  f.lines = rows
  return f
end

local function refreshSoon() Section.refresh() end

-- The names the new task will show, asked for now: its quests, the NPC at a pickup or
-- turn-in, an objective's NPC or item. An NPC the game has not cached is watched
-- (Names.prefetch), so the section gets the name and its [✖] by itself; it is refreshed when a
-- name arrives (Names.onChange). Nothing while the section is turned off: it shows no names.
local function prefetchTask()
  if not ns.Settings.get("taskBox") then return end
  local task = call(ns.MapPins and ns.MapPins.task)
  local db = ns.Advisor and ns.Advisor.db
  if type(task) ~= "table" or type(task.actions) ~= "table" then return end
  local prefetch = ns.Util.prefetchName
  for _, a in ipairs(task.actions) do
    local q = type(a) == "table" and method(db, "quest", a[1]) or nil
    if type(q) == "table" then
      prefetch("quest", q.id)
      local place = (a[2] == "pickup" and q.giver) or (a[2] == "turnin" and q.turnIn) or nil
      if type(place) == "table" and place.kind == 1 then prefetch("npc", place.id) end
      if a[2] == "objective" then
        for _, o in ipairs(type(q.objectives) == "table" and q.objectives or EMPTY) do
          if type(o) == "table" then
            if o.kind == 1 then prefetch("npc", o.id) elseif o.kind == 3 then prefetch("item", o.id) end
          end
        end
      end
    end
  end
end

for _, event in ipairs({ "USER_WAYPOINT_UPDATED", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED",
    "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
  ns.Events.on(event, refreshSoon)
end
-- Mark lets every cover go on PLAYER_REGEN_DISABLED; the icons dim at once.
ns.Events.on("PLAYER_REGEN_DISABLED", function()
  fighting = true
  for _, r in ipairs(rows) do
    r.icon:SetAlpha(DIM)
    lineTip(r) -- Shift+click marking is off
  end
end)
-- (a place that waited for the end of the fight: Style.mover's own PLAYER_REGEN_ENABLED)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  fighting = false
  refreshSoon()
end)
-- The tracker moved (Edit Mode, the UI scale, the screen size) or loaded after login: the default
-- spot is worked out again (after the fight, in combat). An event the client lacks is skipped.
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED", "UI_SCALE_CHANGED",
    "DISPLAY_SIZE_CHANGED" }) do
  ns.Events.on(event, follow)
end
ns.Events.on("ADDON_LOADED", function(name)
  if name == "Blizzard_ObjectiveTracker" then follow() end
end)
-- A nudge in Edit Mode moves the tracker with no layout event: its exit places us again.
if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
  pcall(EventRegistry.RegisterCallback, EventRegistry, "EditMode.Exit", follow, Section)
end
-- The refresh first: the prefetch is fail-soft and never keeps the section from updating.
if ns.MapPins and type(ns.MapPins.onWaypoint) == "function" then
  ns.MapPins.onWaypoint(function()
    refreshSoon()
    call(prefetchTask)
  end)
end
-- a name the section shows arrived in the client's language
if type(ns.UI.Names) == "table" then
  ns.UI.Names.onChange(function()
    namesSeen = namesSeen + 1
    if journeyShown then syncJourney() end
    refreshSoon()
  end)
end
-- the Turn-in journey started, moved on or stopped
if type(ns.UI.Journey) == "table" and type(ns.UI.Journey.onChange) == "function" then
  ns.UI.Journey.onChange(syncJourney)
end
-- a new advisor result: an action of the task may be done now, and the route moved on; a plan's
-- full order: the "Next:" lines follow it
ns.Advisor.onUpdate(refreshSoon)
if type(ns.Advisor.onPlan) == "function" then ns.Advisor.onPlan(refreshSoon) end
-- the guide paused, resumed or moved on: its "Next:" lines follow
if type(ns.UI.Guide) == "table" and type(ns.UI.Guide.onChange) == "function" then
  ns.UI.Guide.onChange(refreshSoon)
end
-- a new text size: the lines are measured again (after UI/Style.lua re-sized the fonts)
if type(Style.onFontScale) == "function" then Style.onFontScale(refreshSoon) end
-- the way found or gone, and walked on: the "along the way" lines follow it (an update from before
-- 0.10.0 applied with a /reload only has no way)
if type(ns.Way) == "table" then
  ns.Way.onChange(refreshSoon)
  ns.Way.progressed(alongWalked)
end
ns.Settings.onChange(function(key, value)
  if key == "taskBox" or key == "markerIcon" or key == "sectionSteps" then refreshSoon() end
  -- turned on: the names of the task it now shows
  if key == "taskBox" then call(prefetchTask) end
  if key == "sectionCollapsed" and frame then
    collapsedLook(value == true)
    refreshSoon()
  end
end)
ns.Init.onReady(function()
  local f = ns.Util.safe(build)
  if type(f) ~= "table" then return end
  frame = f
  Section.frame = f
  mover = Style.mover(f, "sectionPos", defaultPlace)
  collapsedLook(collapsed())
  placeSoon()
  refreshSoon()
end)
