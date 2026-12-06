-- 1.4.0 (the owner, 2026-12-06: "zasto mi ne govori da pokupljam stvari usput kao crystale razne
-- boje?", and an "All the time" line with the items' icons and counts): the objects an objective is
-- gathered from stand all over a zone (Data/Spawns.lua), not only at its one data point.
--   * Along.near finds the spawn nearest the way, not only the data point.
--   * Along.anywhere lists the log's gathered objectives whose objects stand all over the zone
--     (Tuning.ALONG_WIDE_MIN spawns or more, spread Tuning.ALONG_WIDE_SPREAD % of the map or more);
--     Along.near leaves those out in that zone (they are on the "All the time" line).
-- Map 1 on continent 7, 1,000 yd a side: map point (x, y) at world (10x, 10y).
local H = require("spec.helpers.engine")

local ns = H.load()
local Along, T = ns.Along, ns.Tuning

local function world(p)
  if p.mapID ~= 1 then return nil end
  return 7, p.x * 10, p.y * 10
end

local function Q(name, objectives, points)
  local r = {}
  r[1] = name; r[2] = 3; r[5] = 1; r[6] = 10; r[7] = 1; r[8] = 1; r[9] = 0
  r[11] = { 1, 500, 1, 90, 90 }; r[12] = { 1, 500, 1, 90, 90 }
  r[13] = points; r[26] = objectives
  return r
end

-- an item found in object `oid`
local function found(item, name, count, oid) return { 3, item, name, count, { name }, 2, nil, { oid } } end

-- 12 spawns spread over the whole map, and one by the way below (y 50)
local WIDE = {}
for i = 0, 11 do WIDE[#WIDE + 1] = 5 + 8 * i; WIDE[#WIDE + 1] = (i % 2 == 0) and 10 or 90 end
WIDE[#WIDE + 1] = 50; WIDE[#WIDE + 1] = 50.5 -- and one right by the way

local db = ns.DB.new({
  zones = { [1] = { name = "Map One", live = true, yards = { 1000, 1000 }, links = {} } },
  continents = {}, npcs = {}, meta = {}, dungeons = {},
  quests = {
    -- its one data point far off the way; a spawn of its object right by it
    [201] = Q("Bright Caps", { found(5101, "Bright Cap", 4, 9001) }, { { 1, 50, 90, 1 } }),
    -- its objects all over the map
    [202] = Q("Power Crystals", { found(5102, "Red Power Crystal", 7, 9002), found(5103, "Blue Power Crystal", 7, 9003) },
      { { 1, 20, 20, 1 }, { 1, 20, 20, 2 } }),
    -- three spawns only: not all over the map
    [203] = Q("Few Stones", { found(5104, "Odd Stone", 3, 9004) }, { { 1, 30, 90, 1 } }),
    -- a kill
    [204] = Q("Wolves", { { 1, 6001, "Gray Wolf", 8 } }, { { 1, 50, 50, 1 } }),
  },
  spawns = {
    format = 1,
    [9001] = { [1] = { 50, 90, 40, 51 } },
    [9002] = { [1] = WIDE },
    [9003] = { [1] = WIDE },
    [9004] = { [1] = { 30, 90, 70, 90, 50, 95 } },
  },
})

local function state(log)
  return { log = log or { [201] = { complete = false }, [202] = { complete = false }, [203] = { complete = false },
    [204] = { complete = false } }, completed = {} }
end

-- the way along y = 500 from x = 100 to x = 900
local function near(s, opts)
  opts = opts or {}
  opts.world, opts.continent = world, 7
  local list, n = Along.near(db, s, {}, 100, 500, 900, 500, nil, opts)
  local out = {}
  for k = 1, n do out[k] = list[k].questID .. ":" .. list[k].objectiveIndex end
  return out, list, n
end

describe("Along with the objects' spawns (1.4.0)", function()
  it("finds an objective by a spawn of its object near the way, not only its data point", function()
    local ids, list = near(state({ [201] = { complete = false } }))
    assert.same({ "201:1" }, ids)
    assert.same({ 1, 40, 51 }, { list[1].point.mapID, list[1].point.x, list[1].point.y })
  end)

  it("lists the objectives whose objects stand all over the zone, with their items", function()
    local list, n = Along.anywhere(db, state(), 1)
    assert.equal(2, n)
    assert.same({ 202, 1, 5102, "Red Power Crystal", 7 },
      { list[1].questID, list[1].objectiveIndex, list[1].itemID, list[1].name, list[1].need })
    assert.same({ 202, 2, 5103 }, { list[2].questID, list[2].objectiveIndex, list[2].itemID })
  end)

  it("leaves out finished objectives, complete quests, other zones and quests not in the log", function()
    local s = state({ [202] = { complete = false, objectives = { { finished = true }, { finished = false } } } })
    local list, n = Along.anywhere(db, s, 1)
    assert.equal(1, n)
    assert.equal(2, list[1].objectiveIndex)
    assert.equal(0, select(2, Along.anywhere(db, state({ [202] = { complete = true } }), 1)))
    assert.equal(0, select(2, Along.anywhere(db, state(), 2)))
    assert.equal(0, select(2, Along.anywhere(db, state({}), 1)))
  end)

  it("leaves the objectives all over the player's zone off the along lines there", function()
    -- a spawn of the crystals right by the way
    local ids = near(state({ [202] = { complete = false } }), { wideZone = 1 })
    assert.same({}, ids)
    local without = near(state({ [202] = { complete = false } }), { wideZone = 2 })
    assert.is_true(#without >= 1)
  end)

  it("is fail-soft without spawns data", function()
    local bare = ns.DB.new({ zones = {}, continents = {}, npcs = {}, meta = {}, dungeons = {}, quests = {} })
    assert.equal(0, select(2, Along.anywhere(bare, state(), 1)))
    assert.equal(0, select(2, Along.anywhere(nil, state(), 1)))
  end)
end)
