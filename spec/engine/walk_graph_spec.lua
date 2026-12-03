-- Engine/WalkGraph.lua (Contract G): the walk graph's tile decoder, its tile cache and lookups.
-- The round trip runs the Python encoder's sample tiles (spec/fixtures/walk_sample.lua, written by
-- `python -m pipeline walk --sample-fixture`; pipeline/tests/test_walk.py keeps it current).
local chunk = require("spec.helpers.chunk")

local function load()
  local ns = {}
  chunk("LevelingAdvisor/Engine/WalkGraph.lua")("LevelingAdvisor", ns)
  return ns.WalkGraph
end

local WalkGraph = load()
local SAMPLE = dofile("spec/fixtures/walk_sample.lua")
local TILE = 1600 / 3

local function edgesOf(g, id)
  local out = {}
  for to, yards, factor, bendFirst, bendCount in g:edges(id) do
    local bends = {}
    for i = bendFirst, bendFirst + bendCount - 1 do
      local x, y = g:bend(i)
      bends[#bends + 1] = { x, y }
    end
    out[#out + 1] = { to = to, yards = yards, factor = factor, bends = bends }
  end
  return out
end

local function only(g, map, x, y)
  local out = {}
  local n = g:nodesNear(map, x, y, 1, out)
  assert.equals(1, n)
  return out[1]
end

describe("WalkGraph", function()
  describe("the Python encoder's sample tiles", function()
    local g = WalkGraph.new(SAMPLE.data)

    it("decode to the same nodes", function()
      for _, want in ipairs(SAMPLE.nodes) do
        local id = only(g, SAMPLE.map, want.x, want.y)
        local x, y, layer, faction, level, open = g:node(id)
        assert.near(want.x, x, 1e-3)
        assert.near(want.y, y, 1e-3)
        assert.same({ want.layer, want.faction, want.level, want.open }, { layer, faction, level, open })
      end
    end)

    it("decode to the same edges, in order, with yards along the bends", function()
      for _, want in ipairs(SAMPLE.nodes) do
        local got = edgesOf(g, only(g, SAMPLE.map, want.x, want.y))
        assert.equals(#want.edges, #got)
        for i, e in ipairs(want.edges) do
          local tx, ty = g:node(got[i].to)
          assert.near(e.x, tx, 1e-3)
          assert.near(e.y, ty, 1e-3)
          assert.near(e.factor, got[i].factor, 1e-9)
          assert.near(e.yards, got[i].yards, 1e-3)
          assert.equals(#e.bends, #got[i].bends)
          for j, b in ipairs(e.bends) do
            assert.near(b[1], got[i].bends[j][1], 1e-3)
            assert.near(b[2], got[i].bends[j][2], 1e-3)
          end
        end
      end
    end)

    it("crosses tile edges, one and two blocks away", function()
      local west = SAMPLE.nodes[1]
      local far = SAMPLE.nodes[5]
      assert.is_true(math.floor(west.x / TILE) ~= math.floor(far.x / TILE))
      local seen = {}
      for _, e in ipairs(edgesOf(g, only(g, SAMPLE.map, far.x, far.y))) do
        local x, y = g:node(e.to)
        seen[#seen + 1] = { x, y }
      end
      assert.near(SAMPLE.nodes[3].x, seen[1][1], 1e-3)
    end)

    it("keeps edges directed: the floor drops to the ground, the ground does not climb to it", function()
      local floorId = only(g, SAMPLE.map, SAMPLE.nodes[2].x, SAMPLE.nodes[2].y)
      local groundId = only(g, SAMPLE.map, SAMPLE.nodes[1].x, SAMPLE.nodes[1].y)
      local up, down = false, false
      for to in g:edges(groundId) do up = up or to == floorId end
      for to in g:edges(floorId) do down = down or to == groundId end
      assert.is_false(up)
      assert.is_true(down)
    end)
  end)

  describe("nodesNear", function()
    local g = WalkGraph.new(SAMPLE.data)

    it("gives the nodes within the radius, nearest first", function()
      local a = SAMPLE.nodes[1]
      local out = {}
      local n = g:nodesNear(SAMPLE.map, a.x + 1, a.y, 40, out)
      assert.is_true(n >= 3)
      local last = -1
      for i = 1, n do
        local x, y = g:node(out[i])
        local d = math.sqrt((x - a.x - 1) ^ 2 + (y - a.y) ^ 2)
        assert.is_true(d <= 40)
        assert.is_true(d >= last)
        last = d
      end
      assert.equals(only(g, SAMPLE.map, a.x, a.y), out[1])
    end)

    it("finds nodes in the next tile", function()
      local b = SAMPLE.nodes[4]
      local out = {}
      local n = g:nodesNear(SAMPLE.map, b.x - 30, b.y, 35, out)
      local found = false
      for i = 1, n do
        local x = g:node(out[i])
        found = found or math.abs(x - b.x) < 1e-3
      end
      assert.is_true(found)
    end)

    it("gives 0 out of reach, on a map without data, and for an empty graph", function()
      local out = {}
      assert.equals(0, g:nodesNear(SAMPLE.map, 0, 0, 40, out))
      assert.equals(0, g:nodesNear(1, SAMPLE.nodes[1].x, SAMPLE.nodes[1].y, 40, out))
      local empty = WalkGraph.new(nil)
      assert.equals(0, empty:nodesNear(0, 0, 0, 40, out))
      assert.is_nil(empty:node(1))
      for _ in empty:edges(1) do error("an edge in an empty graph") end
    end)
  end)

  describe("bad data", function()
    it("treats a tile of another format, or a broken one, as empty", function()
      local key = next(SAMPLE.data[0])
      local s = SAMPLE.data[0][key]
      for _, bad in ipairs({ "9" .. s:sub(2), s:sub(1, 12), "", "1" .. string.rep("_", 30) }) do
        local g = WalkGraph.new({ [0] = { [key] = bad } })
        local out = {}
        assert.equals(0, g:nodesNear(0, SAMPLE.nodes[1].x, SAMPLE.nodes[1].y, 60, out))
      end
    end)

    it("gives nothing for an unknown id", function()
      local g = WalkGraph.new(SAMPLE.data)
      assert.is_nil(g:node(123456789))
      assert.is_nil(g:node(-1))
      for _ in g:edges(123456789) do error("an edge of an unknown id") end
    end)
  end)

  describe("the tile cache", function()
    -- 30 copies of the sample's west tile, side by side along y
    local function wide()
      local key = next(SAMPLE.data[0])
      local s = SAMPLE.data[0][key]
      local tiles = {}
      for i = 0, 29 do tiles[key + i] = s end
      return { [0] = tiles }, key
    end

    it("holds at most 24 decoded tiles, and ids stay valid after their tile is dropped", function()
      local data = wide()
      local g = WalkGraph.new(data)
      local x0, y0 = SAMPLE.nodes[1].x, SAMPLE.nodes[1].y
      local first = only(g, 0, x0, y0)
      local out = {}
      for i = 1, 29 do g:nodesNear(0, x0, y0 + i * TILE, 1, out) end
      assert.is_true(g:tilesCached() <= 24)
      local x, y = g:node(first)
      assert.near(x0, x, 1e-3)
      assert.near(y0, y, 1e-3)
    end)

    it("makes no garbage once warm: nodesNear, node and edges", function()
      local g = WalkGraph.new(SAMPLE.data)
      local out = {}
      local a = SAMPLE.nodes[1]
      local id = only(g, 0, a.x, a.y)
      for _ in g:edges(id) do end
      -- LuaJIT counts its compiled traces as memory: measure the interpreter, as PUC Lua runs it
      local jitOn = jit and jit.status()
      if jitOn then jit.off() end
      collectgarbage("collect")
      collectgarbage("stop")
      local before = collectgarbage("count")
      for _ = 1, 2000 do
        g:nodesNear(0, a.x, a.y, 60, out)
        g:node(id)
        for to, yards in g:edges(id) do g:node(to) end
      end
      local grew = collectgarbage("count") - before
      collectgarbage("restart")
      if jitOn then jit.on() end
      assert.is_true(grew < 1, "garbage: " .. grew .. " KB")
    end)

    it("lets edge loops nest", function()
      local g = WalkGraph.new(SAMPLE.data)
      local a = SAMPLE.nodes[1]
      local id = only(g, 0, a.x, a.y)
      local outer = 0
      for to in g:edges(id) do
        outer = outer + 1
        for _ in g:edges(to) do end
      end
      assert.equals(#SAMPLE.nodes[1].edges, outer)
    end)
  end)

  describe("a sliced search (Engine/WalkRoute.lua) over the real data", function()
    local H = require("spec.helpers.engine")
    local present = H.exists("LevelingAdvisor/Data/Walk0.lua")

    -- Goldshire to Northshire, all at once or a few nodes a slice; between slices, other code starts
    -- edge loops and leaves them half read, as it may while a sliced job waits.
    local function way(sliced, meddle)
      local ns = H.load()
      if not ns.WalkRoute then chunk("LevelingAdvisor/Engine/WalkRoute.lua")("LevelingAdvisor", ns) end
      ns.Data = ns.Data or {}
      chunk("LevelingAdvisor/Data/Walk0.lua")("LevelingAdvisor", ns)
      local g = WalkGraph.new(ns.Data.walk)
      local out = { n = 0, x = {}, y = {} }
      local job = ns.WalkRoute.job(g, 0, -9460, 60, -8914, -132, { out = out, sliceMoves = 3 }, sliced)
      local near, runs = {}, 0
      local n = g:nodesNear(0, -9460, 60, 60, near)
      repeat
        runs = runs + 1
        if meddle then
          for i = 1, n do
            for _ in g:edges(near[i]) do break end
          end
        end
      until job.run() or runs > 100000
      assert.is_true(job.found, tostring(job.reason))
      return out, runs
    end

    it("finds the same way whatever other edge loops run between its slices", function()
      if not present then return pending("no Data/Walk0.lua") end
      local whole = way(false)
      local slices, runs = way(true, true)
      assert.is_true(runs > 10)
      assert.equals(whole.n, slices.n)
      for i = 1, whole.n do
        assert.equals(whole.x[i], slices.x[i])
        assert.equals(whole.y[i], slices.y[i])
      end
    end)
  end)

  describe("fromTables", function()
    local g = WalkGraph.fromTables({
      [0] = {
        nodes = { { 0, 0, 0, 0, 10, true }, { 100, 0, 0, 1, 20 }, { 100, 100, 1, 2, 30 } },
        edges = {
          { 1, 2, 1.0 },
          { 2, 3, 1.6, bends = { { 150, 0 }, { 150, 100 } } },
          { 3, 1, 1.2 },
        },
      },
      [1] = { nodes = { { 5, 5, 0, 0, 0 } }, edges = {} },
    })

    it("numbers nodes by index", function()
      assert.same({ 100, 0, 0, 1, 20, false }, { g:node(2) })
      assert.same({ 0, 0, 0, 0, 10, true }, { g:node(1) })
      assert.same({ 5, 5, 0, 0, 0, false }, { g:node(4) })
    end)

    it("gives directed edges with their bends and yards", function()
      local e = edgesOf(g, 2)
      assert.equals(1, #e)
      assert.equals(3, e[1].to)
      assert.near(1.6, e[1].factor, 1e-9)
      assert.near(50 + 100 + 50, e[1].yards, 1e-9)
      assert.same({ { 150, 0 }, { 150, 100 } }, e[1].bends)
      assert.equals(0, #edgesOf(g, 4))
      local back = edgesOf(g, 3)
      assert.equals(1, back[1].to)
    end)

    it("finds nodes near a point on its map only", function()
      local out = {}
      assert.equals(2, g:nodesNear(0, 10, 0, 100, out))
      assert.same({ 1, 2 }, { out[1], out[2] })
      assert.equals(1, g:nodesNear(1, 0, 0, 10, out))
      assert.equals(4, out[1])
    end)
  end)
end)
