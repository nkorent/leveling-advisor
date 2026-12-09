local _, ns = ...

-- Time and XP estimates (1.1.0) for a zone route or a dungeon run: the seconds it takes, the XP it
-- pays, and the level (and the share of it) the player reaches. Pure: no WoW globals. The cost
-- model is the route optimizer's own (RouteImprove.legSeconds and actionSeconds), and the levelling
-- is the one tools/route-eval.lua replays (Tuning.XP_TO_LEVEL; XP past level 60 counts for nothing).
local Estimate = {}
ns.Estimate = Estimate

-- Kill XP (classic), after warcraft.wiki.gg "Mob experience" (read 2026-12-03):
--   same level   5 x mobLevel + 45
--   higher mob   (5 x playerLevel + 45) x (1 + 0.05 x levels above), at most 4 levels above
--   lower mob    (5 x playerLevel + 45) x (1 - levels below / ZD), 0 at or below the gray level
--   elite        x 2
-- ZD (the zero difference) grows with the player's level; the gray level is where the mob stops
-- giving XP. Both tables are the wiki's. Forever's own values are not checked in game.
local ZD = {
  { 5, 5 }, { 7, 5 }, { 9, 6 }, { 11, 7 }, { 15, 8 }, { 19, 9 }, { 29, 11 }, { 39, 12 }, { 44, 13 },
  { 49, 14 }, { 54, 15 }, { 59, 16 }, { 60, 17 },
}

local function zeroDifference(level)
  for _, row in ipairs(ZD) do
    if level <= row[1] then return row[2] end
  end
  return 17
end

-- The highest mob level that gives no XP to a player of this level.
local function grayLevel(level)
  if level <= 5 then return 0 end
  if level <= 39 then return level - 5 - math.floor(level / 10) end
  if level <= 59 then return level - 1 - math.floor(level / 5) end
  return 51
end

function Estimate.killXP(mobLevel, playerLevel, elite)
  if not mobLevel or not playerLevel then return 0 end
  local xp
  if mobLevel >= playerLevel then
    local above = math.min(mobLevel - playerLevel, 4)
    xp = math.floor((5 * playerLevel + 45) * (20 + above) / 20)
  elseif mobLevel <= grayLevel(playerLevel) then
    return 0
  else
    local zd = zeroDifference(playerLevel)
    xp = math.floor((5 * playerLevel + 45) * (zd - (playerLevel - mobLevel)) / zd)
  end
  return elite and xp * 2 or xp
end

-- The level and the share of it after gaining `xp` more: starts at state.level with state.xp into
-- it (state.xpMax is that level's size when the client gave it, else the table's). Returns
-- level, frac (0-1); at the cap (60) frac is 0.
local function levelAfter(state, gained)
  local need = ns.Tuning.XP_TO_LEVEL
  local cap = #need + 1
  local level, into = state.level, (state.xp or 0) + gained
  local size = state.xpMax or need[level]
  while level < cap and size and into >= size do
    into = into - size
    level = level + 1
    size = need[level]
  end
  if level >= cap or not size then return level, 0 end
  return level, into / size
end

