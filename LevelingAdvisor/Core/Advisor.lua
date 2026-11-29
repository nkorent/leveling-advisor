local _, ns = ...

-- Glue between the adapter, the scheduler and the pure engine.
local Advisor = {}
ns.Advisor = Advisor

local listeners = {}
local windowShown = false
local mapShown = false
local inited = false

local inCombat = ns.Util.inCombat
local L, Locale = ns.L, ns.Locale

local function now()
  if type(debugprofilestop) == "function" then return debugprofilestop() end
  return nil
end

function Advisor.onUpdate(fn)
  listeners[#listeners + 1] = fn
end

function Advisor.isShown() return windowShown end

-- UI/Window.lua calls this when the book opens or closes.
function Advisor.setWindowShown(shown)
  windowShown = shown and true or false
  if windowShown and Advisor.scheduler then Advisor.scheduler:onShow() end
end

-- The world map counts like the window: computes are allowed while it is open
-- (UI/MapPins.lua calls this from the map's OnShow / OnHide).
function Advisor.setMapShown(shown)
  mapShown = shown and true or false
  if mapShown and Advisor.scheduler then Advisor.scheduler:onShow() end
end

local function computeAllowed() return windowShown or mapShown end

-- One frozen route plan per zone, shared by the zone page and the map pins.
local plans = {}
local progressPending = false -- the next result re-plans the top zone (Advisor.progressed)
local progressKeep -- the target that re-plan keeps when it may (Route.forZone's opts.keep)

-- The guide saw progress (UI/Guide.lua, at most once per Guide.PROGRESS_ASK_S, while the guide
-- runs or the book is open: the book's "Your route" reads the same plan), or was
-- resumed: the next result marks the top zone's plan for a re-plan, which builds it from the
-- player's current position with the remaining actions only. keep (optional):
-- the guide's current target { questID, kind, objectiveIndex }, kept as the first stop while
-- it is ready unless another stop is Tuning.ROUTE_SWITCH_GAIN times better.
function Advisor.progressed(keep)
  progressPending = true
  progressKeep = type(keep) == "table" and keep or nil
end

-- Marks the top zone's plan to be rebuilt; the mark holds until it is (in combat the plan
-- cannot be routed and stays as it is).
local function replanTop(last, keep)
  local zones = type(last.rec) == "table" and last.rec.zones
  local top = type(zones) == "table" and zones[1]
  local plan = type(top) == "table" and plans[top.mapID]
  if plan then
    plan.moved, plan.stale, plan.checked, plan.keep = true, true, last, keep
  end
end

function Advisor.compute()
  if not Advisor.db then return nil, "no-data" end
  Advisor.computes = (Advisor.computes or 0) + 1
  local api = Advisor.api or ns.Adapter.realApi()
  local t0 = now()
  local state = ns.Adapter.snapshot(api, ns.db, ns.chardb, Advisor.db)
  local rec = ns.Engine.compute(Advisor.db, state)
  local t1 = now()
  Advisor.last = { state = state, rec = rec, ms = (t0 and t1) and (t1 - t0) or nil }
  if progressPending then
    -- marked on the result (last.progressed): it has seen every progress asked about before it
    progressPending, Advisor.last.progressed = false, true
    replanTop(Advisor.last, progressKeep)
    progressKeep = nil
  end
  for i = 1, #listeners do ns.Util.safe(listeners[i], rec, Advisor.last) end
  return rec
end

-- keep (optional): the target to keep as the first stop (Advisor.progressed).
function Advisor.route(mapID, keep)
  if inCombat() then return nil end
  local last = Advisor.last
  if not (Advisor.db and last) then return nil end
  local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
  return ns.Engine.route(Advisor.db, last.state, mapID, last.rec, clock, keep)
end

-- Whether one route action is already done in `state` (pure; nil-safe). An objective
-- with its index (a step action's third element) is done once that objective is finished
-- (the log's per-objective progress) or its quest is complete; without the index only
-- with its quest (Eligibility.objectiveDone).
function Advisor.actionDone(questID, kind, state, objectiveIndex)
  if type(state) ~= "table" then return false end
  local completed, log = state.completed, state.log
  if type(completed) == "table" and completed[questID] then return true end
  if type(log) ~= "table" then return false end
  if kind == "pickup" then return log[questID] ~= nil end
  if kind == "objective" then return ns.Eligibility.objectiveDone(state, questID, objectiveIndex) end
  return false
end

-- Whether one route action looks done in the live quest log (C_QuestLog), which
-- moves before the next compute: a quest flagged completed is done; a pickup is
-- done once the quest is in the log, an objective once its objective is finished
-- (with the index; the client's list read as the snapshot reads it) or the quest is
-- complete, a turn-in only once flagged. Fail-soft: without the API nothing is done.
function Advisor.liveActionDone(questID, kind, objectiveIndex)
  local Q = C_QuestLog
  if type(Q) ~= "table" or questID == nil then return false end
  local call = ns.Util.call
  if call(Q.IsQuestFlaggedCompleted, questID) then return true end
  if kind == "pickup" then
    local i = call(Q.GetLogIndexForQuestID, questID)
    return type(i) == "number" and i > 0
  end
  if kind ~= "objective" then return false end
  if call(Q.IsComplete, questID) == true then return true end
  if objectiveIndex == nil then return false end
  local q = ns.Util.method(Advisor.db, "quest", questID)
  local progress = type(q) == "table"
    and ns.Adapter.objectiveProgress(q.objectives, call(Q.GetQuestObjectives, questID), objectiveIndex)
  local o = progress and progress[objectiveIndex]
  return type(o) == "table" and o.finished == true
end

local function check(db, questID, state)
  local E = ns.Eligibility
  if type(state) ~= "table" or type(E) ~= "table" or type(E.check) ~= "function" then return nil end
  local q = ns.Util.method(db, "quest", questID)
  if type(q) ~= "table" then return nil end
  local ok, result, reason = pcall(E.check, db, q, state)
  if not ok then return nil end
  return result, reason, q
end

-- Whether the player can pick the quest up right now (Eligibility "eligible").
-- The one rule for every "!" the addon shows (map pins, route lines): a later
-- chain step, a "soon" quest, a quest in the log or any doubt is not a pickup.
function Advisor.canPickUp(db, questID, state)
  return check(db, questID, state) == "eligible"
end

-- Whether a planned quest can no longer be done at all: not in the log, not
-- completed, and ruled out for good since the plan was made (an exclusive
-- branch taken, a blocker completed, a breadcrumb's target picked up,
-- ignored, ...). A chain step waiting for its prerequisite is not dropped,
-- unless that prerequisite is dropped itself.
local function dropped(db, questID, state, depth)
  if depth > 8 then return false end
  local completed, log = state.completed, state.log
  if (type(completed) == "table" and completed[questID]) or (type(log) == "table" and log[questID]) then
    return false
  end
  local result, reason, q = check(db, questID, state)
  if result == nil and reason == nil then return false end -- unknown: not ours to drop
  if result == "eligible" or result == "soon" then return false end
  if reason ~= "prereq" then return true end
  local prereq = q.prereq or {}
  for _, p in ipairs(prereq.all or {}) do
    if dropped(db, p, state, depth + 1) then return true end
  end
  local any = prereq.any or {}
  if #any == 0 then return false end
  for _, p in ipairs(any) do
    if not dropped(db, p, state, depth + 1) then return false end
  end
  return true
end

function Advisor.questDropped(db, questID, state)
  if type(state) ~= "table" then return false end
  return dropped(db, questID, state, 0)
end

-- Worked out once per result (its state and record do not change), kept on the result.
local function planKey(last)
  if last.planKey then return last.planKey end
  local state, rec = last.state or {}, last.rec or {}
  local settings = state.settings or {}
  -- the ignored set itself: ignoring one quest and unignoring another changes the plan
  local ignored = {}
  for id, on in pairs(type(state.ignored) == "table" and state.ignored or {}) do
    if on then ignored[#ignored + 1] = tostring(id) end
  end
  table.sort(ignored)
  last.planKey = table.concat({ tostring(state.level), tostring(settings.elite), tostring(settings.dungeons),
    table.concat(ignored, ","), rec.dungeon and rec.dungeon.key or "-" }, "|")
  return last.planKey
end

-- open: some action is neither done nor dropped. dropped: some open-looking
-- action belongs to a quest ruled out since the plan was made.
local function scan(plan, state, db)
  local open, anyDropped = false, false
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or {}) do
      if not Advisor.actionDone(a[1], a[2], state, a[3]) then
        if Advisor.questDropped(db, a[1], state) then anyDropped = true else open = true end
      end
    end
  end
  return open, anyDropped
end

-- plan = { mapID, steps, key }. Kept while the key matches, some step is
-- open, no planned quest was ruled out and no progress-driven result marked it
-- (`moved`, replanTop); replanned otherwise. In combat (or without a route) the
-- stale plan stays.
function Advisor.plan(mapID)
  local last = Advisor.last
  if not last then return nil end
  local plan = plans[mapID]
  if plan and plan.key == planKey(last) then
    -- checked once per advisor result; a stale plan is rebuilt once per
    -- result too, not on every call
    if plan.checked ~= last then
      local open, anyDropped = scan(plan, last.state, Advisor.db)
      plan.stale = plan.moved or anyDropped or (#plan.steps > 0 and not open)
      plan.checked = last
    end
    if not plan.stale or plan.last == last then return plan end
  end
  local steps = Advisor.route(mapID, plan and plan.moved and plan.keep or nil)
  if steps == nil then return plan end
  plan = { mapID = mapID, steps = steps, key = planKey(last), last = last }
  plan.checked = last
  plan.stale = false
  plans[mapID] = plan
  return plan
end

-- The zone's frozen plan for the current result when one was made already, else nil.
-- Never plans: for readers that must not compute (the quest giver ribbon).
function Advisor.cachedPlan(mapID)
  local last, plan = Advisor.last, plans[mapID]
  if not (last and plan) or plan.key ~= planKey(last) then return nil end
  return plan
end

function Advisor.replan(mapID)
  if mapID == nil then plans = {} else plans[mapID] = nil end
end

-- deps (optional, for tests): api, after, inCombat
function Advisor.init(deps)
  if inited then return end
  inited = true
  deps = deps or {}
  Advisor.api = deps.api

  local data = ns.Data
  if type(data) == "table" and type(data.quests) == "table" and next(data.quests) ~= nil then
    local ok, res = pcall(ns.DB.new, data)
    if ok then
      Advisor.db = res
    else
      Advisor.loadError = tostring(res)
    end
  end

  local after = deps.after or function(...) return C_Timer.After(...) end
  Advisor.scheduler = ns.Scheduler.new({
    after = after,
    inCombat = deps.inCombat or inCombat,
    isShown = computeAllowed,
    run = Advisor.compute,
  })

  local function request(reason)
    return function() Advisor.scheduler:request(reason) end
  end
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
    ns.Events.on(e, request("quest"))
  end
  ns.Events.on("PLAYER_LEVEL_UP", request("level"))
  ns.Events.on("ZONE_CHANGED_NEW_AREA", request("zone"))
  ns.Events.on("PLAYER_REGEN_ENABLED", function() Advisor.scheduler:onCombatEnd() end)
  -- only a setting the engine reads changes the result; every other one's listener redraws
  -- from the last result itself (the guide, turned on, asks for its own)
  local settingsChanged = request("settings")
  ns.Settings.onChange(function(key)
    if ns.Settings.ENGINE[key] then settingsChanged() end
  end)

  -- Local quest recorder (in addition to the scheduler wiring above).
  local rec = ns.Recorder.new(ns.db.recorder, deps.recorderApi or ns.Recorder.realApi())
  Advisor.recorder = rec
  ns.Events.on("QUEST_DETAIL", function() rec:onDetail() end)
  ns.Events.on("GOSSIP_SHOW", function() rec:onGossip() end)
  ns.Events.on("QUEST_GREETING", function() rec:onGreeting() end)
  ns.Events.on("QUEST_COMPLETE", function() rec:onComplete() end)
  ns.Events.on("QUEST_TURNED_IN", function(questID, xpReward) rec:onTurnedIn(questID, xpReward) end)
  ns.Events.on("QUEST_ACCEPTED", function(a, b) rec:onAccepted(a, b) end)
end

---------------------------------------------------------------------------
-- Chat summary (pure but for the names: zone and quest names are the client's,
-- UI/Names.lua through Util.name, the data's until the game has them).
---------------------------------------------------------------------------
-- route (optional): the book's "Your route" (UI/Model.lua Model.topRoute). Its shown
-- steps come first, as on the book's main page: each step's number and title, then
-- its open quests ("Name — pick up"), then "+M more steps". A quest of a shown step is
-- not repeated in the sections below it, and a section left without rows is left out.
local function routeLines(lines, route)
  lines[#lines + 1] = string.format("%s (%d):", tostring(route.title), route.count or 0)
  for _, step in ipairs(route.steps or {}) do
    lines[#lines + 1] = string.format("  %d. %s", step.index or 0, tostring(step.title))
    for _, q in ipairs(step.quests or {}) do
      if not q.done then lines[#lines + 1] = "     " .. tostring(q.name) .. " — " .. tostring(q.what) end
    end
  end
  if (route.more or 0) > 0 then
    lines[#lines + 1] = "  " .. Locale.plural(route.more, "+%d more steps")
  end
end

function Advisor.summaryLines(rec, route)
  local lines = {}
  if not rec then return lines end
  local gameName = ns.Util.name
  local zones = rec.zones or {}
  if #zones > 0 then
    lines[#lines + 1] = L["Zones:"]
    for i, z in ipairs(zones) do
      local name = gameName("zone", z.mapID, z.name)
      local reason = ns.ZoneScore and ns.ZoneScore.reasonNamed and ns.ZoneScore.reasonNamed(z, name) or z.reason
      lines[#lines + 1] = "  " .. Locale.format("%d. %s (%d–%d) — %s, ~%d XP — %s",
        i, tostring(name), z.minLevel or 0, z.maxLevel or 0,
        Locale.plural(z.questCount or 0, "%d quests"), math.floor((z.xp or 0) + 0.5), tostring(reason))
    end
  end
  local d = rec.dungeon
  if d then
    lines[#lines + 1] = Locale.format("Dungeon: %s (%d–%d) — %s",
      tostring(d.name), d.minLevel or 0, d.maxLevel or 0, tostring(d.reason))
  end
  local covered
  if type(route) == "table" then
    routeLines(lines, route)
    covered = type(route.quests) == "table" and route.quests or {}
  end
  for _, s in ipairs(rec.sections or {}) do
    local rows = s.rows or {}
    if covered then
      local left = {}
      for _, r in ipairs(rows) do
        if not covered[r.questID] then left[#left + 1] = r end
      end
      rows = left
    end
    if #rows > 0 or not covered then
      lines[#lines + 1] = string.format("%s (%d):", tostring(s.title), #rows)
    end
    for _, r in ipairs(rows) do
      local name = r.name and gameName("quest", r.questID, r.name)
      local line = string.format("  [%s] %s", tostring(r.level), tostring(name))
      if r.yards then line = line .. " — " .. Locale.format("%d yd", math.floor(r.yards + 0.5)) end
      if r.soon then line = line .. " " .. L["(soon)"] end
      if r.state == "complete" then line = line .. " " .. L["(ready)"] end
      lines[#lines + 1] = line
    end
  end
  return lines
end
