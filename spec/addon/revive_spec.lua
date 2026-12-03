-- The revive run (1.1.1; the owner, 3 December 2026: "graveyard walk bi mogo bit oznacen drugacijom
-- bojom breadcrumba. dakle ak sam mrtav onda blago smeda boja da znam da je to revive run"). While
-- the player is a ghost the way on the maps and the compass lead back to the corpse, in light brown
-- dots; alive again, they lead to the guide's target in gold at once.
--
-- The whole addon loads (ui.load) with no data; the guide's target is a waypoint of the guide's
-- (MapPins.setWaypoint with its task, as UI/Guide.lua sets it) and UI/Guide.lua's own provider
-- (Way.useTarget(MapPins.wayTarget)) is the one asked. The walk graph is a synthetic grid
-- (spec/helpers/walk_graph_fake.lua).
--
-- The fake world (as way_spec): Darkshore (1439) on continent 1, its map's (0, 0) at world (1000,
-- 1000) and 1000 yd each way, so map point (x, y) (0-100) is world (1000 - 10 * y, 1000 - 10 * x).
-- The map tree: a cave (9999, a Dungeon map) in Darkshore, in Kalimdor (12, the continent), in
-- Azeroth (947). The client's events and calls, checked on the forever branch of Blizzard's UI
-- source: PLAYER_DEAD on death; PLAYER_ALIVE on the release (UnitIsGhost true then) and on a
-- resurrection before it; PLAYER_UNGHOST when a ghost is alive again (Blizzard_Game's
-- EventImplementation.lua shows and hides its ghost frame on these);
-- C_DeathInfo.GetCorpseMapPosition(uiMapID) -> a Vector2D (0-1) or nil.
local ui = require("spec.helpers.ui")
local fakeGraph = require("spec.helpers.walk_graph_fake")

local GOLD = { 1.0, 0.82, 0.0 }
local BROWN = { 0.78, 0.60, 0.40 }
local MAPS = { [1439] = { continent = 1, top = 1000, left = 1000, size = 1000 } }
local INFO = {
  [9999] = { mapID = 9999, mapType = 4, parentMapID = 1439 },
  [1439] = { mapID = 1439, mapType = 3, parentMapID = 12 },
  [12] = { mapID = 12, mapType = 2, parentMapID = 947 },
  [947] = { mapID = 947, mapType = 1, parentMapID = 0 },
}

-- A spot (0-100 on Darkshore) at world (wx, wy).
local function spot(wx, wy) return { mapID = 1439, x = (1000 - wy) / 10, y = (1000 - wx) / 10 } end
local GUIDE = spot(500, 100) -- the guide's waypoint: 800 yd from the player
local CORPSE = spot(250, 750) -- where the player died (map 25, 75): 292 yd from the player

-- Nodes 50 yd apart over world x and y 0..1000 on continent 1, joined to their 8 neighbours.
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

