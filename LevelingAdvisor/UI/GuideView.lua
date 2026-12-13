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
--   * left: what it is, the switch, "Now" (the guide's target in the section's words and where it
--     is) and "Training" (whether new skills wait and where the nearest trainer is);
--   * right: "Ahead", the zones it expects to lead through next (Core/Ahead.lua), each with the
--     level reached there or what an errand is for.
-- Worked out from the character's state now, never from a recorded path (the owner chose the live
-- guide over fixed paths per race and class, 2026-12-09: docs playthrough-2026-12-09, section 5).
local view = {}
local W = Style.CONTENT_W
local AHEAD_ROWS = 5
local INTRO = L["The guide leads you step by step: where to go, what to pick up and do there, where to hand it in, which ride to take and when to visit your class trainer. Follow the waypoint and the Leveling Advisor section beside the quest tracker."]
local AHEAD_NOTE = L["An estimate from your quests and level now. It changes as you play: after a dungeon, a skipped quest or a level gained elsewhere."]

local function zoneName(db, mapID)
  return ns.Util.mapName(db, mapID, L["Zone"])
end

-- One "Ahead" line: "2. Orgrimmar — hand in 3 quests", "3. The Barrens — to level 17".
function GuideView.aheadLine(i, zone, name)
  local what
  if zone.dungeon then
    return i .. ". " .. tostring(zone.name) .. " — " .. Locale.format("dungeon run, around level %d", zone.level)
  elseif zone.errand then
    if zone.turnins > 0 then
      what = Locale.plural(zone.turnins, "hand in %d quests")
    else
      what = Locale.plural(zone.pickups, "pick up %d quests")
    end
  else
    what = Locale.format("to level %d", zone.level)
  end
  return i .. ". " .. tostring(name) .. " — " .. what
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

local function refreshAhead(ctx)
  local zones, done = nil, false
  local _, fixed, place = fixedRoute(ctx)
  if fixed and place then
    zones, done = ns.Guided.ahead(ctx.db, ctx.state, AHEAD_ROWS), true
  elseif ns.Ahead then
    zones, done = ns.Ahead.zones()
  end
  for i = 1, AHEAD_ROWS do
    local z = zones and zones[i]
    -- the last line may still grow (its zone is played on): shown once the forecast is finished
    local shown = z ~= nil and (done or i < #zones)
    view.ahead[i]:SetText(shown and GuideView.aheadLine(i, z, zoneName(ctx.db, z.mapID)) or "")
    view.ahead[i]:SetShown(shown)
  end
  local status
  if not zones then
    status = L["Not available yet."]
  elseif not done then
    status = L["Working out the way ahead…"]
  elseif #zones == 0 then
    status = L["No zones to recommend right now."]
  elseif fixed and place then
    status = L["The next parts of your optimised route."]
  else
    status = AHEAD_NOTE
  end
  view.aheadNote:SetText(status)
  view.restart:SetShown(fixed == true)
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
  Style.tooltip(view.fixed, L["Optimised route"], L["A fixed route for your race and class, step by step from level 1 to 60: every quest to pick up, do and hand in, in order. Click to turn it on or off. Off, the guide plans from your quests and level as you play."])
  view.fixedNote = Style.text(left, "QuestFont", Style.INK_SOFT)
  view.fixedNote:SetPoint("TOPLEFT", view.toggle, "BOTTOMLEFT", 0, -8)
  view.fixedNote:SetWidth(W)

  view.nowHeading = Style.heading(left, L["Now"])
  view.nowHeading:SetPoint("TOPLEFT", view.fixedNote, "BOTTOMLEFT", 0, -12)
  view.now = Style.text(left, "QuestFont", Style.INK)
  view.now:SetPoint("TOPLEFT", view.nowHeading, "BOTTOMLEFT", 0, -10)
  view.now:SetWidth(W)
  view.nowMap = Style.button(left, L["Show on Map"], 120)
  view.nowMap:SetPoint("TOPLEFT", view.now, "BOTTOMLEFT", 0, -8)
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

  view.aheadHeading = Style.heading(right, L["Ahead"])
  view.aheadHeading:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  view.ahead = {}
  for i = 1, AHEAD_ROWS do
    local fs = Style.text(right, "QuestFont", Style.INK)
    fs:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -(34 + (i - 1) * 24))
    fs:SetWidth(W)
    fs:SetWordWrap(false)
    view.ahead[i] = fs
  end
  view.aheadNote = Style.text(right, "QuestFont", Style.INK_SOFT)
  view.aheadNote:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -(34 + AHEAD_ROWS * 24 + 10))
  view.aheadNote:SetWidth(W)

  view.restart = Style.button(right, L["Start over from my level"], 200)
  view.restart:SetPoint("TOPLEFT", view.aheadNote, "BOTTOMLEFT", 0, -12)
  view.restart:SetScript("OnClick", function()
    if ns.Advisor.guidedRestart then ns.Advisor.guidedRestart() end
  end)
  Style.tooltip(view.restart, L["Start over from my level"], L["Forgets where you are on the optimised route and starts again at the part for your level. Quests you have done or carry are passed over."])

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
    if key == "fixedGuide" then redraw() end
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
  end
  view.fixedNote:SetText(note)
  view.skipDungeon:SetShown(fixed == true and place ~= nil and place.dungeon ~= nil)
  local text, target = nowText(ctx)
  view.now:SetText(text)
  view.nowMap.place = target
  view.nowMap:SetShown(target ~= nil)
  local training, trainer = GuideView.trainingText(ctx.db, ctx.state)
  view.trainHeading:SetShown(training ~= nil)
  view.trainHeading.rule:SetShown(training ~= nil)
  view.train:SetText(training or "")
  view.trainMap.place = trainer
  view.trainMap:SetShown(trainer ~= nil)
  refreshAhead(ctx)
end

function GuideView.title()
  return L["Advisor Leveling Guide"]
end

-- Opens the page (the main page's "Leveling Guide" button).
function GuideView.open()
  UI.show({ kind = "guide" })
end

UI.registerView("guide", { build = build, update = update, title = GuideView.title })
