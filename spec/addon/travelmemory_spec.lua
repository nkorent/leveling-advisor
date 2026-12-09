local addon = require("spec.helpers.addon")
local E = require("spec.helpers.engine")

-- Core/TravelMemory.lua (0.7.0 Task 2): known flight points, the bind spot, the Hearthstone and
-- the run speed, with fake client APIs.
local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/DB.lua", "Engine/Tuning.lua", "Engine/Geo.lua",
  "Core/Adapter.lua", "Core/TravelMemory.lua" }

-- The fake client. c (a table the test changes as it goes):
--   types, nodes: the open flight master's slots (TaxiNodeGetType) and GetAllTaxiNodes list
--   forMap[continentID]: GetTaxiNodesForMap's list; forMapCalls counts the calls
--   count, start, duration: the Hearthstone's GetItemCount and GetItemCooldown
--   bindName: GetBindLocation(); run, swim: GetUnitSpeed's second and fourth returns; now: GetTime()
--   mapID, px, py: the player's map and position (0-1); nil px: no position
--   positions[mapID] = {px, py}: the player's position on other maps; parents[mapID]: the
--   parentMapID C_Map.GetMapInfo gives (0 when absent); mapInfoCalls counts its calls
--   secret[v]: the values the client keeps secret. A secret value keeps its type, as in the
--   client, so only a missing check on it changes an answer.
-- noIssecret / noCanaccess / noMapInfo leave those APIs out.
local function fakeClient(c)
  local env = {
    NumTaxiNodes = function() return #c.types end,
    TaxiNodeGetType = function(slot) return c.types[slot] end,
    GetTaxiMapID = function() return 1414 end,
    C_TaxiMap = {
      GetAllTaxiNodes = function(mapID)
        assert(mapID == 1414, "the flight master's map")
        return c.nodes
      end,
      GetTaxiNodesForMap = function(mapID)
        c.forMapCalls = (c.forMapCalls or 0) + 1
        return c.forMap[mapID]
      end,
    },
    C_Item = {
      GetItemCount = function(id) assert(id == 6948); return c.count end,
      GetItemCooldown = function(id) assert(id == 6948); return c.start, c.duration, true end,
    },
    GetBindLocation = function() return c.bindName end,
    GetUnitSpeed = function(unit) assert(unit == "player"); return 0, c.run, 0, c.swim end,
    GetTime = function() return c.now end,
    C_Map = {
      GetBestMapForUnit = function() return c.mapID end,
      GetPlayerMapPosition = function(mapID, unit)
        assert(unit == "player")
        local p = c.positions and c.positions[mapID]
        if p then return { GetXY = function() return p[1], p[2] end } end
        if mapID ~= c.mapID or c.px == nil then return nil end
        return { GetXY = function() return c.px, c.py end }
      end,
      GetMapInfo = function(mapID)
        c.mapInfoCalls = (c.mapInfoCalls or 0) + 1
        return { mapID = mapID, parentMapID = c.parents and c.parents[mapID] or 0 }
      end,
    },
  }
  if c.noMapInfo then env.C_Map.GetMapInfo = nil end
  local function isSecret(v) return v ~= nil and c.secret[v] == true end
  if not c.noIssecret then env.issecretvalue = isSecret end
  if not c.noCanaccess then env.canaccessvalue = function(v) return not isSecret(v) end end
  return env
end

local function defaults(o)
  local c = {
    types = {}, nodes = {}, forMap = {}, secret = {},
    count = 1, start = 0, duration = 0,
    bindName = "Auberdine", run = nil, now = 100,
    mapID = 1439, px = 0.37, py = 0.44,
  }
  for k, v in pairs(o or {}) do c[k] = v end
  return c
end

local function setup(o, env)
  local c = defaults(o)
  local ns, fenv = addon.load(FILES, env or fakeClient(c))
  ns.chardb = {}
  return ns, c, fenv
end

-- Darkshore's rect is 0.38-0.52 x 0.12-0.33 on Kalimdor (1414), so its zone point (x, y) is
-- here on the continent; Ashenvale 0.30-0.55 x 0.33-0.50, Loch Modan 0.55-0.62 x 0.55-0.63
-- on the Eastern Kingdoms (1415).
local function darkshore(x, y) return { x = 0.38 + 0.14 * x / 100, y = 0.12 + 0.21 * y / 100 } end