describe("the revive run", function()
  local ns, env, fake, world

  -- The player at world (500, 900) on Darkshore, alive, facing north, the guide's waypoint at
  -- GUIDE. world.corpse: { [uiMapID] = { x, y } (0-100) } where GetCorpseMapPosition finds the
  -- corpse; world.answer: what UnitIsGhost answers in place of world.ghost (a secret value).
  -- opts.deathInfo = false: a client without C_DeathInfo.
  local function load(opts)
    opts = opts or {}
    world = { x = 500, y = 900, map = 1439, ghost = false, corpse = { [1439] = { CORPSE.x, CORPSE.y } },
      nav = 999, tracking = true }
    local globals = {
      UnitPosition = function() return world.x, world.y, 0, 1 end,
      GetPlayerFacing = function() return 0 end,
      UnitIsGhost = function(unit)
        assert.equal("player", unit)
        if world.answer ~= nil then return world.answer end
        return world.ghost
      end,
      C_Minimap = { GetViewRadius = function() return 400 end },
      CreateVector2D = function(x, y) return { x = x, y = y } end,
      -- the game's navigation: our waypoint, 999 yd off (never the corpse's distance)
      C_Navigation = {
        GetDistance = function() return world.nav end,
        GetTargetState = function() return 2 end,
      },
    }
    if opts.deathInfo ~= false then
      globals.C_DeathInfo = {
        GetCorpseMapPosition = function(mapID)
          local c = world.corpse and world.corpse[mapID]
          if c then return ui.vector(c[1] / 100, c[2] / 100) end
          return nil
        end,
      }
    end
    ns, env, fake = ui.load({
      noData = true, minimap = true, worldMap = true, chardb = {},
      globals = globals,
      wrap = {
        C_Map = function(m)
          m.GetWorldPosFromMapPos = function(mapID, pos)
            local mp = MAPS[mapID]
            if not mp then return nil end
            return mp.continent, ui.vector(mp.top - pos.y * mp.size, mp.left - pos.x * mp.size)
          end
          m.GetBestMapForUnit = function() return world.map end
          m.GetMapInfo = function(mapID) return INFO[mapID] end
          return m
        end,
        C_SuperTrack = function(st)
          st.IsSuperTrackingUserWaypoint = function() return world.tracking end
          return st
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
    -- the guide's waypoint, set as the guide sets it (quiet, with its task)
    assert.is_true(ns.MapPins.setWaypoint({ mapID = GUIDE.mapID, x = GUIDE.x, y = GUIDE.y,
      quests = { { id = 4763, name = "The Blackwood Corrupted" } }, task = { actions = { { 4763, "pickup" } } } },
      { quiet = true }))
    fake.flush()
  end

  local function dispatch(event)
    ns.Events.dispatch(event)
    fake.flush()
  end
  local function release()
    world.ghost = true
    dispatch("PLAYER_ALIVE")
  end
  local function unghost()
    world.ghost = false
    dispatch("PLAYER_UNGHOST")
  end

  -- The way's target in world yards, or nil without a way.
  local function wayTo()
    local w = ns.Way.current()
    if not w then return nil end
    return { w.tx, w.ty }
  end

  -- The colours of the shown dots on the minimap and on the world map (Darkshore shown).
  local function colours(f)
    local out = {}
    for _, t in ipairs({ f:GetRegions() }) do
      if fake.visible(t) then out[#out + 1] = { t.vertex[1], t.vertex[2], t.vertex[3] } end
    end
    return out
  end
  local function minimapDots()
    local f = ns.UI.WayMinimap.frame
    local fn = f:GetScript("OnUpdate")
    if fn and f:IsShown() then fn(f, 1 / 30) end
    return colours(f)
  end
  local function mapDots()
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    local ours
    for _, c in ipairs({ wm:GetCanvas():GetChildren() }) do
      if c:GetScript("OnUpdate") then ours = c end
    end
    if not ours then return {} end
    if ours:IsShown() then ours:GetScript("OnUpdate")(ours, 0.02) end
    return colours(ours)
  end
  local function all(list, rgb)
    assert.is_true(#list > 0, "no dots")
    for _, c in ipairs(list) do assert.same(rgb, c) end
  end

  local function compass() return ns.UI.Compass.frame end
  local function words() return compass().words:GetText() end

  local function noErrors() assert.same({}, env.errors) end

  it("before: the way leads to the guide's waypoint in gold, the compass says the step", function()
    load()
    assert.same({ 500, 100 }, wayTo())
    all(minimapDots(), GOLD)
    all(mapDots(), GOLD)
    assert.is_true(compass():IsShown())
    assert.is_true(words() ~= "Run back to your corpse")
    noErrors()
  end)

  it("a ghost with the corpse on the player's map: the way, light brown dots and the compass lead to the corpse", function()
    load()
    local waypoints, before = #fake.waypoints, words()
    release()
    -- the way's target is the corpse, read on the player's map
    local p = ns.MapPins.wayTarget()
    assert.same({ 1439, 25, 75 }, { p.mapID, p.x, p.y })
    assert.same({ 250, 750 }, wayTo())
    assert.is_true(ns.Way.current().corpse)
    assert.truthy(ns.Way.debugLine():find("target 1439 25.0,75.0", 1, true))
    -- light brown dots on both maps
    all(minimapDots(), BROWN)
    all(mapDots(), BROWN)
    -- the compass points at the corpse (south-east of the player, who faces north) and says so;
    -- the distance is the world's, not the game's navigation (which may track our waypoint)
    local f = compass()
    assert.is_true(f:IsShown())
    assert.equal("Run back to your corpse", words())
    assert.equal("292 yd", f.distance:GetText())
    local rot
    for i = #f.arrow.calls, 1, -1 do
      if f.arrow.calls[i][1] == "SetRotation" then
        rot = f.arrow.calls[i][2]
        break
      end
    end
    assert.near(math.atan2(-150, -250), rot, 1e-9)
    -- the guide's waypoint stays as it was, and so do its steps
    assert.equal(waypoints, #fake.waypoints)
    assert.is_true(ns.MapPins.isWaypointAt(GUIDE))
    assert.is_table(ns.MapPins.guideTarget())
    unghost()
    assert.equal(before, words())
    noErrors()
  end)

  it("the corpse on a parent map: read on the player's map, then up to the continent", function()
    load()
    world.map = 9999 -- in a cave: the corpse is on its zone's map
    release()
    local p = ns.MapPins.wayTarget()
    assert.same({ 1439, 25, 75 }, { p.mapID, p.x, p.y })
    -- found on the continent alone
    unghost()
    world.corpse = { [12] = { 50, 25 } }
    release()
    p = ns.MapPins.wayTarget()
    assert.same({ 12, 50, 25 }, { p.mapID, p.x, p.y })
    -- never past the continent: Azeroth's map is not asked
    unghost()
    world.corpse = { [947] = { 50, 50 } }
    release()
    assert.is_nil(ns.MapPins.wayTarget())
    noErrors()
  end)

  it("dead but not released: nothing changes", function()
    load()
    local before = words()
    dispatch("PLAYER_DEAD")
    assert.same({ 500, 100 }, wayTo())
    all(minimapDots(), GOLD)
    all(mapDots(), GOLD)
    assert.equal(before, words())
    -- raised by another player before the release: alive, never a ghost
    dispatch("PLAYER_ALIVE")
    assert.same({ 500, 100 }, wayTo())
    assert.equal(before, words())
    noErrors()
  end)

  it("resurrected: back to the guide's target in gold at once, the compass with it", function()
    load()
    local before = words()
    release()
    assert.same({ 250, 750 }, wayTo())
    world.ghost = false
    ns.Events.dispatch("PLAYER_UNGHOST")
    assert.is_nil(wayTo()) -- the way to the corpse is gone at once
    assert.equal(before, words())
    fake.flush()
    assert.same({ 500, 100 }, wayTo())
    assert.is_false(ns.Way.current().corpse)
    all(minimapDots(), GOLD)
    all(mapDots(), GOLD)
    noErrors()
  end)

  it("the corpse unknown (an instance, another continent): no dots and no compass", function()
    load()
    world.corpse = nil
    release()
    assert.is_nil(ns.MapPins.wayTarget())
    assert.is_nil(wayTo())
    assert.same({}, minimapDots())
    assert.same({}, mapDots())
    assert.is_false(compass():IsShown())
    noErrors()
  end)

  it("the corpse found a moment after the release (the client asks where it lies): the way follows", function()
    load()
    world.corpse = nil
    world.ghost = true
    ns.Events.dispatch("PLAYER_ALIVE")
    assert.is_nil(wayTo())
    world.corpse = { [1439] = { CORPSE.x, CORPSE.y } }
    fake.flush() -- the look again
    assert.same({ 250, 750 }, wayTo())
    all(minimapDots(), BROWN)
    assert.equal("Run back to your corpse", words())
    noErrors()
  end)

  it("the guide paused: no revive run either", function()
    load()
    release()
    ns.UI.Guide.pause()
    fake.flush()
    assert.is_nil(ns.MapPins.wayTarget())
    assert.is_nil(wayTo())
    assert.is_false(compass():IsShown())
    noErrors()
  end)

  it("a client without C_DeathInfo: today's way to the guide's target, as a ghost too", function()
    load({ deathInfo = false })
    local before = words()
    release()
    assert.same({ 500, 100 }, wayTo())
    all(minimapDots(), GOLD)
    all(mapDots(), GOLD)
    assert.equal(before, words())
    noErrors()
  end)

  it("a ghost state the client keeps secret is never compared: today's way, no error", function()
    load()
    world.answer = fake.SECRET
    dispatch("PLAYER_ALIVE")
    assert.same({ 500, 100 }, wayTo())
    noErrors()
  end)

  it("/advisor debug says whether the player is a ghost, the corpse and what the game's navigation tracks", function()
    load()
    env.C_SuperTrack.GetHighestPrioritySuperTrackingType = function() return 2 end
    release()
    local out = fake.out
    local n = #out
    env.SlashCmdList.LEVELINGADVISOR("debug")
    local line
    for i = n + 1, #out do
      if out[i]:find("revive: ", 1, true) then line = out[i] end
    end
    assert.truthy(line)
    assert.truthy(line:find("revive: ghost, corpse 1439 25.0,75.0, tracking 2", 1, true), line)
    noErrors()
  end)
end)
