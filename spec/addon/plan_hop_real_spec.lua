-- 1.7.0: a flight inside the route's zone (the owner: "its sometimes easier ... taking a flight
-- path, that should be accounted for"). On the shipped data: a Horde character at Grom'gol whose
-- current step is in Booty Bay, with both flight points known, is led to the flight master and
-- flown there (PlanLegs hop: the plan's legs, as from away); a step close by stays a walk.
-- Skipped without the data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local STV = 1434
local GROMGOL = { nodeID = 1, name = "Grom'gol, Stranglethorn", mapID = STV, x = 32.5, y = 29.3 }
local BOOTY = { nodeID = 2, name = "Booty Bay, Stranglethorn", mapID = STV, x = 26.9, y = 77.1 }

;(H.haveData() and describe or pending)("A flight inside the route's zone, on the shipped data (1.7.0)", function()
  local ns, env, db, flights, taxi

  before_each(function()
    ns, env = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    flights, taxi = { GROMGOL, BOOTY }, false
    ns.TravelMemory.opts = function() return { speed = 11.2, flights = flights, hearth = { point = { STV, 30, 30 } } } end
    ns.Util.onTaxi = function() return taxi end
  end)

  local function state(x, y)
    return { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 37, mapID = STV, x = x, y = y }
  end
  local function plan() return { mapID = STV, leg = 1, refs = {} } end

  it("flies to a step across the zone, and the step is the target again after the landing", function()
    local p, step = plan(), { mapID = STV, x = 27.6, y = 77.3 }
    ns.PlanLegs.hop(p, state(32.2, 28.4), db, step)
    assert.is_table(p.legs)
    assert.equal(1, #p.legs)
    local leg = ns.Advisor.leg(p)
    assert.same({ "flight", STV, STV }, { leg.kind, leg.mapID, leg.to })
    assert.near(32.5, leg.x, 0.01)
    -- the same step on later results: the legs are kept, not made again
    local legs = p.legs
    ns.PlanLegs.hop(p, state(32.4, 29.0), db, step)
    assert.equal(legs, p.legs)
    -- landed in Booty Bay
    ns.PlanLegs.hop(p, state(26.9, 77.0), db, step)
    assert.is_nil(p.legs)
    assert.is_nil(ns.Advisor.leg(p))
    assert.same({}, env.errors)
  end)

  it("walks to a step close by, and without two known flight points", function()
    local p = plan()
    ns.PlanLegs.hop(p, state(32.2, 28.4), db, { mapID = STV, x = 30.0, y = 22.8 })
    assert.is_nil(p.legs)
    flights = { GROMGOL }
    p = plan()
    ns.PlanLegs.hop(p, state(32.2, 28.4), db, { mapID = STV, x = 27.6, y = 77.3 })
    assert.is_nil(p.legs)
    assert.same({}, env.errors)
  end)

  it("looks again when the current step changes", function()
    local p = plan()
    ns.PlanLegs.hop(p, state(32.2, 28.4), db, { mapID = STV, x = 27.6, y = 77.3 })
    assert.is_table(p.legs)
    ns.PlanLegs.hop(p, state(32.2, 28.4), db, { mapID = STV, x = 30.0, y = 22.8 })
    assert.is_nil(p.legs)
  end)
end)
