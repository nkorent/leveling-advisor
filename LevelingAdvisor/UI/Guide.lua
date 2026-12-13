local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Guide = ns.UI.Guide or {}

-- The guide: keeps the game's user waypoint on the next step of the top
-- recommended zone's route, or the next zone's once it ran out, with the rides that lead there
-- first (0.9.0 Task 3: Advisor.routePlan). The route is the book's own (Advisor.routePlan +
-- UI.Model.route), so the book and the guide always agree.
--   * On each advisor result it sets the waypoint (MapPins.setWaypoint, quiet)
--     when the target changes; in combat it waits for PLAYER_REGEN_ENABLED.
--   * It never fights the player: when they remove its waypoint or another one
--     is set (their own, or Show on Map), it pauses until continue() and says so
--     once in chat. A waypoint the game clears because the player arrived at it
--     is not a removal.
--   * It also pauses when the player super-tracks a quest (the quest arrow),
--     but not for the game's own auto-tracking right after a quest is accepted,
--     turned in or removed, or after a loading screen (AUTO_TRACK_S).
--   * Off removes its own waypoint and gives the game's waypoint pin back
--     (MapPins.releaseOurs); a pause keeps the current waypoint as it is.
--   * While it runs it asks the advisor for a result (which the book only
--     computes while it is open) when the target's action is done, on a
--     level up, at login and on resume, so it moves on with the book closed.
--   * It also follows progress: an objective count change (the log's light
--     snapshot, read once per burst of QUEST_LOG_UPDATE), QUEST_ACCEPTED, QUEST_TURNED_IN,
--     QUEST_REMOVED and ZONE_CHANGED_NEW_AREA ask for a result at most once per
--     PROGRESS_ASK_S (progress inside the window asks once when it ends). The plan follows
--     it in order (0.9.0 Task 2c): progress marks its actions done in place and the target is
--     always its current step; the plan is made again only on its own triggers (another zone,
--     a quest come or abandoned, a planned quest ruled out, a level up that changes the route's
--     quests: Core/Plan.lua, Advisor.plan), never for where the player walks inside the zone
--     (1.0.0). "Recalculate route" (Guide.bestRoute) plans it again from where they stand.
--   * The book's "Your route" is the same plan, so progress is followed
--     while the book is open too, with the guide off or paused (the same rate limit). Opening
--     the book while the guide is not running counts as progress (nothing followed it while the
--     book was closed). The guide's own asks (its target done, level up, login) stay the
--     guide's.
--   * A waypoint the player reached (the game clears it on arrival) is not set
--     again for the same target, not even after a /reload.
--   * While a Turn-in journey runs (UI/Journey.lua) its current step is the target instead of
--     the route's, and the route's progress asks wait (the journey moves the waypoint itself);
--     when it stops, a progress ask brings the plan's current step back.
--   * A trainer stop (1.8.0) goes before the route's step while class training is due and a
--     trainer is on the way (trainTarget).
--   * The two modes (0.8.0): "Turn in finished quests" starts a Turn-in journey (paused while
--     one runs, the entry is "Continue turn-in route": Guide.continue, the journey kept; greyed
--     out when there is nothing to turn in, 0.8.1); "Resume leveling guide"
--     (Guide.resumeLeveling) goes back to the leveling route, at the plan's current step.
-- On/off is the per-character setting "guide" (Core/Settings.lua keeps it in
-- LevelingAdvisorCharDB.settings). The pause, the guide's last waypoint and
-- the reached target live in LevelingAdvisorCharDB.guideState, made on the
-- first write.
-- Every client API is optional: a missing one never errors.
local Guide = ns.UI.Guide
local call = ns.Util.call
local L, Locale = ns.L, ns.Locale

Guide.MAX_ASKS = 2 -- results asked for one target, so a disagreement never loops
Guide.PROGRESS_ASK_S = 2 -- at most one progress-driven result (and re-plan) per this many seconds
local PROGRESS_EARLY_S = 0.05 -- a window timer firing this much early has still ended it
local LOG_READ_S = 0.25 -- a burst of QUEST_LOG_UPDATE is read once, this long after its first
-- Seconds after these events in which SUPER_TRACKING_CHANGED is the game's own
-- auto-tracking, not the player's choice.
Guide.AUTO_TRACK_S = { QUEST_ACCEPTED = 2, QUEST_TURNED_IN = 2, QUEST_REMOVED = 2, PLAYER_ENTERING_WORLD = 5 }

local WHAT = { pickup = L["pick up"], objective = L["objectives"], turnin = L["turn in"],
  travel = L["Turn-in route"] }

local listeners = {}
local lastKey -- the target set last (per session: a reload sets it again unless the player reached it)
local current -- the target of the last result (QUEST_LOG_UPDATE checks it)
local asked = 0 -- results asked for that target
local pending, pendingForce = false, false -- an update waiting for the end of combat
local failed = false -- the last set did not take (shown by /advisor debug)
local autoTrackUntil -- GetTime() up to which a super-tracked quest is the game's doing
local logShot -- the light snapshot of the quest log seen last (nil: none yet)
local lastProgressAsk -- GetTime() of the last progress-driven ask
local progressWaiting = false -- progress seen inside the window: one ask when it ends
local timerRearmed = false -- the window's timer fired early and was set once more
local logReadPending = false -- a read of the log is on its way (onQuestLog)

local inCombat = ns.Util.inCombat

-- No baseline of the log and no progress waiting: the next read of the log is the baseline.
local function dropBaseline()
  logShot, progressWaiting, timerRearmed = nil, false, false
end

local function notify(reason)
  for i = 1, #listeners do ns.Util.safe(listeners[i], reason) end
end

