local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Journey = ns.UI.Journey or {}

-- The Turn-in journey at run time (0.7.0): the plan Engine/Journey.lua makes (ns.Journey.plan),
-- followed step by step while the player hands in the completed quests of the log.
--   * Journey.start() plans from where the player stands, with what the character knows of
--     travel (Core/TravelMemory.lua), says the plan in chat and turns the guide on: while the
--     journey runs, the guide's target is its current step (UI/Guide.lua), and the Leveling
--     Advisor section shows "Turn-in route · 5 of 12" and its next steps (UI/Section.lua).
--   * The order (0.9.0 Task 2d) is the fastest over the whole world: every plan comes in today's
--     order with a job that finds the fastest one (Engine/JourneyOrder.lua). Its first slice runs
--     at once, out of combat, and for the usual number of stops finishes it: the route is the
--     fastest at once. Else the fastest order replaces the route a few frames later, while nothing
--     is done on it yet (follow, swapLater).
--   * Flight points (0.9.0): a flight step reads "Go to the flight master in A" (its waypoint), then
--     "Fly to B", and moves on when it lands. With no known flight point yet the start says once a
--     session to open a flight master's map (TravelMemory learns them there).
--   * The player names it "Turn-in route" (0.8.0): "Turn in finished quests" starts it (the
--     book, the minimap menu, the section's menu, /advisor journey) and "Resume leveling guide"
--     stops it (Guide.resumeLeveling).
--   * Nothing to turn in (0.8.1): the turn-in entry is greyed out ("You have no quests to turn
--     in."), and a start or a continue that still comes, or a saved route whose quests went
--     during a /reload, ends the route quietly, says so once and resumes the leveling guide
--     (noTurnIns). The guide never sits on an empty route.
--   * A turn-in (QUEST_TURNED_IN) or a quest gone from the log (QUEST_REMOVED) takes the quest out
--     of its step; an emptied step goes. A later stop gone that way plans again: the rides that
--     led there may lead nowhere now. "Skip this turn-in" (0.9.1, Journey.skip) takes a stop out
--     the same way; its quests stay in the log.
--   * A flight step moves on once the player is on the taxi (1.3.0, the owner): the waypoint and the
--     map's line go to the next step from the air, and where it lands is on the path.
--   * A travel step moves on when the player lands (Engine/Journey.lua's Journey.landed, the rule
--     the zone route's legs follow too): in its `to` zone (off the taxi) once they have been
--     outside that zone since the step became current (a flight from across the border back into
--     the zone they stand in, the Darnassus portal down to Rut'theran taken from Teldrassil), or
--     near where it lands (a flight's end point, a Hearthstone within one zone).
--   * A zone that is none of the current step's zone, its `to`, the next step's zone and the zone
--     the last ride landed in plans again from there (a Hearthstone used early lands that way
--     too). Not from the air.
--   * After the last turn-in it stops ("Turn-in route done.") and the guide asks for a result;
--     the last stop abandoned stops it quietly. Turning the guide off stops it too (a pause keeps
--     it).
--   * LevelingAdvisorCharDB.journey is true while it runs: at PLAYER_ENTERING_WORLD after a
--     reload it plans again from there; with nothing left it goes back to the leveling guide
--     (noTurnIns).
-- Where the player is comes from TravelMemory.playerSpot (the nearest map the data knows).
-- While no journey runs every event handler returns at once: no plan, no position read. Every
-- client API is optional, and a secret value is never compared (Util.readable).
local Journey = ns.UI.Journey
local L, Locale = ns.L, ns.Locale
local call, method = ns.Util.call, ns.Util.method
local number = ns.Util.readableNumber

local NAMES_MAX = 5 -- quests named in the "Turn in yourself" line

local steps -- the steps left, in order (steps[1] is the current one); nil: no journey
local followed -- the plan the steps are from (Journey.plan's)
local fresh = false -- nothing done on the route since followed was taken: its job's order may replace it
local passed = 0 -- steps done since the start: the section's "5 of 12" is passed + 1 of passed + #steps
local gone = {} -- quests handed in or removed during the journey: a log read at the event may still list them
local lastZone -- the zone the last plan or zone check saw
local landedIn -- the zone the last ride took the player to (its `to`): on the path while they walk on
local inTo = false -- the player stood in the current ride's `to` zone when it became current and has not left it
local waiting = false -- the saved journey could not be planned from here yet: the next zone tries again
local retryOnLog = false -- at login the quest log read empty: its first update tries once more
local target -- Journey.target()'s table for steps[1], made on first use
local listeners = {}

local function notify(why, detail)
  target = nil
  for i = 1, #listeners do ns.Util.safe(listeners[i], why, detail) end
end

-- fn(why, detail): why is "start" (Journey.start: it resumes the guide itself), "step" (the steps
-- changed: a turn-in, a landing, a new plan, a reload's plan) or "stop" (detail: stop's why).
function Journey.onChange(fn)
  if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function setFlag(on)
  if type(ns.chardb) == "table" then ns.chardb.journey = on or nil end
end

local function flagged() return type(ns.chardb) == "table" and ns.chardb.journey == true end

-- A journey runs (it has steps).
function Journey.active() return steps ~= nil end

-- A journey runs, or is saved as running and waits to be planned again after a reload (no zone
-- of the data or no quest log there yet): the entry points offer to stop it.
function Journey.running() return steps ~= nil or flagged() end

-- True when a quest of the log is complete and its turn-in place is known (QuestInfo.turnInSpot):
-- the journey has something to hand in. A quest handed in or removed during the running journey
-- does not count (a log read before it may still list it). Cheap: a walk over the log, no plan.
function Journey.available(state, data)
  local log = type(state) == "table" and state.log
  if type(log) ~= "table" or type(data) ~= "table" then return false end
  for id, entry in pairs(log) do
    if type(entry) == "table" and entry.complete == true and not gone[id] then
      if ns.UI.QuestInfo.turnInSpot(method(data, "quest", id)) then return true end
    end
  end
  return false
end

-- Journey.available on the advisor's last result: what the turn-in entry shows. Read once per
-- render of the entry (Journey.entry).
local function availableLast()
  local A = ns.Advisor
  return Journey.available(A and A.last and A.last.state, A and A.db)
end

-- The current step's number and the number of steps (done ones included); 0, 0 without a journey.
function Journey.progress()
  if not steps then return 0, 0 end
  return passed + 1, passed + #steps
end

-- "Turn-in route · 5 of 12": the current step and the steps, for the Leveling Advisor section's
-- header and the turn-in entry's tooltip; nil without steps.
function Journey.headline()
  if not steps then return nil end
  return Locale.format("Turn-in route · %d of %d", Journey.progress())
end

-- The guide is on and paused in the middle of a journey that has steps (one saved across a
-- reload and not planned again yet has none: continuing it would lead to the leveling route).
local function midRoute()
  local G = ns.UI.Guide
  return steps ~= nil and type(G) == "table" and G.enabled() and G.paused() or false
end

-- The guide is paused in the middle of a journey with steps, and the log holds something to hand
-- in (Journey.available, on the advisor's last result): the turn-in entry continues it
-- (Guide.continue, the journey kept).
function Journey.continuable()
  return midRoute() and availableLast()
end

local TURN_IN = L["Turn in finished quests"]
local NONE = L["You have no quests to turn in."]

-- The turn-in entry (the book's button, the menus' item): label, enabled, tooltip title, text.
-- It is there whenever this module is; Journey.available is read once.
--   * the guide paused in the middle of a journey: "Continue turn-in route" (Journey.continuable);
--   * else nothing to turn in: "Turn in finished quests" greyed out, "You have no quests to turn
--     in." (the paused journey's "Continue turn-in route" too);
--   * no journey: "Turn in finished quests", what a click does;
--   * one runs: the same label greyed out, "Turn-in route · 5 of 12" and the way back.
function Journey.entry()
  local available = availableLast()
  if midRoute() then
    local label = L["Continue turn-in route"]
    return label, available, label,
      available and L["The turn-in route goes on from where you are: the waypoint points at its next stop again."]
        or NONE
  end
  if not available then return TURN_IN, false, TURN_IN, NONE end
  if not Journey.running() then
    return TURN_IN, true, TURN_IN,
      L["Plans the shortest route to hand in your finished quests. The waypoint leads you from stop to stop."]
  end
  return TURN_IN, false, Journey.headline() or TURN_IN,
    Locale.format("The turn-in route is running. Click %s to go back to your leveling quests.",
      L["Resume leveling guide"])
end

-- The steps left from the from-th (1: the current one), n of them (all without n), as the plan
-- made them (Engine/Journey.lua: { kind, mapID, x, y, label, to, quests, npcID, seconds, arrive }).
-- A new list each call; the steps themselves are read only.
function Journey.steps(from, n)
  local out = {}
  if not steps then return out end
  from = math.max(1, math.floor(tonumber(from) or 1))
  local last = #steps
  if tonumber(n) then last = math.min(last, from + math.floor(n) - 1) end
  for i = from, last do out[#out + 1] = steps[i] end
  return out
end

local function db() return ns.Advisor and ns.Advisor.db end

-- A step as the guide's target ({ mapID, x, y, questID, kind, label, actions }, Guide.target's
-- shape): a turn-in with every quest of the step as its actions; a ride with kind "travel" and
-- travel = { kind, to, label, departure }, no quest, its label in the section's words (its title:
-- a flight's "Go to the flight master in …, fly to …", where the waypoint is). A swim points at its
-- landing: the leg is priced as swum from its start, which may lie inland.
function Journey.targetOf(step)
  if type(step) ~= "table" then return nil end
  if step.kind == "turnin" then
    local actions = {}
    for i, id in ipairs(step.quests) do actions[i] = { id, "turnin" } end
    local id = step.quests[1]
    local q = method(db(), "quest", id)
    return { mapID = step.mapID, x = step.x, y = step.y, questID = id, kind = "turnin",
      label = ns.Util.name("quest", id, type(q) == "table" and q.name or nil), actions = actions }
  end
  local p = step.kind == "swim" and type(step.arrive) == "table" and step.arrive or step
  local travel = { kind = step.kind, to = step.to, label = step.label, departure = step.departure }
  local TB = ns.UI.TaskBox
  local m = type(TB) == "table" and call(TB.model, { travel = travel }, db(), nil, nil, ns.Util.name) or nil
  return { mapID = p.mapID, x = p.x, y = p.y, kind = "travel", travel = travel,
    label = type(m) == "table" and (m.words or m.title) or step.label }
end

-- The current step as the guide's target, or nil without a journey. The same table until the
-- steps change.
function Journey.target()
  if not steps then return nil end
  target = target or Journey.targetOf(steps[1])
  return target
end

---------------------------------------------------------------------------
-- Where the player is.
---------------------------------------------------------------------------
-- -> mapID, x, y (0-100) on the nearest map the data knows (TravelMemory.playerSpot); without a
-- readable position the player's readable map alone (x, y nil), as TravelMemory reads it; nil
-- without either.
local function here()
  local TM = ns.TravelMemory
  if type(TM) == "table" then
    local m, x, y = call(TM.playerSpot)
    if m ~= nil then return m, x, y end
  end
  return type(C_Map) == "table" and number(call(C_Map.GetBestMapForUnit, "player")) or nil
end

local onTaxi = ns.Util.onTaxi

---------------------------------------------------------------------------
-- Planning.
---------------------------------------------------------------------------
-- The player's state read now (Adapter.snapshot), the quests gone during the journey left out of
-- its log -> state, whether the log read empty; nil without a log.
local function readNow(data)
  local A = ns.Advisor
  local state = ns.Adapter.snapshot(A.api or ns.Adapter.realApi(), ns.db, ns.chardb, data)
  local log = type(state) == "table" and state.log
  if type(log) ~= "table" then return nil end
  local empty = next(log) == nil
  for id in pairs(gone) do log[id] = nil end
  return state, empty
end

-- The plan from where the player stands now -> plan | nil, reason, whether the log read empty, the
-- zone it was planned in, without a plan the quests left to the player (Journey.plan's skipped),
-- and the known flight points it was planned with (TravelMemory.flights; nil when unread). The
-- quests gone during the journey are left out of the log read.
local function planNow()
  local data = db()
  if not data then return nil, "nowhere" end
  local state, empty = readNow(data)
  if not state then return nil, "nowhere" end
  -- a map the data does not know (an inn's): the spot on its parent zone
  if state.mapID == nil or method(data, "zone", state.mapID) == nil then
    local m, x, y = here()
    if m and method(data, "zone", m) ~= nil then state.mapID, state.x, state.y = m, x, y end
  end
  local TM = ns.TravelMemory
  local opts = type(TM) == "table" and call(TM.opts, data) or nil
  -- the order job's slices are timed (follow)
  if type(opts) == "table" and type(debugprofilestop) == "function" then opts.clock = debugprofilestop end
  -- sliced: today's order now, and the job that finds the fastest one (follow)
  local plan, reason, skipped = ns.Journey.plan(data, state, opts, true)
  return plan, reason, empty, state.mapID, skipped, type(opts) == "table" and opts.flights or nil
end

-- steps[1] became current with the player in `zone` (nil: unknown): a ride into that zone lands
-- by the zone only once they have left it.
local function becameCurrent(zone)
  local s = steps and steps[1]
  inTo = s ~= nil and zone ~= nil and s.to == zone
end

-- Takes a plan, made in zone mapID: its steps are the journey's from now on.
local function take(plan, mapID)
  steps, lastZone, landedIn, waiting, retryOnLog = plan.steps, mapID, nil, false, false
  followed, fresh = plan, true
  becameCurrent(mapID)
end

-- The rest of plan's order job, one slice per frame (Core/Scheduler.lua: never in combat). When it
-- is done, the fastest order (job.result) takes the route's place while the route is still plan's
-- with nothing done on it (fresh): the guide's target may move then, a frame or a few after the
-- route was made. Once a step is done or a quest handed in, the route keeps its order (its steps
-- done stay done; the order was planned from where the route began). A job whose route was replaced
-- or stopped is dropped; one that breaks leaves today's order (the scheduler reports it once).
local function swapLater(plan, job)
  local S = ns.Advisor and ns.Advisor.scheduler
  if not S then return end
  pcall(S.addJob, S, function()
    if followed ~= plan then return true end
    local ok, done = pcall(job.run)
    if not ok or done then plan.job = nil end -- done (or broken): its graph goes
    if not ok then error(done, 0) end
    if not done then return false end
    if fresh and job.result ~= plan then
      steps, followed = job.result.steps, job.result
      becameCurrent((here()))
      notify("step")
    end
    return true
  end)
end

-- Follows a plan made now in zone mapID (Journey.plan's sliced plan: today's order, and its job
-- that finds the fastest order, Engine/JourneyOrder.lua). Out of combat the job's first slice runs
-- now (at most Tuning.ROUTE_IMPROVE_SLICE_MS): when that finishes it, as it does for the usual
-- number of stops, the route is the fastest order at once; else it is today's order until the job
-- is done (swapLater). -> the plan followed
local function follow(plan, mapID)
  local job = plan.job
  if job and not ns.Util.inCombat() then
    local ok, done = pcall(job.run)
    if not ok or done then plan.job = nil end -- done (or broken): its graph goes
    if not ok then
      ns.Util.report(done)
      job = nil
    elseif done then
      plan, job = job.result, nil
    end
  end
  take(plan, mapID)
  if job then swapLater(plan, job) end
  return plan
end

local function hasTurnin()
  for i = 1, #steps do
    if steps[i].kind == "turnin" then return true end
  end
  return false
end

-- A new plan from here; false (the steps stay) when none can be made.
local function replan()
  local plan, _, _, mapID = ns.Util.safe(planNow)
  if not plan then return false end
  follow(plan, mapID)
  return true
end

local function questNames(data, ids)
  local names = {}
  for i = 1, math.min(#ids, NAMES_MAX) do
    local q = method(data, "quest", ids[i])
    names[i] = ns.Util.name("quest", ids[i], type(q) == "table" and q.name or nil) or tostring(ids[i])
  end
  return ns.Util.nameList(names, NAMES_MAX, #ids)
end

local flightsHinted = false -- the no-flight-point hint was said this session

-- With no known flight point (flights: the list the plan used, empty), says once a session how
-- the route learns them. Unread flights (nil) say nothing.
local function hintFlights(flights)
  if flightsHinted or type(flights) ~= "table" or next(flights) ~= nil then return end
  flightsHinted = true
  ns.Util.say(L["Open any flight master's map once so the route can use your flight paths."])
end

-- Says the quests left to the player (none: nothing).
local function sayYourself(ids)
  if type(ids) == "table" and #ids > 0 then
    ns.Util.say(Locale.format("Turn in yourself: %s", questNames(db(), ids)))
    return true
  end
  return false
end

-- Nothing to turn in (a start or a continue with nothing to hand in, a saved journey whose
-- quests went during a /reload): the journey ends quietly, chat says so once ("You have no
-- quests to turn in.", or the quests left to the player: skipped) and the leveling guide resumes
-- (Guide.resumeLeveling: on when off, resumed when paused). -> false, "nothing"
local function noTurnIns(skipped)
  Journey.stop("nothing")
  if not sayYourself(skipped) then ns.Util.say(NONE) end
  local G = ns.UI.Guide
  if type(G) == "table" then G.resumeLeveling() end
  return false, "nothing"
end

-- Plans from where the player stands and follows the plan: true; or false, reason. "nothing": no
-- completed quest with a reachable turn-in (the ones it cannot route are said as "Turn in
-- yourself"): back to the leveling guide (noTurnIns), a running journey ended. "nowhere": no zone
-- of the data or no position here, said in chat. On success it says the stops and the minutes,
-- the quests left to the player and, with no known flight point, once a session how the route
-- learns them (hintFlights); the guide is turned on (it stays on after the journey) and
-- continued at the first step. A journey running already starts again from here.
function Journey.start()
  for id in pairs(gone) do gone[id] = nil end
  local plan, reason, _, mapID, skipped, flights = ns.Util.safe(planNow)
  if not plan then
    if reason == "nothing" then return noTurnIns(skipped) end
    ns.Util.say(L["Can't plan a turn-in route from here."])
    return false, "nowhere"
  end
  passed = 0
  plan = follow(plan, mapID)
  setFlag(true)
  local stops = 0
  for _, s in ipairs(steps) do
    if s.kind == "turnin" then stops = stops + 1 end
  end
  local minutes = math.max(1, math.floor((tonumber(plan.seconds) or 0) / 60 + 0.5))
  ns.Util.say(Locale.plural(stops, "Turn-in route: %d stops, about %d min.", stops, minutes))
  sayYourself(plan.skipped)
  hintFlights(flights)
  notify("start")
  local G = ns.UI.Guide
  if type(G) == "table" then
    if G.enabled() then G.continue() else G.setEnabled(true) end
  end
  return true
end

-- Ends the journey (why: "done" after the last turn-in and "manual", which say so in chat;
-- anything else is quiet: "removed" the last stop abandoned, "guide" the guide turned off,
-- "nothing" nothing left to turn in, said by noTurnIns) and clears the saved flag, a journey
-- waiting to be planned again after a reload included; the guide goes back to the route.
function Journey.stop(why)
  local was = Journey.running()
  steps, passed, lastZone, landedIn, inTo, waiting, retryOnLog, target = nil, 0, nil, nil, false, false, false, nil
  followed, fresh = nil, false
  for id in pairs(gone) do gone[id] = nil end
  setFlag(false)
  if not was then return end
  if why == "done" then ns.Util.say(L["Turn-in route done."])
  elseif why == "manual" then ns.Util.say(L["Turn-in route stopped."]) end
  notify("stop", why)
end

-- The steps changed: the guide and the section follow. With no turn-in left it is done, or (the
-- last one abandoned: handedIn false) it just ends.
local function changed(handedIn)
  if hasTurnin() then
    notify("step")
  else
    Journey.stop(handedIn and "done" or "removed")
  end
end

-- "Continue turn-in route": the guide resumes on the journey (Guide.continue, the steps kept)
-- while the log, read now (the advisor's last result may be older), holds something to hand in;
-- with nothing left, back to the leveling guide (noTurnIns). A log that cannot be read continues.
function Journey.continue()
  local data = db()
  local state = data and ns.Util.safe(readNow, data)
  if state and not Journey.available(state, data) then
    noTurnIns()
    return
  end
  local G = ns.UI.Guide
  if type(G) == "table" then G.continue() end
end

-- The turn-in entry's click (Menu.turnIn: the book's button, the menus' item). The guide paused in
-- the middle of a journey: it continues it (Journey.continue). No journey: it starts one
-- (Journey.start). A journey otherwise running (the entry greyed out) is left alone: the client
-- sends a disabled button no click, and a click that comes anyway starts no second route. The
-- greyed-out "nothing to turn in" entry clicked anyway goes the same ways, which read the log
-- afresh.
function Journey.click()
  if midRoute() then
    Journey.continue()
  elseif not Journey.running() then
    Journey.start()
  end
end

---------------------------------------------------------------------------
-- Turn-ins.
---------------------------------------------------------------------------
-- steps[i] leaves the route: the current one is passed, a later one plans again (the rides to it
-- may lead nowhere now). The guide and the section follow (changed).
local function dropStep(i, handedIn)
  table.remove(steps, i)
  fresh = false
  if i == 1 then
    passed = passed + 1
    becameCurrent((here()))
  elseif hasTurnin() then
    replan()
  end
  changed(handedIn)
end

-- A quest handed in (handedIn) or gone from the log leaves its step; an emptied step goes
-- (dropStep).
local function onQuestGone(id, handedIn)
  gone[id] = true
  for i = 1, #steps do
    local s = steps[i]
    local qs = s.kind == "turnin" and s.quests or nil
    for k = 1, qs and #qs or 0 do
      if qs[k] == id then
        table.remove(qs, k)
        fresh = false
        if #qs == 0 then dropStep(i, handedIn) else changed(handedIn) end
        return
      end
    end
  end
end

-- "Skip this turn-in" (0.9.1, the Leveling Advisor section's step menu): the stop that hands in
-- quests `quests` (a list of quest IDs, as the menu saw the stop) leaves the running route with
-- them. Matched by its quests, not by the table: a route planned again since (a later stop gone, the
-- order job's fastest order) has new stops. The quests stay in the log (finished, still worth
-- handing in later) and this route plans them no more (gone). An emptied stop goes (dropStep: the
-- current one moves the route on, a later one plans again; the last one ends the route quietly).
-- True when a stop of the route had them.
function Journey.skip(quests)
  if not steps or type(quests) ~= "table" then return false end
  local skip = {}
  for _, id in ipairs(quests) do skip[id] = true end
  for i = 1, #steps do
    local qs = steps[i].kind == "turnin" and steps[i].quests or nil
    local hit = false
    for k = qs and #qs or 0, 1, -1 do
      if skip[qs[k]] then
        gone[qs[k]] = true
        table.remove(qs, k)
        hit = true
      end
    end
    if hit then
      fresh = false
      if #qs == 0 then dropStep(i, false) else changed(false) end
      return true
    end
  end
  return false
end

---------------------------------------------------------------------------
-- Travel and the path.
---------------------------------------------------------------------------
-- Whether travel step s (steps[1]) has landed, the player at (zone, x, y): Journey.landed, with
-- whether they stood in its `to` zone since it became current (inTo).
local function landed(s, zone, x, y, taxi, data)
  return ns.Journey.landed(data, s, zone, x, y, taxi, inTo)
end

-- On the planned path: the current step's zone or its `to`, the next step's zone, or the zone the
-- last ride landed in (the player walks on from there).
local function onPath(zone)
  local cur, nxt = steps[1], steps[2]
  return zone == cur.mapID or zone == cur.to or (nxt ~= nil and zone == nxt.mapID) or zone == landedIn
end

-- The player moved to a new zone, sub-zone or spot, or came off the taxi: travel steps that
-- landed are done, and a new zone off the path (not seen from the air) plans again. Where a ride
-- landed is on the path.
local function onMove()
  local data = db()
  if not (steps and data) then return end
  local zone, x, y = here()
  if zone == nil then return end
  if steps[1] and zone ~= steps[1].to then inTo = false end
  local taxi = onTaxi()
  local moved = false
  -- On the taxi the current flight is taken (1.3.0, the owner: the waypoint left on the town flown
  -- from drew the line wrong): the guide points at the next step from the air, and where the flight
  -- lands is on the path.
  if taxi and steps[1] and steps[1].kind == "flight" then
    landedIn = steps[1].to
    table.remove(steps, 1)
    passed = passed + 1
    moved, fresh = true, false
    becameCurrent(zone)
  end
  while steps[1] and landed(steps[1], zone, x, y, taxi, data) do
    landedIn = steps[1].to
    table.remove(steps, 1)
    passed = passed + 1
    moved, fresh = true, false
    becameCurrent(zone)
  end
  if moved then
    lastZone = zone
  elseif steps[1] and zone ~= lastZone and not taxi then
    lastZone = zone
    if method(data, "zone", zone) ~= nil and not onPath(zone) and replan() then moved = true end
  end
  if moved then changed(true) end
end

---------------------------------------------------------------------------
-- Across a reload.
---------------------------------------------------------------------------
-- The saved journey planned again from here, quietly. Nothing left: back to the leveling guide,
-- said once (noTurnIns). Nowhere to plan from (an instance, no position): the next zone tries
-- again. early: the login's first PLAYER_ENTERING_WORLD, when an empty quest log may not be read
-- yet: its first update tries once more.
local function restore(early)
  local plan, reason, empty, mapID, skipped = ns.Util.safe(planNow)
  if plan then
    passed = 0
    follow(plan, mapID)
    notify("step")
    return
  end
  waiting, retryOnLog = false, false
  if reason == "nothing" then
    if early and empty then
      retryOnLog = true
    else
      noTurnIns(skipped)
    end
    return
  end
  waiting = true
end

---------------------------------------------------------------------------
-- Wiring: each handler returns at once while no journey runs.
---------------------------------------------------------------------------
local on = ns.Events.on

on("QUEST_TURNED_IN", function(questID)
  local id = steps and number(questID)
  if id then onQuestGone(id, true) end
end)
-- A quest gone from the log: handed in when the client has flagged it completed (it may report
-- the removal first), else abandoned.
on("QUEST_REMOVED", function(questID)
  local id = steps and number(questID)
  if not id then return end
  local Q = C_QuestLog
  local done = type(Q) == "table" and ns.Util.readable(call(Q.IsQuestFlaggedCompleted, id)) == true
  onQuestGone(id, done)
end)
-- The guide turned off ends the journey (a pause keeps it).
ns.Settings.onChange(function(key, value)
  if key == "guide" and value ~= true and Journey.running() then
    Journey.stop("guide")
  end
end)
-- PLAYER_CONTROL_LOST: the taxi starts (the flight is taken at once, before any zone is crossed).
for _, event in ipairs({ "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "PLAYER_CONTROL_GAINED", "PLAYER_CONTROL_LOST" }) do
  on(event, onMove)
end
on("ZONE_CHANGED_NEW_AREA", function()
  if steps then
    onMove()
  elseif waiting then
    restore(false)
  end
end)
on("PLAYER_ENTERING_WORLD", function(isLogin)
  if steps then
    onMove()
  elseif waiting or flagged() then
    restore(ns.Util.readable(isLogin) == true)
  end
end)
on("QUEST_LOG_UPDATE", function()
  if not retryOnLog then return end
  retryOnLog = false
  restore(false)
end)
