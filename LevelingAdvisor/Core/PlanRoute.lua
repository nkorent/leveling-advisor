local _, ns = ...

-- The route across zones (0.9.0 Task 3, split out of Core/Plan.lua): the plan the guide follows,
-- advanced once per result (Plan.onResult, from Advisor.compute) and only read by the rest
-- (Advisor.routePlan). Its state is Plan.route; the plans themselves are Core/Plan.lua's.
local Plan = ns.Plan
if not (Plan and Plan.route) then return end

local Advisor = ns.Advisor
local Rules, Legs = ns.PlanRules, ns.PlanLegs
local EMPTY = {}
local route = Plan.route
local firstOpen, inZone, without, scan = Rules.firstOpen, Rules.inZone, Rules.without, Rules.scan
local onTaxi = ns.Util.onTaxi

---------------------------------------------------------------------------
-- The route (0.9.0 Task 3): the plan the guide follows across zones. Plan.onResult advances it
-- once per result (from Advisor.compute, while the route is followed); Advisor.routePlan only
-- reads it.
--   * It goes on with the top recommended zone's plan, or when that has no step left to do (its
--     route ran out), with the next recommended zone's that has one; the top zone's when none has.
--   * A zone it goes on in now and did not before (a re-rank, or the zone before it ran out or
--     was finished) is a trigger: its plan, made for an earlier result away from it, is made again
--     from here, once.
--   * Finishing: when the top zone has moved away from the zone the route went on in (at the
--     first result: the player's own, when recommended) while the player is still there, that
--     zone's plan first finishes the quests in their log: it keeps their steps (objectives,
--     turn-ins) and drops the pickups not taken yet (finish). A stray result away is tolerated as
--     2c's off-route rule tolerates it (Tuning.ROUTE_OFF_RESULTS results away, the plan's away
--     count); after that the route goes on, and the zone is let go: back there, the route stays
--     (1.2.0: only the zone prompt takes it back). The zone first again makes its whole route
--     again; while it finishes, the zone it goes on to is pinned (Plan.travelTo), so that takes a
--     "Stay here?" (question below).
--   * The committed zone (1.2.0, the owner's rule of 2026-12-03: the route's zone never changes on
--     its own when the player changes zone or level). route.zone changes only on the first plan,
--     as the route goes on in its zone (its route ran out, or with the player there it counts
--     fewer than Tuning.HERE_MIN_QUESTS quests: "it follows the steps and then leads you on"),
--     and through Plan.commit (the zone prompt's answer, Recalculate route). Arriving in it is the
--     plan itself. While the player is elsewhere, it holds ZoneScore's pin (Plan.travelTo:
--     state.travelTo), so neither the zone they are in nor a re-rank takes the route over: off
--     the way its legs lead there, the legs are made again from where they stand (checkPlan) and
--     the trip goes on. A pause, a Turn-in route or the guide off keep it; the guide resuming
--     makes its legs again from where the player stands (Advisor.resumeRoute).
--   * The zone prompt's question (UI/ZonePrompt.lua asks it; question below).
---------------------------------------------------------------------------

-- Whether the plan has an action left to do in `state` of a quest in the player's log (its
-- pickup done: an objective or a turn-in).
local function logLeft(plan, state, db)
  local log = type(state.log) == "table" and state.log or EMPTY
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      if log[a[1]] ~= nil and not Advisor.actionDone(a[1], a[2], state, a[3])
          and not Advisor.questDropped(db, a[1], state) then
        return true
      end
    end
  end
  return false
end

-- The plan keeps only the steps of the quests in the player's log in `state` (finishing them): a
-- quest not taken yet goes, its pickup and the rest. Its views redraw on a later frame.
local function finish(plan, state, db)
  local log, skip, quests = type(state.log) == "table" and state.log or EMPTY, {}, {}
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      if log[a[1]] == nil then skip[a] = true else quests[a[1]] = true end
    end
  end
  plan.steps, plan.quests, plan.finishing = without(plan.steps, state, skip, plan.priced, db), quests, true
  Plan.tellLater(plan.mapID, plan)
end

-- The player's zone when it is a recommended one, else nil.
local function rankedHere(zones, state)
  for _, z in ipairs(zones) do
    if z.mapID == state.mapID then return z.mapID end
  end
  return nil
end

-- Whether the player is at zone `home`'s plan (in the zone), or away from it for fewer results
-- than 2c's off-route rule counts while it finishes (it still has its origin).
local function near(plan, home, state)
  if plan == nil then return state.mapID == home end
  return inZone(plan, state) or (plan.finishing and plan.origin ~= nil) or false
end

