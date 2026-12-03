local _, ns = ...

-- "Collect … along the way" (1.1.0; the owner, 2026-12-03 16:11): the objectives of the log's
-- quests that can be done on the walk to the current step because the way passes them. Pure: the
-- caller hands in the way and a converter from the data's map points to world yards.
local Along = {}
ns.Along = Along

local sqrt, huge = math.sqrt, math.huge

-- The result, and every entry table made so far (out holds some of them), reused by every call.
local out, pool = {}, {}
-- The straight line (no way) as a way of two points, reused.
local lineX, lineY = { 0, 0 }, { 0, 0 }
local line = { x = lineX, y = lineY, first = 1, n = 2 }

-- An objective gathered from objects on the ground: an object to use (kind 2) or an item found in
-- objects (kind 3 from kind 2). Kills and mob drops are the step's work where the mobs are.
local function gathered(o)
  return type(o) == "table" and (o.kind == 2 or (o.kind == 3 and o.fromKind == 2))
end

-- Whether the actions list one of quest id (the active step: the block shows that quest's lines).
local function listed(actions, id)
  for i = 1, type(actions) == "table" and #actions or 0 do
    local a = actions[i]
    if type(a) == "table" and a[1] == id then return true end
  end
  return false
end

-- Where the way ahead (way's points from way.first) passes nearest to (px, py): the distance and
-- the yards along it to there. nil when the nearest is where the way starts, behind the player
-- (before the start of its first segment), or the way has no segment. Equal distances keep the
-- earlier segment.
local function nearest(way, px, py)
  local X, Y = way.x, way.y
  local best, bestAlong, behind = huge, nil, false
  local along = 0
  for i = way.first, way.n - 1 do
    local ax, ay, bx, by = X[i], Y[i], X[i + 1], Y[i + 1]
    local dx, dy = bx - ax, by - ay
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and ((px - ax) * dx + (py - ay) * dy) / len2 or 0
    local back = i == way.first and t < 0
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local qx, qy = ax + t * dx - px, ay + t * dy - py
    local d = sqrt(qx * qx + qy * qy)
    local len = sqrt(len2)
    if d < best then
      best, bestAlong, behind = d, along + t * len, back
    end
    along = along + len
  end
  if bestAlong == nil or behind then return nil end
  return best, bestAlong
end

-- Whether a step of `steps` does objective `index` of quest id as its work: an objective action
-- with that index, or naming none (all the quest's objectives).
local function stepWork(steps, id, index)
  for i = 1, type(steps) == "table" and #steps or 0 do
    local actions = type(steps[i]) == "table" and steps[i].actions
    for j = 1, type(actions) == "table" and #actions or 0 do
      local a = actions[j]
      if type(a) == "table" and a[1] == id and a[2] == "objective" and (a[3] == nil or a[3] == index) then
        return true
      end
    end
  end
  return false
end

-- Entry i of the result, made once.
local function entry(i)
  local e = pool[i]
  if not e then
    e = {}
    pool[i] = e
  end
  out[i] = e
  return e
end

-- Before: the result's order, nearest along the way first (then by quest and objective).
local function before(a, b)
  if a.along ~= b.along then return a.along < b.along end
  if a.questID ~= b.questID then return a.questID < b.questID end
  return a.objectiveIndex < b.objectiveIndex
end

-- Along.near(db, state, steps, fromX, fromY, toX, toY, path, opts) -> list, n
--   The unfinished objectives of the quests in state.log gathered from objects (gathered) with a
--   data point (field 13) within Tuning.ALONG_YD of the way ahead, nearest along it first.
--   * The way ahead: path's points (Contract W, Core/Way.lua: x, y, n; from path.first, the
--     player's place on it) when there is a way, else the straight line from (fromX, fromY), the
--     player, to (toX, toY), the active step's point; world yards. A point whose nearest place on
--     it is the player's own, behind them, is not ahead.
--   * Left out: every objective of the quests of opts.own, the active step's actions (the block
--     lists that quest's objectives); and an objective that a step of `steps` (the route's, each
--     with its `actions`) does as its work when the point found lies within ALONG_YD of the active
--     step's point, where the way ends (the route does it there next anyway). Found earlier on the
--     way, it is listed: collected in passing, its step is done before the route gets there.
--   * opts.world(p) -> continent, x, y: a data point { mapID, x, y } (0-100) in world yards, or
--     nil; opts.continent: the way's continent (points elsewhere are left out).
--   Each entry: { questID, objectiveIndex, name (the data's), need (the data's count or nil),
--   objective (field-26 entry), point (the data point found: the nearest one ahead along the way),
--   along (yards along the way to it), x, y (its world place) }. The list and its entries are
--   reused by the next call (no table per call); n is its length.
function Along.near(db, state, steps, fromX, fromY, toX, toY, path, opts)
  local n = 0
  local log = type(state) == "table" and state.log
  local world = type(opts) == "table" and opts.world
  local way = path
  if not way and fromX and fromY and toX and toY then
    lineX[1], lineY[1], lineX[2], lineY[2] = fromX, fromY, toX, toY
    way = line
  end
  if type(log) == "table" and type(world) == "function" and type(way) == "table" and type(db) == "table"
      and way.first and way.n and way.n > way.first then
    local reach = ns.Tuning.ALONG_YD
    local continent, own = opts.continent, opts.own
    -- the way's box widened by reach: a point outside it is too far
    local x0, x1, y0, y1 = huge, -huge, huge, -huge
    for i = way.first, way.n do
      local x, y = way.x[i], way.y[i]
      if x < x0 then x0 = x end
      if x > x1 then x1 = x end
      if y < y0 then y0 = y end
      if y > y1 then y1 = y end
    end
    x0, x1, y0, y1 = x0 - reach, x1 + reach, y0 - reach, y1 + reach
    local done = ns.Eligibility.objectiveDone
    for id, e in pairs(log) do
      local q = type(e) == "table" and not e.complete and not listed(own, id) and db:quest(id) or nil
      local points = type(q) == "table" and q.points
      for i = 1, type(points) == "table" and #points or 0 do
        local p = points[i]
        local o = p.objective
        if gathered(o) and not done(state, id, o.index) then
          local c, x, y = world(p)
          if c == continent and x and x >= x0 and x <= x1 and y >= y0 and y <= y1 then
            local off, along = nearest(way, x, y)
            if off and off <= reach then
              -- the objective's entry so far (one per objective: its point nearest along the way)
              local found
              for k = 1, n do
                if out[k].questID == id and out[k].objectiveIndex == o.index then found = out[k] end
              end
              if not found then
                n = n + 1
                found = entry(n)
                found.questID, found.objectiveIndex, found.objective = id, o.index, o
                found.name, found.need, found.along = o.name, o.count, huge
              end
              if along < found.along then
                found.point, found.along, found.x, found.y = p, along, x, y
              end
            end
          end
        end
      end
    end
    -- found where the way ends, at the active step's point, and a step of the route's work: the
    -- route does it there next anyway
    local ex, ey = way.x[way.n], way.y[way.n]
    local kept = 0
    for k = 1, n do
      local e = out[k]
      if (e.x - ex) ^ 2 + (e.y - ey) ^ 2 > reach * reach or not stepWork(steps, e.questID, e.objectiveIndex) then
        kept = kept + 1
        out[kept] = e
      end
    end
    n = kept
    -- nearest along the way first (insertion sort: no table, a handful of entries)
    for k = 2, n do
      local e, j = out[k], k - 1
      while j >= 1 and before(e, out[j]) do
        out[j + 1] = out[j]
        j = j - 1
      end
      out[j + 1] = e
    end
  end
  for k = n + 1, #out do out[k] = nil end
  return out, n
end
