local _, ns = ...

-- The zone route's optimizer (0.9.0 Task 2b). Pure Lua; the clock is injected.
-- It minimizes the time to clear the zone in the cost model below (the one tools/route-eval.lua
-- replays): travel at run speed plus a fixed time per action. Every order it makes keeps the
-- quest rules: a pickup before the quest's objectives, those before its turn-in, a chain
-- follow-up's pickup after its prerequisite's turn-in. Step 1 stays by default: a re-plan's kept
-- step, the one the player is doing (0.6.1 Task 13, 0.9.0 Task 2f); opts.fixed fixes more leading
-- steps, and opts.fixed = 0 frees step 1 too (a route with no kept step: its first step is chosen
-- for time like the rest, the leg from the start counted).
-- The search works on two levels:
--   * the steps (one visit to a hub each): 2-opt, and Or-opt runs of 1-3 steps moved forward or
--     backward, also reversed (a run of one is a relocate). Moves the quest order rules out are
--     skipped without being evaluated or counted (0.6.1 Task 6);
--   * the actions: the route is replayed as its sequence of hub visits, each visit doing every
--     action there that is ready (Route's own rule). So an action moves to the first visit of its
--     hub where it can be done (objectives at one area are done in one visit when they are ready
--     together), a visit left with nothing is dropped, and a visit whose actions can all wait for
--     the hub's next visit is dropped when that is shorter (a chain's return visit joins the visit
--     its follow-up needs).
-- Only the steps around a change are looked at again (a work queue, "don't-look bits"). The search
-- starts from the input and from the input with its first steps held a while (the plan before
-- 0.9.0); a local optimum is kicked (a few random moves of short runs, a fixed seed) and searched
-- again; the best route found is kept. With step 1 free all that runs with step 1 held first, then
-- once more with it free from the best route found, so a free step 1 never makes the route longer;
-- the route then starts at the step nearest to the start unless that costs
-- Tuning.ROUTE_FIRST_GAIN_S or more (nearFirst).
-- The work is bounded by a count of evaluated moves (no clock: the same result on every machine)
-- and, with a clock, a time limit. RouteImprove.job runs the same search in slices (in game, one
-- per frame through Core/Scheduler.lua); a sliced search makes exactly the moves of an unsliced one.
local RouteImprove = {}
ns.RouteImprove = RouteImprove

-- A leg's yards: the straight line, plus inside a zone what the walk is longer by where a cliff
-- lies between (1.13.0, Engine/Detours.lua).
local function legLength(db, a, b)
  if a == nil or b == nil then return 0 end
  return ns.Detours.walk(db, a, b) or 0
end

-- Sum of distances between consecutive steps (plus start -> first step). A step is its own
-- point (Geo.distance reads mapID, x and y).
function RouteImprove.length(db, steps, start)
  local total, prev = 0, start
  for _, s in ipairs(steps) do
    total = total + legLength(db, prev, s)
    prev = s
  end
  return total
end

-- The cost model (0.9.0), shared with tools/route-eval.lua: a leg in one zone is its walk
-- (legLength) at opts.speed yards per second (Tuning.JOURNEY.WALK_YDS, a running player), and every
-- action (pickup, objective, turn-in) takes opts.actionS seconds (Tuning.ROUTE_ACTION_S). With
-- opts.leg (1.7.0: Route.legs, the walk at the player's speed or a flight between known flight
-- points, whichever is faster) a leg costs opts.leg(a, b) seconds.
function RouteImprove.legSeconds(db, a, b, opts)
  local leg = opts and opts.leg
  if leg then
    if a == nil or b == nil then return 0 end
    return leg(a, b)
  end
  return legLength(db, a, b) / ((opts and opts.speed) or ns.Tuning.JOURNEY.WALK_YDS)
end

function RouteImprove.actionSeconds(opts)
  return (opts and opts.actionS) or ns.Tuning.ROUTE_ACTION_S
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

-- Read-only, shared: an empty list, and the deps of a quest without any.
local NO_LIST = {}
local NO_DEPS = { all = NO_LIST, any = NO_LIST }

local function depsOf(db, depsOpt, q)
  if depsOpt then return depsOpt[q] or NO_DEPS end
  return dbDeps(db, q)
end

local function merge(db, steps)
  local out, fresh = {}, {}
  for _, s in ipairs(steps) do
    local last = out[#out]
    local d = last and ns.Geo.distance(db, last, s)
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

-- The budget ------------------------------------------------------------------------------------
-- `evaluated` counts the moves looked at, charged before each is looked at (a replay of the route,
-- or a scan for visits to drop, is charged as the moves it costs about the same time as, see
-- REPLAY_WEIGHT). The search stops before it would pass Tuning.ROUTE_IMPROVE_MAX_EVALUATED, and with
-- a clock also once it has run Tuning.ROUTE_IMPROVE_MAX_MS in all. A sliced job (RouteImprove.job)
-- pauses (coroutine.yield) before work that would take its slice past opts.sliceMoves moves or,
-- with a clock, once the slice has run opts.sliceMs milliseconds (Tuning.ROUTE_IMPROVE_SLICE_MS),
-- and resumes where it stopped: the slices change when the search runs, never what it does.
local CHECK_EVERY = 100
-- A replay of the route costs about as much as this many evaluated moves per action in it.
local REPLAY_WEIGHT = 0.25

-- A budget of `cap` moves and, with opts.clock, `maxMs` milliseconds in all (math.huge: none);
-- sliced as above. Shared with the Turn-in route's order search (Engine/JourneyOrder.lua, 0.9.0
-- Task 2d), with tick, startSlice and endSlice: one slicing for both searches.
function RouteImprove.budget(opts, sliced, cap, maxMs)
  local clock = opts.clock
  return {
    clock = clock, evaluated = 0, expired = false, cap = cap,
    maxMs = maxMs, used = 0, sliceStart = clock and clock() or 0,
    sliced = sliced, sliceMs = opts.sliceMs or ns.Tuning.ROUTE_IMPROVE_SLICE_MS, sliceMoves = opts.sliceMoves,
    sliceFrom = 0, slices = 1, largest = 0, longestMs = 0, heavy = 0, checkAt = 0,
  }
end