-- fn(reason): reason is "enabled" (on or off), "paused" (paused or resumed) or
-- "target" (a new waypoint was set).
function Guide.onChange(fn)
  listeners[#listeners + 1] = fn
end

-- LevelingAdvisorCharDB.guideState = { paused, why, spot, reached }, or nil.
local function saved(create)
  local c = ns.chardb
  if type(c) ~= "table" then return nil end
  if type(c.guideState) ~= "table" then
    if not create then return nil end
    c.guideState = {}
  end
  return c.guideState
end

function Guide.enabled() return ns.Settings.get("guide") == true end

function Guide.paused()
  local s = saved(false)
  return s ~= nil and s.paused == true
end

local function active() return Guide.enabled() and not Guide.paused() end

local function bookShown() return ns.Util.call(ns.Advisor.isShown) == true end

-- A Turn-in journey runs: its step is the target (UI/Journey.lua).
local function journeying()
  local J = ns.UI.Journey
  return type(J) == "table" and J.active() == true
end

-- A Turn-in journey runs, or is saved as running and waits to be planned again after a reload.
local function journeyRunning()
  local J = ns.UI.Journey
  return type(J) == "table" and J.running() == true
end

-- Progress is followed (and re-plans the top zone) while the guide runs the route or the book is
-- open.
local function following()
  return (active() and not journeying()) or bookShown()
end

-- The waypoint the guide set last ({ mapID, x, y }, 0-100), kept across reloads.
local function spot()
  local s = saved(false)
  return s and s.spot or nil
end

local function setSpot(p)
  local s = saved(p ~= nil)
  if s then s.spot = p and { mapID = p.mapID, x = p.x, y = p.y } or nil end
end

-- The key of the target whose waypoint the player reached, kept across reloads
-- until the target changes.
local function reached()
  local s = saved(false)
  return s and s.reached or nil
end

local function setReached(key)
  local s = saved(key ~= nil)
  if s then s.reached = key end
end

-- why: "removed", "replaced", "tracking" (a quest) or "menu" (Guide.pause). A new pause says so
-- in chat once (a pause kept from an earlier session does not), with the way on: while a Turn-in
-- journey runs, both "Continue turn-in route" and "Resume leveling guide".
local function setPaused(on, why)
  local s = saved(on)
  if not s or (s.paused == true) == on then return end
  s.paused = on or nil
  s.why = on and why or nil
  if on then
    pending, pendingForce = false, false
    dropBaseline()
    setSpot(nil)
    if journeyRunning() then
      ns.Util.say(Locale.format(
        "guide paused — click %s to go on with the turn-in route, or %s to go back to your leveling quests.",
        L["Continue turn-in route"], L["Resume leveling guide"]))
    else
      ns.Util.say(Locale.format("guide paused — click %s to continue.", L["Resume leveling guide"]))
    end
  end
  notify("paused")
end

---------------------------------------------------------------------------
-- The target.
---------------------------------------------------------------------------
local hasPoint = ns.UI.QuestInfo.hasPoint

-- The actions of a plan step that are neither done nor ruled out (Model.openActions, the
-- book's own rule), in order; the step's first action when none is.
local function openActions(step, state, db)
  local out = ns.UI.Model.openActions(step, state, db)
  local first = type(step) == "table" and type(step.actions) == "table" and step.actions[1]
  if #out == 0 and first then out[1] = { first[1], first[2], first[3] } end
  return out
end

-- The route model (Model.route) of a plan, built once per advisor result, plan, plan steps (the
-- optimizer's full order replaces them in place: Advisor.onPlan) and arrived name: the target is
-- asked for on every result, plan and journey change, and by the status lines.
local modelFor = {}
local namesSeen = 0 -- names that arrived (Names.onChange)
local function routeModel(plan, last, db)
  if modelFor.last ~= last or modelFor.plan ~= plan or modelFor.steps ~= plan.steps
      or modelFor.names ~= namesSeen then
    modelFor.last, modelFor.plan, modelFor.steps, modelFor.names = last, plan, plan.steps, namesSeen
    modelFor.route = ns.UI.Model.route(plan, last.state, db)
  end
  return modelFor.route
end

-- Where an open action of a step is done (1.8.4, the owner: "pise jedno, a tockice vode drugdje"):
-- a step is a cluster of actions up to Tuning.HUB_RADIUS_YD apart and its place is the cluster's,
-- so the waypoint could stand away from the one thing the words name. A pickup is at the quest's
-- giver, a turn-in at its turn-in place (else the giver), an objective at its point nearest the
-- step's place (the points of that objective when the action names one, else any). Only a point on
-- the step's map counts; nil when the data has none (the step's place then stands).
local function actionPoint(db, step, questID, kind, index)
  local q = ns.Util.method(db, "quest", questID)
  if type(q) ~= "table" then return nil end
  local function on(p)
    return type(p) == "table" and p.mapID == step.mapID and hasPoint(p) and p or nil
  end
  if kind == "pickup" then return on(q.giver) end
  if kind == "turnin" then return on(q.turnIn) or on(q.giver) end
  local best, bestD
  for _, p in ipairs(type(q.points) == "table" and q.points or {}) do
    local o = type(p) == "table" and p.objective
    if on(p) and (index == nil or (type(o) == "table" and o.index == index)) then
      local dx, dy = p.x - step.x, p.y - step.y
      local d = dx * dx + dy * dy
      if not bestD or d < bestD then best, bestD = p, d end
    end
  end
  return best
end

-- The point the guide leads to for plan step `step` while action `a` ({ questID, kind,
-- objectiveIndex }; its first action without one) is its target -> x, y (actionPoint, else the
-- step's own).
function Guide.pointOf(step, a)
  a = a or step.actions[1]
  local p = actionPoint(ns.Advisor.db, step, a[1], a[2], a[3]) or step
  return p.x, p.y
end

-- The route's target: the plan the route goes on with (Advisor.routePlan: the top zone's, or the
-- next zone's once its route ran out), its current leg while it leads there from away (a ride, as
-- a Turn-in journey's: Journey.targetOf, with `zone` the plan's; once the ride is boarded, at where
-- it lands: the waypoint points ahead, never back at the dock), else its current step.
local function routeTarget()
  local A = ns.Advisor
  local last = A and A.last
  local plan = last and type(A.routePlan) == "function" and A.routePlan()
  if not plan then return nil end
  local leg = A.leg(plan)
  if leg then
    local t = ns.UI.Journey.targetOf(leg)
    local land = A.boarded(plan) and leg.arrive
    if type(land) == "table" then t.mapID, t.x, t.y = land.mapID, land.x, land.y end
    t.zone = plan.mapID
    return t
  end
  local route = routeModel(plan, last, A.db)
  local i = route and route.current
  local step = i and route.steps[i]
  if not (step and hasPoint(step.place)) then return nil end
  local open = openActions(plan.steps[i], last.state, A.db)
  local first = open[1] or {}
  local questID, kind, index = first[1], first[2], first[3]
  local label
  for _, q in ipairs(step.quests or {}) do
    if q.questID == questID then label = q.name end
  end
  -- the point of the action the words name, not the cluster's (actionPoint)
  local at = questID and kind and actionPoint(A.db, step.place, questID, kind, index) or step.place
  return { mapID = at.mapID, x = at.x, y = at.y,
    questID = questID, kind = kind, objectiveIndex = index, label = label or step.title, actions = open }
end

-- The trainer stop (1.8.0, the owner 2026-12-09: "treba uzet u obzir i training skillova i kad to
-- pokupiti"): while class training is due and a trainer of the character's is on the way
-- (Engine/Training.lua's rule, on the last result's state), that trainer goes before the route's
-- step. A ride-shaped target (kind "travel", travel.kind "train": the task box's "Visit your class
-- trainer"), gone once they stand at the trainer's window (Advisor.atTrainer) or walk on out of
-- reach. Off with the setting "trainerStops".
local function trainTarget()
  local A, Training = ns.Advisor, ns.Training
  local last = A and A.last
  if not (last and A.db and type(Training) == "table") or ns.Settings.get("trainerStops") == false then return nil end
  local t = Training.stop(A.db, last.state)
  if not t then return nil end
  local travel = { kind = "train", to = t.mapID, label = ns.Util.name("npc", t.id, t.name) }
  local m = ns.UI.TaskBox.model({ travel = travel }, A.db, nil, nil, ns.Util.name)
  return { mapID = t.mapID, x = t.x, y = t.y, kind = "travel", travel = travel,
    label = type(m) == "table" and (m.words or m.title) or travel.label }
end

-- The vendor stop (1.11.0, the owner 2026-12-13): while the bags are nearly full or the gear is
-- worn and a vendor is on the way (Engine/Vendoring.lua's rule, on the last result's state), that
-- vendor goes before the route's step. A ride-shaped target as the trainer stop's (travel.kind
-- "vendor", travel.need "sell" | "repair" | "both"), gone once they open a vendor's window
-- (Advisor.atVendor), sell or repair, or walk on out of reach. Off with the setting "vendorStops".
local function vendTarget()
  local A, V = ns.Advisor, ns.Vendoring
  local last = A and A.last
  if not (last and A.db and type(V) == "table") or ns.Settings.get("vendorStops") == false then return nil end
  local v, need = V.stop(A.db, last.state)
  if not v then return nil end
  local travel = { kind = "vendor", to = v.mapID, label = ns.Util.name("npc", v.id, v.name), need = need }
  local m = ns.UI.TaskBox.model({ travel = travel }, A.db, nil, nil, ns.Util.name)
  return { mapID = v.mapID, x = v.x, y = v.y, kind = "travel", travel = travel,
    label = type(m) == "table" and (m.words or m.title) or travel.label }
end

-- The optimised guide's stop (1.9.0, Engine/Guided.lua's special): a level the next steps need,
-- a flight path to learn, an inn to bind at or a dungeon to run, while it is the first thing open. A ride-shaped
-- target as the trainer stop's (travel.kind "level" | "flightpath" | "bind"), with `stop` its key.
-- A flight master or an inn on another map waits: the route's legs lead to its zone first.
local STOP_KIND = { l = "level", f = "flightpath", h = "bind", d = "dungeon" }
-- A level to reach ("l") is no stop of its own: the live route's step leads meanwhile, and the
-- stop shows only when that has none (`levelStop`).
local function guidedTarget(levelStop)
  local A = ns.Advisor
  local last = A and A.last
  if not (last and A.db and type(A.guidedStop) == "function") then return nil end
  local sp = A.guidedStop()
  if not (sp and hasPoint(sp)) then return nil end
  if (sp.kind == "l") ~= (levelStop == true) then return nil end
  if (sp.kind == "f" or sp.kind == "h") and sp.mapID ~= last.state.mapID then return nil end
  local travel = { kind = STOP_KIND[sp.kind], to = sp.mapID, label = sp.text, level = sp.level,
    quests = sp.quests }
  local m = ns.UI.TaskBox.model({ travel = travel }, A.db, nil, nil, ns.Util.name)
  return { mapID = sp.mapID, x = sp.x, y = sp.y, kind = "travel", travel = travel, stop = sp.key,
    label = type(m) == "table" and (m.words or m.title) or travel.label }
end

-- A running Turn-in journey's step goes first, then a trainer stop, a vendor stop, then the
-- optimised guide's stop.
local function findTarget()
  if journeying() then return ns.UI.Journey.target() end
  return trainTarget() or vendTarget() or guidedTarget() or routeTarget() or guidedTarget(true)
end

-- Whether the guide's target is a trainer stop or the optimised guide's stop: the route's own
-- current step then comes after it (the section's "Next:" starts with it).
function Guide.trainStop()
  if journeying() then return false end
  return ns.Util.safe(trainTarget) ~= nil or ns.Util.safe(vendTarget) ~= nil or ns.Util.safe(guidedTarget) ~= nil
end

-- The next step of the route: { mapID, x, y, questID, kind, objectiveIndex, label, actions }
-- (kind "pickup" | "objective" | "turnin"; objectiveIndex the objective's index for an objective
-- whose point names one, else nil; actions every open action of the step, the target's first),
-- or nil when there is none. On the way to the route's zone, its current leg: kind "travel" with
-- travel = { kind, to, label }, no quest, and zone the route's zone. While a Turn-in journey
-- runs, its current step (Journey.target: a turn-in, or kind "travel" with travel and no quest).
function Guide.target()
  return (ns.Util.safe(findTarget))
end

---------------------------------------------------------------------------
-- Why the guide leads where it does, and what comes after (1.12.0; the owner, 2026-12-13: the
-- step "ne pise zasto"). Words for the section's block and the guide page.
---------------------------------------------------------------------------
local function zoneOf(mapID)
  return ns.Util.mapName(ns.Advisor.db, mapID, L["Zone"])
end

local STOP_WHY = {
  train = L["New skills wait at your class trainer, and this one is close to your way."],
  vendor = L["Your bags are nearly full or your gear is worn, and this vendor is close to your way."],
  flightpath = L["Learn this flight path now. The route flies from here later."],
  bind = L["Set your Hearthstone at this inn. The route comes back here."],
  dungeon = L["You have this dungeon's quests. Run it now, then hand them in."],
}

local function whyNow()
  if journeying() then return L["You asked to hand in your finished quests first."] end
  local t = findTarget()
  local A = ns.Advisor
  if not (t and A and A.last) then return nil end
  if t.kind == "travel" then
    local travel = type(t.travel) == "table" and t.travel or {}
    if STOP_WHY[travel.kind] then return STOP_WHY[travel.kind] end
    if travel.kind == "level" and travel.level then
      return Locale.format("The route's next quests need level %d.", travel.level)
    end
    return t.zone and Locale.format("Your next quests are in %s. This is the way there.", zoneOf(t.zone)) or nil
  end
  local _, res = A.guidedStop()
  if type(res) == "table" and ns.Guided.on(A.last.state) then
    local part = res.label or res.part
    if res.dungeon then
      local d = A.db:dungeon(res.dungeon)
      return Locale.format("Getting ready for %s: its quests are picked up before the run.",
        tostring(d and d.name or res.dungeon))
    elseif res.hold then
      return L["You carry quests that are done in this zone. They come first, so you do not have to come back."]
    elseif res.closing then
      return L["The quests you carry are finished first. Then the route goes on."]
    elseif res.fill then
      return Locale.format("The route's next quests need level %d. Other quests nearby fill the gap until then.", res.fill)
    end
    return part and Locale.format("Next on your optimised route: %s.", tostring(part.name)) or nil
  end
  local plan = type(A.routePlan) == "function" and A.routePlan()
  return plan and Locale.format("Part of your route through %s, in the order with the least walking.",
    zoneOf(plan.mapID)) or nil
end

-- Why the guide's target is what it is, in one or two plain sentences; nil without a target.
function Guide.why()
  return (ns.Util.safe(whyNow))
end

-- What a zone ahead is for (an entry of Guided.ahead or Ahead.zones): "to level 17", "hand in 3
-- quests", "dungeon run, around level 20".
function Guide.aheadWhat(zone)
  if zone.dungeon then return Locale.format("dungeon run, around level %d", zone.level) end
  if zone.errand then
    if zone.turnins > 0 then return Locale.plural(zone.turnins, "hand in %d quests") end
    return Locale.plural(zone.pickups, "pick up %d quests")
  end
  return Locale.format("to level %d", zone.level)
end

-- The zones the guide expects to lead through after the route's own (the optimised route's next
-- parts while it leads, else the forecast: Core/Ahead.lua), n at most: { name, what, mapID }
-- each. The zone the route is in now is left out. A new list; empty while nothing is known.
-- cheap: only the optimised route's parts (the forecast works over many frames: it is not started
-- for the section).
function Guide.aheadZones(n, cheap)
  local A, out = ns.Advisor, {}
  local last = A and A.last
  if not (last and A.db and type(last.state) == "table") then return out end
  local zones, done
  if ns.Guided and ns.Guided.on(last.state) and ns.Guided.scan(A.db, last.state) then
    zones, done = ns.Guided.ahead(A.db, last.state, n + 1), true
  elseif ns.Ahead and not cheap then
    zones, done = ns.Ahead.zones()
  end
  local plan = type(A.routePlan) == "function" and A.routePlan()
  local here = plan and plan.mapID
  for i, z in ipairs(zones or {}) do
    -- the last one may still grow (Ahead.zones): listed once the forecast is finished
    if (done or i < #zones) and #out < n and not (i == 1 and not z.dungeon and z.mapID == here) then
      out[#out + 1] = { name = z.dungeon and tostring(z.name) or zoneOf(z.mapID), what = Guide.aheadWhat(z),
        mapID = z.mapID }
    end
  end
  return out
end

-- The objective index is part of the target: objective 2 at objective 1's place is a new
-- target (its waypoint task changes). So is a journey ride's kind and destination: two rides
-- from one dock are two targets.
local function keyOf(t)
  if not t then return nil end
  local key = string.format("%s|%.1f|%.1f|%s|%s", tostring(t.mapID), t.x, t.y, tostring(t.questID), tostring(t.kind))
  if t.objectiveIndex ~= nil then key = key .. "|" .. tostring(t.objectiveIndex) end
  if type(t.travel) == "table" then key = key .. "|" .. tostring(t.travel.kind) .. "|" .. tostring(t.travel.to) end
  return key
end

---------------------------------------------------------------------------
-- The waypoint.
---------------------------------------------------------------------------
-- Whose the user waypoint is: "guide", "other" (the player's, or a Show on Map
-- one), "none", or nil when the client cannot tell.
local function owner()
  local has = ns.MapPins.hasUserWaypoint()
  if has == nil then return nil end
  if not has then return "none" end
  return ns.MapPins.isWaypointAt(spot()) and "guide" or "other"
end

-- Whether the player stands within MapPins.ARRIVAL_YARDS of p (a cleared waypoint
-- was reached): the rule the task box keeps its task by too.
local function arrived(p)
  return ns.MapPins.arrivedAt(p)
end

-- The client took the waypoint: it reads back at t (taken on trust when the
-- client cannot read it). A set it silently ignored would pause the guide later.
local function taken(t)
  if ns.MapPins.hasUserWaypoint() == nil then return true end
  return ns.MapPins.isWaypointAt(t)
end

local placing = false -- inside place(): its own super-tracking is no player choice
local progressAsk -- defined with the progress wiring below

local function place(t)
  local previous = spot()
  -- before the call: the client may report the new waypoint from inside it
  setSpot(t)
  -- the task: every open action of the step (the box shows what is left there), the
  -- target's first; objectiveIndex puts the target's objective first in the box. A journey's
  -- ride is its own task.
  local task
  if type(t.travel) == "table" then
    task = { travel = t.travel }
  elseif t.questID and t.kind then
    task = { actions = t.actions or { { t.questID, t.kind, t.objectiveIndex } }, objectiveIndex = t.objectiveIndex }
  end
  local entry = { mapID = t.mapID, x = t.x, y = t.y, quests = { { id = t.questID, name = t.label } }, task = task }
  placing = true
  local ok, set = pcall(ns.MapPins.setWaypoint, entry, { quiet = true })
  placing = false
  if not ok then error(set, 0) end
  if set and taken(t) then
    lastKey, failed = keyOf(t), false
    setReached(nil)
    notify("target")
    return true
  end
  setSpot(previous)
  failed = true
  return false
end

-- Returns a status ("set", "same", "none", "paused", "combat", "off", "failed")
-- and the target. force (continue, turning it on): set even for the same target
-- and over another waypoint.
local function update(force)
  if not Guide.enabled() then return "off" end
  if Guide.paused() and not force then return "paused" end
  if inCombat() then
    pending = true
    pendingForce = pendingForce or force == true
    return "combat"
  end
  local t = Guide.target()
  local key = keyOf(t)
  if key ~= keyOf(current) then asked = 0 end
  current = t
  if not t then return "none" end
  if not force then
    if key == lastKey then return "same", t end
    if key == reached() then return "same", t end
    setReached(nil) -- the target moved on from the reached one
    -- never replaces a waypoint the player placed (a missed USER_WAYPOINT_UPDATED)
    if owner() == "other" then
      setPaused(true, "replaced")
      return "paused", t
    end
  end
  return place(t) and "set" or "failed", t
end

-- A result even while the book is closed (the scheduler's "open" request).
-- Returns true when this ask armed the scheduler (or, in combat, queued the
-- compute for the end of the fight); false when a compute was already on its
-- way or queued (this ask joins it) or there is no scheduler. A queued compute
-- counts as joined only when it is sure to run after the fight (`pendingForce`, set by
-- an "open" or "zone" request in combat): the advisor's own quest request in a fight
-- queues one only for an open book or map. The combat check keeps a flag left over
-- after a fight from swallowing an ask (today the scheduler's onCombatEnd always clears it).
local function askResult()
  local s = ns.Advisor and ns.Advisor.scheduler
  if not s then return false end
  local joined = s.armed == true or (s.pendingForce == true and inCombat())
  pcall(s.request, s, "open")
  return not joined
end

-- Sets the current target at once, and asks for a fresh result: the last one
-- may be older than the quest log (the book computes only while it is open),
-- and the new result moves the waypoint on to the plan's current step, past the steps done since
-- (0.9.0 Task 2c: the plan goes on where it was, unless it is off its route).
local function resume()
  setPaused(false)
  lastKey = nil
  call(ns.Advisor.resumeRoute) -- a trip to the next zone goes on from here (Core/PlanRoute.lua)
  local status, t = update(true)
  -- a Turn-in journey moves the waypoint itself: a result now would go unused (its stop asks for
  -- one)
  if not journeying() then progressAsk() end
  return status, t
end

-- "Pause guide" (the Leveling Advisor section's menu): the waypoint stays as it is and the guide
-- stops moving it until continue(). Nothing while the guide is off.
function Guide.pause()
  if Guide.enabled() then setPaused(true, "menu") end
end

-- Resumes a paused guide: clears the pause and sets the current target at once (after the
-- fight in combat), even over the player's own waypoint. Returns the status ("set", "combat",
-- "none", "off", "failed") and the target.
function Guide.continue()
  if not Guide.enabled() then return "off" end
  return resume()
end

-- Off stops the guide and removes its own waypoint (another one stays); on
-- resumes it. The settings checkbox, the slash command, the minimap menu and
-- the book all end up here or in the Settings.onChange listener below.
function Guide.setEnabled(on)
  ns.Settings.set("guide", on and true or false)
end

-- What the guide switch does, for its tooltip and the help page (UI/GuideView.lua).
Guide.SWITCH_TIP = L["On, the advisor leads you: a waypoint and the Leveling Advisor section beside the quest tracker always show your next step, and move on by themselves when you finish it. Off, nothing leads you. The book still recommends zones and quests, and you decide where to go. Click to switch."]

-- "Guide: On", "Guide: Paused" or "Guide: Off" (the book's toggle and the minimap menu).
function Guide.label()
  if not Guide.enabled() then return L["Guide: Off"] end
  return Guide.paused() and L["Guide: Paused"] or L["Guide: On"]
end

-- The tooltip of the guide switch (the book's button, the minimap menu's item): its label and
-- what a click does (Style.tooltip).
function Guide.toggleTip()
  return Guide.label(), Guide.SWITCH_TIP
end

---------------------------------------------------------------------------
-- "Resume leveling guide", the second of the two modes (the first, "Turn in finished quests",
-- starts a Turn-in journey: UI/Journey.lua). The book, the minimap menu, the section's menu and
-- /advisor journey stop all end up here, and so does a Turn-in journey with nothing to turn in
-- (0.8.1: it ends itself quietly first).
---------------------------------------------------------------------------
-- "Resume leveling guide" is offered: it would change something (a journey runs, or the guide
-- is paused or off).
function Guide.resumable()
  return journeyRunning() or not active()
end

-- Back to the leveling route: a running Turn-in journey stops ("Turn-in route stopped."; its stop
-- asks for a fresh result), then the guide is turned on when it is off (on resumes it) and
-- resumed when it is paused. Its target is the plan's current step again.
function Guide.resumeLeveling()
  if journeyRunning() then ns.UI.Journey.stop("manual") end
  if not Guide.enabled() then
    Guide.setEnabled(true)
  elseif Guide.paused() then
    resume()
  end
end

-- The tooltip of "Resume leveling guide": title, text (Style.tooltip).
function Guide.resumeTip()
  return L["Resume leveling guide"],
    L["The waypoint leads to your next leveling quest again. A running turn-in route stops."]
end

---------------------------------------------------------------------------
-- The player's own zone (1.14.0, Core/Advisor.lua: Advisor.chooseZone). "Guide me here" on a
-- zone's page leads there; "Recommended guide" (the book's main page and "All zones and dungeons"
-- page, the zone's page, the menus) hands the choice of zones back to the guide.
---------------------------------------------------------------------------
Guide.OWN_START = L["Guide me here"]
Guide.OWN_START_TIP = L["The guide leads you to this zone and through its quests, whatever it would recommend itself. It goes back to its own choice when the zone is done, or when you click Recommended guide."]
Guide.OWN_BACK = L["Recommended guide"]

-- The zone the player chose, or nil.
function Guide.ownZone() return call(ns.Advisor.ownZone) end

-- "Recommended guide" is offered: its label, tooltip title and text; nil while the guide chooses
-- the zones itself.
function Guide.ownEntry()
  local own = Guide.ownZone()
  if not own then return nil end
  return Guide.OWN_BACK, L["Continue the recommended leveling guide"],
    Locale.format("You chose to quest in %s. Click to let the guide choose your zones again.", zoneOf(own))
end

-- The guide leads to zone mapID (nil: it chooses again), turned on or resumed when it was not
-- leading; chat says which.
function Guide.chooseZone(mapID)
  if not ns.Advisor.chooseZone then return end
  ns.Advisor.chooseZone(mapID)
  if Guide.resumable() then Guide.resumeLeveling() end
  ns.Util.say(mapID and Locale.format("The guide leads you to %s.", zoneOf(mapID))
    or L["The guide chooses your zones again."])
  notify("own")
end

-- A "Recommended guide" button on `parent`, shown only while a zone is chosen (b:laRefresh()).
function Guide.ownButton(parent)
  local b = ns.UI.Style.button(parent, Guide.OWN_BACK, 160)
  b:SetScript("OnClick", function() Guide.chooseZone(nil) end)
  function b:laRefresh()
    local label, title, text = Guide.ownEntry()
    self:SetShown(label ~= nil)
    if label then ns.UI.Style.tooltip(self, title, text) end
  end
  b:laRefresh()
  return b
end

---------------------------------------------------------------------------
-- "Recalculate route" (1.0.0 "Best route from here", the owner's report of 2026-12-03: a short
-- drift threw away the target they were heading to; 1.2.0 its new name). The guide keeps its route
-- while the player walks about the zone, and its zone until the player says otherwise (the zone
-- prompt: UI/ZonePrompt.lua); on request the route is planned again from where they stand, its
-- zone chosen afresh (Advisor.planFromHere). The minimap button's menu and the section's menu
-- offer it (Menu.addModes).
---------------------------------------------------------------------------
local BEST = L["Recalculate route"]
local BEST_TIP = L["The guide keeps its plan while you move around, so the waypoint does not jump with every step you take. If you wandered off, used your Hearthstone or did quests on your own, that plan can be out of date. This works your next steps out again from where you stand now. With the optimised route on, the route itself stays the same; only the steps around you are put in order again."]
Guide.BEST_TIP = BEST_TIP

-- The menus' entry: nil while a Turn-in route runs (no entry, paused in the middle of one too);
-- else its label, whether it can be clicked (while the guide runs) and its tooltip text, which
-- greyed out (the guide paused or off) says how to go on.
function Guide.bestRouteEntry()
  if journeyRunning() then return nil end
  if active() then return BEST, true, BEST_TIP end
  return BEST, false, BEST_TIP .. "\n" .. Locale.format("Works while the guide runs. Click %s first.",
    L["Resume leveling guide"])
end

-- The click: the route planned again from where the player stands, its step 1 the guide's target
-- (the plan views are told: Advisor.planFromHere), and chat says so. In combat chat says to try
-- after the fight. Nothing unless the guide runs the leveling route (the entry is greyed out or
-- not there then: the client sends no click, and one that comes anyway does nothing).
function Guide.bestRoute()
  if not active() or journeyRunning() then return end
  if inCombat() then
    ns.Util.say(L["Not in combat: try again after the fight."])
    return
  end
  -- a zone the player chose (Advisor.chooseZone) stays the route's
  local planned = ns.Util.safe(ns.Advisor.planFromHere, ns.Advisor.ownZone()) ~= nil
  ns.Util.say(planned and L["New route from here."] or L["Guide: no next step right now."])
end

---------------------------------------------------------------------------
-- Text for /advisor guide and /advisor debug.
---------------------------------------------------------------------------
function Guide.describe()
  if not Guide.enabled() then return Locale.format("Guide: off. Type %s to turn it on.", "/advisor guide on") end
  if Guide.paused() then
    local s = saved(false) or {}
    local resume = "/advisor guide resume"
    if s.why == "removed" then
      return Locale.format("Guide: paused — you removed its waypoint. Type %s to continue.", resume)
    elseif s.why == "tracking" then
      return Locale.format("Guide: paused — you are tracking a quest. Type %s to continue.", resume)
    elseif s.why == "menu" then
      return Locale.format("Guide: paused. Type %s to continue.", resume)
    end
    return Locale.format("Guide: paused — another waypoint was set. Type %s to continue.", resume)
  end
  local t = Guide.target()
  if not t then return L["Guide: on — no next step right now."] end
  local db = ns.Advisor.db
  local zone = ns.Util.zoneName(db, t.mapID) or Locale.format("map %s", tostring(t.mapID))
  -- a leg to the route's zone says where it leads; a Turn-in journey's ride is the turn-in route
  local what = t.zone and Locale.format("Next zone — %s", ns.Util.zoneName(db, t.zone) or tostring(t.zone))
    or WHAT[t.kind] or tostring(t.kind)
  return Locale.format("Guide: on — next: %s (%s), %s %s.", tostring(t.label), what, zone,
    ns.UI.Style.coords(t.x, t.y))
end

function Guide.debugLine()
  local s = saved(false) or {}
  local t = Guide.target()
  local where = t and string.format("%s %s %s %.1f,%.1f", tostring(t.questID), tostring(t.kind),
    tostring(t.mapID), t.x, t.y) or "none"
  return string.format("guide: %s, %s, target %s, waypoint %s%s%s",
    Guide.enabled() and "on" or "off",
    s.paused and ("paused (" .. (s.why == "tracking" and "you are tracking a quest" or tostring(s.why)) .. ")") or "not paused",
    where, owner() or "unknown",
    pending and ", waiting for the end of combat" or "",
    failed and ", the last waypoint did not take" or "")
end

---------------------------------------------------------------------------
-- Wiring.
---------------------------------------------------------------------------
-- The player removed the guide's waypoint or placed another one: pause. Only
-- once the guide set a waypoint this session: the login-time update (the game
-- restoring its waypoint, or not) is no removal.
local function onWaypointUpdated()
  if not active() or lastKey == nil then return end
  local p = spot()
  if not p then return end -- the guide has set none
  local who = owner()
  if who == nil or who == "guide" then return end
  if who == "none" and arrived(p) then
    setSpot(nil)
    setReached(lastKey)
    -- the optimised guide's stop was reached: visited once they walk on (Advisor.guidedArrived)
    if current and current.stop and ns.Advisor.guidedArrived then ns.Advisor.guidedArrived(current.stop) end
    return "reached"
  end
  setPaused(true, who == "none" and "removed" or "replaced")
end

local function now()
  local t = call(GetTime)
  return type(t) == "number" and t or nil
end

-- One of the AUTO_TRACK_S events: the game may super-track a quest by itself
-- for that many seconds. A later window never shortens an earlier, longer one.
local function autoTracking(seconds)
  local t = now()
  if t and (autoTrackUntil == nil or t + seconds > autoTrackUntil) then autoTrackUntil = t + seconds end
end

-- The player super-tracks a quest (the game's quest arrow, or Show on Map for
-- a quest in progress): the arrow is theirs now, so the guide pauses. Our own
-- waypoint fires the same event but super-tracks the waypoint (quest ID 0), and
-- `placing` covers the calls inside place() anyway. Inside an auto-track window
-- the game did it, not the player. Without GetTime there is no window.
local function onSuperTracking()
  if placing or not active() then return end
  local t = autoTrackUntil and now()
  if t and t <= autoTrackUntil then return end
  local ST = type(C_SuperTrack) == "table" and C_SuperTrack or nil
  if not ST or type(ST.GetSuperTrackedQuestID) ~= "function" then return end
  local ok, id = pcall(ST.GetSuperTrackedQuestID)
  id = ok and ns.Util.readableNumber(id) or nil
  if id and id > 0 then setPaused(true, "tracking") end
end

-- Off: clears the user waypoint while it is still the one the guide set (a
-- paused guide has none: its spot is cleared on pause), then releases
-- MapPins' claim, so a waypoint left behind shows the game's pin again and the
-- player can remove it. Fail-soft without C_Map.ClearUserWaypoint.
local function stop()
  pending, pendingForce = false, false
  lastKey, failed, current, asked = nil, false, nil, 0
  dropBaseline()
  local p = spot()
  if p and ns.MapPins.isWaypointAt(p) and type(C_Map) == "table"
      and type(C_Map.ClearUserWaypoint) == "function" and pcall(C_Map.ClearUserWaypoint) then
    setSpot(nil)
  end
  ns.MapPins.releaseOurs()
end

-- Whether the target's action looks done in the live quest log (an objective: that objective).
local function liveDone(t)
  return ns.Advisor.liveActionDone(t.questID, t.kind, t.objectiveIndex)
end

-- The items the quests of the last result's log share (1.1.0 Task 8: Adapter.sharedItems), or nil.
local function sharedItems()
  local A = ns.Advisor
  return ns.Adapter.sharedItems(A.last and A.last.state)
end

-- A light snapshot of the quest log: each quest's ID, whether it is complete and its
-- objective counts, as one string in quest ID order (the log listing its quests in another
-- order is no progress); nil without C_QuestLog. Without GetQuestObjectives it still sees
-- quests come, go and complete. The bags' count of each item the log's quests share follows:
-- one more of it is progress though the quests' own counts stay full (each counts the bags for
-- itself). Its two work tables are kept from one read to the next.
local ids, parts = {}, {}

local function logSnapshot()
  local Q = C_QuestLog
  if type(Q) ~= "table" or type(Q.GetNumQuestLogEntries) ~= "function" or type(Q.GetInfo) ~= "function" then
    return nil
  end
  local n = call(Q.GetNumQuestLogEntries)
  if type(n) ~= "number" then return nil end
  for i = #ids, 1, -1 do ids[i] = nil end
  for id in pairs(parts) do parts[id] = nil end
  for i = 1, n do
    local info = call(Q.GetInfo, i)
    local id = type(info) == "table" and not info.isHeader and not info.isHidden and info.questID
    if type(id) == "number" and not parts[id] then
      local part = tostring(id) .. (call(Q.IsComplete, id) == true and "c" or "")
      local objectives = ns.Adapter.liveObjectives(id)
      if objectives then
        for _, o in ipairs(objectives) do
          if type(o) == "table" then
            part = part .. ":" .. tostring(o.numFulfilled) .. (o.finished and "f" or "")
          end
        end
      end
      ids[#ids + 1] = id
      parts[id] = part
    end
  end
  table.sort(ids)
  for i, id in ipairs(ids) do ids[i] = parts[id] end
  local shared = sharedItems()
  for i = 1, shared and #shared or 0 do
    ids[#ids + 1] = shared[i] .. "x" .. tostring(ns.Adapter.itemCount(shared[i]))
  end
  return table.concat(ids, ";")
end

-- A progress-driven ask: a fresh result, which marks the plan's actions done (and checks it:
-- Advisor.plan). The log seen now is the baseline: the log update that follows an accept or a
-- turn-in is no second progress. shot (optional): the log as readLog has just read it (a
-- snapshot string), so it is not read again; anything else (a timer's or an event's argument,
-- passed on by the callers below) is no read.
function progressAsk(shot)
  progressWaiting, timerRearmed = false, false
  lastProgressAsk = now()
  logShot = type(shot) == "string" and shot or logSnapshot()
  call(ns.Advisor.progressed)
  askResult()
end

-- Calls fn in `wait` seconds; returns whether the timer was set (not without C_Timer).
local armTimer = ns.Util.after

-- Progress inside the last window asks once the window has ended: the window's timer (a
-- timer firing up to PROGRESS_EARLY_S early counts; far earlier it is set once more), or
-- the next read of the log should no timer run (shot: that read).
local function progressDue(shot)
  if not (progressWaiting and following()) then return end
  local t = now()
  if t and lastProgressAsk then
    local left = lastProgressAsk + Guide.PROGRESS_ASK_S - t
    if left > PROGRESS_EARLY_S then
      if not timerRearmed then
        timerRearmed = true
        armTimer(left, progressDue)
      end
      return
    end
  end
  progressAsk(shot)
end

-- Progress seen: ask at once, or once the window of the last progress ask ends. Without
-- GetTime there is no window (the scheduler's debounce still joins a burst). shot: the log as
-- readLog has just read it (progressAsk).
local function onProgress(shot)
  if not following() then return end
  local t = now()
  if not (t and lastProgressAsk) or t - lastProgressAsk >= Guide.PROGRESS_ASK_S then
    progressAsk(shot)
    return
  end
  if progressWaiting then return end
  progressWaiting, timerRearmed = true, false
  armTimer(lastProgressAsk + Guide.PROGRESS_ASK_S - t, progressDue)
end

-- The book opened while the guide is not running the route (off, paused, or a Turn-in journey
-- moving it): nothing followed the progress (or the walk) made while it was closed, so the open
-- counts as progress: one fresh result, rate-limited like any. The guide running the route
-- followed all along.
local function onBookShown()
  if active() and not journeying() then return end
  onProgress()
end

-- One read of the log for a burst of QUEST_LOG_UPDATE: progress against the last read,
-- and the target's done-check. An ask counts towards MAX_ASKS only when it armed the
-- scheduler (or queued the compute in combat): a burst of QUEST_LOG_UPDATE in one debounce
-- window, or in one fight, is one compute, so one ask. The progress asks have their own limit.
-- While nothing follows progress (the guide not running, the book closed) there is no
-- baseline and nothing waits: the next baseline is taken once something follows again.
local function readLog()
  logReadPending = false
  if not following() then
    dropBaseline()
    return
  end
  local shot = logSnapshot()
  if shot ~= nil and logShot ~= nil and shot ~= logShot then
    onProgress(shot)
  else
    progressDue(shot)
  end
  logShot = shot
  if not active() or not current or asked >= Guide.MAX_ASKS then return end
  if liveDone(current) and askResult() then asked = asked + 1 end
end

-- QUEST_LOG_UPDATE comes in bursts: the log is read once, LOG_READ_S after the first (at
-- once without C_Timer).
local function onQuestLog()
  if not following() then
    dropBaseline()
    return
  end
  if logReadPending then return end
  logReadPending = true
  if not armTimer(LOG_READ_S, readLog) then readLog() end
end

-- A result: a progress-driven one has seen the progress waiting for the window's end (the
-- log moved before it was computed), and the log it saw is the new baseline. Another one
-- landing while a read of the log waits (onQuestLog) keeps the baseline that read compares
-- against: it would hide the progress the read is for.
ns.Advisor.onUpdate(function(_, last)
  if following() then
    local progressed = type(last) == "table" and last.progressed == true
    if progressed then progressWaiting = false end
    if progressed or not logReadPending then logShot = logSnapshot() end
  end
  update(false)
end)
-- A plan's full order arrived a few frames after it was made (Advisor.onPlan): a plan with no kept
-- step may start elsewhere now (0.9.0 Task 2f), and the waypoint follows.
if type(ns.Advisor.onPlan) == "function" then ns.Advisor.onPlan(function() update(false) end) end

-- The Turn-in journey moved on: its step is the target now. Started, it continues the guide
-- itself (Guide.continue); stopped, the route comes back through a progress ask: the plan's
-- current step, past what the journey did.
local function onJourney(why)
  if why == "start" then return end
  if why == "stop" then
    if active() then
      call(ns.Advisor.resumeRoute)
      progressAsk()
    end
    return
  end
  update(false)
end
if type(ns.UI.Journey) == "table" and type(ns.UI.Journey.onChange) == "function" then
  ns.UI.Journey.onChange(onJourney)
end

-- a name the route shows arrived in the client's language
ns.UI.Names.onChange(function() namesSeen = namesSeen + 1 end)

-- the route's trip waits while the guide does not run it (Core/PlanRoute.lua: held)
if ns.Plan then
  ns.Plan.holdWhen(function() return not active() or journeyRunning() end)
end

-- the way on the map (Core/Way.lua) follows the guide's target, or the corpse while the player is a
-- ghost (MapPins.wayTarget, 1.1.1): told what it is, and when it may have changed (a waypoint set
-- or let go, the guide paused, resumed, or turned on or off, a death or a resurrection)
if ns.Way then
  ns.Way.useTarget(ns.MapPins.wayTarget)
  ns.MapPins.onWaypoint(ns.Way.refresh)
  Guide.onChange(ns.Way.refresh)
end

ns.Settings.onChange(function(key, value)
  if key ~= "guide" then return end
  if value then
    resume()
  else
    stop()
  end
  notify("enabled")
end)

-- The book's OnShow, after the window's own (which marks it shown and asks for a result).
if type(ns.UI.onBuild) == "function" then
  ns.UI.onBuild(function(f) ns.Util.method(f, "HookScript", "OnShow", onBookShown) end)
end

ns.Events.on("SUPER_TRACKING_CHANGED", onSuperTracking)
for event, seconds in pairs(Guide.AUTO_TRACK_S) do
  ns.Events.on(event, function() autoTracking(seconds) end)
end
ns.Events.on("QUEST_LOG_UPDATE", onQuestLog)
-- a bag update reads the log too while the log's quests share an item: its count moves the
-- shares though the quests' own counts may stay as they were
ns.Events.on("BAG_UPDATE_DELAYED", function()
  if sharedItems() then onQuestLog() end
end)
for _, event in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA" }) do
  ns.Events.on(event, onProgress)
end
-- On a leg to the route's zone (0.9.0 Task 3), a landing within the zone (off the taxi, in a new
-- subzone or indoors: a flight's end, a Hearthstone) is progress too: the plan moves on to the
-- next leg on a result (the events the Turn-in journey moves on by). So is the taxi's start
-- (PLAYER_CONTROL_LOST, 1.3.0): the flight is taken, and the guide points past it at once.
local function onLanding()
  if current and current.zone ~= nil and active() and not journeying() then onProgress() end
end
for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST" }) do
  ns.Events.on(event, onLanding)
end
-- reaching a leg's start (a dock) is progress too: the plan sees the ride boarded (onLanding)
ns.Events.on("USER_WAYPOINT_UPDATED", function()
  if onWaypointUpdated() == "reached" then onLanding() end
end)
ns.Events.on("PLAYER_LEVEL_UP", function()
  if active() then askResult() end
end)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if not pending then return end
  local force = pendingForce
  pending, pendingForce = false, false
  update(force)
end)

ns.Init.onReady(function()
  if active() then askResult() end
end)
