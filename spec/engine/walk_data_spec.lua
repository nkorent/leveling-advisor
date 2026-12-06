-- The shipped walk data (LevelingAdvisor/Data/Walk0.lua, Walk1.lua, Walk2991.lua), decoded by
-- Engine/WalkGraph.lua. pipeline/tests/test_walk.py holds the encoder to these rules on synthetic
-- grids; this spec holds the files that ship to them, so a bad regeneration or a decoder regression
-- is caught here. A missing file fails: the data is part of every release.
--
-- What the data can tell. It has no water or height layer: the encoder never makes a node of a wet
-- cell and never draws a segment over water or a blocked cell (pipeline/walk.py), so "no edge leads
-- onto water" shows here as what follows from it: every edge ends on a node of the graph, is never
-- shorter than the straight line (a drawn way that cut a corner would), and stays within the
-- encoder's reach. Layers are floor classes, not heights, so "a drop is one-way" is held as: the
-- one-way ledge edges inside a block are still there, none was made two-way.
--
-- Cost. The header counts read every tile of each continent (about a second in all); the per-edge
-- rules read every EVERY_NTH-th tile, the reverse-edge ones the slowest: 16 of Eastern Kingdoms'
-- 397 tiles, 22 of Kalimdor's 531, all 24 of Zephras Isle; the open nodes every OPEN_EVERY_NTH-th
-- (about 3 seconds in all).
local chunk = require("spec.helpers.chunk")

local DIR = "LevelingAdvisor/Data/"
local MAPS = { 0, 1, 2991 }
local BYTES_MAX = 3000000           -- tools/build.sh and tools/release-check.sh gate the same number
local EVERY_NTH = 25                -- tiles sampled for the per-edge rules (a map under 100 tiles: all)
local OPEN_EVERY_NTH = 5         -- the open nodes are rare and cheap to find: more tiles
local TILE = 1600 / 3
local BLOCK_YD = 4 * TILE / 67
local BLOCKS = 17                   -- blocks a tile side holds
local BENDS_MAX = 3                 -- pipeline/walk.py
local EDGE_YD_MAX = 400             -- three blocks' diagonal with its bends; the longest edge is far below
local FACTORS = { [1.0] = true, [1.5] = true, [2.0] = true, [2.5] = true } -- Tuning.WAY.ROAD_FACTORS (1.4.0)

