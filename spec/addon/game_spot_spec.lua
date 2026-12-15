-- 1.14.2, the owner's report of Mount Hyjal (2026-12-15): the data knows no objective place for
-- about half of that zone's quests, so the route could only say "pick up" and "turn in" and led
-- back and forth. A quest in progress without a place in the data gets the game's own (the
-- quest's marker on the game's map, C_QuestLog.GetQuestsOnMap): the snapshot puts it in the log
-- entry (`spot`), and the route goes there before the turn-in. Without the API, or where the game
-- shows no place, nothing changes.
local addon = require("spec.helpers.addon")
local H = require("spec.helpers.engine")

local HERBS, KITS, KNOWN, DUNGEON = 9701, 9702, 9703, 9704
local ZONE = 1439

-- A quest of NPC `npc` at (gx, 42), handed in there; `points`: its objective points (nil: none).
local function row(name, npc, gx, points, flags)
  return { name, 1, nil, nil, 13, 18, 1, ZONE, flags or 0, nil, { 1, npc, ZONE, gx, 42.0 }, { 1, npc, ZONE, gx, 42.0 },
    points, "Collect 10 Dried Hanging Herbs.", nil, nil, 1000, 1 }
end

local function data()
  local d = { quests = {}, npcs = {}, zones = {} }
  d.quests[HERBS] = row("Herbs of the Hollow", 3601, 40.0)
  d.quests[KITS] = row("Kits and Cats", 3602, 40.0)
  d.quests[KNOWN] = row("A Known Place", 3603, 40.0, { { ZONE, 70.0, 70.0 } })
  d.npcs[3601] = { "Fennar Mossmane", 1, 18, { { ZONE, 40.0, 42.0 } } }
  d.npcs[3602] = { "Shalla'kal", 1, 18, { { ZONE, 40.0, 42.0 } } }
  d.npcs[3603] = { "Someone", 1, 18, { { ZONE, 40.0, 42.0 } } }
  return d
end

local function fakeApi(log, over)
  local api = {
    faction = function() return "Alliance" end, race = function() return 4 end,
    class = function() return "DRUID", 11 end, level = function() return 18 end,
    xp = function() return 0 end, xpMax = function() return 7300 end,
    mapID = function() return ZONE end, position = function() return 0.40, 0.42 end,
    completed = function() return {} end, logEntries = function() return log end,
    greyAtOrBelow = function() return nil end,
  }
  for k, v in pairs(over or {}) do api[k] = v end
  return api
end

describe("The game's place for a quest the data has none for", function()
  local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua", "Core/DB.lua" }
  local SECRET = {}
  local ns, db

  before_each(function()
    ns = addon.load(FILES, { issecretvalue = function(v) return rawequal(v, SECRET) end })
    ns.db = { settings = {}, recorder = { xp = {} } }
    db = ns.DB.new(data())
  end)

  local function snapshot(log, over)
    return ns.Adapter.snapshot(fakeApi(log, over), ns.db, { ignored = {} }, db)
  end

  it("is put in the log entry of a quest in progress without a point, asked once per zone", function()
    local asked = {}
    local log = { [HERBS] = { complete = false }, [KITS] = { complete = false }, [KNOWN] = { complete = false } }
    local herbs = log[HERBS]
    local s = snapshot(log, { questSpots = function(mapID)
      asked[#asked + 1] = mapID
      return { [HERBS] = { 22.5, 71.3 }, [KNOWN] = { 1.0, 1.0 } }
    end })
    assert.same({ ZONE }, asked)
    assert.same({ mapID = ZONE, x = 22.5, y = 71.3 }, s.log[HERBS].spot)
    assert.is_nil(s.log[KITS].spot)    -- the game shows none
    assert.is_nil(s.log[KNOWN].spot)   -- the data has its place
    assert.same({ complete = false }, herbs) -- the client's entry is left as it was
  end)

  it("is not asked for a complete quest, and nothing changes without the API or its answer", function()
    local s = snapshot({ [HERBS] = { complete = true } }, { questSpots = function() error("not asked") end })
    assert.is_nil(s.log[HERBS].spot)
    s = snapshot({ [HERBS] = { complete = false } })
    assert.is_nil(s.log[HERBS].spot)
    s = snapshot({ [HERBS] = { complete = false } }, { questSpots = function() return nil end })
    assert.is_nil(s.log[HERBS].spot)
    s = snapshot({ [HERBS] = { complete = false } }, { questSpots = function() error("broken") end })
    assert.is_nil(s.log[HERBS].spot)
  end)

  it("reads the client's list: 0-1 to 0-100, secret or off-map entries left out", function()
    local list = { { questID = HERBS, x = 0.2251, y = 0.713 }, { questID = KITS, x = SECRET, y = 0.5 },
      { questID = KNOWN, x = 0, y = 0 }, SECRET }
    local env = { issecretvalue = function(v) return rawequal(v, SECRET) end,
      C_QuestLog = { GetQuestsOnMap = function(mapID) return mapID == ZONE and list or nil end } }
    local n = addon.load(FILES, env)
    assert.same({ [HERBS] = { 22.5, 71.3 } }, n.Adapter.questSpots(ZONE))
    assert.is_nil(n.Adapter.questSpots(1))
    assert.is_nil(n.Adapter.questSpots(nil))
  end)
end)

describe("The route with the game's place", function()
  local ns, db

  before_each(function()
    ns = H.load()
    db = ns.DB.new(data())
  end)

  local function seq(log)
    local state = { faction = "Alliance", raceMask = 4, classFile = "DRUID", classMask = 1024, level = 18, xp = 0, xpMax = 1,
      mapID = ZONE, x = 40.0, y = 42.0, completed = {}, log = log, ignored = {}, recordedXP = {}, settings = {} }
    local out = {}
    for _, step in ipairs(ns.Route.forZone(db, state, ZONE, ns.Candidates.build(db, state), { improve = false })) do
      for _, a in ipairs(step.actions) do
        if a[1] == HERBS then out[#out + 1] = a[2] .. "@" .. step.x .. "," .. step.y end
      end
    end
    return table.concat(out, " ")
  end

  it("goes to it before the turn-in", function()
    assert.equal("objective@22.5,71.3 turnin@40,42",
      seq({ [HERBS] = { complete = false, spot = { mapID = ZONE, x = 22.5, y = 71.3 } } }))
  end)

  it("has no step for the quest without it, and only the turn-in once it is complete", function()
    assert.equal("", seq({ [HERBS] = { complete = false } }))
    assert.equal("turnin@40,42", seq({ [HERBS] = { complete = true, spot = { mapID = ZONE, x = 22.5, y = 71.3 } } }))
  end)
end)
