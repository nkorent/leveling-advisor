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

-- The fields of a live objective that are read, compared or matched (C_QuestLog.GetQuestObjectives).
local OBJECTIVE_FIELDS = { "text", "type", "numFulfilled", "numRequired", "finished" }

-- Whether a live objective entry has no secret field (a non-table entry is left to its readers).
local function readableEntry(e)
  local isSecret = ns.Util.isSecret
  if type(e) ~= "table" then return not isSecret(e) end
  if isSecret(e) then return false end
  for i = 1, #OBJECTIVE_FIELDS do
    if isSecret(e[OBJECTIVE_FIELDS[i]]) then return false end
  end
  return true
end

-- The client's objective list of a quest (C_QuestLog.GetQuestObjectives: entries { text, type,
-- finished, numFulfilled, numRequired }), or nil: no API, an error, or a secret list. Every read
-- of it goes through here (the task box, the guide, the route's progress), so the matchers never
-- compare or index a secret value. An entry with a secret field is replaced by an empty one: the
-- others keep their places (the matchers count the list's entries and their positions). The
-- client's list itself is returned when all of it is readable, and never changed.
function Adapter.liveObjectives(questID)
  local Q = C_QuestLog
  if type(Q) ~= "table" then return nil end
  local list = ns.Util.readable(call(Q.GetQuestObjectives, questID))
  if type(list) ~= "table" then return nil end
  local out
  for i = 1, #list do
    if not readableEntry(list[i]) then
      if not out then
        out = {}
        for j = 1, i - 1 do out[j] = list[j] end
      end
      out[i] = {}
    elseif out then
      out[i] = list[i]
    end
  end
  return out or list
end

-- The matcher the route's per-objective progress finds a live objective with: the task box's
-- strict one, which UI/QuestInfo.lua gives (Adapter.useObjectiveMatcher), so Core reads no UI
-- module.
local objectiveMatcher

-- fn(list, name, wantType, objective, objectives) -> { have, need, done } | nil, the live entry.
function Adapter.useObjectiveMatcher(fn)
  objectiveMatcher = fn
end

-- Per-objective progress of a quest in the log (the player state's log entry `objectives`):
-- { [index] = { have, need, finished } } by the data's objective index (data field 26),
-- each objective found in the client's list (C_QuestLog.GetQuestObjectives) the way the task
-- box and the tooltips find it, but strictly (the matcher: by name, else off
-- enUS by position when its live type is unique in the list), since the route acts on it.
-- nil when none is found, or without the list, the data's objectives or the matcher (a file
-- missing until the client restarts). only (optional): that objective's index alone.
function Adapter.objectiveProgress(objectives, live, only)
  local find = objectiveMatcher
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

-- A talk-to quest (a breadcrumb, a delivery: 0.9.0): nothing to do before its turn-in. Our data
-- has no objective (field 26) and no objective point (field 13), and the client's objective list
-- (`live`, C_QuestLog.GetQuestObjectives) is readable and empty. Without that list (no API, an
-- error, a secret value) it is not one. The client's list guards the quests our data knows nothing
-- of: an exploration or a kill the client lists as an objective.
local function talkTo(q, live)
  if type(q.objectives) ~= "table" or type(q.points) ~= "table" or #q.objectives > 0 or #q.points > 0 then
    return false
  end
  live = ns.Util.readable(live)
  return type(live) == "table" and next(live) == nil
end

-- The log entries (copied), each with its per-objective progress when the client lists
-- the quest's objectives and the data knows them (questDB: the quest DB, questDB:quest). A
-- talk-to quest the client does not flag complete is complete (talkTo): ready to turn in.
local function logOf(api, questDB)
  local log = copySet(api.logEntries())
  if type(api.objectives) ~= "function" then return log end
  for id, entry in pairs(log) do
    local q = type(entry) == "table" and ns.Util.method(questDB, "quest", id) or nil
    if type(q) == "table" then
      local live = call(api.objectives, id)
      local objectives = Adapter.objectiveProgress(q.objectives, live)
      local ready = entry.complete ~= true and talkTo(q, live)
      if objectives or ready then
        local copy = copySet(entry)
        if objectives then copy.objectives = objectives end
        if ready then copy.complete = true end
        log[id] = copy
      end
    end
  end
  return log
end

local MAX_PARENTS = 4 -- map levels walked up from a map the data does not know

-- The player's position on mapID (0-100, to 0.1) -> x, y, or nil when it is not readable.
local function positionOn(api, mapID)
  local readableNumber = ns.Util.readableNumber
  local px, py = api.position(mapID)
  px, py = readableNumber(px), readableNumber(py)
  if not (px and py) then return nil end
  return ns.Util.round1(px * 100), ns.Util.round1(py * 100)
end

-- Where the player is -> mapID, x, y (0-100, to 0.1; x and y nil without a readable position,
-- all nil without a map). On a map the data does not know (a cave's, a mine's, a building's or an
-- inn's: questDB:zone has none) it is the spot on the nearest parent map the data knows
-- (api.parent, C_Map.GetMapInfo's parentMapID), so a cave counts as its zone; without one, or
-- without a readable position on it, or without the data (questDB nil), the player's own map.
-- The snapshot and TravelMemory.playerSpot read where the player is with it.
function Adapter.spot(api, questDB)
  local mapID = ns.Util.readableNumber(api.mapID())
  if not mapID then return nil end
  if questDB and type(api.parent) == "function" and ns.Util.method(questDB, "zone", mapID) == nil then
    local id = mapID
    for _ = 1, MAX_PARENTS do
      id = api.parent(id)
      if not id then break end
      if ns.Util.method(questDB, "zone", id) ~= nil then
        local x, y = positionOn(api, id)
        if x then return id, x, y end
      end
    end
  end
  return mapID, positionOn(api, mapID)
end

-- Returns a NEW PlayerState table on every call (Engine.route reuses
-- candidates only for the same state table plus fingerprint). saved: the account's saved
-- variables (LevelingAdvisorDB), chardb the character's; questDB (optional): the quest DB, for
-- the per-objective progress of the log and for the map a sub-map counts as (Adapter.spot).
function Adapter.snapshot(api, saved, chardb, questDB)
  local faction = api.faction()
  if faction ~= "Alliance" and faction ~= "Horde" then faction = nil end

  local raceID = api.race()
  local classFile, classID = api.class()

  local mapID, x, y = Adapter.spot(api, questDB)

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

-- Whether quest questID is in the client's quest log now: true or false; nil when the client
-- cannot tell (no API, an error, a secret value). IsOnQuest first: it also sees a quest under a
-- collapsed header; else GetLogIndexForQuestID.
function Adapter.inLog(questID)
  local Q = C_QuestLog
  if type(Q) ~= "table" then return nil end
  local onQuest = type(Q.IsOnQuest) == "function"
  local fn = onQuest and Q.IsOnQuest or Q.GetLogIndexForQuestID
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, questID)
  if not ok or ns.Util.isSecret(v) then return nil end
  if onQuest then return v == true end
  return type(v) == "number" and v > 0
end

-- Abandons a quest of the log without a confirmation popup, the way the client's own abandon
-- button does: select it, set it as the one to abandon, abandon it, then restore the old
-- selection. Returns true when the calls ran; false, with nothing changed, when an API is missing
-- or a call errors (the old selection is restored either way). The second result is the list of
-- item IDs the game says it removes itself (GetAbandonQuestItems, read once the quest is set to be
-- abandoned and before it is), or nil without the API, on its error or for a secret value.
function Adapter.abandonQuest(questID)
  local Q = C_QuestLog
  if type(Q) ~= "table" or type(questID) ~= "number" then return false end
  if type(Q.SetSelectedQuest) ~= "function" or type(Q.SetAbandonQuest) ~= "function"
    or type(Q.AbandonQuest) ~= "function" then
    return false
  end
  local old = ns.Util.readableNumber(call(Q.GetSelectedQuest))
  local items
  local ok = pcall(function()
    Q.SetSelectedQuest(questID)
    Q.SetAbandonQuest()
    items = ns.Util.readable(call(Q.GetAbandonQuestItems))
    Q.AbandonQuest()
  end)
  if old and old > 0 then call(Q.SetSelectedQuest, old) end
  return ok, ok and type(items) == "table" and items or nil
end

local BAGS = { 0, 1, 2, 3, 4 } -- the backpack and the four bag slots

-- The bag items among itemIDs (a list of item IDs): { { itemID, bag, slot, count }, ... } in bag
-- and slot order. A slot whose item ID or count the client does not give readably is skipped, and
-- so is a bag that errors.
function Adapter.questItemsInBags(itemIDs)
  local out = {}
  local C = C_Container
  if type(C) ~= "table" or type(itemIDs) ~= "table" or #itemIDs == 0 then return out end
  local want = {}
  for _, id in ipairs(itemIDs) do want[id] = true end
  local readableNumber = ns.Util.readableNumber
  for _, bag in ipairs(BAGS) do
    local n = readableNumber(call(C.GetContainerNumSlots, bag)) or 0
    for slot = 1, n do
      local id = readableNumber(call(C.GetContainerItemID, bag, slot))
      if id and want[id] then
        local info = ns.Util.readable(call(C.GetContainerItemInfo, bag, slot))
        local count = type(info) == "table" and readableNumber(info.stackCount)
        if count then out[#out + 1] = { itemID = id, bag = bag, slot = slot, count = count } end
      end
    end
  end
  return out
end

-- Destroys the item in a bag slot: picks it up and deletes the cursor item (the client's own
-- path for a quest item, with no confirmation). itemID is what the slot must still hold. Refuses
-- (false, the cursor untouched) in combat, with something already on the cursor, without the
-- APIs, or when the slot's item is not itemID or not readable. On an error, or when the item is
-- still on the cursor afterwards, it clears the cursor and returns false.
function Adapter.destroyAt(bag, slot, itemID)
  local C = C_Container
  if type(C) ~= "table" or type(C.PickupContainerItem) ~= "function" or type(DeleteCursorItem) ~= "function" then
    return false
  end
  if ns.Util.inCombat() then return false end
  local cursor = call(GetCursorInfo)
  if cursor ~= nil or ns.Util.isSecret(cursor) then return false end
  local held = ns.Util.readableNumber(call(C.GetContainerItemID, bag, slot))
  if not held or held ~= itemID then return false end
  local ok = pcall(function()
    C.PickupContainerItem(bag, slot)
    DeleteCursorItem()
  end)
  if ok then
    local left = call(GetCursorInfo)
    ok = left == nil and not ns.Util.isSecret(left)
  end
  if not ok then call(ClearCursor) end
  return ok
end

-- An item's class ID (12 is a quest item), or nil: no API, an error, or a secret value.
function Adapter.itemClass(itemID)
  local fn = type(C_Item) == "table" and C_Item.GetItemInfoInstant or GetItemInfoInstant
  return ns.Util.readableNumber(select(6, call(fn, itemID)))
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

-- The quest IDs of the log now (its visible quests, as logQuests reads them; a secret ID is left
-- out), or nil when the log cannot be read.
function Adapter.logQuestIDs()
  local ok, list = pcall(logQuests)
  if not ok then return nil end
  local out = {}
  for _, info in ipairs(list) do
    local id = ns.Util.readableNumber(info.questID)
    if id then out[#out + 1] = id end
  end
  return out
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

  -- mapID's parent map (C_Map.GetMapInfo), or nil; a secret answer is none.
  function api.parent(mapID)
    local info = type(C_Map) == "table" and ns.Util.readable(call(C_Map.GetMapInfo, mapID))
    local parent = type(info) == "table" and ns.Util.readableNumber(info.parentMapID)
    return parent and parent > 0 and parent or nil
  end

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

  -- The client's objective list of a quest in the log, or nil (Adapter.liveObjectives).
  api.objectives = Adapter.liveObjectives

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
