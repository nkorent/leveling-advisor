local _, ns = ...

-- Builds the quest sections for the right-hand page. Each quest appears in at
-- most one section (priority: turnin > class > here > chains > next > later).
-- The recommended sections hold quests the engine recommends
-- (Candidates.recommendable: yellow and green, plus turn-ins at any colour);
-- the quests too high for now (status "later") are listed last, in Later.
local Sections = {}
ns.Sections = Sections

-- A section's title: ns.L, read when the sections are built (Core/Locale.lua; on a load
-- without it, Core/Util.lua's English fallback, which loads after the engine).
local function titleOf(key)
  if key == "turnin" then return ns.L["Ready to Turn In"] end
  if key == "here" then return ns.L["Right Here"] end
  if key == "class" then return ns.L["Class Quests"] end
  if key == "chains" then return ns.L["Continue Your Chains"] end
  if key == "next" then return ns.L["For Your Next Zone"] end
  if key == "later" then return ns.L["Later — too high for now"] end
  return nil
end
local DISPLAY_ORDER = { "turnin", "here", "class", "chains", "next", "later" }

-- The status a row describes: a later candidate keeps what it was before the
-- level-fit rule (eligible, soon or progress).
local function baseOf(c)
  return c.baseStatus or c.status
end

local function playerPoint(state)
  return { state.mapID, state.x, state.y }
end

-- The state itself is the player's point (Geo.distance reads its mapID, x and y): no table.
local function dist(db, state, point)
  if not (state.mapID and state.x and state.y and point) then return nil end
  return (ns.Geo.distance(db, state, point))
end

local function minDist(db, state, points)
  local best
  for _, p in ipairs(points) do
    local d = dist(db, state, p)
    if d and (not best or d < best) then best = d end
  end
  return best
end

-- Yards to the place a row is about: the turn-in when complete; the nearest
-- objective point (else the turn-in) in progress; the giver otherwise. nil
-- without the player's position or the place. QuestInfo rows use it too.
function Sections.yards(db, state, q, status)
  if status == "complete" then return dist(db, state, q.turnIn) end
  if status == "progress" then
    local pts = q.points
    if pts and #pts > 0 then return minDist(db, state, pts) end
    return dist(db, state, q.turnIn)
  end
  return dist(db, state, q.giver)
end

-- A row's tags for quest q: class (the class file given, or nil), elite, group (a group
-- size of 2 or more) and unverified. No chain numbers: the UI shows the chain position
-- (Unlock.position) when it renders a row. QuestInfo.row builds its rows' tags here too.
function Sections.rowTags(q, class)
  return {
    class = class,
    elite = q.elite and true or false,
    group = (q.groupSize and q.groupSize >= 2) and q.groupSize or nil,
    unverified = q.unverified and true or false,
  }
end

local function makeRow(c, state, yards)
  local q = c.quest
  local g = q.giver or {}
  local base = baseOf(c)
  local st = (base == "progress" and "progress")
    or (base == "complete" and "complete") or "available"
  local later = c.status == "later"
  return {
    questID = q.id,
    name = q.name,
    level = q.level,
    color = c.fit,
    state = st,
    soon = base == "soon",
    later = later or nil,
    goodAt = later and ns.Difficulty.goodAt(q) or nil,
    xp = c.xp,
    -- name: an object's own name (data place field 6); NPC names are looked up by id
    giver = { mapID = g.mapID, x = g.x, y = g.y, kind = g.kind, id = g.id, name = g.name },
    yards = yards,
    tags = Sections.rowTags(q, q.classQuest and state.classFile or nil),
  }
end

-- nil yards sorts last
local function byYards(a, b)
  local ya, yb = a.yards, b.yards
  if ya and yb and ya ~= yb then return ya < yb end
  if (ya == nil) ~= (yb == nil) then return yb == nil end
  return a.questID < b.questID
end

local function byYardsThenLevel(a, b)
  local ya, yb = a.yards, b.yards
  if ya and yb and ya ~= yb then return ya < yb end
  if (ya == nil) ~= (yb == nil) then return yb == nil end
  if a.level ~= b.level then return (a.level or 0) < (b.level or 0) end
  return a.questID < b.questID
end

-- Later: the quests that get good soonest first (quest level), nearest first.
local function byLevelThenYards(a, b)
  if a.level ~= b.level then return (a.level or 0) < (b.level or 0) end
  return byYards(a, b)
end

local function byXp(a, b)
  if (a.xp or 0) ~= (b.xp or 0) then return (a.xp or 0) > (b.xp or 0) end
  return a.questID < b.questID
end

