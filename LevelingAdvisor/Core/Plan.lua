local _, ns = ...

-- The plans (0.9.0 Task 2c and Task 3, moved out of Core/Advisor.lua): one route plan per zone,
-- shared by the guide, the book, the section and the map pins (Advisor.plan), each made on its
-- first read and checked once per advisor result (checkPlan). Split by what changes together:
--   * Core/PlanRules.lua  the rules: scan, targetOf, logMove, without, agrees ... as
--                         functions of plan, state and data (no state, no client call);
--   * Core/PlanLegs.lua   the legs that lead to a plan's zone (rides, boarding, off the way);
--   * Core/Plan.lua       this file: the plans' life cycle (made, checked, made again, swapped
--                         for the optimizer's order, swept, made from here on request), and the
--                         plan record below;
--   * Core/PlanRoute.lua  the route across zones, advanced once per result (Plan.onResult).
local Plan = {}
if not (ns.PlanRules and ns.PlanLegs and ns.PlanLegs.set) then return end
ns.Plan = Plan

local Advisor = ns.Advisor
local Rules, Legs = ns.PlanRules, ns.PlanLegs
local EMPTY = {}
local planKey, scan, targetOf, logMove = Rules.planKey, Rules.scan, Rules.targetOf, Rules.logMove
local inZone, dungeonOf, sameQuests, pricing = Rules.inZone, Rules.dungeonOf, Rules.sameQuests, Rules.pricing
local xpOf, without, agrees, untouched = Rules.xpOf, Rules.without, Rules.agrees, Rules.untouched
local lostActions, waitsLate, timedOrder = Rules.lostActions, Rules.waitsLate, Rules.timedOrder
local setLegs, followLegs, offPath = Legs.set, Legs.follow, Legs.offPath

