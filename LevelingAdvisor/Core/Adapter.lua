local _, ns = ...

-- Turns WoW API calls into the player state (PlayerState). The pure engine only ever
-- sees the table built here.
local Adapter = {}
ns.Adapter = Adapter

local call = ns.Util.call

local function maskOf(id)
  if type(id) ~= "number" or id < 1 then return nil end
  return 2 ^ (id - 1)
end

-- Forever ChrRaces 1.60.1 race bits (QuestieDB constants.raceMaskById): races 1..9 are
-- 2^(id-1); High Order Skyborne (95) is 2^32 and Windshaper Skyborne (96) 2^33, not 2^(id-1).
-- Masks up to 2^34 are exact in Lua doubles; only plain arithmetic is used on them.
local SKYBORNE_RACE_BITS = { [95] = 2 ^ 32, [96] = 2 ^ 33 }

local function raceMaskOf(id)
  return SKYBORNE_RACE_BITS[id] or maskOf(id)
end

local function copySet(t)
  local out = {}
  if type(t) == "table" then
    for k, v in pairs(t) do out[k] = v end
  end
  return out
end

-- Per-objective progress of a quest in the log (the player state's log entry `objectives`):
-- { [index] = { have, need, finished } } by the data's objective index (data field 26),
-- each objective found in the client's list (C_QuestLog.GetQuestObjectives) the way the task
-- box and the tooltips find it, but strictly (QuestInfo.liveProgressStrict: by name, else off
-- enUS by position when its live type is unique in the list), since the route acts on it.
-- nil when none is found, or without the list, the data's objectives or the matcher (a file
-- missing until the client restarts). only (optional): that objective's index alone.
function Adapter.objectiveProgress(objectives, live, only)
  local QI = ns.UI and ns.UI.QuestInfo
  local find = type(QI) == "table" and QI.liveProgressStrict or nil
  if type(find) ~= "function" or type(live) ~= "table" or type(objectives) ~= "table" then return nil end
  local out
  for _, o in ipairs(objectives) do
    if type(o) == "table" and o.index ~= nil and (only == nil or o.index == only) then
      local p = call(find, live, o.name, nil, o, objectives)
      if type(p) == "table" then
        out = out or {}
        out[o.index] = { have = p.have, need = p.need, finished = p.done == true }
      end
    end
  end
  return out
end

-- The log entries (copied), each with its per-objective progress when the client lists
-- the quest's objectives and the data knows them (questDB: the quest DB, questDB:quest).
local function logOf(api, questDB)
  local log = copySet(api.logEntries())
  if type(api.objectives) ~= "function" then return log end
  for id, entry in pairs(log) do
    local q = type(entry) == "table" and ns.Util.method(questDB, "quest", id) or nil
    local objectives = type(q) == "table" and Adapter.objectiveProgress(q.objectives, call(api.objectives, id))
    if objectives then
      local copy = copySet(entry)
      copy.objectives = objectives
      log[id] = copy
    end
  end
  return log
end

-- Returns a NEW PlayerState table on every call (Engine.route reuses
-- candidates only for the same state table plus fingerprint). saved: the account's saved
-- variables (LevelingAdvisorDB), chardb the character's; questDB (optional): the quest DB, for
-- the per-objective progress of the log.
function Adapter.snapshot(api, saved, chardb, questDB)
  local faction = api.faction()
  if faction ~= "Alliance" and faction ~= "Horde" then faction = nil end

  local raceID = api.race()
  local classFile, classID = api.class()

  local mapID = api.mapID()
  local x, y
  if mapID then
    local px, py = api.position(mapID)
    if px and py then
      x = ns.Util.round1(px * 100)
      y = ns.Util.round1(py * 100)
    end
  end

  local completed = {}
  local list = api.completed()
  if type(list) == "table" then
    for i = 1, #list do completed[list[i]] = true end
  end

  return {
    faction = faction,
    raceMask = raceMaskOf(raceID),
    classMask = maskOf(classID),
    classFile = classFile,
    level = api.level(),
    xp = api.xp(),
    xpMax = api.xpMax(),
    mapID = mapID,
    x = x,
    y = y,
    greyAtOrBelow = api.greyAtOrBelow(),
    completed = completed,
    log = logOf(api, questDB),
    ignored = copySet(chardb and chardb.ignored),
    recordedXP = saved and saved.recorder and saved.recorder.xp,
    settings = ns.Settings.forEngine(),
  }
