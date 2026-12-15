local _, ns = ...

-- Zone route: an ordered list of hub stops (steps). Pure Lua.
-- The greedy builds it: from the player, the weighed choice of the next stop (nextHub), again
-- and again; a re-plan's kept target (opts.keep, the step the player is doing) is step 1 while it
-- is ready. RouteImprove then optimizes the whole route for the time to clear the zone (0.9.0
-- Task 2b), unless opts.improve == false: a kept step 1 stays; without one, from where the player
-- stands in the zone, step 1 is the optimizer's choice too (0.9.0 Task 2f). A timed quest of the
-- log goes first, after the kept step, its actions one after the other (Route.timed, 1.1.0); the
-- optimizer holds that block.
-- It visits only quests the engine recommends (Candidates.recommendable:
-- yellow and green quests, plus turn-ins at any colour); chain follow-ups it
-- adds must fit the player's level too.
local Route = {}
ns.Route = Route

local EMPTY = {}

local function copyState(state, completed)
  local out = {}
  for k, v in pairs(state) do out[k] = v end
  out.completed = completed
  return out
end

local function onMap(p, mapID)
  if p and p.mapID == mapID and p.x and p.y then return p end
  return nil
end

-- The objective index a point names (field 13), or nil.
local function indexOf(p)
  local o = p.objective
  return type(o) == "table" and o.index or nil
end

