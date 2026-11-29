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
-- up to NEXT_MAX dimmed "Next:" lines (the guide's following steps, or Section.setNext's). The
-- header bar reads "Leveling Advisor", or Section.setHeader's text while one is set.
--   * While a Turn-in journey runs (UI/Journey.lua) the header reads "Turn-in journey · 5 of 12"
--     and "Next:" names its next steps; the block is its step (the guide's waypoint task).
--   * One plain insecure frame on UIParent, never protected: it shows, hides and lays its lines
--     out in combat too. Only its place on the screen and the [✖] covers (Mark.cover) wait for
--     the end of combat.
--   * The quest tracker (ObjectiveTrackerFrame) is only read: its corners give the default spot
--     (Section.defaultSpot). Nothing is added to it, hooked, moved or anchored on it.
--   * Blizzard's tracker header and line templates, fonts and colours are used where the client
--     has them (checked at run time); otherwise our own regions with the box's fonts and colours.
--     The text size (UI/Style.lua font objects) applies either way.
--   * No other addon is read or called: one that draws at the same spot is dragged away from.

Section.GAP = 35 -- px between the section and the quest tracker (its background sticks out 30)

local NAME = "LevelingAdvisorSection"
local WIDTH = 260 -- a tracker module's width
local HEADER_H = 26 -- the tracker module header's height
local FROM_HEADER = 10 -- from the header down to the first line (the tracker's fromHeaderOffsetY)
local INDENT = 20 -- the lines' indent under the header (the tracker's blockOffsetX)
local CONTENT_W = WIDTH - INDENT
local ICON = 14 -- the [✖] icon, px
local DASH_W = 8 -- a line's "- " is its own font string, as on the tracker: wraps keep the indent
local PAD = 4 -- between a line's text, its count and its icon; after the "Next:" label
local LINE_GAP = 4 -- between lines (the tracker's lineSpacing)
local LINE_H = 12 -- the least height of a line
local NEXT_MAX = 2
local THROTTLE = 0.25 -- one pending refresh at a time: about 4 per second
local DIM = 0.4 -- the [✖] icons' alpha in combat
local FALLBACK_X, FALLBACK_Y = -80, -260 -- from UIParent's top right: under the minimap
local HEADER_TEMPLATE = "ObjectiveTrackerModuleHeaderTemplate"
local LINE_TEMPLATE = "ObjectiveTrackerLineTemplate"
local COMBAT_TIP = L["Marking is off in combat"]
-- The collapse button without the template, { atlas, file }: while open (a click folds), folded
local COLLAPSE = { "ui-questtrackerbutton-secondary-collapse", "Interface\\Buttons\\UI-MinusButton-Up" }
local EXPAND = { "ui-questtrackerbutton-secondary-expand", "Interface\\Buttons\\UI-PlusButton-Up" }
-- The box's colours: the fallback without OBJECTIVE_TRACKER_COLOR; done lines are always green.
local GOLD, LIGHT, GREY = { 1.0, 0.82, 0.0 }, { 0.8, 0.8, 0.8 }, { 0.62, 0.62, 0.62 }
local DONE = { 0.1, 1, 0.1 }
local EMPTY = {}

local frame -- Section.frame, made at login (build)
local rows = {} -- frame.lines: row frames { dash, text, progress, sub, iconFrame, icon, markName, ... }
local shownLines = 0
local fighting = false -- from PLAYER_REGEN_DISABLED (just before the lockdown) to PLAYER_REGEN_ENABLED
local pending = false -- a refresh is queued
local headline -- Section.setHeader's text, or nil ("Leveling Advisor")
local nextLines -- Section.setNext's lines, or nil (the guide's own)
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
-- The step: what to do, where, and a click that points the waypoint at it.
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

-- A left click on the step: the paused guide resumes (it sets its own waypoint again);
-- otherwise the waypoint points at the task's place again (after an arrival cleared it, or
-- for a quest tracked on the map), as Show on Map does.
local function stepClick()
  local G = ns.UI.Guide
  if type(G) == "table" and G.enabled() and G.paused() then
    G.continue()
    return
  end
  local task = call(ns.MapPins.task)
  local place = type(task) == "table" and placeOf(task) or nil
  if not place then return end
  ns.MapPins.setWaypoint({ mapID = place.mapID, x = place.x, y = place.y, quests = {}, task = task },
    { quiet = true })
end

local function onStepMouseUp(_, button)
  if button == "LeftButton" then stepClick() end
end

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

-- A row's tooltip, owned by owner (the row, or Mark's cover over it): the line, then the
-- Shift+click line (Mark.tooltipLine: off in combat).
local function rowTip(r, owner)
  local tip = GameTooltip
  method(tip, "SetOwner", owner, "ANCHOR_LEFT")
  method(tip, "SetText", tostring(r.text:GetText() or ""), 1, 1, 1)
  method(tip, "AddLine", Mark.tooltipLine(r.markName))
  method(tip, "Show")
