local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.GuideView = ns.UI.GuideView or {}
local UI = ns.UI
local GuideView = UI.GuideView
local Style = UI.Style
local L, Locale = ns.L, ns.Locale

-- The book's "Advisor Leveling Guide" page (1.8.0; the owner, 2026-12-09: a guide that "te
-- prakticki vodi korak po korak na autopilot ... idi tu, odradi ovaj quest, pokupi ovo, idi tu.
-- uzmi flight path do X ... i pokazuje ti svaku iducu tocku sto te ceka"). The guide that leads is
-- the one the section and the waypoint already follow (UI/Guide.lua); this page is its switch and
-- its outlook:
--   * left: what it is, the two switches, "Now" (the guide's target in the section's words, where
--     it is and why it comes now: Guide.why) and "Training" (whether new skills wait and where the
--     nearest trainer is), and the way to the help page;
--   * right: "Your next steps" (1.12.0), the guide's steps from the current one on, each with its
--     number in a round badge (GuideView.steps: the route's steps, then the zones expected after),
--     as many as the setting "sectionSteps" asks (3 to 10).
--   * The help page (kind "guideHelp", 1.12.0): what the switches, the footer's boxes and the
--     buttons that plan again do, in full sentences.
-- Worked out from the character's state now, never from a recorded path (the owner chose the live
-- guide over fixed paths per race and class, 2026-12-09: docs playthrough-2026-12-09, section 5).
local view = {}
local W = Style.CONTENT_W
local INTRO = L["The guide leads you step by step: where to go, what to pick up and do there, where to hand it in, which ride to take and when to visit your class trainer. Follow the waypoint and the Leveling Advisor section beside the quest tracker."]

local OPTIMISED_TIP = L["This chooses how the guide picks your steps. On, it follows a fixed route written for your race and class from level 1 to 60: every quest to pick up, do and hand in, in an order that wastes little travel. Off, it plans as you play, from the quests in your log and the zones that suit your level. You can switch at any time. Your quests are never lost."]
local FIND_TIP = L["Use this when the optimised route seems stuck or asks for something that no longer fits. It forgets which part it thought you were on and works your place out again from your level, the quests you have done and the quests in your log. Quests you have done are never asked for again, and the flight paths and inns you visited stay visited."]

local function zoneName(db, mapID)
  return ns.Util.mapName(db, mapID, L["Zone"])
end

-- One "Ahead" line: "2. Orgrimmar — hand in 3 quests", "3. The Barrens — to level 17".
function GuideView.aheadLine(i, zone, name)
  return i .. ". " .. tostring(zone.dungeon and zone.name or name) .. " — " .. UI.Guide.aheadWhat(zone)
end

