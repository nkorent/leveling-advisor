-- Engine/Passes.lua (Contract P of the 1.3.0 plan): the passes between zones and the search over them.
-- pipeline/tests/test_passes.py holds the pipeline that writes Data/Passes.lua and the same search's
-- Python reference; this spec holds the engine to the contract on small tables and on the shipped file.
local chunk = require("spec.helpers.chunk")

local huge = math.huge

local function load()
  local ns = {}
  chunk("LevelingAdvisor/Engine/Passes.lua")("LevelingAdvisor", ns)
  return ns.Passes, ns
end

local Passes = load()

-- Five crossings between zones 1-4:
--   1: 1 -> 2    2: 2 -> 3    3: 3 -> 2    4: 1 -> 3    5: 3 -> 4
-- walks inside zone 2: 1 -> 2 (100); inside zone 3: 2 -> 3 (10), 2 -> 5 (30), 4 -> 5 (500), 4 -> 3 (1).
-- Nothing leads from zone 4 back: crossing 5 is one-way (a ledge).
local function sample()
  return {
    format = 1,
    crossings = {
      { 1, 2, 90.0, 50.0, 0, 100, 200 },
      { 2, 3, 10.5, -0.4, 0, 300, 400 },
      { 3, 2, 99.9, 101.2, 0, 310, 410 },
      { 1, 3, 50.0, 1.0, 0, 500, 600 },
      { 3, 4, 20.0, 80.0, 0, 700, 800 },
    },
    walks = { [2] = { 1, 2, 100 }, [3] = { 2, 3, 10, 2, 5, 30, 4, 5, 500, 4, 3, 1 } },
  }
end

local SEEDS = { [1] = 50, [4] = 20 }
local function seed(c) return SEEDS[c] end
local function seven() return 7 end

