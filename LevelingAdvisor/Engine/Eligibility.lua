local _, ns = ...

-- Decides whether the player can take a quest. When data is missing or in
-- doubt, the quest is excluded.
-- Check order: completed, in-log, ignored, no-data, faction, race, class,
-- exclusive, unavailable, breadcrumb, prereq, level, max-level, too-high, grey.
local Eligibility = {}
ns.Eligibility = Eligibility

local EMPTY = {}
local STATE_FACTION = { Alliance = 1, Horde = 2 }
-- The data's faction id by the player state's faction (shared with Unlock, Travel,
-- ZoneScore and Dungeons).
Eligibility.FACTION_ID = STATE_FACTION

-- True when a record's faction id `f` belongs to the other side: 1 or 2 and not
-- the player's. 3 (both) and nil (any) are never "other"; with an unknown player
-- faction (factionID nil) every 1 or 2 is.
function Eligibility.otherFaction(f, factionID)
  return (f == 1 or f == 2) and f ~= factionID
end

-- Plain-arithmetic bit test; stateMask is a single bit. nil mask = any.
local function maskAllows(mask, stateMask)
  if mask == nil then return true end
  if stateMask == nil or stateMask <= 0 then return false end
  return math.floor(mask / stateMask) % 2 == 1
end
Eligibility.maskAllows = maskAllows

function Eligibility.logState(state, id)
  local entry = state.log and state.log[id]
  if not entry then return nil end
  return entry.complete and "complete" or "progress"
end

-- Whether objective `index` (the quest's objective index in the data: data field 26, the
-- index field 13 points carry) of a quest in the log is done: the quest is complete, or the
-- log's per-objective progress (the log entry's `objectives`) says that objective is finished.
-- Without an index, or without that progress, only the whole quest counts.
function Eligibility.objectiveDone(state, id, index)
  local entry = state.log and state.log[id]
  if type(entry) ~= "table" then return false end
  if entry.complete then return true end
  local objectives = index ~= nil and entry.objectives
  local o = type(objectives) == "table" and objectives[index]
  return type(o) == "table" and o.finished == true
end

local function done(state, id)
  return (state.completed and state.completed[id]) or Eligibility.logState(state, id) ~= nil
end

-- The levels a quest can be offered at: above the player's grey level (the game's, else the
-- formula's) and at most MAX_LEVELS_ABOVE above the player. Returns grey, ceiling; a quest
-- in the log is exempt.
function Eligibility.levelWindow(state)
  return state.greyAtOrBelow or ns.Difficulty.greyAtOrBelow(state.level),
    state.level + ns.Tuning.MAX_LEVELS_ABOVE
end

-- The first of "faction", "race", "class" a quest's raw gate fails for the player, else nil. `faction`
-- is the data's faction id (3: both); an unknown faction, either side's, fails. Shared by `check`
-- (which names the reason) and `mayPass`.
local function gateFailure(state, faction, raceMask, classMask)
  local f = STATE_FACTION[state.faction]
  if f == nil or faction == nil or (faction ~= 3 and faction ~= f) then return "faction" end
  if not maskAllows(raceMask, state.raceMask) then return "race" end
  if not maskAllows(classMask, state.classMask) then return "class" end
end

-- Whether a quest's prerequisites ({ all, any }, or nil: none) are done: every one of `all` and,
-- when `any` is not empty, at least one of it.
local function prereqsMet(prereq, completed)
  if not prereq then return true end
  for _, p in ipairs(prereq.all or EMPTY) do
    if not completed[p] then return false end
  end
  local any = prereq.any or EMPTY
  if #any == 0 then return true end
  for _, p in ipairs(any) do
    if completed[p] then return true end
  end
  return false
end

-- Whether `check` can pass quest `id` at all: false when the raw record (`db:gate`) already rules it
-- out by what `check` tests first (completed, ignored, faction, race, class, a prerequisite not
-- done), so the quest need not be decoded; true otherwise (the full `check` decides).
function Eligibility.mayPass(db, id, state)
  local completed = state.completed or EMPTY
  if completed[id] or (state.ignored and state.ignored[id]) then return false end
  local faction, raceMask, classMask, prereq = db:gate(id)
  return gateFailure(state, faction, raceMask, classMask) == nil and prereqsMet(prereq, completed)
end

function Eligibility.check(db, quest, state)
  local id = quest.id
  local completed = state.completed or EMPTY
  if completed[id] then return nil, "completed" end
  if Eligibility.logState(state, id) then return nil, "in-log" end
  if state.ignored and state.ignored[id] then return nil, "ignored" end

  if quest.faction == nil or quest.requiredLevel == nil or quest.level == nil
      or quest.giver == nil or quest.giver.mapID == nil then
    return nil, "no-data"
  end

  local failure = gateFailure(state, quest.faction, quest.raceMask, quest.classMask)
  if failure then return nil, failure end

  for _, other in ipairs(quest.exclusiveTo or {}) do
    if done(state, other) then return nil, "exclusive" end
  end
  -- unavailableAfter (QuestieDB availableUntilCompleted / disabledByQuest): one-way, so Route's
  -- mutual-exclusion pruning never reads it; done or in the log ends the quest
  for _, other in ipairs(quest.unavailableAfter or {}) do
    if done(state, other) then return nil, "unavailable" end
  end
  if quest.breadcrumbOf and done(state, quest.breadcrumbOf) then
    return nil, "breadcrumb"
  end

  if not prereqsMet(quest.prereq, completed) then return nil, "prereq" end

  if quest.requiredLevel > state.level + ns.Tuning.SOON_LEVELS then return nil, "level" end

  if quest.requiredMaxLevel and state.level > quest.requiredMaxLevel then
    return nil, "max-level"
  end

  -- ceiling: Classic has quests 10+ levels above their required level, and Forever's book
  -- turn-ins are r1/q45; never offer one the player is far too low for
  local grey, ceiling = Eligibility.levelWindow(state)
  if quest.level > ceiling then return nil, "too-high" end
  if quest.level <= grey then return nil, "grey" end

  if quest.requiredLevel > state.level then return "soon" end
  return "eligible"
end
