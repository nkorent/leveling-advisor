local _, ns = ...

-- Picks the one dungeon to show (since 0.6.1): the level fit, and whether the player has
-- dungeon quests to do now. Where the quests, the player or the entrance are never counts:
-- no travel.
--   Fitting: a live dungeon of the player's side whose level range holds the player's level.
--   Best at: the middle of the range, rounded down (the data has no recommended level).
--   Its quests: every quest its record lists, flagged as a dungeon quest or not, and
--   every step of a chain that leads to one of them (the listed quest's Unlock path); only
--   quests in the addon's data (a stub or an unknown ID counts for nothing).
--   For this character: a listed quest they may take some day; not one of another side, race
--   or class, closed to them (exclusive, unavailable, breadcrumb, max level), without data, or
--   behind a blocked chain.
--   To do: a quest the player can take now (Eligibility "eligible": any colour the engine lets
--   a player take, orange included, for dungeon quests are group content) or has in the log; a
--   listed quest, or a step of its chain. Level-locked (soon), too-high and grey quests are not.
--   Rank: dungeons with quests to do first; then the Best at nearest the player's level; then
--   more quests to do; then the key. The first is shown.
--   Reason: "Best at N — n quests to do"; with none to do, "Best at N — All quests done" when
--   the dungeon had quests for this character and every one is done, else "Best at N".
local Dungeons = {}
ns.Dungeons = Dungeons

-- The text: ns.L and ns.Locale, read when the text is made (Core/Locale.lua; on a load
-- without it, Core/Util.lua's English fallback, which loads after the engine).

-- The reason line: the level fit with the quests to do, or with "All quests done" (allDone).
function Dungeons.reasonFor(bestLevel, toDo, allDone)
  if toDo > 0 then return ns.Locale.plural(toDo, "Best at %d — %d quests to do", bestLevel, toDo) end
  if allDone then return ns.Locale.format("Best at %d — All quests done", bestLevel) end
  return ns.Locale.format("Best at %d", bestLevel)
end

-- The middle of the dungeon's level range, rounded down.
function Dungeons.bestLevel(d)
  return math.floor((d.minLevel + d.maxLevel) / 2)
end

local function dist(db, from, p)
  if not (from and from[1] and from[2] and from[3] and p and p.mapID and p.x and p.y) then return nil end
  return (ns.Geo.distance(db, from, { p.mapID, p.x, p.y }))
end

-- The "Before You Go" order (not the choice): greedy nearest-next from the player; nil
-- distances go last by quest ID.
local function orderPickups(db, state, list)
  table.sort(list, function(a, b) return a.questID < b.questID end)
  local out = {}
  local cur = { state.mapID, state.x, state.y }
  while #list > 0 do
    local bi, bd
    for i, p in ipairs(list) do
      local d = dist(db, cur, p)
      if d and (bd == nil or d < bd) then bi, bd = i, d end
    end
    if not bi then
      for _, p in ipairs(list) do out[#out + 1] = p end
      break
    end
    local p = table.remove(list, bi)
    out[#out + 1] = p
    cur = { p.mapID, p.x, p.y }
  end
  return out
end

-- Eligibility reasons that make a listed quest none of this character's (the statuses Unlock
-- calls "blocked", and a quest without data).
local NOT_THEIRS = {
  faction = true, race = true, class = true, exclusive = true, unavailable = true,
  breadcrumb = true, ["max-level"] = true, ["no-data"] = true,
}

-- A listed quest for this player: "todo", "done" or "waiting" (theirs, not done, nothing to
-- do now), with its Unlock path when it waits on a chain; nil when it is none of theirs or
-- not in the addon's data.
local function listedState(db, state, id, pathOf, anyColour)
  local q = db:quest(id)
  if not q then return nil end
  if state.completed and state.completed[id] then return "done" end
  if ns.Eligibility.logState(state, id) then return "todo" end
  local status, why = ns.Eligibility.check(db, q, state)
  if status == "eligible" or (anyColour and why == "grey") then return "todo" end
  if status == "soon" then return "waiting" end
  if NOT_THEIRS[why] then return nil end
  if why ~= "prereq" then return "waiting" end -- level, too high, grey, ignored
  local path = pathOf(id)
  if path and path.blocked then return nil end
  return "waiting", path
end

-- A chain step to do now: in the addon's data, and in the log or takeable now (Unlock "start"
-- without a reason; a grey one has reason "grey", and counts with `anyColour`: a step that opens
-- a dungeon quest is worth doing whatever it pays).
local function stepToDo(db, step, anyColour)
  if not db:quest(step.questID) then return false end
  return step.status == "progress"
    or (step.status == "start" and (step.reason == nil or (anyColour == true and step.reason == "grey")))
end

-- The quests to do of a dungeon: its listed quests to do, then the steps to do of the chains
-- its waiting quests are behind, each once. A "one of" group gives at most one: its option in
-- the log, else its first to take now; none when an option is done or already counted.
-- todo = { questID }, paths = { path } -> { questID, ... }
local function questsToDo(db, todo, paths, anyColour)
  local out, seen = {}, {}
  local function add(id)
    if not seen[id] then seen[id] = true; out[#out + 1] = id end
  end
  for _, id in ipairs(todo) do add(id) end
  local groups = {}
  for _, path in ipairs(paths) do
    local byGroup = {}
    for _, step in ipairs(path.steps or {}) do
      local g = step.group
      if g and g.kind == "any" then
        if not byGroup[g] then
          byGroup[g] = {}
          groups[#groups + 1] = byGroup[g]
        end
        local list = byGroup[g]
        list[#list + 1] = step
      elseif stepToDo(db, step, anyColour) then
        add(step.questID)
      end
    end
  end
  local groupSeen = {}
  for _, steps in ipairs(groups) do
    local ids, closed = {}, false
    for _, s in ipairs(steps) do
      ids[#ids + 1] = s.questID
      if s.status == "done" or seen[s.questID] then closed = true end
    end
    table.sort(ids)
    local key = table.concat(ids, ",")
    if not (closed or groupSeen[key]) then
      groupSeen[key] = true
      local choice
      for _, s in ipairs(steps) do
        if not choice and s.status == "progress" and stepToDo(db, s, anyColour) then choice = s end
      end
      for _, s in ipairs(steps) do
        if not choice and stepToDo(db, s, anyColour) then choice = s end
      end
      if choice then add(choice.questID) end
    end
  end
  return out
end

-- A fitting dungeon: live, not the other side's, and its level range holds the level.
local function fits(d, level, factionID)
  return d.live and not ns.Eligibility.otherFaction(d.faction, factionID) and d.minLevel and d.maxLevel
    and level >= d.minLevel and level <= d.maxLevel
end

-- The Unlock path of a quest for this player, looked up once per quest (nil without one).
local function pathCache(db, state)
  local paths = {}
  return function(id)
    local p = paths[id]
    if p == nil then
      p = ns.Unlock.path(db, id, state) or false
      paths[id] = p
    end
    return p or nil
  end
end

-- The dungeon's listed quests for this player, each once: the ones to do now (todo, their
-- IDs), the Unlock paths of the ones waiting on a chain (waits), how many are theirs
-- (applicable) and how many of those are done.
local function listedQuests(db, state, d, pathOf, anyColour)
  local todo, waits, applicable, done, seen = {}, {}, 0, 0, {}
  for _, id in ipairs(d.quests or {}) do
    if not seen[id] then
      seen[id] = true
      local st, path = listedState(db, state, id, pathOf, anyColour)
      if st then applicable = applicable + 1 end
      if st == "done" then done = done + 1 end
      if st == "todo" then todo[#todo + 1] = id end
      if path then waits[#waits + 1] = path end
    end
  end
  return todo, waits, applicable, done
end

-- The rank entry of a fitting dungeon (the fields Dungeons.rank lists).
local function rankEntry(db, state, key, d, pathOf, anyColour)
  local todo, waits, applicable, done = listedQuests(db, state, d, pathOf, anyColour)
  local best = Dungeons.bestLevel(d)
  return { key = key, d = d, bestLevel = best, gap = math.abs(state.level - best),
    open = questsToDo(db, todo, waits, anyColour),
    applicable = applicable, done = done, allDone = applicable > 0 and done == applicable }
end

-- The rank order: quests to do first; then the Best at nearest the player's level; then more
-- quests to do; then the key.
local function ranksBefore(a, b)
  local oa, ob = #a.open > 0, #b.open > 0
  if oa ~= ob then return oa end
  if a.gap ~= b.gap then return a.gap < b.gap end
  if #a.open ~= #b.open then return #a.open > #b.open end
  return a.key < b.key
end

-- Every fitting dungeon, best first: { key, d, bestLevel, gap, open = { questID, ... } (the
-- quests to do), applicable (its listed quests for this character), done (of those), allDone }.
-- Empty with the dungeon setting off. With `anyColour` (the optimised route's dungeon runs) a grey
-- quest counts as one to do too.
function Dungeons.rank(db, state, anyColour)
  local out = {}
  if state.settings and state.settings.dungeons == false then return out end
  local level = state.level
  if not level then return out end
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  local pathOf = pathCache(db, state)
  for _, key in ipairs(db:dungeonKeys()) do
    local d = db:dungeon(key)
    if fits(d, level, factionID) then out[#out + 1] = rankEntry(db, state, key, d, pathOf, anyColour) end
  end
  table.sort(out, ranksBefore)
  return out
end

-- The pickups of the quests to do, in "Before You Go" order (in the log: inLog), and their XP.
local function pickupsFor(db, state, open)
  local xp, pickups = 0, {}
  for _, id in ipairs(open) do
    local q = db:quest(id)
    xp = xp + (ns.XP.estimate(q, state.level, state.recordedXP) or 0)
    local g = q.giver or {}
    pickups[#pickups + 1] = {
      questID = id, mapID = g.mapID, x = g.x, y = g.y,
      inLog = ns.Eligibility.logState(state, id) ~= nil,
    }
  end
  return orderPickups(db, state, pickups), xp
end

-- A rank entry as the result's `dungeon`: every quest to do as a pickup.
local function describe(db, state, top)
  local d = top.d
  local pickups, xp = pickupsFor(db, state, top.open)
  local em, ex, ey = ns.Geo.unpackPoint(d.entrance or {})
  return {
    key = top.key, name = d.name, minLevel = d.minLevel, maxLevel = d.maxLevel,
    groupSize = d.groupSize, questCount = #top.open, xp = xp,
    bestLevel = top.bestLevel, allDone = top.allDone,
    reason = Dungeons.reasonFor(top.bestLevel, #top.open, top.allDone),
    entrance = { mapID = em, x = ex, y = ey },
    pickups = pickups,
  }
end

-- Every live dungeon of the player's side, lowest level first (then the key), whatever their
-- level: rank entries (Dungeons.rank). For the page of all dungeons (1.14.0).
function Dungeons.all(db, state)
  local out = {}
  if not state.level then return out end
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  local pathOf = pathCache(db, state)
  for _, key in ipairs(db:dungeonKeys()) do
    local d = db:dungeon(key)
    if d.live and not ns.Eligibility.otherFaction(d.faction, factionID) and d.minLevel and d.maxLevel then
      out[#out + 1] = rankEntry(db, state, key, d, pathOf)
    end
  end
  table.sort(out, function(a, b)
    if a.d.minLevel ~= b.d.minLevel then return a.d.minLevel < b.d.minLevel end
    return a.key < b.key
  end)
  return out
end

-- Dungeon `key` as the result's `dungeon` (its page, 1.14.0: any dungeon, not only the recommended
-- one), or nil for one that is not the player's side's.
function Dungeons.entry(db, state, key)
  local d = db:dungeon(key)
  if not (d and state.level and d.live and d.minLevel and d.maxLevel
      and not ns.Eligibility.otherFaction(d.faction, ns.Eligibility.FACTION_ID[state.faction])) then
    return nil
  end
  return describe(db, state, rankEntry(db, state, key, d, pathCache(db, state)))
end

-- The recommended dungeon (the result's `dungeon`), or nil: the first of the rank, with
-- every quest to do as a pickup. A dungeon the character chose (state.dungeonPicks[key] == true,
-- 1.14.0) with quests to do goes before the rank, whatever its level; of several, the one the
-- rank's order puts first.
function Dungeons.recommend(db, state)
  local top = Dungeons.rank(db, state)[1]
  local picks = type(state.dungeonPicks) == "table" and state.dungeonPicks or nil
  if picks and not (state.settings and state.settings.dungeons == false) and state.level then
    local factionID, pathOf, best = ns.Eligibility.FACTION_ID[state.faction], pathCache(db, state), nil
    for key, on in pairs(picks) do
      local d = on == true and db:dungeon(key) or nil
      if d and d.live and d.minLevel and d.maxLevel and not ns.Eligibility.otherFaction(d.faction, factionID) then
        local e = rankEntry(db, state, key, d, pathOf)
        if #e.open > 0 and (best == nil or ranksBefore(e, best)) then best = e end
      end
    end
    top = best or top
  end
  if not top then return nil end
  return describe(db, state, top)
end