end

local function onRowEnter(r)
  if not r.markName then return end
  rowTip(r, r)
  Mark.shiftEnter(r, r.markName, r.shiftHandlers)
end

-- a tooltip the cover owns stays: the cover came up under the mouse
local function onRowLeave(r) Style.leaveMarkable(r, r) end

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
  color(r.sub, colors.dim)
  -- The [✖] sits on its own small frame: in combat there is no cover, and the icon itself
  -- tells why.
  local holder = CreateFrame("Frame", nil, r)
  holder:SetSize(ICON, ICON)
  holder:EnableMouse(true)
  holder:SetScript("OnEnter", function(self) iconTip(self, r.markName) end)
  holder:SetScript("OnLeave", hideTip)
  r.iconFrame = holder
  r.icon = holder:CreateTexture(nil, "ARTWORK")
  r.icon:SetAllPoints(holder)
  -- the [✖] cover's hover (Mark.cover handlers), with the row's name when it runs
  r.handlers = {
    enter = function(cover) iconTip(cover, r.markName) end,
    leave = hideTip,
  }
  -- Mark's Shift cover over the row: its click is the step's click too
  r.shiftHandlers = {
    click = function(button) onStepMouseUp(nil, button) end,
    enter = function(cover) rowTip(r, cover) end,
    leave = function(cover) Style.leaveMarkable(r, cover) end,
    valid = function() return r.markName ~= nil and r:IsVisible() and r:IsMouseOver() and true or false end,
  }
  r:EnableMouse(true)
  r:SetScript("OnMouseUp", onStepMouseUp)
  r:SetScript("OnEnter", onRowEnter)
  r:SetScript("OnLeave", onRowLeave)
  return r
end

local function hideRow(r)
  r:Hide()
  r.markName = nil
end

-- Lays one model line out from y (<= 0) down in the block; returns the y below it and where
-- the line's text starts (right of its dash).
local function layoutLine(r, line, y, dim)
  local c = line.done and DONE or colors.line
  r:ClearAllPoints()
  r:SetPoint("TOPLEFT", frame.block, "TOPLEFT", 0, y)
  r:SetWidth(CONTENT_W)
  r:Show()
  r.dash:ClearAllPoints()
  r.dash:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  color(r.dash, c)
  r.dash:Show()
  local left = math.max(DASH_W, math.ceil(tonumber(r.dash:GetStringWidth()) or 0))
  local right = 0
  -- [✖] only for a name a click can mark
  r.markName = markable(line.mark, line.markID) and line.mark or nil
  if r.markName then
    r.icon:SetTexture(Mark.icon(Mark.marker()))
    r.icon:SetAlpha(dim and DIM or 1)
    r.iconFrame:ClearAllPoints()
    r.iconFrame:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 1)
    r.iconFrame:Show()
    right = ICON + PAD
  else
    r.iconFrame:Hide()
  end
  if line.progress ~= nil then
    r.progress:SetText(tostring(line.progress))
    color(r.progress, c)
    r.progress:ClearAllPoints()
    r.progress:SetPoint("TOPRIGHT", r, "TOPRIGHT", -right, 0)
    r.progress:Show()
    right = right + math.ceil(tonumber(r.progress:GetStringWidth()) or 0) + PAD
  else
    r.progress:Hide()
  end
  r.text:SetText(tostring(line.text or ""))
  color(r.text, c)
  r.text:ClearAllPoints()
  r.text:SetPoint("TOPLEFT", r, "TOPLEFT", left, 0)
  r.text:SetWidth(CONTENT_W - left - right)
  r.text:Show()
  local h = height(r.text, LINE_H)
  if r.markName then h = math.max(h, ICON) end
  if type(line.sub) == "string" and line.sub ~= "" then
    r.sub:SetText(line.sub)
    r.sub:ClearAllPoints()
    r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", left, -(h + LINE_GAP))
    r.sub:SetWidth(CONTENT_W - left)
    r.sub:Show()
    h = h + LINE_GAP + height(r.sub, LINE_H)
  else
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
local guideLines = {} -- the guide's next steps' words, reused
local readFor = {} -- the advisor result, plan and name change guideLines were read for
local namesSeen = 0 -- names that arrived (Names.onChange)

