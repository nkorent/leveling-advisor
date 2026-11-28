local _, ns = ...

-- Game names in the client's language. The data carries English names; on any
-- other client the game itself knows the localized ones.
--
--   Names.npc(id, fallback) / quest / zone (mapID) / item   a string: the localized
--                             name once the game has it, else fallback (the data name)
--   Names.known(kind, id)     true when the name shown is the client's own (always
--                             true on enUS); kind is "npc", "quest", "zone" or "item"
--   Names.prefetch(kind, id)  start the lookup, ignore the result. An NPC the game has
--                             not cached yet is watched: asked for again every second
--                             for up to 10 s (Names.watcher, a hidden frame's
--                             OnUpdate), so a name the player is about to need arrives
--                             without anything else asking for it
--   Names.cached(kind, id)    the client's name if the game has it now, else nil; never
--                             requests a load (Search reads every quest title)
--   Names.onChange(fn)        fn() runs (throttled to one pending C_Timer.After(0.5))
--                             after a name arrives: a quest title loads, an NPC
--                             name resolves, an item loads
--
-- No lookups at all on enUS. NPC names come from the unit tooltip of a made-up
-- creature GUID (C_TooltipInfo.GetHyperlink): an empty answer means the game has
-- not cached it yet, so it is asked again, at most once a second per NPC; a secret
-- value (or the client's "unknown" placeholder) is never read or compared and counts as an empty answer. Everything is
-- fail-soft: a missing API or an error gives the fallback.
local Names = {}
ns.UI = ns.UI or {}
ns.UI.Names = Names

local RETRY = 1     -- seconds between asks for one NPC
local THROTTLE = 0.5
local WATCH = 10    -- seconds a prefetched NPC is asked for again

local cache = { npc = {}, quest = {}, zone = {}, item = {} } -- string, or false = unavailable
local askedAt = {}   -- npc id -> GetTime of the last ask
local requested = {} -- load requested and its event not yet seen (quest id, "i"..item id)
local attempted = {} -- a load was ever requested: never request again, a failed load stays on the fallback
local listeners = {}
local pending = false

local function english()
  return not ns.Locale or ns.Locale.code == "enUS"
end

local function isSecret(v)
  return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function now()
  return type(GetTime) == "function" and GetTime() or nil
end

local function fire()
  if pending or #listeners == 0 then return end
  if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
  pending = true
  C_Timer.After(THROTTLE, function()
    pending = false
    for i = 1, #listeners do
      local ok, err = pcall(listeners[i])
      if not ok then geterrorhandler()(err) end
    end
  end)
end

-- A usable name, or nil. A secret value, an empty string or the client's
-- "unknown" placeholder is no answer: nothing is cached, so it is asked again.
local function clean(v)
  if isSecret(v) then return nil end
  if type(v) ~= "string" or v == "" then return nil end
  if (type(UNKNOWNOBJECT) == "string" and v == UNKNOWNOBJECT)
    or (type(UNKNOWN) == "string" and v == UNKNOWN) then
    return nil
  end
  return v
end

local function hasTooltipAPI()
  return type(C_TooltipInfo) == "table" and type(C_TooltipInfo.GetHyperlink) == "function"
end

local function lookupNPC(id)
  if not hasTooltipAPI() then return end
  local t = now()
  if t and askedAt[id] and t - askedAt[id] < RETRY then return end
  askedAt[id] = t
  local ok, info = pcall(function()
    return C_TooltipInfo.GetHyperlink(("unit:Creature-0-0-0-0-%d-0000000000"):format(id))
  end)
  if not ok or isSecret(info) or info == nil then return end
  local ok2, text = pcall(function() return info.lines[1].leftText end)
  if not ok2 then return end
  local name = clean(text)
  if name then
    cache.npc[id] = name
    fire()
  end
end

local function lookupQuest(id)
  local ok, title = pcall(function() return C_QuestLog.GetTitleForQuestID(id) end)
  local name = ok and clean(title) or nil
  if name then
    cache.quest[id] = name
  elseif cache.quest[id] == nil and not attempted[id] then
    attempted[id], requested[id] = true, true
    pcall(function() C_QuestLog.RequestLoadQuestByID(id) end)
  end
end

local function lookupZone(id)
  local ok, info = pcall(function() return C_Map.GetMapInfo(id) end)
  if not ok or type(info) ~= "table" or isSecret(info) then return end
  local ok2, n = pcall(function() return info.name end)
  local name = ok2 and clean(n) or nil
  if name then cache.zone[id] = name end
end

local function lookupItem(id)
  local ok, name = pcall(function() return (C_Item.GetItemInfo(id)) end)
  name = ok and clean(name) or nil
  if name then
    cache.item[id] = name
  elseif cache.item[id] == nil and not attempted["i" .. id] then
    attempted["i" .. id], requested["i" .. id] = true, true
    pcall(function() C_Item.RequestLoadItemDataByID(id) end)
  end
end

local LOOKUP = { npc = lookupNPC, quest = lookupQuest, zone = lookupZone, item = lookupItem }

-- The localized name, or nil when there is none (yet).
local function resolve(kind, id)
  if english() or type(id) ~= "number" then return nil end
  local v = cache[kind][id]
  if v == false then return nil end
  if v then return v end
  LOOKUP[kind](id)
  return cache[kind][id] or nil
end

local function name(kind, id, fallback)
  return resolve(kind, id) or fallback
end

function Names.npc(id, fallback) return name("npc", id, fallback) end
function Names.quest(id, fallback) return name("quest", id, fallback) end
function Names.zone(mapID, fallback) return name("zone", mapID, fallback) end
function Names.item(id, fallback) return name("item", id, fallback) end

function Names.known(kind, id)
  if english() then return true end
  if not LOOKUP[kind] then return false end
  return resolve(kind, id) ~= nil
end

-- The watcher: NPC id -> seconds left. Shown only while it watches someone.
local watching = {}
local sinceAsk = 0

local function watch(self, elapsed)
  sinceAsk = sinceAsk + (tonumber(elapsed) or 0)
  if sinceAsk < RETRY then return end
  local step = sinceAsk
  sinceAsk = 0
  for id, left in pairs(watching) do
    if cache.npc[id] == nil then lookupNPC(id) end
    left = left - step
    if cache.npc[id] ~= nil or left <= 0 then watching[id] = nil else watching[id] = left end
  end
  if next(watching) == nil then self:Hide() end
end

do
  local ok, f = pcall(CreateFrame, "Frame")
  if ok and type(f) == "table" and pcall(function()
    f:Hide()
    f:SetScript("OnUpdate", watch)
  end) then
    Names.watcher = f
  end
end

function Names.prefetch(kind, id)
  if not LOOKUP[kind] or english() or type(id) ~= "number" then return end
  if resolve(kind, id) or kind ~= "npc" or cache.npc[id] ~= nil then return end
  if not (Names.watcher and hasTooltipAPI()) then return end
  watching[id] = WATCH
  pcall(Names.watcher.Show, Names.watcher)
end

function Names.cached(kind, id)
  if english() or type(id) ~= "number" or not cache[kind] then return nil end
  local v = cache[kind][id]
  if v ~= nil then return v or nil end
  if kind ~= "quest" then return nil end
  local ok, title = pcall(function() return C_QuestLog.GetTitleForQuestID(id) end)
  local name = ok and clean(title) or nil
  if name then cache.quest[id] = name end
  return name
end

function Names.onChange(fn)
  if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

-- An event for an id we asked for: read the name again and fire only when it
-- arrived (a failed load changes nothing and is not asked for again).
local function loaded(kind, key, id)
  if english() or type(id) ~= "number" or not requested[key] then return end
  requested[key] = nil
  if cache[kind][id] then return end
  LOOKUP[kind](id)
  if cache[kind][id] then fire() end
end

ns.Events.on("QUEST_DATA_LOAD_RESULT", function(questID) loaded("quest", questID, questID) end)
ns.Events.on("GET_ITEM_INFO_RECEIVED", function(itemID) loaded("item", "i" .. tostring(itemID), itemID) end)
