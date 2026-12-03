-- Core/Way.lua: the way from the player to the guide's target (0.10.0 Task 5; spec
-- docs/superpowers/specs/2026-12-03-map-trail-design.md, "The way, in game"; the plan's Contract W).
-- The whole addon loads (ui.load); the walk graph is a synthetic grid (spec/helpers/walk_graph_fake.lua) or the
-- shipped data, and the guide's target is a provider the test registers (Way.useTarget) unless the test is
-- about the real one.
--
-- Conventions (as in compass_spec): world positions (UnitPosition, C_Map.GetWorldPosFromMapPos)
-- in yards, x grows to the north and y to the west. The fake world: Darkshore (1439) on continent 1,
-- its map's (0, 0) at world (1000, 1000) and 1000 yd each way, so map point (x, y) (0-100) is world
-- (1000 - 10 * y, 1000 - 10 * x); Loch Modan (1432) on continent 0, (0, 0) at world (5000, 5000).
local ui = require("spec.helpers.ui")
local chunk = require("spec.helpers.chunk")
local fakeGraph = require("spec.helpers.walk_graph_fake")

local MAPS = {
  [1439] = { continent = 1, top = 1000, left = 1000, size = 1000 },
  [1432] = { continent = 0, top = 5000, left = 5000, size = 1000 },
}
local CODE = { "Core/Way.lua", "Engine/WalkGraph.lua", "Engine/WalkRoute.lua", "UI/WayMap.lua", "UI/WayMinimap.lua" }

-- A spot of the guide (0-100 on its map) at world (wx, wy) of Darkshore.
local function spot(wx, wy) return { mapID = 1439, x = (1000 - wy) / 10, y = (1000 - wx) / 10 } end