-- The "Training" text for `state` (pure but for the trainer's name): nil for a class the data
-- has no trainer for.
function GuideView.trainingText(db, state)
  local Training = ns.Training
  if not (Training and type(state) == "table" and type(state.level) == "number") then return nil end
  local t = Training.nearest(db, state)
  if not t then return nil end
  local due = Training.due(state)
  local T = ns.Tuning
  if not due then
    local level = math.max(state.level + 1, T.TRAIN_FIRST_LEVEL)
    level = level + (level - T.TRAIN_FIRST_LEVEL) % T.TRAIN_EVERY_LEVELS
    if level > #T.XP_TO_LEVEL + 1 then return L["Nothing to learn right now."] end
    return Locale.format("Nothing to learn right now. New skills come at level %d.", level)
  end
  return Locale.format("New skills wait since level %d. Nearest trainer: %s, %s.", due,
    ns.Util.name("npc", t.id, t.name), zoneName(db, t.mapID)), t
end

local function nowText(ctx)
  local G = UI.Guide
  if not G then return L["The guide is not available on this client."] end
  if not G.enabled() then return L["The guide is off. Turn it on to be led step by step."] end
  if G.paused() then return L["The guide is paused."] end
  local t = G.target()
  if not t then return L["Nothing to do right now."] end
  return tostring(t.label) .. " (" .. zoneName(ctx.db, t.mapID) .. ")", t
end

-- The optimised route (1.9.0, Engine/Guided.lua) for the page's state: whether the data has one,
-- whether it leads, and its place (Guided.scan) while it does.
local function fixedRoute(ctx)
  local G = ns.Guided
  if not (G and G.available(ctx.db)) then return false end
  local on = ns.Settings.get("fixedGuide") == true
  return true, on, on and type(ctx.state) == "table" and G.scan(ctx.db, ctx.state) or nil
end

-- The guide's steps from the current one on (1.12.0; the owner, 2026-12-13: a list like the quest
-- list's, each step with its number in a circle): the guide's target with why it comes now, the
-- rides and steps of its route after it, each with where it is and how many quests it serves,
-- then the zones expected after (Guide.aheadZones). n at most: { title, sub, place } each (place:
-- a map point to show, or nil). Empty while the guide is off, paused or has no target.
function GuideView.steps(n)
  local G, A, Model = UI.Guide, ns.Advisor, UI.Model
  local rows = {}
  if not (G and A and G.enabled() and not G.paused()) then return rows end
  local t = G.target()
  local last = A.last
  if not (t and last) then return rows end
  local db = A.db
  local function add(title, sub, place)
    if #rows < n then rows[#rows + 1] = { title = tostring(title), sub = sub, place = place } end
  end
  add(t.label, G.why() or zoneName(db, t.mapID), t)
  local plan = type(A.routePlan) == "function" and A.routePlan()
  if plan and not (UI.Journey and UI.Journey.running()) then
    local stop = G.trainStop()
    local leg = stop and 1 or 2
    while A.leg(plan, leg) do
      local ride = UI.Journey.targetOf(A.leg(plan, leg))
      add(ride.label, Locale.format("On the way to %s", zoneName(db, plan.mapID)), ride)
      leg = leg + 1
    end
    local route = Model.yourRoute(plan, last.state, db, n + 1)
    for i = (stop or A.leg(plan)) and 1 or 2, route and #route.steps or 0 do
      local s = route.steps[i]
      local open = 0
      for _, q in ipairs(s.quests or {}) do
        if not q.done then open = open + 1 end
      end
      add(s.line or s.words or s.title, zoneName(db, s.place.mapID) .. Style.SEP .. Locale.plural(open, "%d quests"),
        s.place)
    end
  end
  for _, z in ipairs(G.aheadZones(n)) do
    add(z.name, Locale.format("Coming up: %s", z.what), nil)
  end
  return rows
end

local ROW_H, BADGE_SIZE, TEXT_X = 36, 22, 30
local STEPS_MAX = ns.Settings.RANGES.sectionSteps.max
local STEP_TIP = L["Click to see this step on the map."]

-- One step row: its number in a round badge, what to do, and under it where or why.
local function buildRow(parent, i)
  local r = CreateFrame("Button", nil, parent)
  r:SetSize(W, ROW_H)
  r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(34 + (i - 1) * ROW_H))
  r.badge = r:CreateTexture(nil, "ARTWORK")
  r.badge:SetTexture(Style.STEP_BADGE)
  r.badge:SetSize(BADGE_SIZE, BADGE_SIZE)
  r.badge:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -2)
  r.number = Style.text(r, "GameFontNormalSmall", Style.GOLD, "CENTER")
  r.number:SetPoint("CENTER", r.badge, "CENTER", 0, 0)
  r.number:SetText(tostring(i))
  r.title = Style.text(r, "QuestFont", Style.INK)
  r.title:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -1)
  r.title:SetWidth(W - TEXT_X)
  r.title:SetWordWrap(false)
  r.sub = Style.text(r, "GameFontNormalSmall", Style.INK_SOFT)
  r.sub:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -18)
  r.sub:SetWidth(W - TEXT_X)
  r.sub:SetWordWrap(false)
  r:SetScript("OnClick", function(self)
    local p = self.place
    if p and UI.MapPulse then UI.MapPulse.show(p.mapID, p.x, p.y) end
  end)
  r:Hide()
  return r
