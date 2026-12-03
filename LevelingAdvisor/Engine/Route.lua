local _, ns = ...

-- Zone route: an ordered list of hub stops (steps). Pure Lua.
-- The greedy builds it: from the player, the weighed choice of the next stop (nextHub), again
-- and again; a re-plan's kept target (opts.keep, the step the player is doing) is step 1 while it
-- is ready. RouteImprove then optimizes the whole route for the time to clear the zone (0.9.0
-- Task 2b), unless opts.improve == false: a kept step 1 stays; without one, from where the player
-- stands in the zone, step 1 is the optimizer's choice too (0.9.0 Task 2f).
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
-- (an orange follow-up waits in Later). Independent of the route.
local function chainCandidates(db, state, mapID, entries)
  local out = {}
  local completed = state.completed or {}
  local eliteOff = state.settings and state.settings.elite == false
  local ids = db:questsInZone(mapID)
  for _, id in ipairs(ids) do
    local q = not entries[id] and db:quest(id) or nil
    if q and not q.dungeonQuest and q.giver and q.giver.mapID == mapID
        and not (eliteOff and ns.Candidates.isGroupQuest(q)) then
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
            and ns.Candidates.fits(ns.Candidates.fitOf(q, state)) then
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

-- The turn-ins quest id's objectives wait for: { { index = objective index, after = { questIDs } },
-- ... }, or nil. A short quest of a shared item whose own need the bags hold (Adapter.shareItems'
-- `after`: the server counts it complete, so a quest-only item no longer drops for it) collects
-- once the quests served ahead of it are handed in; only the turn-ins the route makes count.
local function waitsOf(entries, state, id)
  local entry = type(state.log) == "table" and state.log[id]
  local shared = type(entry) == "table" and entry.shared
  if type(shared) ~= "table" then return nil end
  local out
  for _, s in ipairs(shared) do
    local after
    for _, p in ipairs(type(s.after) == "table" and s.after or EMPTY) do
      if hasTurnin(entries, p) then
        after = after or {}
        after[#after + 1] = p
      end
    end
    if after then
      out = out or {}
      out[#out + 1] = { index = s.index, after = after }
    end
  end
  return out
end

-- The turn-ins objective `index` of a quest with waits (waitsOf) waits for, or nil.
local function afterOf(waits, index)
  for _, w in ipairs(waits or EMPTY) do
    if w.index == index then return w.after end
  end
  return nil
end

-- All actions of the route, in deterministic order (questID, then kind). An objective
-- action carries its point's objective index (nil when the point names none) and the turn-ins it
-- waits for (after, nil when none; its quest's entry holds them all: waits). Each action's
-- weight in the next-stop choice (nextHub) is set here once: Tuning.ROUTE_WEIGHT of its kind.
local function buildActions(entries, state)
  local weights = ns.Tuning.ROUTE_WEIGHT
  local qids = {}
  for id in pairs(entries) do qids[#qids + 1] = id end
  table.sort(qids)
  local actions = {}
  local function add(e, kind, p)
    local index = kind == "objective" and indexOf(p) or nil
    actions[#actions + 1] = {
      questID = e.quest.id, kind = kind, mapID = p.mapID, x = p.x, y = p.y,
      entry = e, objectiveIndex = index, after = kind == "objective" and afterOf(e.waits, index) or nil,
      weight = weights[kind] or 0,
    }
  end
  for _, id in ipairs(qids) do
    local e = entries[id]
    e.waits = waitsOf(entries, state, id)
    if e.pickup then add(e, "pickup", e.pickup) end
    for _, p in ipairs(e.objectives) do add(e, "objective", p) end
    if e.turnin then add(e, "turnin", e.turnin) end
  end
  return actions
end

-- Progress of the walk: the quests picked up (those already in the log start so) and
-- turned in, and how many objectives each quest still has.
local function newProgress(actions)
  local prog = { turnedIn = {}, pickedUp = {}, objectivesLeft = {} }
  local pickedUp, objectivesLeft = prog.pickedUp, prog.objectivesLeft
  for _, a in ipairs(actions) do
    if a.kind == "objective" then
      objectivesLeft[a.questID] = (objectivesLeft[a.questID] or 0) + 1
    end
    if a.entry.status ~= "eligible" then pickedUp[a.questID] = true end
  end
  return prog
end

-- True when action a can be done now: a pickup once its chain deps are turned in, an
-- objective once its quest is picked up and the turn-ins it waits for (a.after) are done, a
-- turn-in once picked up with no objective left.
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
    if not prog.pickedUp[a.questID] then return false end
    local after = a.after
    if after then
      for i = 1, #after do
        if not prog.turnedIn[after[i]] then return false end
      end
    end
    return true
  end
  return prog.pickedUp[a.questID] == true and (prog.objectivesLeft[a.questID] or 0) == 0
end

local function perform(prog, a)
  a.done = true
  if a.kind == "pickup" then prog.pickedUp[a.questID] = true
  elseif a.kind == "objective" then
    prog.objectivesLeft[a.questID] = prog.objectivesLeft[a.questID] - 1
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
          -- same-map distance, as Geo.distance computes it
          local dx, dy = (hub.x - posX) / 100 * posW, (hub.y - posY) / 100 * posH
          d = math.sqrt(dx * dx + dy * dy)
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
        step.actions[#step.actions + 1] = { a.questID, a.kind, a.objectiveIndex }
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

function Route.forZone(db, state, mapID, candidates, opts)
  opts = opts or {}
  local entries = routeQuests(db, state, mapID, candidates, opts)
  local actions = buildActions(entries, state)
  if #actions == 0 then return {} end

  -- Cluster every action point once, in a deterministic order.
  local points = {}
  for i, a in ipairs(actions) do points[i] = { a.mapID, a.x, a.y, a } end
  local hubs = ns.Hubs.cluster(db, points, ns.Tuning.HUB_RADIUS_YD)

  -- Greedy: from the start, the best-scoring hub with something ready, until nothing is.
  local prog = newProgress(actions)
  local pos, start = chooseStart(state, mapID, hubs)
  local steps, live = {}, {}
  for i, hub in ipairs(hubs) do live[i] = hub end
  -- opts.keep (a re-plan's current target) is the first stop while it is ready (`kept`)
  local target, kept = nextHub(db, live, prog, pos, opts.keep)
  while target do
    steps[#steps + 1] = performHub(state, prog, target)
    pos = { target.mapID, target.x, target.y }
    target = nextHub(db, live, prog, pos)
  end
  if opts.improve == false then return steps end
  -- Dependency data the greedy used (chain deps, the waits of shared items' objectives), so the
  -- improver's rules match it, and each quest's turn-in XP, for the steps' xp after the improver
  -- regroups actions.
  local deps, waits, xpOf = {}, {}, {}
  for id, e in pairs(entries) do
    if e.deps then deps[id] = { all = e.deps.all or {}, any = e.deps.any or {} } end
    waits[id] = e.waits
    xpOf[id] = ns.XP.estimate(e.quest, state.level, state.recordedXP) or 0
  end
  -- Step 1 is the optimizer's too (fixed 0) unless it is the kept target, or the route starts
  -- away from the zone (no start: the legs there lead to the greedy's step 1, Core/Plan.lua)
  local improveOpts = { clock = opts.clock, deps = deps, waits = waits, xpOf = xpOf,
    fixed = (kept or not start) and 1 or 0 }
  -- opts.sliced (in game): the greedy route now, and the job that optimizes it in slices
  if opts.sliced then return steps, ns.RouteImprove.job(db, steps, start, improveOpts, true) end
  return (ns.RouteImprove.improve(db, steps, start, improveOpts))
end