local function newBudget(opts, sliced)
  local T = ns.Tuning
  return RouteImprove.budget(opts, sliced, T.ROUTE_IMPROVE_MAX_EVALUATED, T.ROUTE_IMPROVE_MAX_MS)
end

-- Closes the current slice's books: its moves and milliseconds (the clock read at `now`).
local function endSlice(b, now)
  if b.evaluated - b.sliceFrom > b.largest then b.largest = b.evaluated - b.sliceFrom end
  if now then
    local ms = now - b.sliceStart
    b.used = b.used + ms
    if ms > b.longestMs then b.longestMs = ms end
  end
end

-- The count at which the budget is checked next: every CHECK_EVERY moves (the clock is not read
-- more often), at the cap and at the slice's end.
local function nextCheck(b)
  local at = b.evaluated + CHECK_EVERY
  if b.cap < at then at = b.cap end
  if b.sliced and b.sliceMoves and b.sliceFrom + b.sliceMoves < at then at = b.sliceFrom + b.sliceMoves end
  b.checkAt = at
end

-- The one place that sets `expired`, and where a sliced job pauses, before w more moves. True when
-- the budget is spent; once spent it stays spent.
local function spent(b, w)
  if b.expired then return true end
  if b.evaluated + w > b.cap then b.expired = true; return true end
  local now = b.clock and b.clock()
  if now and b.used + (now - b.sliceStart) > b.maxMs then b.expired = true; return true end
  if b.sliced and ((b.sliceMoves and b.evaluated + w - b.sliceFrom > b.sliceMoves and b.evaluated > b.sliceFrom)
      or (now and b.sliceMs and now - b.sliceStart >= b.sliceMs)) then
    endSlice(b, now)
    coroutine.yield() -- job.run resumes it, the next slice's start set
    b.slices = b.slices + 1
  end
  nextCheck(b)
  return false
end

-- Charges w (default 1) evaluated moves for the work about to be done. True when the budget is
-- spent: the work is not to be done.
local function tick(b, w)
  local e = b.evaluated + (w or 1)
  if e > b.checkAt and spent(b, w or 1) then return true end
  b.evaluated = e
  if w then b.heavy = b.heavy + w end
  return false
end

-- A sliced job's slice begins (job.run, before it resumes the search): its clock and its count.
local function startSlice(b)
  if b.clock then b.sliceStart = b.clock() end
  b.sliceFrom = b.evaluated
  nextCheck(b)
end

RouteImprove.tick, RouteImprove.startSlice, RouteImprove.endSlice = tick, startSlice, endSlice