describe("Passes", function()
  describe("load", function()
    it("indexes the crossings, one array per field", function()
      local P = Passes.load(sample())
      assert.equals(5, P.n)
      assert.same({ 1, 2, 3, 1, 3 }, P.from)
      assert.same({ 2, 3, 2, 3, 4 }, P.to)
      assert.same({ 90.0, 10.5, 99.9, 50.0, 20.0 }, P.x)
      assert.same({ 50.0, -0.4, 101.2, 1.0, 80.0 }, P.y)
      assert.same({ 0, 0, 0, 0, 0 }, P.inst)
      assert.same({ 100, 300, 310, 500, 700 }, P.wx)
      assert.same({ 200, 400, 410, 600, 800 }, P.wy)
    end)

    it("is nil without data, with another format, or with a broken crossing", function()
      assert.is_nil(Passes.load(nil))
      assert.is_nil(Passes.load("passes"))
      assert.is_nil(Passes.load({ format = 1 }))
      local other = sample()
      other.format = 2
      assert.is_nil(Passes.load(other))
      local broken = sample()
      broken.crossings[3] = { 3, 2, 99.9 }
      assert.is_nil(Passes.load(broken))
    end)

    it("leaves out a walk that does not fit its zone, and loads without walks", function()
      local data = sample()
      -- crossing 9 does not exist; 1 does not lead into zone 3; 3 does not lead out of zone 2
      data.walks[3] = { 9, 5, 1, 1, 5, 1, 4, 5, 500, 4, 3, 1, 2, 3, 10, 2, 5, 30 }
      data.walks[2] = { 1, 3, 1, 1, 2, 100 }
      local d = Passes.load(data):search(1, seed)
      assert.same({ 50, 150, 21, 20, 180 }, { d[1], d[2], d[3], d[4], d[5] })
      data.walks = nil
      d = Passes.load(data):search(1, seed)
      assert.same({ 50, huge, huge, 20, huge }, { d[1], d[2], d[3], d[4], d[5] })
    end)
  end)

  it("has a zone with a crossing into or out of it", function()
    local P = Passes.load(sample())
    for zone = 1, 4 do assert.is_true(P:has(zone), zone) end
    assert.is_false(P:has(5))
    assert.is_false(P:has(nil))
  end)

  describe("search", function()
    it("walks on from the seeded crossings out of the zone through the walks", function()
      local P = Passes.load(sample())
      local asked = {}
      local d = P:search(1, function(c)
        asked[#asked + 1] = c
        return SEEDS[c]
      end)
      assert.same({ 1, 4 }, asked)                 -- only the crossings out of zone 1
      assert.same({ 50, 150, 21, 20, 180 }, { d[1], d[2], d[3], d[4], d[5] })
    end)

    it("leaves out a crossing whose seed is nil", function()
      local d = Passes.load(sample()):search(1, function(c) return c == 4 and 20 or nil end)
      assert.same({ huge, huge, 21, 20, 520 }, { d[1], d[2], d[3], d[4], d[5] })
    end)

    it("keeps a one-way crossing one-way", function()
      local P = Passes.load(sample())
      local d = P:search(3, function() return 0 end)
      assert.equals(0, d[5])                       -- down into zone 4
      d = P:search(4, function() return 0 end)     -- and no way back up
      for c = 1, P.n do assert.equals(huge, d[c]) end
      assert.is_nil(P:finish(d, 3, seven))
    end)

    it("reaches nothing from a zone without crossings out, or from nowhere", function()
      local P = Passes.load(sample())
      for _, zone in ipairs({ 5, "x" }) do
        local d = P:search(zone, function() return 0 end)
        for c = 1, P.n do assert.equals(huge, d[c]) end
        assert.is_nil(P:finish(d, 2, seven))
      end
    end)

    it("hands back its own scratch array, which holds until the next search", function()
      local P = Passes.load(sample())
      local d = P:search(1, seed)
      assert.equals(180, d[5])
      assert.equals(d, P:search(3, function(c) return c == 5 and 30 or nil end))
      assert.equals(30, d[5])
      assert.equals(huge, d[1])
    end)
  end)

  describe("reach flags (1.3.0: a crossing's optional 8th field)", function()
    -- Crossing 4 (1 -> 3) starts on a plateau zone 1's ground never reaches: flags 2, no seed.
    -- Crossing 2 (2 -> 3) lands in a pit that never reaches zone 3's ground: flags 1, no tail.
    local function flagged()
      local d = sample()
      d.crossings[4][8] = 2
      d.crossings[2][8] = 1
      return d
    end

    it("reads them, both when absent", function()
      local P = Passes.load(flagged())
      assert.same({ true, true, true, false, true }, P.seeds)
      assert.same({ true, false, true, true, true }, P.tails)
      assert.is_nil(Passes.load((function() local d = sample(); d.crossings[1][8] = "x"; return d end)()))
    end)

    it("seeds no crossing without the seed flag", function()
      local P = Passes.load(flagged())
      local d = P:search(1, seed)
      assert.equals(huge, d[4])
      assert.equals(50, d[1])
      assert.equals(150, d[2]) -- still reached through the walks: only the start is barred
    end)

    it("ends no walk at a crossing without the tail flag", function()
      local P = Passes.load(flagged())
      local d = P:search(1, seed)
      assert.is_nil(P:finish(d, 3, seven))
      assert.same({ 57, 1 }, { P:finish(d, 2, seven) })
    end)
  end)

  describe("finish", function()
    it("takes the least walk plus tail over the reached crossings into the zone", function()
      local P = Passes.load(sample())
      local d = P:search(1, seed)
      assert.same({ 187, 5 }, { P:finish(d, 4, seven) })
      -- into zone 2: crossing 1 (50) and crossing 3 (21); the tail decides
      assert.same({ 31, 3 }, { P:finish(d, 2, function(c) return c == 3 and 10 or 1 end) })
      assert.same({ 51, 1 }, { P:finish(d, 2, function(c) return c == 3 and 40 or 1 end) })
      assert.same({ 90, 1 }, { P:finish(d, 2, function(c) return c == 1 and 40 or nil end) })
    end)

    it("is nil when no crossing into the zone was reached", function()
      local P = Passes.load(sample())
      assert.is_nil(P:finish(P:search(1, function() return nil end), 4, seven))
      assert.is_nil(P:finish(P:search(1, seed), 9, seven))
    end)
  end)

  describe("chain", function()
    it("lists the last search's crossings to c in walking order, in a reused table", function()
      local P = Passes.load(sample())
      P:search(1, seed)
      local out = {}
      assert.equals(out, P:chain(5, out))
      assert.equals(3, out.n)
      assert.same({ 1, 2, 5 }, { out[1], out[2], out[3] })
      P:chain(3, out)
      assert.equals(2, out.n)
      assert.same({ 4, 3 }, { out[1], out[2] })
      P:chain(4, out)
      assert.equals(1, out.n)
      assert.equals(4, out[1])
    end)

    it("is empty for a crossing the search did not reach", function()
      local P = Passes.load(sample())
      P:search(1, function(c) return c == 4 and 20 or nil end)
      local out = { 9, 9, n = 2 }
      assert.equals(0, P:chain(1, out).n)
      assert.equals(0, P:chain(99, out).n)
      assert.equals(0, P:chain(nil, out).n)
    end)
  end)

  describe("get", function()
    it("builds the shipped data's passes once", function()
      local P, ns = load()
      ns.Data = { passes = sample() }
      local p = P.get()
      assert.equals(5, p.n)
      assert.equals(p, P.get())
    end)

    it("is nil without the data file", function()
      local P, ns = load()
      assert.is_nil(P.get())
      ns.Data = {}
      assert.is_nil(P.get())
    end)
  end)

  describe("the shipped data", function()
    local ns = {}
    chunk("LevelingAdvisor/Data/Passes.lua")("LevelingAdvisor", ns)
    -- The owner's golden case. Flight masters from Shortest Path Forever's Data/Taxi.lua (13 Tarren Mill,
    -- 17 Hammerfall); Gilveradin Sunchaser at The Hinterlands 26.7, 48.6, in world yards by the census
    -- (pipeline/walk.py zone_to_world).
    local TARREN_MILL = { 1424, -0.06, -859.91 }
    local HAMMERFALL = { 1417, -916.29, -3496.89 }
    local GILVERADIN = { 1425, 219.3, -2602.9 }

    local function straightTo(P, x, y)
      return function(c) return math.sqrt((P.wx[c] - x) ^ 2 + (P.wy[c] - y) ^ 2) end
    end

    it("loads within the index budget", function()
      collectgarbage("collect")
      local before = collectgarbage("count")
      local P = Passes.load(ns.Data.passes)
      collectgarbage("collect")
      local kb = collectgarbage("count") - before
      assert.is_true(P.n > 100)
      assert.is_true(kb <= 300, "index " .. kb .. " KB")
      for c = 1, P.n do
        assert.is_true(P:has(P.from[c]) and P:has(P.to[c]))
        assert.is_true(P.inst[c] == 0 or P.inst[c] == 1)
      end
    end)

    it("walks from Tarren Mill's flight master, not Hammerfall's, to Gilveradin Sunchaser", function()
      local P = Passes.load(ns.Data.passes)
      local tail = straightTo(P, GILVERADIN[2], GILVERADIN[3])
      local tarren, c = P:finish(P:search(TARREN_MILL[1], straightTo(P, TARREN_MILL[2], TARREN_MILL[3])), 1425, tail)
      local out = P:chain(c, {})
      assert.equals(1, out.n)
      assert.same({ 1424, 1425 }, { P.from[out[1]], P.to[out[1]] })
      local hammer = P:finish(P:search(HAMMERFALL[1], straightTo(P, HAMMERFALL[2], HAMMERFALL[3])), 1425, tail)
      assert.is_true(tarren < hammer, tarren .. " vs " .. hammer)
    end)

    it("searches within 2 ms without the JIT, and makes no table per search", function()
      local P = Passes.load(ns.Data.passes)
      local zones = {}
      for c = 1, P.n do zones[P.from[c]] = true end
      local x, y = 0, 0
      local function seedOf(c) return math.sqrt((P.wx[c] - x) ^ 2 + (P.wy[c] - y) ^ 2) end
      local jitOn = jit and jit.status()
      if jitOn then
        jit.off()
        jit.flush()
      end
      local slowest, slowZone = 0, nil
      for zone in pairs(zones) do
        local c0 = 1
        while P.from[c0] ~= zone do c0 = c0 + 1 end
        x, y = P.wx[c0], P.wy[c0]
        P:search(zone, seedOf)
        local t0 = os.clock()
        for _ = 1, 20 do P:search(zone, seedOf) end
        local ms = (os.clock() - t0) / 20 * 1000
        if ms > slowest then slowest, slowZone = ms, zone end
      end
      collectgarbage("collect")
      collectgarbage("stop")
      local before = collectgarbage("count")
      for zone in pairs(zones) do
        for _ = 1, 5 do P:search(zone, seedOf) end
      end
      local grew = collectgarbage("count") - before
      collectgarbage("restart")
      if jitOn then jit.on() end
      assert.is_true(slowest <= 2, string.format("%.3f ms from zone %s", slowest, tostring(slowZone)))
      assert.is_true(grew < 1, "garbage: " .. grew .. " KB")
    end)
  end)
end)
