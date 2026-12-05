-- The owner's case (2026-12-05) on the shipped data: a Horde character with A Sticky Situation (77)
-- and Ripple Recovery (650) done for Gilveradin Sunchaser (The Hinterlands 26.7, 48.6) and The
-- Atal'ai Exile (1429; 33.8, 75.2, lower down). In a straight line Hammerfall's flight master is
-- the nearer, but its pass into The Hinterlands is the eastern one: the way is the flight to Tarren
-- Mill and the road from Hillsbrad. Data/Passes.lua is loaded on top of the shipped data. Skipped
-- when the generated data is absent.
local H = require("spec.helpers.engine")

local ADDON = "LevelingAdvisor"
local PASSES = "LevelingAdvisor/Data/Passes.lua"

;(H.haveData() and H.exists(PASSES) and describe or pending)("The way through the passes on the shipped data (1.3.0)", function()
  local ns, db

  setup(function()
    ns = H.load()
    H.loadData(ns)
    assert(loadfile(PASSES))(ADDON, ns)
    db = ns.DB.new(ns.Data)
  end)

  local DONE = { [77] = { complete = true }, [650] = { complete = true }, [1429] = { complete = true } }
  local FLIGHTS = {
    { nodeID = 11, name = "Undercity, Tirisfal", mapID = 1458, x = 63.3, y = 48.6 },
    { nodeID = 13, name = "Tarren Mill, Hillsbrad", mapID = 1424, x = 60.1, y = 18.6 },
    { nodeID = 17, name = "Hammerfall, Arathi", mapID = 1417, x = 73.0, y = 32.6 },
  }

  local function horde(mapID, x, y)
    return { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 44, xp = 0, xpMax = 1,
      mapID = mapID, x = x, y = y, completed = {}, log = DONE, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true } }
  end

  local function flightTo(plan)
    for _, s in ipairs(plan.steps) do
      if s.kind == "flight" then return s.to, s end
    end
  end

  local function turnin(plan, quest)
    for _, s in ipairs(plan.steps) do
      if s.kind == "turnin" then
        for _, q in ipairs(s.quests) do
          if q == quest then return s end
        end
      end
    end
  end

  it("flies to Tarren Mill and walks the road from Hillsbrad into The Hinterlands", function()
    local plan = assert(ns.Journey.plan(db, horde(1458, 63, 48), { flights = FLIGHTS }))
    assert.equal(1424, (flightTo(plan)))
    local gil = assert(turnin(plan, 77))
    assert.is_table(gil.via)
    local P = ns.Passes.get()
    local first = gil.via[1]
    assert.same({ 1424, 1425 }, { P.from[first], P.to[first] })
    assert.same({ 650, 77 }, { gil.quests[2], gil.quests[1] }) -- both at Gilveradin
    assert.is_table(turnin(plan, 1429))
  end)

  it("flew to Hammerfall without the passes (the 1.2.0 plan, across the mountains)", function()
    local get = ns.Passes.get
    ns.Passes.get = function() return nil end
    local ok, plan = pcall(ns.Journey.plan, db, horde(1458, 63, 48), { flights = FLIGHTS })
    ns.Passes.get = get
    assert.is_true(ok, plan)
    assert.equal(1417, (flightTo(plan)))
  end)
end)