local function limited(rows, n)
  local out = {}
  for i = 1, math.min(n, #rows) do out[i] = rows[i] end
  return out
end

local NO_POINTS = {}

-- Whether a candidate is a Right Here quest: a quest to take or one in the log that the engine
-- recommends and that is no dungeon quest. Its places: the giver of a quest to take; the
-- objective points and the turn-in of one in the log (read in place, no list of them).
local function isHere(c)
  local status = c.status
  return (status == "eligible" or status == "progress") and not c.quest.dungeonQuest
    and ns.Candidates.recommendable(c)
end

-- Yards to the nearest place of a Right Here quest, or nil.
local function hereYards(db, state, c)
  local q = c.quest
  if c.status == "eligible" then return dist(db, state, q.giver) end
  local best = minDist(db, state, q.points or NO_POINTS)
  local d = dist(db, state, q.turnIn)
  if d and (not best or d < best) then best = d end
  return best
end

local function addHubPoint(points, p, state, questID)
  if p and p.mapID == state.mapID and p.x and p.y then
    points[#points + 1] = { p.mapID, p.x, p.y, questID }
  end
end

-- The quests of the player's current hub: the Right Here places on the player's map,
-- clustered like the route's hubs (Hubs.cluster, HUB_RADIUS_YD, candidate order); the hub is
-- the one the player would join (Hubs.containing). -> { [questID] = true }
local function hubQuests(db, state, candidates)
  local out = {}
  if not (state.mapID and state.x and state.y) then return out end
  local points = {}
  for _, c in ipairs(candidates) do
    if isHere(c) then
      local q = c.quest
      if c.status == "eligible" then
        addHubPoint(points, q.giver, state, q.id)
      else
        for _, p in ipairs(q.points or NO_POINTS) do addHubPoint(points, p, state, q.id) end
        addHubPoint(points, q.turnIn, state, q.id)
      end
    end
  end
  local radius = ns.Tuning.HUB_RADIUS_YD
  local hub = ns.Hubs.containing(db, ns.Hubs.cluster(db, points, radius), playerPoint(state), radius)
  for _, id in ipairs(hub and hub.members or {}) do out[id] = true end
  return out
end

function Sections.build(db, state, candidates, zones)
  local T = ns.Tuning
  local used = {}
  local result = {}

  local nextZone
  for _, z in ipairs(zones or {}) do
    if z.mapID ~= state.mapID then nextZone = z.mapID; break end
  end

  -- Takes candidates matching pred in order; rows are built, and marked used, only for the
  -- ones kept (the sorters read just what `picked` carries).
  local function take(pred, sorter, limit)
    local picked = {}
    for _, c in ipairs(candidates) do
      if not used[c.quest.id] and pred(c) then
        picked[#picked + 1] = { c = c, questID = c.quest.id, level = c.quest.level, xp = c.xp,
          yards = Sections.yards(db, state, c.quest, baseOf(c)) }
      end
    end
    table.sort(picked, sorter)
    if limit then picked = limited(picked, limit) end
    local rows = {}
    for i, p in ipairs(picked) do
      rows[i] = makeRow(p.c, state, p.yards)
      used[p.questID] = true
    end
    return rows
  end

  local function near(yards)
    return yards ~= nil and yards <= T.RIGHT_HERE_YD
  end

  local recommendable = ns.Candidates.recommendable
  -- a quest to pick up now that fits the player's level
  local function takeable(c)
    return c.status == "eligible" and recommendable(c)
  end

  result.turnin = take(function(c) return c.status == "complete" end, byYards)

  result.class = take(function(c)
    return takeable(c) and c.quest.classQuest
  end, byYardsThenLevel)

  -- within RIGHT_HERE_YD of the player, or in the player's current hub
  local inHub = hubQuests(db, state, candidates)
  result.here = take(function(c)
    return isHere(c) and (inHub[c.quest.id] or near(hereYards(db, state, c)))
  end, byYards, T.SECTION_LIMITS.here)

  result.chains = take(function(c)
    local q = c.quest
    return takeable(c) and q.chain and q.chain.index > 1 and not q.dungeonQuest
  end, byXp, T.SECTION_LIMITS.chains)

  result.next = take(function(c)
    local q = c.quest
    return nextZone ~= nil and takeable(c) and q.zone == nextZone
      and not q.dungeonQuest
  end, byXp, T.SECTION_LIMITS.next)

  -- a dungeon quest not in the log belongs to the dungeon card, not to Later
  result.later = take(function(c)
    return c.status == "later" and (not c.quest.dungeonQuest or baseOf(c) == "progress")
  end, byLevelThenYards, T.SECTION_LIMITS.later)

  local out = {}
  for _, key in ipairs(DISPLAY_ORDER) do
    if #result[key] > 0 then
      out[#out + 1] = { key = key, title = titleOf(key), rows = result[key] }
    end
  end
  return out
end
