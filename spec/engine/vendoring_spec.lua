-- Engine/Vendoring.lua (1.11.0; the owner, 2026-12-13): when the guide stops at a vendor, and at
-- which one. A synthetic world: maps 1 (a zone) and 2 (a city), each 1,000 yd a side.
local H = require("spec.helpers.engine")

local ns = H.load()
local V, T = ns.Vendoring, ns.Tuning

local db = ns.DB.new({
  zones = { [1] = { name = "Map One", live = true, yards = { 1000, 1000 }, links = {} },
    [2] = { name = "City", live = true, kind = "city", yards = { 1000, 1000 }, links = {} } },
  continents = {}, npcs = {}, meta = {}, dungeons = {}, quests = {},
  vendors = { format = 1,
    [1] = "10\t2\t0\t45\t50\tGrocer\n11\t2\t1\t56\t50\tSmith\n12\t1\t1\t50.5\t50\tAlliance Smith\n13\t3\t1\t95\t95\tFar Smith",
    [2] = "20\t3\t1\t90\t90\tCity Smith" },
})

local function state(over)
  local s = { faction = "Horde", mapID = 1, x = 50, y = 50, bagsFree = 20, durability = 1 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function stop(over)
  local v, what = V.stop(db, state(over))
  return v and v.name, what
end

describe("Vendoring", function()
  it("reads the vendors of a map", function()
    local list = db:vendors(1)
    assert.equal(4, #list)
    assert.same({ id = 11, faction = 2, repairs = true, mapID = 1, x = 56, y = 50, name = "Smith" }, list[2])
    assert.is_false(list[1].repairs)
    assert.same({}, db:vendors(99))
  end)

  it("is due with few free bag slots or worn gear, and not without the client's answer", function()
    assert.is_nil(V.due(state()))
    assert.is_nil(V.due({}))
    assert.same({ sell = true, repair = false, urgent = false }, V.due(state({ bagsFree = T.VENDOR_BAGS_FREE })))
    assert.same({ sell = false, repair = true, urgent = false }, V.due(state({ durability = T.VENDOR_DURABILITY })))
    assert.is_true(V.due(state({ bagsFree = 0 })).urgent)
    assert.is_true(V.due(state({ durability = 0.05 })).urgent)
  end)

  it("sells at the nearest vendor of the character's side, at one who repairs when that is close", function()
    assert.is_nil(stop())
    -- the grocer 50 yd away, the smith 60: the smith is within the extra
    assert.same({ "Smith", "sell" }, { stop({ bagsFree = 3 }) })
    -- the grocer 150 yd from here, the smith 260: the grocer
    assert.same({ "Grocer", "sell" }, { stop({ bagsFree = 3, x = 30 }) })
    assert.same({ "Alliance Smith", "sell" }, { stop({ bagsFree = 3, faction = "Alliance" }) })
  end)

  it("repairs only at one who repairs, and does both when both are due", function()
    assert.same({ "Smith", "repair" }, { stop({ durability = 0.2 }) })
    assert.same({ "Smith", "both" }, { stop({ durability = 0.2, bagsFree = 1 }) })
  end)

  it("stops near one, anywhere in a city, and anywhere in the zone once it is urgent", function()
    assert.is_nil(stop({ bagsFree = 3, x = 10, y = 10 }))
    assert.same({ "Grocer", "sell" }, { stop({ bagsFree = 0, x = 10, y = 50 }) })
    assert.same({ "City Smith", "sell" }, { stop({ bagsFree = 3, mapID = 2, x = 10, y = 10 }) })
    assert.is_nil(stop({ bagsFree = 3, mapID = 99 }))
  end)

  it("ends once the character has opened a vendor's window, unless a repair still waits", function()
    assert.is_nil(stop({ bagsFree = 3, vendorSeen = "sell" }))
    assert.is_nil(stop({ bagsFree = 3, durability = 0.2, vendorSeen = "repair" }))
    assert.same({ "Smith", "both" }, { stop({ bagsFree = 3, durability = 0.2, vendorSeen = "sell" }) })
  end)
end)
