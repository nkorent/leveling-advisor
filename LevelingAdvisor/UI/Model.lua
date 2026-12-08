local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Model = ns.UI.Model or {}
local Model = ns.UI.Model
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- Pure view models for the book. No widgets, no client calls but the names: quest,
-- NPC and zone names are the client's (UI/Names.lua through Util.name and QuestInfo),
-- the data's until the game has them; on an English client always the data's. The cards'
-- estimates (1.1.0, estimatesFor) route through the engine and refine through the scheduler.
local gameName = ns.Util.name
local EMPTY = {}

local function statsLine(questCount, xp, chains)
  local s = Locale.plural(questCount or 0, "%d quests for you") .. Style.SEP .. Locale.format("~%s XP", Style.number(xp or 0))
  if (chains or 0) > 0 then s = s .. Style.SEP .. Locale.plural(chains, "%d chains") end
  return s
end

-- A zone card's reason. One that names a transport to the zone ("Alternative — boat to
-- <zone>") names it in the client's language.
local function zoneReason(z, name)
  local ZS = ns.ZoneScore
  if type(ZS) == "table" and type(ZS.reasonNamed) == "function" then return ZS.reasonNamed(z, name) end
  return z.reason
end

-- The estimate line of a card (1.1.0): "~50 min · level 31 (60%) at the end" from Estimate's
-- seconds, level and frac, or nil without numbers (no estimate).
local function estimateLine(seconds, level, frac)
  if type(seconds) ~= "number" or type(level) ~= "number" or type(frac) ~= "number" then return nil end
  local min = math.max(1, math.floor(seconds / 60 + 0.5))
  local time = min < 60 and Locale.format("~%d min", min) or Locale.format("~%d h %d min", math.floor(min / 60), min % 60)
  return time .. Style.SEP .. Locale.format("level %d (%d%%) at the end", level, math.min(99, math.floor(frac * 100 + 1e-9)))
end

-- The estimates of one recommendation: { zones = { [mapID] = line }, dungeon = line }, made on
-- the first ask and kept as long as the recommendation lives (a weak cache keyed on it), so a
-- refresh draws them without routing again. A zone's line is its route replayed (Estimate.zone
-- with opts.steps), plus the trip there when the player stands elsewhere (tripSeconds):
--   * the zone the guide's route is on (Advisor.routePlan, for this recommendation): its plan's
--     open steps, made again whenever the plan's steps change (its optimizer's order swapped in:
--     Advisor.onPlan draws the book again);
--   * every other zone: its greedy route at once, then the optimizer's order (Route.forZone's
--     sliced job, as a plan's route has) in slices through the scheduler; the line is made again
--     with it, and the main page is drawn again once the recommendation's last job is done
--     (refine). Greedy alone overstates the time by about a quarter (1.1.0 ruling).
-- Routing waits out a fight (the book draws the main page again at its end). Fail-soft: without
-- ns.Estimate (an update applied with a /reload only) or when it errors, a card has no line.
local estimates = setmetatable({}, { __mode = "k" })
local NO_ESTIMATES = { zones = EMPTY }
local refining -- the recommendation whose jobs are queued: a newer one's estimates drop them

-- The seconds of the trip from where the player stands to `first` (a route's first step) when
-- they are elsewhere: Journey.legs' (the way the route's legs lead to its next zone, Core/
-- PlanLegs.lua). 0 in the zone, or with no way known there.
local function tripSeconds(db, state, mapID, first, travel)
  local J = ns.Journey
  if state.mapID == mapID or type(J) ~= "table" then return 0 end
  local ok, legs, seconds = pcall(J.legs, db, state, state, first, travel)
  return ok and type(legs) == "table" and tonumber(seconds) or 0
end

