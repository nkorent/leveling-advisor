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
local firstOpen, inZone, without = Rules.firstOpen, Rules.inZone, Rules.without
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
--     count); after that the route goes on, and it finishes again once the player is back in the
--     zone with those quests still open. The zone first again makes its whole route again.
--   * The trip: while the route's plan leads to its zone (its legs, {} for a walk) and the player
--     is not there yet, that zone is pinned in the next result (state.travelTo: ZoneScore puts it
--     first), so a zone passed through does not take the route. It ends on arrival, when the
--     route goes on in another zone, or for one result when the player leaves the legs' way
--     (checkPlan's tripEnded: the zones are ranked as usual again). A pause, a Turn-in route or
--     the guide off keep it; the guide resuming makes its legs again from where the player stands
--     (Advisor.resumeRoute).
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

-- The route goes on with result `last` (Advisor.compute, once per result, while it is followed).
-- In combat before its plan was made it waits (Plan.follow after the fight).
function Plan.onResult(last)
  route.at = last
  route.held = held()
  local zones = type(last.rec) == "table" and last.rec.zones
  if type(zones) ~= "table" or zones[1] == nil then
    route.zone, route.trip = nil, nil
    return
  end
  local state, db = last.state or EMPTY, Advisor.db
  local home = route.zone or rankedHere(zones, state)
  local plan = finishing(route.finish, zones, state, db)
  if not plan and home ~= route.finish then plan = finishing(home, zones, state, db) end
  if plan then
    route.zone, route.finish, route.trip = plan.mapID, plan.mapID, nil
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
  if chosen.mapID ~= route.zone then
    local was = route.zone and Plan.planOf(route.zone)
    if was and was.finishing then Plan.replan(was) end -- its whole route when it is read again
    route.zone, route.trip = chosen.mapID, nil
    if chosen.refs.made ~= last and not inZone(chosen, state) then
      Plan.replan(chosen, state)
      chosen = Advisor.plan(chosen.mapID) or chosen
    end
  elseif chosen.finishing then
    Plan.replan(chosen, state)
    chosen = Advisor.plan(chosen.mapID) or chosen
  end
  local away = chosen.legs ~= nil and not inZone(chosen, state)
  if route.resume and not route.held and not (away and onTaxi()) then
    route.resume = nil
    if away then Legs.resume(chosen, state, db) end
  end
  route.trip = away and chosen.refs.tripEnded ~= last and chosen.mapID or nil
end

-- The zone the route leads the player to (pinned in the next result: Advisor.compute), or nil.
function Plan.travelTo() return route.trip end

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
