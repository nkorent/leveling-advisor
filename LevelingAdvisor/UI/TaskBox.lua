local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.TaskBox = ns.UI.TaskBox or {}
local TaskBox = ns.UI.TaskBox
local method = ns.Util.method
local L, Locale = ns.L, ns.Locale

-- The task box: what to do at the waypoint.
-- First the model, pure (no frames, no API calls): the first open action of the
-- task decides the content; a quest with no usable data gives the single line
-- "Go to the waypoint". Names come from the resolver the caller passes (the frame
-- passes Util.name: the client's names, UI/Names.lua), else from the data. Then the
-- frame that shows it.

local MAX_QUESTS = 3
local FALLBACK = L["Go to the waypoint"]

local function nonEmpty(s)
  return type(s) == "string" and s ~= "" and s or nil
end

-- `fallback`: the box knows nothing better to say (UI/Model.lua keeps its own step title then).
local function waypointModel(title)
  return { title = title, lines = { { text = FALLBACK, done = false } }, fallback = true }
end

-- The data names: the resolver without `names` (QuestInfo.dataName).
local dataName = ns.UI.QuestInfo.dataName

-- A line that names an NPC to mark: its name and its NPC ID (nil when the data has none),
-- which Mark.markable needs to tell whether the client knows that name. The same shape
-- with or without a resolver.
local function setMark(line, name, id)
  line.mark, line.markID = name, id
end

-- Pickup or turn-in: the place's line, then the quest names when there are several.
local function placeModel(db, q, qname, group, kind, names)
  local QI = ns.UI.QuestInfo
  local place = q[kind == "pickup" and "giver" or "turnIn"]
  local title = #group > 1 and Locale.plural(#group, "%d quests") or qname
  local name = type(place) == "table" and nonEmpty(QI.placeName(db, place, names)) or nil
  if not name then return waypointModel(title) end
  local npc = place.kind == 1
  local text
  if kind == "pickup" then
    text = npc and Locale.format("Talk to %s", name) or Locale.format("Look for %s", name)
  else
    text = npc and Locale.format("Turn in to %s", name) or Locale.format("Turn in at %s", name)
  end
  local lines = { { text = text, done = false } }
  if npc then setMark(lines[1], name, place.id) end
  if #group > 1 then
    for i = 1, math.min(#group, MAX_QUESTS) do
      lines[#lines + 1] = { text = group[i], done = false }
    end
    if #group > MAX_QUESTS then
      lines[#lines + 1] = { text = Locale.plural(#group - MAX_QUESTS, "+%d more"), done = false }
    end
  end
  return { title = title, lines = lines }
end

-- `live` is the quest's live objective list, or nil when it has none (not in the log).
-- Live entries are matched by the data or client name, else by position among the
-- quest's objectives `objs` (QuestInfo.liveProgress).
local function objectiveLine(o, objectiveText, live, names, objs)
  local QI = ns.UI.QuestInfo
  if not nonEmpty(o.name) then return nil end
  local name = nonEmpty(QI.objectiveName(o, names)) or o.name
  local progress, entry = QI.liveProgress(live, o.name, nil, o, objs)
  if progress and progress.done then return nil end
  -- the live count; the data's only without a live list (one the line is not
  -- found in shows no count); never a count of nothing
  local need
  if progress then
    need = progress.need
  elseif type(live) ~= "table" then
    need = tonumber(o.count)
  end
  if need and need <= 0 then need = nil end
  local line = { done = false }
  if o.kind == 1 then
    line.text = QI.isTalkTo(o, objectiveText) and Locale.format("Talk to %s", name) or Locale.format("Kill %s", name)
  elseif o.kind == 3 then
    line.text = Locale.format("Collect %s", name)
    line.sub = QI.objectiveSources(o, names)
  elseif o.kind == 2 then
    line.text = Locale.format("Look for %s", name)
  else
    -- kind 4 (an event or area): the live objective text, as the quest log words it
    -- (with its count), else the name
    line.text = type(entry) == "table" and nonEmpty(entry.text) or name
  end
  if need and o.kind ~= 4 then
    line.progress = (progress and progress.have or 0) .. "/" .. need
  end
  local mark, id = QI.markName(nil, { kind = "objective", objective = o }, names)
  if mark then setMark(line, mark, id) end
  return line
end

local function objectivesModel(q, qname, task, liveFor, names)
  local objs = type(q.objectives) == "table" and q.objectives or nil
  if not objs or #objs == 0 then return waypointModel(qname) end
  local live = type(liveFor) == "function" and liveFor(q.id) or nil
  local ordered = {}
  for _, o in ipairs(objs) do
    if type(o) == "table" then
      if task.objectiveIndex and o.index == task.objectiveIndex then
        table.insert(ordered, 1, o)
      else
        ordered[#ordered + 1] = o
      end
    end
  end
  local lines = {}
  for _, o in ipairs(ordered) do
    lines[#lines + 1] = objectiveLine(o, q.objectiveText, live, names, objs)
  end
  if #lines == 0 then return waypointModel(qname) end
  return { title = qname, lines = lines }
end

-- The objective index a task's action counts by: its own third element (a route step's, the
-- guide's waypoint task), else nil. With it an objective is done once that objective is
-- finished, as the route counts it. The task's objectiveIndex only puts that
-- objective first: a mini map point's task stays until its quest is complete, as before.
local function indexOf(a)
  if a[2] ~= "objective" then return nil end
  return a[3]
end

-- `task` is { actions = { {questID, kind[, objectiveIndex]}, ... }, objectiveIndex = n|nil } (MapPins.task);
-- `liveFor(questID)` gives the quest's live objectives or nil; `names` (optional) is
-- names(kind, id, fallback) -> the name to show (kind "quest", "npc" or "item"), the
-- data names without it. Returns the model { title, lines = { {text, progress, done,
-- mark, markID, sub}, ... }, fallback }, or nil when there is no task or every action is done
-- (fallback: true for the single "Go to the waypoint" line of a quest with no usable data).
-- markID is the marked NPC's ID, set with mark (nil for a drop source of data without
-- fromIds), with or without `names`.
function TaskBox.model(task, db, state, liveFor, names)
  names = type(names) == "function" and names or dataName
  if type(task) ~= "table" or type(task.actions) ~= "table" then return nil end
  local open = {}
  for _, a in ipairs(task.actions) do
    if type(a) == "table" and not ns.Advisor.actionDone(a[1], a[2], state, indexOf(a)) then
      open[#open + 1] = a
    end
  end
  local first = open[1]
  if not first then return nil end
  local kind = first[2]
  local q = method(db, "quest", first[1])
  if type(q) ~= "table" then return waypointModel(L["Quest"]) end
  local qname = nonEmpty(q.name) and (nonEmpty(names("quest", q.id, q.name)) or q.name) or L["Quest"]
  if kind == "objective" then return objectivesModel(q, qname, task, liveFor, names) end

  -- Open pickups (turn-ins) at the same place as the first: one box for all of them.
  local field = kind == "pickup" and "giver" or "turnIn"
  local here = type(q[field]) == "table" and q[field] or nil
  local group = { qname }
  for i = 2, #open do
    local a = open[i]
    if a[2] == kind and here then
      local other = method(db, "quest", a[1])
      local p = type(other) == "table" and other[field] or nil
      if type(p) == "table" and p.kind == here.kind and p.id == here.id and nonEmpty(other.name) then
        group[#group + 1] = nonEmpty(names("quest", other.id, other.name)) or other.name
      end
    end
  end
  return placeModel(db, q, qname, group, kind, names)
end

---------------------------------------------------------------------------
-- The frame: when it shows, its look, its position and settings, the [✖] buttons.
-- A plain insecure frame on UIParent, never protected: it shows, hides and lays
-- itself out in combat too; only the [✖] covers (Mark.cover) wait for the end
-- of combat. A new task swaps the content in place, with no hide in between.
-- ObjectiveTrackerFrame is only read, as the default anchor: nothing is ever
-- added to it.
---------------------------------------------------------------------------
TaskBox.NAME = "LevelingAdvisorTaskBox"

local call = ns.Util.call
local inCombat = ns.Util.inCombat
local Mark = ns.UI.Mark

local WIDTH = 240
local ICON = 14 -- the [✖] icon, px
local DASH_W = 8 -- a line's "- " is its own font string, as on the quest tracker: wraps keep the indent
local GAP = 4
local LINE_GAP = 2
local LINE_H = 12 -- the least height of a line
local THROTTLE = 0.25 -- one pending refresh at a time: about 4 per second
local DIM = 0.4 -- the [✖] icons' alpha in combat
local GREY = { 0.62, 0.62, 0.62 }
local LIGHT = { 0.8, 0.8, 0.8 }
local DONE = { 0.1, 1, 0.1 }
local GOLD = { 1.0, 0.82, 0.0 } -- the quest tracker's titles
local CAPTION = "Leveling Advisor"
local COMBAT_TIP = L["Marking is off in combat"]
local DEFAULT_X, DEFAULT_Y = -80, -260 -- from UIParent's top right, without the quest tracker

local frame -- TaskBox.frame
local rows = {} -- frame.lines: { dash, text, progress, sub, iconFrame, icon, handlers, markName }
local shownLines = 0
local fighting = false -- from PLAYER_REGEN_DISABLED (just before the lockdown) to PLAYER_REGEN_ENABLED
local pending = false -- a refresh is queued

local function noMarking() return fighting or inCombat() end

local function color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

local function height(fs, least)
  return math.max(least, math.ceil(tonumber(fs:GetStringHeight()) or 0))
end

local function markable(name, npcID)
  return type(name) == "string" and type(Mark) == "table" and call(Mark.markable, name, npcID) == true
end

-- The [✖] tooltip: what a click does, or that marking waits for the end of combat.
local function showTip(owner, name)
  local tip = GameTooltip
  method(tip, "SetOwner", owner, "ANCHOR_LEFT")
  if noMarking() then
    method(tip, "SetText", COMBAT_TIP, GREY[1], GREY[2], GREY[3])
  else
    method(tip, "SetText", Locale.format("Click: mark %s %s", tostring(name), Mark.iconText()), 1, 1, 1)
  end
  method(tip, "Show")
end

local hideTip = ns.UI.Style.hideTooltipOf

---------------------------------------------------------------------------
-- Rows.
---------------------------------------------------------------------------
-- The text size (UI/Style.lua): our font object for the Blizzard font, when there is one.
local useFont = ns.UI.Style.useFont

local function fontString(font, justify)
  local fs = frame:CreateFontString(nil, "ARTWORK", font)
  useFont(fs, font)
  fs:SetJustifyH(justify or "LEFT")
  return fs
end

local function newRow()
  local r = {}
  r.dash = fontString("GameFontHighlightSmall")
  r.dash:SetText("-")
  r.text = fontString("GameFontHighlightSmall")
  r.text:SetWordWrap(true)
  r.progress = fontString("GameFontHighlightSmall", "RIGHT")
  r.sub = fontString("GameFontHighlightSmall")
  r.sub:SetWordWrap(true)
  color(r.sub, GREY)
  -- The [✖] sits on its own small frame: in combat there is no cover, and the
  -- icon itself tells why.
  local holder = CreateFrame("Frame", nil, frame)
  holder:SetSize(ICON, ICON)
  holder:EnableMouse(true)
  holder:SetScript("OnEnter", function(self) showTip(self, r.markName) end)
  holder:SetScript("OnLeave", hideTip)
  r.iconFrame = holder
  r.icon = holder:CreateTexture(nil, "ARTWORK")
  r.icon:SetAllPoints(holder)
  -- the cover's hover (Mark.cover handlers), with the row's name when it runs
  r.handlers = {
    enter = function(cover) showTip(cover, r.markName) end,
    leave = hideTip,
  }
  return r
end

local function hideRow(r)
  r.dash:Hide()
  r.text:Hide()
  r.progress:Hide()
  r.sub:Hide()
  r.iconFrame:Hide()
  r.markName = nil
end

-- Lays one model line out from y (<= 0) down; returns the y below it.
local function layoutLine(r, line, y, dim)
  local c = line.done and DONE or LIGHT
  r.dash:ClearAllPoints()
  r.dash:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  color(r.dash, c)
  r.dash:Show()
  local right = 0
  -- [✖] only for a name a click can mark
  r.markName = markable(line.mark, line.markID) and line.mark or nil
  if r.markName then
    r.icon:SetTexture(Mark.icon(Mark.marker()))
    r.icon:SetAlpha(dim and DIM or 1)
    r.iconFrame:ClearAllPoints()
    r.iconFrame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, y + 1)
    r.iconFrame:Show()
    right = ICON + GAP
  else
    r.iconFrame:Hide()
  end
  if line.progress ~= nil then
    r.progress:SetText(tostring(line.progress))
    color(r.progress, c)
    r.progress:ClearAllPoints()
    r.progress:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right, y)
    r.progress:Show()
    right = right + math.ceil(tonumber(r.progress:GetStringWidth()) or 0) + GAP
  else
    r.progress:Hide()
  end
  r.text:SetText(tostring(line.text or ""))
  color(r.text, c)
  r.text:ClearAllPoints()
  r.text:SetPoint("TOPLEFT", frame, "TOPLEFT", DASH_W, y)
  r.text:SetWidth(WIDTH - DASH_W - right)
  r.text:Show()
  local h = height(r.text, LINE_H)
  if r.markName then h = math.max(h, ICON) end
  y = y - h - LINE_GAP
  if type(line.sub) == "string" and line.sub ~= "" then
    r.sub:SetText(line.sub)
    r.sub:ClearAllPoints()
    r.sub:SetPoint("TOPLEFT", frame, "TOPLEFT", DASH_W, y)
    r.sub:SetWidth(WIDTH - DASH_W)
    r.sub:Show()
    y = y - height(r.sub, LINE_H) - LINE_GAP
  else
    r.sub:Hide()
  end
  return y
end

-- The caption, the title, then one row per line; the box's height follows.
local function layout(model)
  local dim = noMarking()
  local title = frame.title
  local y = -height(frame.caption, 10) - 1
  title:SetText(tostring(model.title or ""))
  title:SetWidth(WIDTH)
  title:ClearAllPoints()
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, y)
  y = y - height(title, LINE_H) - 3
  frame.header:SetHeight(-y)
  local lines = type(model.lines) == "table" and model.lines or {}
  for i, line in ipairs(lines) do
    rows[i] = rows[i] or newRow()
    y = layoutLine(rows[i], line, y, dim)
  end
  for i = #lines + 1, #rows do hideRow(rows[i]) end
  shownLines = #lines
  frame:SetHeight(-y)
end

-- Out of combat each shown [✖] gets its cover (a region keeps its own cover);
-- every other icon lets its cover go. A cover is a child of the icon's frame,
-- so it moves and hides with the box: a drag needs no new cover.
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
  end
end

---------------------------------------------------------------------------
-- Refresh.
---------------------------------------------------------------------------
-- Whether the live quest log shows the quest gone (abandoned): not in the log and
-- not flagged completed. False when it cannot tell (no API, or it fails).
local function abandoned(questID)
  local Q = C_QuestLog
  if type(Q) ~= "table" or type(Q.GetLogIndexForQuestID) ~= "function" then return false end
  local ok, i = pcall(Q.GetLogIndexForQuestID, questID)
  if not ok or (type(i) == "number" and i > 0) then return false end
  return call(Q.IsQuestFlaggedCompleted, questID) ~= true
end

-- The task without the actions the live quest log shows done (Advisor.liveActionDone)
-- or gone (a turn-in or objective of an abandoned quest): the advisor's state only
-- moves on a compute, which may not run while the book and the map are closed. nil
-- when no action is left. The model itself stays pure.
local function openTask(task)
  if type(task) ~= "table" or type(task.actions) ~= "table" then return task end
  local open = {}
  for _, a in ipairs(task.actions) do
    local closed = type(a) == "table" and (call(ns.Advisor.liveActionDone, a[1], a[2], indexOf(a)) == true
      or ((a[2] == "turnin" or a[2] == "objective") and abandoned(a[1])))
    if not closed then open[#open + 1] = a end
  end
  if #open == 0 then return nil end
  return { actions = open, objectiveIndex = task.objectiveIndex }
end

-- The model of our waypoint's task, or nil (no task, all done, or the setting off).
-- Names are the client's (UI/Names.lua), the data's until the game has them.
local function currentModel()
  if not ns.Settings.get("taskBox") then return nil end
  local task = openTask(call(ns.MapPins and ns.MapPins.task))
  if task == nil then return nil end
  local A, QI = ns.Advisor, ns.UI.QuestInfo
  return TaskBox.model(task, A.db, A.last and A.last.state, QI and QI.liveObjectives, ns.Util.name)
end

local function update()
  if not frame then return end
  local model = currentModel()
  if type(model) ~= "table" then
    shownLines = 0
    placeCovers() -- first: a cover hidden under the mouse takes its tooltip along
    frame:Hide()
    return
  end
  layout(model)
  frame:Show()
  placeCovers()
end

local function run()
  pending = false
  ns.Util.safe(update)
end

-- Updates the box a moment later: one pending C_Timer.After at a time, and a
-- refresh asked for while one is pending is dropped. Without the timer it
-- updates at once.
function TaskBox.refresh()
  if pending then return end
  pending = true
  local after = type(C_Timer) == "table" and C_Timer.After or nil
  if not (type(after) == "function" and pcall(after, THROTTLE, run)) then run() end
end

---------------------------------------------------------------------------
-- Position: taskBoxPos (per account), else the default spot: just above the quest
-- tracker, or left of the tracker's top when the spot above it would cover the minimap
-- (MinimapCluster), worked out again when Edit Mode may have moved them.
-- Placed out of combat only: an anchor on the quest tracker in combat could be
-- blocked, and a block is not an error pcall would catch.
---------------------------------------------------------------------------
local placeAfterCombat = false
local LEFT_GAP = 10 -- px between the box and the tracker, left of it
local LEAST_H = 60 -- the box's height the spot above the tracker is checked for, at least

local function placeAt(...)
  frame:ClearAllPoints()
  return pcall(frame.SetPoint, frame, ...)
end

-- A frame's effective scale: 1 when it cannot tell.
local function scaleOf(f)
  local s = tonumber(method(f, "GetEffectiveScale"))
  return (s and s > 0) and s or 1
end

-- f's rectangle on the screen: left, right, top, bottom; nil when it has no position.
local function screenRect(f)
  local l, r = tonumber(method(f, "GetLeft")), tonumber(method(f, "GetRight"))
  local t, b = tonumber(method(f, "GetTop")), tonumber(method(f, "GetBottom"))
  if not (l and r and t and b) then return nil end
  local s = scaleOf(f)
  return l * s, r * s, t * s, b * s
end

-- Whether the box, its bottom right corner on the tracker's top right, would overlap
-- MinimapCluster. False when either has no position.
local function aboveCoversMinimap(tracker)
  local _, right, top = screenRect(tracker)
  local ml, mr, mt, mb = screenRect(MinimapCluster)
  if not (right and ml) then return false end
  local s = scaleOf(frame)
  local w = WIDTH * s
  local h = math.max(tonumber(frame:GetHeight()) or 0, LEAST_H) * s
  return right - w < mr and ml < right and top < mt and mb < top + h
end

local function applyPosition()
  if not frame then return end
  local p = ns.Settings.get("taskBoxPos")
  if type(p) == "table" and type(p.point) == "string"
      and placeAt(p.point, UIParent, type(p.relPoint) == "string" and p.relPoint or p.point,
        tonumber(p.x) or 0, tonumber(p.y) or 0) then
    return
  end
  local tracker = ObjectiveTrackerFrame
  if type(tracker) == "table" then
    local ok, covers = pcall(aboveCoversMinimap, tracker)
    if ok and covers then
      if placeAt("TOPRIGHT", tracker, "TOPLEFT", -LEFT_GAP, 0) then return end
    elseif placeAt("BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0) then
      return
    end
  end
  placeAt("TOPRIGHT", UIParent, "TOPRIGHT", DEFAULT_X, DEFAULT_Y)
end

-- Now, or at PLAYER_REGEN_ENABLED when in combat. True when placed now.
local function placeSoon()
  if inCombat() then
    placeAfterCombat = true
    return false
  end
  placeAfterCombat = false
  pcall(applyPosition)
  return true
end

local function hasSavedSpot()
  local p = ns.Settings.get("taskBoxPos")
  return type(p) == "table" and type(p.point) == "string"
end

local function savePosition()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  if type(point) ~= "string" then return end
  ns.Settings.set("taskBoxPos", { point = point, relPoint = relPoint, x = x, y = y })
end

-- /advisor box reset: forgets the dragged spot and goes back to the default spot
-- (after the fight, in combat). True when moved now, false when the move waits for
-- the end of the fight.
function TaskBox.resetPosition()
  ns.Settings.set("taskBoxPos", nil)
  return placeSoon()
end

function TaskBox.debugLine()
  if not frame then return "box: unavailable" end
  local shown = frame:IsShown() and true or false
  local covers = 0
  for i = 1, shown and shownLines or 0 do
    if type(Mark) == "table" and Mark.covering(rows[i].icon) then covers = covers + 1 end
  end
  local status = shown and "shown" or (ns.Settings.get("taskBox") and "hidden" or "off")
  return string.format("box: %s, lines %d, covers %d", status, shown and shownLines or 0, covers)
end

---------------------------------------------------------------------------
-- Build and wiring.
---------------------------------------------------------------------------
local function build()
  local f = CreateFrame("Frame", TaskBox.NAME, UIParent)
  f:Hide()
  f:SetSize(WIDTH, 1)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  method(f, "SetDontSavePosition", true) -- the spot lives in taskBoxPos
  local caption = f:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
  useFont(caption, "GameFontNormalSmall")
  caption:SetJustifyH("LEFT")
  caption:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  caption:SetText(CAPTION)
  color(caption, GREY)
  local title = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  useFont(title, "GameFontNormal")
  title:SetJustifyH("LEFT")
  title:SetWordWrap(true)
  color(title, GOLD)
  -- the caption and title rows: the box is dragged by them, with the left button
  local header = CreateFrame("Frame", nil, f)
  header:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  header:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  header:SetHeight(28)
  header:EnableMouse(true)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() f:StartMoving() end)
  header:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    savePosition()
  end)
  f.caption, f.title, f.header, f.lines = caption, title, header, rows
  return f
end

do
  local ok, f = pcall(build)
  if ok and type(f) == "table" then
    frame = f
    TaskBox.frame = f
  end
end

local function refreshSoon() TaskBox.refresh() end

-- The names the new task will show, asked for now: its
-- quests, the NPC at a pickup or turn-in, an objective's NPC or item. An NPC the game
-- has not cached is watched (Names.prefetch), so the box gets the name and its [✖]
-- by itself; the box is refreshed when a name arrives (Names.onChange). Nothing while
-- the box is turned off: it shows no names.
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
        for _, o in ipairs(type(q.objectives) == "table" and q.objectives or {}) do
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
  for _, r in ipairs(rows) do r.icon:SetAlpha(DIM) end
end)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  fighting = false
  if placeAfterCombat then placeSoon() end
  refreshSoon()
end)
-- a quest tracker that loads after login becomes the default anchor
ns.Events.on("ADDON_LOADED", function(name)
  if name == "Blizzard_ObjectiveTracker" and not hasSavedSpot() then placeSoon() end
end)
-- Edit Mode may move the tracker or the minimap after login: the default spot is worked
-- out again (after the fight, in combat). An event the client lacks is skipped.
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "EDIT_MODE_LAYOUTS_UPDATED" }) do
  ns.Events.on(event, function()
    if not hasSavedSpot() then placeSoon() end
  end)
end
-- The refresh first: the prefetch is fail-soft and never keeps the box from updating.
if ns.MapPins and type(ns.MapPins.onWaypoint) == "function" then
  ns.MapPins.onWaypoint(function()
    refreshSoon()
    call(prefetchTask)
  end)
end
-- a name the box shows arrived in the client's language
if type(ns.UI.Names) == "table" then ns.UI.Names.onChange(refreshSoon) end
-- a new advisor result: an action of the task may be done now
ns.Advisor.onUpdate(refreshSoon)
-- a new text size: the lines are measured again (after UI/Style.lua re-sized the fonts)
if type(ns.UI.Style) == "table" and type(ns.UI.Style.onFontScale) == "function" then
  ns.UI.Style.onFontScale(refreshSoon)
end
ns.Settings.onChange(function(key)
  if key == "taskBox" or key == "markerIcon" then refreshSoon() end
  -- turned on: the names of the task it now shows
  if key == "taskBox" then call(prefetchTask) end
end)
-- the saved spot: the settings are read at login, after this file loads
ns.Init.onReady(function()
  placeSoon()
  refreshSoon()
end)