-- Zone `home`'s plan finishing the quests in the log for result `last` (the top zone is another
-- one), or nil. Read (checked for this result, made again when stale) only while it may finish
-- something: a plan whose log quests are done is not made again here.
local function finishing(home, zones, state, db)
  if home == nil or zones[1].mapID == home then return nil end
  local plan = Advisor.cachedPlan(home)
  if not near(plan, home, state) or (plan and not logLeft(plan, state, db)) then return nil end
  plan = Advisor.plan(home)
  if not (plan and near(plan, home, state) and logLeft(plan, state, db)) then return nil end
  if not plan.finishing then finish(plan, state, db) end
  return plan
end

-- Whether the guide does not run the route now: it is off, paused, or a Turn-in route runs. The
-- route's trip waits meanwhile (checkPlan counts no off-route result). The guide says so itself
-- (Plan.holdWhen: UI/Guide.lua), so the plan reads no UI module; with no one to say, the route is
-- held.
local holdsRoute
local function held()
  return holdsRoute == nil or ns.Util.call(holdsRoute) ~= false
end
Plan.held = held

-- fn() -> true while the guide does not run the route (off, paused, or behind a Turn-in route),
-- false while it does.
function Plan.holdWhen(fn)
  holdsRoute = fn
end

-- The top recommended zone's plan, or the first with a step left to do; nil without a plan (in
-- combat, before one is made).
local function chooseRoute(zones, state, db)
  local first
  for _, z in ipairs(zones) do
    local plan = z.mapID ~= nil and Advisor.plan(z.mapID) or nil
    if not plan then break end
    first = first or plan
    if firstOpen(plan, state, db) then return plan end
  end
  return first
end

