local _, ns = ...

-- Builds the candidate quest list: every eligible or soon quest plus every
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
--        never later (it stays a turn-in at any level).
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

local function isLater(status, fit)
  if status == "soon" then return true end
  if status == "eligible" or status == "progress" then return fit == "orange" or fit == "red" end
  return false
end

-- Whether the engine may recommend the candidate (sections other than Later,
-- zone scores, routes, dungeon pickups): an eligible or in-progress quest of a
-- fitting colour, or a complete quest (a turn-in, at any colour). A grey quest
-- in the log is neither recommended nor later.
function Candidates.recommendable(c)
  if c.status == "complete" then return true end
  if c.status == "eligible" or c.status == "progress" then return FITTING[c.fit] == true end
  return false
end

function Candidates.build(db, state)
  local out = {}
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
        if status and eliteOff and isGroupQuest(quest) and not quest.dungeonQuest then
          status = nil
        end
      end
      if status then
        local fit = Candidates.fitOf(quest, state)
        out[#out + 1] = {
          quest = quest, status = isLater(status, fit) and "later" or status, baseStatus = status,
          fit = fit, xp = ns.XP.estimate(quest, state.level, state.recordedXP),
        }
      end
    end
  end
  return out
end