-- The line of a zone route's `steps`, or nil (no step, or an Estimate that errors).
local function routeLine(db, state, mapID, candidates, steps, travel)
  if type(steps) ~= "table" or steps[1] == nil then return nil end
  local opts = { steps = steps, speed = travel.speed, startSeconds = tripSeconds(db, state, mapID, steps[1], travel) }
  local ok, seconds, _, level, frac = pcall(ns.Estimate.zone, db, state, mapID, candidates, opts)
  return ok and estimateLine(seconds, level, frac) or nil
end

-- The open steps of a plan (Model.openActions: the actions neither done nor ruled out), in order.
local function openSteps(plan, state, db)
  local out = {}
  for _, step in ipairs(plan.steps) do
    local actions = Model.openActions(step, state, db)
    if actions[1] then out[#out + 1] = { mapID = step.mapID, x = step.x, y = step.y, actions = actions } end
  end
  return out
end

-- Queues the optimizer jobs of `jobs` ({ mapID, job } each) for rec's cached lines: one slice a
-- frame (Core/Scheduler.lua), the line made again with each finished order (not the plan's zone:
-- its own line follows its plan), then the main page drawn again once, after the last.
local function refine(rec, cached, jobs, line)
  local S, left = ns.Advisor.scheduler, #jobs
  for _, j in ipairs(jobs) do
    pcall(S.addJob, S, function()
      if refining ~= rec then return true end
      local ok, done = pcall(j.job.run)
      if ok and not done then return false end
      if ok and cached.planZone ~= j.mapID then cached.zones[j.mapID] = line(j.mapID, j.job.result) or cached.zones[j.mapID] end
      left = left - 1
      local UI = ns.UI
      if left == 0 and UI.isShown() and (UI.current() or EMPTY).kind == "main" then UI.refresh() end
      if not ok then error(done, 0) end -- the optimizer broke: the greedy line stays, reported once
      return true
    end)
  end
end

local function estimatesFor(rec, state, db)
  local E = ns.Estimate
  if type(E) ~= "table" or not db then return NO_ESTIMATES end
  local cached = estimates[rec]
  if not cached then
    cached = { zones = {} }
    estimates[rec] = cached
    if rec.dungeon then
      -- its quests' XP as the card counts it, plus the kills (Estimate.dungeon)
      local ok, seconds, _, level, frac = pcall(E.dungeon, db, state, rec.dungeon.key, rec.dungeon.xp)
      if ok then cached.dungeon = estimateLine(seconds, level, frac) end
    end
  end
  if ns.Util.inCombat() then return cached end
  local A, travel, candidates = ns.Advisor, nil, nil
  local plan = A.last and A.last.rec == rec and ns.Util.call(A.routePlan) or nil
  -- the line of a route in mapID; what the character knows of travel and the candidates read once
  local function line(mapID, steps)
    local TM = ns.TravelMemory
    travel = travel or (TM and ns.Util.call(TM.opts, db)) or EMPTY
    candidates = candidates or ns.Engine.candidates(db, state, rec)
    return routeLine(db, state, mapID, candidates, steps, travel)
  end
  if plan and plan.steps ~= cached.planSteps then
    for _, z in ipairs(rec.zones or EMPTY) do
      if z.mapID == plan.mapID then
        cached.planZone, cached.planSteps = plan.mapID, plan.steps
        cached.zones[plan.mapID] = line(plan.mapID, openSteps(plan, state, db))
      end
    end
  end
  if cached.routed then return cached end
  cached.routed, refining = true, rec
  local S, jobs = A.scheduler, {}
  local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
  for _, z in ipairs(rec.zones or EMPTY) do
    if z.mapID ~= cached.planZone then
      -- the greedy route and its optimizer's job, with the recommended dungeon's pickups as a
      -- plan's (Engine.route); without the scheduler the greedy route alone
      candidates = candidates or ns.Engine.candidates(db, state, rec)
      local ok, steps, job = pcall(ns.Route.forZone, db, state, z.mapID, candidates,
        { dungeonKey = rec.dungeon and rec.dungeon.key, clock = clock, sliced = true, improve = S ~= nil })
      if ok then cached.zones[z.mapID] = line(z.mapID, steps) end
      if ok and job then jobs[#jobs + 1] = { mapID = z.mapID, job = job } end
    end
  end
  if jobs[1] then refine(rec, cached, jobs, line) end
  return cached
end

-- The character line, up to three zone cards and the dungeon card of the main
-- page's left side. `info` is UI.playerInfo(): { name, race, className,
-- rested, zoneName }.
function Model.left(rec, state, db, info)
  rec, state, info = rec or {}, state or {}, info or {}
  local zone = db and db:zone(state.mapID)
  local zoneName = type(zone) == "table" and zone.name and gameName("zone", state.mapID, zone.name) or info.zoneName

  local who = {}
  if info.name then who[#who + 1] = info.name end
  local kind = {}
  if info.race then kind[#kind + 1] = info.race end
  if info.className then kind[#kind + 1] = info.className end
  if #kind > 0 then who[#who + 1] = table.concat(kind, " ") end
  if zoneName then who[#who + 1] = zoneName end

  local xp, xpMax = tonumber(state.xp) or 0, tonumber(state.xpMax) or 0
  local right = Locale.format("Level %s", tostring(state.level or "?"))
  if xpMax > 0 then right = right .. Style.SEP .. Locale.format("%d%%", math.floor(xp / xpMax * 100)) end

  local left = {
    char = { left = table.concat(who, Style.SEP), right = right, xp = xp, xpMax = xpMax, rested = tonumber(info.rested) or 0 },
    zones = {},
  }
  local est = ns.Util.safe(estimatesFor, rec, state, db) or NO_ESTIMATES
  for i, z in ipairs(rec.zones or {}) do
    local name = gameName("zone", z.mapID, z.name)
    left.zones[i] = {
      mapID = z.mapID, name = name, levels = Style.levels(z.minLevel, z.maxLevel),
      stats = statsLine(z.questCount, z.xp, z.chains), reason = zoneReason(z, name), isHere = z.isHere and true or false,
      estimate = est.zones[z.mapID],
    }
  end
  local d = rec.dungeon
  if d then
    left.dungeon = {
      key = d.key, name = d.name, levels = Style.levels(d.minLevel, d.maxLevel),
      group = Locale.plural(d.groupSize or 5, "%d players"),
      stats = statsLine(d.questCount, d.xp, 0), reason = d.reason,
      artMapID = d.entrance and d.entrance.mapID, estimate = est.dungeon,
    }
  end
  return left
end

local EMPTY_TEXT = L["Nothing to do right here. Pick one of the recommended zones."]

-- The list heights that hold text, px at text size 1 (Style.fit grows them with it): a quest
-- row (UI/QuestRow.lua draws it), and a route step's title row, each of its quest lines and its
-- sub line (UI/RouteView.lua draws them).
Model.ROW_H = 44
Model.STEP_HEAD_H, Model.STEP_LINE_H, Model.STEP_SUB_H = 30, 18, 18

-- Height of a route step element with its quest lines, at the text size.
function Model.stepHeight(step)
  return Style.fit(Model.STEP_HEAD_H) + Style.fit(Model.STEP_LINE_H) * #step.quests + Style.fit(Model.STEP_SUB_H)
end

-- "Your route" first (`route`: Model.yourRoute, or nil): its header, then unless it is
-- collapsed its steps and "+M more steps".
local function routeElements(out, route, closed)
  out[#out + 1] = { kind = "header", key = "route", title = route.title, count = route.count,
    collapsed = closed, height = Style.fit(26) }
  if closed then return end
  for _, step in ipairs(route.steps) do
    out[#out + 1] = { kind = "step", step = step, mapID = route.mapID, height = Model.stepHeight(step) }
  end
  if route.more > 0 then
    out[#out + 1] = { kind = "more", text = Locale.plural(route.more, "+%d more steps"), mapID = route.mapID,
      height = Style.fit(26) }
  end
end

-- The right page's list elements: "Your route" when there is one (routeElements), then a
-- header per section, then its quest rows unless the section is collapsed (`collapsed[key]`).
-- A quest of a step "Your route" shows is not repeated below it: it is left
-- out of its section, and a section left without rows is left out. Collapsed
-- (`collapsed.route`), the route shows no step and the sections keep every row.
-- The Later section is the other way round: closed unless `laterOpen` (the character's
-- `ui.laterOpen`). With no route and no recommended section (none at all, or only Later) the
-- list starts with a line that says so. Heights (26, 44, 40 px; a step's as on the zone page)
-- grow with the text size (Style.fit).
function Model.questList(rec, collapsed, laterOpen, route)
  collapsed = collapsed or {}
  local out = {}
  local recommended = 0
  local covered
  if route then
    recommended = 1
    local closed = collapsed.route and true or false
    if not closed then covered = route.quests end
    routeElements(out, route, closed)
  end
  for _, s in ipairs(rec and rec.sections or {}) do
    local rows = s.rows
    if covered then
      rows = {}
      for _, row in ipairs(s.rows) do
        if not covered[row.questID] then rows[#rows + 1] = row end
      end
    end
    if #rows > 0 or not covered then
      if s.key ~= "later" then recommended = recommended + 1 end
      local closed
      if s.key == "later" then closed = not laterOpen else closed = collapsed[s.key] and true or false end
      out[#out + 1] = { kind = "header", key = s.key, title = s.title, count = #rows,
        collapsed = closed, height = Style.fit(26) }
      if not closed then
        for _, row in ipairs(rows) do
          out[#out + 1] = { kind = "quest", row = row, sectionKey = s.key, height = Style.fit(Model.ROW_H) }
        end
      end
    end
  end
  if recommended == 0 then table.insert(out, 1, { kind = "text", text = EMPTY_TEXT, height = Style.fit(40) }) end
  return out
end

---------------------------------------------------------------------------
-- The zone route (page left of the zone view).
---------------------------------------------------------------------------
local WHAT = { pickup = L["pick up"], objective = L["objectives"], turnin = L["turn in"] }
local DROPPED = L["no longer available"]
local KIND_ORDER = { "pickup", "objective", "turnin" }

-- "Pick up 2" and the like: one part of a step's line.
local function subPart(kind, n)
  if kind == "pickup" then return Locale.format("Pick up %d", n) end
  if kind == "objective" then return Locale.format("Objectives %d", n) end
  return Locale.format("Turn in %d", n)
end

-- index: an objective action's objective index (a step action's third element), or nil.
local function actionDone(id, kind, state, index)
  local A = ns.Advisor
  return A and A.actionDone and A.actionDone(id, kind, state, index) or false
end

-- The yellow "!" only for a quest the player can pick up now; a later
-- chain step, a "soon" quest or anything else not eligible gets the grey one.
local function canPickUp(db, id, state)
  local A = ns.Advisor
  return type(A) == "table" and type(A.canPickUp) == "function" and A.canPickUp(db, id, state) == true
end

-- A planned quest ruled out since the plan was made.
local function questDropped(db, id, state)
  local A = ns.Advisor
  return type(A) == "table" and type(A.questDropped) == "function" and A.questDropped(db, id, state) == true
end

local function liveState(id, state, db)
  local log = type(state.log) == "table" and state.log[id] or nil
  if type(state.completed) == "table" and state.completed[id] then return "done" end
  if type(log) == "table" and log.complete then return "complete" end
  if log then return "progress" end
  if not canPickUp(db, id, state) then return "unavailable" end
  return "available"
end

local function stepTitle(step, db, zoneName)
  local coords = Style.coords(step.x, step.y)
  local npcName
  for _, a in ipairs(step.actions or {}) do
    if not npcName and (a[2] == "pickup" or a[2] == "turnin") then
      local q = db and db:quest(a[1])
      local place = type(q) == "table" and (a[2] == "pickup" and q.giver or q.turnIn) or nil
      npcName = ns.UI.QuestInfo.npcName(db, place)
    end
  end
  if npcName then return npcName end
  if (step.counts and (step.counts.pickup or 0) + (step.counts.turnin or 0) or 0) == 0 then
    return Locale.format("Objectives near %s", coords)
  end
  return zoneName .. " " .. coords
end

local function stepSub(step)
  local parts = {}
  for _, kind in ipairs(KIND_ORDER) do
    local n = step.counts and step.counts[kind] or 0
    if n > 0 then parts[#parts + 1] = subPart(kind, n) end
  end
  if (step.xp or 0) > 0 then parts[#parts + 1] = Locale.format("~%s XP", Style.number(step.xp)) end
  return table.concat(parts, Style.SEP)
end

local function copyActions(list)
  local out = {}
  for _, a in ipairs(list or {}) do out[#out + 1] = { a[1], a[2], a[3] } end
  return out
end

-- plan: Advisor.plan(mapID); nil for a nil plan. The model: steps, current, header, progress
-- and zoneName (the zone's name, the client's).
function Model.route(plan, state, db, selectedID)
  if type(plan) ~= "table" then return nil end
  state = state or {}
  local zone = db and db:zone(plan.mapID)
  local zoneName = type(zone) == "table" and zone.name and gameName("zone", plan.mapID, zone.name) or L["Zone"]
  local out = { steps = {}, zoneName = zoneName }
  local leftQuests = {}
  local current
  for i, step in ipairs(plan.steps or {}) do
    local quests, byID = {}, {}
    local stepDone = true
    for _, a in ipairs(step.actions or {}) do
      local id, kind, index = a[1], a[2], a[3]
      local line = byID[id]
      if not line then
        local q = db and db:quest(id)
        line = { questID = id, name = type(q) == "table" and q.name and gameName("quest", id, q.name)
            or Locale.format("Quest %s", tostring(id)),
          kinds = {}, state = liveState(id, state, db), done = true, selected = id == selectedID,
          dropped = questDropped(db, id, state) }
        byID[id] = line
        quests[#quests + 1] = line
      end
      line.kinds[kind] = true
      -- a ruled-out quest neither blocks its step nor counts as left: the
      -- route can still finish (the plan is rebuilt after combat)
      if not actionDone(id, kind, state, index) and not line.dropped then
        line.done = false
        stepDone = false
        leftQuests[id] = true
      end
    end
    for _, line in ipairs(quests) do
      local w = {}
      for _, k in ipairs(KIND_ORDER) do
        if line.kinds[k] then w[#w + 1] = WHAT[k] end
      end
      line.what = line.dropped and DROPPED or table.concat(w, ", ")
      line.kinds = nil
    end
    if not stepDone and not current then current = i end
    out.steps[i] = { index = i, title = stepTitle(step, db, zoneName), sub = stepSub(step),
      done = stepDone, current = false, quests = quests,
      place = { mapID = step.mapID, x = step.x, y = step.y },
      actions = copyActions(step.actions) }
  end
  if current then out.steps[current].current = true end
  out.current = current
  local n = 0
  for _ in pairs(leftQuests) do n = n + 1 end
  local levels = type(zone) == "table" and zone.minLevel and zone.maxLevel
    and Style.levels(zone.minLevel, zone.maxLevel) or nil
  out.header = zoneName .. (levels and (Style.SEP .. levels) or "") .. Style.SEP .. Locale.plural(n, "%d quests left")
  if #out.steps == 0 then
    out.progress = L["Nothing to do here right now."]
  elseif current then
    out.progress = Locale.format("Your route · step %d of %d", current, #out.steps)
  else
    out.progress = L["Your route is done."]
  end
  return out
end

---------------------------------------------------------------------------
-- "Your route": the main page's first section.
---------------------------------------------------------------------------
-- A plan step's actions that are neither done nor ruled out, in order, as
-- { questID, kind, objectiveIndex }: the guide's target is the current step's first
-- (UI/Guide.lua reads them here too).
function Model.openActions(step, state, db)
  local out = {}
  for _, a in ipairs(type(step) == "table" and step.actions or {}) do
    if not actionDone(a[1], a[2], state, a[3]) and not questDropped(db, a[1], state) then
      out[#out + 1] = { a[1], a[2], a[3] }
    end
  end
  return out
end

-- The steps "Your route" shows of a route model (Model.route): the open steps from the
-- current one, the first `limit` of them (the book's Tuning.ROUTE_SHOWN_STEPS without one), and
-- how many open steps follow them. Each keeps its plan number (`index`, the disc number). The
-- quest giver ribbon reads them too (UI/GiverRibbon.lua).
function Model.shownSteps(route, limit)
  local shown, more = {}, 0
  if not (type(route) == "table" and route.current) then return shown, more end
  limit = limit or ns.Tuning.ROUTE_SHOWN_STEPS
  for i = route.current, #route.steps do
    local step = route.steps[i]
    if not step.done then
      if #shown < limit then shown[#shown + 1] = step else more = more + 1 end
    end
  end
  return shown, more
end

-- A step's open actions in the task box's words: the box's first line (the compact `words` when it has them: "Pick up 3 quests from X"; "Talk to Sentinel
-- Shaya", "Kill Young Panther"; an objective step's is that objective's). nil when the box has
-- nothing better than "Go to the waypoint" (its fallback: no usable data). The Leveling Advisor
-- section words a Turn-in journey's next stops with it too. The second value is the box's model
-- it read them from (nil when it made none): the compass takes its title when the words are nil.
local function boxModel(actions, state, db, liveFor)
  local first = actions[1]
  local TB = ns.UI.TaskBox
  if not (first and type(TB) == "table" and type(TB.model) == "function") then return nil end
  local m = TB.model({ actions = actions, objectiveIndex = first[3] }, db, state, liveFor, gameName)
  return type(m) == "table" and m or nil
end

local function boxWords(actions, state, db)
  local m = boxModel(actions, state, db)
  if not m then return nil end
  if m.fallback or type(m.lines) ~= "table" then return nil, m end
  local line = m.lines[1]
  local text = m.words or (type(line) == "table" and line.text)
  if type(text) ~= "string" or text == "" then return nil, m end
  return text, m
end
Model.boxWords = boxWords

-- Adds text to the list of words unless it is empty or already there.
local function addWords(parts, text)
  if type(text) ~= "string" or text == "" then return end
  for _, p in ipairs(parts) do
    if p == text then return end
  end
  parts[#parts + 1] = text
end

-- A step's open actions as the one line "Next:" shows (0.9.0 Task 4b): each thing to do in the
-- task box's words, joined with " + " ("Kill Young Panther + Kill Shadowmaw Panther"). " + " is
-- the same in every language (a sign with the spaces a line of words needs), so it is no
-- string to translate. A thing is an objective action (its own objective's words; all of the
-- quest's objectives when the action names none), or the open actions of one other kind (the
-- box groups them: "Pick up 3 quests from X"). Returns the first thing's words (what boxWords
-- gives the step: nil when it has none) and the joined line (nil with one thing only).
local function stepWords(open, state, db)
  local parts, seenKind, firstWords = {}, {}, nil
  for i, a in ipairs(open) do
    local kind, unit = a[2], nil
    if kind == "objective" then
      unit = { a }
    elseif not seenKind[kind] then
      seenKind[kind] = true
      unit = {}
      for j = i, #open do
        if open[j][2] == kind then unit[#unit + 1] = open[j] end
      end
    end
    local m = unit and boxModel(unit, state, db)
    if m and not m.fallback and type(m.lines) == "table" then
      if kind == "objective" and a[3] == nil then
        for _, line in ipairs(m.lines) do addWords(parts, line.text) end
      else
        addWords(parts, m.words or (m.lines[1] and m.lines[1].text))
      end
    end
    if i == 1 then firstWords = parts[1] end
  end
  return firstWords, #parts > 1 and table.concat(parts, " + ") or nil
end

-- A step's open actions as rows, one per quest, in the order they come (1.4.0, the owner: the
-- "Next:" lines were hard to read; "sto je quest, koji itemi"). A row: { questID, words, named,
-- count, itemID }. words: the quest's things to do in the task box's words, joined with " + " (its
-- pickups and its turn-in as the box words them, naming the quest; each objective's own line).
-- named: the words name the quest (a pickup or a turn-in only); else the section puts the quest's
-- name first. count: the first objective's count ("3/7", nil without one; the quest log's live count
-- with liveFor, QuestInfo.liveObjectives, 1.6.2, else the data's need); itemID: the item its
-- first item objective asks for (nil without one). A quest the box has no words for is left out.
function Model.stepRows(open, state, db, liveFor)
  local rows, byQuest, order = {}, {}, {}
  for _, a in ipairs(type(open) == "table" and open or {}) do
    local list = byQuest[a[1]]
    if not list then
      list = {}
      byQuest[a[1]] = list
      order[#order + 1] = a[1]
    end
    list[#list + 1] = a
  end
  for _, id in ipairs(order) do
    local acts, parts, seenKind = byQuest[id], {}, {}
    local named, count, itemID, objective = true, nil, nil, false
    local q = type(db) == "table" and db:quest(id) or nil
    for i, a in ipairs(acts) do
      local kind, unit = a[2], nil
      if kind == "objective" then
        unit, objective = { a }, true
      elseif not seenKind[kind] then
        seenKind[kind] = true
        unit = {}
        for j = i, #acts do
          if acts[j][2] == kind then unit[#unit + 1] = acts[j] end
        end
      end
      local m = unit and boxModel(unit, state, db, liveFor)
      if m and not m.fallback and type(m.lines) == "table" then
        if kind == "objective" then
          local lines = a[3] == nil and m.lines or { m.lines[1] }
          for _, line in ipairs(lines) do
            addWords(parts, line.text)
            if count == nil and line.progress ~= nil then count = tostring(line.progress) end
            local o = type(q) == "table" and type(q.objectives) == "table" and line.objectiveIndex
              and q.objectives[line.objectiveIndex] or nil
            if itemID == nil and type(o) == "table" and o.kind == 3 then itemID = o.id end
          end
        else
          addWords(parts, m.words or (m.lines[1] and m.lines[1].text))
        end
      end
    end
    if objective then named = false end
    if parts[1] then
      rows[#rows + 1] = { questID = id, words = table.concat(parts, " + "), named = named, count = count,
        itemID = itemID }
    end
  end
  return rows
end

-- plan: the plan the route goes on with (Advisor.routePlan), the guide's (the same plan the guide
-- and the zone page read). The route's open steps from the current one: the first
-- Tuning.ROUTE_SHOWN_STEPS (or `limit`: the section shows more than the book) as the zone page's step models (Model.route; the first is the
-- guide's target), each with `words`, what to do there in the task box's words (nil without
-- them; an objective step is titled in them too, the Leveling Advisor section's "Next:" lines
-- read them; `line` joins the words of a step's several things to do, nil with one), `more` the open steps after them, `count` all open steps, `quests` every quest
-- with an open action in a shown step (the sections below leave those out). nil without an open
-- step: the section is hidden.
function Model.yourRoute(plan, state, db, limit)
  local route = Model.route(plan, state, db)
  if not (route and route.current) then return nil end
  state = state or {}
  local steps, more = Model.shownSteps(route, limit)
  local out = { mapID = plan.mapID, steps = steps, more = more, count = #steps + more, quests = {},
    title = Locale.format("Your route · %s", route.zoneName) }
  for _, step in ipairs(steps) do
    for _, q in ipairs(step.quests) do
      if not q.done then out.quests[q.questID] = true end
    end
    local open = Model.openActions(plan.steps[step.index], state, db)
    step.words, step.line = stepWords(open, state, db)
    if open[1] and open[1][2] == "objective" then step.title = step.words or step.title end
  end
  return out
end

-- The top recommended zone of a result (rec.zones[1], with its mapID), or nil. The route goes on
-- with its plan until its route runs out (Advisor.routePlan).
function Model.topZone(rec)
  local zones = type(rec) == "table" and rec.zones
  local top = type(zones) == "table" and zones[1]
  return type(top) == "table" and top.mapID ~= nil and top or nil
end

-- "Your route" of the advisor's result: Model.yourRoute of the plan the route goes on with
-- (Advisor.routePlan: the top zone's, or the next zone's once its route ran out; Advisor.plan
-- keeps one per zone and result, so this computes no route when the guide or the book has
-- planned already). The book's main page and the /advisor chat summary read it. nil without one.
function Model.topRoute(state, db)
  local A = ns.Advisor
  if not (db and A and A.routePlan) then return nil end
  return Model.yourRoute(A.routePlan(), state, db)
end

---------------------------------------------------------------------------
-- The dungeon page ("Before You Go" route).
---------------------------------------------------------------------------
-- d: rec.dungeon; nil without one. Quests come from the data's dungeon record. Without
-- pickups there is no "Before You Go" (header and progress nil): the entrance is the only step.
function Model.dungeon(d, state, db)
  if type(d) ~= "table" then return nil end
  state = state or {}
  local QI = ns.UI.QuestInfo
  local steps, done = {}, 0
  local current
  for i, p in ipairs(d.pickups or {}) do
    local q = db and db:quest(p.questID)
    local name = type(q) == "table" and q.name and gameName("quest", p.questID, q.name)
      or Locale.format("Quest %s", tostring(p.questID))
    local zone = QI.zoneName(db, p.mapID)
    local isDone = actionDone(p.questID, "pickup", state)
    local sub
    if isDone then
      sub = L["In your quest log"]
      done = done + 1
    else
      sub = type(q) == "table" and QI.npcName(db, q.giver) or L["Not picked up yet"]
    end
    if not isDone and not current then current = i end
    steps[i] = { index = i, title = zone and (zone .. " — " .. name) or name, sub = sub, done = isDone,
      current = false,
      quests = { { questID = p.questID, name = name, what = WHAT.pickup, state = liveState(p.questID, state, db),
        done = isDone } },
      place = { mapID = p.mapID, x = p.x, y = p.y } }
  end
  local e = d.entrance or {}
  local known = e.mapID ~= nil and type(e.x) == "number" and type(e.y) == "number"
  local coords = known and Style.coords(e.x, e.y) or L["Entrance unknown"]
  local zoneName = known and QI.zoneName(db, e.mapID) or nil
  local place = known and { mapID = e.mapID, x = e.x, y = e.y } or nil
  local n = #steps + 1
  steps[n] = { index = n, title = L["Dungeon entrance"] .. (zoneName and (" — " .. zoneName) or ""),
    sub = coords, done = false, current = current == nil, entrance = true, quests = {}, place = place }
  if current then steps[current].current = true end

  local entry = db and db:dungeon(d.key)
  local pickups = #(d.pickups or {})
  return {
    title = d.name,
    header = pickups > 0 and L["Before You Go · pick these up first"] or nil,
    progress = pickups > 0 and Locale.format("%d of %d done", done, pickups) or nil,
    steps = steps,
    info = {
      meta = Locale.format("Level %s@@a level range, 22–28", Style.levels(d.minLevel, d.maxLevel)) .. Style.SEP .. Locale.plural(d.groupSize or 5, "%d players")
        .. Style.SEP .. Locale.plural(d.questCount or 0, "%d quests") .. Style.SEP .. Locale.format("~%s XP from quests", Style.number(d.xp or 0)),
      why = d.reason,
      entrance = (zoneName and (zoneName .. " ") or "") .. coords,
      place = place,
    },
    quests = type(entry) == "table" and entry.quests or {},
  }
end
