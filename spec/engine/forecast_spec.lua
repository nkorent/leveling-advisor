-- Engine/Forecast.lua (1.8.0): the zones ahead, worked out from the character's state now.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("Forecast on the shipped data", function()
  local ns, db
  local function orc(level)
    return { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = level, xp = 0,
      mapID = 1411, x = 43.3, y = 68.5, completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = false, dungeons = false } }
  end

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  it("a round plays the top zone's route on a copy and leaves the state as it was", function()
    local s = orc(1)
    local zone, after = ns.Forecast.round(db, s)
    assert.equals(1411, zone.mapID)
    assert.is_true(zone.turnins > 0 and zone.pickups > 0)
    assert.is_true(zone.level > 1 or zone.frac > 0)
    assert.same({}, s.completed)
    assert.same({}, s.log)
    assert.equals(1, s.level)
    assert.are_not.equal(s, after)
    assert.equals(zone.level, after.level)
    local done = 0
    for _ in pairs(after.completed) do done = done + 1 end
    assert.equals(zone.turnins, done)
    assert.is_nil(after.travelTo)
  end)

  it("lists the zones ahead in order, each reached at a level no lower than the one before", function()
    local zones = ns.Forecast.build(db, orc(1), nil, 14)
    assert.is_true(#zones >= 2)
    assert.equals(1411, zones[1].mapID)
    for i = 2, #zones do
      assert.are_not.equal(zones[i - 1].mapID, zones[i].mapID)
      assert.is_true(zones[i].level >= zones[i - 1].level)
      assert.is_table(db:zone(zones[i].mapID))
    end
  end)

  -- found by the forecast: with one quest at hand a new human's zone is not pinned, and Stormwind's
  -- deliveries (taken and handed in inside the city) ranked above it
  it("a new human starts in Elwynn, not with Stormwind's deliveries", function()
    local s = orc(1)
    s.faction, s.raceMask, s.mapID, s.x, s.y = "Alliance", 1, 1429, 48.2, 42.9
    local rec = ns.Engine.compute(db, s)
    assert.equals(1429, rec.zones[1].mapID)
    assert.equals(1429, ns.Forecast.round(db, s, rec).mapID)
  end)

  it("is the same for the same state", function()
    assert.same(ns.Forecast.build(db, orc(20), nil, 4), ns.Forecast.build(db, orc(20), nil, 4))
  end)

  it("has nothing for a character with no zone to go to", function()
    assert.same({}, ns.Forecast.build(db, orc(60), { zones = {} }, 3))
  end)
end)