describe("TravelMemory: known flight points", function()
  local SLOTS = { "CURRENT", "DISTANT", "REACHABLE", "DISTANT", "REACHABLE" }
  local NODES = {
    { nodeID = 26, slotIndex = 1, name = "Auberdine" },
    { nodeID = 27, slotIndex = 2, name = "Rut'theran Village" },
    { nodeID = 28, slotIndex = 3, name = "Astranaar" },
    { nodeID = 29, slotIndex = 4, name = "Talrendis Point" },
    { nodeID = 30, slotIndex = 5, name = "Stonetalon Peak" },
  }

  it("a flight master's CURRENT and REACHABLE slots are saved, the DISTANT ones are not", function()
    local ns, _, env = setup({ types = SLOTS, nodes = NODES })
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    assert.same({ [26] = true, [28] = true, [30] = true }, ns.chardb.flights)
    assert.same({}, env.errors)
  end)

  it("TAXI_NODE_STATUS_CHANGED scans again only while the map is open", function()
    local ns, c = setup({ types = { "CURRENT", "DISTANT" }, nodes = { NODES[1], NODES[2] } })
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    assert.same({ [26] = true }, ns.chardb.flights)
    c.types = { "CURRENT", "REACHABLE" }
    ns.Events.dispatch("TAXI_NODE_STATUS_CHANGED")
    assert.same({ [26] = true, [27] = true }, ns.chardb.flights)
    ns.Events.dispatch("TAXIMAP_CLOSED")
    c.types, c.nodes = { "CURRENT" }, { NODES[3] }
    ns.Events.dispatch("TAXI_NODE_STATUS_CHANGED")
    assert.same({ [26] = true, [27] = true }, ns.chardb.flights)
  end)

  it("nodes are only ever added", function()
    local ns, c = setup({ types = { "CURRENT" }, nodes = { NODES[1] } })
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    c.types, c.nodes = { "DISTANT", "CURRENT" }, { NODES[1], { nodeID = 31, slotIndex = 2 } }
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    assert.same({ [26] = true, [31] = true }, ns.chardb.flights)
  end)

  it("a scan with no known slot saves nothing, and a secret slot type is skipped", function()
    local ns = setup({ types = { "DISTANT", "CURRENT" }, nodes = { NODES[1], NODES[2] },
      secret = { CURRENT = true } })
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    assert.is_nil(ns.chardb.flights)
  end)

  it("flights() is empty without records: one shared empty list, and no API call", function()
    local ns, c = setup()
    local db = ns.DB.new(E.data())
    local none = ns.TravelMemory.flights(db)
    assert.same({}, none)
    assert.equals(none, ns.TravelMemory.flights(db))
    ns.chardb.flights = {}
    assert.equals(none, ns.TravelMemory.flights(db))
    assert.is_nil(c.forMapCalls)
  end)

  it("flights() returns only the saved nodes, with their zone and zone coordinates", function()
    local ns = setup({ forMap = {
      [1414] = {
        { nodeID = 26, name = "Auberdine", position = darkshore(37.4, 40.1) },
        { nodeID = 27, name = "Rut'theran Village", position = darkshore(60, 10) }, -- not known
        -- a Vector2D with only GetXY: Ashenvale's centre
        { nodeID = 28, name = "Astranaar", position = { GetXY = function() return 0.425, 0.415 end } },
        { nodeID = 32, name = "Off the map", position = { x = 0.95, y = 0.95 } }, -- in no zone
      },
      [1415] = { { nodeID = 8, name = "Thelsamar", position = { x = 0.585, y = 0.59 } } },
    } })
    ns.chardb.flights = { [26] = true, [28] = true, [32] = true, [8] = true }
    local db = ns.DB.new(E.data())
    local list = ns.TravelMemory.flights(db)
    assert.equals(3, #list)
    local byID = {}
    for _, f in ipairs(list) do byID[f.nodeID] = f end
    local a = byID[26]
    assert.equals("Auberdine", a.name)
    assert.equals(1439, a.mapID)
    assert.near(37.4, a.x, 0.01); assert.near(40.1, a.y, 0.01)
    assert.equals(1414, a.continent)
    assert.near(darkshore(37.4, 40.1).x, a.cx, 1e-9); assert.near(darkshore(37.4, 40.1).y, a.cy, 1e-9)
    assert.equals(1440, byID[28].mapID)
    assert.near(50, byID[28].x, 0.01); assert.near(50, byID[28].y, 0.01)
    assert.equals(1432, byID[8].mapID)
    assert.equals(1415, byID[8].continent)
    assert.near(50, byID[8].x, 0.01); assert.near(50, byID[8].y, 0.01)
    assert.is_nil(byID[27]); assert.is_nil(byID[32])
  end)

  it("flights() reuses its list until a node is added", function()
    local ns, c = setup({ types = { "CURRENT" }, nodes = { { nodeID = 28, slotIndex = 1 } }, forMap = {
      [1414] = {
        { nodeID = 26, name = "Auberdine", position = darkshore(50, 50) },
        { nodeID = 28, name = "Astranaar", position = { x = 0.425, y = 0.415 } },
      },
    } })
    ns.chardb.flights = { [26] = true }
    local db = ns.DB.new(E.data())
    local first = ns.TravelMemory.flights(db)
    local calls = c.forMapCalls
    assert.equals(1, #first)
    assert.equals(first, ns.TravelMemory.flights(db))
    assert.equals(calls, c.forMapCalls)
    ns.Events.dispatch("TAXIMAP_OPENED", 0) -- learns node 28
    local second = ns.TravelMemory.flights(db)
    assert.equals(2, #second)
    assert.is_true(c.forMapCalls > calls)
  end)

  it("flights() builds again after an early empty answer", function()
    local ns, c = setup({ forMap = { [1414] = {}, [1415] = {} } })
    ns.chardb.flights = { [26] = true }
    local db = ns.DB.new(E.data())
    assert.same({}, ns.TravelMemory.flights(db))
    c.forMap[1414] = { { nodeID = 26, name = "Auberdine", position = darkshore(50, 50) } }
    local list = ns.TravelMemory.flights(db)
    assert.equals(1, #list)
    assert.equals(26, list[1].nodeID)
  end)

  it("flights() builds again while a continent gives no answer", function()
    local ns, c = setup({ forMap = {
      [1414] = { { nodeID = 26, name = "Auberdine", position = darkshore(50, 50) } },
    } })
    ns.chardb.flights = { [26] = true, [8] = true }
    local db = ns.DB.new(E.data())
    assert.equals(1, #ns.TravelMemory.flights(db))
    c.forMap[1415] = { { nodeID = 8, name = "Thelsamar", position = { x = 0.585, y = 0.59 } } }
    local list = ns.TravelMemory.flights(db)
    assert.equals(2, #list)
    local calls = c.forMapCalls
    assert.equals(list, ns.TravelMemory.flights(db)) -- complete now: kept
    assert.equals(calls, c.forMapCalls)
  end)

  it("flights() keeps no list while a saved node is in no answer", function()
    local ns, c = setup({ forMap = {
      [1414] = { { nodeID = 26, name = "Auberdine", position = darkshore(50, 50) } },
      [1415] = {},
    } })
    ns.chardb.flights = { [26] = true, [999] = true } -- 999: on a continent the data lacks
    local db = ns.DB.new(E.data())
    assert.equals(1, #ns.TravelMemory.flights(db))
    local calls = c.forMapCalls
    assert.equals(1, #ns.TravelMemory.flights(db))
    assert.is_true(c.forMapCalls > calls)
  end)
end)

describe("TravelMemory: the Hearthstone", function()
  local BIND = { name = "Auberdine", mapID = 1439, x = 37, y = 44 }

  local function ready(o)
    local ns, c = setup(o)
    ns.chardb.bind = { name = BIND.name, mapID = BIND.mapID, x = BIND.x, y = BIND.y }
    return ns, c
  end

  it("returns the bind spot when the stone is in the bags, off cooldown and the bind is unchanged", function()
    local ns = ready()
    assert.same({ point = { mapID = 1439, x = 37, y = 44 }, name = "Auberdine" }, ns.TravelMemory.hearth())
  end)

  it("counts a cooldown of 1.5 s or less as the global cooldown, and an ended one as ready", function()
    local ns, c = ready({ start = 99.5, duration = 1.5 })
    assert.is_table(ns.TravelMemory.hearth())
    c.start, c.duration, c.now = 10, 900, 1000
    assert.is_table(ns.TravelMemory.hearth())
  end)

  it("is nil without the item", function()
    local ns, c = ready({ count = 0 })
    assert.is_nil(ns.TravelMemory.hearth())
    c.count = nil
    assert.is_nil(ns.TravelMemory.hearth())
  end)

  it("is nil on a 900 s cooldown", function()
    local ns = ready({ start = 95, duration = 900 })
    assert.is_nil(ns.TravelMemory.hearth())
  end)

  it("is nil when the cooldown start is secret (canaccessvalue false)", function()
    -- read, start 2 with a 1 s duration would be the global cooldown: ready
    local ns = ready({ start = 2, duration = 1, secret = { [2] = true }, noIssecret = true })
    assert.is_nil(ns.TravelMemory.hearth())
    ns = ready({ start = 2, duration = 1, secret = { [2] = true }, noCanaccess = true })
    assert.is_nil(ns.TravelMemory.hearth())
  end)

  it("is nil without a cooldown reading", function()
    local ns, c = ready()
    c.start, c.duration = nil, nil
    assert.is_nil(ns.TravelMemory.hearth())
  end)

  it("is nil without a bind record", function()
    local ns = setup()
    assert.is_nil(ns.TravelMemory.hearth())
  end)

  it("is nil when the bind name changed or is secret", function()
    local ns, c = ready({ bindName = "Darnassus" })
    assert.is_nil(ns.TravelMemory.hearth())
    c.bindName, c.secret = "Auberdine", { Auberdine = true }
    assert.is_nil(ns.TravelMemory.hearth())
    c.bindName = nil
    assert.is_nil(ns.TravelMemory.hearth())
  end)
end)

describe("TravelMemory: the bind spot", function()
  it("HEARTHSTONE_BOUND records the bind name at the player's position", function()
    local ns, _, env = setup({ bindName = "Auberdine", mapID = 1439, px = 0.3712, py = 0.4449 })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same({ name = "Auberdine", mapID = 1439, x = 37.1, y = 44.5 }, ns.chardb.bind)
    assert.same({}, env.errors)
  end)

  it("HEARTHSTONE_BOUND records nothing with a secret bind name or no position", function()
    local ns = setup({ secret = { Auberdine = true } })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.is_nil(ns.chardb.bind)
    local c
    ns, c = setup()
    c.px = nil
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.is_nil(ns.chardb.bind)
  end)

  it("hears casts of the player only: the other units' casts never reach Lua", function()
    local _, _, fenv = setup()
    assert.equals("player", fenv.frame.unitEvents.UNIT_SPELLCAST_SUCCEEDED)
    assert.is_nil(fenv.frame.events.UNIT_SPELLCAST_SUCCEEDED)
  end)

  it("a Hearthstone cast then PLAYER_ENTERING_WORLD within 70 s records the landing spot", function()
    local ns, c = setup({ bindName = "Auberdine", mapID = 1440, px = 0.1, py = 0.2 })
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now, c.mapID, c.px, c.py = 160, 1439, 0.37, 0.44
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.same({ name = "Auberdine", mapID = 1439, x = 37, y = 44 }, ns.chardb.bind)
    assert.same({ point = { mapID = 1439, x = 37, y = 44 }, name = "Auberdine" }, ns.TravelMemory.hearth())
  end)

  it("Astral Recall and ZONE_CHANGED_NEW_AREA work the same way", function()
    local ns, c = setup()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 556)
    c.now = 110
    ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
    assert.same({ name = "Auberdine", mapID = 1439, x = 37, y = 44 }, ns.chardb.bind)
  end)

  it("a landing in the same zone is heard by its subzone change", function()
    local ns, c = setup()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now = 105
    ns.Events.dispatch("ZONE_CHANGED_INDOORS")
    assert.is_table(ns.chardb.bind)
    ns = setup()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    ns.Events.dispatch("ZONE_CHANGED")
    assert.is_table(ns.chardb.bind)
  end)

  it("waits for the first event with a readable position inside the window", function()
    local ns, c = setup()
    c.px = nil
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now = 140
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
    c.now, c.px, c.py = 150, 0.37, 0.44
    ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
    assert.same({ name = "Auberdine", mapID = 1439, x = 37, y = 44 }, ns.chardb.bind)
  end)

  it("a landing after 70 s records nothing", function()
    local ns, c = setup()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now = 171
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
  end)

  it("a secret or missing bind name records nothing, and the watch ends at that landing", function()
    local ns, c = setup({ secret = { Auberdine = true } })
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now = 120
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
    c.secret, c.now, c.mapID = {}, 125, 1440
    ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
    assert.is_nil(ns.chardb.bind)
    ns, c = setup()
    c.bindName = nil
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
  end)

  it("a secret unit token is never compared: nothing is recorded", function()
    local ns, c, env = setup({ secret = { player = true } })
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.secret, c.now = {}, 110
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
    assert.same({}, env.errors)
  end)

  it("another spell, another unit's Hearthstone or a secret spell records nothing", function()
    local ns, c, env = setup()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 133)
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-guid", 8690)
    c.secret = { [8690] = true }
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.secret, c.now = {}, 110
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.is_nil(ns.chardb.bind)
    assert.same({}, env.errors)
  end)
end)

describe("TravelMemory: a bind on a map the data does not know (controller ruling B)", function()
  -- The player stands on 9999 (an inn's sub-map, unknown to the data) at 50,50; 9999's parent
  -- 9998 is unknown too, and 9998's parent is Darkshore (1439), where the player is at 37.1,44.5.
  local function onSubMap(o)
    local base = { mapID = 9999, px = 0.5, py = 0.5, parents = { [9999] = 9998, [9998] = 1439, [1439] = 1414 },
      positions = { [1439] = { 0.371, 0.445 } } }
    for k, v in pairs(o or {}) do base[k] = v end
    local ns, c, env = setup(base)
    ns.Advisor = { db = ns.DB.new(E.data()) }
    return ns, c, env
  end

  it("HEARTHSTONE_BOUND records the spot on the nearest parent the data knows", function()
    local ns, _, env = onSubMap()
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same({ name = "Auberdine", mapID = 1439, x = 37.1, y = 44.5 }, ns.chardb.bind)
    assert.same({}, env.errors)
  end)

  it("a Hearthstone landing on such a map is recorded on that parent too", function()
    local ns, c = onSubMap()
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    c.now = 130
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.same({ name = "Auberdine", mapID = 1439, x = 37.1, y = 44.5 }, ns.chardb.bind)
  end)

  it("keeps the player's own map when no parent is known or readable", function()
    local own = { name = "Auberdine", mapID = 9999, x = 50, y = 50 }
    -- no known parent
    local ns = onSubMap({ parents = { [9999] = 947 } })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same(own, ns.chardb.bind)
    -- a known parent without a position there
    ns = onSubMap({ positions = {} })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same(own, ns.chardb.bind)
    -- a secret parentMapID
    ns = onSubMap({ secret = { [9998] = true } })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same(own, ns.chardb.bind)
    -- no C_Map.GetMapInfo
    ns = onSubMap({ noMapInfo = true })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same(own, ns.chardb.bind)
    -- no data to know maps by
    local c
    ns, c = onSubMap()
    ns.Advisor = nil
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same(own, ns.chardb.bind)
    assert.is_nil(c.mapInfoCalls)
  end)

  it("a parent loop ends", function()
    local ns, _, env = onSubMap({ parents = { [9999] = 9998, [9998] = 9999 } })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same({ name = "Auberdine", mapID = 9999, x = 50, y = 50 }, ns.chardb.bind)
    assert.same({}, env.errors)
  end)

  -- Fix round 1 (Task 5 review I-2): one walk, shared with the Turn-in journey (UI/Journey.lua).
  it("TravelMemory.playerSpot is that walk: the spot on the nearest parent the data knows", function()
    local ns = onSubMap()
    assert.same({ 1439, 37.1, 44.5 }, { ns.TravelMemory.playerSpot() })
    ns = onSubMap({ parents = { [9999] = 947 } })
    assert.same({ 9999, 50, 50 }, { ns.TravelMemory.playerSpot() })
    ns = onSubMap({ px = false, positions = {} }) -- no readable position anywhere
    assert.same({}, { ns.TravelMemory.playerSpot() })
  end)

  it("a map the data knows asks for no parent", function()
    local ns, c = onSubMap({ mapID = 1439, px = 0.37, py = 0.44, positions = {} })
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same({ name = "Auberdine", mapID = 1439, x = 37, y = 44 }, ns.chardb.bind)
    assert.is_nil(c.mapInfoCalls)
  end)
end)

describe("TravelMemory: the run speed", function()
  it("is 7 yd/s with no reading", function()
    local ns = setup()
    assert.equals(7, ns.TravelMemory.speed())
  end)

  it("keeps the highest readable value and ignores a secret, zero or slower one", function()
    local ns, c, env = setup({ run = 14 })
    assert.equals(14, ns.TravelMemory.speed())
    c.run = 7
    assert.equals(14, ns.TravelMemory.speed())
    c.run, c.secret = 20, { [20] = true }
    assert.equals(14, ns.TravelMemory.speed())
    c.run = 0
    assert.equals(14, ns.TravelMemory.speed())
    assert.same({}, env.errors)
  end)

  it("is never below 7", function()
    local ns, c = setup({ run = 0 })
    assert.equals(7, ns.TravelMemory.speed())
    c.run = 4.2
    assert.equals(7, ns.TravelMemory.speed())
  end)

  it("remembers a speed seen when the player starts moving", function()
    local ns, c = setup({ run = 15.4 })
    ns.Events.dispatch("PLAYER_STARTED_MOVING")
    c.run = 7
    assert.equals(15.4, ns.TravelMemory.speed())
  end)
end)

describe("TravelMemory: the run speed kept for the character (1.7.0)", function()
  it("saves the fastest speed seen, up to the epic mount's, and reads it back after a reload", function()
    local ns, c = setup({ run = 11.2 })
    assert.equals(11.2, ns.TravelMemory.speed())
    assert.equals(11.2, ns.chardb.speed)
    c.run = 7
    ns.TravelMemory.speed()
    assert.equals(11.2, ns.chardb.speed)
    -- a new session: nothing seen yet, the saved speed is the floor
    local again = setup({ run = 7 })
    again.chardb.speed = 11.2
    assert.equals(11.2, again.TravelMemory.speed())
    -- a burst above the epic mount's speed is not saved as it is
    local fast = setup({ run = 20 })
    assert.equals(20, fast.TravelMemory.speed())
    assert.equals(14, fast.chardb.speed)
  end)

  it("ignores a saved value that is no number", function()
    local ns = setup({ run = 0 })
    ns.chardb.speed = "fast"
    assert.equals(7, ns.TravelMemory.speed())
  end)
end)

describe("TravelMemory: the swim speed", function()
  it("is GetUnitSpeed's fourth return when it is a readable speed, else nil", function()
    local ns, c, env = setup({ run = 14 })
    assert.is_nil(ns.TravelMemory.swimSpeed())
    c.swim = 4.72
    assert.equals(4.72, ns.TravelMemory.swimSpeed())
    -- the speed now, not the fastest seen (a swim speed buff ends)
    c.swim = 10.5
    assert.equals(10.5, ns.TravelMemory.swimSpeed())
    c.swim = 4.72
    assert.equals(4.72, ns.TravelMemory.swimSpeed())
    for _, bad in ipairs({ 0, -1, 0 / 0, math.huge, "4.72", true }) do
      c.swim = bad
      assert.is_nil(ns.TravelMemory.swimSpeed(), tostring(bad))
    end
    c.swim, c.secret = 6, { [6] = true }
    assert.is_nil(ns.TravelMemory.swimSpeed())
    assert.same({}, env.errors)
  end)
end)

describe("TravelMemory without the client APIs", function()
  it("gives the empty or nil answers with no error", function()
    local ns, env = addon.load(FILES)
    ns.chardb = { flights = { [26] = true },
      bind = { name = "Auberdine", mapID = 1439, x = 37, y = 44 } }
    local db = ns.DB.new(E.data())
    for _, e in ipairs({ "TAXIMAP_OPENED", "TAXI_NODE_STATUS_CHANGED", "TAXIMAP_CLOSED",
      "HEARTHSTONE_BOUND", "PLAYER_STARTED_MOVING" }) do
      ns.Events.dispatch(e)
    end
    ns.Events.dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 8690)
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
    assert.same({}, ns.TravelMemory.flights(db))
    assert.is_nil(ns.TravelMemory.hearth())
    assert.equals(7, ns.TravelMemory.speed())
    assert.is_nil(ns.TravelMemory.swimSpeed())
    assert.same({ [26] = true }, ns.chardb.flights)
    assert.same({ name = "Auberdine", mapID = 1439, x = 37, y = 44 }, ns.chardb.bind)
    assert.same({}, env.errors)
  end)

  it("records nothing and answers nil before the saved variables exist", function()
    local ns, c, env = setup({ types = { "CURRENT" }, nodes = { { nodeID = 26, slotIndex = 1 } } })
    ns.chardb = nil
    ns.Events.dispatch("TAXIMAP_OPENED", 0)
    ns.Events.dispatch("HEARTHSTONE_BOUND")
    assert.same({}, ns.TravelMemory.flights(ns.DB.new(E.data())))
    assert.is_nil(ns.TravelMemory.hearth())
    assert.is_nil(c.forMapCalls)
    assert.same({}, env.errors)
  end)
end)
