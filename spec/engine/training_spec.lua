-- Engine/Training.lua (1.8.0, the owner 2026-12-09: "treba uzet u obzir i training skillova i kad
-- to pokupiti"): when class training is due and which trainer is visited on the way.
local H = require("spec.helpers.engine")

describe("Training", function()
  local ns, db
  local function state(over)
    local s = { faction = "Horde", classFile = "WARRIOR", level = 12, trained = 10, mapID = 1411, x = 50, y = 50 }
    for k, v in pairs(over or {}) do s[k] = v end
    return s
  end

  setup(function()
    ns = H.load()
    db = H.dbWith(ns, function(data)
      data.zones[1411] = data.zones[1411] or { name = "Durotar", continent = 1414, kind = "zone", live = true }
      data.zones[1454] = { name = "Orgrimmar", continent = 1414, kind = "city", live = true, faction = 2 }
      data.trainers = { format = 1,
        WARRIOR = "3169\t2\t1411\t54.2\t42.6\tTarshaw Jaggedscar\n3353\t2\t1454\t80\t32.5\tGrezz Ragefist\n"
          .. "911\t1\t1411\t50.1\t50\tLlane Beshere" }
    end)
  end)

  it("is due at the newest training level above the level trained at", function()
    assert.equals(12, ns.Training.due(state()))
    assert.equals(12, ns.Training.due(state({ level = 13 })))
    assert.equals(16, ns.Training.due(state({ level = 17 })))
    assert.is_nil(ns.Training.due(state({ trained = 12 })))
    assert.is_nil(ns.Training.due(state({ level = 13, trained = 12 })))
  end)

  it("is never due below the first training level or for a character not seen yet", function()
    assert.is_nil(ns.Training.due(state({ level = 3, trained = 1 })))
    assert.equals(4, ns.Training.due(state({ level = 4, trained = 1 })))
    assert.is_nil(ns.Training.due(state({ trained = false })))
    assert.is_nil(ns.Training.due(state({ level = false })))
  end)

  it("knows the character's trainers: their class's and their side's", function()
    assert.is_true(ns.Training.isTrainer(db, state(), 3169))
    assert.is_false(ns.Training.isTrainer(db, state(), 911)) -- the Alliance's
    assert.is_false(ns.Training.isTrainer(db, state({ classFile = "MAGE" }), 3169))
  end)

  it("stops at a trainer within reach of where the character stands", function()
    local t, due = ns.Training.stop(db, state({ x = 54, y = 43 }))
    assert.equals(3169, t.id)
    assert.equals(12, due)
  end)

  it("does not cross the zone for one level of skills, but does once they pile up", function()
    assert.is_nil(ns.Training.stop(db, state({ x = 40, y = 90 })))
    local t = ns.Training.stop(db, state({ x = 40, y = 90, level = 14 }))
    assert.equals(3169, t.id)
  end)

  it("stops at the trainer of the city the character stands in, from anywhere in it", function()
    local t = ns.Training.stop(db, state({ mapID = 1454, x = 20, y = 80 }))
    assert.equals(3353, t.id)
  end)

  it("has no stop when nothing is due, in a zone without a trainer, or without a position", function()
    assert.is_nil(ns.Training.stop(db, state({ x = 54, y = 43, trained = 12 })))
    assert.is_nil(ns.Training.stop(db, state({ mapID = 1413 })))
    assert.is_nil(ns.Training.stop(db, state({ x = false })))
  end)
end)

;(H.haveData() and describe or pending)("Training on the shipped data", function()
  it("every class has a trainer of each side in a city", function()
    local ns = H.load()
    H.loadData(ns)
    local db = ns.DB.new(ns.Data)
    local sides = { PALADIN = { 1 }, SHAMAN = { 2 } }
    for _, class in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
      for _, side in ipairs(sides[class] or { 1, 2 }) do
        local found = false
        for _, t in ipairs(db:trainers(class)) do
          local z = db:zone(t.mapID)
          if (t.faction == side or t.faction == 3) and z and z.kind == "city" then found = true end
        end
        assert.is_true(found, class .. " side " .. side)
      end
    end
  end)
end)
