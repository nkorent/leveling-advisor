-- The zone route improver as it was at 3e521f7 (0.6.1, before Task 6), byte for byte below
-- this header: `git show 3e521f7:LevelingAdvisor/Engine/RouteImprove.lua`. The oracle for
-- spec/engine/route_improve_budget_spec.lua (no zone's route may get longer than with it). Not
-- part of the addon.
-- The 0.6.1 ruling-10 acceptance oracle: delete this file together with that spec when the
-- improver's search (its moves or their order) is redesigned on purpose.
local _, ns = ...

-- Bounded local search (2-opt, Or-opt) over a zone route, then a merge of
-- steps that ended up at the same point. Pure Lua; the clock is injected.
-- The first opts.fixed steps (at least 1) never move: step 1 is Route's weighed choice of the
-- next stop (0.6.1 Task 13), and Route keeps the steps the book shows in that weighed order
-- (Tuning.ROUTE_SHOWN_STEPS, 0.6.1 Task 14). The search shortens the rest by total distance.
local RouteImprove = {}
ns.RouteImprove = RouteImprove

local function point(s) return { s.mapID, s.x, s.y } end

local function legLength(db, a, b)
  if a == nil or b == nil then return 0 end
  return ns.Geo.distance(db, a, b) or 0
end

-- Sum of distances between consecutive steps (plus start -> first step).
function RouteImprove.length(db, steps, start)
  local total, prev = 0, start
  for _, s in ipairs(steps) do
    local p = point(s)
    total = total + legLength(db, prev, p)
    prev = p
  end
  return total
end

-- Per-quest prerequisite IDs (all + any), derived from the DB. Conservative:
-- every listed prerequisite must come first.
local function dbDeps(db, questID)
  local q = db:quest(questID)
  local p = q and q.prereq
  local all = {}
  if p then
    for _, id in ipairs(p.all or {}) do all[#all + 1] = id end
    for _, id in ipairs(p.any or {}) do all[#all + 1] = id end
  end
  return { all = all, any = {} }
end

-- Constraint model over fixed nodes (original step indices).
local function buildModel(db, steps, depsOpt)
  local quests, nodeQuests = {}, {}
  local n = #steps
  for node = 1, n do
    nodeQuests[node] = {}
    for _, a in ipairs(steps[node].actions) do
      local q, kind = a[1], a[2]
      local c = quests[q]
      if not c then
        c = { id = q, objs = {}, all = {}, any = {} }
        quests[q] = c
      end
      if kind == "pickup" then c.pickup = node
      elseif kind == "turnin" then c.turnin = node
      else c.objs[#c.objs + 1] = node end
      local list = nodeQuests[node]
      if list[#list] ~= q then list[#list + 1] = q end
    end
  end
  for q, c in pairs(quests) do
    if c.pickup then
      local d = depsOpt and (depsOpt[q] or { all = {}, any = {} }) or dbDeps(db, q)
      for _, p in ipairs(d.all or {}) do
        local pc = quests[p]
        if pc and pc.turnin then
          c.all[#c.all + 1] = pc.turnin
        end
      end
      for _, p in ipairs(d.any or {}) do
        local pc = quests[p]
        if pc and pc.turnin then
          c.any[#c.any + 1] = pc.turnin
        end
      end
    end
  end
  return { quests = quests, nodeQuests = nodeQuests }
end

local function questOk(c, posOf)
  local pu, tu = c.pickup and posOf[c.pickup], c.turnin and posOf[c.turnin]
  if pu then
    if tu and pu > tu then return false end
    for _, o in ipairs(c.objs) do
      if pu > posOf[o] then return false end
    end
    for _, t in ipairs(c.all) do
      if posOf[t] > pu then return false end
    end
    if #c.any > 0 then
      local ok = false
      for _, t in ipairs(c.any) do
        if posOf[t] <= pu then ok = true; break end
      end
      if not ok then return false end
    end
  end
  if tu then
    for _, o in ipairs(c.objs) do
      if posOf[o] > tu then return false end
    end
  end
  return true
end

local function merge(db, steps)
  local out, fresh = {}, {}
  for _, s in ipairs(steps) do
    local last = out[#out]
    local d = last and ns.Geo.distance(db, point(last), point(s))
    if d and d < 1 then
      if not fresh[last] then
        local copy = {}
        for k, v in pairs(last) do copy[k] = v end
        copy.actions, copy.counts, copy.xp = {}, {}, last.xp or 0
        for _, a in ipairs(last.actions) do copy.actions[#copy.actions + 1] = a end
        for k, v in pairs(last.counts or {}) do copy.counts[k] = v end
        fresh[copy] = true
        last = copy
        out[#out] = copy
      end
      for _, a in ipairs(s.actions) do last.actions[#last.actions + 1] = a end
      for k, v in pairs(s.counts or {}) do last.counts[k] = (last.counts[k] or 0) + v end
      last.xp = last.xp + (s.xp or 0)
    else
      out[#out + 1] = s
    end
  end
  return out
end

-- The search budget: the evaluated-move cap, which needs no clock, and with a clock the time
-- limit on top.
local function newBudget(clock)
  local T = ns.Tuning
  return {
    clock = clock, t0 = clock and clock(), evaluated = 0, expired = false,
    cap = T.ROUTE_IMPROVE_MAX_EVALUATED, maxMs = T.ROUTE_IMPROVE_MAX_MS,
  }
end

-- The one place that sets `expired`: at the evaluated-move cap, or with a clock past the time
-- limit. True when the budget is spent; once spent it stays spent.
local function spent(b)
  if not b.expired and (b.evaluated >= b.cap or (b.clock and b.clock() - b.t0 > b.maxMs)) then
    b.expired = true
  end
  return b.expired
end

-- Counts one evaluated move; the budget is checked at the cap and every 200 moves (the clock
-- is not read more often). True when the budget is spent.
local function tick(b)
  local e = b.evaluated + 1
  b.evaluated = e
  if e >= b.cap or e % 200 == 0 then return spent(b) end
  return b.expired
end

-- Distance between nodes 1 .. n, cached; a missing node (past the last step) is 0 away. The
-- start is no node: step 1 never moves, so the leg to it is the same in every order.
local function distanceCache(db, steps)
  local n = #steps
  local pts, dist = {}, {}
  for i = 1, n do pts[i] = point(steps[i]) end
  return function(a, b)
    if a == nil or b == nil then return 0 end
    local k = a * (n + 1) + b
    local v = dist[k]
    if v == nil then
      v = legLength(db, pts[a], pts[b])
      dist[k] = v; dist[b * (n + 1) + a] = v
    end
    return v
  end
end

-- The search state (s): ord (position -> node), posOf (node -> position), n, fixed (the
-- positions 1..fixed that never move, at least 1), D (distances), model, minGain, budget,
-- stats, and the scratch lists buf, rest and old. The moves touch positions fixed+1..n only.

-- Rewrites ord[lo..hi] from buf and refreshes posOf.
local function write(s, lo, hi, buf)
  local ord, posOf = s.ord, s.posOf
  for t = lo, hi do
    local node = buf[t - lo + 1]
    ord[t] = node; posOf[node] = t
  end
end

-- Checks every constraint that a change inside positions lo..hi can affect.
-- Quests that only depend on a moved turn-in need no recheck: their pickup
-- lies outside the range, and a rewrite keeps each moved step inside it, so
-- the order relative to anything outside is unchanged.
local function rangeOk(s, lo, hi)
  local stamp, seen = s.stamp + 1, s.seen
  s.stamp = stamp
  local model, ord, posOf = s.model, s.ord, s.posOf
  for t = lo, hi do
    for _, q in ipairs(model.nodeQuests[ord[t]]) do
      if seen[q] ~= stamp then
        seen[q] = stamp
        if not questOk(model.quests[q], posOf) then return false end
      end
    end
  end
  return true
end

-- Applies the rewrite when valid (and counts the move); otherwise restores the old range.
local function tryWrite(s, lo, hi, buf)
  local ord, old = s.ord, s.old
  for t = lo, hi do old[t - lo + 1] = ord[t] end
  write(s, lo, hi, buf)
  if rangeOk(s, lo, hi) then
    s.stats.moves = s.stats.moves + 1
    return true
  end
  write(s, lo, hi, old)
  return false
end

-- 2-opt: reverse each run i..j (i past the fixed steps) that shortens the route. Returns
-- whether a move was made; stops when the budget is spent.
local function twoOptPass(s)
  local ord, n, D, minGain, budget, buf = s.ord, s.n, s.D, s.minGain, s.budget, s.buf
  local moved = false
  for i = s.fixed + 1, n - 1 do
    for j = i + 1, n do
      if tick(budget) then return moved end
      local a, b = ord[i - 1], ord[i]
      local c, d = ord[j], ord[j + 1]
      if D(a, b) + D(c, d) - D(a, c) - D(b, d) > minGain then
        for t = i, j do buf[t - i + 1] = ord[i + j - t] end
        if tryWrite(s, i, j, buf) then moved = true end
      end
    end
  end
  return moved
end

-- Or-opt: move a run of 1-3 steps (past the fixed steps) to the first place after them where
-- it shortens the route. Returns whether a move was made; stops when the budget is spent.
local function orOptPass(s)
  local ord, n, D, minGain, budget, fixed = s.ord, s.n, s.D, s.minGain, s.budget, s.fixed
  local buf, rest = s.buf, s.rest
  local moved = false
  for len = 1, 3 do
    local i = fixed + 1
    while i <= n - len + 1 do
      local k = i + len - 1
      local a, b = ord[i - 1], ord[k + 1]
      local first, last = ord[i], ord[k]
      local removeGain = D(a, first) + D(last, b) - D(a, b)
      local applied = false
      if removeGain > minGain then
        local rn = 0
        for t = 1, n do
          if t < i or t > k then rn = rn + 1; rest[rn] = ord[t] end
        end
        rest[rn + 1] = nil  -- no stale tail from an earlier, longer fill
        -- rest[1..fixed] are the fixed steps: the run goes after them
        for m = fixed, rn do
          if m ~= i - 1 then
            if tick(budget) then return moved end
            local p, q = rest[m], rest[m + 1]
            if removeGain - (D(p, first) + D(last, q) - D(p, q)) > minGain then
              local lo, hi, c = nil, nil, 0
              if m < i - 1 then
                lo, hi = m + 1, k
                for t = i, k do c = c + 1; buf[c] = ord[t] end
                for t = m + 1, i - 1 do c = c + 1; buf[c] = ord[t] end
              else
                lo, hi = i, m + len
                for t = k + 1, m + len do c = c + 1; buf[c] = ord[t] end
                for t = i, k do c = c + 1; buf[c] = ord[t] end
              end
              if tryWrite(s, lo, hi, buf) then
                moved, applied = true, true
                break
              end
            end
          end
        end
      end
      -- after a move the run at i is new; look at it again
      if not applied then i = i + 1 end
    end
  end
  return moved
end

-- One pass: 2-opt, then Or-opt unless the budget ran out. Returns whether a move was made.
local function sweep(s)
  local moved = twoOptPass(s)
  if s.budget.expired then return moved end
  local movedOr = orOptPass(s)
  return moved or movedOr
end

-- opts: clock (milliseconds), deps (Route's dependency data), fixed (the leading steps that
-- keep their order: 1 when nil, never less).
function RouteImprove.improve(db, steps, start, opts)
  opts = opts or {}
  local T = ns.Tuning
  local n = #steps
  local before = RouteImprove.length(db, steps, start)
  local stats = { before = before, after = before, passes = 0, moves = 0 }
  if n == 0 then return {}, stats end

  local model = buildModel(db, steps, opts.deps)
  local ord, posOf = {}, {}
  for i = 1, n do ord[i] = i; posOf[i] = i end
  for _, c in pairs(model.quests) do
    if not questOk(c, posOf) then
      stats.invalidInput = true
      local copy = {}
      for i = 1, n do copy[i] = steps[i] end
      local result = merge(db, copy)
      stats.after = RouteImprove.length(db, result, start)
      return result, stats
    end
  end

  local fixed = math.max(1, math.floor(tonumber(opts.fixed) or 1))
  local s = {
    ord = ord, posOf = posOf, n = n, fixed = fixed, D = distanceCache(db, steps), model = model,
    minGain = T.ROUTE_IMPROVE_MIN_GAIN_YD,
    budget = newBudget(opts.clock), stats = stats,
    buf = {}, rest = {}, old = {}, stamp = 0, seen = {},
  }
  while stats.passes < T.ROUTE_IMPROVE_MAX_PASSES do
    if stats.passes > 0 and spent(s.budget) then break end
    stats.passes = stats.passes + 1
    if not sweep(s) or s.budget.expired then break end
  end

  stats.evaluated = s.budget.evaluated
  local result = {}
  for i = 1, n do result[i] = steps[ord[i]] end
  if RouteImprove.length(db, result, start) > before + 1e-6 then
    -- safety net: never return a longer route
    stats.reverted = true
    for i = 1, n do result[i] = steps[i] end
  end
  result = merge(db, result)
  stats.after = RouteImprove.length(db, result, start)
  return result, stats
end
