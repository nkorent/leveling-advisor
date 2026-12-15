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
-- An item the quest needs first (o.first, 1.14.1: the remains to bury, a cage's key) is no
-- objective of the client's: it is there when the bags hold it (count: fn(itemID), default
-- Adapter.itemCount), and no longer needed once another objective of the quest has progress
-- (the item is used up there). With the bags unreadable it has no entry.
function Adapter.objectiveProgress(objectives, live, only, count)
  local find = objectiveMatcher
  if type(find) ~= "function" or type(live) ~= "table" or type(objectives) ~= "table" then return nil end
  local out, firsts, used
  for _, o in ipairs(objectives) do
    if type(o) == "table" and o.index ~= nil then
      if o.first then
        firsts = true
      elseif only == nil or o.index == only then
        local p = call(find, live, o.name, nil, o, objectives)
        if type(p) == "table" then
          out = out or {}
          out[o.index] = { have = p.have, need = p.need, finished = p.done == true }
        end
      end
    end
  end
  if not firsts then return out end
  for _, o in ipairs(objectives) do
    if type(o) == "table" and o.first and o.index ~= nil and (only == nil or o.index == only) then
      local have = call(count or Adapter.itemCount, o.id)
      if type(have) == "number" then
        if used == nil then
          used = false
          for _, other in ipairs(objectives) do
            local p = type(other) == "table" and not other.first and call(find, live, other.name, nil, other, objectives)
            if type(p) == "table" and (p.done == true or (tonumber(p.have) or 0) > 0) then used = true; break end
          end
        end
        out = out or {}
        out[o.index] = { have = (have >= 1 or used) and 1 or 0, need = 1, finished = have >= 1 or used }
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

-- Where the game's own map shows the quests of the log on map mapID (C_QuestLog.GetQuestsOnMap:
-- the quest's marker, the middle of its objective's area): { [questID] = { x, y } } in 0-100 to
-- 0.1, or nil: no API, an error, a secret list. An entry with an unreadable field or a place off
-- the map is left out.
function Adapter.questSpots(mapID)
  local Q = C_QuestLog
  if type(Q) ~= "table" or mapID == nil then return nil end
  local list = ns.Util.readable(call(Q.GetQuestsOnMap, mapID))
  if type(list) ~= "table" then return nil end
  local number, out = ns.Util.readableNumber, {}
  for i = 1, #list do
    local e = ns.Util.readable(list[i])
    if type(e) == "table" then
      local id, x, y = number(e.questID), number(e.x), number(e.y)
      if id and x and y and x > 0 and x < 1 and y > 0 and y < 1 then
        out[id] = { math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 }
      end
    end
  end
  return out
end