end

-- level - range - 1, then each log sample corrects it: a trivial quest raises
-- the level to its own, a non-trivial one lowers it below its own.
function Adapter.greyLevel(level, range, samples)
  if type(level) ~= "number" or type(range) ~= "number" or range <= 0 then return nil end
  local g = level - range - 1
  for _, s in ipairs(samples or {}) do
    if type(s.level) == "number" then
      if s.trivial == true then g = math.max(g, s.level)
      elseif s.trivial == false then g = math.min(g, s.level - 1) end
    end
  end
  return g
end

-- The visible quests of the log (no headers, no hidden): their info tables, in log order.
local function logQuests()
  local list = {}
  local n = C_QuestLog.GetNumQuestLogEntries() or 0
  for i = 1, n do
    local info = C_QuestLog.GetInfo(i)
    if info and not info.isHeader and not info.isHidden and info.questID then list[#list + 1] = info end
  end
  return list
end

-- Fail-soft wrappers around the live WoW API. Globals are looked up at call
-- time so missing APIs just yield nil. One api serves one snapshot (Advisor.compute makes
-- a new one each time): the quest log is walked once for it, on first use, and both
-- logEntries and greyAtOrBelow read that walk.
function Adapter.realApi()
  local api = {}
  local walk -- the visible log quests, or false when the walk failed; nil until walked

  -- The visible log quests, read once; nil when the log could not be read.
  local function quests()
    if walk == nil then
      local ok, list = pcall(logQuests)
      walk = ok and list or false
    end
    return walk or nil
  end

  function api.faction() return call(function() return UnitFactionGroup("player") end) end
  function api.race()
    return call(function() local _, _, id = UnitRace("player"); return id end)
  end
  function api.class()
    return call(function() local _, file, id = UnitClass("player"); return file, id end)
  end
  function api.level() return call(function() return UnitLevel("player") end) end
  function api.xp() return call(function() return UnitXP("player") end) end
  function api.xpMax() return call(function() return UnitXPMax("player") end) end
  function api.mapID() return call(function() return C_Map.GetBestMapForUnit("player") end) end

  function api.position(mapID)
    return call(function()
      local pos = C_Map.GetPlayerMapPosition(mapID, "player")
      if not pos then return nil end
      return pos:GetXY()
    end)
  end

  function api.completed()
    local list = call(function() return C_QuestLog.GetAllCompletedQuestIDs() end)
    if type(list) ~= "table" then return {} end
    return list
  end

  function api.logEntries()
    local list = quests()
    if not list then return {} end
    local ok, out = pcall(function()
      local log = {}
      for _, info in ipairs(list) do
        local complete
        if C_QuestLog.IsComplete then
          complete = C_QuestLog.IsComplete(info.questID)
        else
          complete = info.isComplete
        end
        log[info.questID] = { complete = complete and true or false }
      end
      return log
    end)
    if ok and type(out) == "table" then return out end
    return {}
  end

  -- The client's objective list of a quest in the log, or nil.
  function api.objectives(questID)
    local list = call(function() return C_QuestLog.GetQuestObjectives(questID) end)
    return type(list) == "table" and list or nil
  end

  -- Quest level at or below which a quest is grey: the client's trivial range,
  -- corrected by IsQuestTrivial for the quests in the log (as checked in game).
  function api.greyAtOrBelow()
    local level = call(function() return UnitLevel("player") end)
    local range = call(function() return UnitQuestTrivialLevelRange("player") end)
    local list = quests() or {}
    local ok, samples = pcall(function()
      local out = {}
      for _, info in ipairs(list) do
        local trivial
        if C_QuestLog.IsQuestTrivial then trivial = C_QuestLog.IsQuestTrivial(info.questID) end
        out[#out + 1] = { level = info.level, trivial = trivial }
      end
      return out
    end)
    return Adapter.greyLevel(level, range, ok and samples or {})
  end

  return api
end