---------------------------------------------------------------------------
-- The zone prompt's question (1.2.0): route.ask, { kind, mapID, quests } or nil, made once per
-- result (Plan.onResult) and answered through Plan.commit or Plan.decline (UI/ZonePrompt.lua).
--   * The zone the player is in (route.here) is a leveling zone of theirs (ZoneScore's `here`).
--     They enter another after Tuning.ROUTE_OFF_RESULTS results in a row there (route.into,
--     route.intoN), as the re-plan's rule counts them: a step over a border and back is no entry,
--     and leaves the zone's question and its answer as they are. A result on a map that is no
--     leveling zone of theirs (a city, an instance, the sea, the other faction's zone) neither
--     enters nor leaves one, and nothing is entered or left while they are dead or a ghost (the
--     revive run).
--   * "zone": they entered a zone that is not the zone the route is committed to (while it
--     finishes a zone, the zone it goes on to), not on the planned way there (PlanLegs.offPath's
--     way), and that counts Tuning.HERE_MIN_QUESTS quests or more for them now (it would rank
--     first). Judged on the first result there out of the air and off any ride (route.intoAsk),
--     before the legs are made again from it, and asked once they have entered it; never judged
--     while they are outside a zone the route still finishes (its next result goes on from where
--     they stand). A zone the route went on from or chose while they stood there is not judged.
--   * "level": the route went on from the zone they are in (route.from: it went on to another zone,
--     or began finishing this one) while it counted fewer quests, and now it counts enough again,
--     after a level up or a new quest there: "Stay here?".
--   * A timed quest (Adapter.timeLeft) taken into the log of the zone they are in, while that zone
--     is not the route's, asks "zone" again, though it was judged or answered no (the final
--     review's Minor 7: the route would lead away from it while its timer runs). The timed quests
--     of the session's first result are no news (route.timed).
-- A question stands while the player is in its zone, and goes once that zone is committed or
-- counts too few, or they leave it. Answered no, it is not asked again until they have left the
-- zone and come back.
---------------------------------------------------------------------------

-- Whether the player is on the way the plan's legs lead to its zone: a zone passed through on it.
local function onWay(plan, state, db)
  if plan.legs == nil then return false end
  local current = scan(plan, state, db)
  return not Legs.offPath(plan, state, db, current and plan.steps[current])
end

-- Whether the player is dead or a ghost (UnitIsDeadOrGhost), read fail-soft.
local function dead()
  return ns.Util.readable(ns.Util.call(UnitIsDeadOrGhost, "player")) == true
end

-- Whether a zone can be judged now: `judge` (not outside a zone being finished), out of the air and
-- off the ride of `plan`'s legs.
local function judgeable(plan, judge)
  return judge and not onTaxi() and not Advisor.boarded(plan)
end

-- Whether a timed quest of zone mapID (the data's zone) came into the log in `state` since the
-- last check (route.timed: the timed quests seen; at the session's first, all of them, none new).
local function timedTaken(state, db, mapID)
  local first, found = route.timed == nil, false
  route.timed = route.timed or {}
  local seen = route.timed
  for id, e in pairs(type(state.log) == "table" and state.log or EMPTY) do
    local left = type(e) == "table" and tonumber(e.timeLeft)
    if left and left > 0 and not seen[id] then
      seen[id] = true
      local q = not first and ns.Util.method(db, "quest", id)
      if type(q) == "table" and q.zone == mapID then found = true end
    end
  end
  return found
end

-- route.ask for result `last` (the rules above): `plan` is the route's plan for it, `changed`
-- true when the route went on from where the player stands with it, `judge` false while they are
-- outside the zone the route finishes.
local function question(last, state, db, plan, changed, judge)
  if changed then route.from = nil end
  -- the optimised guide (1.9.0) names the zone itself: nothing to ask
  if ns.Guided and ns.Guided.leads(db, state) then
    route.ask = nil
    return
  end
  if dead() then return end
  local here, mapID = type(last.rec) == "table" and last.rec.here, state.mapID
  if not (type(here) == "table" and mapID ~= nil and here.mapID == mapID) then return end
  local quests = tonumber(here.quests) or 0
  local enough = quests >= ns.Tuning.HERE_MIN_QUESTS
  if route.here == nil then route.here, route.judged = mapID, true end -- the session's first result
  if mapID ~= route.here then
    if route.into ~= mapID then route.into, route.intoN, route.intoAsk = mapID, 0, nil end
    route.intoN = route.intoN + 1
    if changed then
      route.intoAsk = false
    elseif route.intoAsk == nil and judgeable(plan, judge) then
      route.intoAsk = not onWay(plan, state, db)
    end
    if route.intoN < ns.Tuning.ROUTE_OFF_RESULTS then return end
    -- entered: the zone left takes its question and its answer along
    route.here, route.judged, route.ask, route.from = mapID, route.intoAsk ~= nil, nil, nil
    if route.intoAsk then route.ask = { kind = "zone", mapID = mapID, quests = quests } end
  elseif changed then
    route.judged, route.from = true, not enough and mapID or nil
  elseif not route.judged and judgeable(plan, judge) then
    route.judged = true
    if not onWay(plan, state, db) then route.ask = { kind = "zone", mapID = mapID, quests = quests } end
  end
  route.into = nil
  if timedTaken(state, db, mapID) and route.ask == nil then
    route.ask = { kind = "zone", mapID = mapID, quests = quests }
  end
  local goal = route.finish == route.zone and route.next or route.zone
  if mapID == goal or not enough then
    route.ask = nil
  elseif route.ask then
    route.ask.quests = quests
  elseif route.from == mapID then
    route.ask = { kind = "level", mapID = mapID, quests = quests }
  end
end

-- The route's zone kept for the character (1.2.0, the owner reloads often): LevelingAdvisorCharDB.route
-- = { zone, finish, next, from }, written once per result and on an answer (save), and read back
-- once at login or a /reload, before the first result (restore). Its zone is pinned on that result
-- as before (Plan.travelTo), so the first plan keeps it while it still ranks for the character
-- (ZoneScore pins only a zone with quests to rank); else that plan chooses afresh, as without one.
-- A zone being finished is finished on, and its "Stay here?" still asks.
local function save()
  local c = ns.chardb
  if type(c) ~= "table" then return end
  local kept = c.route
  if type(kept) ~= "table" then
    kept = {}
    c.route = kept
  end
  kept.zone, kept.finish, kept.next, kept.from = route.zone, route.finish, route.next, route.from
end

local function restore()
  local kept = type(ns.chardb) == "table" and ns.chardb.route
  if type(kept) ~= "table" or route.zone ~= nil then return end
  route.zone, route.finish = tonumber(kept.zone), tonumber(kept.finish)
  route.next, route.from = tonumber(kept.next), tonumber(kept.from)
end
ns.Init.onReady(restore)

-- The route goes on with result `last` (Advisor.compute, once per result, while it is followed).
-- In combat before its plan was made it waits (Plan.follow after the fight).
local function advance(last)
  route.at, route.fresh = last, nil
  route.held = held()
  local zones = type(last.rec) == "table" and last.rec.zones
  if type(zones) ~= "table" or zones[1] == nil then
    route.zone, route.ask = nil, nil
    return
  end
  local state, db = last.state or EMPTY, Advisor.db
  local home = route.zone or rankedHere(zones, state)
  -- the optimised guide (1.9.0) goes on in its own order: no zone is finished first
  local guided = ns.Guided and ns.Guided.leads(db, state)
  if guided then route.finish, route.next = nil, nil end
  local plan = not guided and finishing(route.finish, zones, state, db) or nil
  if not guided and not plan and home ~= route.finish then plan = finishing(home, zones, state, db) end
  if plan then
    -- begun now: the route goes on from here, to the zone ranked first (pinned from now on, the
    -- player in the zone too: Plan.travelTo)
    local begun = route.finish ~= plan.mapID
    if begun then route.next = zones[1].mapID end
    route.zone, route.finish = plan.mapID, plan.mapID
    question(last, state, db, plan, begun, inZone(plan, state))
    return
  end
  -- finished (or its zone first again): nothing left to come back for
  local fin = route.finish
  if fin and (state.mapID == fin or zones[1].mapID == fin) then route.finish = nil end
  local chosen = chooseRoute(zones, state, db)
  if not chosen then
    route.at = nil
    return
  end
  local changed = chosen.mapID ~= route.zone
  if changed then
    local was = route.zone and Plan.planOf(route.zone)
    if was and was.finishing then Plan.replan(was) end -- its whole route when it is read again
    -- gone on while the player is away from the zone it finished: a return there takes the route
    -- back only through the prompt
    if route.finish ~= nil and route.finish ~= chosen.mapID then route.finish = nil end
    route.zone = chosen.mapID
    if chosen.refs.made ~= last and not inZone(chosen, state) then
      Plan.replan(chosen, state)
      chosen = Advisor.plan(chosen.mapID) or chosen
    end
  elseif chosen.finishing then
    Plan.replan(chosen, state)
    chosen = Advisor.plan(chosen.mapID) or chosen
  end
  -- judged on the way as it was before a resume makes the legs again from here
  question(last, state, db, chosen, changed, true)
  local away = chosen.legs ~= nil and not inZone(chosen, state)
  if route.resume and not route.held and not (away and onTaxi()) then
    route.resume = nil
    if away then Legs.resume(chosen, state, db) end
  end
end

function Plan.onResult(last)
  advance(last)
  save()
end

-- The zone the route is committed to, pinned in the result for `state` (Advisor.compute:
-- state.travelTo): while it finishes a zone's quests, the zone it goes on to after (route.next,
-- the player in the zone being finished too); else route.zone while the player stands elsewhere.
-- nil in it, before the first plan, and for a result ranked afresh (Plan.commit).
function Plan.travelTo(state)
  local zone = route.zone
  if zone == nil or route.fresh then return nil end
  if route.finish == zone then return route.next end
  if type(state) == "table" and state.mapID == zone then return nil end
  return zone
end

-- The route is committed to zone mapID (the zone prompt's "Plan here" and "Stay here"), or with
-- mapID nil to the zone ranked first on the next result, ranked as on the first plan with nothing
-- pinned (Recalculate route): Advisor.planFromHere. A zone being finished is let go, its whole
-- route made again when it is read again; the question is answered.
function Plan.commit(mapID)
  local fin = route.finish and Plan.planOf(route.finish)
  if fin and fin.finishing then Plan.replan(fin) end
  route.finish, route.next, route.ask, route.judged, route.into = nil, nil, nil, true, nil
  if mapID then route.zone = mapID else route.fresh = true end
  save()
end

-- The zone prompt's question for the last result the route went on with (the rules above), or nil.
function Plan.question() return route.ask end

-- The question answered no ("Keep my route", "Keep going", Escape): not asked again until the
-- player has left its zone and come back (an entry: the rules above).
function Plan.decline()
  route.ask, route.from = nil, nil
  save()
end

-- The guide resumed following the route (a pause or a Turn-in route ended, or it was turned on):
-- on the next result the route's legs are made again from where the player stands.
function Advisor.resumeRoute() route.resume = true end

-- The plan the route goes on with for the current result (the guide, the book's "Your route", the
-- section and the quest giver ribbon follow it), as Plan.onResult left it: nil when the route did
-- not go on with this result (not followed), without a recommended zone, or without its plan.
-- Changes nothing.
function Advisor.routePlan()
  local last = Advisor.last
  local zones = last and route.at == last and type(last.rec) == "table" and last.rec.zones
  if not (type(zones) == "table" and zones[1] ~= nil and route.zone ~= nil) then return nil end
  return Advisor.cachedPlan(route.zone)
end

-- Whether the route is followed: the guide on (running, paused or behind a Turn-in route), or
-- the book open (Advisor.isShown).
function Plan.followed()
  return ns.Settings.get("guide") == true or Advisor.isShown() == true
end

-- The route starts being followed (the guide turned on, the book opened: Advisor.setWindowShown),
-- or a fight it waited for is over: it goes on with the last result at once when it has not yet,
-- for the reads that follow.
function Plan.follow()
  local last = Advisor.last
  if last and route.at ~= last then Plan.onResult(last) end
end
-- turned on: the guide resumes the route (its legs go on from where the player stands)
ns.Settings.onChange(function(key, value)
  if key == "guide" and value == true then
    route.resume = true
    ns.Util.safe(Plan.follow)
  end
end)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if Plan.followed() then ns.Util.safe(Plan.follow) end
end)