-- While the guide runs: "Your route"'s 2 steps after the current one (the guide's plan, never
-- planned here: Advisor.cachedPlan), each in the task box's words (Model.yourRoute's `words`),
-- else the route's own title. Read once per advisor result, plan and arrived name; nil while
-- the guide is off or paused (the section then shows another task).
local function guideNext()
  local G, A, Model = ns.UI.Guide, ns.Advisor, ns.UI.Model
  if not (type(G) == "table" and G.enabled() and not G.paused()) then return nil end
  local last = A.last
  local top = last and Model.topZone(last.rec)
  local plan = top and A.cachedPlan(top.mapID)
  if not plan then return nil end
  if readFor.last ~= last or readFor.plan ~= plan or readFor.names ~= namesSeen then
    readFor.last, readFor.plan, readFor.names = last, plan, namesSeen
    local route = Model.yourRoute(plan, last.state, A.db)
    local steps = route and route.steps or EMPTY
    for i = 1, NEXT_MAX do
      local step = steps[i + 1]
      guideLines[i] = step and (step.words or step.title) or nil
    end
  end
  return guideLines
end

-- The "Next:" label and up to NEXT_MAX dimmed lines, one line each, from y down; returns the y
-- below them. A route that fails to build costs these lines only.
local function layoutNext(y)
  local list = nextLines or ns.Util.safe(guideNext)
  local label, x = frame.nextLabel, 0
  local n = 0
  for i = 1, NEXT_MAX do
    local text = type(list) == "table" and list[i]
    if type(text) ~= "string" or text == "" then break end
    if i == 1 then
      label:ClearAllPoints()
      label:SetPoint("TOPLEFT", frame.block, "TOPLEFT", 0, y)
      label:Show()
      x = math.ceil(tonumber(label:GetStringWidth()) or 0) + PAD
    end
    y = layoutText(frame.next[i], text, x, y)
    n = i
  end
  if n == 0 then label:Hide() end
  for i = n + 1, NEXT_MAX do frame.next[i]:Hide() end
  return y
end

-- The title, one row per line, the place and "Next:"; the heights follow. The block (what a
-- click points the waypoint at) ends with the place.
local function layout(model, task)
  local dim = noMarking()
  local y = layoutText(frame.title, tostring(model.title or ""), 0, 0)
  local lines = type(model.lines) == "table" and model.lines or EMPTY
  local left = DASH_W -- the lines' text column: the place line lines up with it
  for i, line in ipairs(lines) do
    rows[i] = rows[i] or newRow()
    y, left = layoutLine(rows[i], line, y, dim)
  end
  for i = #lines + 1, #rows do hideRow(rows[i]) end
  shownLines = #lines
  local place = placeOf(task)
  local A = ns.Advisor
  y = layoutText(frame.place, place and ns.Util.mapName(A and A.db, place.mapID) or nil, left, y)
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
local coord = ns.Util.readableNumber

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

-- The default spot (Style.mover's): from the quest tracker's corners.
local function defaultPlace()
  local point, relPoint, x, y = Section.defaultSpot(trackerRect(), coord(method(UIParent, "GetWidth")), WIDTH)
  spot = point == "TOP" and "under" or (relPoint == "BOTTOMLEFT" and "left" or "fallback")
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

local function stopDrag()
  if mover then mover.stopDrag() end
end

-- "Reset position", /advisor tracker reset (and /advisor box reset): forgets the dragged spot
-- and goes back to the default spot. True when moved now, false when the move waits for the
-- end of the fight, nil without the frame.
function Section.resetPosition()
  return Style.resetSpot(mover, "sectionPos")
end

---------------------------------------------------------------------------
-- Refresh.
---------------------------------------------------------------------------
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
    return
  end
  if collapsed() then
    frame.block:Hide()
    shownLines = 0
    frame:SetHeight(HEADER_H)
  else
    frame.block:Show()
    layout(model, task)
  end
  frame:Show()
  placeCovers()
  follow() -- the tracker grows with its quests: a spot under it moves along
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

-- The header bar's text while one is set (the Turn-in journey's "Turn-in journey · 5 of 12"):
-- it replaces "Leveling Advisor" and stays in sight with the section folded. nil gives
-- "Leveling Advisor" back.
function Section.setHeader(text)
  headline = type(text) == "string" and text ~= "" and text or nil
  if frame then frame.header.Text:SetText(headline or Style.TITLE) end
end

-- The "Next:" lines: a list of strings (the first NEXT_MAX show, one line each; {} shows none),
-- or nil for the guide's own next steps.
function Section.setNext(lines)
  nextLines = type(lines) == "table" and lines or nil
  Section.refresh()
end

---------------------------------------------------------------------------
-- The Turn-in journey: the header counts its steps, "Next:" names the ones after the current.
---------------------------------------------------------------------------
local journeyLines = {} -- the journey's next steps' words, reused
local journeyShown = false -- the header and "Next:" are the journey's

-- A journey step in the words "Your route" uses (Model.boxWords): a ride's title, a turn-in's
-- "Turn in to Gelkak Gyromast", else the quest's name (the data names no NPC there).
local function journeyWords(t)
  if t.travel then return t.label end
  local A = ns.Advisor
  return ns.UI.Model.boxWords(t.actions, A.last and A.last.state, A.db) or t.label
