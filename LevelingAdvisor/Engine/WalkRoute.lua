local _, ns = ...

-- The way over the walk graph (0.10.0): from the player to the guide's waypoint, the cheapest
-- walk over Engine/WalkGraph.lua's graph (Contract G), as a sliced A*. Pure Lua: no WoW globals,
-- the clock is injected. Distances in world yards (UnitPosition's frame); numbers in Tuning.WAY.
-- The cost: an edge's yards x its factor (1.0 on a road, 1.6 off it) x the area factor of the
-- node it leaves (avoidance: HOSTILE_FACTOR, DANGER_FACTOR); the legs from the player to the
-- nodes it joins, and from the target's nodes to it, are straight, at their yards. A* from the
-- player's nodes to the target's, the straight distance as the heuristic.
-- Avoidance never blocks a way: an area an end's joined nodes are in costs nothing (the player is
-- there, or going there, anyway: the other faction's town such a node is in, and every area no
-- higher than the highest such node's), and a search that runs out of budget while avoiding is
-- made once more without avoidance, with the same budget (stats.retried).
-- Smoothing reads g:node(id)'s sixth value, open (Contract G): the node's block and its 8
-- neighbouring blocks are walkable on the node's layer, joined both ways, with no drop and no
-- water. The square of OPEN_YD round an open node lies inside those blocks (the narrowest block is
-- 3 cells of 7.96 yd), so a straight cut that starts and ends on open nodes of one layer, skips
-- only such nodes and stays inside their squares walks that layer's open ground only; smoothing
-- makes no other cut. It calls no graph method while an edges iterator runs (a tile decoded then
-- could reuse the arrays the iterator reads).
--
-- WalkRoute.job(g, mapID, fromX, fromY, toX, toY, opts, sliced) -> job
--   g: the walk graph, or nil (no data: no way). mapID: the continent (0, 1 or 2991).
--   opts: out        the result, reused: { n = 0, x = {}, y = {} } (made when nil: job.out)
--         faction    the player's, 1 Alliance or 2 Horde: the other's towns cost HOSTILE_FACTOR
--         level      the player's: areas DANGER_LEVELS or more above cost DANGER_FACTOR
--         fromLayer, toLayer   the layer each end joins (0 ground, the default; 1 floor or cave;
--                              false: no layer known, the nearest nodes of each layer)
--         clock      milliseconds (in game debugprofilestop): a slice ends after SLICE_MS
--         sliceMs, sliceMoves  a slice's milliseconds / expanded nodes (specs)
--   sliced: true runs the search as a coroutine, one slice per job.run() (Scheduler:addJob).
--   job.run() -> done   one slice (all of it when not sliced); true once the job is done. A search
--                       that throws ends the job ("error") and job.run throws that error once.
--   job.cancel()        ends the job with no way; out stays as it was.
--   Done: job.found; out.n, out.x[1..n], out.y[1..n] (the player, the edges' bend points and the
--   nodes, the target; smoothed) and out.first = 1; job.endLayer, the layer of the node the way
--   ends on. With no way, job.reason: "nodata", "far"
--   (past MAX_WAY_YD), "nosnap" (no node in reach of an end), "budget" (it would reach more than
--   NODE_BUDGET nodes), "noway", "cap" (past CAP_FACTOR x D + CAP_YD) or "error", and out.n = 0;
--   or "cancelled" / "superseded" (another job took the search's arrays), out as it was.
--   job.stats: expanded (both searches' when retried), touched (nodes reached), retried, slices,
--   largestSlice, longestSliceMs, usedMs, length (the walk before smoothing, yd), cost, points.
--   One search runs at a time: the jobs share the search's arrays (reused, never rebuilt). A job
--   claims them at its first run, so a background search is made and run only while the way's own
--   is not wanted (Way.searching) and no job holds them (busy).
--
-- WalkRoute.chainJob(g, mapID, xs, ys, n, opts, sliced) -> job (1.3.0, Contract C)
--   A walk through the points 1..n (world yards xs[i], ys[i]: the player, the passes' points
--   between zones, the target): one WalkRoute.job per pair i, i + 1 in order, each kept to its own
--   ends' box, so a road that bends far from the straight line is still found. opts as job's;
--   fromLayer joins point 1, toLayer point n; a pass point ends a piece on the nearest nodes of
--   each layer and starts the next on the layer that piece ended on (job.endLayer: a bridge's, not
--   the ground's under it). The job is WalkRoute.job's (run, cancel, done, found, reason, stats,
--   out, error), plus partial:
--     * every piece found: found; out the pieces joined, each shared point once; out.first = 1;
--     * a later piece with no way: found and partial; out ends where the last piece found ends,
--       reason is the failed piece's;
--     * the first piece with no way: no way (out.n = 0), as WalkRoute.job;
--     * cancelled, or superseded (another job took the arrays during a piece, or held them when a
--       later piece was to start: a later piece never takes them): no way, out as it was;
--     * an error: no way (out.n = 0), thrown once.
--   The pieces are joined in the job's own arrays and copied into out when it ends, so a way drawn
--   from out stays whole meanwhile. Sliced, a run is one slice of one piece; each piece starts on a
--   run of its own. stats: the pieces' expanded, touched, slices and usedMs added up (largestSlice,
--   longestSliceMs the largest; retried any), length and cost of the pieces found, pieces (found)
--   and points (out.n).
-- WalkRoute.busy() -> bool: a job holds the search's arrays (a search under way).
--
-- WalkRoute.smooth(out, open, r) -> n
--   Drops out's middle points in place: a straight cut from a kept point to a later one replaces
--   the points between when both ends and every point between are open nodes of one layer and
--   the cut stays within r yd (on each axis) of them. open[i] is the layer of an open node at
--   point i, else false (kept in step with the points). The first and last points stay. out.n
--   is set; n returned.
-- WalkRoute.advance(out, px, py, first) -> first, offYd
--   Progress (first: out.first, where the way is drawn from): the start moves to the player's
--   place on the nearest of the AHEAD segments from `first` (an earlier one within SLACK_YD of
--   the nearest wins: a switchback's lower leg), never back: out.x[first], out.y[first] become
--   that place. offYd is the player's distance from those segments (the off-the-way check).
--   Within DONE_YD of the target the way has ended: first = out.n + 1.
-- WalkRoute.release() -> released
--   Drops the search's arrays (the next search makes them again); false while a job holds them.
--   A search that reached more than KEEP_SLOTS nodes drops them when it ends.
local WalkRoute = {}
ns.WalkRoute = WalkRoute

local sqrt, floor, abs, huge = math.sqrt, math.floor, math.abs, math.huge

-- Two points this close are one (a player on a node, a target on one).
local SAME_YD = 0.5
-- A cut skips at most this many points.
local SPAN = 16
-- Progress: an earlier segment this close to the nearest still wins.
local SLACK_YD = 5
-- The search's arrays hold at most Tuning.WAY.NODE_BUDGET nodes (15,000: arrays and hash of
-- 16,384 slots, about 2.2 MB in WoW's Lua 5.1 at some 136 bytes a node, 6 arrays of 16-byte slots
-- and a 40-byte hash node). They are kept for the next search only after a search that reached
-- at most KEEP_SLOTS nodes, so between searches they hold at most about 280 KB (2,048 slots); a
-- bigger search drops them when it ends (release). The owner's memory comes first: a typical
-- 3,000-yd search (2-6 K nodes) makes them again.
local KEEP_SLOTS = 2048
local EPS = 1e-9

local function dist(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  return sqrt(dx * dx + dy * dy)
end

-- The search's arrays ---------------------------------------------------------------------------
-- A node the search has reached has a slot k (1..touched): ids[k] its node id, gs[k] the cost so
-- far, fs[k] gs[k] plus the straight distance to the target (the heuristic: 1.0 is the cheapest
-- factor, so it never overestimates), par[k] the slot it came from (0: joined from the player),
-- hp[k] its place in the heap (0 once expanded). slot[id] = k. Reused by every job, so only the
-- job that owns them (owner) may use them.
local slot, ids, gs, fs, par, hp, heap = {}, {}, {}, {}, {}, {}, {}
local touched, heapN, owner = 0, 0, nil
-- nodesNear's ids, an end's chosen nodes, the target's nodes, one node's edges, the way's slots,
-- the way's points' open layers, smoothing's and progress's scratch
local near, pick, goals, eTo, eCost, path, openAt = {}, {}, {}, {}, {}, {}, {}
local t0s, t1s, segD = {}, {}, {}
local nGoals = 0

-- Slot a leaves the heap before slot b: the lower f, then the higher g (nearer the target).
local function before(a, b)
  local fa, fb = fs[a], fs[b]
  return fa < fb or (fa == fb and gs[a] > gs[b])
end

local function up(i)
  local k = heap[i]
  while i > 1 do
    local p = floor(i / 2)
    local pk = heap[p]
    if not before(k, pk) then break end
    heap[i] = pk; hp[pk] = i
    i = p
  end
  heap[i] = k; hp[k] = i
end

local function down(i)
  local k, n = heap[i], heapN
  while true do
    local c = i * 2
    if c > n then break end
    if c < n and before(heap[c + 1], heap[c]) then c = c + 1 end
    local ck = heap[c]
    if not before(ck, k) then break end
    heap[i] = ck; hp[ck] = i
    i = c
  end
  heap[i] = k; hp[k] = i
end

local function push(k)
  heapN = heapN + 1
  heap[heapN] = k
  up(heapN)
end

local function pop()
  local k = heap[1]
  heap[1] = heap[heapN]
  heapN = heapN - 1
  if heapN > 0 then down(1) end
  hp[k] = 0
  return k
end

-- A new slot for node id at (x, y), reached at cost g from slot p.
local function reach(id, x, y, g, p, toX, toY)
  touched = touched + 1
  local k = touched
  slot[id], ids[k], gs[k], fs[k], par[k] = k, id, g, g + dist(x, y, toX, toY), p
  push(k)
end

-- The search's arrays emptied: the last search's slots forgotten.
local function reset()
  for k = 1, touched do slot[ids[k]] = nil end
  touched, heapN = 0, 0
end

-- The nodes an end at (x, y) joins into pick[1..n]: up to SNAP_NODES within SNAP_YD, nearest
-- first, of the wanted layer, or of any layer when none of it is in reach; with no layer known
-- (false), up to SNAP_NODES of each layer (a terrace's nodes may lead out where the ground's below
-- do not).
local function snap(g, mapID, x, y, layer, W)
  local c = g:nodesNear(mapID, x, y, W.SNAP_YD, near) or 0
  local n, ground, floor = 0, 0, 0
  if layer == false then
    for i = 1, c do
      local _, _, l = g:node(near[i])
      if l == 0 and ground < W.SNAP_NODES then
        ground, n = ground + 1, n + 1
        pick[n] = near[i]
      elseif l ~= 0 and floor < W.SNAP_NODES then
        floor, n = floor + 1, n + 1
        pick[n] = near[i]
      end
    end
    return n
  end
  for pass = 1, 2 do
    for i = 1, c do
      if n >= W.SNAP_NODES then break end
      local _, _, l = g:node(near[i])
      if pass == 2 or l == layer then n = n + 1; pick[n] = near[i] end
    end
    if n > 0 then break end
  end
  return n
end

-- An end's layer option: nil is the ground (0).
local function layerOf(v)
  if v == nil then return 0 end
  return v
end

-- The way out of the search, into out: the player, then each node of the way after the bend
-- points of the edge into it, then the target. Points within SAME_YD of the one before merge
-- (the later's place, an open layer kept). openAt[i]: the open layer at point i, else false.
-- Returns the point count.
local function put(X, Y, n, x, y, open)
  if n > 0 and abs(x - X[n]) < SAME_YD and abs(y - Y[n]) < SAME_YD then
    X[n], Y[n] = x, y
    if open then openAt[n] = open end
    return n
  end
  n = n + 1
  X[n], Y[n], openAt[n] = x, y, open
  return n
end

-- The road's factor (Tuning.WAY.ROAD_FACTORS[0]): an edge at or under it is road.
local ROAD = (ns.Tuning.WAY.ROAD_FACTORS or { [0] = 1.0 })[0]

local function build(g, goal, out, fromX, fromY, toX, toY)
  local m, k, road = 0, goal, false
  while k ~= 0 do m = m + 1; path[m] = k; k = par[k] end
  local X, Y = out.x, out.y
  local n = put(X, Y, 0, fromX, fromY, false)
  for i = m, 1, -1 do
    local id = ids[path[i]]
    if i < m then
      -- the edge it was reached by: the cheapest from the node before (the edges from one node
      -- share its cost factor, so yards x factor compares them)
      local best, bf, bc = huge, nil, 0
      for v, yd, f, f1, c1 in g:edges(ids[path[i + 1]]) do
        if v == id and yd * f < best then best, bf, bc, road = yd * f, f1, c1 or 0, f <= ROAD end
      end
      for b = 0, bc - 1 do
        local bx, by = g:bend(bf + b)
        n = put(X, Y, n, bx, by, false)
      end
    end
    -- a node reached along a road, or that a road leaves, is kept by the smoothing (1.4.0): a cut
    -- across the field would leave the road at its bends
    local x, y, layer, _, _, open = g:node(id)
    local roadOut = false
    if i > 1 then
      local nextId = ids[path[i - 1]]
      for v, _, f in g:edges(id) do
        if v == nextId and f <= ROAD then roadOut = true end
      end
    end
    n = put(X, Y, n, x, y, open and not road and not roadOut and layer or false)
    road = false
  end
  return put(X, Y, n, toX, toY, false)
end

-- The job --------------------------------------------------------------------------------------
function WalkRoute.job(g, mapID, fromX, fromY, toX, toY, opts, sliced)
  opts = opts or {}
  local W, RI = ns.Tuning.WAY, ns.RouteImprove
  local out = opts.out or { n = 0, x = {}, y = {} }
  local stats = { expanded = 0, touched = 0, slices = 0 }
  local job = { out = out, stats = stats, done = false, found = false }
  -- the expansions of both searches (a retry) count together: a node is expanded more than once
  -- only when the data's yards fall short of the straight line
  local budget = RI.budget(opts, sliced, 2 * W.NODE_BUDGET, huge)
  budget.sliceMs = opts.sliceMs or W.SLICE_MS

  -- keep: out stays as it was (cancelled, superseded)
  local function finish(found, reason, keep)
    if not found and not keep then out.n = 0 end
    job.found, job.reason, job.done = found, reason, true
    if owner == job then owner = nil end
    if touched > KEEP_SLOTS then WalkRoute.release() end
  end

  local function search()
    if not g then return finish(false, "nodata") end
    local D = dist(fromX, fromY, toX, toY)
    if D > W.MAX_WAY_YD then return finish(false, "far") end
    owner, job.claimed = job, true
    reset()
    nGoals = snap(g, mapID, toX, toY, layerOf(opts.toLayer), W)
    for i = 1, nGoals do goals[i] = pick[i] end
    local nStarts = nGoals > 0 and snap(g, mapID, fromX, fromY, layerOf(opts.fromLayer), W) or 0
    if nStarts == 0 then return finish(false, "nosnap") end

    -- avoidance, but not of an area an end's joined nodes are in
    local mine = (opts.faction == 1 or opts.faction == 2) and opts.faction or nil
    local hostile = mine ~= nil
    local playerLevel = tonumber(opts.level)
    local dangerAt = playerLevel and playerLevel + W.DANGER_LEVELS or huge
    for i = 1, nStarts + nGoals do
      local _, _, _, town, areaLevel = g:node(i <= nStarts and pick[i] or goals[i - nStarts])
      if hostile and town and town ~= 0 and town ~= mine then hostile = false end
      if areaLevel and areaLevel >= dangerAt then dangerAt = areaLevel + 1 end
    end
    local HF, DF, cap, tick = W.HOSTILE_FACTOR, W.DANGER_FACTOR, W.NODE_BUDGET, RI.tick
    local scope = W.SCOPE_YD
    local minX, maxX = math.min(fromX, toX) - scope, math.max(fromX, toX) + scope
    local minY, maxY = math.min(fromY, toY) - scope, math.max(fromY, toY) + scope
    local avoided = false -- an area factor raised a cost

    -- One A* from the player's nodes (pick) to the target's (goals): the goal's slot, or nil and
    -- whether the budget ran out.
    local function astar(avoid)
      reset()
      for i = 1, nStarts do
        local id = pick[i]
        local x, y = g:node(id)
        reach(id, x, y, dist(fromX, fromY, x, y), 0, toX, toY)
      end
      while heapN > 0 do
        if tick(budget) then return nil, true end
        local u = pop()
        local uid = ids[u]
        for i = 1, nGoals do
          if goals[i] == uid then return u end
        end
        -- walking on from u costs its area's factor
        local pen = 1
        if avoid then
          local _, _, _, town, areaLevel = g:node(uid)
          if areaLevel and areaLevel > 0 and areaLevel >= dangerAt then pen = DF end
          if hostile and town and town ~= 0 and town ~= mine and HF > pen then pen = HF end
          if pen > 1 then avoided = true end
        end
        -- the edges first, then the nodes: no graph call while its iterator runs
        local ne = 0
        for v, yd, f in g:edges(uid) do
          ne = ne + 1
          eTo[ne], eCost[ne] = v, yd * f
        end
        local gu = gs[u]
        for j = 1, ne do
          local v, c = eTo[j], gu + eCost[j] * pen
          local k = slot[v]
          if k then
            if c < gs[k] - EPS then
              -- cheaper: moved up, or back into the heap (a graph whose costs fall short of the
              -- straight line would break the heuristic's promise; the way stays right)
              fs[k], gs[k], par[k] = fs[k] - gs[k] + c, c, u
              if hp[k] > 0 then up(hp[k]) else push(k) end
            end
          else
            local x, y = g:node(v)
            if x and x >= minX and x <= maxX and y >= minY and y <= maxY then
              if touched >= cap then return nil, true end -- the arrays never pass the budget
              reach(v, x, y, c, u, toX, toY)
            end
          end
        end
      end
      return nil, false
    end

    local goal, spent = astar(true)
    if not goal and spent and avoided then
      stats.retried = true
      goal, spent = astar(false)
    end
    stats.touched = touched
    if not goal then
      stats.expanded = budget.evaluated
      return finish(false, spent and "budget" or "noway")
    end
    stats.expanded = budget.evaluated - 1 -- the goal's pop expands nothing

    local count = build(g, goal, out, fromX, fromY, toX, toY)
    job.endLayer = select(3, g:node(ids[goal]))
    local X, Y, L = out.x, out.y, 0
    for i = 2, count do L = L + dist(X[i - 1], Y[i - 1], X[i], Y[i]) end
    stats.length, stats.cost = L, fs[goal]
    if L > W.CAP_FACTOR * D + W.CAP_YD then return finish(false, "cap") end
    out.n = count
    stats.points = WalkRoute.smooth(out, openAt, W.OPEN_YD)
    out.first = 1
    finish(true)
  end

  local function body()
    search()
    RI.endSlice(budget, budget.clock and budget.clock())
    stats.slices, stats.largestSlice = budget.slices, budget.largest
    stats.longestSliceMs, stats.usedMs = budget.longestMs, budget.used
  end

  local function failed(err)
    job.error = err
    finish(false, "error")
    error(err, 0)
  end

  job.cancel = function()
    if not job.done then finish(false, "cancelled", true) end
  end

  if not sliced then
    job.run = function()
      if job.done then return true end
      RI.startSlice(budget)
      local ok, err = pcall(body)
      if not ok then failed(err) end
      return true
    end
    return job
  end
  local co = coroutine.create(body)
  job.run = function()
    if job.done then return true end
    if job.claimed and owner ~= job then
      finish(false, "superseded", true)
      return true
    end
    RI.startSlice(budget)
    local ok, err = coroutine.resume(co)
    if not ok then failed(err) end
    return job.done
  end
  return job
end

function WalkRoute.release()
  if owner then return false end
  slot, ids, gs, fs, par, hp, heap = {}, {}, {}, {}, {}, {}, {}
  touched, heapN = 0, 0
  return true
end

function WalkRoute.busy()
  return owner ~= nil
end

-- Chained searches (1.3.0) --------------------------------------------------------------------
-- The points out of one piece (from, to) after the n points of acc (from the 2nd: the shared point
-- once); acc's new count.
local function append(acc, n, from)
  local X, Y, PX, PY = acc.x, acc.y, from.x, from.y
  for i = n == 0 and 1 or 2, from.n do
    n = n + 1
    X[n], Y[n] = PX[i], PY[i]
  end
  return n
end

-- The stats of a piece added to the chain's.
local function addStats(s, p, found)
  s.expanded, s.touched = s.expanded + (p.expanded or 0), s.touched + (p.touched or 0)
  s.retried = s.retried or p.retried
  s.slices, s.usedMs = s.slices + (p.slices or 0), s.usedMs + (p.usedMs or 0)
  if (p.largestSlice or 0) > s.largestSlice then s.largestSlice = p.largestSlice end
  if (p.longestSliceMs or 0) > s.longestSliceMs then s.longestSliceMs = p.longestSliceMs end
  if found then
    s.pieces, s.length, s.cost = s.pieces + 1, s.length + (p.length or 0), s.cost + (p.cost or 0)
  end
end

function WalkRoute.chainJob(g, mapID, xs, ys, n, opts, sliced)
  opts = opts or {}
  local out = opts.out or { n = 0, x = {}, y = {} }
  local stats = { expanded = 0, touched = 0, slices = 0, largestSlice = 0, longestSliceMs = 0, usedMs = 0,
    length = 0, cost = 0, pieces = 0 }
  local job = { out = out, stats = stats, done = false, found = false, partial = false }
  -- the pieces found so far, joined (acc.n points), and the piece under way's out
  local acc, piece = { n = 0, x = {}, y = {} }, { n = 0, x = {}, y = {} }
  local po = {} -- a piece's opts: the chain's, with its own out and ends' layers
  for key, v in pairs(opts) do po[key] = v end
  po.out = piece
  local k, cur, endLayer = 0, nil, nil -- the piece under way (points k to k + 1) and its job

  -- keep: out stays as it was (cancelled, superseded); acc: out gets the pieces found
  local function finish(found, reason, keep)
    if found then
      local X, Y, AX, AY = out.x, out.y, acc.x, acc.y
      for i = 1, acc.n do X[i], Y[i] = AX[i], AY[i] end
      out.n, out.first = acc.n, 1
    elseif not keep then
      out.n = 0
    end
    stats.points = found and out.n or 0
    job.found, job.reason, job.done = found, reason, true
    return true
  end

  -- One run of the piece under way, the next piece made first; true once the chain is done.
  local function step()
    if not cur then
      if n < 2 then return finish(false, "noway") end
      k = k + 1
      -- a later piece never takes the search's arrays from another job (a background search
      -- never slows the way: the way's own claims them at its start)
      if k > 1 and owner ~= nil then return finish(false, "superseded", true) end
      -- the player's and the target's layers as opts say; a pass point joins the layer the piece
      -- before ended on (a bridge's, not the ground's under it), and ends a piece on the nearest
      -- of each layer
      po.fromLayer, po.toLayer = opts.fromLayer, opts.toLayer
      if k > 1 then po.fromLayer = endLayer end
      if k < n - 1 then po.toLayer = false end
      cur = WalkRoute.job(g, mapID, xs[k], ys[k], xs[k + 1], ys[k + 1], po, sliced)
    end
    local ok, done = pcall(cur.run)
    if not ok then
      job.error = done
      finish(false, "error")
      error(done, 0)
    end
    if not done then return false end
    local p = cur
    cur = nil
    addStats(stats, p.stats, p.found)
    if p.found then
      acc.n, endLayer = append(acc, acc.n, piece), p.endLayer
      if k == n - 1 then return finish(true) end
      return false
    end
    local r = p.reason
    if r == "cancelled" or r == "superseded" then return finish(false, r, true) end
    if k == 1 then return finish(false, r) end
    job.partial = true
    return finish(true, r)
  end

  job.cancel = function()
    if job.done then return end
    if cur then cur.cancel() end
    finish(false, "cancelled", true)
  end

  job.run = function()
    if job.done then return true end
    if sliced then return step() end
    repeat until step()
    return true
  end
  return job
end

-- Smoothing ------------------------------------------------------------------------------------
-- True when the straight cut from point a to point j stays inside the squares of half-size r
-- around the points a..j: each square's stretch of the cut (t0..t1 of 0..1, Liang-Barsky), and
-- their union covering 0..1.
local function covered(X, Y, a, j, r)
  local x1, y1 = X[a], Y[a]
  local dx, dy = X[j] - x1, Y[j] - y1
  local c = 0
  for i = a, j do
    local lo, hi = 0, 1
    if dx == 0 then
      if abs(x1 - X[i]) > r then lo = 2 end
    else
      local p, q = (X[i] - r - x1) / dx, (X[i] + r - x1) / dx
      if p > q then p, q = q, p end
      if p > lo then lo = p end
      if q < hi then hi = q end
    end
    if dy == 0 then
      if abs(y1 - Y[i]) > r then lo = 2 end
    else
      local p, q = (Y[i] - r - y1) / dy, (Y[i] + r - y1) / dy
      if p > q then p, q = q, p end
      if p > lo then lo = p end
      if q < hi then hi = q end
    end
    if lo <= hi then c = c + 1; t0s[c], t1s[c] = lo, hi end
  end
  local reached = 0
  while reached < 1 - EPS do
    local best = reached
    for i = 1, c do
      if t0s[i] <= reached + EPS and t1s[i] > best then best = t1s[i] end
    end
    if best <= reached then return false end
    reached = best
  end
  return true
end

function WalkRoute.smooth(out, open, r)
  local n, X, Y = out.n, out.x, out.y
  if n < 3 then return n end
  -- w: the points kept (X[w] the last); a: the last kept point's index in the input (w <= a, so
  -- the points still to look at are never overwritten)
  local w, a = 1, 1
  while a < n do
    -- a cut starts and ends on open nodes of a's layer, and skips only such nodes
    local best, L = a + 1, open[a]
    if L and open[a + 1] == L then
      local j = a + 2
      while j <= n and j <= a + SPAN and open[j] == L and covered(X, Y, a, j, r) do
        best = j
        j = j + 1
      end
    end
    w = w + 1
    X[w], Y[w], open[w] = X[best], Y[best], open[best]
    a = best
  end
  out.n = w
  return w
end

-- Progress -------------------------------------------------------------------------------------
function WalkRoute.advance(out, px, py, first)
  local n, X, Y = out.n, out.x, out.y
  first = first or 1
  if first < 1 then first = 1 end
  if first >= n then return n + 1, 0 end
  local W = ns.Tuning.WAY
  local left = dist(px, py, X[n], Y[n])
  if left <= W.DONE_YD then return n + 1, left end
  local last = first + W.AHEAD - 1
  if last > n - 1 then last = n - 1 end
  local dmin = huge
  for s = first, last do
    local ax, ay = X[s], Y[s]
    local dx, dy = X[s + 1] - ax, Y[s + 1] - ay
    local len2, t = dx * dx + dy * dy, 0
    if len2 > 0 then
      t = ((px - ax) * dx + (py - ay) * dy) / len2
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
    end
    local d = dist(px, py, ax + dx * t, ay + dy * t)
    segD[s - first + 1] = d
    if d < dmin then dmin = d end
  end
  for s = first, last do
    if segD[s - first + 1] <= dmin + SLACK_YD then
      local ax, ay = X[s], Y[s]
      local dx, dy = X[s + 1] - ax, Y[s + 1] - ay
      local len2 = dx * dx + dy * dy
      if len2 > 0 then
        local t = ((px - ax) * dx + (py - ay) * dy) / len2
        if t > 0 then
          if t > 1 then t = 1 end
          X[s], Y[s] = ax + dx * t, ay + dy * t
        end
      end
      return s, dmin
    end
  end
  return first, dmin
end
