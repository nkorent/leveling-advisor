-- Data/Detours.lua (1.13.0, tools/make-detours.lua) on the shipped data: the file matches the
-- quest data it was made from, every zone reads, and the walk the owner reported (Hyjal,
-- 2026-12-13: quests picked up "iznad litice do koje ja ne mogu doci osim ako ne prehodam pola
-- mape") is known and the route goes round.
local H = require("spec.helpers.engine")

if not H.haveData() then
  describe("Detours (real data)", function() pending("the generated data is not built", function() end) end)
  return
end

describe("Detours (real data)", function()
  local ns, db, D
  local HYJAL, STV = 2482, 1434
  local SKYLORD = { mapID = HYJAL, x = 54.3, y = 64.0 }

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    D = ns.Detours
  end)

  it("was made from this quest data (run luajit tools/make-detours.lua after the quests change)", function()
    assert.equal(D.FORMAT, ns.Data.detours.format)
    assert.equal(D.stamp(db), ns.Data.detours.stamp)
  end)

  it("every listed zone is a zone of the data and reads, with pairs; the file stays small", function()
    local zones = 0
    for mapID in pairs(ns.Data.detours.zones) do
      zones = zones + 1
      assert.is_table(db:zone(mapID), "zone " .. mapID)
      local n = D.count(db, mapID)
      assert.is_true(n ~= nil and n > 0, "zone " .. mapID)
    end
    assert.is_true(zones >= 30, zones .. " zones")
    local f = assert(io.open("LevelingAdvisor/Data/Detours.lua", "rb"))
    local size = #f:read("*a")
    f:close()
    assert.is_true(size <= 200000, size .. " bytes")
  end)

  it("names its sources", function()
    local f = assert(io.open("LevelingAdvisor/Data/Detours.lua", "r"))
    local head = f:read(600)
    f:close()
    assert.is_truthy(head:find("Shortest Path Forever", 1, true))
    assert.is_truthy(head:find("GPL-3.0-or-later", 1, true))
  end)

  it("Hyjal: the Skylord's plateau is far from below the cliff and near from the west", function()
    local below = { mapID = HYJAL, x = 60.1, y = 61.2 }
    assert.is_true(ns.Geo.distance(db, below, SKYLORD) < 250)
    assert.is_true(D.walk(db, below, SKYLORD) > 2500)
    -- the giver of Taking to New Heights, handed in on the plateau
    assert.is_true(D.walk(db, { mapID = HYJAL, x = 73.3, y = 81.9 }, SKYLORD) > 2500)
    local west = { mapID = HYJAL, x = 31.5, y = 58.6 }
    assert.is_true(D.walk(db, west, SKYLORD) < 1.2 * ns.Geo.distance(db, west, SKYLORD))
  end)

  it("a river is swum, not walked round: Stranglethorn's Nesingwary camp to the tigers across it", function()
    local a, b = { mapID = STV, x = 36.5, y = 31.7 }, { mapID = STV, x = 35.2, y = 37.0 }
    assert.equal(ns.Geo.distance(db, a, b), D.walk(db, a, b))
  end)

  it("Hyjal: from the south the route does the west first and walks up to the plateau from there", function()
    local function step(x, y, ...)
      local s = { mapID = HYJAL, x = x, y = y, actions = { ... }, counts = { pickup = 0, objective = 0, turnin = 0 }, xp = 0 }
      for _, a in ipairs(s.actions) do s.counts[a[2]] = s.counts[a[2]] + 1 end
      return s
    end
    local steps = {
      step(54.3, 64.0, { 91883, "pickup" }), step(61.5, 67.9, { 91883, "objective" }), step(54.3, 64.0, { 91883, "turnin" }),
      step(31.5, 58.6, { 91698, "pickup" }, { 91698, "objective" }, { 91698, "turnin" }),
      step(18.8, 62.0, { 90865, "pickup" }), step(24.2, 53.9, { 90865, "objective" }), step(18.8, 62.0, { 90865, "turnin" }),
      step(68.3, 46.7, { 92017, "pickup" }), step(70.7, 47.7, { 92017, "objective" }), step(68.3, 46.7, { 92017, "turnin" }),
    }
    local start = { mapID = HYJAL, x = 48.3, y = 85.7 }
    -- the walk of the leg that first comes to the plateau, and the route's whole walk
    local function measured(out)
      local up, total, prev = nil, 0, start
      for _, s in ipairs(out) do
        local yd = D.walk(db, prev, s)
        total = total + yd
        if not up and s.x == SKYLORD.x and s.y == SKYLORD.y then up = yd end
        prev = s
      end
      return up, total
    end
    local up, total = measured(ns.RouteImprove.improve(db, steps, start, { fixed = 0 }))
    assert.is_true(up < 1000, "the walk up: " .. up)
    -- by straight lines (before 1.13.0) it went up from below the cliff
    local detours = ns.Data.detours
    ns.Data.detours = nil
    local ok, straight = pcall(ns.RouteImprove.improve, db, steps, start, { fixed = 0 })
    ns.Data.detours = detours
    assert.is_true(ok, tostring(straight))
    local upBefore, totalBefore = measured(straight)
    assert.is_true(upBefore > 2000, "the walk up before: " .. upBefore)
    assert.is_true(total < 0.9 * totalBefore, total .. " < 0.9 x " .. totalBefore)
  end)
end)