-- Route entry for one quest, or nil when it has nothing to do on this map.
-- Fields: quest, status, pickup (point), objectives (on-map points),
-- turnin (point), deps (chain-extended only). Only the remaining work counts: a point
-- whose objective is done (Eligibility.objectiveDone: the objective finished, or the
-- quest complete) is left out, and so is its being off this map. A quest in progress
-- gets its turn-in only while some of its points remain, all on this map: with none left
-- the quest is not complete yet (an objective without a point, a reputation goal), and
-- the NPC would not take it; the game's complete flag makes it a turn-in.
local function makeEntry(q, status, mapID, dungeonKey, state)
  local e = { quest = q, status = status, objectives = {} }
  if q.dungeonQuest then
    if status ~= "eligible" or dungeonKey == nil or q.dungeonKey ~= dungeonKey then
      return nil
    end
    e.pickup = onMap(q.giver, mapID)
    return e.pickup and e or nil
  end
  if status == "eligible" then
    -- a quest we cannot pick up on this map cannot be worked on from here
    e.pickup = onMap(q.giver, mapID)
    if not e.pickup then return nil end
  end
  local points = q.points or {}
  local offMap, remaining = false, 0
  local inLog = status ~= "eligible"
  if status == "progress" and #points == 0 then
    -- the data knows no place for it: the game's own, when the log has one (1.14.2,
    -- Core/Adapter.lua addSpots). It names no objective, so it is done with the quest.
    local entry = type(state) == "table" and type(state.log) == "table" and state.log[q.id]
    local spot = type(entry) == "table" and entry.spot
    if type(spot) == "table" and spot.mapID and spot.x and spot.y then points = { spot } end
  end
  for _, p in ipairs(points) do
    if not (inLog and ns.Eligibility.objectiveDone(state, q.id, indexOf(p))) then
      remaining = remaining + 1
      local mp = onMap(p, mapID)
      if mp then e.objectives[#e.objectives + 1] = mp else offMap = true end
    end
  end
  if status == "complete" then
    e.turnin = onMap(q.turnIn or q.giver, mapID)
  elseif not offMap and (remaining > 0 or status == "eligible") then
    -- the remaining objectives are all on this map, or an eligible delivery quest
    e.turnin = onMap(q.turnIn or q.giver, mapID)
  end
  return e
end

local function hasTurnin(entries, id)
  local e = entries[id]
  return e ~= nil and e.turnin ~= nil
end

local function depsMet(entries, deps)
  for _, p in ipairs(deps.all) do
    if not hasTurnin(entries, p) then return false end
  end
  if deps.any then
    for _, p in ipairs(deps.any) do
      if hasTurnin(entries, p) then return true end
    end
    return false
  end
  return true
end

-- Quests of this zone that fail eligibility only with `prereq` and would pass
-- once their missing prerequisites are done, and that fit the player's level
-- (an orange follow-up waits in Later, unless it has nothing to fight: Candidates.fitsQuest)
-- and that are not skipped (Candidates.skipped: repeatables, plain escorts).
-- Independent of the route.
local function chainCandidates(db, state, mapID, entries)
  local out = {}
  local completed = state.completed or {}
  local eliteOff = state.settings and state.settings.elite == false
  local ids = db:questsInZone(mapID)
  for _, id in ipairs(ids) do
    local q = not entries[id] and db:quest(id) or nil
    if q and not q.dungeonQuest and q.giver and q.giver.mapID == mapID
        and not (eliteOff and ns.Candidates.isGroupQuest(q)) and not ns.Candidates.skipped(db, q) then
      local status, reason = ns.Eligibility.check(db, q, state)
      if status == nil and reason == "prereq" then
        local all, any = {}, nil
        local prereq = q.prereq or {}
        local overlay = {}
        for _, p in ipairs(prereq.all or {}) do
          if not completed[p] then all[#all + 1] = p; overlay[p] = true end
        end
        local list = prereq.any or {}
        if #list > 0 then
          local ok = false
          for _, p in ipairs(list) do
            if completed[p] then ok = true; break end
          end
          if not ok then any = list; overlay[list[1]] = true end
        end
        setmetatable(overlay, { __index = completed })
        if ns.Eligibility.check(db, q, copyState(state, overlay)) == "eligible"
            and ns.Candidates.fitsQuest(ns.Candidates.fitOf(q, state), q) then
          out[#out + 1] = { quest = q, all = all, any = any }
        end
      end
    end
  end
  return out
end

local function xpOf(state, entry)
  return ns.XP.estimate(entry.quest, state.level, state.recordedXP) or 0
end

-- True when quest t lists id in prereq.all or prereq.any (id is a real prerequisite).
local function targetRequires(db, t, id)
  local tq = db and db:quest(t)
  local pre = tq and tq.prereq
  if not pre then return false end
  for _, p in ipairs(pre.all or {}) do if p == id then return true end end
  for _, p in ipairs(pre.any or {}) do if p == id then return true end end
  return false
end

-- Drops breadcrumbs of route quests (unless their target requires them) and the
-- weaker of mutually exclusive quests. Returns the dropped quest IDs.
local function prune(db, state, entries)
  local ids = {}
  for id in pairs(entries) do ids[#ids + 1] = id end
  table.sort(ids)
  local dropped = {}
  for _, id in ipairs(ids) do
    local e = entries[id]
    if e then
      local t = e.quest.breadcrumbOf
      if t and entries[t] and not targetRequires(db, t, id) then
        entries[id] = nil; dropped[#dropped + 1] = id
      else
        for _, other in ipairs(e.quest.exclusiveTo or {}) do
          local o = entries[other]
          if o and entries[id] then
            local xa, xb = xpOf(state, e), xpOf(state, o)
            local loser = id
            if xa > xb or (xa == xb and id < other) then loser = other end
            entries[loser] = nil; dropped[#dropped + 1] = loser
          end
        end
      end
    end
  end
  return dropped
end

-- Returns entries keyed by quest ID.
local function routeQuests(db, state, mapID, candidates, opts)
  local entries = {}
  for _, c in ipairs(candidates or {}) do
    local q = c.quest
    if ns.Candidates.recommendable(c) and not entries[q.id] then
      entries[q.id] = makeEntry(q, c.status, mapID, opts.dungeonKey, state)
    end
  end

  local pending = chainCandidates(db, state, mapID, entries)
  local banned = {}
  while true do
    -- chain extension to a fixed point; drop followers whose deps vanished
    local changed = true
    while changed do
      changed = false
      for _, c in ipairs(pending) do
        local id = c.quest.id
        local deps = { all = c.all, any = c.any }
        local met = depsMet(entries, deps)
        if not entries[id] and not banned[id] and met then
          local e = makeEntry(c.quest, "eligible", mapID, opts.dungeonKey, state)
          if e then
            e.deps = deps
            entries[id] = e
            changed = true
          end
        elseif entries[id] and entries[id].deps and not met then
          entries[id] = nil
          changed = true
        end
      end
    end
    local dropped = prune(db, state, entries)
    if #dropped == 0 then break end
    for _, id in ipairs(dropped) do banned[id] = true end
  end
  return entries
end

---------------------------------------------------------------------------
-- Scattered objectives (1.7.0, the owner's Un'Goro report: the route walked to one spot for
-- Crystals of Power, whose crystals lie all over the crater). An objective gathered from objects
-- that stand all over this map (Along.wideIn, the rule of the section's "All the time:" line) gets
-- no stop of its own: it is collected on the way. So that the quest is taken before the tour and
-- handed in after it, its stops are the other quests' objective stops instead ("ride" points: the
-- same places, no walk of their own; entry.stops), except those of quests that wait for its turn-in. The steps
-- Route.forZone returns do not list the ride actions (strip). With no other objective stop on the
-- map to ride on, the quest keeps its data points.
---------------------------------------------------------------------------

-- Whether entry e waits for quest id's turn-in, directly or through its chain.
local function waitsFor(entries, e, id, seen)
  local deps = e.deps
  if not deps then return false end
  seen = seen or {}
  if seen[e] then return false end
  seen[e] = true
  for pass = 1, 2 do
    for _, p in ipairs((pass == 1 and deps.all or deps.any) or EMPTY) do
      if p == id or (entries[p] and waitsFor(entries, entries[p], id, seen)) then return true end
    end
  end
  return false
end

local function ride(db, entries, mapID)
  local wide = {}
  for _, e in pairs(entries) do e.stops = nil end
  if not (ns.Along and ns.Along.wideIn) then return end
  for id, e in pairs(entries) do
    for _, p in ipairs(e.objectives) do
      if p.objective and ns.Along.wideIn(db, p.objective, mapID) then wide[id] = true; break end
    end
  end
  if not next(wide) then return end
  local ids = {}
  for id in pairs(entries) do ids[#ids + 1] = id end
  table.sort(ids)
  local own = {}
  for id in pairs(wide) do
    local list = {}
    for _, p in ipairs(entries[id].objectives) do
      if not (p.objective and ns.Along.wideIn(db, p.objective, mapID)) then list[#list + 1] = p end
    end
    own[id] = list
  end
  for id in pairs(wide) do
    local list, hosts = own[id], 0
    for _, other in ipairs(ids) do
      local h = entries[other]
      if other ~= id and not waitsFor(entries, h, id) then
        for _, p in ipairs(wide[other] and own[other] or h.objectives) do
          list[#list + 1] = { mapID = p.mapID, x = p.x, y = p.y, ride = true }
          hosts = hosts + 1
        end
      end
    end
    if hosts > 0 or #own[id] > 0 then entries[id].stops = list end
  end
end

-- The steps without the ride actions: a step left with none is dropped, the others are the same
-- tables unless they held one.
local function strip(steps)
  local out, changed = {}, false
  for _, s in ipairs(steps) do
    local kept
    for i, a in ipairs(s.actions) do
      if a.ride then
        if not kept then
          kept = {}
          for j = 1, i - 1 do kept[j] = s.actions[j] end
        end
      elseif kept then kept[#kept + 1] = a end
    end
    if not kept then out[#out + 1] = s
    else
      changed = true
      if kept[1] then
        local copy = {}
        for k, v in pairs(s) do copy[k] = v end
        copy.actions = kept
        copy.counts = { pickup = s.counts.pickup, turnin = s.counts.turnin,
          objective = s.counts.objective - (#s.actions - #kept) }
        out[#out + 1] = copy
      end
    end
  end
  return changed and out or steps
end

-- All actions of the route, in deterministic order (questID, then kind). An objective
-- action carries its point's objective index (nil when the point names none). Each action's
-- weight in the next-stop choice (nextHub) is set here once: Tuning.ROUTE_WEIGHT of its kind.
local function buildActions(entries)
  local weights = ns.Tuning.ROUTE_WEIGHT
  local qids = {}
  for id in pairs(entries) do qids[#qids + 1] = id end
  table.sort(qids)
  local actions = {}
  local function add(e, kind, p)
    actions[#actions + 1] = {
      questID = e.quest.id, kind = kind, mapID = p.mapID, x = p.x, y = p.y,
      entry = e, objectiveIndex = kind == "objective" and indexOf(p) or nil,
      weight = p.ride and 0 or weights[kind] or 0, ride = p.ride,
      -- an item the quest needs first (data field 26 `first`): before the quest's other objectives
      first = kind == "objective" and type(p.objective) == "table" and p.objective.first or nil,
    }
  end
  for _, id in ipairs(qids) do
    local e = entries[id]
    if e.pickup then add(e, "pickup", e.pickup) end
    for _, p in ipairs(e.stops or e.objectives) do add(e, "objective", p) end
    if e.turnin then add(e, "turnin", e.turnin) end
  end
  return actions
end

-- Progress of the walk: the quests picked up (those already in the log start so) and
-- turned in, how many objectives each quest still has, and how many of those are items it needs
-- first (firstLeft).
local function newProgress(actions)
  local prog = { turnedIn = {}, pickedUp = {}, objectivesLeft = {}, firstLeft = {} }
  local pickedUp, objectivesLeft = prog.pickedUp, prog.objectivesLeft
  for _, a in ipairs(actions) do
    if a.kind == "objective" then
      objectivesLeft[a.questID] = (objectivesLeft[a.questID] or 0) + 1
      if a.first then prog.firstLeft[a.questID] = (prog.firstLeft[a.questID] or 0) + 1 end
    end
    if a.entry.status ~= "eligible" then pickedUp[a.questID] = true end
  end
  return prog
end

-- True when action a can be done now: a pickup once its chain deps are turned in, an
-- objective once its quest is picked up (and the items the quest needs first are got, unless it
-- is one of them), a turn-in once picked up with no objective left.
local function ready(prog, a)
  if a.done then return false end
  local e = a.entry
  if a.kind == "pickup" then
    local deps = e.deps
    if not deps then return true end
    local turnedIn = prog.turnedIn
    for _, p in ipairs(deps.all) do
      if not turnedIn[p] then return false end
    end
    if deps.any then
      local ok = false
      for _, p in ipairs(deps.any) do
        if turnedIn[p] then ok = true; break end
      end
      if not ok then return false end
    end
    return true
  elseif a.kind == "objective" then
    return prog.pickedUp[a.questID] == true and (a.first or (prog.firstLeft[a.questID] or 0) == 0)
  end
  return prog.pickedUp[a.questID] == true and (prog.objectivesLeft[a.questID] or 0) == 0
end

local function perform(prog, a)
  a.done = true
  if a.kind == "pickup" then prog.pickedUp[a.questID] = true
  elseif a.kind == "objective" then
    prog.objectivesLeft[a.questID] = prog.objectivesLeft[a.questID] - 1
    if a.first then prog.firstLeft[a.questID] = prog.firstLeft[a.questID] - 1 end
  else prog.turnedIn[a.questID] = true end
end

-- Where the walk starts, and the improver's start. On this map: the player's point, both.
-- Elsewhere: the hub with the most pickups (the first on a tie), and no improver start.
local function chooseStart(state, mapID, hubs)
  if state.mapID == mapID and state.x and state.y then
    local here = { mapID, state.x, state.y }
    return here, here
  end
  local best, bestN = hubs[1], -1
  for _, hub in ipairs(hubs) do
    local n = 0
    for _, a in ipairs(hub.members) do
      if a.kind == "pickup" then n = n + 1 end
    end
    if n > bestN then best, bestN = hub, n end
  end
  return { best.mapID, best.x, best.y }, nil
end

-- Whether action a is the kept target (opts.keep: { questID, kind, objectiveIndex }).
local function isKept(a, keep)
  return a.questID == keep.questID and a.kind == keep.kind
    and (keep.objectiveIndex == nil or a.objectiveIndex == keep.objectiveIndex)
end

-- The ready hub with the best value for the way from pos, or nil when no hub is ready. A hub
-- scores the weights of its actions that are ready now (each action's weight, buildActions:
-- Tuning.ROUTE_WEIGHT of its kind) over its distance in yards plus
-- Tuning.ROUTE_NEAR_YD: objectives clustered a little farther away go before a lone one close
-- by. A tie goes to the nearer hub, then to the first. With `keep` (the current target) the hub
-- where it is ready is the choice, whatever the others score (0.9.0 Task 2f: never leave the
-- quest the player is doing; the nearest such hub for an objective with points at several), and
-- the second result is true. Drops from `live` (in place) the hubs whose actions are all done:
-- they can never be ready again.
local function nextHub(db, live, prog, pos, keep)
  local near = ns.Tuning.ROUTE_NEAR_YD
  local target, targetScore, targetD
  local kept, keptD
  local posMap, posX, posY = pos[1], pos[2], pos[3]
  local posW, posH = ns.Geo.zoneYards(db, posMap)
  local count = 0
  for i = 1, #live do
    local hub = live[i]
    local open, hasReady, holds, w = false, false, false, 0
    local members = hub.members
    for j = 1, #members do
      local a = members[j]
      if not a.done then
        open = true
        if ready(prog, a) then
          hasReady = true
          w = w + a.weight
          if keep and isKept(a, keep) then holds = true end
        end
      end
    end
    if open then
      count = count + 1
      live[count] = hub
      if hasReady then
        local d
        if hub.mapID == posMap then
          -- same-map distance, as Geo.distance computes it, plus the zone's detour (1.13.0)
          local dx, dy = (hub.x - posX) / 100 * posW, (hub.y - posY) / 100 * posH
          d = math.sqrt(dx * dx + dy * dy) + ns.Detours.extra(db, posMap, posX, posY, hub.x, hub.y)
        else
          d = ns.Geo.distance(db, pos, hub) or math.huge
        end
        local score = w / (d + near)
        if not target or score > targetScore or (score == targetScore and d < targetD) then
          target, targetScore, targetD = hub, score, d
        end
        if holds and (not kept or d < keptD) then kept, keptD = hub, d end
      end
    end
  end
  for i = #live, count + 1, -1 do live[i] = nil end
  if kept then return kept, true end
  return target, false
end

-- The step at a hub: every action there that is ready, again until none is (a pickup can
-- make an objective ready, and so on), with the counts and the turn-in XP. Each action is
-- { questID, kind, objectiveIndex } (the index for an objective whose point names one).
local function performHub(state, prog, hub)
  local step = {
    mapID = hub.mapID, x = hub.x, y = hub.y, actions = {},
    counts = { pickup = 0, objective = 0, turnin = 0 }, xp = 0,
  }
  local progressed = true
  while progressed do
    progressed = false
    for _, a in ipairs(hub.members) do
      if ready(prog, a) then
        perform(prog, a)
        step.actions[#step.actions + 1] = { a.questID, a.kind, a.objectiveIndex, ride = a.ride, first = a.first }
        step.counts[a.kind] = step.counts[a.kind] + 1
        if a.kind == "turnin" then
          step.xp = step.xp + (ns.XP.estimate(a.entry.quest, state.level, state.recordedXP) or 0)
        end
        progressed = true
      end
    end
  end
  return step
end

---------------------------------------------------------------------------
-- Timed quests (1.1.0, the owner's report of 2026-12-03: the guide had him take a quest with a
-- 2-hour limit, then sent him around before doing it). Once a timed quest is taken, its actions
-- are done one after the other: its objectives, then its turn-in. Between them go only the actions
-- at the hub of one of its steps and the steps within Tuning.ROUTE_NEAR_YD of the way from one of
-- its steps to the next (a straight line on the zone's map). The client's timer tells which quests
-- are timed, once they are in the log (the log entry's timeLeft, Core/Adapter.lua). No data source
-- says so before a quest is taken: QuestieDB has no time limit, and outof.games only names one in a
-- few quests' objective text.
---------------------------------------------------------------------------

-- The timed quests of the log in `state`, as { { id, left }, ... } (left: the seconds left when the
-- log was read), the least left first, or nil when none.
function Route.timedOf(state)
  local log = type(state) == "table" and state.log
  if type(log) ~= "table" then return nil end
  local out
  for id, e in pairs(log) do
    local left = type(e) == "table" and e.timeLeft
    if type(left) == "number" and left > 0 then
      out = out or {}
      out[#out + 1] = { id = id, left = left }
    end
  end
  if out then
    table.sort(out, function(a, b)
      if a.left ~= b.left then return a.left < b.left end
      return a.id < b.id
    end)
  end
  return out
end

-- Whether a step has an action of quest id; with `kind`, of that kind.
local function holds(s, id, kind)
  local acts = s.actions
  for j = 1, #acts do
    if acts[j][1] == id and (kind == nil or acts[j][2] == kind) then return true end
  end
  return false
end

-- Yards from point p to the way from a to b (a straight line on p's map). With a or b missing or
-- on another map, to the other one alone; with neither, math.huge.
local function offWay(db, a, p, b)
  local Geo = ns.Geo
  local pm, px, py = Geo.unpackPoint(p)
  local am, ax, ay = Geo.unpackPoint(a)
  local bm, bx, by = Geo.unpackPoint(b)
  local hasA, hasB = am == pm and ax ~= nil, bm == pm and bx ~= nil
  if not (hasA and hasB) then
    local other = (hasA and a) or (hasB and b)
    return other and Geo.distance(db, other, p) or math.huge
  end
  local w, h = Geo.zoneYards(db, pm)
  local ux, uy = (bx - ax) / 100 * w, (by - ay) / 100 * h
  local vx, vy = (px - ax) / 100 * w, (py - ay) / 100 * h
  local len2 = ux * ux + uy * uy
  local t = len2 > 0 and math.max(0, math.min(1, (vx * ux + vy * uy) / len2)) or 0
  local dx, dy = vx - t * ux, vy - t * uy
  return math.sqrt(dx * dx + dy * dy)
end

-- Whether step action b must wait for actions that go after the block (`waiting`: their quests):
-- an earlier action of its quest, or a prerequisite of its pickup (every one listed, as
-- RouteImprove counts them).
local function blocked(db, b, waiting)
  local id = b[1]
  if waiting[id] then return true end
  if b[2] == "pickup" then
    local q = db:quest(id)
    local pre = q and q.prereq
    if pre then
      for _, p in ipairs(pre.all or EMPTY) do if waiting[p] then return true end end
      for _, p in ipairs(pre.any or EMPTY) do if waiting[p] then return true end end
    end
  end
  return false
end

-- A copy of step s with `actions` (some of its own), their counts and turn-in XP at `priced`'s
-- level and recorded XP.
local function part(db, s, actions, priced)
  local copy = {}
  for k, v in pairs(s) do copy[k] = v end
  local counts, xp = { pickup = 0, objective = 0, turnin = 0 }, 0
  for _, a in ipairs(actions) do
    counts[a[2]] = (counts[a[2]] or 0) + 1
    local q = a[2] == "turnin" and priced and db:quest(a[1])
    if q then xp = xp + (ns.XP.estimate(q, priced.level, priced.recordedXP) or 0) end
  end
  copy.actions, copy.counts, copy.xp = actions, counts, xp
  return copy
end

-- Quest id's block after step `at` (Route.timed): its actions from there on one after the other.
-- Returns the steps (the same list when nothing moves) and the position of its last step (`at`
-- when it has none after it).
local function pull(db, steps, id, at, start, priced)
  local n, last = #steps, 0
  for i = at + 1, n do
    if holds(steps[i], id) then last = i end
  end
  if last == 0 then return steps, at end
  -- which actions go after the block (no table until one does)
  local later, waiting
  local prev, nextOwn = at > 0 and steps[at] or start, 0
  for i = at + 1, last do
    local s = steps[i]
    local own = holds(s, id)
    local onWay = own
    if not own then
      if nextOwn <= i then
        nextOwn = i + 1
        while not holds(steps[nextOwn], id) do nextOwn = nextOwn + 1 end
      end
      onWay = offWay(db, prev, s, steps[nextOwn]) <= ns.Tuning.ROUTE_NEAR_YD
    end
    for _, b in ipairs(s.actions) do
      if b[1] ~= id and (not onWay or (waiting and blocked(db, b, waiting))) then
        later, waiting = later or {}, waiting or {}
        later[b], waiting[b[1]] = true, true
      end
    end
    if own then prev = s end
  end
  if not later then return steps, last end
  local out, after = {}, {}
  for i = 1, at do out[i] = steps[i] end
  for i = at + 1, last do
    local s = steps[i]
    local stay, go = {}, {}
    for _, b in ipairs(s.actions) do
      if later[b] then go[#go + 1] = b else stay[#stay + 1] = b end
    end
    if not go[1] then out[#out + 1] = s
    elseif not stay[1] then after[#after + 1] = s
    else
      out[#out + 1] = part(db, s, stay, priced)
      after[#after + 1] = part(db, s, go, priced)
    end
  end
  local blockEnd = #out
  for _, s in ipairs(after) do out[#out + 1] = s end
  for i = last + 1, n do out[#out + 1] = steps[i] end
  return out, blockEnd
end

-- The timed quests' rule over `steps` (Route.forZone's shape, in order). timed: Route.timedOf's
-- list. fixed: the steps up to the one the route is on (a re-plan's kept step, the step a plan is
-- on; 0: none); start: the point before step 1 (nil: none); priced: { level, recordedXP } a split
-- step's XP is counted at. A timed quest's block starts after the step of its pickup when that is
-- one of the first `fixed` (taken there), else after step `fixed` (it came into the log otherwise:
-- the step the route is on stays first). The quests go by where their block starts, then by the
-- least time left, each after the blocks before it. Returns the steps (the same list when the
-- order keeps the rule already) and the position of the blocks' last step (at least fixed): the
-- optimizer holds the steps up to there.
function Route.timed(db, steps, timed, fixed, start, priced)
  fixed = math.min(fixed or 0, #steps)
  local order = {}
  for i, t in ipairs(timed) do
    local at = fixed
    for p = 1, fixed do
      if holds(steps[p], t.id, "pickup") then at = p; break end
    end
    order[i] = { id = t.id, left = t.left, at = at }
  end
  table.sort(order, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    if a.left ~= b.left then return a.left < b.left end
    return a.id < b.id
  end)
  local floor = 0
  for _, t in ipairs(order) do
    steps, floor = pull(db, steps, t.id, math.max(t.at, floor), start, priced)
  end
  return steps, math.max(floor, fixed)
end

---------------------------------------------------------------------------
-- Quick quests (1.3.1, the owner: "doslovno odma ispred i vratim ga se predat"): a quest whose
-- turn-in and every objective point lie within Tuning.ROUTE_QUICK_YD of its giver is done and
-- handed in right after its pickup, the way a timed quest's block goes (pull): what lies on the
-- way there stays in between, the rest goes after. The optimizer orders for the zone's clear time
-- and would carry such a quest to the zone's end; its XP is worth more now.
---------------------------------------------------------------------------

-- Whether quest q is quick: a giver and a turn-in on one map, the turn-in and each objective point
-- within ROUTE_QUICK_YD of the giver, and at least one objective point (one with none is no task
-- by the giver: a delivery, or no data).
local function isQuick(db, q)
  local g, t = q and q.giver, q and q.turnIn
  if not (g and t and g.mapID and g.mapID == t.mapID and q.points and q.points[1]) then return false end
  local max, distance = ns.Tuning.ROUTE_QUICK_YD, ns.Geo.distance
  local d = distance(db, g, t)
  if not (d and d <= max) then return false end
  for _, p in ipairs(q.points) do
    d = distance(db, g, p)
    if not (d and d <= max) then return false end
  end
  return true
end
Route.isQuick = isQuick

-- The quick quests' rule over `steps` (in order). start: the point before step 1 (nil: none);
-- priced: { level, recordedXP } a split step's XP is counted at; from: the first step a pickup may
-- pull after (the steps before it are held: a timed quest's block). Returns the steps (the same
-- list when nothing moves).
function Route.quick(db, steps, start, priced, from)
  local i = math.max(1, from or 1)
  while i <= #steps do
    local s = steps[i]
    local after = i
    for _, a in ipairs(s.actions) do
      if a[2] == "pickup" and isQuick(db, db:quest(a[1])) then
        local out, last = pull(db, steps, a[1], after, start, priced)
        steps, after = out, math.max(after, last)
      end
    end
    i = after + 1
  end
  return steps
end

---------------------------------------------------------------------------
-- The value check (1.7.0, the owner: "redoslijed i odabir questova su bili bas cudni"; in
-- Stranglethorn a Booty Bay chain with its work in the north cost four walks across the zone). A
-- quest the route would pick up is left out when it is not worth its travel: its unit (the quest
-- and the route's quests that wait for its turn-in) is judged by its XP over the seconds the route
-- saves without it (the legs between the steps left, and Tuning.ROUTE_ACTION_S per action), and
-- goes when that is below Tuning.ROUTE_VALUE_MIN_SHARE of the whole route's XP per second; the
-- worst unit first, then again on what is left. Judged on the greedy route, so the plan and its
-- optimizer's order have the same quests, and taken only when the greedy route without them pays
-- more XP per second than with them. Never a quest of the log, the kept target's quest, or a
-- unit with a quest the route does not hand in (a pickup for another zone or a dungeon). A quest
-- left out stays in the zone's lists, and comes back into the route once what is left there is no
-- better than it.
-- steps: the greedy route without the ride actions; start: the point before step 1 (nil: none);
-- leg: Route.legs' function. -> { [questID] = true } to leave out, or nil.
---------------------------------------------------------------------------
local function lowValue(db, state, entries, steps, start, leg, keep)
  local share = ns.Tuning.ROUTE_VALUE_MIN_SHARE
  local per = ns.RouteImprove.actionSeconds()
  local out
  local function seconds(skip)
    local total, prev = 0, start
    for _, s in ipairs(steps) do
      local n = 0
      for _, a in ipairs(s.actions) do
        if not ((skip and skip[a[1]]) or (out and out[a[1]])) then n = n + 1 end
      end
      if n > 0 then
        if prev then total = total + leg(prev, s) end
        total, prev = total + n * per, s
      end
    end
    return total
  end
  local ids = {}
  for id in pairs(entries) do ids[#ids + 1] = id end
  table.sort(ids)
  local function judged(e)
    return e.status == "eligible" and e.turnin ~= nil and not (keep and keep.questID == e.quest.id)
  end
  while true do
    local all, xp = seconds(nil), 0
    for _, id in ipairs(ids) do
      if not (out and out[id]) and entries[id].turnin then xp = xp + xpOf(state, entries[id]) end
    end
    if not (all > 0 and xp > 0) then return out end
    local floor = share * xp / all
    local worst, worstRate
    for _, id in ipairs(ids) do
      local e = entries[id]
      if not (out and out[id]) and judged(e) then
        local unit, unitXP, ok = { [id] = true }, xpOf(state, e), true
        for _, other in ipairs(ids) do
          local o = entries[other]
          if other ~= id and not (out and out[other]) and waitsFor(entries, o, id) then
            if not judged(o) then ok = false; break end
            unit[other], unitXP = true, unitXP + xpOf(state, o)
          end
        end
        local cost = ok and all - seconds(unit) or 0
        if cost > 0 then
          local rate = unitXP / cost
          if rate < floor and (not worstRate or rate < worstRate) then worst, worstRate = unit, rate end
        end
      end
    end
    if not worst then return out end
    out = out or {}
    for id in pairs(worst) do out[id] = true end
  end
end

-- The XP per second of a route (its steps, ride actions not counted): the turn-ins' XP over the
-- legs and Tuning.ROUTE_ACTION_S per action. 0 for a route without time.
local function rateOf(db, state, steps, start, leg)
  local per = ns.RouteImprove.actionSeconds()
  local total, xp, prev = 0, 0, start
  for _, s in ipairs(strip(steps)) do
    if prev then total = total + leg(prev, s) end
    total, xp, prev = total + #s.actions * per, xp + (s.xp or 0), s
  end
  return total > 0 and xp / total or 0
end

---------------------------------------------------------------------------
-- Timed legs (1.7.0, the owner: "mount 60% or 100% vs walking to gadzetan and taking a flight
-- path that should be accounted for"). Route.legs(db, travel) -> fn(a, b): the seconds from point
-- a to point b, the cheaper of
--   * the straight line at travel.speed (yd/s: the player's, mounted; Tuning.JOURNEY.WALK_YDS
--     without one);
--   * a walk to a known flight point (travel.flights: TravelMemory.flights' list), the flight to
--     another (the Turn-in journey's price: yards * FLIGHT_DETOUR / FLIGHT_YDS +
--     FLIGHT_OVERHEAD_S) and the walk from there.
-- The guide shows such a leg as its flight (Core/PlanLegs.lua: hop).
---------------------------------------------------------------------------
function Route.legs(db, travel)
  local J = ns.Tuning.JOURNEY
  local speed = type(travel.speed) == "number" and travel.speed > 0 and travel.speed or J.WALK_YDS
  local flights = type(travel.flights) == "table" and travel.flights or EMPTY
  -- a walk is the straight line plus a zone's detour (1.13.0, Engine/Detours.lua); a flight the
  -- straight line
  local n, distance, walk = #flights, ns.Geo.distance, ns.Detours.walk
  local air = {} -- [i * (n + 1) + j]: seconds of the flight from i to j, false without one
  local function fly(i, j)
    local key = i * (n + 1) + j
    local v = air[key]
    if v == nil then
      local yd = distance(db, flights[i], flights[j])
      v = yd and yd * J.FLIGHT_DETOUR / J.FLIGHT_YDS + J.FLIGHT_OVERHEAD_S or false
      air[key] = v
    end
    return v
  end
  return function(a, b)
    local best = (walk(db, a, b) or 0) / speed
    if n < 2 or best <= J.FLIGHT_OVERHEAD_S then return best end
    for i = 1, n do
      local up = walk(db, a, flights[i])
      up = up and up / speed
      if up and up + J.FLIGHT_OVERHEAD_S < best then
        for j = 1, n do
          local f = j ~= i and fly(i, j)
          if f and up + f < best then
            local down = walk(db, flights[j], b)
            if down and up + f + down / speed < best then best = up + f + down / speed end
          end
        end
      end
    end
    return best
  end
end

-- opts.travel (else state.travel; in game Core/Advisor.lua sets it from TravelMemory): { speed,
-- flights }, what the legs are timed with (Route.legs); without one, the straight line at run speed.
function Route.forZone(db, state, mapID, candidates, opts)
  opts = opts or {}
  local entries = routeQuests(db, state, mapID, candidates, opts)
  local travel = opts.travel or state.travel
  local leg = travel and Route.legs(db, travel) or nil
  -- Greedy: from the start, the best-scoring hub with something ready, until nothing is.
  -- opts.keep (a re-plan's current target) is the first stop while it is ready (`kept`).
  local function greedy()
    ride(db, entries, mapID)
    local actions = buildActions(entries)
    if #actions == 0 then return nil end
    -- Cluster every action point once, in a deterministic order.
    local points = {}
    for i, a in ipairs(actions) do points[i] = { a.mapID, a.x, a.y, a } end
    local hubs = ns.Hubs.cluster(db, points, ns.Tuning.HUB_RADIUS_YD)
    local prog = newProgress(actions)
    local pos, start = chooseStart(state, mapID, hubs)
    local steps, live = {}, {}
    for i, hub in ipairs(hubs) do live[i] = hub end
    local target, kept = nextHub(db, live, prog, pos, opts.keep)
    while target do
      steps[#steps + 1] = performHub(state, prog, target)
      pos = { target.mapID, target.x, target.y }
      target = nextHub(db, live, prog, pos)
    end
    return steps, kept, start
  end
  local steps, kept, start = greedy()
  if not steps then return {} end
  -- the value check: the route again without the quests not worth their travel
  local legFn = leg or Route.legs(db, EMPTY)
  local dropped = lowValue(db, state, entries, strip(steps), start, legFn, opts.keep)
  if dropped then
    local saved = {}
    for id in pairs(dropped) do saved[id], entries[id] = entries[id], nil end
    local steps2, kept2, start2 = greedy()
    -- taken only when the route without them pays more XP per second
    if steps2 and rateOf(db, state, steps2, start2, legFn) > rateOf(db, state, steps, start, legFn) then
      steps, kept, start = steps2, kept2, start2
    else
      for id, e in pairs(saved) do entries[id] = e end
    end
  end
  -- A timed quest of the log goes first, after the kept step (Route.timed); the optimizer holds
  -- its block and orders the rest.
  local held = 0
  local timed = Route.timedOf(state)
  if timed then steps, held = Route.timed(db, steps, timed, kept and 1 or 0, start, state) end
  -- quick quests after the timed blocks, on the greedy route and on the optimizer's (opts.post)
  local quickFrom = held + 1
  steps = Route.quick(db, steps, start, state, quickFrom)
  if opts.improve == false then return strip(steps) end
  -- Dependency data the greedy used, so the improver's rule matches it, and each quest's
  -- turn-in XP, for the steps' xp after the improver regroups actions.
  local deps, xpOf = {}, {}
  for id, e in pairs(entries) do
    if e.deps then deps[id] = { all = e.deps.all or {}, any = e.deps.any or {} } end
    xpOf[id] = ns.XP.estimate(e.quest, state.level, state.recordedXP) or 0
  end
  -- Step 1 is the optimizer's too (fixed 0) unless it is the kept target, or the route starts
  -- away from the zone (no start: the legs there lead to the greedy's step 1, Core/Plan.lua); a
  -- timed quest's block stays where it is too (held)
  local improveOpts = { clock = opts.clock, deps = deps, xpOf = xpOf,
    speed = travel and travel.speed, leg = leg,
    fixed = math.max((kept or not start) and 1 or 0, held),
    post = function(result) return strip(Route.quick(db, result, start, state, quickFrom)) end }
  -- opts.sliced (in game): the greedy route now, and the job that optimizes it in slices
  if opts.sliced then return strip(steps), ns.RouteImprove.job(db, steps, start, improveOpts, true) end
  return (ns.RouteImprove.improve(db, steps, start, improveOpts))
end
