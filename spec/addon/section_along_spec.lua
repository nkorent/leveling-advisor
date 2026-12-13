-- "Collect … along the way" in the Leveling Advisor section (1.1.0 Task 7; the owner, 2026-12-03
-- 16:11 and 16:13): under the current step's lines, at most two objectives of the log's quests
-- gathered from objects that lie by the way ahead (Engine/Along.lua), counted live like the step's
-- own objective lines (TaskBox.addAlong). The whole addon loads (ui.load) with S18's druid in
-- Darkshore.
--
-- The fake world (as in way_spec): Darkshore (1439) on continent 1, map point (x, y) (0-100) at
-- world (1000 - 10y, 1000 - 10x) yards, x to the north and y to the west. The player stands at
-- world (590, 620) (map 38, 41); the step's waypoint at map 60, 41 is world (590, 400): the line
-- to it runs east along world x = 590.
local ui = require("spec.helpers.ui")
local fakeGraph = require("spec.helpers.walk_graph_fake")

local MAPS = { [1439] = { continent = 1, top = 1000, left = 1000, size = 1000 } }
local KILL = "Marine Tidehunter"
local PICKUP = "Pick up The Blackwood Corrupted from Sentinel Shaya"

-- Quest 966 (in S18's log) gets a kill, five items from objects and a mob drop. Each point: its
-- world place and what it shows.
local function withGatherers(data)
  -- S18's finished Beached Sea Creature is handed in elsewhere (1.11.1: one by the way is a line)
  local sea = data.quests[4730][12]
  sea[3], sea[4], sea[5] = 1440, 90.0, 90.0 -- on another map (1.12.0: one on this map is a line too)
  local q = data.quests[966]
  q[26] = {
    { 1, 3371, KILL, 10 },
    { 3, 5001, "Glowcap", 6, { "Glowcap Patch" }, 2 },
    { 3, 5002, "Moonpetal Lily", 4, { "Lily Pad" }, 2 },
    { 3, 5003, "Sea Salt", 2, { "Salt Crust" }, 2 },
    { 3, 5004, "Wolf Pelt", 5, { "Gray Wolf" }, 1 },
    { 3, 5005, "Far Bloom", 3, { "Bloom" }, 2 },
    { 3, 5006, "Old Root", 2, { "Root Pile" }, 2 },
  }
  q[13] = {
    { 1439, 90.0, 90.0, 1 }, -- the kill, far off (1.11.0: one by the way is listed, along_spec)
    { 1439, 45.0, 42.0, 2 }, -- (580, 550): 10 yd off the line, 70 along it
    { 1439, 50.0, 40.0, 3 }, -- (600, 500): 10 yd off, 120 along
    { 1439, 55.0, 41.0, 4 }, -- (590, 450): on the line, 170 along
    { 1439, 90.0, 91.0, 5 }, -- a mob drop, far off
    { 1439, 45.0, 50.0, 6 }, -- (500, 550): 90 yd off
    { 1439, 35.0, 41.0, 7 }, -- (590, 650): 30 yd behind the player
  }
end

-- A grid of walk nodes 50 yd apart over world x and y 0..1000 on continent 1 (way_spec's).
local function grid()
  local nodes, edges, at = {}, {}, {}
  for i = 0, 20 do
    for j = 0, 20 do
      nodes[#nodes + 1] = { i * 50, j * 50, 0, 0, 0, false }
      at[i * 100 + j] = #nodes
    end
  end
  for i = 0, 20 do
    for j = 0, 20 do
      for di = -1, 1 do
        for dj = -1, 1 do
          local b = (di ~= 0 or dj ~= 0) and at[(i + di) * 100 + j + dj]
          if b then edges[#edges + 1] = { at[i * 100 + j], b, 1 } end
        end
      end
    end
  end
  return { [1] = { nodes = nodes, edges = edges } }
end

describe("collect along the way (1.1.0 Task 7)", function()
  local ns, env, fake, Section, world

  local function load(opts)
    opts = opts or {}
    world = { x = 590, y = 620, instance = 1 }
    -- without Engine/Along.lua: an update applied with a /reload only
    local files = opts.withoutAlong and { "Engine/Along.lua" } or {}
    ns, env, fake = ui.withoutFiles(files, ui.load, {
      state = "S18",
      chardb = { settings = { guide = false } },
      patch = opts.patch or withGatherers,
      globals = {
        UnitPosition = function()
          if world.x == nil then return nil end
          return world.x, world.y, 0, world.instance
        end,
      },
      wrap = {
        C_Map = function(m)
          m.GetWorldPosFromMapPos = function(mapID, pos)
            local mp = MAPS[mapID]
            if not mp then return nil end
            return mp.continent, ui.vector(mp.top - pos.y * mp.size, mp.left - pos.x * mp.size)
          end
          return m
        end,
      },
    })
    fake.flush()
    Section = ns.UI.Section
  end

  -- Our waypoint at map (x, y) of Darkshore with the task `actions`.
  local function waypoint(actions, x, y)
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = x or 60.0, y = y or 41.0, quests = {},
      task = { actions = actions } }, { quiet = true }))
    fake.flush()
  end

  -- The quest log's live objectives of 966: `have` of each item by name.
  local function live(have)
    local list = { { text = KILL .. " slain: 0/10", type = "monster", finished = false, numFulfilled = 0,
      numRequired = 10 } }
    for _, e in ipairs({ { "Glowcap", 6 }, { "Moonpetal Lily", 4 }, { "Sea Salt", 2 }, { "Wolf Pelt", 5 },
        { "Far Bloom", 3 }, { "Old Root", 2 } }) do
      local n = have[e[1]] or 0
      list[#list + 1] = { text = e[1] .. ": " .. n .. "/" .. e[2], type = "item", finished = n >= e[2],
        numFulfilled = n, numRequired = e[2] }
    end
    fake.setLog(966, { objectives = list })
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
  end

  -- The shown lines as { text, progress }.
  local function lines()
    local out = {}
    for i, r in ipairs(Section.frame.lines) do
      if r:IsShown() then
        out[i] = { r.text:GetText(), r.progress:IsShown() and r.progress:GetText() or nil }
      end
    end
    return out
  end

  local function noErrors() assert.same({}, env.errors) end

  it("lists up to two objects to gather by the line to the step, under its lines, with the data's counts", function()
    load()
    waypoint({ { 4763, "pickup" } })
    -- not the mob drop, the point 90 yd off the line nor the one behind the player; the third by
    -- the line (Sea Salt) waits for a free line
    assert.same({ { PICKUP }, { "Collect Glowcap along the way", "0/6" },
      { "Collect Moonpetal Lily along the way", "0/4" } }, lines())
    -- the place line follows them
    local f = Section.frame
    assert.is_true(select(5, f.place:GetPoint(1)) < select(5, f.lines[3]:GetPoint(1)))
    noErrors()
  end)

  it("counts them live like the step's own lines; a finished one goes and the next takes its place", function()
    load()
    waypoint({ { 4763, "pickup" } })
    live({ Glowcap = 2 })
    assert.same({ { PICKUP }, { "Collect Glowcap along the way", "2/6" },
      { "Collect Moonpetal Lily along the way", "0/4" } }, lines())
    live({ Glowcap = 4, ["Moonpetal Lily"] = 1 })
    assert.same({ "4/6", "1/4" }, { lines()[2][2], lines()[3][2] })
    live({ Glowcap = 6, ["Moonpetal Lily"] = 1 })
    assert.same({ { PICKUP }, { "Collect Moonpetal Lily along the way", "1/4" },
      { "Collect Sea Salt along the way", "0/2" } }, lines())
    noErrors()
  end)

  it("follows the step: its own quest's objectives are its lines, and another place has its own", function()
    load()
    waypoint({ { 4763, "pickup" } })
    assert.equal("Collect Glowcap along the way", lines()[2][1])
    -- the step is 966's own objectives: the block lists them, none "along the way"
    waypoint({ { 966, "objective" } })
    for _, l in ipairs(lines()) do
      assert.is_nil(l[1]:find("along the way", 1, true), l[1])
    end
    assert.equal("Kill " .. KILL, lines()[1][1])
    -- a step to the north (map 37, 30: world (700, 630)): the old root, behind the player on the
    -- way east, is by this line; the others are behind it
    waypoint({ { 4763, "pickup" } }, 37.0, 30.0)
    assert.same({ { PICKUP }, { "Collect Old Root along the way", "0/2" } }, lines())
    noErrors()
  end)

  it("a click on one shows its point by the way on the map", function()
    load()
    waypoint({ { 4763, "pickup" } })
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    local f = Section.frame
    f.lines[3]:GetScript("OnMouseUp")(f.lines[3], "LeftButton")
    assert.same({ 1439, 50.0, 40.0 }, { show.calls[1][1], show.calls[1][2], show.calls[1][3] })
    noErrors()
  end)

  it("follows the way's points when there is a way, not the straight line", function()
    -- the far bloom at (720, 560) instead
    load({ patch = function(data)
      withGatherers(data)
      data.quests[966][13][6] = { 1439, 44.0, 28.0, 6 }
    end })
    -- the way bends: north from the player to (700, 610), east to (700, 400), then south to the
    -- step. The glowcap and the lily by the straight line are far from it (the old root still
    -- behind); the far bloom lies 20 yd from its second leg, the sea salt 50 yd from its end.
    local w = { version = 1, mapID = 1, n = 4, first = 1, x = { 590, 700, 700, 590 }, y = { 620, 610, 400, 400 },
      tx = 590, ty = 400 }
    ns.Way.current = function() return w end
    waypoint({ { 4763, "pickup" } })
    assert.same({ { PICKUP }, { "Collect Far Bloom along the way", "0/3" }, { "Collect Sea Salt along the way", "0/2" } },
      lines())
    noErrors()
  end)

  it("the way back to the corpse (w.corpse, 1.1.1) does not lead to the step: the straight line, as with no way", function()
    load()
    local w = { version = 1, mapID = 1, n = 4, first = 1, x = { 590, 700, 700, 590 }, y = { 620, 610, 400, 400 },
      tx = 590, ty = 400, corpse = true }
    ns.Way.current = function() return w end
    waypoint({ { 4763, "pickup" } })
    assert.same({ { PICKUP }, { "Collect Glowcap along the way", "0/6" },
      { "Collect Moonpetal Lily along the way", "0/4" } }, lines())
    noErrors()
  end)

  it("a way found, and walking past its first line, make the lines again", function()
    load()
    ns.Data.walk = { [1] = {} }
    local g = fakeGraph(grid())
    ns.WalkGraph.new = function() return g end
    waypoint({ { 4763, "pickup" } })
    -- no way yet: the straight line
    assert.equal("Collect Glowcap along the way", lines()[2][1])
    local target = { mapID = 1439, x = 60.0, y = 41.0 }
    ns.Way.useTarget(function() return target end)
    local refresh = ui.spy(Section, "refresh")
    ns.Way.refresh()
    fake.flush()
    assert.is_table(ns.Way.current())
    assert.is_true(refresh.n >= 1) -- the way found
    assert.equal("Collect Glowcap along the way", lines()[2][1])
    -- walking east along the way past the glowcap and the lily, with no quest event
    local f = ns.Way.frame
    for y = 600, 460, -20 do
      world.y = y
      f:GetScript("OnUpdate")(f, 0.25)
      fake.flush()
    end
    assert.same({ { PICKUP }, { "Collect Sea Salt along the way", "0/2" } }, lines())
    noErrors()
  end)

  it("without Engine/Along.lua (an update applied with a /reload only) there is no such line and no error", function()
    load({ withoutAlong = true })
    waypoint({ { 4763, "pickup" } })
    assert.same({ { PICKUP } }, lines())
    noErrors()
  end)

  it("words an object to use as \"Look for … along the way\", and leaves out a finished one", function()
    load()
    local TB, db = ns.UI.TaskBox, ns.Advisor.db
    local q = db:quest(966)
    local rune = { index = 9, kind = 2, id = 7001, name = "Moonwell Rune" }
    local found = {
      { questID = 966, objectiveIndex = 9, objective = rune, point = { mapID = 1439, x = 1, y = 2 } },
      { questID = 966, objectiveIndex = 2, objective = q.objectives[2], point = q.points[2] },
    }
    local model = { title = "Step", lines = { { text = "Kill " .. KILL, done = false } } }
    TB.addAlong(model, found, 2, db, function() return nil end, ns.Util.dataName)
    assert.same({ text = "Look for Moonwell Rune along the way", done = false, questID = 966, objectiveIndex = 9,
      place = found[1].point }, model.lines[2])
    assert.same({ text = "Collect Glowcap along the way", progress = "0/6", done = false, questID = 966,
      objectiveIndex = 2, place = q.points[2] }, model.lines[3])
    -- the live list has the glowcaps done: no line for them
    model.lines[2], model.lines[3] = nil, nil
    local list = { { text = "Glowcap: 6/6", type = "item", finished = true, numFulfilled = 6, numRequired = 6 } }
    TB.addAlong(model, found, 2, db, function() return list end, ns.Util.dataName)
    assert.equal(2, #model.lines)
    assert.equal("Look for Moonwell Rune along the way", model.lines[2].text)
    noErrors()
  end)

  it("words a finished quest's hand-in as \"Turn in … along the way\", beside the others (1.11.1)", function()
    load()
    local TB, db = ns.UI.TaskBox, ns.Advisor.db
    local q = db:quest(966)
    local at = { mapID = 1439, x = 1, y = 2 }
    local found = {
      { questID = 966, objectiveIndex = 0, turnIn = true, point = at },
      { questID = 966, objectiveIndex = 2, objective = q.objectives[2], point = q.points[2] },
      { questID = 966, objectiveIndex = 3, objective = q.objectives[3], point = q.points[3] },
    }
    local model = { title = "Step", lines = {} }
    TB.addAlong(model, found, 3, db, function() return nil end, ns.Util.dataName)
    assert.same({ text = "Turn in " .. q.name .. " along the way", done = false, questID = 966, place = at },
      model.lines[1])
    assert.equal(3, #model.lines) -- the hand-in and ALONG_LINES of the others
    noErrors()
  end)
end)