-- A grid of nodes 50 yd apart over world x and y 0..1000 on continent 1, joined to their 8
-- neighbours both ways (all on the road). opts.hole = { x1, x2, y1, y2 }: no nodes in it.
local function grid(opts)
  opts = opts or {}
  local nodes, edges, at = {}, {}, {}
  local function key(i, j) return i * 100 + j end
  for i = 0, 20 do
    for j = 0, 20 do
      local x, y = i * 50, j * 50
      local h = opts.hole
      if not (h and x >= h[1] and x <= h[2] and y >= h[3] and y <= h[4]) then
        nodes[#nodes + 1] = { x, y, 0, 0, 0, false }
        at[key(i, j)] = #nodes
      end
    end
  end
  for i = 0, 20 do
    for j = 0, 20 do
      local a = at[key(i, j)]
      if a then
        for di = -1, 1 do
          for dj = -1, 1 do
            local b = (di ~= 0 or dj ~= 0) and at[key(i + di, j + dj)]
            if b then edges[#edges + 1] = { a, b, 1 } end
          end
        end
      end
    end
  end
  return { [1] = { nodes = nodes, edges = edges } }
end

describe("Core/Way", function()
  local ns, env, fake, Way, W
  local world, target, searches, told, progressed

  -- The addon with a synthetic walk graph (opts.graph: walk_graph_fake input; default grid()), the player
  -- at world.x, world.y on continent world.instance, and the guide's target `target`.
  -- opts.walk = false: no walk data at all; opts.load: extra ui.load options.
  local function load(opts)
    opts = opts or {}
    world = { x = 500, y = 900, instance = 1, level = 20, faction = "Alliance" }
    local lo = {
      noData = true,
      globals = {
        UnitPosition = function(unit)
          assert.equal("player", unit)
          if world.x == nil then return nil end
          return world.x, world.y, 0, world.instance
        end,
        UnitLevel = function() return world.level end,
        UnitFactionGroup = function() return world.faction end,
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
    }
    for k, v in pairs(opts.load or {}) do lo[k] = v end
    ns, env, fake = ui.load(lo)
    fake.flush()
    Way, W = ns.Way, ns.Tuning.WAY
    ns.Data = ns.Data or {}
    if opts.walk ~= false then
      ns.Data.walk = ns.Data.walk or { [1] = {} }
      local g = fakeGraph(opts.graph or grid())
      ns.WalkGraph.new = function() return g end
    end
    target = opts.target
    Way.useTarget(function() return target end)
    searches = {}
    local job = ns.WalkRoute.job
    ns.WalkRoute.job = function(...)
      searches[#searches + 1] = { select(2, ...) }
      return job(...)
    end
    told, progressed = 0, 0
    Way.onChange(function() told = told + 1 end)
    Way.progressed(function() progressed = progressed + 1 end)
    Way.refresh()
    fake.flush()
  end

  -- s seconds of frames of 0.25 s, the scheduler's jobs run after each
  local function step(s)
    for _ = 1, math.floor(s / 0.25 + 0.5) do
      local f = Way.frame
      local fn = f:GetScript("OnUpdate")
      if fn and f:IsShown() then fn(f, 0.25) end
      fake.flush()
    end
  end

  local function walk(x, y)
    world.x, world.y = x, y
  end

  -- Walks along the way (x = 500) from y 900 to y, at most 60 yd a second.
  local function along(y)
    local at = world.y
    while at > y do
      at = math.max(y, at - 60)
      walk(500, at)
      step(1)
    end
  end

  local function noErrors() assert.same({}, env.errors) end

  -----------------------------------------------------------------------------
  -- The way.
  -----------------------------------------------------------------------------
  it("finds the way to the guide's target through the scheduler: Contract W's table", function()
    load({ target = spot(500, 100) })
    local w = Way.current()
    assert.is_table(w)
    assert.equal(1, w.version)
    assert.equal(1, w.mapID)
    assert.equal(1, w.first)
    assert.is_true(w.n >= 2)
    -- from the player to the target, in world yards
    assert.same({ 500, 900 }, { w.x[1], w.y[1] })
    assert.same({ 500, 100 }, { w.x[w.n], w.y[w.n] })
    assert.same({ 500, 100 }, { w.tx, w.ty })
    assert.equal(1, told)
    assert.equal(1, #searches)
    -- the search's place, target, faction and level
    local s = searches[1]
    assert.same({ 1, 500, 900, 500, 100 }, { s[1], s[2], s[3], s[4], s[5] })
    assert.equal(1, s[6].faction)
    assert.equal(20, s[6].level)
    assert.equal(w, s[6].out) -- the arrays are the way's own
    -- the target on the ground; the player's layer unknown (no height read): the nearest of each
    assert.equal(0, s[6].toLayer)
    assert.is_false(s[6].fromLayer)
    noErrors()
  end)

  it("a way to a spot marked corpse (1.1.1: MapPins.wayTarget's) is marked corpse; the next one is not", function()
    load({ target = spot(500, 100) })
    assert.is_false(Way.current().corpse)
    local corpse = spot(250, 750)
    corpse.corpse = true
    target = corpse
    Way.refresh()
    fake.flush()
    local w = Way.current()
    assert.is_true(w.corpse)
    assert.same({ 250, 750 }, { w.tx, w.ty })
    assert.equal(2, w.version)
    target = spot(500, 100)
    Way.refresh()
    fake.flush()
    assert.is_false(Way.current().corpse)
    noErrors()
  end)

  it("a target or a player on a cave or building map joins the floor layer", function()
    load()
    env.C_Map.GetMapInfo = function(mapID) return { mapID = mapID, mapType = mapID == 1439 and 5 or 3 } end
    env.C_Map.GetBestMapForUnit = function() return 1439 end
    target = spot(500, 100)
    Way.refresh()
    fake.flush()
    assert.equal(1, searches[1][6].toLayer)
    assert.equal(1, searches[1][6].fromLayer)
    noErrors()
  end)

  it("runs the search as a job of the scheduler, in slices with debugprofilestop", function()
    local ms = 0
    load({ load = { globals = {
      debugprofilestop = function() ms = ms + 3; return ms end,
      UnitPosition = function() return 0, 0, 0, 1 end,
    } } })
    local jobs = 0
    local S = ns.Advisor.scheduler
    local add = S.addJob
    S.addJob = function(self, job) jobs = jobs + 1; return add(self, job) end
    target = spot(1000, 1000) -- 1,414 yd: more than one slice
    Way.refresh()
    assert.is_nil(Way.current()) -- not yet: the job runs on later frames
    fake.flush()
    assert.equal(1, jobs)
    assert.is_table(Way.current())
    assert.is_true(searches[1][6].clock ~= nil)
    assert.truthy(Way.debugLine():find("slices", 1, true))
    noErrors()
  end)

  it("the way's start follows the player every 0.25 s (progressed); within 10 yd of the target it ends", function()
    load({ target = spot(500, 100) })
    local w = Way.current()
    walk(500, 870)
    step(0.25)
    assert.equal(1, progressed)
    -- the start is the player's place on the way
    assert.near(870, w.y[w.first], 1)
    step(0.25) -- standing still: no news
    assert.equal(1, progressed)
    along(400)
    assert.is_true(progressed >= 2)
    assert.is_true(w.first > 1)
    assert.near(400, w.y[w.first], 1)
    along(108)
    assert.is_nil(Way.current())
    assert.equal(2, told)
    -- arrived: no new search while the player stays near
    walk(500, 150)
    step(3)
    assert.equal(1, #searches)
    assert.is_nil(Way.current())
    noErrors()
  end)

  -----------------------------------------------------------------------------
  -- When a way is looked for.
  -----------------------------------------------------------------------------
  it("a new target drops the old way at once and looks again", function()
    load({ target = spot(500, 100) })
    assert.equal(1, #searches)
    local v = Way.current().version
    target = spot(900, 500)
    local seen
    Way.onChange(function() seen = seen or Way.current() or "cleared" end)
    Way.refresh()
    assert.equal("cleared", seen)
    fake.flush()
    assert.equal(2, #searches)
    local w = Way.current()
    assert.equal(v + 1, w.version)
    assert.same({ 900, 500 }, { w.tx, w.ty })
    noErrors()
  end)

  it("the 1 s check finds a new target by itself", function()
    load({ target = spot(500, 100) })
    target = spot(900, 500)
    step(1)
    assert.equal(2, #searches)
    assert.same({ 900, 500 }, { Way.current().tx, Way.current().ty })
    noErrors()
  end)

  it("a jump of more than 100 yd within a second looks again; walking does not", function()
    load({ target = spot(500, 100) })
    step(1)
    walk(500, 820) -- 80 yd, along the way
    step(1)
    assert.equal(1, #searches)
    walk(200, 600) -- 361 yd in a second: the Hearthstone, a portal
    step(1)
    assert.equal(2, #searches)
    assert.same({ 200, 600 }, { Way.current().x[1], Way.current().y[1] })
    noErrors()
  end)

  it("no search on a flight; the landing looks again", function()
    load({ target = spot(500, 100) })
    step(1)
    local taxi = true
    env.UnitOnTaxi = function() return taxi end
    for _, p in ipairs({ { 400, 900 }, { 300, 900 }, { 200, 900 }, { 100, 900 } }) do
      walk(p[1], p[2])
      step(1)
    end
    assert.equal(1, #searches)
    taxi = false
    step(1)
    assert.equal(2, #searches)
    noErrors()
  end)

  it("off the way by more than 30 yd on 2 checks in a row looks again", function()
    load({ target = spot(500, 100) })
    along(700)
    walk(560, 700) -- 60 yd off the straight way
    step(1)
    assert.equal(1, #searches) -- one check off
    step(1)
    assert.equal(2, #searches) -- two in a row
    assert.same({ 560, 700 }, { Way.current().x[1], Way.current().y[1] })
    -- off the new way: two checks again
    walk(640, 700)
    step(1)
    assert.equal(2, #searches)
    step(1)
    assert.equal(3, #searches)
    noErrors()
  end)

  it("a moment off the way, or 25 yd beside it, does not look again", function()
    load({ target = spot(500, 100) })
    along(700)
    walk(560, 700)
    step(1)
    walk(500, 680)
    step(1)
    walk(560, 650)
    step(1)
    walk(500, 640)
    step(1)
    walk(525, 620)
    step(3)
    assert.equal(1, #searches)
    noErrors()
  end)

  it("in an instance or on another continent there is no way; leaving it looks again", function()
    load({ target = spot(500, 100) })
    assert.is_table(Way.current())
    world.x = nil -- an instance: no position
    step(1)
    assert.is_nil(Way.current())
    assert.equal(2, told)
    walk(500, 900)
    step(1)
    assert.is_table(Way.current())
    assert.equal(2, #searches)
    world.instance = 0 -- the other continent
    walk(500, 900)
    step(1)
    assert.is_nil(Way.current())
    world.instance = 1
    step(1)
    assert.equal(3, #searches)
    assert.is_table(Way.current())
    -- a target on another continent than the player: no search
    target = { mapID = 1432, x = 50, y = 50 }
    step(1)
    assert.is_nil(Way.current())
    assert.equal(3, #searches)
    noErrors()
  end)

  it("no search starts in combat: the way stays and keeps its progress; the search runs after the fight", function()
    load({ target = spot(500, 100) })
    step(2)
    fake.combat(true)
    walk(500, 700)
    step(0.25)
    assert.near(700, Way.current().y[Way.current().first], 1)
    target = spot(900, 500) -- a new target in combat: the old way leads elsewhere
    step(1)
    assert.is_nil(Way.current())
    walk(200, 600)
    step(3)
    assert.equal(1, #searches)
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    assert.equal(2, #searches)
    assert.same({ 900, 500 }, { Way.current().tx, Way.current().ty })
    noErrors()
  end)

  it("a search due in combat (a jump) waits for the end of the fight; the old way stays meanwhile", function()
    load({ target = spot(500, 100) })
    step(2)
    fake.combat(true)
    walk(560, 700)
    step(3)
    assert.equal(1, #searches)
    assert.is_table(Way.current())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    assert.equal(2, #searches)
    noErrors()
  end)

  it("with no way found, going 100 yd from where it was looked for looks again (a target coming into reach)", function()
    load({ target = spot(500, 100) })
    W.MAX_WAY_YD = 600 -- the target is 800 yd away: too far
    target = spot(500, 99)
    step(1)
    assert.is_nil(Way.current())
    assert.equal(2, #searches)
    walk(500, 850)
    step(3)
    assert.equal(2, #searches)
    walk(500, 650) -- 250 yd from where it was looked for, 550 from the target
    step(1)
    assert.equal(3, #searches)
    assert.is_table(Way.current())
    W.MAX_WAY_YD = 5000
    noErrors()
  end)

  it("a search that finds no way clears the way drawn", function()
    -- no nodes in the south-east corner (x 0-200, y 0-200)
    load({ target = spot(500, 100), graph = grid({ hole = { 0, 200, 0, 200 } }) })
    assert.is_table(Way.current())
    walk(450, 850)
    step(1)
    walk(100, 100) -- a jump to where no node is in reach
    step(1)
    assert.equal(2, #searches)
    assert.is_nil(Way.current())
    assert.equal(2, told)
    assert.truthy(Way.debugLine():find("nosnap", 1, true))
    noErrors()
  end)

  it("a target changed during a search drops that search's result", function()
    local ms = 0
    load({ load = { globals = {
      debugprofilestop = function() ms = ms + 3; return ms end,
      UnitPosition = function() return 0, 0, 0, 1 end,
    } } })
    target = spot(1000, 1000)
    Way.refresh()
    -- one slice of the scheduler, then a new target
    local S = ns.Advisor.scheduler
    S:_jobSlice()
    target = spot(0, 600)
    Way.refresh()
    fake.flush()
    local w = Way.current()
    assert.same({ 0, 600 }, { w.tx, w.ty })
    assert.same({ 0, 600 }, { w.x[w.n], w.y[w.n] })
    noErrors()
  end)

  -----------------------------------------------------------------------------
  -- When nothing runs.
  -----------------------------------------------------------------------------
  it("nothing runs with both settings off; one of them on is enough", function()
    load({ target = spot(500, 100), load = { db = { settings = { wayMap = false, wayMinimap = false } } } })
    assert.is_nil(Way.current())
    assert.equal(0, #searches)
    assert.is_nil(Way.frame:GetScript("OnUpdate"))
    ns.Settings.set("wayMinimap", true)
    fake.flush()
    assert.is_table(Way.current())
    assert.is_function(Way.frame:GetScript("OnUpdate"))
    ns.Settings.set("wayMinimap", false)
    assert.is_nil(Way.current())
    assert.is_nil(Way.frame:GetScript("OnUpdate"))
    ns.Settings.set("wayMap", true)
    fake.flush()
    assert.is_table(Way.current())
    assert.equal(2, #searches)
    noErrors()
  end)

  it("defaults: both settings on, account-wide, not engine settings", function()
    load()
    assert.is_true(ns.Settings.get("wayMap"))
    assert.is_true(ns.Settings.get("wayMinimap"))
    assert.is_nil(ns.Settings.PER_CHARACTER.wayMap)
    assert.is_nil(ns.Settings.ENGINE.wayMap)
    assert.is_nil(ns.Settings.ENGINE.wayMinimap)
    assert.is_string(ns.Settings.tip("wayMap"))
    assert.is_string(ns.Settings.tip("wayMinimap"))
  end)

  it("no target, no way and no OnUpdate", function()
    load()
    assert.is_nil(Way.current())
    assert.is_nil(Way.frame:GetScript("OnUpdate"))
    assert.equal(0, #searches)
    target = spot(500, 100)
    Way.refresh()
    fake.flush()
    assert.is_table(Way.current())
    target = nil -- the guide paused or off
    Way.refresh()
    assert.is_nil(Way.current())
    assert.is_nil(Way.frame:GetScript("OnUpdate"))
    noErrors()
  end)

  it("the target is the registered provider's alone: Core/Way.lua reads no UI module", function()
    load()
    ns.MapPins.guideTarget = function() return spot(500, 100) end -- the UI's own target: not asked
    Way.refresh()
    fake.flush()
    assert.is_nil(Way.current())
    assert.equal(0, #searches)
    target = spot(500, 100)
    Way.refresh()
    fake.flush()
    assert.is_table(Way.current())
    noErrors()
  end)

  it("with no provider, or one that fails, there is no target and no error", function()
    load()
    Way.useTarget(nil)
    Way.refresh()
    assert.is_nil(Way.current())
    Way.useTarget(function() error("no target for you") end)
    Way.refresh()
    fake.flush()
    assert.is_nil(Way.current())
    assert.is_nil(Way.frame:GetScript("OnUpdate"))
    noErrors()
  end)

  it("no walk data: no way, no error", function()
    load({ walk = false, target = spot(500, 100) })
    step(3)
    assert.is_nil(Way.current())
    assert.truthy(Way.debugLine():find("nodata", 1, true))
    noErrors()
  end)

  it("a continent the data does not cover is not searched", function()
    load({ target = { mapID = 1432, x = 50, y = 50 } })
    world.instance = 0
    walk(4500, 4400)
    step(3)
    assert.equal(0, #searches)
    assert.is_nil(Way.current())
    noErrors()
  end)

  it("/advisor debug has a way line", function()
    load({ target = spot(500, 100) })
    local out = fake.out
    local n = #out
    env.SlashCmdList.LEVELINGADVISOR("debug")
    local line
    for i = n + 1, #out do
      if out[i]:find("way: ", 1, true) then line = out[i] end
    end
    assert.truthy(line)
    assert.truthy(line:find("found", 1, true), line)
    assert.truthy(line:find("nodes", 1, true), line)
    assert.truthy(line:find(" ms", 1, true), line)
    noErrors()
  end)

  it("a slow search, far off the way, is not restarted while it runs", function()
    load({ target = spot(500, 100) })
    step(1)
    local v0 = Way.current().version
    -- the scheduler runs one slice per 0.25 s frame, and a search needs 12 slices (3 s)
    local q = {}
    ns.Advisor.scheduler.addJob = function(_, fn) q[#q + 1] = fn end
    local started = 0
    local real = ns.WalkRoute.job
    ns.WalkRoute.job = function(...)
      started = started + 1
      local j = real(...)
      local runs, run = 0, j.run
      j.run = function()
        runs = runs + 1
        if runs < 12 then return false end
        return run()
      end
      return j
    end
    walk(700, 900) -- 200 yd off the way, standing still
    for _ = 1, 80 do -- 20 s
      local f = Way.frame
      local fn = f:GetScript("OnUpdate")
      if fn and f:IsShown() then fn(f, 0.25) end
      if q[1] then
        local ok, done = pcall(q[1])
        if not ok or done then table.remove(q, 1) end
      end
    end
    assert.equal(1, started)
    assert.is_true(Way.current().version ~= v0)
    noErrors()
  end)
end)

-----------------------------------------------------------------------------
-- The target: the guide's, shared with the compass.
-----------------------------------------------------------------------------
describe("MapPins.guideTarget", function()
  it("is the guide's waypoint, the compass's target; nil while the guide is paused or off", function()
    local ns, env, fake = ui.load({ state = ui.g18(), chardb = {},
      globals = { UnitPosition = function() return 0, 0, 0, 1 end, GetPlayerFacing = function() return 0 end } })
    fake.flush()
    local MP, Guide, Compass = ns.MapPins, ns.UI.Guide, ns.UI.Compass
    local p = MP.guideTarget()
    assert.is_table(p)
    assert.equal(MP.taskPlace(), p)
    assert.truthy(Compass.debugLine():find(string.format("target %d %.1f,%.1f", p.mapID, p.x, p.y), 1, true))
    -- the way on the map follows the same target, and the guide's changes tell it
    local at = string.format("target %d %.1f,%.1f", p.mapID, p.x, p.y)
    assert.truthy(ns.Way.debugLine():find(at, 1, true))
    Guide.pause()
    assert.is_nil(MP.guideTarget())
    assert.truthy(Compass.debugLine():find("target none", 1, true))
    assert.truthy(ns.Way.debugLine():find("target none", 1, true))
    Guide.continue()
    assert.same(p, MP.guideTarget()) -- the guide set it again
    assert.truthy(ns.Way.debugLine():find(at, 1, true))
    ns.Settings.set("guide", false)
    assert.is_nil(MP.guideTarget())
    assert.same({}, env.errors)
  end)
end)

-----------------------------------------------------------------------------
-- The views wired to the real Way.
-----------------------------------------------------------------------------
describe("the real Way drives the views", function()
  it("the minimap and the world map draw the way Core/Way.lua found", function()
    local world = { x = 500, y = 900 }
    local ns, env, fake = ui.load({
      noData = true, minimap = true, worldMap = true,
      globals = {
        UnitPosition = function() return world.x, world.y, 0, 1 end,
        GetPlayerFacing = function() return 0 end,
        C_Minimap = { GetViewRadius = function() return 200 end },
        CreateVector2D = function(x, y) return { x = x, y = y } end,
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
        WorldMapFrame = function(map)
          local canvas = map._new("Frame", nil, map)
          canvas:SetSize(1000, 1000)
          map.GetCanvas = function() return canvas end
          map.GetCanvasScale = function() return 1 end
          map.GetCanvasZoomPercent = function() return 0 end
          map.GetPinFrameLevelsManager = function()
            return { GetValidFrameLevel = function() return 100 end }
          end
          return map
        end,
      },
    })
    fake.flush()
    ns.Data = ns.Data or {}
    ns.Data.walk = { [1] = {} }
    local g = fakeGraph(grid())
    ns.WalkGraph.new = function() return g end
    local target = spot(500, 100)
    ns.Way.useTarget(function() return target end)
    ns.Way.refresh()
    fake.flush()
    assert.is_table(ns.Way.current())
    -- the minimap: our child frame of Minimap shows dots
    local mm = ns.UI.WayMinimap.frame
    assert.is_true(mm:IsShown())
    mm:GetScript("OnUpdate")(mm, 1 / 30)
    local lit = 0
    for _, t in ipairs({ mm:GetRegions() }) do
      if fake.visible(t) then lit = lit + 1 end
    end
    assert.is_true(lit >= 3, lit .. " minimap dots")
    -- the world map: our frame under the canvas shows dots on Darkshore
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    local canvas = wm:GetCanvas()
    local ours
    for _, c in ipairs({ canvas:GetChildren() }) do
      if c:GetScript("OnUpdate") then ours = c end
    end
    assert.truthy(ours)
    ours:GetScript("OnUpdate")(ours, 0.02)
    local dots = 0
    for _, t in ipairs({ ours:GetRegions() }) do
      if t:IsShown() then dots = dots + 1 end
    end
    assert.is_true(dots >= 10, dots .. " map dots")
    -- the way ends: both views hide their dots
    world.x, world.y = 500, 105
    ns.Way.frame:GetScript("OnUpdate")(ns.Way.frame, 0.25)
    assert.is_nil(ns.Way.current())
    assert.is_false(mm:IsShown())
    assert.is_false(ours:IsShown())
    assert.same({}, env.errors)
  end)
end)

-----------------------------------------------------------------------------
-- A /reload-only update: the new files are not loaded.
-----------------------------------------------------------------------------
describe("an update applied with a /reload only", function()
  it("runs without the new files: the compass, the map and /advisor debug, no error", function()
    ui.withoutFiles(CODE, function()
      local ns, env, fake = ui.load({ state = ui.g18(), chardb = {}, worldMap = true, minimap = true,
        globals = { UnitPosition = function() return 0, 0, 0, 1 end, GetPlayerFacing = function() return 0 end } })
      fake.flush()
      assert.is_nil(ns.Way)
      assert.is_table(ns.MapPins.guideTarget())
      env.WorldMapFrame:SetMapID(1439)
      env.WorldMapFrame:Show()
      env.SlashCmdList.LEVELINGADVISOR("debug")
      ns.Settings.set("wayMap", false)
      assert.same({}, env.errors)
    end)
  end)
end)

-----------------------------------------------------------------------------
-- The shipped walk data.
-----------------------------------------------------------------------------
-- The data ships in every release, so a missing file fails here (spec/engine/walk_data_spec.lua
-- holds the data itself to its invariants).
local REAL = "LevelingAdvisor/Data/Walk1.lua"

describe("Core/Way on the shipped walk data (Kalimdor)", function()
  local walk1
  local function data()
    if not walk1 then
      local d = {}
      chunk(REAL)("LevelingAdvisor", d)
      walk1 = d.Data.walk
    end
    return walk1
  end

  -- The way Core/Way finds for a player at (px, py) on Kalimdor to world (tx, ty), of a faction.
  local function wayOf(px, py, tx, ty, faction)
    local ns, env, fake = ui.load({
      noData = true,
      globals = {
        UnitPosition = function() return px, py, 0, 1 end,
        UnitLevel = function() return 15 end,
        UnitFactionGroup = function() return faction end,
      },
    })
    fake.flush()
    ns.Data = ns.Data or {}
    ns.Data.walk = data()
    local t = { mapID = 1, x = 0, y = 0 }
    env.C_Map.GetWorldPosFromMapPos = function() return 1, ui.vector(tx, ty) end
    ns.Way.useTarget(function() return t end)
    ns.Way.refresh()
    fake.flush()
    assert.same({}, env.errors)
    return ns.Way.current(), ns
  end

  -- The faction tag of the node nearest each point of the way (0 neutral, 1 Alliance, 2 Horde).
  local function tags(ns, w)
    local g = ns.WalkGraph.new(data())
    local out, list = {}, {}
    for i = 2, w.n - 1 do
      local n = g:nodesNear(1, w.x[i], w.y[i], 2, out)
      if n > 0 then
        local _, _, _, faction = g:node(out[1])
        list[#list + 1] = faction
      end
    end
    return list
  end

  local function length(w)
    local L = 0
    for i = 2, w.n do L = L + math.sqrt((w.x[i] - w.x[i - 1]) ^ 2 + (w.y[i] - w.y[i - 1]) ^ 2) end
    return L
  end

  it("a short Darkshore way keeps to the road", function()
    -- on the road south of the Cliffspring River, 528 yd straight
    local w, ns = wayOf(6152, -740, 5640, -612, "Alliance")
    assert.is_table(w)
    local L = length(w)
    assert.is_true(L < 1.15 * 528, L)
    -- the cost per yard: 1.0 on a road, 1.6 off it; this way is mostly road
    local line = ns.Way.debugLine()
    local cost = tonumber(line:match("cost (%d+)"))
    assert.is_true(cost < 1.3 * L, line)
  end)

  it("an Alliance way goes round the Crossroads; a Horde one goes through", function()
    -- the Gold Road north of the Crossroads to the road south of it: 901 yd straight
    local horde, nsH = wayOf(0, -2650, -900, -2610, "Horde")
    local hordeTags = tags(nsH, horde)
    local through = 0
    for _, f in ipairs(hordeTags) do if f == 2 then through = through + 1 end end
    assert.is_true(through >= 3, "the Horde way passes " .. through .. " points of the town")
    local alliance, nsA = wayOf(0, -2650, -900, -2610, "Alliance")
    for _, f in ipairs(tags(nsA, alliance)) do assert.are_not.equal(2, f) end
    -- a detour, not a long way round
    assert.is_true(length(alliance) < 1.25 * length(horde))
  end)
end)