-- Plays route steps (Route.forZone's shape) from the player's position. Returns seconds, xp,
-- level, frac. opts: speed (yd/s) and actionS (seconds per action), default Tuning's; startSeconds
-- (the trip to the zone, added to the time). The first leg counts only from a player standing on
-- the first step's map; any other way there is startSeconds. A turn-in pays XP.estimate at the
-- level reached by then, so a level-up lowers what the grey quests after it pay.
-- opts.killShare (the forecast's): each quest XP point brings that many more from the creatures on
-- the way.
function Estimate.replay(db, state, actions, opts)
  opts = opts or {}
  local RI, need = ns.RouteImprove, ns.Tuning.XP_TO_LEVEL
  local cap = #need + 1
  local per = RI.actionSeconds(opts)
  local kill = 1 + (opts.killShare or 0)
  local seconds, xp = opts.startSeconds or 0, 0
  local level, into = state.level, state.xp or 0
  local size = state.xpMax or need[level]
  local pos = (state.mapID and state.x and state.y) and { state.mapID, state.x, state.y } or nil
  for _, s in ipairs(actions) do
    if pos and pos[1] == s.mapID then seconds = seconds + RI.legSeconds(db, pos, s, opts) end
    pos = { s.mapID, s.x, s.y }
    for _, a in ipairs(s.actions or {}) do
      seconds = seconds + per
      local id = a[1] or a.questID
      local q = (a[2] or a.kind) == "turnin" and level < cap and db:quest(id) or nil
      if q then
        local gain = (ns.XP.estimate(q, level, state.recordedXP) or 0) * kill
        xp, into = xp + gain, into + gain
        while level < cap and size and into >= size do
          into = into - size
          level = level + 1
          size = need[level]
        end
        if level >= cap then xp, into = xp - into, 0 end
      end
    end
  end
  if level >= cap or not size then return seconds, xp, level, 0 end
  return seconds, xp, level, into / size
end

-- The seconds a timed quest needs (1.1.0): `steps` (a plan's, in order) replayed from the player's
-- position up to the last one with an action of questID left, only the actions not done counted
-- (done(a): a step action). nil when none of its actions is left in them.
function Estimate.timedNeed(db, state, steps, questID, done)
  local last
  for i, s in ipairs(steps) do
    for _, a in ipairs(s.actions or {}) do
      if a[1] == questID and not done(a) then last = i end
    end
  end
  if not last then return nil end
  local open = {}
  for i = 1, last do
    local s, actions = steps[i], {}
    for _, a in ipairs(s.actions or {}) do
      if not done(a) then actions[#actions + 1] = a end
    end
    if actions[1] then open[#open + 1] = { mapID = s.mapID, x = s.x, y = s.y, actions = actions } end
  end
  return (Estimate.replay(db, state, open))
end

-- A zone's estimate: opts.steps (the guide's current plan) replayed, else the greedy route
-- (Route.forZone without the optimizer, so it is cheap; opts.dungeonKey as the route's). Results
-- as replay's.
function Estimate.zone(db, state, mapID, candidates, opts)
  local steps = opts and opts.steps
    or ns.Route.forZone(db, state, mapID, candidates, { improve = false, dungeonKey = opts and opts.dungeonKey })
  return Estimate.replay(db, state, steps, opts)
end

-- The solo XP of a full clear for a player at `level`: the data's killXP (a table by player level)
-- or its mob list ({ mobLevel, count, elite } rows). nil when the dungeon has neither.
local function clearXP(d, level)
  if d.killXP then return d.killXP[level] or 0 end
  if not d.mobs then return nil end
  local sum = 0
  for _, m in ipairs(d.mobs) do sum = sum + (m[2] or 1) * Estimate.killXP(m[1], level, m[3]) end
  return sum
end

-- A dungeon's estimate: its typical run seconds, then the XP: questXP, the turn-ins of its quests
-- the player has or can take as the dungeon card counts them (Dungeons.recommend's xp: the other
-- side's quests and the done ones are not theirs; none without), plus DUNGEON_KILL_SHARE of the
-- full clear's kill XP as a member of a group of 5 gets it (Tuning.DUNGEON_PARTY_SHARE); and the
-- level reached. nil when the data has no run time, or neither quests nor kills to pay.
function Estimate.dungeon(db, state, dungeonKey, questXP)
  local d = db:dungeon(dungeonKey)
  if not d or not d.run then return nil end
  local kills = clearXP(d, state.level)
  questXP = tonumber(questXP) or 0
  if not kills and questXP <= 0 then return nil end
  local xp = questXP + math.floor(ns.Tuning.DUNGEON_KILL_SHARE * ns.Tuning.DUNGEON_PARTY_SHARE * (kills or 0) + 0.5)
  local level, frac = levelAfter(state, xp)
  return d.run, xp, level, frac
end