local function readHeader(map)
  local f = assert(io.open(DIR .. "Walk" .. map .. ".lua", "r"), "Data/Walk" .. map .. ".lua is missing")
  local lines = {}
  for _ = 1, 12 do lines[#lines + 1] = f:read("*l") end
  local size = f:seek("end")
  f:close()
  return table.concat(lines, "\n"), size
end

-- One graph over all three continents (the way the client loads them), tile keys sorted.
local ns = {}
chunk("LevelingAdvisor/Engine/WalkGraph.lua")("LevelingAdvisor", ns)
for _, map in ipairs(MAPS) do
  assert(io.open(DIR .. "Walk" .. map .. ".lua", "r"), "Data/Walk" .. map .. ".lua is missing"):close()
  chunk(DIR .. "Walk" .. map .. ".lua")("LevelingAdvisor", ns)
end
local graph = ns.WalkGraph.new(ns.Data.walk)

local function tileKeys(map)
  local keys = {}
  for key in pairs(ns.Data.walk[map]) do keys[#keys + 1] = key end
  table.sort(keys)
  return keys
end

-- fn(id) for every node id of the map's tiles, every `every`-th tile (WalkGraph.new gives the maps
-- their slots in sorted order; an id is (slot * 16384 + tile key) * 4096 + block * 8 + part).
local function eachNode(map, every, fn)
  local slot
  for i, m in ipairs(MAPS) do
    if m == map then slot = i end
  end
  local keys = tileKeys(map)
  for k = 1, #keys, every do
    local tileId = slot * 16384 + keys[k]
    for block = 0, BLOCKS * BLOCKS - 1 do
      for part = 0, 6 do
        local id = (tileId * 4096) + block * 8 + part
        if graph:node(id) then fn(id) end
      end
    end
  end
end

local function sampleOf(map)
  return #tileKeys(map) < 100 and 1 or EVERY_NTH
end

-- A node's edges as a list ({ to, yards, factor, bends }): the graph's cursors are shared, so a
-- loop over one node's edges must not start another loop (WalkGraph's header).
local function edgesOf(id)
  local out = {}
  for to, yards, factor, _, bends in graph:edges(id) do
    out[#out + 1] = { to = to, yards = yards, factor = factor, bends = bends }
  end
  return out
end

local function hasEdge(from, to)
  for t in graph:edges(from) do
    if t == to then return true end
  end
  return false
end

-- A world position's block, numbered across tile borders.
local function blockOf(x, y)
  local function axis(v)
    local tile = math.floor(v / TILE)
    return tile * BLOCKS + math.min(BLOCKS - 1, math.floor((v - tile * TILE) / BLOCK_YD))
  end
  return axis(x), axis(y)
end

describe("the shipped walk data", function()
  describe("the files", function()
    for _, map in ipairs(MAPS) do
      it("Walk" .. map .. ".lua names its sources and licence, and is not to be edited", function()
        local header = readHeader(map)
        assert.truthy(header:find("Shortest Path Forever", 1, true))
        assert.truthy(header:find("GPL-3.0-or-later", 1, true))
        assert.truthy(header:find("commit %x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x"))
        assert.truthy(header:find("Do not edit.", 1, true))
        assert.truthy(header:find("Format 1", 1, true))
      end)
    end

    it("together stay within the size gate", function()
      local total = 0
      for _, map in ipairs(MAPS) do
        local _, size = readHeader(map)
        total = total + size
      end
      assert.is_true(total <= BYTES_MAX, "the walk data is " .. total .. " bytes")
    end)
  end)

  describe("decoded in full", function()
    for _, map in ipairs(MAPS) do
      it("Walk" .. map .. ".lua holds the tiles, nodes and edges its header counts (no edge dangles)", function()
        local tiles, nodes, edges = readHeader(map):match("(%d+) tiles, (%d+) nodes, (%d+) edges")
        assert.truthy(tiles, "no counts line in the header")
        local gotNodes, gotEdges = 0, 0
        eachNode(map, 1, function(id)
          gotNodes = gotNodes + 1
          for _ in graph:edges(id) do gotEdges = gotEdges + 1 end
        end)
        assert.equals(tonumber(tiles), #tileKeys(map))
        assert.equals(tonumber(nodes), gotNodes)
        -- an edge to a missing node is skipped by the decoder, so a short count is a dangling edge
        assert.equals(tonumber(edges), gotEdges)
      end)
    end
  end)

  describe("every edge, on a sample of the tiles", function()
    for _, map in ipairs(MAPS) do
      it("Walk" .. map .. ".lua: ends on another node, is no shorter than the straight line, and is bounded", function()
        local seen = 0
        eachNode(map, sampleOf(map), function(id)
          local x, y, layer, faction, level = graph:node(id)
          assert.is_true(layer == 0 or layer == 1)
          assert.is_true(faction >= 0 and faction <= 2)
          assert.is_true(level >= 0 and level <= 127)
          for _, e in ipairs(edgesOf(id)) do
            seen = seen + 1
            local tx, ty = graph:node(e.to)
            assert.truthy(tx, "an edge of node " .. id .. " leaves the graph")
            assert.are_not.equal(id, e.to)
            local straight = math.sqrt((tx - x) ^ 2 + (ty - y) ^ 2)
            assert.is_true(e.yards >= straight - 1e-6, "an edge of node " .. id .. " cuts a corner")
            assert.is_true(e.yards <= EDGE_YD_MAX, "an edge of node " .. id .. " is " .. e.yards .. " yd")
            assert.is_true(FACTORS[e.factor], "cost factor " .. tostring(e.factor))
            assert.is_true(e.bends <= BENDS_MAX)
          end
        end)
        assert.is_true(seen > 1000, "only " .. seen .. " edges read")
      end)
    end
  end)

  describe("a ledge drop", function()
    for _, map in ipairs(MAPS) do
      it("Walk" .. map .. ".lua: stays one-way (a block's own parts still have edges without a way back)", function()
        local oneWay, total = 0, 0
        eachNode(map, sampleOf(map), function(id)
          for _, e in ipairs(edgesOf(id)) do
            total = total + 1
            if math.floor(e.to / 8) == math.floor(id / 8) and not hasEdge(e.to, id) then oneWay = oneWay + 1 end
          end
        end)
        assert.is_true(oneWay > 0, "no one-way edge between two parts of one block")
        -- they are few: a share that large would be a broken (half-removed) reverse set
        assert.is_true(oneWay < total / 10, oneWay .. " of " .. total .. " edges")
      end)
    end
  end)

  describe("an open node", function()
    for _, map in ipairs({ 0, 1 }) do
      it("Walk" .. map .. ".lua: is ground, and its 8 neighbour blocks are ground it walks to and back from", function()
        local opens = 0
        eachNode(map, OPEN_EVERY_NTH, function(id)
          local x, y, layer, _, _, open = graph:node(id)
          if not open then return end
          opens = opens + 1
          assert.equals(0, layer, "open node " .. id .. " is on a floor")
          local bx, by = blockOf(x, y)
          local next = {}
          for _, e in ipairs(edgesOf(id)) do
            local tx, ty, tlayer = graph:node(e.to)
            local nx, ny = blockOf(tx, ty)
            if math.abs(nx - bx) <= 1 and math.abs(ny - by) <= 1 and (nx ~= bx or ny ~= by) then
              assert.equals(0, tlayer, "open node " .. id .. " walks onto a floor")
              assert.is_true(hasEdge(e.to, id), "open node " .. id .. " has no way back from a neighbour")
              next[nx .. "," .. ny] = true
            end
          end
          local n = 0
          for _ in pairs(next) do n = n + 1 end
          assert.equals(8, n, "open node " .. id .. " reaches " .. n .. " of its 8 neighbour blocks")
        end)
        assert.is_true(opens > 30, "only " .. opens .. " open nodes read")
      end)
    end
  end)
end)
