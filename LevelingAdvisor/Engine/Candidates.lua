local _, ns = ...

-- Builds the candidate quest list: every eligible or soon quest that is not skipped
-- (Candidates.skipped: repeatables, plain escorts) plus every
-- logged quest the DB knows, except an ignored one (0.9.1: ignoring a quest of the log, as
-- "Skip this step" does, takes its objectives and turn-in out of the route too; the Turn-in
-- route reads the log itself and still hands it in). Entries: { quest, status, baseStatus,
-- fit, xp }, by quest ID.
--   fit: the quest's difficulty colour for the player (Difficulty.color with
--        the player's real grey level): yellow, green, orange, red or grey.
--   status: the Eligibility status (eligible, soon) or the log state
--        (progress, complete), except that a quest too high for now is
--        "later": an eligible quest that is orange (or red), every soon quest
--        and an in-progress quest that is orange or red. A complete quest is
--        never later (it stays a turn-in at any level). An orange quest with
--        nothing to fight (noFight, 1.3.1) is not later: it is recommended like
--        a yellow one.
--   baseStatus: the status before the level-fit rule.
local Candidates = {}
ns.Candidates = Candidates

local FITTING = { yellow = true, green = true }
local EMPTY = {}

-- Elite, or for a group of two or more (Route and ZoneScore use it too).
local function isGroupQuest(q)
  return q.elite or (q.groupSize or 0) >= 2
end
Candidates.isGroupQuest = isGroupQuest

-- The quest's difficulty colour for the player.
function Candidates.fitOf(quest, state)
  return ns.Difficulty.color(quest.level, state.level, state.greyAtOrBelow)
end

-- Yellow and green: the colours the engine recommends.
function Candidates.fits(fit)
  return FITTING[fit] == true
end

