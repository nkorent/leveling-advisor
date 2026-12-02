local _, ns = ...

-- The Turn-in route's order (0.9.0 Task 2d): the fastest order of its stops, the Hearthstone's
-- choice included, in the planner's cost model (Engine/Journey.lua). Pure Lua; the clock is
-- injected.
--
-- JourneyOrder.job(q, opts, sliced) -> job
--   q: the planner's order problem: C and S (its costs: C[(k - 1) * S + j] from point k to stop j),
--     start (the player's point), bind (the bind spot's point; nil when the stone is not ready),
--     order[1..n] (today's order of the stops) and at (today's stone, before order[at]; nil: not
--     used).
--   opts: clock (milliseconds), sliceMs / sliceMoves (a sliced job's slice: RouteImprove.budget).
--   job.run() searches (a sliced job one slice of the search, in game one per frame through
--   Core/Scheduler.lua) and returns true once the search is done; then job.order[1..n] and job.at
--   are the fastest order found, and job.better says whether it is faster than today's by more
--   than EPS (else they are today's, so the plan stays the same where today's order is the
--   fastest). A sliced job makes exactly the moves of an unsliced one. A sliced search that throws
--   leaves today's order, and job.run throws the error once. job.stats: exact (the dynamic program
--   ran), stops (the stops ordered), evaluated, slices, largestSlice, longestSliceMs, usedMs.
--
-- The model. The stone is a node H of the order: the leg into it costs HEARTH_S +
-- HEARTH_MIN_GAIN_S from anywhere (it is used where the player stands), the legs out of it start at
-- the bind spot, and H last is the stone not used (it costs nothing there). With the gain counted as
-- a cost, the cheapest order follows the planner's rule: the stone only when it saves at least
-- HEARTH_MIN_GAIN_S over the best order without it (a tie uses it). The route ends at its last stop.
--   * Up to Tuning.JOURNEY.EXACT_MAX stops to order: the exact order, a Held-Karp dynamic program
--     over (the stops visited, the last one, the stone used).
--   * Above: from today's order, Or-opt (runs of 1-3 stops moved forward or backward, also
--     reversed; moving H is relocating the stone, H moved last is not using it), 2-opt (a reversed
--     run priced backwards: the costs are one-way), to a local optimum, only the nodes around a
--     change looked at again (a work queue); then kicks (a few random run moves from
--     RouteImprove's seeded generator) searched again, the best order kept, until
--     JOURNEY.SEARCH_KICKS kicks in a row find nothing faster or JOURNEY.SEARCH_MOVES moves are
--     evaluated.
-- The work is counted in RouteImprove's budget (the zone route's optimizer's slicing): the dynamic
-- program charges each set of stops as many moves as it has stops to order, and never stops early.
local JourneyOrder = {}
ns.JourneyOrder = JourneyOrder

local INF = math.huge
local EPS = ns.Tuning.JOURNEY.EPS_S -- seconds an order must win by (the planner's 2-opt and stone choice too)
local floor = math.floor

---------------------------------------------------------------------------
-- The problem. Nodes: 0 the start (the player), 1..m the stops (order[1..m]), H = m + 1 the stone
-- (nil when it is not ready). M[a * W + b + 1] is the cost from node a to node b (W = m + 2), MT
-- its transpose. An order is seq[1..L]: the m stops and, with the stone, H (last when not used).
---------------------------------------------------------------------------

local function problem(q)
  local J = ns.Tuning.JOURNEY
  local m, order, at = q.n, q.order, q.at
  local s = { m = m, W = m + 2, K = J.HEARTH_S + J.HEARTH_MIN_GAIN_S, seq = {}, best = {}, buf = {} }
  if q.bind ~= nil then s.H = m + 1 end
  local pt = { [0] = q.start }
  for i = 1, m do pt[i] = order[i] end
  local C, S, W, H, K = q.C, q.S, s.W, s.H, s.K
  local M, MT = {}, {}
  for a = 0, m + 1 do
    for b = 0, m + 1 do
      local v = INF
      if b == H then
        v = K
      elseif b ~= 0 and b <= m and a ~= b then
        local from = a == H and q.bind or pt[a]
        if from then v = C[(from - 1) * S + pt[b]] end
      end
      M[a * W + b + 1] = v
    end
  end
  for b = 0, m + 1 do
    for a = 0, m + 1 do MT[b * W + a + 1] = M[a * W + b + 1] end
  end
  s.M, s.MT, s.pt = M, MT, pt
  -- today's order: the stone before its stop, or last
  local seq, L = s.seq, 0
  for i = 1, m do
    if H and at == i then L = L + 1; seq[L] = H end
    L = L + 1
    seq[L] = i
  end
  if H and at == nil then L = L + 1; seq[L] = H end
  s.L = L
  return s
end

-- The cost of order seq (the stone's gain counted as a cost).
local function seqCost(s, seq)
  local M, W, total, prev = s.M, s.W, 0, 0
  for t = 1, s.L do
    local u = seq[t]
    total = total + M[prev * W + u + 1]
    prev = u
  end
  if prev == s.H then total = total - s.K end
  return total
end

-- The planner's order of seq: out[1..n] -> the stone's place (before out[at]; nil: not used).
local function toOrder(s, seq, out)
  local at, k = nil, 0
  for t = 1, s.L do
    local u = seq[t]
    if u == s.H then
      if t < s.L then at = k + 1 end
    else
      k = k + 1
      out[k] = s.pt[u]
    end
  end
  return at
end

---------------------------------------------------------------------------
-- The exact order: d0[(mask - 1) * m + j] (d1) is the cheapest way from the start through the
-- stops of mask (a bit per stop), ending at stop j, without the stone (with it); low[mask + 1] the
-- cheapest of d0 over j (the empty set: 0, the start). Each value is the minimum over the stop
-- before j taken in ascending order, the stone first (a tie keeps the earlier), and the order is
-- read back by working each choice out again the same way: no table of choices.
---------------------------------------------------------------------------

local function exact(s, budget, tick)
  local m, W, M, MT, H, K = s.m, s.W, s.M, s.MT, s.H, s.K
  local full = 2 ^ m - 1
  local d0, d1, low, pow = {}, H and {} or nil, { 0 }, {}
  for j = 1, m do pow[j] = 2 ^ (j - 1) end
  local hb = H and H * W + 1
  for mask = 1, full do
    tick(budget, m)
    local base, least = (mask - 1) * m, INF
    for j = 1, m do
      local p = pow[j]
      if mask % (p + p) >= p then
        local prev, jb = mask - p, j * W + 1
        local v0, v1 = INF, INF
        if prev == 0 then
          v0 = MT[jb]
          if H then v1 = K + M[hb + j] end
        elseif H then
          local pb = (prev - 1) * m
          v1 = low[prev + 1] + K + M[hb + j]
          for k = 1, m do
            local c = MT[jb + k]
            local x = d0[pb + k] + c
            if x < v0 then v0 = x end
            x = d1[pb + k] + c
            if x < v1 then v1 = x end
          end
        else
          local pb = (prev - 1) * m
          for k = 1, m do
            local x = d0[pb + k] + MT[jb + k]
            if x < v0 then v0 = x end
          end
        end
        d0[base + j] = v0
        if H then d1[base + j] = v1 end
        if v0 < least then least = v0 end
      else
        d0[base + j] = INF
        if H then d1[base + j] = INF end
      end
    end
    low[mask + 1] = least
  end
  -- the best end, without the stone and with it
  local fb = (full - 1) * m
  local w, j, stone = INF, nil, false
  for k = 1, m do
    if d0[fb + k] < w then w, j = d0[fb + k], k end
  end
  if H then
    local w1, j1 = INF, nil
    for k = 1, m do
      if d1[fb + k] < w1 then w1, j1 = d1[fb + k], k end
    end
    if w1 <= w then w, j, stone = w1, j1, true end
  end
  -- read back from the end: rev[1..c] is the order backwards
  local rev, c, mask = s.buf, 0, full
  local used = stone
  while j do
    c = c + 1
    rev[c] = j
    local prev, jb = mask - pow[j], j * W + 1
    local before, hearth = nil, false
    if prev == 0 then
      hearth = stone
    else
      local pb = (prev - 1) * m
      if stone then
        local best = low[prev + 1] + K + M[hb + j]
        hearth = true
        for k = 1, m do
          local x = d1[pb + k] + MT[jb + k]
          if x < best then best, before, hearth = x, k, false end
        end
        if hearth then
          -- the stone just before j: before it, the cheapest way through prev without it
          local least = INF
          for k = 1, m do
            if d0[pb + k] < least then least, before = d0[pb + k], k end
          end
        end
      else
        local best = INF
        for k = 1, m do
          local x = d0[pb + k] + MT[jb + k]
          if x < best then best, before = x, k end
        end
      end
    end
    if hearth then
      c = c + 1
      rev[c] = H
      stone = false
    end
    mask, j = prev, before
  end
  local seq = s.best
  for t = 1, c do seq[t] = rev[c + 1 - t] end
  if H and not used then c = c + 1; seq[c] = H end
  return seq, w
end

---------------------------------------------------------------------------
-- The search above EXACT_MAX: moves on an order seq[1..L], each evaluated in O(1) (a run's own
-- legs: at most 3), the cheapest place of each run taken when it saves more than EPS. Only the
-- nodes around a change are looked at again (a work queue, "don't-look bits", as the zone route's
-- search does): a node leaves the queue when no move from it saves anything, and a move puts the
-- nodes at its old and new edges back in. posOf[node] is the node's place in seq.
---------------------------------------------------------------------------

-- Puts node u (not the start) in the work queue.
local function push(s, u)
  if u and u ~= 0 and not s.inQ[u] then
    s.inQ[u] = true
    s.qTail = s.qTail + 1
    s.queue[s.qTail] = u
  end
end

-- Rewrites seq with the run seq[i..i+len-1] (reversed when rev) put between seq[q] and seq[q+1]
-- (q outside i-1..i+len-1; 0: first, L: last); the nodes at its old and new edges go in the queue.
local function moveRun(s, seq, i, len, q, rev)
  local buf, L, k, c = s.buf, s.L, i + len - 1, 0
  push(s, seq[i - 1]); push(s, seq[k + 1]); push(s, seq[q]); push(s, seq[q + 1])
  push(s, seq[i]); push(s, seq[k])
  for t = 1, q do
    if t < i or t > k then c = c + 1; buf[c] = seq[t] end
  end
  if rev then
    for t = k, i, -1 do c = c + 1; buf[c] = seq[t] end
  else
    for t = i, k do c = c + 1; buf[c] = seq[t] end
  end
  for t = q + 1, L do
    if t < i or t > k then c = c + 1; buf[c] = seq[t] end
  end
  local posOf = s.posOf
  for t = 1, L do
    local u = buf[t]
    seq[t] = u
    posOf[u] = t
  end
end

-- Or-opt: the run seq[i..i+len-1] at the place (and the way round) that saves the most, when that
-- is more than EPS. Each place looked at is one evaluated move. -> whether it moved
local function orOpt(s, seq, i, len, budget, tick)
  local L, M, W, K, H = s.L, s.M, s.W, s.K, s.H
  local k = i + len - 1
  local a, b = i > 1 and seq[i - 1] or 0, k < L and seq[k + 1] or nil
  local first, last = seq[i], seq[k]
  local inF, inB = 0, 0
  for t = i + 1, k do
    inF = inF + M[seq[t - 1] * W + seq[t] + 1]
    inB = inB + M[seq[t] * W + seq[t - 1] + 1]
  end
  -- what taking the run out saves, its own legs included; the stone last before the move
  local cut = M[a * W + first + 1] + inF
  if b then cut = cut + M[last * W + b + 1] - M[a * W + b + 1] end
  local was = seq[L] == H and K or 0
  local bestD, bestQ, bestRev = -EPS, nil, false
  for q = 0, L do
    if q < i - 1 or q > k then
      if tick(budget) then return false end
      local p, r = q > 0 and seq[q] or 0, q < L and seq[q + 1] or nil
      local pb = p * W + 1
      local fwd = M[pb + first] + inF
      local bwd = M[pb + last] + inB
      if r then
        local pr = M[pb + r]
        fwd = fwd + M[last * W + r + 1] - pr
        bwd = bwd + M[first * W + r + 1] - pr
      end
      -- the last node after the move: the run's end when it goes last, else the old last or, the
      -- run taken from the end, the node before it
      local tail = q < L and (k == L and seq[i - 1] or seq[L]) or nil
      local d = fwd - cut + was - ((tail or last) == H and K or 0)
      if d < bestD then bestD, bestQ, bestRev = d, q, false end
      if len > 1 then
        d = bwd - cut + was - ((tail or first) == H and K or 0)
        if d < bestD then bestD, bestQ, bestRev = d, q, true end
      end
    end
  end
  if not bestQ then return false end
  moveRun(s, seq, i, len, bestQ, bestRev)
  return true
end

-- fwd[t] / bwd[t]: the legs of seq[1..t] walked forwards / backwards.
local function prefix(s, seq)
  local M, W, fwd, bwd = s.M, s.W, s.fwd, s.bwd
  fwd[1], bwd[1] = 0, 0
  for t = 2, s.L do
    local u, v = seq[t - 1], seq[t]
    fwd[t] = fwd[t - 1] + M[u * W + v + 1]
    bwd[t] = bwd[t - 1] + M[v * W + u + 1]
  end
end

-- Whether reversing seq[i..j] saves more than EPS (the prefix sums fresh). One evaluated move.
local function reverses(s, seq, i, j)
  local L, M, W, K, H, fwd, bwd = s.L, s.M, s.W, s.K, s.H, s.fwd, s.bwd
  local a = i > 1 and seq[i - 1] or 0
  local si, sj = seq[i], seq[j]
  local old = M[a * W + si + 1] + fwd[j] - fwd[i]
  local new = M[a * W + sj + 1] + bwd[j] - bwd[i]
  if j < L then
    local b = seq[j + 1]
    old = old + M[sj * W + b + 1]
    new = new + M[si * W + b + 1]
  else
    -- the end moves: si is last now, not sj
    new = new - (si == H and K or 0)
    old = old - (sj == H and K or 0)
  end
  return new < old - EPS
end

-- Reverses seq[i..j]; the nodes at its edges go in the queue.
local function reverse(s, seq, i, j)
  push(s, seq[i - 1]); push(s, seq[i]); push(s, seq[j]); push(s, seq[j + 1])
  local posOf = s.posOf
  while i < j do
    seq[i], seq[j] = seq[j], seq[i]
    posOf[seq[i]], posOf[seq[j]] = i, j
    i, j = i + 1, j - 1
  end
end

-- 2-opt at place p: the first reversal with p at one end that saves more than EPS. -> whether it
-- moved
local function twoOptAt(s, seq, p, budget, tick)
  prefix(s, seq)
  for j = p + 1, s.L do
    if tick(budget) then return false end
    if reverses(s, seq, p, j) then reverse(s, seq, p, j); return true end
  end
  for i = p - 1, 1, -1 do
    if tick(budget) then return false end
    if reverses(s, seq, i, p) then reverse(s, seq, i, p); return true end
  end
  return false
end

-- The moves from node u: Or-opt for the runs of 1-3 that start or end at its place, then 2-opt.
-- -> whether one was made
local function improveAt(s, seq, u, budget, tick)
  local p, L = s.posOf[u], s.L
  for len = 1, 3 do
    if p + len - 1 <= L and orOpt(s, seq, p, len, budget, tick) then return true end
    if budget.expired then return false end
  end
  for len = 2, 3 do
    if p - len + 1 >= 1 and orOpt(s, seq, p - len + 1, len, budget, tick) then return true end
    if budget.expired then return false end
  end
  return twoOptAt(s, seq, p, budget, tick)
end

-- The queued nodes' moves until none saves anything (a local optimum) or the budget is spent.
local function settle(s, seq, budget, tick)
  local queue, inQ = s.queue, s.inQ
  while s.qHead <= s.qTail and not budget.expired do
    local u = queue[s.qHead]
    queue[s.qHead] = nil
    s.qHead = s.qHead + 1
    inQ[u] = false
    if improveAt(s, seq, u, budget, tick) then push(s, u) end
  end
  for t = s.qHead, s.qTail do
    inQ[queue[t]] = false
    queue[t] = nil
  end
  s.qHead, s.qTail = 1, 0
end

-- The kick: up to KICK_MOVES runs of 1-3 nodes, each moved to a random place.
local function kick(s, seq, rnd)
  local L = s.L
  for _ = 1, ns.Tuning.ROUTE_IMPROVE_KICK_MOVES do
    local len = 1 + floor(rnd() * 3)
    local room = L - len
    if room > 0 then
      local i = 1 + floor(rnd() * (L - len + 1))
      local r = floor(rnd() * room)
      moveRun(s, seq, i, len, r < i - 1 and r or r + len + 1, false)
    end
  end
end

local function copyTo(s, from, to)
  for t = 1, s.L do to[t] = from[t] end
  if to == s.seq then
    for t = 1, s.L do s.posOf[to[t]] = t end
  end
end

-- From today's order (s.seq: every node queued) to a local optimum, then kicked and searched again
-- from the best order found. -> the best order, its cost
local function search(s, budget, tick)
  local J = ns.Tuning.JOURNEY
  s.fwd, s.bwd, s.posOf, s.queue, s.inQ, s.qHead, s.qTail = {}, {}, {}, {}, {}, 1, 0
  local cur, best = s.seq, s.best
  for t = 1, s.L do
    s.posOf[cur[t]] = t
    push(s, cur[t])
  end
  settle(s, cur, budget, tick)
  copyTo(s, cur, best)
  local bestCost = seqCost(s, best)
  local rnd = ns.RouteImprove.generator(ns.Tuning.ROUTE_IMPROVE_SEED)
  local idle = 0
  while not budget.expired and idle < J.SEARCH_KICKS do
    copyTo(s, best, cur)
    kick(s, cur, rnd)
    settle(s, cur, budget, tick)
    local cost = seqCost(s, cur)
    if cost < bestCost - EPS then
      copyTo(s, cur, best)
      bestCost, idle = cost, 0
    else
      idle = idle + 1
    end
  end
  return best, bestCost
end

---------------------------------------------------------------------------
-- The job.
---------------------------------------------------------------------------

function JourneyOrder.job(q, opts, sliced)
  opts = opts or {}
  local J, RI = ns.Tuning.JOURNEY, ns.RouteImprove
  local tick = RI.tick
  local s = problem(q)
  local exactly = s.m <= J.EXACT_MAX
  local budget = RI.budget(opts, sliced, exactly and INF or J.SEARCH_MOVES, INF)
  local stats = { exact = exactly, stops = s.m }
  local job = { order = q.order, at = q.at, better = false, stats = stats, done = false }
  local function body()
    if s.m > 0 then
      local today = seqCost(s, s.seq)
      local seq, cost
      if exactly then seq, cost = exact(s, budget, tick) else seq, cost = search(s, budget, tick) end
      if cost < today - EPS then
        local out = {}
        job.at = toOrder(s, seq, out)
        job.order, job.better = out, true
      end
    end
    RI.endSlice(budget, budget.clock and budget.clock())
    stats.evaluated, stats.slices, stats.largestSlice = budget.evaluated, budget.slices, budget.largest
    stats.longestSliceMs, stats.usedMs = budget.longestMs, budget.used
    job.done = true
  end
  if not sliced then
    job.run = function()
      if not job.done then
        RI.startSlice(budget)
        body()
      end
      return true
    end
    return job
  end
  local co = coroutine.create(body)
  job.run = function()
    if job.done then return true end
    RI.startSlice(budget)
    local ok, err = coroutine.resume(co)
    if not ok then
      -- the search broke: today's order stays, and the error goes on to the caller once (in game
      -- the scheduler reports it)
      job.error, job.done = err, true
      error(err, 0)
    end
    return job.done
  end
  return job
end