local plans = {}
-- A plan nothing has read for this many advisor results is dropped when another plan is made (the
-- route's own are kept): its retained state is not worth keeping for a zone the player left.
local IDLE_RESULTS = 12
-- Weak values: the advisor results a plan knows by identity (the one it was made for, the last
-- it was checked against, the trip's end, the one its legs were made for). A plan must not keep a
-- result alive: its record holds every quest decoded for it, 0.5 to 1.3 MB per plan. The live
-- result is held by Advisor.last, so an identity test against it works the same.
local WEAK = { __mode = "v" }
-- The route across zones (Core/PlanRoute.lua: Plan.onResult): zone, the zone it goes on in; finish,
-- a zone whose quests in the log it finishes before leaving (kept while the player is away, to
-- finish on return); trip, the zone it leads the player to; at, the result it was advanced for;
-- held, the guide does not run it (paused, behind a Turn-in route, or off: the trip waits);
-- resume, make its legs again from where the player stands.
local route = {}
Plan.route = route

-- The plan record (newPlan makes it; every other field is set by the function named):
--   mapID        the zone it is for
--   steps        its route's steps, in order (Route.forZone's); progress marks actions done in place,
--                swapIn and finish replace the list
--   key          planKey of the result it was made for: another key makes it again
--   quests       { [questID] = true } of the steps' quests (logMove)
--   level, dungeon   the player's level and the recommended dungeon's key at the last comparison
--                (checkPlan sets `compare` when they change)
--   priced       { level, recordedXP } the steps' XP is counted at; repriced: they were priced again
--   checkedState the state of the result it was checked against before (logMove's `before`)
--   missing      { [questID] = true } of its quests that left the log complete on that result
--                without being completed (logMove); nil when none
--   lost         { [action] = true } of the actions dropped since (dropMissing): swapIn leaves them
--                out of the optimizer's order too
--   seen         Advisor.computes at its last read (sweep drops an idle plan)
--   strikes      advisor results in a row away from its zone, or off its legs' way
--                (Tuning.ROUTE_OFF_RESULTS)
--   stale, keep  made again on the next read; keep: the target the new plan starts with (replan)
--   compare      the route's quests are compared with a fresh route on the next read (Advisor.plan)
--   origin       where the player stood when it was made in its zone (or arrived there); nil
--                away from the zone
--   left         the player left its zone after it was made: made again, keeping no step, on return
--   finishing    it keeps only the steps of the quests in the log (PlanRoute: finish)
--   improving    its optimizer job is queued
--   refs         WEAK table of the results it knows by identity: made, checked, tripEnded, legsFor
--   legs, leg    the rides that lead to its zone from away (Journey.legs; {} for a walk, nil in the
--   legFrom, legSpot, inTo, boarded, boardedAt   zone or without a way) and the one under way;
--                where they were planned from, whether the player stands in the leg's zone, which leg
--                is boarded and when (PlanLegs)

local planListeners = {}

-- fn(mapID, plan): a plan's steps were replaced by the optimizer's full order, a few frames after
-- the plan was made (the actions done meanwhile left out; the plan's current step still first, or
-- with step 1 free and nothing done yet the order's own: swapIn). The views that show a plan
-- redraw, and the guide moves to its current step.
function Advisor.onPlan(fn)
  planListeners[#planListeners + 1] = fn
end

---------------------------------------------------------------------------
-- The plan the guide follows in order (0.9.0 Task 2c). Progress marks its actions done in
-- place: the current step is its first step with an action neither done nor ruled out (the
-- book's rule, UI.Model.route), and the order of the rest never changes. The plan is made again
-- (`stale`, on its next read; checkPlan, once per advisor result) only when
--   * a planned quest is ruled out, or nothing is left to do (the route may hold more now);
--   * a quest the plan has leaves the log without being turned in (abandoned);
--   * the bags come to hold a short quest's own need of a shared item, and the plan collects it
--     before the turn-in that quest now waits for (PlanRules waitsLate, 1.1.0 Task 8);
--   * the player is in another zone on Tuning.ROUTE_OFF_RESULTS results in a row (made again once
--     they are back: there is no start for it while away; a cave's or a building's map under the
--     zone is the zone, Adapter.spot). Where they walk inside the zone never makes it again (1.0.0,
--     the owner: "it keeps your route unless you move away significantly, like another zone"; until
--     then being off the way to the current step did): "Best route from here" asks for a plan
--     from where they stand (Advisor.planFromHere);
--   * a quest the plan does not have comes into the log (or another quest leaves it), a level up,
--     or another recommended dungeon (its pickups join the route): made again when the route's
--     quests change (Advisor.plan compares them);
--   * the route goes on in this zone now, and the plan was made for an earlier result away from
--     it (a re-rank, or the zone before it ran out: Plan.onResult).
-- Each re-plans once: the new plan starts from what it has seen. Every re-plan but one caused by
-- leaving the route (in another zone and back) keeps the step the plan is on first while it can be
-- done (targetOf; Route.forZone's opts.keep: 0.9.0 Task 2f, never leave the quest the player is
-- doing), and so does a plan made again for a new key (Advisor.plan); Best route from here keeps
-- none either. Without a kept step the optimizer chooses step 1 too (swapIn).
-- Away from its zone the plan leads there first (0.9.0 Task 3): its legs (plan.legs) are the
-- rides the Turn-in route would take from where the player stood to its current step
-- (Journey.legs), followed in order (plan.leg, the current one) before its steps; each is done
-- when the player lands (Journey.landed, the Turn-in journey's rule). Made with a plan made away,
-- and again from where the player stands once they have gone away from the zone, or off the way
-- the legs lead, on Tuning.ROUTE_OFF_RESULTS results in a row (not in the air; a ride boarded is
-- on its own known route: offPath). {} for a walk (the target is the step, in its zone); none in
-- the zone or without a way there.
-- A quest of the plan that leaves the log complete is taken for a turn-in the completed list has
-- not caught up with. Still in neither on the next result, and not picked up by the plan, it was
-- not turned in after all (a finished or talk-to quest abandoned, a repeatable handed in: the
-- client never lists one as completed): its actions go as progress does, with those of the quests
-- the plan picks up after it (dropMissing). No re-plan: a step left with nothing goes, and the
-- guide moves on.
-- A timed quest in the log (1.1.0, the owner's report of 2026-12-03: a quest with a 2-hour limit
-- taken, then the guide sent him around first) reorders the plan in place, with no re-plan: its
-- actions one after the other from the step of its pickup, the steps on the way kept between them
-- and the others after its turn-in (Route.timed, PlanRules timedOrder). Taken elsewhere than the
-- plan picks it up, its actions follow the step the plan is on. The optimizer's order keeps it too
-- (swapIn).
---------------------------------------------------------------------------

-- The views that show a plan redraw (Advisor.onPlan).
local function told(mapID, plan)
  for i = 1, #planListeners do ns.Util.safe(planListeners[i], mapID, plan) end
end

-- told on a later frame (the scheduler's job queue: never in combat), for a change made inside a
-- read of the plan: the reader may be a view's own redraw (the world map's refresh, the book's
-- render), which must not run again from inside itself. Nothing when the plan was replaced by
-- then (the new one tells its own), or without the scheduler (the views redraw on their own).
local function tellLater(mapID, plan)
  local S = Advisor.scheduler
  if not S then return end
  pcall(S.addJob, S, function()
    if plans[mapID] == plan then told(mapID, plan) end
    return true
  end)
end

-- Marks the plan to be made again on its next read, its target in `state` (doable in `now`) kept
-- first (none without a state).
local function replan(plan, state, now)
  plan.stale, plan.keep = true, state and targetOf(plan, state, Advisor.db, now) or nil
end

-- Drops the plan's quests that left the log complete on the result before (plan.missing) and are
-- still in neither the log nor the completed list in `state`: their actions, and those of the
-- quests the plan picks up after them (lostActions), leave its steps (the steps done stay, a step
-- left with nothing goes) and are kept in plan.lost. The views redraw on a later frame. True when
-- some went.
local function dropMissing(plan, state, db)
  local log = type(state.log) == "table" and state.log or EMPTY
  local completed = type(state.completed) == "table" and state.completed or EMPTY
  local lost
  for id in pairs(plan.missing) do
    if log[id] == nil and not completed[id] then
      lost = lost or {}
      lost[id] = true
    end
  end
  plan.missing = nil
  if not lost then return false end
  local skip = lostActions(plan, lost, state, db)
  for id in pairs(lost) do plan.quests[id] = nil end
  if next(skip) == nil then return false end
  -- `now` nil: nothing counts as done, only `skip` goes
  plan.steps = without(plan.steps, nil, skip, plan.priced, db)
  plan.lost = plan.lost or {}
  for a in pairs(skip) do plan.lost[a] = true end
  tellLater(plan.mapID, plan)
  return true
end

-- Checks the plan against an advisor result, once per result (the rules above). No table is
-- made unless the plan is to be made again.
local function checkPlan(plan, last)
  if plan.refs.checked == last then return end
  -- the state of the result it was checked against before: the log's move since (logMove)
  local before = plan.checkedState
  plan.refs.checked, plan.checkedState, plan.seen = last, last.state, Advisor.computes or 0
  if plan.stale then return end
  local state, db = last.state or EMPTY, Advisor.db
  -- quests not turned in after all (the rule above)
  local trimmed = plan.missing ~= nil and dropMissing(plan, state, db)
  local here = inZone(plan, state)
  local current, anyDropped = scan(plan, state, db)
  if anyDropped then return replan(plan, state) end
  if current == nil and (#plan.steps > 0 or trimmed) then return replan(plan) end
  local move, missing = logMove(plan, before or EMPTY, state)
  plan.missing = missing
  -- the step the player was on (before the abandon), on an action that can still be done
  if move == "abandoned" then return replan(plan, before, state) end
  -- the bags came to hold a short quest's own need of a shared item: its collect step waits for
  -- the turn-in the plan makes later (waitsLate)
  if waitsLate(plan, state) then return replan(plan, state) end
  local dungeon = dungeonOf(last)
  if move or state.level ~= plan.level or dungeon ~= plan.dungeon then
    plan.level, plan.dungeon, plan.compare = state.level, dungeon, true
  end
  if current == nil then return end
  -- a timed quest of the log: its actions one after the other, in place (the rule above)
  local timed = timedOrder(plan, plan.steps, state, db, current)
  if timed ~= plan.steps then
    plan.steps = timed
    tellLater(plan.mapID, plan)
  end
  if here then
    -- in the zone after away: a plan made away keeps the step its way led to; one the player left
    -- for another zone (plan.left) keeps nothing
    if not plan.origin then return replan(plan, not plan.left and state or nil) end
    -- in its zone, where the player walks never makes it again (1.0.0); a result here ends a run
    -- of results away
    plan.strikes = 0
    return
  end
  -- away from its zone, the route's plan while the guide does not run it (paused, behind a
  -- Turn-in route, off) or on the result it resumes: off-route results are not counted (the trip
  -- waits; the resume goes on from where the player stands: Plan.onResult)
  local held = (route.held or route.resume) and route.zone == plan.mapID
  local off
  if plan.origin then
    off = not held -- in another zone
  else
    followLegs(plan, state, db)
    off = not held and offPath(plan, state, db, plan.steps[current])
  end
  if held then return end
  if not off then
    plan.strikes = 0
    return
  end
  plan.strikes = plan.strikes + 1
  if plan.strikes < ns.Tuning.ROUTE_OFF_RESULTS then return end
  -- off its legs' way: the trip there ends for this result (the zone is not pinned on the next
  -- one: Plan.onResult), and its legs lead there from here
  if plan.legs then plan.refs.tripEnded = last end
  -- away: made again on the first result back in the zone; its legs lead there from here
  plan.left = plan.left or plan.origin ~= nil
  plan.origin, plan.strikes = nil, 0
  setLegs(plan, state, db, plan.steps[current])
end

-- Prices the plan's steps at `state`'s level, in place (a level up that keeps the route's
-- quests: no re-plan, the steps' XP follows the level).
local function reprice(plan, state, db)
  for _, step in ipairs(plan.steps) do step.xp = xpOf(step, state, db) end
  plan.priced, plan.repriced = pricing(state), true
end

-- The optimizer's order (`result`, made from the plan's state) takes the plan's place a few frames
-- after the plan was made; progress made meanwhile stays (0.9.0 Task 2c). The actions done since
-- and those dropped (plan.lost) are left out (and a step left with none), and the step the plan is
-- on stays first: when the order's first step does not agree with it, it is put first and its
-- actions are left out of the order. With step 1 free (`free`: the plan kept no step, 0.9.0 Task
-- 2f) the order is taken as it is, step 1 included, while nothing on the plan has been done since
-- it was made (the Turn-in route's rule, UI/Journey.lua) and the player has not left its zone
-- meanwhile (the job waits out a fight; the legs made then lead to its step 1). A timed quest of
-- the log keeps its actions one after the other after that first step (timedOrder: the job may
-- have been made before it was taken). The job prices its steps at the plan's level: after a level
-- up that kept the route's quests (reprice) they are priced again. False when nothing is left to do
-- (the plan is made again on the next result), or when the plan is finishing its log's quests
-- (Plan.onResult: it keeps its own steps).
local function swapIn(plan, result, now, db, free)
  if plan.finishing then return false end
  local current = scan(plan, now, db)
  if not current then return false end
  local cur = plan.steps[current]
  local steps = without(result, now, plan.lost, plan.priced, db)
  -- with step 1 free: nothing done, and the player not away (its legs lead to its step 1)
  local whole = free and plan.origin ~= nil and untouched(plan, now)
  if not whole and not agrees(steps[1], cur, now) then
    local mine = {}
    for _, a in ipairs(cur.actions or EMPTY) do mine[a] = true end
    steps = without(steps, now, mine, plan.priced, db)
    table.insert(steps, 1, cur)
  end
  plan.steps = timedOrder(plan, steps, now, db, whole and 0 or 1, plan.origin)
  if plan.repriced then reprice(plan, plan.priced, db) end
  return true
end

-- Drops the plans nothing has read for IDLE_RESULTS results (a read: a check against a result,
-- Advisor.cachedPlan), except `keep` and the route's zone and finishing zone.
local function sweep(keep)
  local now = Advisor.computes or 0
  for mapID, plan in pairs(plans) do
    if plan ~= keep and mapID ~= route.zone and mapID ~= route.finish and now - plan.seen > IDLE_RESULTS then
      plans[mapID] = nil
    end
  end
end

-- A new plan of `steps` (Advisor.route for `last`) with the optimizer's job when there is one.
local function newPlan(mapID, last, steps, job)
  local state = last.state or EMPTY
  -- priced: the state its steps' XP is counted at (reprice)
  local plan = { mapID = mapID, steps = steps, key = planKey(last), checkedState = last.state,
    stale = false, level = state.level, dungeon = dungeonOf(last), priced = pricing(state), strikes = 0,
    quests = {}, seen = Advisor.computes or 0, refs = setmetatable({ made = last, checked = last }, WEAK) }
  for _, step in ipairs(steps) do
    for _, a in ipairs(step.actions or EMPTY) do plan.quests[a[1]] = true end
  end
  if inZone(plan, state) then
    -- made from where the player stands in the zone
    plan.origin = { mapID = mapID, x = state.x, y = state.y }
  else
    -- made away: its legs lead to its first step (the greedy route's: the optimizer keeps it)
    setLegs(plan, state, Advisor.db, steps[1])
  end
  plans[mapID] = plan
  sweep(plan)
  if job then
    -- the greedy route now, the optimizer's full order once its job is done (0.9.0 Task 2b; its
    -- step 1 too while nothing is done with no kept step, job.free: swapIn), unless the plan was
    -- replaced meanwhile
    local function slice()
      if plans[mapID] ~= plan then return true end
      local ok, done = pcall(job.run)
      if not ok then
        -- the optimizer broke: the greedy route stays, and the scheduler reports the error once
        -- and drops the job
        plan.improving = nil
        error(done, 0)
      end
      if not done then return false end
      plan.improving = nil
      local now = Advisor.last and Advisor.last.state or state
      if swapIn(plan, job.result, now, Advisor.db, job.free) then told(mapID, plan) end
      return true
    end
    -- without a timer the greedy route stays
    plan.improving = pcall(Advisor.scheduler.addJob, Advisor.scheduler, slice) or nil
  end
  return plan
end

-- plan = { mapID, steps, key, ... }: the zone's plan for the current result, made when there is
-- none or the key changed, else kept and checked (checkPlan). A quest come or gone or a level up
-- or another dungeon (`compare`) makes it again only when the route's quests change; a level up
-- that keeps them prices the steps' XP again in place and tells the plan views once, on a later
-- frame (reprice, tellLater). In combat (or without a route) the plan stays as it is, its re-plan
-- or comparison waiting for a later read.
function Advisor.plan(mapID)
  local last = Advisor.last
  if not last then return nil end
  local plan = plans[mapID]
  if plan and plan.key == planKey(last) then
    checkPlan(plan, last)
    if plan.compare and not plan.stale then
      local steps, job = Advisor.route(mapID, targetOf(plan, last.state, Advisor.db))
      if steps == nil then return plan end
      plan.compare = nil
      if not sameQuests(plan, steps, last.state, Advisor.db) then
        return newPlan(mapID, last, steps, job)
      end
      local state = last.state or EMPTY
      if state.level ~= plan.priced.level then
        reprice(plan, state, Advisor.db)
        tellLater(mapID, plan)
      end
      return plan
    end
    -- a stale plan is made again once per result, not on every read
    if not plan.stale or plan.refs.made == last then return plan end
  end
  -- a stale plan keeps what its trigger chose (nothing after leaving the route); a new key (an
  -- ignored quest, the elite or dungeons setting) keeps the step the plan is on (0.9.0 Task 2f)
  local keep
  if plan then
    if plan.stale then keep = plan.keep else keep = targetOf(plan, last.state or EMPTY, Advisor.db) end
  end
  local steps, job = Advisor.route(mapID, keep)
  if steps == nil then return plan end
  return newPlan(mapID, last, steps, job)
end

-- The zone's frozen plan for the current result when one was made already, else nil.
-- Never plans: for readers that must not compute (the quest giver ribbon).
function Advisor.cachedPlan(mapID)
  local last, plan = Advisor.last, plans[mapID]
  if not (last and plan) or plan.key ~= planKey(last) then return nil end
  plan.seen = Advisor.computes or 0
  return plan
end

-- "Best route from here" (1.0.0, the owner's ask: the guide keeps its route until another zone,
-- and plans the most rewarding one from where the player stands on request): a fresh result (where
-- they stand now), then the route's plan (Advisor.routePlan) made again for it keeping no step: its
-- step 1 is the ready step nearest to the player unless the optimizer's order saves
-- Tuning.ROUTE_FIRST_GAIN_S (0.9.0 Task 2f), taken in a few frames with the rest of that order
-- (swapIn). The route goes on with it (Plan.onResult again: a zone being finished keeps only the
-- steps of the log's quests), and the views are told (the guide moves its waypoint to step 1).
-- -> the route's plan now, or nil (no data or result, in combat, no route).
function Advisor.planFromHere()
  if not Advisor.compute() then return nil end
  local last, plan = Advisor.last, Advisor.routePlan()
  if not plan then return nil end
  local steps, job = Advisor.route(plan.mapID)
  if steps == nil then return nil end
  newPlan(plan.mapID, last, steps, job)
  ns.Util.safe(Plan.onResult, last)
  plan = Advisor.routePlan()
  if plan then told(plan.mapID, plan) end
  return plan
end

function Plan.planOf(mapID) return plans[mapID] end
Plan.replan, Plan.tellLater = replan, tellLater

-- Who an item the log's quests share goes to first (1.1.0 Task 8, Adapter.shareItems): the plan the
-- route goes on in (Plan.route.zone), then the one of the zone it finishes, as they are (none is
-- made): { [questID] = { at = the place of its turn-in among their actions (nil: none), collects =
-- { [objective index] = true } of its objective actions ([0]: one without an index) } }, or nil
-- without a plan. A quest the plan hands in without collecting goes first: it was served when the
-- plan was made, so the plan and the next snapshot agree.
function Plan.shareOrder()
  local out, n = nil, 0
  local function add(plan)
    for _, step in ipairs(plan and plan.steps or EMPTY) do
      for _, a in ipairs(step.actions or EMPTY) do
        n = n + 1
        local kind = a[2]
        if kind == "turnin" or kind == "objective" then
          out = out or {}
          local o = out[a[1]]
          if not o then
            o = {}
            out[a[1]] = o
          end
          if kind == "turnin" then
            o.at = o.at or n
          else
            o.collects = o.collects or {}
            o.collects[a[3] or 0] = true
          end
        end
      end
    end
  end
  add(route.zone ~= nil and plans[route.zone] or nil)
  if route.finish ~= route.zone then add(route.finish ~= nil and plans[route.finish] or nil) end
  return out
end
ns.Adapter.useShareOrder(Plan.shareOrder)