-- The game's place for the quests of the log the data has none for (1.14.2, the owner's report
-- of Mount Hyjal: the data knows no objective place for half of its quests, so the route could
-- only say "pick up" and "turn in"). A quest in progress whose data has no objective point gets
-- entry.spot = { mapID, x, y }: where the game's map shows it in the quest's zone (api.questSpots,
-- asked once per zone). The route goes there before the turn-in (Route's makeEntry). Without the
-- API, or where the game shows no place, nothing changes.
local function addSpots(log, api, questDB)
  if type(api.questSpots) ~= "function" then return log end
  local byMap = {}
  for id, entry in pairs(log) do
    local q = type(entry) == "table" and entry.complete ~= true and ns.Util.method(questDB, "quest", id) or nil
    if type(q) == "table" and type(q.points) == "table" and #q.points == 0 and q.zone ~= nil and not q.dungeonQuest then
      local spots = byMap[q.zone]
      if spots == nil then
        spots = call(api.questSpots, q.zone) or false
        byMap[q.zone] = spots
      end
      local s = spots and spots[id]
      if type(s) == "table" then
        local copy = copySet(entry)
        copy.spot = { mapID = q.zone, x = s[1], y = s[2] }
        log[id] = copy
      end
    end
  end
  return log
end

-- The log entries (copied), each with its per-objective progress when the client lists
-- the quest's objectives and the data knows them (questDB: the quest DB, questDB:quest). A
-- talk-to quest the client does not flag complete is complete (talkTo): ready to turn in.
-- A quest in progress without a place in the data gets the game's (addSpots).
local function logOf(api, questDB)
  local log = copySet(api.logEntries())
  if type(api.objectives) ~= "function" then return addSpots(log, api, questDB) end
  for id, entry in pairs(log) do
    local q = type(entry) == "table" and ns.Util.method(questDB, "quest", id) or nil
    if type(q) == "table" then
      local live = call(api.objectives, id)
      local objectives = Adapter.objectiveProgress(q.objectives, live, nil, api.itemCount)
      local ready = entry.complete ~= true and talkTo(q, live)
      if objectives or ready then
        local copy = copySet(entry)
        if objectives then copy.objectives = objectives end
        if ready then copy.complete = true end
        log[id] = copy
      end
    end
  end
  return addSpots(log, api, questDB)
end

---------------------------------------------------------------------------
-- Items quests share (1.1.0 Task 8, the owner's report of 2026-12-03: two quests needing 5 Water
-- Pouches each both showed complete with 7 in the bags, and the guide sent the player to hand in
-- both). The client counts the bags for each quest on its own. 1.2.0 (the owner: the item keeps
-- dropping while every quest shows 5/5): the quests that share an item are complete only together,
-- so the player collects for all of them, then hands them all in. One pass over the snapshot's log
-- does it, and the route, the Turn-in route and every view read the log it leaves.
---------------------------------------------------------------------------
local EMPTY = {}

-- The bags' count of an item (C_Item.GetItemCount, else GetItemCount), or nil: no API, an error, a
-- secret value.
function Adapter.itemCount(itemID)
  local fn = type(C_Item) == "table" and C_Item.GetItemCount or GetItemCount
  return ns.Util.readableNumber(call(fn, itemID))
end

-- Quest q's objective of item itemID in the data (kind 3), or nil.
local function itemObjective(q, itemID)
  local list = type(q.objectives) == "table" and q.objectives or EMPTY
  for i = 1, #list do
    local o = list[i]
    if type(o) == "table" and o.kind == 3 and o.id == itemID then return o end
  end
  return nil
end

-- The quests of the log that need each item (the data's required items, field 15): { [itemID] = {
-- { questID, index, need }, ... } }, or nil when none needs one. index: the item's objective (nil
-- when the data has none); need: the data's count, else the client's (the entry's per-objective
-- progress), nil when neither says.
local function itemUsers(log, questDB)
  local users
  for id, entry in pairs(log) do
    local q = type(entry) == "table" and ns.Util.method(questDB, "quest", id) or nil
    local items = type(q) == "table" and type(q.items) == "table" and q.items.required or nil
    for _, req in ipairs(type(items) == "table" and items or EMPTY) do
      local itemID = type(req) == "table" and req[1] or nil
      if itemID ~= nil then
        local o = itemObjective(q, itemID)
        local live = o and type(entry.objectives) == "table" and entry.objectives[o.index] or nil
        local need = tonumber(req[2]) or (o and tonumber(o.count)) or (type(live) == "table" and tonumber(live.need))
        users = users or {}
        local list = users[itemID]
        if not list then
          list = {}
          users[itemID] = list
        end
        if list[#list] == nil or list[#list].questID ~= id then
          list[#list + 1] = { questID = id, index = o and o.index or nil, need = need and need > 0 and need or nil }
        end
      end
    end
  end
  return users
end

-- Quest entry still collects a shared item (u; the bags hold `have` of the `need` of all the quests
-- that share it): not complete, that item's objective open with the shared progress. One the client
-- shows complete has every other objective done: those the client's list gave no progress for count
-- as finished.
local function collecting(entry, q, u, have, need)
  if entry.complete then
    entry.objectives = entry.objectives or {}
    for _, o in ipairs(type(q) == "table" and type(q.objectives) == "table" and q.objectives or EMPTY) do
      if type(o) == "table" and o.index ~= nil and entry.objectives[o.index] == nil then
        entry.objectives[o.index] = { finished = true }
      end
    end
    entry.complete = false
  end
  if u.index ~= nil then
    entry.objectives = entry.objectives or {}
    entry.objectives[u.index] = { have = have, need = need, finished = false }
  end
end

-- The pass: for each item two or more quests of `log` need (each need known, the bags' count
-- readable: count(itemID), else the item is left as the client has it), while the bags hold fewer
-- than all those quests need together, none of them is complete (collecting). Each quest that shares
-- an item gets `shared`, one entry per item: { itemID, index (its objective), have (the bags'
-- count), need (all the quests' need), quests (how many) }. A changed entry is a copy (the client's
-- stay as they were). questDB: the quest DB. Returns log.
function Adapter.shareItems(log, questDB, count)
  local users = type(log) == "table" and type(count) == "function" and itemUsers(log, questDB) or nil
  local copied
  for itemID, list in pairs(users or EMPTY) do
    local need = #list >= 2 and 0 or nil
    for i = 1, #list do need = need and list[i].need and need + list[i].need end
    local have = need and ns.Util.readableNumber(call(count, itemID)) or nil
    if have then
      copied = copied or {}
      for _, u in ipairs(list) do
        local entry = copied[u.questID]
        if not entry then
          entry = copySet(log[u.questID])
          entry.objectives = type(entry.objectives) == "table" and copySet(entry.objectives) or nil
          entry.shared = {}
          copied[u.questID], log[u.questID] = entry, entry
        end
        entry.shared[#entry.shared + 1] = { itemID = itemID, index = u.index, have = have, need = need,
          quests = #list }
        if have < need then collecting(entry, ns.Util.method(questDB, "quest", u.questID), u, have, need) end
      end
    end
  end
  return log
end

-- The shared items of quest questID in `state`'s log (Adapter.shareItems), or nil.
local function sharedList(state, questID)
  local log = type(state) == "table" and state.log
  local entry = type(log) == "table" and log[questID]
  local list = type(entry) == "table" and entry.shared
  return type(list) == "table" and list or nil
end

-- The shared item of objective `index` of quest questID in `state`'s log (an entry of its `shared`),
-- or nil.
function Adapter.sharedOf(state, questID, index)
  if index == nil then return nil end
  for _, s in ipairs(sharedList(state, questID) or EMPTY) do
    if s.index == index then return s end
  end
  return nil
end

-- Whether the bags hold all that the quests sharing an item need now (s: Adapter.sharedOf's): the
-- count now (Adapter.itemCount; the snapshot's when it is unreadable) covers their need. The live
-- log moves before the next snapshot.
function Adapter.coveredNow(s)
  return (Adapter.itemCount(s.itemID) or s.have) >= s.need
end

-- Whether quest questID of `state`'s log still collects an item it shares now (coveredNow).
function Adapter.shortNow(state, questID)
  for _, s in ipairs(sharedList(state, questID) or EMPTY) do
    if not Adapter.coveredNow(s) then return true end
  end
  return false
end

-- The items the quests of `state`'s log share, each once, by item ID; nil when they share none.
function Adapter.sharedItems(state)
  local log = type(state) == "table" and state.log
  local out, seen
  for _, entry in pairs(type(log) == "table" and log or EMPTY) do
    for _, s in ipairs(type(entry) == "table" and type(entry.shared) == "table" and entry.shared or EMPTY) do
      seen = seen or {}
      if not seen[s.itemID] then
        seen[s.itemID] = true
        out = out or {}
        out[#out + 1] = s.itemID
      end
    end
  end
  if out then table.sort(out) end
  return out
end

-- A hand-in quest's entry for the log (Adapter.addHandIns), or nil when it cannot be judged: an
-- objective that is no item, an item a quest of the log needs too (`taken`: handing it in would
-- take it from that quest), or bags that cannot be read. Each objective's progress is the bags'
-- count against its need: the data's count, else the client's (`live`: its objective list, when
-- it gives one for a quest not in the log), else 1. `counts` gains every item's count.
local function handInEntry(q, itemCount, live, taken, counts)
  local list = type(q.objectives) == "table" and q.objectives or EMPTY
  local progress = Adapter.objectiveProgress(list, live)
  local objectives, complete = {}, true
  for _, o in ipairs(list) do
    if type(o) ~= "table" or o.kind ~= 3 or o.id == nil or taken[o.id] then return nil end
    local have = itemCount(o.id)
    if type(have) ~= "number" then return nil end
    counts[o.id] = have
    local p = progress and progress[o.index]
    local need = tonumber(o.count) or (type(p) == "table" and tonumber(p.need)) or 1
    if need < 1 then need = 1 end
    local finished = have >= need
    objectives[o.index] = { have = math.min(have, need), need = need, finished = finished }
    complete = complete and finished
  end
  if next(objectives) == nil then return nil end
  return { complete = complete, objectives = objectives, handIn = true }
end

-- Hand-in quests (1.8.3, the owner: "to je quest koji se ne pokuplja, vec se samo predaje ako imas
-- item"): a quest of questDB:handIns() is never picked up; the player brings its items to the giver
-- and it is done at once. One the player may take now (Eligibility.check "eligible", not
-- Candidates.skipped, no group quest with those turned off, as Candidates.build) therefore counts as a quest of the log, marked `handIn`: its objectives
-- are its items against the bags, and it is complete, ready to hand in, once the bags hold them.
-- So the route leads to the items first and to the giver after, and never to a pickup. One with
-- nowhere to lead (no objective point) joins the log only when complete. state.handInItems:
-- the bags' count of every item judged ({ [itemID] = count }), for Adapter.handInsMoved.
-- Fail-soft: without the list, the bags' reader or the engine's modules nothing is added.
function Adapter.addHandIns(state, questDB, api)
  local ids = ns.Util.method(questDB, "handIns")
  local E, C = ns.Eligibility, ns.Candidates
  if type(ids) ~= "table" or ids[1] == nil or type(api.itemCount) ~= "function"
      or type(E) ~= "table" or type(C) ~= "table" or type(state.log) ~= "table" then
    return state
  end
  local taken = {}
  for id in pairs(state.log) do
    local q = ns.Util.method(questDB, "quest", id)
    local items = type(q) == "table" and type(q.items) == "table" and q.items.required or nil
    for _, req in ipairs(type(items) == "table" and items or EMPTY) do
      if type(req) == "table" and req[1] ~= nil then taken[req[1]] = true end
    end
  end
  local eliteOff = type(state.settings) == "table" and state.settings.elite == false
  local counts = {}
  for _, id in ipairs(ids) do
    if state.log[id] == nil and E.mayPass(questDB, id, state) then
      local q = questDB:quest(id)
      if type(q) == "table" and E.check(questDB, q, state) == "eligible" and not C.skipped(questDB, q)
          and not (eliteOff and C.isGroupQuest(q)) then
        local live = type(api.objectives) == "function" and call(api.objectives, id) or nil
        local entry = handInEntry(q, api.itemCount, live, taken, counts)
        if entry and (entry.complete or (type(q.points) == "table" and q.points[1] ~= nil)) then
          state.log[id] = entry
        end
      end
    end
  end
  state.handInItems = counts
  return state
end

-- Whether the bags' count of an item the hand-in quests of `state` wait for has changed since the
-- snapshot (state.handInItems): a compute is due. False without them, or when no count is readable.
function Adapter.handInsMoved(state)
  local counts = type(state) == "table" and state.handInItems
  for itemID, was in pairs(type(counts) == "table" and counts or EMPTY) do
    local now = Adapter.itemCount(itemID)
    if now ~= nil and now ~= was then return true end
  end
  return false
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

-- The zone uiMap mapID counts as: mapID itself when the data knows it (questDB:zone), or without
-- the data (questDB nil) or a parent read (api.parent); else the nearest parent map the data
-- knows, up to MAX_PARENTS up (C_Map.GetMapInfo's parentMapID: a cave's, a mine's, a building's
-- or an inn's map counts as its zone); else nil. Adapter.spot and the way (Core/Way.lua) use it.
function Adapter.zoneOf(api, questDB, mapID)
  if not questDB or type(api.parent) ~= "function" or ns.Util.method(questDB, "zone", mapID) ~= nil then
    return mapID
  end
  local id = mapID
  for _ = 1, MAX_PARENTS do
    id = api.parent(id)
    if not id then return nil end
    if ns.Util.method(questDB, "zone", id) ~= nil then return id end
  end
  return nil
end

-- Where the player is -> mapID, x, y (0-100, to 0.1; x and y nil without a readable position,
-- all nil without a map). On a map the data does not know it is the spot on the zone it counts as
-- (Adapter.zoneOf); without one, or without a readable position on it, or without the data
-- (questDB nil), the player's own map. The snapshot and TravelMemory.playerSpot read where the
-- player is with it.
function Adapter.spot(api, questDB)
  local mapID = ns.Util.readableNumber(api.mapID())
  if not mapID then return nil end
  local zone = Adapter.zoneOf(api, questDB, mapID)
  if zone and zone ~= mapID then
    local x, y = positionOn(api, zone)
    if x then return zone, x, y end
  end
  return mapID, positionOn(api, mapID)
end

-- The level the character last trained at (LevelingAdvisorCharDB.trained, 1.8.0: Advisor.atTrainer
-- writes it at a class trainer of theirs). A character seen for the first time counts as trained
-- at their level: the guide never sends one to a trainer on a guess.
local function trainedAt(chardb, level)
  if type(chardb) ~= "table" then return nil end
  if type(chardb.trained) ~= "number" and type(level) == "number" then chardb.trained = level end
  return type(chardb.trained) == "number" and chardb.trained or nil
end

-- Where the player is for the snapshot (1.8.5, the owner: a new Undead was led to Durotar): the
-- spot (Adapter.spot) when its map is a zone of the data, which the character's saved variables
-- then keep (chardb.spot = { mapID, x, y }); on a map the data does not know, or without one (the
-- client's first moments after a login, a cave whose map has no parent), the spot kept last.
-- With an unknown place every zone is equally far and the zone with the most XP anywhere wins,
-- so a character that was never seen on a known map is `lost` (the 4th result, true): the
-- advisor then waits for a place instead of recommending one (Advisor.compute). Without the data
-- (questDB nil) the spot as read, never lost.
local function locate(api, chardb, questDB)
  local mapID, x, y = Adapter.spot(api, questDB)
  if not questDB then return mapID, x, y end
  if mapID ~= nil and ns.Util.method(questDB, "zone", mapID) ~= nil then
    if type(chardb) == "table" then chardb.spot = { mapID, x, y } end
    return mapID, x, y
  end
  local kept = type(chardb) == "table" and chardb.spot
  if type(kept) == "table" and kept[1] ~= nil then return kept[1], kept[2], kept[3] end
  return mapID, x, y, true
end

-- Returns a NEW PlayerState table on every call (Engine.route reuses
-- candidates only for the same state table plus fingerprint). saved: the account's saved
-- variables (LevelingAdvisorDB), chardb the character's; questDB (optional): the quest DB, for
-- the per-objective progress of the log, the items its quests share (Adapter.shareItems: the bags'
-- count from api.itemCount) and for the map a sub-map counts as (Adapter.spot).
function Adapter.snapshot(api, saved, chardb, questDB)
  local faction = api.faction()
  if faction ~= "Alliance" and faction ~= "Horde" then faction = nil end

  local raceID = api.race()
  local classFile, classID = api.class()

  local mapID, x, y, lost = locate(api, chardb, questDB)
  local level = api.level()

  -- the bags and the gear (1.11.0, Engine/Vendoring.lua); the vendor seen is forgotten once
  -- nothing is due
  local bagsFree = type(api.bagsFree) == "function" and api.bagsFree() or nil
  local durability = type(api.durability) == "function" and api.durability() or nil
  local vendorSeen = type(chardb) == "table" and chardb.vendorSeen or nil
  if vendorSeen and ns.Vendoring and not ns.Vendoring.due({ bagsFree = bagsFree, durability = durability }) then
    chardb.vendorSeen, vendorSeen = nil, nil
  end

  local completed = {}
  local list = api.completed()
  if type(list) == "table" then
    for i = 1, #list do completed[list[i]] = true end
  end

  return Adapter.addHandIns({
    faction = faction,
    raceMask = raceMaskOf(raceID),
    classMask = maskOf(classID),
    classFile = classFile,
    level = level,
    trained = trainedAt(chardb, level),
    bagsFree = bagsFree, durability = durability, vendorSeen = vendorSeen,
    xp = api.xp(),
    xpMax = api.xpMax(),
    mapID = mapID,
    x = x,
    y = y,
    lost = lost,
    greyAtOrBelow = api.greyAtOrBelow(),
    completed = completed,
    log = Adapter.shareItems(logOf(api, questDB), questDB, api.itemCount),
    ignored = copySet(chardb and chardb.ignored),
    recordedXP = saved and saved.recorder and saved.recorder.xp,
    settings = ns.Settings.forEngine(),
  }, questDB, api)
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

-- A timed quest's seconds left now (1.1.0): C_QuestLog.GetTimeAllowed(questID) -> totalTime,
-- elapsedTime (the quest tracker's timer bar reads it), or nil: not timed, run out, no API, an
-- error or a secret value.
function Adapter.timeLeft(questID)
  local Q = C_QuestLog
  if type(Q) ~= "table" then return nil end
  local total, elapsed = call(Q.GetTimeAllowed, questID)
  local readableNumber = ns.Util.readableNumber
  total, elapsed = readableNumber(total), readableNumber(elapsed)
  if not (total and elapsed) or elapsed >= total then return nil end
  return total - elapsed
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

  -- The free slots of the ordinary bags (a profession bag takes only its own things), or nil.
  function api.bagsFree()
    local fn = type(C_Container) == "table" and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
    if type(fn) ~= "function" then return nil end
    local free, known = 0, false
    for bag = 0, 4 do
      local ok, n, family = pcall(fn, bag)
      n = ok and ns.Util.readableNumber(n) or nil
      family = ok and ns.Util.readableNumber(family) or 0
      if n and family == 0 then free, known = free + n, true end
    end
    return known and free or nil
  end

  -- The most worn piece of gear worn, as a share of its durability (0-1), or nil with none.
  function api.durability()
    if type(GetInventoryItemDurability) ~= "function" then return nil end
    local worst
    for slot = 1, 18 do
      local ok, cur, max = pcall(GetInventoryItemDurability, slot)
      cur, max = ok and ns.Util.readableNumber(cur) or nil, ok and ns.Util.readableNumber(max) or nil
      if cur and max and max > 0 and (worst == nil or cur / max < worst) then worst = cur / max end
    end
    return worst
  end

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
        -- timeLeft: a timed quest's seconds left (nil: not timed), the route's timed rule
        log[info.questID] = { complete = complete and true or false, timeLeft = Adapter.timeLeft(info.questID) }
      end
      return log
    end)
    if ok and type(out) == "table" then return out end
    return {}
  end

  -- The client's objective list of a quest in the log, or nil (Adapter.liveObjectives).
  api.objectives = Adapter.liveObjectives
  -- The bags' count of an item, or nil (Adapter.itemCount).
  api.itemCount = Adapter.itemCount
  -- Where the game's map shows the log's quests on a map, or nil (Adapter.questSpots).
  api.questSpots = Adapter.questSpots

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
