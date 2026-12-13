local _, ns = ...

-- Decoder for the generated data (Data/*.lua). Pure Lua, no WoW globals.
local DB = {}
DB.__index = DB
ns.DB = DB

local CACHE_MAX = 1000 -- decoded quests kept (DB:quest)

local function sortedKeys(t)
  local out = {}
  for k in pairs(t or {}) do out[#out + 1] = k end
  table.sort(out)
  return out
end

local function hasFlag(flags, bit)
  return math.floor((flags or 0) / bit) % 2 == 1
end

local function decodePlace(p)
  if not p then return nil end
  -- an item place (kind 3: the quest starts from an item, placed where it drops) also names what
  -- drops it (from) and how many creatures and objects do (sources)
  return { kind = p[1], id = p[2], mapID = p[3], x = p[4], y = p[5], name = p[6], from = p[7], sources = p[8] }
end

local function copyList(list)
  local out = {}
  for i, v in ipairs(list or {}) do out[i] = v end
  return out
end

-- Field 26: { {kind, id, name, count, from, fromKind, fromMore, fromIds, first}, ... } (kind 1 npc,
-- 2 object, 3 item, 4 other; fromKind 1 NPCs, 2 objects). `from` and `fromIds` (the first id of
-- each `from` name, parallel to it; absent in older data) are copied. `first` (1.14.1): an item the
-- quest needs before its objectives can be done (the remains to bury, a cage's key). It is no
-- objective of the client's: the bags say whether it is there (Adapter.objectiveProgress), and
-- the route gets it before the quest's other objectives (Route, RouteImprove).
local function decodeObjectives(list)
  local out = {}
  for i, o in ipairs(list or {}) do
    out[i] = { index = i, kind = o[1], id = o[2], name = o[3], count = o[4],
      from = o[5] and copyList(o[5]) or nil, fromKind = o[6], fromMore = o[7],
      fromIds = o[8] and copyList(o[8]) or nil, first = o[9] == true or nil }
  end
  return out
end

local function decode(id, r)
  local flags = r[9] or 0
  local objectives = decodeObjectives(r[26])
  local points = {}
  for i, p in ipairs(r[13] or {}) do
    -- a 4th element is the objective's index in field 26 (nil: the point names no known objective)
    points[i] = { mapID = p[1], x = p[2], y = p[3], objective = p[4] and objectives[p[4]] or nil }
  end
  local chain
  if r[22] then chain = { id = r[22][1], index = r[22][2], length = r[22][3] } end
  local prereq = r[19] or {}
  return {
    id = id, name = r[1], faction = r[2], raceMask = r[3], classMask = r[4],
    requiredLevel = r[5], level = r[6], levelSource = r[7], zone = r[8],
    flags = flags,
    elite = hasFlag(flags, 1), classQuest = hasFlag(flags, 2),
    newInForever = hasFlag(flags, 4), unverified = hasFlag(flags, 8),
    repeatable = hasFlag(flags, 16), dungeonQuest = hasFlag(flags, 32),
    escort = hasFlag(flags, 64), rareReward = hasFlag(flags, 128),
    groupSize = r[10], giver = decodePlace(r[11]), turnIn = decodePlace(r[12]),
    points = points, objectiveText = r[14], items = r[15], rewards = r[16],
    xp = r[17], xpSource = r[18],
    prereq = { all = copyList(prereq.all), any = copyList(prereq.any) },
    exclusiveTo = copyList(r[20]), breadcrumbOf = r[21], chain = chain,
    dungeonKey = r[23], requiredMaxLevel = r[24],
    -- ineligible once any of these is completed or in the log (Eligibility only, never Route)
    unavailableAfter = copyList(r[25]),
    objectives = objectives,
  }
end

-- A quest of the data is its positional record (fields 1-26: the specs' fixtures) or, as shipped
-- since 1.7.1, that record packed into one string (pipeline/emit.py pack_quest), which costs about a
-- quarter of the record's memory:
--   "<level>,<giver map>,<faction>,<race mask>,<class mask>,<all ids>|<any ids>;<name>\t<fields 2-26>"
-- (the prerequisite ids space separated; fields 2-26 as Lua source)
-- The head is read without unpacking (headOf); the record is made only when a quest is read
-- (unpack: loadstring).
local compile = loadstring or load

-- The record of data row r (a table: itself).
local function unpack(r)
  if type(r) ~= "string" then return r end
  local name, rest = string.match(r, "^[^;]*;([^\t]*)\t(.*)$")
  local rec = compile("return{0," .. rest .. "}")()
  rec[1] = name ~= "" and name or nil
  return rec
end

local function decodeStub(id, r)
  local prereq = r[7] or {}
  local start = r[8]
  return {
    id = id, name = r[1], level = r[2], requiredLevel = r[3], faction = r[4],
    raceMask = r[5], classMask = r[6],
    prereq = { all = copyList(prereq.all), any = copyList(prereq.any) },
    start = start and { kind = start.kind, name = start.name, mapID = start.mapID } or nil,
    reason = r[9],
  }
end

function DB.new(data)
  local self = setmetatable({}, DB)
  self.data = data
  -- The quests decoded so far (1.7.1): kept, so a compute does not unpack the quests in the
  -- player's reach again each time; emptied once it holds CACHE_MAX (the next compute fills it with
  -- those in reach now).
  self.cache, self.cached = {}, 0
  self.gates = {} -- the packed quests' gates read so far (gateOf)
  self.stubCache = {}
  self.zoneCache = {}
  self.ids = sortedKeys(data.quests)
  self.zones = sortedKeys(data.zones)
  self.byZone = {}
  for _, id in ipairs(self.ids) do
    local r = data.quests[id]
    local map
    if type(r) == "string" then
      map = tonumber(string.match(r, "^[^,]*,(%d*)"))
    else
      map = r[11] and r[11][3]
    end
    if map then
      local list = self.byZone[map]
      if not list then list = {}; self.byZone[map] = list end
      list[#list + 1] = id
    end
  end
  return self
end

function DB:quest(id)
  local q = self.cache[id]
  if q then return q end
  local r = self.data.quests and self.data.quests[id]
  if not r then return nil end
  q = decode(id, unpack(r))
  if self.cached >= CACHE_MAX then self.cache, self.cached = {}, 0 end
  self.cache[id], self.cached = q, self.cached + 1
  return q
end

-- The positional record of quest id, unpacked now and not kept (nil: unknown quest).
function DB:record(id)
  local r = self.data.quests and self.data.quests[id]
  return r and unpack(r)
end

local QUEST_ITEM_CLASS = 12 -- Enum.ItemClass.Questitem

-- The items a quest leaves behind to clean up after it is abandoned: every item it provides
-- (data field 15, items.provided), plus each required item that is itself a quest item
-- (classOf(itemID) == 12; cloth, ore and the like are the player's own). Without duplicates, in
-- the data's order. Unknown quest or no items: an empty list.
function DB:leftoverItems(questID, classOf)
  local r = self:record(questID)
  local items = r and r[15]
  local out, seen = {}, {}
  if type(items) ~= "table" then return out end
  local function add(id)
    if id ~= nil and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  for _, id in ipairs(items.provided or {}) do add(id) end
  for _, req in ipairs(items.required or {}) do
    local id = req[1]
    if id ~= nil and not seen[id] and classOf(id) == QUEST_ITEM_CLASS then add(id) end
  end
  return out
end

-- Appends questID to the list of item in index (the quests are walked one at a time, so a repeat
-- of the same quest is the list's last entry).
local function listItem(index, item, questID)
  if item == nil then return end
  local list = index[item]
  if not list then index[item] = { questID }
  elseif list[#list] ~= questID then list[#list + 1] = questID end
end

local NONE = {} -- shared, never changed

-- The quests that list item itemID in the data (field 15: items.provided or items.required, of any
-- class), by ID, each once; an empty list when none does. The index of every item is built on the
-- first call and kept. The leftover items of an abandoned quest that a quest of the log lists are
-- never offered. The list is the index's own, not to be changed.
function DB:questsListing(itemID)
  local index = self.itemQuests
  if not index then
    index = {}
    for _, id in ipairs(self.ids) do
      local items = self:record(id)[15]
      if type(items) == "table" then
        for _, item in ipairs(items.provided or NONE) do listItem(index, item, id) end
        for _, req in ipairs(items.required or NONE) do listItem(index, req[1], id) end
      end
    end
    self.itemQuests = index
  end
  return index[itemID] or NONE
end

-- A quest's level straight from the data, without decoding it (nil: unknown quest or level).
function DB:questLevel(id)
  local r = self.data.quests and self.data.quests[id]
  if type(r) == "string" then return tonumber(string.match(r, "^%d+")) end
  return r and r[6]
end

-- A quest's name without decoding it (nil: unknown quest).
function DB:questName(id)
  local r = self.data.quests and self.data.quests[id]
  if type(r) == "string" then
    local name = string.match(r, "^[^;]*;([^\t]*)\t")
    return name ~= "" and name or nil
  end
  return r and r[1]
end

-- The ids in a space separated list, or nil for an empty one.
local function idList(text)
  if text == "" then return nil end
  local out = {}
  for p in string.gmatch(text, "%d+") do out[#out + 1] = tonumber(p) end
  return out
end

-- The gate of packed quest id, read from its head once and kept: { faction, raceMask, classMask,
-- prereq ({ all, any }, or false: none) }.
local function gateOf(self, id, r)
  local g = self.gates[id]
  if not g then
    local faction, race, class, all, any = string.match(r, "^[^,]*,[^,]*,(%d*),(%d*),(%d*),([^|]*)|([^;]*);")
    all, any = idList(all), idList(any)
    g = { tonumber(faction) or false, tonumber(race) or false, tonumber(class) or false,
      (all or any) and { all = all, any = any } or false }
    self.gates[id] = g
  end
  return g
end

-- faction, raceMask, classMask, prereq ({ all, any }, or nil) of a quest (nil: unknown quest),
-- without decoding it: a record's own fields, a packed quest's head (gateOf).
function DB:gate(id)
  local r = self.data.quests and self.data.quests[id]
  if not r then return nil end
  if type(r) == "string" then
    local g = gateOf(self, id, r)
    return g[1] or nil, g[2] or nil, g[3] or nil, g[4] or nil
  end
  return r[2], r[3], r[4], r[19]
end

-- prereq.all, prereq.any of a quest / of a stub without decoding it (nil lists: none). A record's
-- lists are the data's own, not to be changed.
function DB:questPrereqs(id)
  local r = self.data.quests and self.data.quests[id]
  if type(r) == "string" then
    -- read now and not kept: Unlock's followers ask this of every quest, once
    local all, any = string.match(r, "^[^,]*,[^,]*,[^,]*,[^,]*,[^,]*,([^|]*)|([^;]*);")
    return idList(all), idList(any)
  end
  local p = r and r[19]
  if p then return p.all, p.any end
end

function DB:stubPrereqs(id)
  local r = self.data.questStubs and self.data.questStubs[id]
  local p = r and r[7]
  if p then return p.all, p.any end
end

-- An excluded quest that shipped quests need as a prerequisite (the data's questStubs), or nil.
function DB:stub(id)
  local s = self.stubCache[id]
  if s then return s end
  local r = self.data.questStubs and self.data.questStubs[id]
  if not r then return nil end
  s = decodeStub(id, r)
  self.stubCache[id] = s
  return s
end

-- Ascending, and not to be changed: questIDs and zoneIDs are the lists built once (Candidates,
-- Route and Travel rely on the order and do not sort again). questsInZone is a fresh copy
-- (byZone is filled in id order).
function DB:questIDs() return self.ids end
function DB:stubIDs() return sortedKeys(self.data.questStubs) end

-- The quests that are never picked up, only handed in with their items (the data's handIns,
-- 1.8.3: pipeline/emit.py hand_in_only), sorted; empty with older data.
function DB:handIns() return self.data.handIns or {} end
function DB:questsInZone(mapID) return copyList(self.byZone[mapID]) end

-- NPC id's record { name, faction, level, spawns } (nil: unknown). Shipped packed (1.7.1,
-- pipeline/emit.py pack_npc): unpacked now and not kept (a journey reads a few names).
function DB:npc(id)
  local r = self.data.npcs and self.data.npcs[id]
  if type(r) == "string" then return compile("return{" .. r .. "}")() end
  return r
end
-- Where object id stands (1.4.0, Data/Spawns.lua): { [uiMapID] = { x1, y1, x2, y2, ... } }, or nil
-- (no spawns known, or no Data/Spawns.lua: a /reload-only update). Read only.
function DB:spawns(id)
  local s = self.data.spawns
  return type(s) == "table" and s.format == 1 and id ~= nil and s[id] or nil
end
-- Where class `classFile` ("WARRIOR") trains (1.8.0, Data/Trainers.lua: one packed string per
-- class): { { id, faction (1 Alliance, 2 Horde, 3 both), mapID, x, y, name }, ... } in ascending
-- NPC id, a new list each call (not kept: read when a visit is planned). {} for a class without
-- trainers or without Data/Trainers.lua (a /reload-only update).
function DB:trainers(classFile)
  local t = self.data.trainers
  local packed = type(t) == "table" and t.format == 1 and classFile ~= nil and t[classFile]
  local out = {}
  if type(packed) ~= "string" then return out end
  for id, faction, map, x, y, name in string.gmatch(packed, "(%d+)\t(%d)\t(%d+)\t([%d.]+)\t([%d.]+)\t([^\n]*)") do
    out[#out + 1] = { id = tonumber(id), faction = tonumber(faction), mapID = tonumber(map), x = tonumber(x),
      y = tonumber(y), name = name }
  end
  return out
end
-- Who sells on map mapID (1.11.0, Data/Vendors.lua: one packed string per map):
-- { { id, faction (1 Alliance, 2 Horde, 3 both), repairs (true when it repairs), mapID, x, y, name },
-- ... } in ascending NPC id, a new list each call. {} for a map without one or without
-- Data/Vendors.lua (a /reload-only update).
function DB:vendors(mapID)
  local t = self.data.vendors
  local packed = type(t) == "table" and t.format == 1 and mapID ~= nil and t[mapID]
  local out = {}
  if type(packed) ~= "string" then return out end
  for id, faction, repairs, x, y, name in string.gmatch(packed, "(%d+)\t(%d)\t(%d)\t([%d.]+)\t([%d.]+)\t([^\n]*)") do
    out[#out + 1] = { id = tonumber(id), faction = tonumber(faction), repairs = repairs == "1", mapID = mapID,
      x = tonumber(x), y = tonumber(y), name = name }
  end
  return out
end
-- Where creature id stands when it is hard to come by (1.11.0, Data/Spawns.lua's rares: a rare, or
-- one in a place or two): { uiMapID, x, y, uiMapID, x, y, ... }, or nil. Read only.
function DB:rare(id)
  local s = self.data.rares
  return type(s) == "table" and s.format == 1 and id ~= nil and s[id] or nil
end
-- Zone records are the data tables, except that kind is validated: only "city" and
-- "battleground" are known; anything else reads as nil (a leveling zone). Cached per DB.
local ZONE_KINDS = { city = true, battleground = true }
function DB:zone(mapID)
  local raw = self.data.zones and self.data.zones[mapID]
  if not raw then return nil end
  if raw.kind == nil then return raw end
  local z = self.zoneCache[mapID]
  if z then return z end
  z = {}
  for k, v in pairs(raw) do z[k] = v end
  if not ZONE_KINDS[z.kind] then z.kind = nil end
  self.zoneCache[mapID] = z
  return z
end
function DB:zoneIDs() return self.zones end
function DB:continent(mapID) return self.data.continents and self.data.continents[mapID] end
-- Data/Detours.lua's table (Engine/Detours.lua), or nil.
function DB:detours() return self.data.detours end
function DB:dungeon(key) return self.data.dungeons and self.data.dungeons[key] end
function DB:dungeonKeys() return sortedKeys(self.data.dungeons) end