-- Whether a quest has nothing to fight (1.3.1, the owner: "ako se radi o ubijanju higher lvl
-- mobova, onda se taj quest ne preporuci jednako kao i pokupljanje predmeta s poda"): it has
-- objective data and every objective is an object to use (kind 2) or an item found in objects
-- (kind 3 from objects, fromKind 2). An NPC objective (a kill, or a talk the data cannot tell
-- from one), an item that drops from creatures or has no known source, an event, or no objective
-- data at all: a fight may be in it.
function Candidates.noFight(quest)
  local objectives = type(quest) == "table" and quest.objectives or nil
  if type(objectives) ~= "table" or #objectives == 0 then return false end
  for _, o in ipairs(objectives) do
    if not (o.kind == 2 or (o.kind == 3 and o.fromKind == 2)) then return false end
  end
  return true
end

-- Whether quest q of colour `fit` is one the engine recommends: yellow or green, or orange with
-- nothing to fight (1.3.1). Red and grey never.
local function fitsQuest(fit, q)
  return FITTING[fit] == true or (fit == "orange" and Candidates.noFight(q))
end
Candidates.fitsQuest = fitsQuest

local function isLater(status, fit, q)
  if status == "soon" then return true end
  if status == "eligible" or status == "progress" then
    return fit == "red" or (fit == "orange" and not Candidates.noFight(q))
  end
  return false
end

-- Whether the engine may recommend the candidate (sections other than Later,
-- zone scores, routes, dungeon pickups): an eligible or in-progress quest of a
-- fitting colour (fitsQuest: an orange one with nothing to fight too), or a complete
-- quest (a turn-in, at any colour). A grey quest in the log is neither recommended nor later.
function Candidates.recommendable(c)
  if c.status == "complete" then return true end
  if c.status == "eligible" or c.status == "progress" then return fitsQuest(c.fit, c.quest) end
  return false
end

-- An escort (the data's flag, pipeline/escorts.py) without a rare reward (an item of blue quality
-- or better).
local function plainEscort(q)
  return q.escort and not q.rareReward
end

-- Whether quest q is never recommended (1.7.0, the owner: "to su repeatable questovi i ne treba ih
-- raditi", "escort questovi se preskacu osim ako nemaju znacajnu nagradu"): not offered by the
-- sections, the routes, Later or as a chain follow-up. One already in the log keeps its handling.
--   * a repeatable quest without XP in the data (the owner, 2026-12-09: "repeatable quest could
--     yield XP first time - so if 0xp then def skip"): one with XP is recommended like any quest;
--   * an escort without a rare reward;
--   * a quest that only leads to such escorts (Lost! to A Little Help From My Friends): it has
--     nothing to do but find its turn-in NPC, and every quest that needs it is such an escort
--     given by that NPC;
--   * a quest that starts from an item more than RANDOM_DROP_SOURCES kinds of creature or object
--     drop (1.9.0): a rare drop of a whole area, never worth hunting for. The optimised route
--     (Engine/Guided.lua) follows its own steps and takes it where its guide does.
--   * a quest of the cities (1.9.1, the owner: "questove u gradovima ... nitko nece raditi, waste
--     of time"): given in a capital, handed in in a capital, with nothing to do outside one. A
--     quest of the player's class and a dungeon's quest are kept; one a city gives that leads out
--     into a zone is a quest of that zone.
local RANDOM_DROP_SOURCES = 3
local function inCity(db, place)
  local z = type(place) == "table" and place.mapID and db:zone(place.mapID)
  return z ~= nil and z ~= false and z.kind == "city"
end
Candidates.inCity = inCity
local function cityErrand(db, q)
  if q.dungeonQuest or (q.classMask or 0) ~= 0 then return false end
  if not (inCity(db, q.giver) and inCity(db, q.turnIn or q.giver)) then return false end
  for _, p in ipairs(q.points or EMPTY) do
    if not inCity(db, p) then return false end
  end
  return true
end
function Candidates.skipped(db, q)
  if (q.repeatable and (q.xp or 0) <= 0) or plainEscort(q) or cityErrand(db, q) then return true end
  local giver = q.giver
  if type(giver) == "table" and giver.kind == 3 and (giver.sources or 0) > RANDOM_DROP_SOURCES then return true end
  local turnIn = q.turnIn
  if not (turnIn and turnIn.id) or (q.points and q.points[1]) or (q.objectives and q.objectives[1]) then
    return false
  end
  -- without Engine/Unlock.lua (an update and /reload only) no lead-in is known
  local followers = ns.Unlock and ns.Unlock.followers and ns.Unlock.followers(db, q.id) or EMPTY
  for _, id in ipairs(followers) do
    local f = db:quest(id)
    if not (f and plainEscort(f) and f.giver and f.giver.id == turnIn.id) then return false end
  end
  return followers[1] ~= nil
end

-- Whether a quest is picked up, done and handed in on one map: its giver, its turn-in and every
-- objective place.
local function oneMap(q)
  local g, t = q.giver, q.turnIn or q.giver
  if not (type(g) == "table" and type(t) == "table" and g.mapID and g.mapID == t.mapID) then return false end
  for _, p in ipairs(q.points or EMPTY) do
    if p.mapID ~= g.mapID then return false end
  end
  return true
end

Candidates.oneMap = oneMap

-- While the optimised route waits for a level (Guided.filling, 1.9.0) the candidates fill the
-- gap: none of the route's own quests is taken, none that leads to another zone (a delivery
-- across the world would sit in the log long after the route went on) unless nothing else is
-- left (fill.wide), none a city gives (1.9.1: the gap is filled in the zones, never by a trip to
-- a capital), and none at all while it is closing.
function Candidates.build(db, state)
  local out = {}
  local fill = ns.Guided and ns.Guided.filling and ns.Guided.filling(db, state) or nil
  local eliteOff = state.settings and state.settings.elite == false
  local grey, ceiling = ns.Eligibility.levelWindow(state)
  local ignored = type(state.ignored) == "table" and state.ignored or EMPTY
  for _, id in ipairs(db:questIDs()) do
    local status = not ignored[id] and ns.Eligibility.logState(state, id)
    local level = db:questLevel(id)
    -- only a quest in the log, or in the level window that the raw record does not already rule
    -- out, is decoded (Eligibility would drop the rest, an ignored quest among them)
    if status or (level and level > grey and level <= ceiling
        and ns.Eligibility.mayPass(db, id, state)) then
      local quest = db:quest(id)
      if not status then
        status = ns.Eligibility.check(db, quest, state)
        if status and ((eliteOff and isGroupQuest(quest) and not quest.dungeonQuest)
            or Candidates.skipped(db, quest) or (fill and (fill.closed or fill.skip[id] or inCity(db, quest.giver) or not (fill.wide or oneMap(quest))))) then
          status = nil
        end
      end
      if status then
        local fit = Candidates.fitOf(quest, state)
        out[#out + 1] = {
          quest = quest, status = isLater(status, fit, quest) and "later" or status, baseStatus = status,
          fit = fit, xp = ns.XP.estimate(quest, state.level, state.recordedXP),
        }
      end
    end
  end
  return out
end
