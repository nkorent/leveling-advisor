local _, ns = ...

-- "Collect … along the way" (1.1.0; the owner, 2026-12-03 16:11): the objectives of the log's
-- quests that can be done on the walk to the current step because the way passes them. Pure: the
-- caller hands in the way and a converter from the data's map points to world yards.
local Along = {}
ns.Along = Along

local sqrt, huge = math.sqrt, math.huge
local EMPTY = {}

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

-- An objective that is fought (1.11.0; the owner, 2026-12-13: "dodaj ubijanje mobova na putu,
-- pogotovo ako prolazis ili su rijetki spawn"): a creature to kill (kind 1) or an item creatures
-- drop (kind 3 from kind 1).
local function fought(o)
  return type(o) == "table" and (o.kind == 1 or (o.kind == 3 and o.fromKind == 1))
end

-- The objects objective o is gathered from (1.4.0): an object to use, its id; an item found in
-- objects, its source ids (field 26's fromIds). nil without any.
local ONE = {}
local function sources(o)
  if o.kind == 2 and o.id ~= nil then
    ONE[1] = o.id
    return ONE
  end
  if o.kind == 3 and o.fromKind == 2 and type(o.fromIds) == "table" then return o.fromIds end
  return nil
end

-- Whether objective o's objects stand all over map mapID (Data/Spawns.lua): Tuning.ALONG_WIDE_MIN
-- spawns or more, spread ALONG_WIDE_SPREAD % of the map or more on either axis.
local function wideIn(db, o, mapID)
  local ids = mapID ~= nil and type(db) == "table" and type(db.spawns) == "function" and sources(o) or nil
  if not ids then return false end
  local T = ns.Tuning
  local count, x0, x1, y0, y1 = 0, huge, -huge, huge, -huge
  for k = 1, #ids do
    local per = db:spawns(ids[k])
    local pts = type(per) == "table" and per[mapID]
    for i = 1, type(pts) == "table" and #pts - 1 or 0, 2 do
      local x, y = pts[i], pts[i + 1]
      count = count + 1
      if x < x0 then x0 = x end
      if x > x1 then x1 = x end
      if y < y0 then y0 = y end
      if y > y1 then y1 = y end
    end
  end
  return count >= T.ALONG_WIDE_MIN and (x1 - x0 >= T.ALONG_WIDE_SPREAD or y1 - y0 >= T.ALONG_WIDE_SPREAD)
end
Along.wideIn = wideIn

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

-- Whether a step of `steps` hands quest id in as its work.
local function stepTurnIn(steps, id)
  for i = 1, type(steps) == "table" and #steps or 0 do
    local actions = type(steps[i]) == "table" and steps[i].actions
    for j = 1, type(actions) == "table" and #actions or 0 do
      local a = actions[j]
      if type(a) == "table" and a[1] == id and a[2] == "turnin" then return true end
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

-- The call's context for consider (set by Along.near; no closure per call), and a spawn as a
-- data point, reused.
local C, SP = {}, {}

-- Point p of objective o of quest id, by the way ahead (C): the objective's entry so far (one per
-- objective: its point nearest along the way) takes it when it is nearer along. p nil: the spawn
-- SP, copied into a table of its own when kept. rareName: the spawn is a creature's that is hard
-- to come by (its name, or true): it counts from farther off (C.rareReach).
local function consider(id, o, p, sp, rareName)
  local c, x, y = C.world(p or sp)
  if c ~= C.continent or not x or x < C.x0 or x > C.x1 or y < C.y0 or y > C.y1 then return end
  local off, along = nearest(C.way, x, y)
  if not (off and off <= (rareName and C.rareReach or C.reach)) then return end
  local found
  for k = 1, C.n do
    if out[k].questID == id and out[k].objectiveIndex == o.index then found = out[k] end
  end
  if not found then
    C.n = C.n + 1
    found = entry(C.n)
    found.questID, found.objectiveIndex, found.objective = id, o.index, o
    found.name, found.need, found.along = o.name, o.count, huge
    found.kill, found.rare, found.rareName, found.turnIn, found.zone = fought(o), nil, nil, nil, nil
  end
  if along < found.along then
    found.rare, found.rareName = rareName ~= nil or nil, type(rareName) == "string" and rareName or nil
    if p then
      found.point = p
    else
      local own = found.spawnPoint or {}
      own.mapID, own.x, own.y = sp.mapID, sp.x, sp.y
      found.spawnPoint, found.point = own, own
    end
    found.along, found.x, found.y = along, x, y
  end
end

-- The hand-in of finished quest id at p (1.11.1; the owner, 2026-12-13: a finished quest the
-- route does not know of is handed in when its place is near, or on the way to the route's zone):
-- an entry when p lies within ALONG_TURNIN_YD of the way ahead, or of the player where the way
-- starts (a hand-in is worth a few steps back).
local function considerTurnIn(id, p)
  local c, x, y = C.world(p)
  if c ~= C.continent or not x then return end
  local reach = ns.Tuning.ALONG_TURNIN_YD
  local off, along = nearest(C.way, x, y)
  if not off then
    local w = C.way
    off, along = sqrt((x - w.x[w.first]) ^ 2 + (y - w.y[w.first]) ^ 2), 0
  end
  -- 1.12.0 (the owner, 2026-12-13: "nego jel unutar trenutne zone pa da se preda"): anywhere on
  -- the map the character is on counts, listed after the ones by the way
  local zone = off > reach
  if zone then
    if p.mapID ~= C.mapID then return end
    along = huge
  end
  C.n = C.n + 1
  local e = entry(C.n)
  e.questID, e.objectiveIndex, e.objective, e.turnIn, e.zone = id, 0, nil, true, zone or nil
  e.name, e.need, e.kill, e.rare, e.rareName = nil, nil, nil, nil, nil
  e.point, e.along, e.x, e.y = p, along, x, y
end

-- Before: the result's order, nearest along the way first (then by quest and objective).
local function before(a, b)
  if a.along ~= b.along then return a.along < b.along end
  if a.questID ~= b.questID then return a.questID < b.questID end
  return a.objectiveIndex < b.objectiveIndex
end

-- Along.near(db, state, steps, fromX, fromY, toX, toY, path, opts) -> list, n
--   The unfinished objectives of the quests in state.log gathered from objects (gathered) or
--   fought (1.11.0: fought) with a data point (field 13) within Tuning.ALONG_YD of the way ahead,
--   nearest along it first; a creature hard to come by (DB:rare) counts within ALONG_RARE_YD of
--   where it stands.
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
--   * 1.11.1: a finished quest of the log (complete) whose hand-in lies within ALONG_TURNIN_YD
--     of the way ahead or of the player, or anywhere on the character's map (state.mapID; 1.12.0:
--     zone = true, along = huge): { questID, objectiveIndex = 0, turnIn = true, zone, point,
--     along, x, y }.
--   Each entry: { questID, objectiveIndex, name (the data's), need (the data's count or nil),
--   kill (true for one fought), rare (true when the point is where a creature hard to come by
--   stands), rareName (that creature's name for an item it drops),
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
    local reach, rareReach = ns.Tuning.ALONG_YD, ns.Tuning.ALONG_RARE_YD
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
    x0, x1, y0, y1 = x0 - rareReach, x1 + rareReach, y0 - rareReach, y1 + rareReach
    local done = ns.Eligibility.objectiveDone
    local wideZone = opts.wideZone
    C.world, C.continent, C.way, C.reach, C.x0, C.x1, C.y0, C.y1, C.n = world, continent, way, reach, x0, x1, y0, y1, 0
    C.rareReach, C.mapID = rareReach, state.mapID
    local ignored = type(state.ignored) == "table" and state.ignored or EMPTY
    for id, e in pairs(log) do
      local q = type(e) == "table" and not e.complete and not listed(own, id) and db:quest(id) or nil
      -- 1.11.1: a finished one, where it is handed in (not an ignored one, a dungeon quest or a
      -- hand-in quest, as Engine/Guided.lua's othersOn)
      local fin = type(e) == "table" and e.complete and not e.handIn and not ignored[id]
        and not listed(own, id) and db:quest(id) or nil
      local at = type(fin) == "table" and not fin.dungeonQuest and (fin.turnIn or fin.giver) or nil
      if type(at) == "table" and at.mapID and at.x and at.y then considerTurnIn(id, at) end
      local points = type(q) == "table" and q.points
      for i = 1, type(points) == "table" and #points or 0 do
        local p = points[i]
        local o = p.objective
        if (fought(o) or (gathered(o) and not wideIn(db, o, wideZone))) and not done(state, id, o.index) then
          consider(id, o, p, nil)
        end
      end
      -- 1.4.0: the spawns of the objects it is gathered from (Data/Spawns.lua)
      local objectives = type(q) == "table" and q.objectives
      -- 1.11.0: the creatures fought that are hard to come by (Data/Spawns.lua's rares), where
      -- they stand
      for j = 1, type(objectives) == "table" and type(db.rare) == "function" and #objectives or 0 do
        local o = objectives[j]
        if fought(o) and not done(state, id, o.index) then
          local ids = o.kind == 3 and o.fromIds or nil
          for k = 1, ids and #ids or 1 do
            local pts = db:rare(ids and ids[k] or o.id)
            for i = 1, type(pts) == "table" and #pts - 2 or 0, 3 do
              SP.mapID, SP.x, SP.y = pts[i], pts[i + 1], pts[i + 2]
              consider(id, o, nil, SP, ids and type(o.from) == "table" and o.from[k] or true)
            end
          end
        end
      end
      for j = 1, type(objectives) == "table" and type(db.spawns) == "function" and #objectives or 0 do
        local o = objectives[j]
        local ids = gathered(o) and not done(state, id, o.index) and not wideIn(db, o, wideZone) and sources(o)
        for k = 1, ids and #ids or 0 do
          local per = db:spawns(ids[k])
          for m, pts in pairs(type(per) == "table" and per or EMPTY) do
            SP.mapID = m
            for i = 1, type(pts) == "table" and #pts - 1 or 0, 2 do
              SP.x, SP.y = pts[i], pts[i + 1]
              consider(id, o, nil, SP)
            end
          end
        end
      end
    end
    n = C.n
    -- found where the way ends, at the active step's point, and a step of the route's work: the
    -- route does it there next anyway
    local ex, ey = way.x[way.n], way.y[way.n]
    local kept = 0
    for k = 1, n do
      local e = out[k]
      local theirs
      if e.turnIn then
        theirs = stepTurnIn(steps, e.questID)
      else
        theirs = stepWork(steps, e.questID, e.objectiveIndex)
      end
      if (e.x - ex) ^ 2 + (e.y - ey) ^ 2 > reach * reach or not theirs then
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

-- Along.anywhere(db, state, mapID) -> list, n (1.4.0, the section's "All the time" line)
--   The unfinished objectives of the quests in state.log (not complete) gathered from objects that
--   stand all over map mapID (wideIn): Un'Goro's Power Crystals. Each entry: { questID,
--   objectiveIndex, objective (field-26 entry), name (the data's), need (the data's count or nil),
--   itemID (the item's id for an item found in objects, nil for an object to use) }, by quest ID
--   and objective. The list and its entries are reused by the next call.
local wide, widePool = {}, {}
function Along.anywhere(db, state, mapID)
  local n = 0
  local log = type(state) == "table" and state.log
  if type(log) == "table" and type(db) == "table" and type(db.spawns) == "function" and mapID ~= nil then
    local done = ns.Eligibility.objectiveDone
    for id, e in pairs(log) do
      local q = type(e) == "table" and not e.complete and db:quest(id) or nil
      local objectives = type(q) == "table" and q.objectives
      for j = 1, type(objectives) == "table" and #objectives or 0 do
        local o = objectives[j]
        if gathered(o) and not done(state, id, o.index) and wideIn(db, o, mapID) then
          n = n + 1
          local w = widePool[n]
          if not w then
            w = {}
            widePool[n] = w
          end
          w.questID, w.objectiveIndex, w.objective, w.name, w.need = id, o.index, o, o.name, o.count
          w.itemID = o.kind == 3 and o.id or nil
          wide[n] = w
        end
      end
    end
    for k = 2, n do
      local w, j = wide[k], k - 1
      while j >= 1 and (wide[j].questID > w.questID
          or (wide[j].questID == w.questID and wide[j].objectiveIndex > w.objectiveIndex)) do
        wide[j + 1] = wide[j]
        j = j - 1
      end
      wide[j + 1] = w
    end
  end
  for k = n + 1, #wide do wide[k] = nil end
  return wide, n
end