end

local function refreshSteps()
  local n = ns.Settings.number("sectionSteps")
  local rows = GuideView.steps(n)
  for i = 1, STEPS_MAX do
    local r, row = view.rows[i], rows[i]
    r:SetShown(row ~= nil)
    if row then
      r.title:SetText(row.title)
      r.sub:SetText(row.sub or "")
      r.place = row.place
      -- the whole words (a row shows one line of each), then what a click does
      Style.tooltip(r, row.title, (row.sub or "") .. (row.place and ("\n\n" .. STEP_TIP) or ""))
    end
  end
  local note
  if #rows == 0 then
    note = L["No steps to show while the guide is off or paused, or has nothing to do."]
  elseif #rows < n and ns.Ahead and select(2, ns.Ahead.zones()) == false then
    note = L["Working out the way ahead…"]
  else
    note = L["The list follows you as you play. The settings choose how many steps it shows, from 3 to 10."]
  end
  view.stepsNote:ClearAllPoints()
  view.stepsNote:SetPoint("TOPLEFT", view.stepsHeading, "TOPLEFT", 0, -(34 + math.max(#rows, 1) * ROW_H + 4))
  view.stepsNote:SetText(note)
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
  view.heading = Style.heading(left, L["Advisor Leveling Guide"])
  view.heading:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -34)
  view.intro = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.intro:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -66)
  view.intro:SetWidth(W)
  view.intro:SetText(INTRO)
  view.toggle = Style.button(left, L["Guide: On"], 140)
  view.toggle:SetPoint("TOPLEFT", view.intro, "BOTTOMLEFT", 0, -10)
  view.toggle:SetScript("OnClick", function()
    local G = UI.Guide
    if not G then return end
    if G.enabled() and G.paused() then G.continue() else G.setEnabled(not G.enabled()) end
  end)

  -- the optimised route's switch (1.9.0) and, while it leads, the part the character is on
  view.fixed = Style.button(left, L["Optimised route: Off"], 190)
  view.fixed:SetPoint("LEFT", view.toggle, "RIGHT", 8, 0)
  view.fixed:SetScript("OnClick", function()
    ns.Settings.set("fixedGuide", ns.Settings.get("fixedGuide") ~= true)
  end)
  Style.tooltip(view.fixed, L["Optimised route"], OPTIMISED_TIP)
  view.fixedNote = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.fixedNote:SetPoint("TOPLEFT", view.toggle, "BOTTOMLEFT", 0, -8)
  view.fixedNote:SetWidth(W)

  view.nowHeading = Style.heading(left, L["Now"])
  view.nowHeading:SetPoint("TOPLEFT", view.fixedNote, "BOTTOMLEFT", 0, -12)
  view.now = Style.text(left, "QuestFont", Style.INK)
  view.now:SetPoint("TOPLEFT", view.nowHeading, "BOTTOMLEFT", 0, -10)
  view.now:SetWidth(W)
  -- why this step comes now (1.12.0)
  view.why = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.why:SetPoint("TOPLEFT", view.now, "BOTTOMLEFT", 0, -4)
  view.why:SetWidth(W)
  view.nowMap = Style.button(left, L["Show on Map"], 120)
  view.nowMap:SetPoint("TOPLEFT", view.why, "BOTTOMLEFT", 0, -8)
  view.nowMap:SetScript("OnClick", function(self)
    local p = self.place
    if p and UI.MapPulse then UI.MapPulse.show(p.mapID, p.x, p.y) end
  end)
  Style.tooltip(view.nowMap, nil, L["Opens the world map and rings the place of your next step."])

  view.trainHeading = Style.heading(left, L["Training"])
  view.trainHeading:SetPoint("TOPLEFT", view.nowMap, "BOTTOMLEFT", 0, -16)
  view.train = Style.text(left, "QuestFont", Style.INK)
  view.train:SetPoint("TOPLEFT", view.trainHeading, "BOTTOMLEFT", 0, -10)
  view.train:SetWidth(W)
  view.trainMap = Style.button(left, L["Show on Map"], 120)
  view.trainMap:SetPoint("TOPLEFT", view.train, "BOTTOMLEFT", 0, -8)
  view.trainMap:SetScript("OnClick", function(self)
    local p = self.place
    if p and UI.MapPulse then UI.MapPulse.show(p.mapID, p.x, p.y) end
  end)
  Style.tooltip(view.trainMap, nil, L["Opens the world map and rings your nearest class trainer."])

  -- the help page (1.12.0): what each switch and button does, in full sentences
  view.help = Style.button(left, L["How the guide works"], 190)
  view.help:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 0, 0)
  view.help:SetScript("OnClick", function() UI.show({ kind = "guideHelp" }) end)
  Style.tooltip(view.help, L["How the guide works"], L["Explains the guide, the optimised route, the Elite quests and Dungeons boxes at the bottom of this book, and the buttons that plan your route again."])

  view.stepsHeading = Style.heading(right, L["Your next steps"])
  view.stepsHeading:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  view.rows = {}
  for i = 1, STEPS_MAX do view.rows[i] = buildRow(right, i) end
  view.stepsNote = Style.text(right, "GameFontNormalSmall", Style.INK_SOFT)
  view.stepsNote:SetWidth(W)

  view.restart = Style.button(right, L["Find my place on the route"], 200)
  view.restart:SetPoint("TOPLEFT", view.stepsNote, "BOTTOMLEFT", 0, -10)
  view.restart:SetScript("OnClick", function()
    if ns.Advisor.guidedRestart then ns.Advisor.guidedRestart() end
  end)
  Style.tooltip(view.restart, L["Find my place on the route"], FIND_TIP)

  view.skipDungeon = Style.button(right, L["Skip this dungeon"], 200)
  view.skipDungeon:SetPoint("TOPLEFT", view.restart, "BOTTOMLEFT", 0, -8)
  view.skipDungeon:SetScript("OnClick", function()
    if ns.Advisor.guidedSkipDungeon then ns.Advisor.guidedSkipDungeon() end
  end)
  Style.tooltip(view.skipDungeon, L["Skip this dungeon"], L["Leaves this dungeon out: the optimised route goes on with your next zone. The dungeon's quests you carry stay in your log."])

  local function redraw()
    if UI.isShown() and UI.current().kind == "guide" then UI.refresh() end
  end
  ns.Settings.onChange(function(key)
    if key == "fixedGuide" or key == "sectionSteps" then redraw() end
  end)
  if ns.Ahead then ns.Ahead.onChange(redraw) end
  if UI.Guide then UI.Guide.onChange(redraw) end
  return left, right
