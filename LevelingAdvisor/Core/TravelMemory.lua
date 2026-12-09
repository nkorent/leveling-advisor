local _, ns = ...

-- Travel facts the client gives only at certain moments, kept per character for the Turn-in
-- journey (0.7.0) and the zone route's way to the next zone (0.9.0, TravelMemory.opts):
--   * Known flight points: the client says which ones the character knows only while a flight
--     master's map is open. Each one seen as known is saved (LevelingAdvisorCharDB.flights =
--     { [nodeID] = true }) and never forgotten: away from the flight master a node of another
--     network looks just like an unknown one.
--   * The bind spot: the client gives only its name (GetBindLocation), so its position is the
--     player's when HEARTHSTONE_BOUND fires (beside the innkeeper), or where the player lands
--     after a Hearthstone or Astral Recall (LevelingAdvisorCharDB.bind = { name, mapID, x, y }).
--   * The run speed: the fastest readable one seen (mounted counts), kept for the character
--     (LevelingAdvisorCharDB.speed, 1.7.0: after a /reload the routes are still timed at the
--     mount's speed before the player mounts again).
--   * The swim speed: the client's now (a swim speed buff ends), when readable.
-- Every client API is optional, and a value the client keeps secret is never compared:
-- without an answer flights() is empty, hearth() nil, speed() the walking speed and
-- swimSpeed() nil.
local TravelMemory = {}
ns.TravelMemory = TravelMemory

local call = ns.Util.call
local readable, number = ns.Util.readable, ns.Util.readableNumber

local HEARTHSTONE_ITEM = 6948
local BIND_SPELLS = { [8690] = true, [556] = true } -- the Hearthstone, Astral Recall
local GCD_S = 1.5   -- a cooldown this short is the global cooldown, not the stone's
local LANDING_S = 70 -- the landing after a bind spell comes within this many seconds
local SAVED_SPEED_MAX = 14 -- yd/s: a 100 % mount (twice the run speed of 7)
local NONE = {}      -- flights() without a known flight point: shared, read only

local taxiOpen = false -- a flight master's map is open
local added = 0        -- flight points added this session (flights() builds again after one)
local landingBy        -- GetTime() up to which a landing records the bind spot; nil: no watch
local fastest = 0      -- the fastest readable run speed seen this session
local api              -- Adapter.realApi(), made on first use (only its map reads are used)

local function text(v)
  v = readable(v)
  if type(v) ~= "string" or v == "" then return nil end
  return v
end

local function now() return number(call(GetTime)) end

-- The character's saved flight points, or nil; create makes the table on the first write.
local function savedFlights(create)
  local c = ns.chardb
  if type(c) ~= "table" then return nil end
  if type(c.flights) ~= "table" then
    if not create then return nil end
    c.flights = {}
  end
  return c.flights
end

---------------------------------------------------------------------------
-- Known flight points.
---------------------------------------------------------------------------

-- The open flight master's slots 1..NumTaxiNodes() of type CURRENT or REACHABLE (DISTANT is
-- unknown on this client), each saved by the nodeID GetAllTaxiNodes gives its slotIndex.
local function scan()
  if type(ns.chardb) ~= "table" or type(C_TaxiMap) ~= "table" then return end
  local n = number(call(NumTaxiNodes))
  if not n or n < 1 then return end
  local mapID = number(call(GetTaxiMapID))
  local nodes = mapID and call(C_TaxiMap.GetAllTaxiNodes, mapID)
  if type(nodes) ~= "table" then return end
  local saved = savedFlights(false) -- made on the first node to save
  for _, node in ipairs(nodes) do
    local slot = type(node) == "table" and number(node.slotIndex)
    local id = slot and number(node.nodeID)
    if id and slot >= 1 and slot <= n then
      local kind = text(call(TaxiNodeGetType, slot))
      if kind == "CURRENT" or kind == "REACHABLE" then
        saved = saved or savedFlights(true)
        if saved[id] ~= true then
          saved[id] = true
          added = added + 1
        end
      end
    end
  end
end

-- A node's position (a Vector2D, 0-1 on the continent map) -> cx, cy, or nil.
local function positionOf(pos)
  if type(pos) ~= "table" then return nil end
  local x, y = number(pos.x), number(pos.y)
  if not (x and y) then
    local px, py = ns.Util.method(pos, "GetXY")
    x, y = number(px), number(py)
  end
  if not (x and y) then return nil end
  return x, y
