-- The way over the walk graph (0.10.0 Task 2): Engine/WalkRoute.lua on synthetic graphs, built
-- with a stand-in for Engine/WalkGraph.lua (spec/helpers/walk_graph_fake.lua, Contract G).
local H = require("spec.helpers.engine")
local fake = require("spec.helpers.walk_graph_fake")

local ns = H.load()
local WR, W = ns.WalkRoute, ns.Tuning.WAY

-- One map (0) of nodes { x, y, layer, faction, level, open } and edges { a, b, factor, bends }.
local function graph(nodes, edges) return fake({ [0] = { nodes = nodes, edges = edges } }) end

-- Edges a <-> b (the way back has the bends reversed).
local function both(edges, a, b, factor, bends)
  edges[#edges + 1] = { a, b, factor, bends = bends }
  local back
  if bends then
    back = {}
    for i = #bends, 1, -1 do back[#back + 1] = bends[i] end
  end
  edges[#edges + 1] = { b, a, factor, bends = back }
end

-- A chain 1 - 2 - ... - n, both ways.
local function chain(nodes, factor)
  local edges = {}
  for i = 1, #nodes - 1 do both(edges, i, i + 1, factor) end
  return graph(nodes, edges)
end

local function newOut() return { n = 0, x = {}, y = {} } end

-- The whole search at once: job, out.
local function find(g, fx, fy, tx, ty, o)
  o = o or {}
  o.out = o.out or newOut()
  local job = WR.job(g, 0, fx, fy, tx, ty, o, false)
  assert.is_true(job.run())
  return job, o.out
end

-- out's points, rounded to 0.01 yd: { {x, y}, ... }
local function points(out)
  local t = {}
  for i = 1, out.n do
    t[i] = { math.floor(out.x[i] * 100 + 0.5) / 100, math.floor(out.y[i] * 100 + 0.5) / 100 }
  end
  return t
end

local function length(out)
  local L = 0
  for i = 2, out.n do L = L + math.sqrt((out.x[i] - out.x[i - 1]) ^ 2 + (out.y[i] - out.y[i - 1]) ^ 2) end
  return L
end

local function passes(out, x, y)
  for i = 1, out.n do
    if math.abs(out.x[i] - x) < 0.01 and math.abs(out.y[i] - y) < 0.01 then return true end
  end
  return false
end

-- A seeded generator: rnd(n) -> an integer in [0, n).
local function lcg(seed)
  local s = seed
  return function(n)
    s = ((s * 16838 % 32768) * 65536 + s * 20077 + 12345) % 2147483648
    return math.floor(s / 65536) % n
  end
end

-- A w x h grid `step` yd apart from (0, 0), 8-way edges both ways at factor 1.0 or 1.6 (seeded);
-- o.holes: the share (0..1) of nodes dropped, o.open: the share of nodes open, o.extra: more
-- nodes with no edges. Returns g and a lookup id(i, j) (nil for a hole).
local function grid(w, h, step, o)
  o = o or {}
  local rnd = lcg(o.seed or 7)
  local nodes, edges, idOf = {}, {}, {}
  for j = 0, h - 1 do
    for i = 0, w - 1 do
      if rnd(1000) >= (o.holes or 0) * 1000 or (i == 0 and j == 0) or (i == w - 1 and j == h - 1) then
        nodes[#nodes + 1] = { i * step, j * step, 0, 0, 0, rnd(1000) < (o.open or 0) * 1000 }
        idOf[j * w + i] = #nodes
      end
    end
  end
  for _, nd in ipairs(o.extra or {}) do nodes[#nodes + 1] = nd end
  local function id(i, j)
    if i < 0 or j < 0 or i >= w or j >= h then return nil end
    return idOf[j * w + i]
  end
  for j = 0, h - 1 do
    for i = 0, w - 1 do
      local a = id(i, j)
      if a then
        for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } }) do
          local b = id(i + d[1], j + d[2])
          if b then both(edges, a, b, rnd(2) == 0 and 1.0 or 1.6) end
        end
      end
    end
  end
  return graph(nodes, edges), id
end

-- A w x h field `step` yd apart from (0, 0), every node open, 8-way edges off road (1.6) but
-- along row `roadRow` (1.0); tag(x, y) -> faction, level gives a node's area.
local function field(w, h, step, tag, roadRow)
  local nodes, edges = {}, {}
  for j = 0, h - 1 do
    for i = 0, w - 1 do
      local faction, level = tag(i * step, j * step)
      nodes[#nodes + 1] = { i * step, j * step, 0, faction or 0, level or 0, true }
    end
  end
  for j = 0, h - 1 do
    for i = 0, w - 1 do
      for dj = -1, 1 do
        for di = -1, 1 do
          local i2, j2 = i + di, j + dj
          if (di ~= 0 or dj ~= 0) and i2 >= 0 and j2 >= 0 and i2 < w and j2 < h then
            edges[#edges + 1] = { j * w + i + 1, j2 * w + i2 + 1, (j == roadRow and dj == 0) and 1.0 or 1.6 }
          end
        end
      end
    end
  end
  return graph(nodes, edges)
end

describe("WalkRoute", function()
  describe("Tuning.WAY", function()
    it("holds the spec's numbers", function()
      assert.equals(40, W.SNAP_YD)
      assert.equals(4, W.SNAP_NODES)
      -- 15,000, not the spec's 40,000: some 136 bytes a node reached in WoW's Lua 5.1 (ruling)
      assert.equals(15000, W.NODE_BUDGET)
      assert.equals(5000, W.MAX_WAY_YD)
      assert.equals(4, W.CAP_FACTOR)
      assert.equals(500, W.CAP_YD)
      assert.equals(600, W.SCOPE_YD)
      -- 6: the clock is read every 100 expanded nodes, so a slice ends within about 8 ms
      assert.equals(6, W.SLICE_MS)
      assert.equals(10, W.DONE_YD)
      assert.equals(5, W.DANGER_LEVELS)
      -- the dots, in screen pixels (spec, Drawing)
      assert.equals(12, W.MAP_DOT_PX)
      assert.equals(6, W.MAP_DOT_SIZE_PX)
      assert.equals(200, W.MAP_MAX_DOTS)
      assert.equals(10, W.MINIMAP_DOT_PX)
      assert.equals(48, W.MINIMAP_MAX_DOTS)
      -- when the way is looked for (spec, "When a way is looked for")
      assert.equals(1, W.CHECK_S)
      assert.equals(0.25, W.PROGRESS_S)
      assert.equals(100, W.JUMP_YD)
      assert.equals(30, W.OFF_YD)
      assert.equals(2, W.OFF_CHECKS)
      assert.equals(2, W.AGAIN_S)
      assert.equals(100, W.RETRY_YD)
    end)

    it("avoids only by cost: factors above 1, smoothing inside the narrowest block", function()
      assert.is_true(W.HOSTILE_FACTOR > 1 and W.DANGER_FACTOR > 1)
      -- an open node's square stays inside its block and the 8 around it (3 cells of 7.96 yd)
      assert.is_true(W.OPEN_YD > 0 and W.OPEN_YD <= 3 * 7.96)
      assert.is_true(W.AHEAD >= 2)
    end)
  end)

  describe("the shortest way", function()
    -- a diamond: 1 (0,0) to 4 (200,0) through 2 (100,50) or 3 (100,-80)
    local function diamond(top, bottom)
      local edges = {}
      both(edges, 1, 2, top); both(edges, 2, 4, top)
      both(edges, 1, 3, bottom); both(edges, 3, 4, bottom)
      return graph({ { 0, 0 }, { 100, 50 }, { 100, -80 }, { 200, 0 } }, edges)
    end

    it("takes the shorter side", function()
      local job, out = find(diamond(1, 1), 0, 0, 200, 0)
      assert.is_true(job.found)
      assert.same({ { 0, 0 }, { 100, 50 }, { 200, 0 } }, points(out))
      assert.equals(1, out.first)
    end)

    it("weighs the road factor: the longer road beats the shorter way off road", function()
      local _, out = find(diamond(1.6, 1.0), 0, 0, 200, 0)
      assert.same({ { 0, 0 }, { 100, -80 }, { 200, 0 } }, points(out))
    end)

    it("starts and ends at the exact ends, with straight legs to the joined nodes", function()
      local job, out = find(diamond(1, 1), 3, -4, 196, 3)
      assert.is_true(job.found)
      assert.same({ { 3, -4 }, { 0, 0 }, { 100, 50 }, { 200, 0 }, { 196, 3 } }, points(out))
    end)

    it("follows directed edges: a drop only down, the ramp back up", function()
      -- 1 (top) drops to 2 (bottom); the ramp 2 - 3 - 1 goes both ways
      local edges = { { 1, 2 } }
      both(edges, 2, 3); both(edges, 3, 1)
      local g = graph({ { 0, 0 }, { 100, 0 }, { 50, 120 } }, edges)
      local _, down = find(g, 0, 0, 100, 0)
      assert.same({ { 0, 0 }, { 100, 0 } }, points(down))
      local _, up = find(g, 100, 0, 0, 0)
      assert.same({ { 100, 0 }, { 50, 120 }, { 0, 0 } }, points(up))
    end)

    it("ends with no way when only a drop leads up", function()
      local g = graph({ { 0, 0 }, { 100, 0 } }, { { 1, 2 } })
      local job, out = find(g, 100, 0, 0, 0)
      assert.is_false(job.found)
      assert.equals("noway", job.reason)
      assert.equals(0, out.n)
    end)

    describe("layers", function()
      -- ground: 1 (0,0) to 4 (200,0). A floor above the ground at (0,0): 2, whose only way down
      -- is its stairs, 2 - 3 (0,100) floor - 5 (100,100) ground (a bent edge) - 4
      local function building()
        local edges = {}
        both(edges, 1, 4)
        both(edges, 2, 3)
        both(edges, 3, 5, 1, { { 30, 110 }, { 70, 110 } })
        both(edges, 5, 4)
        return graph({ { 0, 0, 0 }, { 0, 0, 1 }, { 0, 100, 1 }, { 200, 0, 0 }, { 100, 100, 0 } }, edges)
      end

      it("joins the ground layer by default", function()
        local _, out = find(building(), 0, 0, 200, 0)
        assert.same({ { 0, 0 }, { 200, 0 } }, points(out))
      end)

      it("joins the player's floor, and walks its stairs with their bend points", function()
        local _, out = find(building(), 0, 0, 200, 0, { fromLayer = 1 })
        assert.same({ { 0, 0 }, { 0, 100 }, { 30, 110 }, { 70, 110 }, { 100, 100 }, { 200, 0 } }, points(out))
      end)

      it("joins the target's floor (a cave or building map spot)", function()
        local _, out = find(building(), 200, 0, 0, 0, { toLayer = 1 })
        assert.same({ { 200, 0 }, { 100, 100 }, { 70, 110 }, { 30, 110 }, { 0, 100 }, { 0, 0 } }, points(out))
      end)

      it("joins another layer when none of the wanted one is in reach", function()
        local job = find(building(), 200, 0, 0, 0, { fromLayer = 1 })
        assert.is_true(job.found)
      end)

      it("with no layer known (false) joins the nearest of each layer: a way out from either", function()
        -- a terrace (floor) over a pit (ground): the 4 pit nodes are the nearest, and only the
        -- terrace's farthest node, 8, leads to the target 9 (as at Stormwind's flight master)
        local nodes, edges = {}, {}
        for i = 1, 4 do nodes[i] = { i, 0, 0 } end -- the pit, 1-4 yd away
        for i = 5, 8 do nodes[i] = { 0, 2 * i, 1 } end -- the terrace, 10-16 yd away
        nodes[9] = { 300, 0, 0 }
        for i = 1, 3 do both(edges, i, i + 1) end
        for i = 5, 6 do both(edges, i, i + 1) end
        both(edges, 8, 9)
        local g = graph(nodes, edges)
        assert.equals("noway", (find(g, 0, 0, 300, 0)).reason) -- the ground's nearest: the pit
        local job, out = find(g, 0, 0, 300, 0, { fromLayer = false })
        assert.is_true(job.found)
        assert.same({ 0, 16 }, { out.x[2], out.y[2] }) -- out by the terrace's node 8
      end)
    end)
  end)

  describe("joining the graph", function()
    it("joins within SNAP_YD of each end and finds no way beyond it", function()
      local g = chain({ { 0, 0 }, { 100, 0 } })
      assert.is_true((find(g, -39, 0, 100, 0)).found)
      assert.is_true((find(g, 0, 0, 100, 39)).found)
      local job, out = find(g, -41, 0, 100, 0)
      assert.is_false(job.found)
      assert.equals("nosnap", job.reason)
      assert.equals(0, out.n)
      assert.equals("nosnap", (find(g, 0, 0, 141, 0)).reason)
    end)

    it("joins up to 4 nodes: the 4th nearest may lead on, the 5th does not count", function()
      -- nodes 1-5 at 5, 10, 15, 20, 25 yd from the player; only `via` leads to 6 (the target)
      local function around(via)
        local nodes = { { 5, 0 }, { 0, 10 }, { -15, 0 }, { 0, -20 }, { 25, 0 }, { 500, 0 } }
        local edges = {}
        both(edges, via, 6)
        return graph(nodes, edges)
      end
      local job, out = find(around(4), 0, 0, 500, 0)
      assert.is_true(job.found)
      assert.same({ { 0, 0 }, { 0, -20 }, { 500, 0 } }, points(out))
      assert.equals("noway", (find(around(5), 0, 0, 500, 0)).reason)
    end)

    it("finds no way without a graph, or past MAX_WAY_YD without reading it", function()
      assert.equals("nodata", (find(nil, 0, 0, 100, 0)).reason)
      local g = chain({ { 0, 0 }, { 2500, 0 }, { 4999, 0 } })
      assert.is_true((find(g, 0, 0, 4999, 0)).found)
      g = chain({ { 0, 0 }, { 2500, 0 }, { 5001, 0 } })
      local job, out = find(g, 0, 0, 5001, 0)
      assert.equals("far", job.reason)
      assert.equals(0, out.n)
      assert.is_nil(g.calls.nodesNear)
    end)

    it("keeps to the ends' box widened by SCOPE_YD", function()
      -- the only way leaves the straight line by h yd: (0,0) - (0,h) - (3000,h) - (3000,0)
      local function detour(h) return chain({ { 0, 0 }, { 0, h }, { 3000, h }, { 3000, 0 } }) end
      assert.is_true((find(detour(590), 0, 0, 3000, 0)).found)
      assert.equals("noway", (find(detour(610), 0, 0, 3000, 0)).reason)
    end)
  end)

  describe("its limits", function()
    it("ends with no way when it would reach more than NODE_BUDGET nodes", function()
      -- a 15 x 15 grid; the target's node (1000, 1000) has no edges
      local g = grid(15, 15, 32, { extra = { { 1000, 1000 } } })
      local job = find(g, 0, 0, 1000, 1000)
      assert.equals("noway", job.reason)
      assert.equals(225, job.stats.expanded)
      local saved = W.NODE_BUDGET
      W.NODE_BUDGET = 50
      local ok, err = pcall(function()
        local out
        job, out = find(g, 0, 0, 1000, 1000)
        assert.is_false(job.found)
        assert.equals("budget", job.reason)
        assert.equals(50, job.stats.touched)
        assert.is_falsy(job.stats.retried) -- nothing was avoided: no search without avoidance
        assert.is_true(job.stats.expanded < 50)
        assert.equals(0, out.n)
      end)
      W.NODE_BUDGET = saved
      assert(ok, err)
    end)

    it("draws no walk longer than CAP_FACTOR x D + CAP_YD", function()
      -- D = 100 between the two sides of a wall; the way round is 100 + 2h yd
      local function wall(h) return chain({ { 0, 0 }, { 0, h }, { 100, h }, { 100, 0 } }) end
      local job, out = find(wall(390), 0, 0, 100, 0)  -- 880 yd: drawn
      assert.is_true(job.found)
      assert.near(880, length(out), 1e-6)
      job, out = find(wall(410), 0, 0, 100, 0)        -- 920 yd > 4 x 100 + 500
      assert.is_false(job.found)
      assert.equals("cap", job.reason)
      assert.equals(0, out.n)
    end)

    it("is deterministic, and a sliced job gives the same way as one call", function()
      local g, id = grid(30, 30, 32, { holes = 0.15, open = 0.5, seed = 11 })
      assert.is_truthy(id(0, 0) and id(29, 29))
      local whole, wout = find(g, 5, 5, 920, 900, { faction = 1, level = 10 })
      assert.is_true(whole.found)
      local again, aout = find(g, 5, 5, 920, 900, { faction = 1, level = 10 })
      assert.same(points(wout), points(aout))
      assert.equals(whole.stats.expanded, again.stats.expanded)

      local out = newOut()
      local job = WR.job(g, 0, 5, 5, 920, 900, { faction = 1, level = 10, out = out, sliceMoves = 7 }, true)
      local runs = 0
      repeat runs = runs + 1 until job.run() or runs > 10000
      assert.is_true(job.done and job.found)
      assert.same(points(wout), points(out))
      assert.equals(whole.stats.expanded, job.stats.expanded)
      assert.is_true(job.stats.slices > 1)
      assert.equals(runs, job.stats.slices)
      assert.is_true(job.stats.largestSlice <= 7)
    end)

    it("slices by its clock in game: SLICE_MS a slice", function()
      local g = grid(30, 30, 32, { holes = 0.15, seed = 11 })
      local _, wout = find(g, 5, 5, 920, 900)
      local now = 0
      local out = newOut()
      -- the clock is read every 100 nodes, 5 ms on each time: a slice of 200 (the search: 300)
      local job = WR.job(g, 0, 5, 5, 920, 900, { out = out, clock = function() now = now + 5; return now end }, true)
      local runs = 0
      repeat runs = runs + 1 until job.run() or runs > 10000
      assert.is_true(job.found)
      assert.same(points(wout), points(out))
      assert.is_true(job.stats.slices > 1)
      assert.is_true(job.stats.longestSliceMs < 2 * W.SLICE_MS)
    end)
  end)

  describe("avoidance (the owner: \"Zaobilazi\")", function()
    -- A road: S (-50,0) - P (0,0) - T (1,0) - Q (201,0) - E (251,0); T is a node of the area to
    -- avoid, so its stretch to Q (200 yd) is the way through. A way round off the road
    -- (factor 2.5, Tuning.WAY.ROAD_FACTORS[3] since 1.4.0), P - U - Q, is `rho` times the stretch
    -- P - Q (201 yd) when given. t.from and
    -- t.to tag S and E (the nodes the player and the target join) with an area { faction, level }.
    local function road(t, rho, roundFactor)
      local from, to = t.from or {}, t.to or {}
      local nodes = { { -50, 0, 0, from[1], from[2] }, { 0, 0 }, { 1, 0, 0, t.faction, t.level }, { 201, 0 },
        { 251, 0, 0, to[1], to[2] } }
      local edges = {}
      both(edges, 1, 2); both(edges, 2, 3); both(edges, 3, 4); both(edges, 4, 5)
      if rho then
        local half = rho * 201 / 2
        nodes[6] = { 100.5, math.sqrt(half * half - 100.5 * 100.5) }
        both(edges, 2, 6, roundFactor or 2.5); both(edges, 6, 4, roundFactor or 2.5)
      end
      return graph(nodes, edges)
    end
    local function through(job, out)
      assert.is_true(job.found)
      return passes(out, 1, 0)
    end

    it("goes round the other faction's town when the way round off the road is up to about 1.5 times", function()
      assert.is_false(through(find(road({ faction = 2 }, 1.45), -50, 0, 251, 0, { faction = 1 })))
      assert.is_true(through(find(road({ faction = 2 }, 1.55), -50, 0, 251, 0, { faction = 1 })))
      -- on like ground (the way round on a road too) longer ways round still pay: up to 3.75 times
      assert.is_false(through(find(road({ faction = 2 }, 3.5, 1.0), -50, 0, 251, 0, { faction = 1 })))
      assert.is_true(through(find(road({ faction = 2 }, 4, 1.0), -50, 0, 251, 0, { faction = 1 })))
    end)

    it("walks through the player's own town and neutral ground", function()
      assert.is_true(through(find(road({ faction = 2 }, 1.45), -50, 0, 251, 0, { faction = 2 })))
      assert.is_true(through(find(road({ faction = 1 }, 1.45), -50, 0, 251, 0, { faction = 1 })))
      assert.is_true(through(find(road({ faction = 0 }, 1.45), -50, 0, 251, 0, { faction = 1 })))
      assert.is_true(through(find(road({ faction = 2 }, 1.45), -50, 0, 251, 0, {})))
    end)

    it("still goes through the other faction's town when there is no way round", function()
      local job, out = find(road({ faction = 2 }), -50, 0, 251, 0, { faction = 1 })
      assert.is_true(through(job, out))
    end)

    it("goes round an area DANGER_LEVELS or more above the player, and through one below that", function()
      assert.is_false(through(find(road({ level = 15 }, 1.45), -50, 0, 251, 0, { level = 10 })))
      assert.is_true(through(find(road({ level = 15 }, 1.55), -50, 0, 251, 0, { level = 10 })))
      assert.is_true(through(find(road({ level = 15 }, 1.45), -50, 0, 251, 0, { level = 11 })))
      -- an unknown level (0), or no player level, is no danger
      assert.is_true(through(find(road({ level = 0 }, 1.45), -50, 0, 251, 0, { level = 1 })))
      assert.is_true(through(find(road({ level = 15 }, 1.45), -50, 0, 251, 0, {})))
    end)

    it("still goes through a high area when there is no way round", function()
      assert.is_true(through(find(road({ level = 30 }), -50, 0, 251, 0, { level = 10 })))
    end)

    it("does not avoid the area an end is in: the player is there, or going there, anyway", function()
      -- the target, or the player, in the other faction's town
      assert.is_true(through(find(road({ faction = 2, to = { 2 } }, 1.45), -50, 0, 251, 0, { faction = 1 })))
      assert.is_true(through(find(road({ faction = 2, from = { 2 } }, 1.45), -50, 0, 251, 0, { faction = 1 })))
      -- the target, or the player, in an area as high or higher; a higher area is still avoided
      assert.is_true(through(find(road({ level = 15, to = { 0, 15 } }, 1.45), -50, 0, 251, 0, { level = 10 })))
      assert.is_true(through(find(road({ level = 15, to = { 0, 16 } }, 1.45), -50, 0, 251, 0, { level = 10 })))
      assert.is_true(through(find(road({ level = 15, from = { 0, 15 } }, 1.45), -50, 0, 251, 0, { level = 10 })))
      assert.is_false(through(find(road({ level = 16, to = { 0, 15 } }, 1.45), -50, 0, 251, 0, { level = 10 })))
    end)

    it("finds a long way into a higher area with no way round (4,800 yd, off road)", function()
      -- the review's case: a 160 x 160 field, the half nearest the target 10 levels up
      local g = field(160, 160, 32, function(x, y) if x + y > 4000 then return 0, 20 end end)
      local job = find(g, 300, 300, 3700, 3700, { level = 10, faction = 1 })
      assert.is_true(job.found)
      assert.is_true(job.stats.touched <= W.NODE_BUDGET)
    end)

    it("searches once more without avoidance when avoiding runs out of budget", function()
      -- a corridor with a road, crossed by a band 10 levels up that holds neither end: avoiding
      -- floods the corridor before the band (686 nodes), the plain way follows the road (177)
      local g = field(60, 20, 32, function(x) if x > 800 and x < 1100 then return 0, 20 end end, 10)
      local job = find(g, 0, 320, 1888, 320, { level = 10 })
      assert.is_true(job.found)
      assert.is_falsy(job.stats.retried)
      local saved = W.NODE_BUDGET
      local ok, err = pcall(function()
        W.NODE_BUDGET = 400
        job = find(g, 0, 320, 1888, 320, { level = 10 })
        assert.is_true(job.found)
        assert.is_true(job.stats.retried)
        assert.is_true(job.stats.touched <= 400)
        W.NODE_BUDGET = 100
        job = find(g, 0, 320, 1888, 320, { level = 10 })
        assert.equals("budget", job.reason)
        assert.is_true(job.stats.retried)
      end)
      W.NODE_BUDGET = saved
      assert(ok, err)
    end)
  end)

  describe("smoothing over open nodes", function()
    -- a zig-zag 1..7 at x = 0, 40, ..., 240, y = 0, 10, 0, 10, ... (41 yd apart: each end joins
    -- one node); closed[i] closes node i, layers[i] puts it on another layer
    local function zigzag(closed, layers)
      local nodes = {}
      for i = 1, 7 do
        nodes[i] = { 40 * (i - 1), (i % 2 == 0) and 10 or 0, layers and layers[i] or 0, 0, 0, not (closed and closed[i]) }
      end
      return chain(nodes, 2.5) -- off the road: a road's points are kept (1.4.0)
    end

    it("cuts straight across open nodes", function()
      local _, out = find(zigzag(), 0, 0, 240, 0)
      assert.same({ { 0, 0 }, { 240, 0 } }, points(out))
    end)

    it("keeps a node that is not open, and the points no open square reaches", function()
      local _, out = find(zigzag({ [4] = true }), 0, 0, 240, 0)
      assert.same({ { 0, 0 }, { 80, 0 }, { 120, 10 }, { 160, 0 }, { 240, 0 } }, points(out))
    end)

    it("keeps a road's points: the dots follow the road round its bends (1.4.0, the owner)", function()
      -- the same zig-zag of open nodes, all on a road
      local nodes = {}
      for i = 1, 7 do nodes[i] = { 40 * (i - 1), (i % 2 == 0) and 10 or 0, 0, 0, 0, true } end
      local _, out = find(chain(nodes, 1.0), 0, 0, 240, 0)
      assert.equal(7, #points(out))
      -- a road on part of it: the road's points stay, the rest is cut
      local edges = {}
      for i = 1, 6 do both(edges, i, i + 1, i <= 3 and 1.0 or 2.5) end
      local _, out2 = find(graph(nodes, edges), 0, 0, 240, 0)
      local p = points(out2)
      assert.same({ 0, 0 }, p[1])
      assert.same({ 40, 10 }, p[2])
      assert.same({ 80, 0 }, p[3])
      assert.same({ 120, 10 }, p[4])
      assert.same({ 240, 0 }, p[#p])
      assert.is_true(#p < 7)
    end)

    it("never cuts across a change of layer", function()
      local _, out = find(zigzag(nil, { 0, 0, 0, 1, 1, 1, 1 }), 0, 0, 240, 0)
      assert.same({ { 0, 0 }, { 80, 0 }, { 120, 10 }, { 240, 0 } }, points(out))
    end)

    it("keeps an edge's bend points", function()
      local edges = {}
      both(edges, 1, 2); both(edges, 2, 3, 1, { { 45, 12 } }); both(edges, 3, 4)
      local g = graph({ { 0, 0, 0, 0, 0, true }, { 30, 0, 0, 0, 0, true }, { 60, 0, 0, 0, 0, true },
        { 90, 0, 0, 0, 0, true } }, edges)
      local _, out = find(g, 0, 0, 90, 0)
      assert.is_true(passes(out, 45, 12))
    end)

    it("keeps every cut within OPEN_YD of an open node round a corner", function()
      local nodes = {}
      for i = 0, 3 do nodes[#nodes + 1] = { 30 * i, 0, 0, 0, 0, true } end
      for j = 1, 3 do nodes[#nodes + 1] = { 90, 30 * j, 0, 0, 0, true } end
      local _, out = find(chain(nodes, 2.5), 0, 0, 90, 90)
      assert.is_true(out.n >= 3 and out.n < 7)
      for i = 2, out.n do
        local x1, y1, x2, y2 = out.x[i - 1], out.y[i - 1], out.x[i], out.y[i]
        local steps = math.ceil(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2))
        for s = 0, steps do
          local x, y = x1 + (x2 - x1) * s / steps, y1 + (y2 - y1) * s / steps
          local inside = false
          for _, nd in ipairs(nodes) do
            if math.abs(x - nd[1]) <= W.OPEN_YD + 1e-9 and math.abs(y - nd[2]) <= W.OPEN_YD + 1e-9 then inside = true end
          end
          assert.is_true(inside, ("(%.1f, %.1f) is off the open ground"):format(x, y))
        end
      end
    end)

    it("works on a way's arrays: WalkRoute.smooth(out, open, r) -> n", function()
      local out = { n = 4, x = { 0, 20, 40, 60 }, y = { 0, 5, 0, 0 } }
      assert.equals(2, WR.smooth(out, { 0, 0, 0, 0 }, 23))
      assert.equals(2, out.n)
      assert.same({ { 0, 0 }, { 60, 0 } }, points(out))
      -- (30, 0) is 40 yd off (30, 40) and 30 yd off both ends: no square holds it
      out = { n = 3, x = { 0, 30, 60 }, y = { 0, 40, 0 } }
      assert.equals(3, WR.smooth(out, { 0, 0, 0 }, 23))
    end)

    it("never starts or ends a cut on a point that is not open, or on another layer", function()
      -- points 20 yd apart, nearer than OPEN_YD: each end lies in its neighbour's square
      local function zz() return { n = 5, x = { 0, 20, 40, 60, 80 }, y = { 0, 5, 0, 5, 0 } } end
      local out = zz()
      assert.equals(4, WR.smooth(out, { false, 0, 0, 0, false }, 23))
      assert.same({ { 0, 0 }, { 20, 5 }, { 60, 5 }, { 80, 0 } }, points(out))
      out = zz()
      assert.equals(4, WR.smooth(out, { 1, 0, 0, 0, 1 }, 23))
      assert.same({ { 0, 0 }, { 20, 5 }, { 60, 5 }, { 80, 0 } }, points(out))
      out = zz()
      assert.equals(2, WR.smooth(out, { 0, 0, 0, 0, 0 }, 23))
    end)
  end)

  describe("progress: WalkRoute.advance(out, px, py, first) -> first, offYd", function()
    local function way(...)
      local out, p = newOut(), { ... }
      for i = 1, #p, 2 do out.n = out.n + 1; out.x[out.n], out.y[out.n] = p[i], p[i + 1] end
      return out
    end

    it("moves the start to the player's place on the way, never back", function()
      local out = way(0, 0, 100, 0, 200, 0)
      local first, off = WR.advance(out, 50, 3, 1)
      assert.equals(1, first); assert.near(3, off, 1e-9)
      assert.same({ { 50, 0 }, { 100, 0 }, { 200, 0 } }, points(out))
      first, off = WR.advance(out, 150, -4, first)
      assert.equals(2, first); assert.near(4, off, 1e-9)
      assert.same({ 150, 0 }, points(out)[2])
      first, off = WR.advance(out, 120, 0, first)
      assert.equals(2, first); assert.near(30, off, 1e-9)
      assert.same({ 150, 0 }, points(out)[2])
    end)

    it("ends the way within DONE_YD of the target: first = n + 1", function()
      local out = way(0, 0, 100, 0, 200, 0)
      assert.equals(2, (WR.advance(out, 189, 0, 1)))
      assert.equals(4, (WR.advance(out, 191, 0, 2)))
      assert.equals(4, (WR.advance(out, 0, 0, 4)))
    end)

    it("looks AHEAD segments forward only", function()
      local out = newOut()
      for i = 1, 40 do out.x[i], out.y[i] = 10 * (i - 1), 0 end
      out.n = 40
      local first, off = WR.advance(out, 300, 0, 1)
      assert.equals(W.AHEAD, first)
      assert.near(300 - 10 * W.AHEAD, off, 1e-9)
    end)

    it("keeps to the earlier leg of a switchback when it is nearly as near", function()
      local out = way(0, 0, 100, 0, 100, 8, 0, 8)
      assert.equals(1, (WR.advance(out, 50, 5, 1)))
      assert.equals(3, (WR.advance(out, 50, 8, 1)))
    end)
  end)

  describe("the jobs share one set of search arrays", function()
    it("a second job on another graph is not misled by the first", function()
      local big = grid(20, 20, 32, { seed = 3 })
      find(big, 0, 0, 608, 608)
      -- the same node ids as the grid's first nodes, other places
      local _, out = find(chain({ { 0, 0 }, { 0, 100 }, { 0, 200 } }), 0, 0, 0, 200)
      assert.same({ { 0, 0 }, { 0, 100 }, { 0, 200 } }, points(out))
    end)

    it("a job whose arrays another job took ends with no way, its out as it was", function()
      local g = grid(20, 20, 32, { seed = 3 })
      local out = { n = 2, x = { 1, 2 }, y = { 3, 4 } }
      local job = WR.job(g, 0, 0, 0, 608, 608, { out = out, sliceMoves = 5 }, true)
      assert.is_false(job.run())
      assert.is_true((find(chain({ { 0, 0 }, { 0, 100 } }), 0, 0, 0, 100)).found)
      assert.is_true(job.run())
      assert.is_false(job.found)
      assert.equals("superseded", job.reason)
      assert.same({ n = 2, x = { 1, 2 }, y = { 3, 4 } }, out)
    end)

    it("a cancelled job ends with no way, its out as it was", function()
      local g = grid(20, 20, 32, { seed = 3 })
      local out = { n = 2, x = { 1, 2 }, y = { 3, 4 } }
      local job = WR.job(g, 0, 0, 0, 608, 608, { out = out, sliceMoves = 5 }, true)
      assert.is_false(job.run())
      job.cancel()
      assert.is_true(job.run())
      assert.is_false(job.found)
      assert.equals("cancelled", job.reason)
      assert.same({ n = 2, x = { 1, 2 }, y = { 3, 4 } }, out)
      -- the arrays are free again
      assert.is_true((find(g, 0, 0, 608, 608)).found)
    end)

    it("drops them on release, never while a job holds them", function()
      local g = grid(20, 20, 32, { seed = 3 })
      local job = WR.job(g, 0, 0, 0, 608, 608, { out = newOut(), sliceMoves = 5 }, true)
      assert.is_false(job.run())
      assert.is_false(WR.release())
      local runs = 0
      repeat runs = runs + 1 until job.run() or runs > 1000
      assert.is_true(job.found)
      assert.is_true(WR.release())
      assert.is_true((find(g, 0, 0, 608, 608)).found)
    end)

    it("never grows its arrays past NODE_BUDGET nodes, and drops a big search's when it ends", function()
      -- a 130 x 130 grid 24 yd apart (16,900 nodes) searched for an edgeless target node
      local g = grid(130, 130, 24, { extra = { { 3170, 3170 } } })
      WR.release()
      collectgarbage(); collectgarbage()
      local before = collectgarbage("count")
      local job = find(g, 0, 0, 3170, 3170)
      assert.equals("budget", job.reason)
      assert.equals(W.NODE_BUDGET, job.stats.touched)
      collectgarbage(); collectgarbage()
      assert.is_true(collectgarbage("count") - before < 100, "kept " .. (collectgarbage("count") - before) .. " KB")
    end)

    it("keeps its arrays between searches only after one that reached at most 2,048 nodes", function()
      -- a 50 x 50 grid searched whole (the target's node has no edges): 2,500 nodes reached
      local g = grid(50, 50, 32, { extra = { { 1650, 1650 } } })
      WR.release()
      collectgarbage(); collectgarbage()
      local before = collectgarbage("count")
      local job = find(g, 0, 0, 1650, 1650)
      assert.equals("noway", job.reason)
      assert.equals(2500, job.stats.touched)
      collectgarbage(); collectgarbage()
      assert.is_true(collectgarbage("count") - before < 50, "kept " .. (collectgarbage("count") - before) .. " KB")
    end)

    it("a broken graph ends the job once with its error and no way", function()
      local g = chain({ { 0, 0 }, { 100, 0 } })
      g.edges = function() error("broken tile") end
      local out = { n = 2, x = { 1, 2 }, y = { 3, 4 } }
      local job = WR.job(g, 0, 0, 0, 100, 0, { out = out }, true)
      local ok, err = pcall(job.run)
      assert.is_false(ok)
      assert.matches("broken tile", err)
      assert.is_true(job.done)
      assert.equals("error", job.reason)
      assert.equals(0, out.n)
      assert.is_true(job.run())
      assert.is_true((find(chain({ { 0, 0 }, { 0, 100 } }), 0, 0, 0, 100)).found)
    end)
  end)

  -----------------------------------------------------------------------------
  -- 1.3.0 (Contract C): the way through the passes between zones, piece by piece.
  -----------------------------------------------------------------------------
  describe("chained searches: WalkRoute.chainJob(g, mapID, xs, ys, n, opts, sliced)", function()
    -- The only way leaves the straight line by 700 yd, past SCOPE_YD; its bends are the passes.
    local DETOUR = { { 0, 0 }, { 0, 700 }, { 3000, 700 }, { 3000, 0 } }
    local function detour() return chain(DETOUR) end

    -- A chain job through the points pts ({ {x, y}, ... }).
    local function chainOf(g, pts, o, isSliced)
      local xs, ys = {}, {}
      for i, p in ipairs(pts) do xs[i], ys[i] = p[1], p[2] end
      return WR.chainJob(g, 0, xs, ys, #pts, o, isSliced)
    end

    -- The whole chain at once: job, out.
    local function through(g, pts, o)
      o = o or {}
      o.out = o.out or newOut()
      local job = chainOf(g, pts, o, false)
      assert.is_true(job.run())
      return job, o.out
    end

    -- Runs a sliced job to its end: the number of runs.
    local function runAll(job)
      local runs = 0
      repeat runs = runs + 1 until job.run() or runs > 10000
      return runs
    end

    local function old() return { n = 2, x = { 1, 2 }, y = { 3, 4 } } end

    it("runs one search per pair, in order, and joins them with each shared point once", function()
      assert.equals("noway", (find(detour(), 0, 0, 3000, 0)).reason) -- past SCOPE_YD in one search
      local calls, real = {}, WR.job
      WR.job = function(...)
        calls[#calls + 1] = { select(2, ...) }
        return real(...)
      end
      local ok, job, out = pcall(through, detour(), DETOUR)
      WR.job = real
      assert(ok, job)
      assert.is_true(job.found)
      assert.is_false(job.partial)
      assert.is_nil(job.reason)
      assert.same(DETOUR, points(out))
      assert.equals(1, out.first)
      assert.equals(3, #calls)
      for i = 1, 3 do
        assert.same({ 0, DETOUR[i][1], DETOUR[i][2], DETOUR[i + 1][1], DETOUR[i + 1][2] },
          { calls[i][1], calls[i][2], calls[i][3], calls[i][4], calls[i][5] })
      end
      -- the pieces' stats add up
      assert.near(4400, job.stats.length, 1e-6)
      assert.equals(4, job.stats.points)
      assert.equals(3, job.stats.slices)
      assert.equals(3, job.stats.pieces)
      assert.is_true(job.stats.expanded >= 3 and job.stats.touched >= 6)
    end)

    it("with two points it is WalkRoute.job's search", function()
      local g = grid(20, 20, 32, { seed = 3, open = 0.5 })
      local _, plain = find(g, 5, 5, 600, 590)
      local job, out = through(g, { { 5, 5 }, { 600, 590 } })
      assert.is_true(job.found)
      assert.same(points(plain), points(out))
    end)

    it("a later piece with no way: found and partial, the way up to the last piece found, its reason", function()
      -- nothing within SNAP_YD of the target
      local job, out = through(detour(), { { 0, 0 }, { 0, 700 }, { 3000, 700 }, { 3000, -900 } })
      assert.is_true(job.found)
      assert.is_true(job.partial)
      assert.equals("nosnap", job.reason)
      assert.same({ { 0, 0 }, { 0, 700 }, { 3000, 700 } }, points(out))
      assert.equals(1, out.first)
      assert.equals(2, job.stats.pieces)
    end)

    it("the first piece with no way: no way, as WalkRoute.job", function()
      local out = old()
      local job = through(detour(), { { 0, -900 }, { 0, 700 }, { 3000, 0 } }, { out = out })
      assert.is_false(job.found)
      assert.is_false(job.partial)
      assert.equals("nosnap", job.reason)
      assert.equals(0, out.n)
      -- past MAX_WAY_YD, too
      job, out = through(detour(), { { 0, 0 }, { 0, 6000 }, { 3000, 0 } })
      assert.is_false(job.found)
      assert.equals("far", job.reason)
      assert.equals(0, out.n)
    end)

    it("sliced: one slice of one piece a run, the same way; each piece starts on a run of its own", function()
      local g = grid(30, 30, 32, { open = 0.5, seed = 11 })
      local pts = { { 5, 5 }, { 480, 480 }, { 920, 900 } }
      local whole, wout = through(g, pts, { faction = 1, level = 10 })
      assert.is_true(whole.found)
      local out = newOut()
      local job = chainOf(g, pts, { faction = 1, level = 10, out = out, sliceMoves = 7 }, true)
      local runs = runAll(job)
      assert.is_true(job.done and job.found)
      assert.same(points(wout), points(out))
      assert.equals(whole.stats.expanded, job.stats.expanded)
      assert.equals(runs, job.stats.slices)
      assert.is_true(job.stats.largestSlice <= 7)
      -- without a slice limit each piece takes one run
      job = chainOf(g, pts, { out = newOut() }, true)
      assert.equals(2, runAll(job))
    end)

    it("leaves out as it was while it runs: a way drawn from it stays whole until the chain ends", function()
      local out = old()
      local job = chainOf(detour(), DETOUR, { out = out }, true)
      assert.is_false(job.run()) -- the first piece found
      assert.same(old(), out)
      runAll(job)
      assert.same(DETOUR, points(out))
    end)

    it("a pass point joins the layer the piece before ended on: no jump between a bridge and the ground", function()
      -- 1 (0,0) ground, up onto a bridge 2 (100,0) at the pass and on over 4 (200,0) to 5 (300,0);
      -- 3 (100,10) is the ground under the bridge, a cheaper way to 5 that 1 does not reach
      local edges = {}
      both(edges, 1, 2, 1.0)
      both(edges, 2, 4, 1.6)
      both(edges, 4, 5, 1.6)
      both(edges, 3, 5, 1.0)
      local g = graph({ { 0, 0, 0 }, { 100, 0, 1 }, { 100, 10, 0 }, { 200, 0, 1 }, { 300, 0, 0 } }, edges)
      local job, out = through(g, { { 0, 0 }, { 100, 0 }, { 300, 0 } })
      assert.is_true(job.found)
      assert.same({ { 0, 0 }, { 100, 0 }, { 200, 0 }, { 300, 0 } }, points(out))
      assert.is_false(passes(out, 100, 10))
    end)

    it("cancel: no way, out as it was, the search's arrays free", function()
      local g = grid(20, 20, 32, { seed = 3 })
      local out = old()
      local job = chainOf(g, { { 0, 0 }, { 320, 320 }, { 608, 608 } }, { out = out, sliceMoves = 5 }, true)
      assert.is_false(WR.busy())
      assert.is_false(job.run())
      assert.is_true(WR.busy())
      job.cancel()
      assert.is_false(WR.busy())
      assert.is_true(job.run())
      assert.is_false(job.found)
      assert.equals("cancelled", job.reason)
      assert.same(old(), out)
      assert.is_true((find(g, 0, 0, 608, 608)).found)
    end)

    it("a piece whose arrays another job took: superseded, out as it was", function()
      local g = grid(20, 20, 32, { seed = 3 })
      local out = old()
      local job = chainOf(g, { { 0, 0 }, { 320, 320 }, { 608, 608 } }, { out = out, sliceMoves = 5 }, true)
      assert.is_false(job.run())
      assert.is_true((find(chain({ { 0, 0 }, { 0, 100 } }), 0, 0, 0, 100)).found)
      assert.is_true(job.run())
      assert.is_false(job.found)
      assert.equals("superseded", job.reason)
      assert.same(old(), out)
    end)

    it("a later piece never takes the arrays from another job: the chain ends superseded, the other runs on", function()
      local out = old()
      local job = chainOf(detour(), DETOUR, { out = out }, true)
      assert.is_false(job.run()) -- the first piece found; the arrays free
      assert.is_false(WR.busy())
      local other = WR.job(grid(20, 20, 32, { seed = 3 }), 0, 0, 0, 608, 608, { out = newOut(), sliceMoves = 5 }, true)
      assert.is_false(other.run())
      assert.is_true(WR.busy())
      assert.is_true(job.run())
      assert.is_false(job.found)
      assert.equals("superseded", job.reason)
      assert.same(old(), out)
      runAll(other)
      assert.is_true(other.found)
      assert.is_false(WR.busy())
    end)

    it("an error in a piece ends the chain once with its error and no way", function()
      local g = detour()
      local out = old()
      local job = chainOf(g, DETOUR, { out = out }, true)
      assert.is_false(job.run())
      g.edges = function() error("broken tile") end
      local ok, err = pcall(job.run)
      assert.is_false(ok)
      assert.matches("broken tile", err)
      assert.is_true(job.done)
      assert.is_false(job.found)
      assert.equals("error", job.reason)
      assert.equals(0, out.n)
      assert.is_true(job.run())
      assert.is_false(WR.busy())
    end)

    it("busy(): whether a job holds the search's arrays", function()
      assert.is_false(WR.busy())
      local job = WR.job(grid(20, 20, 32, { seed = 3 }), 0, 0, 0, 608, 608, { out = newOut(), sliceMoves = 5 }, true)
      assert.is_false(WR.busy()) -- made, not yet run
      assert.is_false(job.run())
      assert.is_true(WR.busy())
      runAll(job)
      assert.is_false(WR.busy())
      find(detour(), 0, 0, 0, 700)
      assert.is_false(WR.busy())
    end)
  end)
end)