end

local function journeyNext(J)
  local list = J.steps(2, NEXT_MAX)
  for i = 1, NEXT_MAX do
    local t = list[i] and J.targetOf(list[i])
    journeyLines[i] = t and journeyWords(t) or nil
  end
  return journeyLines
end

-- The journey's header and "Next:" while it runs; the section's own back once it stops.
local function syncJourney()
  local J = ns.UI.Journey
  if type(J) == "table" and J.active() then
    journeyShown = true
    Section.setHeader(Locale.format("Turn-in journey · %d of %d", J.progress()))
    Section.setNext(ns.Util.safe(journeyNext, J) or EMPTY)
  elseif journeyShown then
    journeyShown = false
    Section.setHeader(nil)
    Section.setNext(nil)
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

-- Pause guide or Resume guide (greyed out while the guide is off), Open the book, Reset position,
-- Hide this section. Without MenuUtil there is no menu.
local function openMenu(owner)
  local G = ns.UI.Guide
  Style.contextMenu(owner, Style.TITLE, function(root)
    if type(G) == "table" then
      if G.enabled() and not G.paused() then
        method(root, "CreateButton", L["Pause guide"], function() G.pause() end)
      else
        local item = method(root, "CreateButton", L["Resume guide"], function()
          if G.enabled() then G.continue() end
        end)
        if not G.enabled() then method(item, "SetEnabled", false) end
      end
    end
    method(root, "CreateButton", L["Open the book"], function() ns.Util.safe(ns.UI.open) end)
    method(root, "CreateButton", L["Reset position"], resetFromMenu)
    method(root, "CreateButton", L["Hide this section"], hideSection)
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
  -- ours replaces the template's click, which asks its parent module to ToggleCollapsed()
  h.MinimizeButton:SetScript("OnClick", toggleCollapsed)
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

-- Made at login: Blizzard_ObjectiveTracker (its templates and fonts) has loaded by then.
local function build()
  fonts.header = fontName("ObjectiveTrackerHeaderFont", "GameFontNormal")
  fonts.title = fontName("ObjectiveTrackerLineFont", "GameFontNormal")
  fonts.line = fontName("ObjectiveTrackerLineFont", "GameFontHighlightSmall")
  colors.title = trackerColor("Header", GOLD)
  colors.line = trackerColor("Normal", LIGHT)
  colors.dim = trackerColor("Complete", GREY)
  if type(QUEST_DASH) == "string" and QUEST_DASH ~= "" then dash = QUEST_DASH end

  local f = CreateFrame("Frame", NAME, UIParent)
  f:Hide()
  f:SetSize(WIDTH, HEADER_H)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  method(f, "SetDontSavePosition", true) -- the spot lives in sectionPos
  f.header = newHeader(f)
  local block = CreateFrame("Frame", nil, f)
  block:SetPoint("TOPLEFT", f, "TOPLEFT", INDENT, -(HEADER_H + FROM_HEADER))
  block:SetWidth(CONTENT_W)
  block:EnableMouse(true)
  block:SetScript("OnMouseUp", onStepMouseUp)
  f.block = block
  f.title = Style.text(block, fonts.title)
  color(f.title, colors.title)
  f.place = Style.text(block, fonts.line)
  color(f.place, colors.dim)
  f.nextLabel = Style.text(block, fonts.line)
  f.nextLabel:SetText(L["Next:"])
  color(f.nextLabel, colors.dim)
  f.next = {}
  for i = 1, NEXT_MAX do
    local fs = Style.text(block, fonts.line)
    fs:SetWordWrap(false)
    color(fs, colors.dim)
    f.next[i] = fs
  end
  for _, fs in ipairs({ f.title, f.place }) do fs:SetWordWrap(true) end
  for _, fs in ipairs({ f.place, f.nextLabel, f.next[1], f.next[2] }) do fs:Hide() end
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
  for _, r in ipairs(rows) do r.icon:SetAlpha(DIM) end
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
-- a new advisor result: an action of the task may be done now, and the route moved on
ns.Advisor.onUpdate(refreshSoon)
-- the guide paused, resumed or moved on: its "Next:" lines follow
if type(ns.UI.Guide) == "table" and type(ns.UI.Guide.onChange) == "function" then
  ns.UI.Guide.onChange(refreshSoon)
end
-- a new text size: the lines are measured again (after UI/Style.lua re-sized the fonts)
if type(Style.onFontScale) == "function" then Style.onFontScale(refreshSoon) end
ns.Settings.onChange(function(key, value)
  if key == "taskBox" or key == "markerIcon" then refreshSoon() end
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