-- The search states -------------------------------------------------------------------------------
-- A search state (s) holds one set of steps (its nodes) and an order of them. Its tables are made
-- once and reused for every set of steps it holds later: a job keeps a small pool of states (the
-- best route, the one searched, the one a rebatch builds), so moves, kicks and rebatches make no
-- garbage. The steps: n; nodeHub (node -> hub); the actions acts[aStart[u]..aEnd[u]] (action
-- records, in the order they are done); nodeOrigin (node -> the input step it is, while it is one);
-- actNode (action -> node). The order pairs (derive): pairsL[lStart[u]..lEnd[u]] the nodes that
-- must come after u, pairsE[eStart[u]..eEnd[u]] those that must come before. ord (position ->
-- node), posOf (node -> position), fixed (the positions 1..fixed that never move: 0 once step 1 is
-- free; ord[0] is then the start, node 0, whose hub is the job's start), D (seconds between nodes),
-- bestOrd (an order kept), the scratch lists buf and old, and the work queue (queue, qHead, qTail,
-- inQ: the steps to look at, "don't-look bits": a step leaves the queue when no move from it
-- shortens the route, and a move puts the steps at its new edges back in).
-- The moves touch positions fixed+1..n only. The order is valid all along: the input is checked,
-- and every move is.

-- Whether quest q's actions keep the quest order in s's order: the pickup before its objectives
-- and its turn-in, every `all` prerequisite's turn-in before the pickup and one of the `any` ones,
-- the objectives before the turn-in, and the items it needs first (act.first) no later than its
-- other objectives.
local function questOk(s, q)
  local an, posOf = s.actNode, s.posOf
  local pa, ta = q.pickAct, q.turnAct
  local pu, tu = pa and posOf[an[pa.i]], ta and posOf[an[ta.i]]
  local objs = q.objActs
  if q.firsts > 0 then
    for x = 1, #objs do
      if objs[x].first then
        local fu = posOf[an[objs[x].i]]
        for y = 1, #objs do
          if not objs[y].first and posOf[an[objs[y].i]] < fu then return false end
        end
      end
    end
  end
  if pu then
    if tu and pu > tu then return false end
    for x = 1, #objs do
      if pu > posOf[an[objs[x].i]] then return false end
    end
    local all = q.all
    for x = 1, #all do
      if posOf[an[all[x].turnAct.i]] > pu then return false end
    end
    local any = q.any
    if #any > 0 then
      local ok = false
      for x = 1, #any do
        if posOf[an[any[x].turnAct.i]] <= pu then ok = true; break end
      end
      if not ok then return false end
    end
  end
  if tu then
    for x = 1, #objs do
      if posOf[an[objs[x].i]] > tu then return false end
    end
  end
  return true
end

-- Works out s's order pairs for its n steps (their actions placed: actNode) and puts its order
-- back to the steps' own, the queue empty. The strict order between steps: a pickup comes before
-- its objectives and its turn-in, an objective before the turn-in, and every `all` prerequisite's
-- turn-in before the pickup. `any` prerequisites are no pair (one of several will do); rangeOk
-- checks them.
local function derive(s)
  local an, n, quests = s.actNode, s.n, s.m.quests
  local pu, pv, k = s.pu, s.pv, 0
  for x = 1, #quests do
    local q = quests[x]
    local pa, ta = q.pickAct, q.turnAct
    local up, ut = pa and an[pa.i], ta and an[ta.i]
    local objs = q.objActs
    if up then
      if ut and ut ~= up then k = k + 1; pu[k], pv[k] = up, ut end
      for y = 1, #objs do
        local o = an[objs[y].i]
        if o ~= up then k = k + 1; pu[k], pv[k] = up, o end
      end
      local all = q.all
      for y = 1, #all do
        local t = an[all[y].turnAct.i]
        if t ~= up then k = k + 1; pu[k], pv[k] = t, up end
      end
    end
    if ut then
      for y = 1, #objs do
        local o = an[objs[y].i]
        if o ~= ut then k = k + 1; pu[k], pv[k] = o, ut end
      end
    end
    if q.firsts > 0 then
      for y = 1, #objs do
        if objs[y].first then
          local f = an[objs[y].i]
          for z = 1, #objs do
            local o = an[objs[z].i]
            if not objs[z].first and o ~= f then k = k + 1; pu[k], pv[k] = f, o end
          end
        end
      end
    end
  end
  -- the pairs by node (a counting sort): first the counts, then the fill
  local lStart, lEnd, eStart, eEnd = s.lStart, s.lEnd, s.eStart, s.eEnd
  for u = 1, n do lEnd[u] = 0; eEnd[u] = 0 end
  for x = 1, k do
    local u, v = pu[x], pv[x]
    lEnd[u] = lEnd[u] + 1
    eEnd[v] = eEnd[v] + 1
  end
  local l, e = 1, 1
  for u = 1, n do
    local lc, ec = lEnd[u], eEnd[u]
    lStart[u], eStart[u], lEnd[u], eEnd[u] = l, e, l - 1, e - 1
    l, e = l + lc, e + ec
  end
  local pairsL, pairsE = s.pairsL, s.pairsE
  for x = 1, k do
    local u, v = pu[x], pv[x]
    local a = lEnd[u] + 1
    lEnd[u] = a; pairsL[a] = v
    local b = eEnd[v] + 1
    eEnd[v] = b; pairsE[b] = u
  end
  local ord, posOf, inQ, queue = s.ord, s.posOf, s.inQ, s.queue
  for i = 1, n do ord[i] = i; posOf[i] = i; inQ[i] = false end
  for i = n + 1, s.maxN do ord[i] = nil; inQ[i] = false end
  if n > s.maxN then s.maxN = n end
  for t = s.qHead, s.qTail do queue[t] = nil end
  s.qHead, s.qTail = 1, 0
end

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
  local ord, acts, aStart, aEnd = s.ord, s.acts, s.aStart, s.aEnd
  for t = lo, hi do
    local u = ord[t]
    for x = aStart[u], aEnd[u] do
      local q = acts[x].q
      local qi = q.i
      if seen[qi] ~= stamp then
        seen[qi] = stamp
        if not questOk(s, q) then return false end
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

-- Puts the step at position p in the work queue (a fixed one never).
local function pushAt(s, p)
  if p > s.fixed and p <= s.n then
    local node = s.ord[p]
    if not s.inQ[node] then
      s.inQ[node] = true
      local t = s.qTail + 1
      s.qTail = t
      s.queue[t] = node
    end
  end
end

-- Puts every movable step in the queue.
local function pushAll(s)
  for p = s.fixed + 1, s.n do pushAt(s, p) end
end

-- True when reversing positions i..j would flip a strict pair: some step at i..j-1 must come
-- before the step at j (the order is valid, so none there must come after it). Every longer
-- reversal from i flips that pair too, and a reversal inside i..j keeps its steps inside.
local function flipsPair(s, i, j)
  local posOf, pairsE, u = s.posOf, s.pairsE, s.ord[j]
  for x = s.eStart[u], s.eEnd[u] do
    if posOf[pairsE[x]] >= i then return true end
  end
  return false
end

-- The same from the other end: the step at i must come before one at i+1..j, so this reversal
-- and every longer one ending at j flip a pair.
local function flipsPairLeft(s, i, j)
  local posOf, pairsL, u = s.posOf, s.pairsL, s.ord[i]
  for x = s.lStart[u], s.lEnd[u] do
    if posOf[pairsL[x]] <= j then return true end
  end
  return false
end

-- Reverses positions i..j when valid; the steps at the two new edges go in the queue.
local function reverse(s, i, j)
  local ord, buf = s.ord, s.buf
  for t = i, j do buf[t - i + 1] = ord[i + j - t] end
  if not tryWrite(s, i, j, buf) then return false end
  pushAt(s, i - 1); pushAt(s, i); pushAt(s, j); pushAt(s, j + 1)
  return true
end

-- 2-opt at position p: the first reversal with p at one end that shortens the route. A scan ends
-- at the first reversal that would break the quest order (flipsPair, flipsPairLeft): it and the
-- longer ones are not evaluated. Returns whether a move was made.
local function twoOptAt(s, p)
  local ord, n, D, minGain, budget = s.ord, s.n, s.D, s.minGain, s.budget
  local a, b = ord[p - 1], ord[p]
  for j = p + 1, n do
    if flipsPair(s, p, j) then break end
    if tick(budget) then return false end
    local c, d = ord[j], ord[j + 1]
    if D(a, b) + D(c, d) - D(a, c) - D(b, d) > minGain and reverse(s, p, j) then return true end
  end
  local c, d = ord[p], ord[p + 1]
  for i = p - 1, s.fixed + 1, -1 do
    if flipsPairLeft(s, i, p) then break end
    if tick(budget) then return false end
    a, b = ord[i - 1], ord[i]
    if D(a, b) + D(c, d) - D(a, c) - D(b, d) > minGain and reverse(s, i, p) then return true end
  end
  return false
end

-- The places m the run at i..k can take without breaking the quest order: after every step
-- that must come before one of its steps, and before every step that must come after one. m
-- counts the steps the run goes after, the run left out (rn = n - len of them).
local function runWindow(s, i, k, len, rn)
  local ord, posOf, pairsE, pairsL = s.ord, s.posOf, s.pairsE, s.pairsL
  local eStart, eEnd, lStart, lEnd = s.eStart, s.eEnd, s.lStart, s.lEnd
  local lo, hi = s.fixed, rn
  for t = i, k do
    local u = ord[t]
    for x = eStart[u], eEnd[u] do
      local p = posOf[pairsE[x]]
      if p < i and p > lo then lo = p end
    end
    for x = lStart[u], lEnd[u] do
      local p = posOf[pairsL[x]]
      if p > k and p - len - 1 < hi then hi = p - len - 1 end
    end
  end
  return lo, hi
end

-- Moves the run i..k (reversed when rev) to place m when valid; the steps at its new edges go in
-- the queue.
local function moveRun(s, i, k, m, rev)
  local ord, buf, c, len = s.ord, s.buf, 0, k - i + 1
  local wlo, whi
  if m < i - 1 then
    wlo, whi = m + 1, k
    if rev then
      for t = k, i, -1 do c = c + 1; buf[c] = ord[t] end
    else
      for t = i, k do c = c + 1; buf[c] = ord[t] end
    end
    for t = m + 1, i - 1 do c = c + 1; buf[c] = ord[t] end
  else
    wlo, whi = i, m + len
    for t = k + 1, m + len do c = c + 1; buf[c] = ord[t] end
    if rev then
      for t = k, i, -1 do c = c + 1; buf[c] = ord[t] end
    else
      for t = i, k do c = c + 1; buf[c] = ord[t] end
    end
  end
  if not tryWrite(s, wlo, whi, buf) then return false end
  if m < i - 1 then
    pushAt(s, m); pushAt(s, m + 1); pushAt(s, m + len); pushAt(s, m + len + 1); pushAt(s, k); pushAt(s, k + 1)
  else
    pushAt(s, i - 1); pushAt(s, i); pushAt(s, m); pushAt(s, m + 1); pushAt(s, m + len); pushAt(s, m + len + 1)
  end
  return true
end

-- Or-opt for the run i..k: the first place in its window (from the earliest: a chain's return
-- visit is tried first right after the area visit it waits for) where the run, as it is or
-- reversed (when the quest order inside it allows), shortens the route. A run of one step is a
-- relocate. Returns whether a move was made.
local function orOptRun(s, i, k)
  local ord, n, D, minGain, budget = s.ord, s.n, s.D, s.minGain, s.budget
  local len = k - i + 1
  local first, last = ord[i], ord[k]
  local a, b = ord[i - 1], ord[k + 1]
  local removeGain = D(a, first) + D(last, b) - D(a, b)
  if removeGain <= minGain then return false end
  local lo, hi = runWindow(s, i, k, len, n - len)
  if lo >= hi then return false end
  local canRev = len > 1 and not flipsPair(s, i, k) and not (len == 3 and flipsPair(s, i, i + 1))
  for m = lo, hi do
    if m ~= i - 1 then
      if tick(budget) then return false end
      -- the run between p and q: the m-th and (m+1)-th steps with the run left out
      local p, q
      if m < i - 1 then p, q = ord[m], ord[m + 1] else p, q = ord[m + len], ord[m + len + 1] end
      local base = removeGain + D(p, q)
      local rev, gain = false, base - D(p, first) - D(last, q)
      if canRev then
        local g = base - D(p, last) - D(first, q)
        if g > gain then gain, rev = g, true end
      end
      if gain > minGain and moveRun(s, i, k, m, rev) then
        s.stats.orOptMoves = s.stats.orOptMoves + 1
        return true
      end
    end
  end
  return false
end

-- Or-opt at position p: the runs of 1-3 steps that start or end there.
local function orOptAt(s, p)
  for len = 1, 3 do
    local k = p + len - 1
    if k <= s.n and orOptRun(s, p, k) then return true end
    if s.budget.expired then return false end
  end
  for len = 2, 3 do
    local i = p - len + 1
    if i > s.fixed and orOptRun(s, i, p) then return true end
    if s.budget.expired then return false end
  end
  return false
end

-- Looks at the queued steps until no move shortens the route (a local optimum) or the budget is
-- spent.
local function nodeSearch(s)
  local queue, inQ, posOf, budget = s.queue, s.inQ, s.posOf, s.budget
  while s.qHead <= s.qTail and not budget.expired do
    local u = queue[s.qHead]
    queue[s.qHead] = nil
    s.qHead = s.qHead + 1
    inQ[u] = false
    local p = posOf[u]
    if p > s.fixed and (orOptAt(s, p) or (not budget.expired and twoOptAt(s, p))) then
      pushAt(s, posOf[u])
    end
  end
end

-- A new, empty search state of the job's.
local function newState(ctx)
  local s = {
    m = ctx.m, minGain = ctx.minGain, budget = ctx.budget, stats = ctx.stats, fixed = ctx.fixed,
    held = false, n = 0, maxN = 0, stamp = 0, qHead = 1, qTail = 0,
    nodeHub = {}, nodeOrigin = {}, acts = {}, aStart = {}, aEnd = {}, actNode = {},
    pu = {}, pv = {}, pairsL = {}, lStart = {}, lEnd = {}, pairsE = {}, eStart = {}, eEnd = {},
    ord = { [0] = 0 }, posOf = {}, bestOrd = {}, buf = {}, old = {}, seen = {}, queue = {}, inQ = {},
  }
  -- node 0, the start (the leg to step 1 when it is free; nil: no start, no leg)
  s.nodeHub[0] = ctx.startHub
  local nodeHub, HD = s.nodeHub, ctx.HD
  s.D = function(a, b)
    if a == nil or b == nil then return 0 end
    return HD(nodeHub[a], nodeHub[b])
  end
  return s
end

-- A state of the job's pool that holds nothing now (a new one when every one does), held, with
-- the fixed steps the search has now.
local function take(ctx)
  local pool, s = ctx.pool, nil
  for x = 1, #pool do
    if not pool[x].held then s = pool[x]; break end
  end
  if not s then
    s = newState(ctx)
    pool[#pool + 1] = s
  end
  s.held, s.fixed = true, ctx.fixed
  return s
end

local function free(s) s.held = false end

-- s holds the input steps, in their order.
local function loadInput(ctx, s)
  local m = ctx.m
  local acts, aStart, aEnd, an = s.acts, s.aStart, s.aEnd, s.actNode
  local stepActs, c = m.stepActs, 0
  for node = 1, #stepActs do
    s.nodeHub[node], s.nodeOrigin[node] = m.stepHub[node], node
    aStart[node] = c + 1
    local list = stepActs[node]
    for x = 1, #list do
      local act = list[x]
      c = c + 1
      acts[c] = act; an[act.i] = node
    end
    aEnd[node] = c
  end
  s.n = #stepActs
  derive(s)
end

-- s holds src's steps, numbered in src's order.
local function loadOrdered(s, src)
  local acts, aStart, aEnd, an = s.acts, s.aStart, s.aEnd, s.actNode
  local srcActs, c = src.acts, 0
  for p = 1, src.n do
    local u = src.ord[p]
    s.nodeHub[p], s.nodeOrigin[p] = src.nodeHub[u], src.nodeOrigin[u]
    aStart[p] = c + 1
    for x = src.aStart[u], src.aEnd[u] do
      local act = srcActs[x]
      c = c + 1
      acts[c] = act; an[act.i] = p
    end
    aEnd[p] = c
  end
  s.n = src.n
  derive(s)
end

-- Puts s's kept order (bestOrd) back, the queue emptied.
local function restore(s)
  local ord, o, posOf = s.bestOrd, s.ord, s.posOf
  for i = 1, s.n do
    local node = ord[i]
    o[i] = node; posOf[node] = i
  end
  local queue, inQ = s.queue, s.inQ
  for t = s.qHead, s.qTail do inQ[queue[t]] = false; queue[t] = nil end
  s.qHead, s.qTail = 1, 0
end

-- Keeps s's order (in bestOrd).
local function keepOrder(s)
  local out, ord = s.bestOrd, s.ord
  for i = 1, s.n do out[i] = ord[i] end
end

-- Seconds along the state's order. The leg from the start counts once step 1 is free (fixed 0);
-- while step 1 is held it is the same for every order, and left out.
local function stateCost(s)
  local D, ord, total = s.D, s.ord, 0
  for i = s.fixed == 0 and 1 or 2, s.n do total = total + D(ord[i - 1], ord[i]) end
  return total
end

-- The actions: the route as a sequence of hub visits ---------------------------------------------
-- One record per action of the route (its tuple, quest, kind, hub and index); the hubs are the
-- steps' points (Route makes every step of one hub at the hub's point). A quest's pickup waits for
-- its prerequisites' turn-ins (only those the route makes), its objectives for its pickup, its
-- turn-in for both. stepActs: each input step's action records.
local function actionModel(db, steps, depsOpt, xpOf)
  local hubOf, hubs, quests, slot, acts, stepHub, stepActs = {}, {}, {}, {}, {}, {}, {}
  for i, st in ipairs(steps) do
    -- the hub at the step's very point: hubOf[mapID][x][y]
    local byMap = hubOf[st.mapID]
    if not byMap then byMap = {}; hubOf[st.mapID] = byMap end
    local byX = byMap[st.x]
    if not byX then byX = {}; byMap[st.x] = byX end
    local h = byX[st.y]
    if not h then
      h = #hubs + 1
      byX[st.y] = h
      hubs[h] = { mapID = st.mapID, x = st.x, y = st.y, acts = {}, open = 0 }
    end
    stepHub[i] = h
    local own = {}
    stepActs[i] = own
    for _, a in ipairs(st.actions) do
      local id, kind = a[1], a[2]
      local qi = slot[id]
      if not qi then
        qi = #quests + 1
        slot[id] = qi
        -- every field set here, the replay's too: the record never grows
        quests[qi] = { id = id, i = qi, objs = 0, objActs = {}, all = NO_LIST, any = NO_LIST,
          xp = xpOf and xpOf[id] or 0, pickAct = false, turnAct = false, picked = false, left = 0, turned = false,
          firsts = 0, firstLeft = 0 }
      end
      local q = quests[qi]
      local k = kind == "pickup" and 1 or kind == "turnin" and 3 or 2
      local act = { tuple = a, q = q, k = k, hub = h, i = #acts + 1, done = false, first = k == 2 and a.first == true }
      if act.first then q.firsts = q.firsts + 1 end
      if k == 1 then q.pickAct = act
      elseif k == 3 then q.turnAct = act
      else
        q.objs = q.objs + 1
        q.objActs[#q.objActs + 1] = act
      end
      acts[act.i] = act
      own[#own + 1] = act
      local list = hubs[h].acts
      list[#list + 1] = act
    end
  end
  -- a pickup's prerequisites the route turns in (a quest without keeps the shared empty lists)
  for _, q in ipairs(quests) do
    if q.pickAct then
      local d = depsOf(db, depsOpt, q.id)
      for _, p in ipairs(d.all or NO_LIST) do
        local pq = slot[p] and quests[slot[p]]
        if pq and pq.turnAct then
          if q.all == NO_LIST then q.all = {} end
          q.all[#q.all + 1] = pq
        end
      end
      for _, p in ipairs(d.any or NO_LIST) do
        local pq = slot[p] and quests[slot[p]]
        if pq and pq.turnAct then
          if q.any == NO_LIST then q.any = {} end
          q.any[#q.any + 1] = pq
        end
      end
    end
  end
  return { hubs = hubs, quests = quests, acts = acts, stepHub = stepHub, stepActs = stepActs, seq = {} }
end

local function ready(act)
  local q, k = act.q, act.k
  if k == 1 then
    local all = q.all
    for x = 1, #all do
      if not all[x].turned then return false end
    end
    local any = q.any
    if #any > 0 then
      for x = 1, #any do
        if any[x].turned then return true end
      end
      return false
    end
    return true
  elseif k == 2 then
    return q.picked and (act.first or q.firstLeft == 0)
  end
  return q.picked and q.left == 0
end

local KIND_NAMES = { "pickup", "objective", "turnin" }

-- Replays the visits seq[1..n] (hub indices): each does every action of its hub that is ready,
-- until none is; a visit that does nothing is left out. Returns whether every action was done.
-- With `into` (a search state) the visits that do something become its steps (derive works out
-- the rest). With `same` (a search state whose order seq is) it only says whether the replay
-- gives that state's steps again: the same visits with the same number of actions each (actions
-- only ever move to earlier visits, so then nothing moved). With neither it only checks.
local function replay(m, seq, n, same, into)
  local hubs, quests, acts = m.hubs, m.quests, m.acts
  for x = 1, #quests do
    local q = quests[x]
    q.picked, q.left, q.turned, q.firstLeft = not q.pickAct, q.objs, false, q.firsts
  end
  for x = 1, #acts do acts[x].done = false end
  for x = 1, #hubs do hubs[x].open = #hubs[x].acts end
  local remaining = #acts
  local intoActs, aStart, aEnd, an, nodeHub, origin
  if into then
    intoActs, aStart, aEnd, an = into.acts, into.aStart, into.aEnd, into.actNode
    nodeHub, origin = into.nodeHub, into.nodeOrigin
  end
  local c, node = 0, 0
  for v = 1, n do
    local h = seq[v]
    local hub = hubs[h]
    local count = 0
    if hub.open > 0 then
      local list = hub.acts
      local progressed = true
      while progressed do
        progressed = false
        for j = 1, #list do
          local act = list[j]
          if not act.done and ready(act) then
            act.done = true
            hub.open = hub.open - 1
            remaining = remaining - 1
            count = count + 1
            local q, k = act.q, act.k
            if k == 1 then q.picked = true
            elseif k == 2 then
              q.left = q.left - 1
              if act.first then q.firstLeft = q.firstLeft - 1 end
            else q.turned = true end
            if into then
              if count == 1 then
                node = node + 1
                nodeHub[node], origin[node], aStart[node] = h, false, c + 1
              end
              c = c + 1
              intoActs[c] = act; an[act.i] = node; aEnd[node] = c
            end
            progressed = true
          end
        end
      end
    end
    if same then
      local u = same.ord[v]
      if count ~= same.aEnd[u] - same.aStart[u] + 1 then return false end
    end
  end
  if same then return true end
  if into then into.n = node end
  return remaining == 0
end

-- The visits rebatched: s's steps replayed as visits (every action at the first visit of its hub
-- where it is ready), then, the most saving first, each visit dropped whose actions can all wait
-- for the next visit of its hub. Returns a held state with the new steps (in their own order,
-- their pairs derived), or nil when that changes nothing.
local function rebatch(ctx, s)
  local m, budget, HD, fixed = ctx.m, ctx.budget, ctx.HD, ctx.fixed
  local hubAt, n = ctx.hubAt, s.n
  for i = 1, n do hubAt[i] = s.nodeHub[s.ord[i]] end
  if tick(budget, REPLAY_WEIGHT * #m.acts) then return nil end
  -- c: the current steps, s's until something moves, then the spare's (in their own order)
  local c, spare = s, nil
  if not replay(m, hubAt, n, s) then
    spare = take(ctx)
    replay(m, hubAt, n, nil, spare)
    derive(spare)
    c = spare
    for i = 1, spare.n do hubAt[i] = spare.nodeHub[i] end
  end
  local skip, nextOf, lastAt, lastSeen = ctx.skip, ctx.nextOf, ctx.lastAt, ctx.lastSeen
  local skipStamp = ctx.skipStamp + 1
  ctx.skipStamp = skipStamp
  while true do
    -- After a replay no action can go to an earlier visit of its hub (it was not ready there),
    -- so dropping visit p moves its actions to the hub's next visit p2: fine when every step
    -- that must come after one of them is at p2 or later (the replay checks the rest: a
    -- prerequisite of which one of several will do).
    local nc = c.n
    if tick(budget, nc) then break end
    local stamp = ctx.hubStamp + 1
    ctx.hubStamp = stamp
    for p = nc, 1, -1 do
      local h = hubAt[p]
      nextOf[p] = lastSeen[h] == stamp and lastAt[h]
      lastSeen[h], lastAt[h] = stamp, p
    end
    local ord, posOf, pairsL, lStart, lEnd = c.ord, c.posOf, c.pairsL, c.lStart, c.lEnd
    local bestP, bestGain = nil, ctx.minGain
    for p = fixed + 1, nc do
      local p2 = nextOf[p]
      if p2 and skip[p] ~= skipStamp then
        local ok, u = true, ord[p]
        for x = lStart[u], lEnd[u] do
          if posOf[pairsL[x]] < p2 then ok = false; break end
        end
        if ok then
          local prev, h = hubAt[p - 1], hubAt[p]
          local nxt = p < nc and hubAt[p + 1] or nil
          local gain = HD(prev, h)
          if nxt then gain = gain + HD(h, nxt) - HD(prev, nxt) end
          if gain > bestGain then bestP, bestGain = p, gain end
        end
      end
    end
    if not bestP or tick(budget, REPLAY_WEIGHT * #m.acts) then break end
    local seq, cnt = m.seq, 0
    for p = 1, nc do
      if p ~= bestP then cnt = cnt + 1; seq[cnt] = hubAt[p] end
    end
    if replay(m, seq, cnt) then
      if not spare then spare = take(ctx) end
      replay(m, seq, cnt, nil, spare)
      derive(spare)
      c = spare
      for i = 1, spare.n do hubAt[i] = spare.nodeHub[i] end
      ctx.stats.dropped = ctx.stats.dropped + 1
      skipStamp = skipStamp + 1
      ctx.skipStamp = skipStamp
    else
      skip[bestP] = skipStamp -- never drop work
    end
  end
  return spare
end

-- Searches from s to a local optimum: the queued steps' moves until none shortens the route, then
-- a rebatch, again (every step queued) while that changes the steps. Returns the state there (s or
-- another held one: s is let go unless it is the best route's) and its cost.
local function settle(ctx, s)
  local stats, budget = ctx.stats, ctx.budget
  while true do
    stats.passes = stats.passes + 1
    nodeSearch(s)
    if budget.expired then break end
    local spare = rebatch(ctx, s)
    if not spare then break end
    if s ~= ctx.best then free(s) end
    s = spare
    pushAll(s)
  end
  return s, stateCost(s)
end

-- A deterministic generator (Park-Miller): each call gives the next number in [0, 1).
local function generator(seed)
  local x = seed
  return function()
    x = (x * 16807) % 2147483647
    return x / 2147483647
  end
end
RouteImprove.generator = generator

-- The kick: up to ROUTE_IMPROVE_KICK_MOVES runs of 1-3 steps moved to a random place their window
-- allows (the steps at the new edges go in the queue).
local function kick(ctx, s)
  local T, rnd, n, fixed = ns.Tuning, ctx.rnd, s.n, s.fixed
  local moves = 0
  for _ = 1, T.ROUTE_IMPROVE_KICK_TRIES do
    if moves >= T.ROUTE_IMPROVE_KICK_MOVES then break end
    local len = 1 + math.floor(rnd() * 3)
    local room = n - len - fixed + 1
    if room >= 1 then
      local i = fixed + 1 + math.floor(rnd() * room)
      local k = i + len - 1
      local lo, hi = runWindow(s, i, k, len, n - len)
      if lo < hi then
        local m = lo + math.floor(rnd() * (hi - lo + 1))
        if m ~= i - 1 and moveRun(s, i, k, m, false) then moves = moves + 1 end
      end
    end
  end
end

-- A local optimum s (cost) against the best route so far (best, bestCost): s is the best route
-- now when it is shorter, else it is let go. Returns the best route's state and cost, and whether
-- s was shorter.
local function better(ctx, best, bestCost, s, cost)
  if cost < bestCost - ctx.minGain then
    if s ~= best then free(best) end
    keepOrder(s)
    ctx.best = s
    return s, cost, true
  end
  if s ~= best then free(s) end
  return best, bestCost, false
end

-- The best route (best, its cost) kicked and searched again until ROUTE_IMPROVE_MAX_KICKS kicks in
-- a row (no more than the route has steps) find nothing shorter or the budget is spent. Returns the
-- best route's state and cost then.
local function kicks(ctx, best, bestCost)
  local idle, maxIdle = 0, math.min(ns.Tuning.ROUTE_IMPROVE_MAX_KICKS, #ctx.steps)
  while not ctx.budget.expired and idle < maxIdle do
    ctx.stats.kicks = ctx.stats.kicks + 1
    restore(best)
    kick(ctx, best)
    local shorter
    best, bestCost, shorter = better(ctx, best, bestCost, settle(ctx, best))
    idle = shorter and 0 or idle + 1
  end
  return best, bestCost
end

-- Step 1 free, the route starts at the hub nearest to the start with something ready there (the
-- step beside the player), unless the free order `best` is at least Tuning.ROUTE_FIRST_GAIN_S
-- faster than the order that starts there: that hub's visit put first (the replay does there what
-- is ready, and the later visits the rest), searched to a local optimum with it held while the
-- budget lasts (0.9.0 Task 2f: never walk away from the step beside the player to save a few
-- seconds). Returns the state to keep (stats.nearFirst when it is the order that starts there).
local function nearFirst(ctx, best)
  local m, HD, home = ctx.m, ctx.HD, ctx.startHub
  restore(best)
  -- the nearest hub with an action ready before anything is done (the replay's start)
  local quests, acts = m.quests, m.acts
  for x = 1, #quests do
    local q = quests[x]
    q.picked, q.left, q.turned, q.firstLeft = not q.pickAct, q.objs, false, q.firsts
  end
  local near, nearD
  for x = 1, #acts do
    local act = acts[x]
    if ready(act) then
      local d = HD(home, act.hub)
      if near == nil or d < nearD then near, nearD = act.hub, d end
    end
  end
  local n = best.n
  if near == nil or HD(home, best.nodeHub[best.ord[1]]) <= nearD then return best end
  local seq = m.seq
  seq[1] = near
  for i = 1, n do seq[i + 1] = best.nodeHub[best.ord[i]] end
  ctx.fixed = 1
  local v = take(ctx)
  if not replay(m, seq, n + 1, nil, v) then
    free(v)
    return best
  end
  derive(v)
  pushAll(v)
  v = settle(ctx, v)
  ctx.fixed, best.fixed, v.fixed = 0, 0, 0
  if stateCost(v) - stateCost(best) < ns.Tuning.ROUTE_FIRST_GAIN_S then
    free(best)
    keepOrder(v)
    ctx.best = v
    ctx.stats.nearFirst = true
    return v
  end
  free(v)
  return best
end

-- The whole search: from the input steps (ctx.first), and from them with their first
-- Tuning.ROUTE_IMPROVE_STAGE_STEPS steps held at first (Route's weighed choices, the plan before
-- 0.9.0) and then freed; then the best route found is kicked and searched again (kicks). With
-- step 1 free (ctx.free) the best route is then searched and kicked again with step 1 free, the leg
-- from the start counted: never longer than with step 1 held; and it starts beside the player
-- unless that costs Tuning.ROUTE_FIRST_GAIN_S or more (nearFirst). Returns the best route's state,
-- in its order.
local function search(ctx)
  local budget = ctx.budget
  local n = #ctx.steps
  local s = ctx.first
  pushAll(s)
  local best, bestCost = settle(ctx, s)
  keepOrder(best)
  ctx.best = best
  local stage, fixed = ns.Tuning.ROUTE_IMPROVE_STAGE_STEPS, ctx.fixed
  -- held steps leave two or more to move, else the start is the first one
  if stage > fixed and n > stage + 1 and not budget.expired then
    ctx.fixed = stage
    local held = take(ctx)
    loadInput(ctx, held)
    pushAll(held)
    held = settle(ctx, held)
    ctx.fixed = fixed
    s = take(ctx)
    loadOrdered(s, held)
    free(held)
    pushAll(s)
    best, bestCost = better(ctx, best, bestCost, settle(ctx, s))
  end
  best, bestCost = kicks(ctx, best, bestCost)
  if ctx.free then
    if not budget.expired then
      -- step 1 free from here: its cost counts the leg from the start
      restore(best)
      ctx.fixed, best.fixed = 0, 0
      local cost = stateCost(best)
      pushAll(best)
      best = kicks(ctx, better(ctx, best, cost, settle(ctx, best)))
    end
    if ctx.startHub then best = nearFirst(ctx, best) end
  end
  restore(best)
  return best
end

-- The steps of s in its order: a step that is still an input step is that table; the others are
-- made here.
local function stepsOf(ctx, s)
  local out, hubs = {}, ctx.m.hubs
  local ord, origin, acts = s.ord, s.nodeOrigin, s.acts
  for p = 1, s.n do
    local u = ord[p]
    local o = origin[u]
    if o then
      out[p] = ctx.steps[o]
    else
      local hub = hubs[s.nodeHub[u]]
      local step = { mapID = hub.mapID, x = hub.x, y = hub.y, actions = {},
        counts = { pickup = 0, objective = 0, turnin = 0 }, xp = 0 }
      local list, counts = step.actions, step.counts
      for x = s.aStart[u], s.aEnd[u] do
        local act = acts[x]
        list[#list + 1] = act.tuple
        local kind = KIND_NAMES[act.k]
        counts[kind] = counts[kind] + 1
        if act.k == 3 then step.xp = step.xp + act.q.xp end
      end
      out[p] = step
    end
  end
  return out
end

-- Seconds between hubs, cached. With `start` (a point) the start is one more hub, its index the
-- second result.
local function hubDistance(db, hubs, opts, start)
  local nh = #hubs
  local pts, cache = {}, {}
  for h = 1, nh do pts[h] = { hubs[h].mapID, hubs[h].x, hubs[h].y } end
  local startHub
  if start then startHub = nh + 1; pts[startHub] = start end
  local width = nh + 2
  return function(a, b)
    if a == nil or b == nil then return 0 end
    local key = a * width + b
    local v = cache[key]
    if v == nil then
      v = RouteImprove.legSeconds(db, pts[a], pts[b], opts)
      cache[key] = v; cache[b * width + a] = v
    end
    return v
  end, startHub
end

-- A job over steps from start. opts: clock (milliseconds), deps (Route's dependency data),
-- xpOf (questID -> the XP of its turn-in, for the steps' xp), post (steps -> steps: applied to the
-- result, 1.3.1: Route's quick quests), fixed (the leading steps that keep
-- their order: 1 when nil; 0 frees step 1 too, job.free, the leg from start counted, none without
-- one), sliceMoves / sliceMs (a sliced job: job:run() does one slice), speed / actionS (the cost
-- model's). job:run() returns true once the search is done (a sliced job whose search throws is
-- done with its input, and job.run throws that error once); then job.result holds the steps and
-- job.stats the stats: passes (local optima reached), moves, orOptMoves, dropped (visits), kicks,
-- evaluated (the budget's count), tried (moves looked at, without the replays), slices,
-- largestSlice (the most moves one slice counted), longestSliceMs and usedMs (with a clock), states (the search states it made: they are reused, never rebuilt),
-- nearFirst (step 1 free: true when the route starts beside the start rather than in the free
-- order, nearFirst).
function RouteImprove.job(db, steps, start, opts, sliced)
  opts = opts or {}
  local T = ns.Tuning
  local n = #steps
  -- the route's travel in the cost model's seconds
  local function travel(list)
    local total, prev = 0, start
    for _, st in ipairs(list) do
      total = total + RouteImprove.legSeconds(db, prev, st, opts)
      prev = st
    end
    return total
  end
  local before = travel(steps)
  local stats = {
    passes = 0, moves = 0, orOptMoves = 0, dropped = 0, kicks = 0, evaluated = 0, slices = 0,
  }
  local fixed = math.floor(tonumber(opts.fixed) or 1)
  local job = { stats = stats, done = false, free = fixed <= 0 }
  local function finish(result)
    local merged = merge(db, result)
    -- opts.post (Route's quick quests, 1.3.1): the last word on the order, after the search
    if opts.post then merged = opts.post(merged) end
    job.result, job.done = merged, true
  end
  if n == 0 then
    finish({})
    job.run = function() return true end
    return job
  end
  local m = actionModel(db, steps, opts.deps, opts.xpOf)
  local budget = newBudget(opts, sliced)
  -- the start is a hub of the search only while step 1 may move
  local HD, startHub = hubDistance(db, m.hubs, opts, job.free and start or nil)
  local ctx = {
    db = db, steps = steps, m = m, budget = budget, stats = stats,
    -- step 1 held at first, freed at the end with job.free (search)
    fixed = math.max(1, fixed), free = job.free, startHub = startHub,
    minGain = T.ROUTE_IMPROVE_MIN_GAIN_YD / ((opts.speed) or T.JOURNEY.WALK_YDS),
    HD = HD, rnd = generator(T.ROUTE_IMPROVE_SEED),
    -- the search states (take, free) and the rebatch's scratch lists (hubAt[0]: the start)
    pool = {}, hubAt = { [0] = startHub }, nextOf = {}, lastAt = {}, lastSeen = {}, hubStamp = 0, skip = {},
    skipStamp = 0,
  }
  -- the input in its order, checked: an order that breaks the quest rules comes back as it is
  local first = take(ctx)
  loadInput(ctx, first)
  for _, q in ipairs(m.quests) do
    if not questOk(first, q) then
      stats.invalidInput = true
      local copy = {}
      for i = 1, n do copy[i] = steps[i] end
      finish(copy)
      job.run = function() return true end
      return job
    end
  end
  ctx.first = first
  local function body()
    nextCheck(budget)
    local result = stepsOf(ctx, search(ctx))
    endSlice(budget, budget.clock and budget.clock())
    stats.evaluated, stats.slices = budget.evaluated, budget.slices
    stats.tried = budget.evaluated - budget.heavy
    stats.largestSlice, stats.longestSliceMs, stats.usedMs = budget.largest, budget.longestMs, budget.used
    stats.states = #ctx.pool
    local resultLen = travel(result)
    -- safety net: never return a longer route (one that starts beside the start, nearFirst, may be
    -- up to Tuning.ROUTE_FIRST_GAIN_S longer than the free order, itself never longer)
    local allowed = stats.nearFirst and T.ROUTE_FIRST_GAIN_S or 0
    if resultLen > before + allowed + 1e-6 then
      stats.reverted = true
      result = {}
      for i = 1, n do result[i] = steps[i] end
    end
    finish(result)
  end
  if not sliced then
    job.run = function()
      if not job.done then body() end
      return true
    end
    return job
  end
  local co = coroutine.create(body)
  job.run = function()
    if job.done then return true end
    startSlice(budget)
    local ok, err = coroutine.resume(co)
    if not ok then
      -- the search broke: the job is done with the input as it came (it is valid), and the error
      -- goes on to the caller (in game the scheduler reports it). A finish that breaks too
      -- leaves the input as it is.
      job.error = err
      local copy = {}
      for i = 1, n do copy[i] = steps[i] end
      if not pcall(finish, copy) then job.result, job.done = copy, true end
      error(err, 0)
    end
    return job.done
  end
  return job
end

-- The whole search at once (no slices). opts as RouteImprove.job's.
function RouteImprove.improve(db, steps, start, opts)
  local job = RouteImprove.job(db, steps, start, opts, false)
  job.run()
  return job.result, job.stats
end
