local H = require("spec.helpers.engine")

-- Geo.zoneAt / Geo.fromContinent (0.7.0 Task 2): continent points (0-1) back to zone points.
describe("Geo continent points", function()
  local ns, db, Geo
  before_each(function()
    ns = H.load()
    db = ns.DB.new(H.data())
    Geo = ns.Geo
  end)

  -- The fixture plus zone 9001, a small live zone inside Darkshore's rect (0.38-0.52, 0.12-0.33).
  local function withSmallZone(edit)
    return H.dbWith(ns, function(data)
      data.zones[9001] = { name = "Small", continent = 1414, live = true, yards = { 600, 400 },
        rect = { 0.40, 0.45, 0.15, 0.20 }, links = {} }
      if edit then edit(data) end
    end)
  end

  it("fromContinent is the inverse of continentPoint", function()
    for _, p in ipairs({ { 1439, 37.4, 40.1 }, { 1440, 0, 100 }, { 1432, 61.2, 3.3 } }) do
      local _, cx, cy = Geo.continentPoint(db, p[1], p[2], p[3])
      local x, y = Geo.fromContinent(db, p[1], cx, cy)
      assert.near(p[2], x, 0.01)
      assert.near(p[3], y, 0.01)
    end
  end)

  it("fromContinent is nil without the zone's rect", function()
    assert.is_nil(Geo.fromContinent(db, 424242, 0.4, 0.2))
    assert.is_nil(Geo.fromContinent(db, nil, 0.4, 0.2))
    assert.is_nil(Geo.fromContinent(db, 1439, nil, 0.2))
    local d2 = H.dbWith(ns, function(data) data.zones[1439].rect = { 0, 0, 0, 0 } end)
    assert.is_nil(Geo.fromContinent(d2, 1439, 0.4, 0.2))
  end)

  it("zoneAt finds the zone whose rect holds the point", function()
    local _, cx, cy = Geo.continentPoint(db, 1439, 37.4, 40.1)
    assert.equals(1439, Geo.zoneAt(db, 1414, cx, cy))
    _, cx, cy = Geo.continentPoint(db, 1440, 50, 50)
    assert.equals(1440, Geo.zoneAt(db, 1414, cx, cy))
    _, cx, cy = Geo.continentPoint(db, 1432, 50, 50)
    assert.equals(1432, Geo.zoneAt(db, 1415, cx, cy))
  end)

  it("zoneAt picks the zone the point sits most centrally in (controller ruling A)", function()
    local d2 = withSmallZone()
    -- (0.42, 0.17): 40,40 in the small zone (margin 40), 28.6,23.8 in Darkshore (margin 23.8)
    assert.equals(9001, Geo.zoneAt(d2, 1414, 0.42, 0.17))
    -- (0.449, 0.199): 98,98 in the small zone (margin 2), 49.3,37.6 in Darkshore (margin 37.6)
    assert.equals(1439, Geo.zoneAt(d2, 1414, 0.449, 0.199))
    assert.equals(1439, Geo.zoneAt(d2, 1414, 0.50, 0.30)) -- in Darkshore, outside the small zone
  end)

  it("zoneAt breaks a tie by the smaller rect, then the lower map ID", function()
    local d2 = withSmallZone(function(data)
      data.zones[9002] = { name = "Twin", continent = 1414, live = true, rect = { 0.40, 0.45, 0.15, 0.20 }, links = {} }
      data.zones[9000] = { name = "Wide", continent = 1414, live = true, rect = { 0.35, 0.50, 0.10, 0.25 }, links = {} }
    end)
    -- (0.425, 0.175) is the centre of 9001, 9002 and 9000: margin 50 in each
    assert.equals(9001, Geo.zoneAt(d2, 1414, 0.425, 0.175))
  end)

  it("continents lists the continents of the live zones with a rect, ascending", function()
    assert.same({ 1414, 1415 }, Geo.continents(db))
    local d2 = H.dbWith(ns, function(data) data.zones[1432].live = false end)
    assert.same({ 1414 }, Geo.continents(d2))
    assert.equals(Geo.continents(db), Geo.continents(db)) -- built once per DB
  end)

  it("zoneAt is nil off every rect, on another continent, or without a point", function()
    assert.is_nil(Geo.zoneAt(db, 1414, 0.95, 0.95))
    assert.is_nil(Geo.zoneAt(db, 1415, 0.45, 0.225)) -- Darkshore's centre, asked on the other continent
    assert.is_nil(Geo.zoneAt(db, 424242, 0.45, 0.225))
    assert.is_nil(Geo.zoneAt(db, 1414, nil, 0.2))
    assert.is_nil(Geo.zoneAt(db, nil, 0.45, 0.225))
  end)

  it("zoneAt skips a zone that is not live, has no rect, or is a battleground", function()
    local d2 = withSmallZone(function(data) data.zones[9001].live = false end)
    assert.equals(1439, Geo.zoneAt(d2, 1414, 0.42, 0.17))
    d2 = withSmallZone(function(data) data.zones[9001].rect = { 0.42, 0.42, 0.17, 0.17 } end)
    assert.equals(1439, Geo.zoneAt(d2, 1414, 0.42, 0.17))
    d2 = withSmallZone(function(data) data.zones[9001].kind = "battleground" end)
    assert.equals(1439, Geo.zoneAt(d2, 1414, 0.42, 0.17))
  end)

  it("zoneAt answers for each DB its own data", function()
    local d2 = withSmallZone()
    assert.equals(9001, Geo.zoneAt(d2, 1414, 0.42, 0.17))
    assert.equals(1439, Geo.zoneAt(db, 1414, 0.42, 0.17))
  end)

  it("zoneAt plus fromContinent give a zone point that continentPoint maps back", function()
    local d2 = withSmallZone()
    local mapID = Geo.zoneAt(d2, 1414, 0.43, 0.16)
    local x, y = Geo.fromContinent(d2, mapID, 0.43, 0.16)
    assert.near(60, x, 1e-9)
    assert.near(20, y, 1e-9)
    local c, cx, cy = Geo.continentPoint(d2, mapID, x, y)
    assert.equals(1414, c)
    assert.near(0.43, cx, 1e-9)
    assert.near(0.16, cy, 1e-9)
  end)
end)

