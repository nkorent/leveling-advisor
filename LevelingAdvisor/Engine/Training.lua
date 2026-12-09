local _, ns = ...

-- Class training (1.8.0): when the character has new skills to learn and which trainer is on the
-- way. Pure: no WoW globals. The trainers are the data's (DB:trainers, Data/Trainers.lua).
--   * New skills come at every Tuning.TRAIN_EVERY_LEVELS levels from TRAIN_FIRST_LEVEL (Classic:
--     4, 6, 8 ...). state.trained is the level the character last stood at a class trainer of
--     theirs (Core/Advisor.lua keeps it for the character; a character seen for the first time
--     counts as trained at their level). Training is due once a training level above it is reached.
--   * The stop: while training is due, a trainer the character passes anyway is visited first: one
--     in the city they stand in, or within TRAIN_NEAR_YARDS in any other zone; once
--     TRAIN_OVERDUE_LEVELS levels of skills wait, any trainer in the zone they stand in.
local Training = {}
ns.Training = Training

local FACTION = { Alliance = 1, Horde = 2 }

-- The newest training level the character has reached and not trained at, or nil.
function Training.due(state)
  local T = ns.Tuning
  local level, trained = state.level, state.trained
  if type(level) ~= "number" or type(trained) ~= "number" or level < T.TRAIN_FIRST_LEVEL then return nil end
  local newest = level - (level - T.TRAIN_FIRST_LEVEL) % T.TRAIN_EVERY_LEVELS
  if newest <= trained then return nil end
  return newest
end

-- The character's trainers: their class's, of their faction or of both.
local function own(db, state)
  local side, out = FACTION[state.faction], {}
  for _, t in ipairs(db:trainers(state.classFile)) do
    if t.faction == 3 or t.faction == side then out[#out + 1] = t end
  end
  return out
end

-- Whether npcID is one of the character's trainers.
function Training.isTrainer(db, state, npcID)
  for _, t in ipairs(own(db, state)) do
    if t.id == npcID then return true end
  end
  return false
end

-- The character's trainer nearest to where they stand, on their continent: trainer, yards; nil
-- with none there or without a position.
function Training.nearest(db, state)
  if not (state.mapID and state.x and state.y) then return nil end
  local here = { state.mapID, state.x, state.y }
  local best, bestYards
  for _, t in ipairs(own(db, state)) do
    local yards = ns.Geo.distance(db, here, { t.mapID, t.x, t.y })
    if yards and (bestYards == nil or yards < bestYards) then best, bestYards = t, yards end
  end
  return best, bestYards
end

-- The trainer to visit now (the rule above) and the training level due, or nil.
function Training.stop(db, state)
  local due = Training.due(state)
  if not due then return nil end
  local t, yards = Training.nearest(db, state)
  if not (t and t.mapID == state.mapID) then return nil end
  local T = ns.Tuning
  local zone = db:zone(state.mapID)
  local city = type(zone) == "table" and zone.kind == "city"
  if city or yards <= T.TRAIN_NEAR_YARDS or due - state.trained >= T.TRAIN_OVERDUE_LEVELS then return t, due end
  return nil
end