end

-- The list flights() gave last, and what it was built from.
local builtList, builtDB, builtSaved, builtAdded

-- Every saved flight point is in seen.
local function allSeen(saved, seen)
  for id, known in pairs(saved) do
    if known == true and not seen[id] then return false end
  end
  return true
end

-- The character's known flight points that lie in a zone of the data:
-- { { nodeID, name, mapID, x, y, continent, cx, cy }, ... }, x/y 0-100 in mapID, cx/cy 0-1 on
-- the continent (C_TaxiMap.GetTaxiNodesForMap at the time of the build), for every continent
-- of the data (Geo.continents). Without records it is one shared empty list.
-- Callers only read the list: once complete (every saved node in the client's answers) and not
-- empty it is kept and given again until a flight point is added. An early empty or partial
-- answer (the client's data not loaded yet) is asked for again on the next call.
function TravelMemory.flights(db)
  local saved = savedFlights(false)
  if not saved or next(saved) == nil or type(db) ~= "table" then return NONE end
  if builtList and builtDB == db and builtSaved == saved and builtAdded == added then return builtList end
  local get = type(C_TaxiMap) == "table" and C_TaxiMap.GetTaxiNodesForMap
  if type(get) ~= "function" then return NONE end
  local list, seen = {}, {}
  local Geo = ns.Geo
  for _, continent in ipairs(Geo.continents(db)) do
    local nodes = call(get, continent)
    if type(nodes) == "table" then
      for _, node in ipairs(nodes) do
        local id = type(node) == "table" and number(node.nodeID)
        if id and saved[id] == true and not seen[id] then
          seen[id] = true
          local cx, cy = positionOf(node.position)
          local mapID = cx and Geo.zoneAt(db, continent, cx, cy)
          if mapID then
            local x, y = Geo.fromContinent(db, mapID, cx, cy)
            list[#list + 1] = { nodeID = id, name = text(node.name), mapID = mapID, x = x, y = y,
              continent = continent, cx = cx, cy = cy }
          end
        end
      end
    end
  end
  -- Node positions never change: a complete list is kept.
  if #list > 0 and allSeen(saved, seen) then builtList, builtDB, builtSaved, builtAdded = list, db, saved, added end
  return list
end

---------------------------------------------------------------------------
-- The bind spot and the Hearthstone.
---------------------------------------------------------------------------

-- The player's spot -> mapID, x, y (0-100, to 0.1), or nil without a readable map and
-- position. On a map the data does not know (an inn's or a city's sub-map, say) it is the spot
-- on the nearest parent map the data knows; without one (or without the data) the player's own
-- map: Adapter.spot, the walk the advisor's snapshot makes too. The bind spot is recorded here,
-- and the Turn-in journey (UI/Journey.lua) reads where the player is with it.
local function playerSpot()
  if not api then
    api = type(ns.Adapter) == "table" and call(ns.Adapter.realApi) or nil
    if not api then return nil end
  end
  local db = type(ns.Advisor) == "table" and ns.Advisor.db or nil
  local mapID, x, y = ns.Adapter.spot(api, db)
  if x == nil then return nil end
  return mapID, x, y
end

TravelMemory.playerSpot = playerSpot

-- Saves the bind spot under the client's current bind name; nothing when that name is
-- secret or missing (a later Hearthstone could never be matched to it).
local function saveBind(mapID, x, y)
  local c = ns.chardb
  local name = text(call(GetBindLocation))
  if type(c) ~= "table" or not name then return end
  c.bind = { name = name, mapID = mapID, x = x, y = y }
end

local function onBound()
  local mapID, x, y = playerSpot()
  if mapID then saveBind(mapID, x, y) end
end

-- UNIT_SPELLCAST_SUCCEEDED (the player's only, but every unit's without RegisterUnitEvent): the
-- player's Hearthstone or Astral Recall starts the watch.
local function onCast(unit, _, spellID)
  if ns.Util.isSecret(unit) or unit ~= "player" then return end
  local id = number(spellID)
  if not (id and BIND_SPELLS[id]) then return end
  local t = now()
  if t then landingBy = t + LANDING_S end
end

-- The first landing event inside the watch with a readable position records the bind spot
-- there, and ends the watch.
local function onLanding()
  if not landingBy then return end
  local t = now()
  if not t or t > landingBy then
    landingBy = nil
    return
  end
  local mapID, x, y = playerSpot()
  if not mapID then return end
  landingBy = nil
  saveBind(mapID, x, y)
end

-- The Hearthstone in the bags is ready: its cooldown is readable and off (a cooldown of
-- GCD_S or less is the global cooldown).
local function stoneReady()
  if type(C_Item) ~= "table" then return false end
  local count = number(call(C_Item.GetItemCount, HEARTHSTONE_ITEM))
  if not count or count < 1 then return false end
  local start, duration = call(C_Item.GetItemCooldown, HEARTHSTONE_ITEM)
  start, duration = number(start), number(duration)
  if not (start and duration) then return false end
  if start <= 0 or duration <= GCD_S then return true end
  local t = now()
  return t ~= nil and start + duration <= t
end

-- { point = { mapID, x, y }, name } when the Hearthstone can take the player to a recorded
-- bind spot now, else nil: no stone, its cooldown on or unreadable, no recorded spot, or the
-- client's bind name no longer the recorded one.
function TravelMemory.hearth()
  local c = ns.chardb
  local b = type(c) == "table" and c.bind
  if type(b) ~= "table" or type(b.name) ~= "string" or type(b.mapID) ~= "number"
    or type(b.x) ~= "number" or type(b.y) ~= "number" then
    return nil
  end
  local name = text(call(GetBindLocation))
  if name ~= b.name or not stoneReady() then return nil end
  return { point = { mapID = b.mapID, x = b.x, y = b.y }, name = b.name }
end

---------------------------------------------------------------------------
-- The run speed and the swim speed.
---------------------------------------------------------------------------

local function sampleSpeed()
  local _, run = call(GetUnitSpeed, "player")
  run = number(run)
  if run and run > fastest then
    fastest = run
    local c = ns.chardb
    -- saved up to the epic mount's speed: a short burst above it (a potion) is not the character's
    local keep = math.min(run, SAVED_SPEED_MAX)
    if type(c) == "table" and not (type(c.speed) == "number" and c.speed >= keep) then c.speed = keep end
  end
end

-- Yards per second: the fastest readable run speed (GetUnitSpeed's second return, mounted
-- included) seen this session or saved for the character, never below Tuning.JOURNEY.WALK_YDS.
function TravelMemory.speed()
  sampleSpeed()
  local walk = ns.Tuning.JOURNEY.WALK_YDS
  local c = ns.chardb
  local saved = type(c) == "table" and type(c.speed) == "number" and c.speed or 0
  local best = fastest > saved and fastest or saved
  return best > walk and best or walk
end

-- Yards per second in the water: GetUnitSpeed's fourth return when it is a readable speed,
-- else nil (the journey then swims at Tuning.JOURNEY.SWIM_YDS).
function TravelMemory.swimSpeed()
  local _, _, _, swim = call(GetUnitSpeed, "player")
  swim = number(swim)
  if swim and swim > 0 then return swim end
  return nil
end

-- What the character knows of travel now, as Journey.plan's and Journey.legs' opts: { speed,
-- swim, flights, hearth }. Each read is fail-soft on its own: one that fails is left out (the
-- planner then skips that kind: no flight, no Hearthstone, the walking speed).
function TravelMemory.opts(db)
  return { speed = call(TravelMemory.speed), swim = call(TravelMemory.swimSpeed),
    flights = call(TravelMemory.flights, db), hearth = call(TravelMemory.hearth) }
end

---------------------------------------------------------------------------
-- Events.
---------------------------------------------------------------------------

local on = ns.Events.on

on("TAXIMAP_OPENED", function()
  taxiOpen = true
  scan()
end)
on("TAXIMAP_CLOSED", function() taxiOpen = false end)
on("TAXI_NODE_STATUS_CHANGED", function()
  if taxiOpen then scan() end
end)

on("HEARTHSTONE_BOUND", onBound)
ns.Events.onUnit("UNIT_SPELLCAST_SUCCEEDED", "player", onCast)
-- A landing: after a loading screen, in a new zone, or (a Hearthstone within the zone) in a
-- new subzone or indoors.
on("PLAYER_ENTERING_WORLD", onLanding)
on("ZONE_CHANGED_NEW_AREA", onLanding)
on("ZONE_CHANGED", onLanding)
on("ZONE_CHANGED_INDOORS", onLanding)

-- The run speed while moving is the one a journey travels at (mounted or not).
on("PLAYER_STARTED_MOVING", sampleSpeed)