end

local function update(_, ctx)
  local G = UI.Guide
  view.toggle:SetShown(G ~= nil)
  if G then
    view.toggle:SetText(G.label())
    Style.tooltip(view.toggle, G.toggleTip())
  end
  local has, fixed, place = fixedRoute(ctx)
  view.fixed:SetShown(has)
  view.fixed:SetText(fixed and L["Optimised route: On"] or L["Optimised route: Off"])
  local note = ""
  if fixed and place then
    if place.finished then
      note = L["The optimised route has nothing left for this character."]
    elseif place.dungeon then
      local d = ctx.db:dungeon(place.dungeon)
      note = Locale.format("Preparing a dungeon: %s", tostring(d and d.name or place.dungeon))
    elseif place.hold then
      note = Locale.format("Finishing the quests you carry in this zone, then: %s", tostring(place.part and place.part.name))
    elseif place.closing then
      note = Locale.format("Finishing the other quests you carry, then: %s", tostring(place.part and place.part.name))
    elseif place.fill then
      note = Locale.format("Other quests until level %d, then: %s", place.fill, tostring(place.part and place.part.name))
    else
      note = Locale.format("Following: %s", tostring((place.label or place.part) and (place.label or place.part).name))
    end
    note = note .. "\n" .. L["Route order: Questfarer by ORF Studio (GPL-3.0)."]
  elseif has then
    note = L["The guide plans as you play, from your quests and your level."]
  end
  view.fixedNote:SetText(note)
  view.restart:SetShown(fixed == true)
  view.skipDungeon:SetShown(fixed == true and place ~= nil and place.dungeon ~= nil)
  local text, target = nowText(ctx)
  view.now:SetText(text)
  view.why:SetText(target and G and G.why() or "")
  view.nowMap.place = target
  view.nowMap:SetShown(target ~= nil)
  local training, trainer = GuideView.trainingText(ctx.db, ctx.state)
  view.trainHeading:SetShown(training ~= nil)
  view.trainHeading.rule:SetShown(training ~= nil)
  view.train:SetText(training or "")
  view.trainMap.place = trainer
  view.trainMap:SetShown(trainer ~= nil)
  refreshSteps()
