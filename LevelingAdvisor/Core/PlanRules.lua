local _, ns = ...

-- The plan rules (0.9.0, split out of Core/Plan.lua): what a zone's route plan is checked and edited
-- with, as functions of the plan, the player's state and the data. No client call and no state of
-- its own (Core/PlanLegs.lua reads the clock and the taxi; Core/Plan.lua keeps the plans).
local Rules = {}
ns.PlanRules = Rules

local Advisor = ns.Advisor
local EMPTY = {}

-- Worked out once per result (its state and record do not change), kept on the result. Neither
-- the level nor the recommended dungeon is in it: a level up or another dungeon makes the plan
-- again only when the route's quests change (checkPlan).
local function planKey(last)
  if last.planKey then return last.planKey end
  local state = last.state or {}
  local settings = state.settings or {}
  -- the ignored set itself: ignoring one quest and unignoring another changes the plan
  local ignored = {}
  for id, on in pairs(type(state.ignored) == "table" and state.ignored or {}) do
    if on then ignored[#ignored + 1] = tostring(id) end
  end
  table.sort(ignored)
  last.planKey = table.concat({ tostring(settings.elite), tostring(settings.dungeons),
    table.concat(ignored, ",") }, "|")
  return last.planKey
end

-- One pass over the plan's steps in `state`: the index of its current step (nil when none is
-- left), whether some open-looking action belongs to a quest ruled out since the plan was made,
-- and with `pos` (the player on the plan's map) the yards to the nearest open step after the
-- current one.
local function scan(plan, state, db, pos)
  local current, anyDropped, nearest = nil, false, nil
  local steps = plan.steps
  for i = 1, #steps do
    local step, open = steps[i], false
    local actions = step.actions or EMPTY
    for j = 1, #actions do
      local a = actions[j]
      if not Advisor.actionDone(a[1], a[2], state, a[3]) then
        if Advisor.questDropped(db, a[1], state) then anyDropped = true else open = true end
      end
    end
    if open then
      if not current then
        current = i
      elseif pos then
        local d = ns.Geo.distance(db, pos, step)
        if d and (nearest == nil or d < nearest) then nearest = d end
      end
    end
  end
  return current, anyDropped, nearest
end

-- The plan's first action neither done nor ruled out in `state`, or nil.
local function firstOpen(plan, state, db)
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      if not Advisor.actionDone(a[1], a[2], state, a[3]) and not Advisor.questDropped(db, a[1], state) then
        return a
      end
    end
  end
  return nil
end

-- Whether plan action a can still be done in `now`: not done, its quest not ruled out, and for an
-- objective or a turn-in its quest in the log (an abandoned quest's are not).
local function doable(a, now, db)
  if Advisor.actionDone(a[1], a[2], now, a[3]) or Advisor.questDropped(db, a[1], now) then return false end
  return a[2] == "pickup" or (type(now.log) == "table" and now.log[a[1]] ~= nil)
end

-- The plan's target as a re-plan keeps it first (Route.forZone's opts.keep): of the step the plan is
-- on in `state` (its first step with an action not done), the first action still doable in `now`
-- (default `state`; after an abandon, the state after it), or nil when none of that step's actions
-- can be done any more (a new plan is free to start elsewhere).
local function targetOf(plan, state, db, now)
  now = now or state
  for _, step in ipairs(plan.steps) do
    local on = false
    for _, a in ipairs(step.actions or EMPTY) do
      if not Advisor.actionDone(a[1], a[2], state, a[3]) then
        if doable(a, now, db) then return { questID = a[1], kind = a[2], objectiveIndex = a[3] } end
        on = true
      end
    end
    if on then return nil end
  end
  return nil
end

-- Whether the plan picks quest id up (a pickup action of its steps, done or not).
local function picksUp(plan, id)
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      if a[1] == id and a[2] == "pickup" then return true end
    end
  end
  return false
end

-- How the quest log moved from `before` to `now`: "abandoned" when a quest the plan has left it
-- without being turned in; "other" when another quest did, or a quest the plan does not have came
-- in (the route's quests may change); nil otherwise. A quest complete before is taken for a
-- turn-in the completed list has not caught up with. The second result is the set of the plan's
-- such quests that it does not pick up (nil when none): still in neither the log nor the
-- completed list on the next result, they were not turned in after all (a finished or talk-to
-- quest abandoned, a repeatable handed in: the client never lists one as completed; Core/Plan.lua
-- drops them).
local function logMove(plan, before, now)
  local was, log, completed = before.log, now.log, now.completed
  if type(was) ~= "table" then was = EMPTY end
  if type(log) ~= "table" then log = EMPTY end
  if type(completed) ~= "table" then completed = EMPTY end
  local move, missing
  for id, e in pairs(was) do
    if log[id] == nil and not completed[id] then
      if type(e) == "table" and e.complete then
        if plan.quests[id] and not picksUp(plan, id) then
          missing = missing or {}
          missing[id] = true
        end
      elseif plan.quests[id] then
        return "abandoned"
      else
        move = "other"
      end
    end
  end
  if move then return move, missing end
  for id in pairs(log) do
    if was[id] == nil and not plan.quests[id] then return "other", missing end
  end
  return nil, missing
end

-- The plan's actions (a set) of the quests of `lost` (the plan's quests not turned in after all,
-- in neither the log nor the completed list of `state`), and of those it picks up after one of
-- them: a later quest of the chain waits for it (Advisor.questDropped with `lost` counted as
-- dropped). `lost` gains the latter.
local function lostActions(plan, lost, state, db)
  local skip = {}
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      local id = a[1]
      if not lost[id] and a[2] == "pickup" and Advisor.questDropped(db, id, state, lost) then
        lost[id] = true
      end
      if lost[id] then skip[a] = true end
    end
  end
  return skip
end

-- Off the way to the current step where the player stands (`state`, on the plan's map): nearer to
-- a later open step than to it by more than Tuning.ROUTE_OFF_YD, and more than that off the way to
-- it (the detour through the player from the step before it, or from where the plan was made).
-- So standing at the step just done, whose hub the route comes back to later, or walking on to
-- the current step past a later one, is on the route.
local function offWay(plan, state, db, current, nearest)
  local D = ns.Tuning.ROUTE_OFF_YD
  local cur = plan.steps[current]
  local toCur = nearest and ns.Geo.distance(db, state, cur)
  if not toCur or toCur - nearest <= D then return false end
  local from = plan.steps[current - 1] or plan.origin
  local toFrom = from and ns.Geo.distance(db, from, state)
  local leg = from and ns.Geo.distance(db, from, cur)
  return toFrom ~= nil and leg ~= nil and toFrom + toCur - leg > D
end

-- Whether the player stands in the plan's zone in `state`, with a position.
local function inZone(plan, state)
  return state.mapID == plan.mapID and state.x ~= nil and state.y ~= nil
end

-- The recommended dungeon's key of a result, or nil.
local function dungeonOf(last)
  local rec = last.rec
  local d = type(rec) == "table" and rec.dungeon
  return type(d) == "table" and d.key or nil
end

-- Whether `steps` (a route made now) has the quests the plan has left to do in `state`.
local function sameQuests(plan, steps, state, db)
  local left, n = {}, 0
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      local id = a[1]
      if not left[id] and not Advisor.actionDone(id, a[2], state, a[3])
          and not Advisor.questDropped(db, id, state) then
        left[id], n = true, n + 1
      end
    end
  end
  local seen = {}
  for _, step in ipairs(steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      local id = a[1]
      if not left[id] then return false end
      if not seen[id] then seen[id], n = true, n - 1 end
    end
  end
  return n == 0
end

-- What a step's XP is counted from (xpOf): `state`'s level and recorded XP, not the whole state.
local function pricing(state)
  return { level = state.level, recordedXP = state.recordedXP }
end

-- A step's XP: its turn-ins' at `state`'s level, as the route counts it (XP.estimate).
local function xpOf(step, state, db)
  local xp = 0
  for _, a in ipairs(step.actions or EMPTY) do
    local q = a[2] == "turnin" and ns.Util.method(db, "quest", a[1])
    if type(q) == "table" then xp = xp + (ns.XP.estimate(q, state.level, state.recordedXP) or 0) end
  end
  return xp
end

-- A copy of step with `actions` (some of its own), their counts and XP (at `state`'s level).
local function trimmed(step, actions, state, db)
  local copy = {}
  for k, v in pairs(step) do copy[k] = v end
  local counts = { pickup = 0, objective = 0, turnin = 0 }
  for _, a in ipairs(actions) do counts[a[2]] = (counts[a[2]] or 0) + 1 end
  copy.actions, copy.counts = actions, counts
  copy.xp = xpOf(copy, state, db)
  return copy
end

-- steps without the actions done in `now` and those in `skip` (a set of actions, or nil): a step
-- that keeps them all is itself, one that keeps some a copy (trimmed, priced at `priced`), one
-- that keeps none is left out.
local function without(steps, now, skip, priced, db)
  local out = {}
  for _, step in ipairs(steps) do
    local actions, kept = step.actions or EMPTY, nil
    for i, a in ipairs(actions) do
      if (skip and skip[a]) or Advisor.actionDone(a[1], a[2], now, a[3]) then
        if not kept then
          kept = {}
          for j = 1, i - 1 do kept[j] = actions[j] end
        end
      elseif kept then
        kept[#kept + 1] = a
      end
    end
    if not kept then out[#out + 1] = step
    elseif #kept > 0 then out[#out + 1] = trimmed(step, kept, priced, db) end
  end
  return out
end

-- Whether `step` is at cur's place, starts with cur's first action not done in `now` and holds
-- all of those (the optimizer keeps the plan's action tables).
local function agrees(step, cur, now)
  if not (step and step.mapID == cur.mapID and step.x == cur.x and step.y == cur.y) then
    return false
  end
  local first = true
  for _, a in ipairs(cur.actions or EMPTY) do
    if not Advisor.actionDone(a[1], a[2], now, a[3]) then
      if first and step.actions[1] ~= a then return false end
      first = false
      local found = false
      for _, b in ipairs(step.actions) do
        if b == a then found = true; break end
      end
      if not found then return false end
    end
  end
  return true
end

-- Whether nothing on the plan is done in `now` (a plan holds only what is left to do when it is
-- made, Route.forZone).
local function untouched(plan, now)
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      if Advisor.actionDone(a[1], a[2], now, a[3]) then return false end
    end
  end
  return true
end

Rules.planKey, Rules.scan, Rules.firstOpen, Rules.targetOf, Rules.logMove = planKey, scan, firstOpen, targetOf, logMove
Rules.lostActions = lostActions
Rules.offWay, Rules.inZone, Rules.dungeonOf, Rules.sameQuests = offWay, inZone, dungeonOf, sameQuests
Rules.pricing, Rules.xpOf, Rules.without, Rules.agrees, Rules.untouched = pricing, xpOf, without, agrees, untouched