-- The shipped zone data: zone rects are overlapping bounding boxes (Durotar's reaches over the
-- Barrens). Skipped when the generated data is absent.
local function shippedZones()
  local f = io.open("LevelingAdvisor/Data/Zones.lua", "r")
  if not f then return nil end
  f:close()
  local ns = H.load()
  assert(loadfile("LevelingAdvisor/Data/Zones.lua"))("LevelingAdvisor", ns)
  return ns, ns.DB.new({ zones = ns.Data.zones, continents = ns.Data.continents, quests = {} })
end

;(shippedZones() and describe or pending)("Geo.zoneAt on the shipped zones", function()
  it("puts each flight point in its own zone, not in a neighbour's overlapping rect", function()
    local ns, db = shippedZones()
    local Geo = ns.Geo
    for _, p in ipairs({
      { 1413, 51.5, 30.3, "the Crossroads (inside Durotar's rect)" },
      { 1453, 66.3, 62.1, "Stormwind's flight master (inside Elwynn's rect)" },
      { 1454, 49.6, 59.2, "Orgrimmar's flight master (inside Durotar's rect)" },
      { 1455, 55.5, 47.8, "Ironforge's gryphon master (inside Dun Morogh's rect)" },
      { 1429, 42.0, 65.0, "Goldshire" },
    }) do
      local c, cx, cy = Geo.continentPoint(db, p[1], p[2], p[3])
      local mapID = Geo.zoneAt(db, c, cx, cy)
      assert.equals(p[1], mapID, p[4])
      local x, y = Geo.fromContinent(db, mapID, cx, cy)
      assert.near(p[2], x, 0.01, p[4]); assert.near(p[3], y, 0.01, p[4])
    end
  end)
end)