end

GuideView.view = view -- for the tests

function GuideView.title()
  return L["Advisor Leveling Guide"]
end

-- Opens the page (the main page's "Leveling Guide" button).
function GuideView.open()
  UI.show({ kind = "guide" })
end

UI.registerView("guide", { build = build, update = update, title = GuideView.title })

---------------------------------------------------------------------------
-- The help page (1.12.0; the owner, 2026-12-13: the switches and the footer's boxes had no
-- explanation a player would find, and "Recalculate route" was unclear). Plain, full sentences:
-- what each thing is, what it changes and when to use it.
---------------------------------------------------------------------------
local function help()
  local G = UI.Guide or {}
  return {
    { -- the left page
      { L["Guide: On / Off"], G.SWITCH_TIP },
      { L["Optimised route"], OPTIMISED_TIP },
      { L["Recalculate route"], G.BEST_TIP },
      { L["Resume leveling guide"],
        L["The guide pauses when you remove its waypoint or track a quest yourself, and steps aside while you hand in finished quests. Resume leveling guide brings it back to your next leveling step."] },
    },
    { -- the right page
      { L["Elite quests"], ns.Settings.tip("elite") },
      { L["Dungeons"], ns.Settings.tip("dungeons") },
      { L["Find my place on the route"], FIND_TIP },
    },
  }
end

local function buildHelp(leftParent, rightParent)
  local pages, HELP = {}, help()
  for side, parent in ipairs({ leftParent, rightParent }) do
    local page = CreateFrame("Frame", nil, parent)
    page:SetAllPoints(parent)
    pages[side] = page
    local anchor, gap
    if side == 1 then
      local back = Style.button(page, L["Back"], 80)
      back:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
      back:SetScript("OnClick", function() UI.back() end)
      Style.tooltip(back, L["Back"], L["Goes back to the page you came from."])
      anchor, gap = back, -12
    else
      -- where the two boxes are: they are easy to miss
      local where = Style.text(page, "GameFontNormalSmall", Style.INK_SOFT)
      where:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
      where:SetWidth(W)
      where:SetText(L["Elite quests and Dungeons are the two boxes at the bottom left of this book."])
      anchor, gap = where, -12
    end
    for _, item in ipairs(HELP[side]) do
      local title = Style.text(page, "QuestFont", Style.INK)
      title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, gap)
      title:SetWidth(W)
      title:SetText(item[1])
      local text = Style.text(page, "GameFontNormalSmall", Style.INK_SOFT)
      text:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
      text:SetWidth(W)
      text:SetWordWrap(true)
      text:SetText(item[2] or "")
      anchor, gap = text, -14
    end
  end
  return pages[1], pages[2]
end

UI.registerView("guideHelp", { build = buildHelp, update = function() end,
  title = function() return L["How the guide works"] end })
