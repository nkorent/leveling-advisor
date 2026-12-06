-- UI/Compass.lua: the on-screen compass (0.7.0 Task 7b; design
-- docs/superpowers/specs/2026-11-29-compass-design.md). A small frame of our own at the top of the
-- screen with the game's waypoint art: the arrow turns towards the guide's waypoint relative to
-- where the player faces; under it the distance and the step's words.
--
-- Conventions (the client's, checked on the forever branch of Blizzard's UI source):
--   * world positions (UnitPosition, C_Map.GetWorldPosFromMapPos): x grows to the north, y to the
--     west (the wiki's Elwynn Forest corners below);
--   * GetPlayerFacing: radians, 0 = north, counter-clockwise (pi/2 west, pi south, 3pi/2 east);
--   * Texture:SetRotation(r) turns the art counter-clockwise by r (SuperTrackedFrame.lua turns its
--     up-pointing arrow by -angle, angle measured clockwise from up).
local ui = require("spec.helpers.ui")

local PI = math.pi
local EPS = 1e-9

describe("Compass math", function()
  local Compass
  setup(function()
    Compass = ui.load({ noData = true }).UI.Compass
  end)

  describe("bearing(px, py, tx, ty): from the player to the target in world coordinates", function()
    it("is 0 to the north, pi/2 to the west, -pi/2 to the east and pi to the south", function()
      assert.near(0, Compass.bearing(0, 0, 10, 0), EPS)
      assert.near(PI / 2, Compass.bearing(0, 0, 0, 10), EPS)
      assert.near(-PI / 2, Compass.bearing(0, 0, 0, -10), EPS)
      assert.near(PI, Compass.bearing(0, 0, -10, 0), EPS)
      -- from a player away from the origin
      assert.near(0, Compass.bearing(-7000, 1200, -6000, 1200), EPS)
      assert.near(-PI / 2, Compass.bearing(-7000, 1200, -7000, 900), EPS)
    end)

    it("diagonals: north-west pi/4, north-east -pi/4, south-west 3pi/4, south-east -3pi/4", function()
      assert.near(PI / 4, Compass.bearing(0, 0, 10, 10), EPS)
      assert.near(-PI / 4, Compass.bearing(0, 0, 10, -10), EPS)
      assert.near(3 * PI / 4, Compass.bearing(0, 0, -10, 10), EPS)
      assert.near(-3 * PI / 4, Compass.bearing(0, 0, -10, -10), EPS)
    end)

    it("up on the zone map is north and right is east (C_Map.GetWorldPosFromMapPos's corners)", function()
      -- Elwynn Forest (37), warcraft.wiki.gg API C_Map.GetWorldPosFromMapPos: map (0, 0) is world
      -- x = -7939.58, y = 1535.42; map (1, 1) is x = -10254.2, y = -1935.42.
      local function world(mx, my)
        return -7939.58 + my * (-10254.2 + 7939.58), 1535.42 + mx * (-1935.42 - 1535.42)
      end
      local px, py = world(0.5, 0.5)
      local ux, uy = world(0.5, 0.2) -- up the map
      local rx, ry = world(0.8, 0.5) -- right on the map
      local dx, dy = world(0.5, 0.9) -- down the map
      assert.near(0, Compass.bearing(px, py, ux, uy), EPS)
      assert.near(-PI / 2, Compass.bearing(px, py, rx, ry), EPS)
      assert.near(PI, Compass.bearing(px, py, dx, dy), EPS)
    end)

    it("is nil at the target itself or without numbers", function()
      assert.is_nil(Compass.bearing(5, 5, 5, 5))
      assert.is_nil(Compass.bearing(nil, 0, 1, 1))
      assert.is_nil(Compass.bearing(0, 0, "1", 1))
      assert.is_nil(Compass.bearing(0, 0, 0 / 0, 1))
    end)
  end)

  describe("relative(bearing, facing): where the target is from where the player faces", function()
    it("facing north the bearing is the turn; facing west north is to the right (-pi/2)", function()
      assert.near(PI / 2, Compass.relative(PI / 2, 0), EPS)
      assert.near(-PI / 2, Compass.relative(0, PI / 2), EPS)
    end)

    it("facing east (3pi/2) the target to the east is straight ahead, north is to the left", function()
      assert.near(0, Compass.relative(-PI / 2, 3 * PI / 2), EPS)
      assert.near(PI / 2, Compass.relative(0, 3 * PI / 2), EPS)
    end)

    it("facing south the target to the north is behind (pi, never -pi)", function()
      assert.near(PI, Compass.relative(0, PI), EPS)
      assert.near(PI, Compass.relative(-PI, 0), EPS)
    end)

    it("is always within (-pi, pi]", function()
      assert.near(0.5 - 6.0 + 2 * PI, Compass.relative(0.5, 6.0), EPS)
      assert.near(-3.1, Compass.relative(-3, 0.1), EPS)
      for b = -3, 3, 0.5 do
        for f = 0, 6, 0.5 do
          local r = Compass.relative(b, f)
          assert.is_true(r > -PI and r <= PI + EPS, b .. " " .. f)
        end
      end
    end)

    it("is nil without a facing (an instance) or a bearing", function()
      assert.is_nil(Compass.relative(1, nil))
      assert.is_nil(Compass.relative(nil, 1))
      assert.is_nil(Compass.relative(1, 0 / 0))
    end)
  end)

  it("distance: straight-line yards between two world positions, nil without numbers", function()
    assert.equal(50, Compass.distance(0, 0, 30, 40))
    assert.equal(50, Compass.distance(-10, 5, 20, 45))
    assert.equal(0, Compass.distance(3, 3, 3, 3))
    assert.is_nil(Compass.distance(0, 0, nil, 1))
  end)

  -- 1.3.0: the point the arrow aims at along the way on the map (Contract W's table)
  it("ahead(w, yd): the point yd along the way from its start w.first, its end when shorter", function()
    local w = { n = 5, first = 1, x = { 0, 0, 0, 30, 30 }, y = { 0, 10, 10, 10, 50 } }
    local function at(yd, x, y)
      local ax, ay = Compass.ahead(w, yd)
      assert.near(x, ax, EPS)
      assert.near(y, ay, EPS)
    end
    at(5, 0, 5)
    at(10, 0, 10)
    at(25, 15, 10) -- round the corner; the repeated point counts for nothing
    at(50, 30, 20)
    at(500, 30, 50) -- past its end: the end
    w.first = 4
    at(10, 30, 20)
    w.first = 5
    at(10, 30, 50)
    w.first = 6 -- the way ended
    assert.is_nil(Compass.ahead(w, 10))
  end)

  it("arrowOffset: the arrow sits on a circle round the icon, in the turn's direction", function()
    local function at(rel, x, y)
      local ax, ay = Compass.arrowOffset(rel, 30)
      assert.near(x, ax, EPS)
      assert.near(y, ay, EPS)
    end
    at(0, 0, 30) -- ahead: above the icon
    at(PI / 2, -30, 0) -- to the left
    at(-PI / 2, 30, 0) -- to the right
    at(PI, 0, -30) -- behind: below
  end)
end)

describe("the compass", function()
  local PREFIX = "|cffffd100Leveling Advisor:|r "
  -- SuperTrackedFrame's icon for a user waypoint (the player's map pin), and its arrow
  local ICON, ARROW = "Waypoint-MapPin-Tracked", "Navigation-Tracked-Arrow"
  local QUEST_ICON = "Navigation-Tracked-Icon" -- its quest icon: the icon's fallback
  local WORDS_W = 220 -- the words' widest
  -- the default spot: centred at the top of the screen, under the minimap row
  local function default(env) return { "TOP", env.UIParent, "TOP", 0, -40 } end

  -- A flat fake world: each map's continent, the world x (north) and y (west) of its top left
  -- corner, and its size in yards. Darkshore (1439) and Loch Modan (1432) are on two continents.
  local MAPS = {
    [1439] = { continent = 1, top = 1000, left = 1000, h = 1000, w = 1000 },
    [1432] = { continent = 0, top = 5000, left = 5000, h = 1000, w = 1000 },
  }
  local world -- the player and the client's answers; reset by load

  local function toWorld(mapID, x, y) -- x, y 0-1
    local m = MAPS[mapID]
    return m.continent, m.top - y * m.h, m.left - x * m.w
  end

  -- The player stands on mapID at x, y (0-100).
  local function stand(mapID, x, y)
    local c, wx, wy = toWorld(mapID, x / 100, y / 100)
    world.x, world.y, world.instance = wx, wy, c
  end

  local function clientApi()
    return {
      UnitPosition = function(unit)
        assert.equal("player", unit)
        world.reads = world.reads + 1
        if world.x == nil then return nil end
        return world.x, world.y, 0, world.instance
      end,
      GetPlayerFacing = function() return world.facing end,
      C_Navigation = {
        GetDistance = function() return world.nav end,
        GetTargetState = function() return world.navState end,
      },
    }
  end

  local function wrap()
    return {
      C_Map = function(m)
        m.GetWorldPosFromMapPos = function(mapID, pos)
          if not MAPS[mapID] then return nil end
          local c, wx, wy = toWorld(mapID, pos.x, pos.y)
          return c, { x = wx, y = wy }
        end
        return m
      end,
      C_SuperTrack = function(st)
        st.IsSuperTrackingUserWaypoint = function() return world.tracking end
        return st
      end,
    }
  end

  -- The fixture's Darkshore plan for S18 with Beached Sea Creature (4730) turned in and Aquatic
  -- Form (5061) done: the guide's first step picks up The Blackwood Corrupted (4763) from Sentinel
  -- Shaya at 37.4, 40.1; once it is taken, step 2 picks up Either Way (7003) at 40, 40 (ui.g18).
  local G18 = ui.g18()

  -- The guide is on (its default) and sets its waypoint at login; the player stands 100 yd south
  -- of it, facing north. opts.wrap adds to the client fakes above; opts.wraps = false drops them.
  local function load(opts)
    opts = opts or {}
    world = { reads = 0, facing = 0, tracking = false, instance = 1 }
    stand(1439, 37.4, 50.1)
    local globals = clientApi()
    for k, v in pairs(opts.globals or {}) do globals[k] = v end
    opts.globals = globals
    local wraps = wrap()
    for k, fn in pairs(opts.wrap or {}) do
      local base = wraps[k]
      wraps[k] = base and function(v) return fn(base(v)) end or fn
    end
    if opts.wraps == false then wraps = {} end
    opts.wrap = wraps
    if opts.state == nil then opts.state = G18 end
    opts.chardb = opts.chardb or {}
    if opts.atlases == nil then opts.atlases = { ICON, ARROW } end
    local ns, env, fake, out = ui.load(opts)
    fake.flush()
    return ns, env, fake, out, ns.UI.Compass
  end

  local function tick(f, s)
    local fn = f:GetScript("OnUpdate")
    if fn then fn(f, s or 0.05) end
  end

  -- The arguments of w's last call to a stubbed method, or nil.
  local function lastCall(w, name)
    for i = #w.calls, 1, -1 do
      if w.calls[i][1] == name then return { unpack(w.calls[i], 2) } end
    end
  end
  local function rotation(tex)
    local c = lastCall(tex, "SetRotation")
    return c and c[1]
  end

  -- Shown and ticking: what the player sees.
  local function shown(f)
    return f:IsShown() and f:GetScript("OnUpdate") ~= nil
  end

  -----------------------------------------------------------------------------
  -- The look.
  -----------------------------------------------------------------------------
  it("shows at once when the guide places its waypoint: the game's waypoint art, the distance, the words", function()
    local ns, env, fake, _, Compass = load()
    local f = Compass.frame
    assert.equal("LevelingAdvisorCompass", f:GetName())
    assert.equal(env.UIParent, f:GetParent())
    assert.is_false((f:IsProtected()))
    assert.is_true(shown(f))
    assert.equal(ICON, f.icon:GetAtlas())
    assert.equal(ARROW, f.arrow:GetAtlas())
    assert.is_true(fake.visible(f.icon))
    assert.is_true(fake.visible(f.arrow))
    assert.equal("100 yd", f.distance:GetText())
    assert.is_true(fake.visible(f.distance))
    -- the step's words: the section's first line for the waypoint's task (Model.boxWords)
    assert.equal("Pick up The Blackwood Corrupted from Sentinel Shaya", f.words:GetText())
    assert.is_true(fake.visible(f.words))
    assert.is_true(select(5, f.words:GetPoint(1)) < select(5, f.distance:GetPoint(1)))
    assert.same({ 0.62, 0.62, 0.62 }, { f.words:GetTextColor() })
    -- no background box, no border: only the icon and the arrow
    local textures = 0
    for _, r in ipairs({ f:GetRegions() }) do
      if r.kind == "Texture" then
        textures = textures + 1
        assert.is_nil(r.color)
      end
    end
    assert.equal(2, textures)
    -- the frame is the circle the arrow turns on, the icon in its centre; the lines hang under it
    local w, h = f:GetSize()
    assert.equal(w, h)
    assert.is_true(w > 2 * 28)
    assert.same({ "CENTER", f, "CENTER", 0, 0 }, { f.icon:GetPoint(1) })
    assert.same({ "TOP", f, "BOTTOM", 0, 0 }, { f.distance:GetPoint(1) })
    -- centred at the top of the screen
    assert.same(default(env), { f:GetPoint(1) })
    assert.is_true(f.clamped)
    assert.is_true(f.movable)
    assert.same({}, env.errors)
    assert.is_truthy(ns.UI.Guide.enabled())
  end)

  it("the arrow turns towards the target from where the player faces", function()
    local _, env, _, _, Compass = load()
    local f = Compass.frame
    local radius = select(4, f.arrow:GetPoint(1)) == 0 and select(5, f.arrow:GetPoint(1))
    assert.is_true(radius > 0)
    local function points(rel, x, y)
      assert.near(rel, rotation(f.arrow), EPS)
      local p, rel_, rp, ax, ay = f.arrow:GetPoint(1)
      assert.same({ "CENTER", f.icon, "CENTER" }, { p, rel_, rp })
      assert.near(x * radius, ax, EPS)
      assert.near(y * radius, ay, EPS)
    end
    points(0, 0, 1) -- facing north, the target to the north: ahead
    world.facing = PI / 2 -- facing west: the target is to the right
    tick(f)
    points(-PI / 2, 1, 0)
    world.facing = 3 * PI / 2 -- facing east: to the left
    tick(f)
    points(PI / 2, -1, 0)
    world.facing = PI -- facing south: behind
    tick(f)
    points(PI, 0, -1)
    -- the player walks east of the target, facing north: the target is to the north-west
    world.facing = 0
    stand(1439, 47.4, 50.1)
    tick(f)
    points(PI / 4, -math.sin(PI / 4), math.cos(PI / 4))
    assert.equal("141 yd", f.distance:GetText())
    assert.same({}, env.errors)
  end)

  it("updates at most 20 times a second", function()
    local _, _, _, _, Compass = load()
    local f = Compass.frame
    local reads = world.reads
    tick(f, 0.02)
    tick(f, 0.02)
    assert.equal(reads, world.reads)
    tick(f, 0.02)
    assert.equal(reads + 1, world.reads)
    tick(f, 0.02)
    assert.equal(reads + 1, world.reads)
  end)

  it("hides on arrival (MapPins.ARRIVAL_YARDS) and shows again at the next target", function()
    local ns, env, fake, _, Compass = load()
    local f = Compass.frame
    assert.equal(40, ns.MapPins.ARRIVAL_YARDS)
    stand(1439, 37.4, 44.2) -- 41 yd
    tick(f)
    assert.is_true(shown(f))
    assert.equal("41 yd", f.distance:GetText())
    stand(1439, 37.4, 44.0) -- 39 yd: reached
    tick(f)
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    -- a waypoint event for the same target does not bring it back, even once the player walks
    -- back out past 40 yd: it stays hidden until the next target
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_false(f:IsShown())
    stand(1439, 37.4, 50.1) -- 100 yd
    for _, e in ipairs({ "USER_WAYPOINT_UPDATED", "SUPER_TRACKING_CHANGED", "PLAYER_ENTERING_WORLD" }) do
      ns.Events.dispatch(e)
    end
    ns.Advisor.compute()
    ns.UI.Compass.refresh()
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    -- 4763 picked up: the guide moves on to Either Way at 40, 40
    fake.setState(ui.g18({ [4763] = { complete = false } }))
    fake.flush()
    assert.is_true(shown(f))
    -- the data names no giver: the quest's name, as the section heads the step
    assert.equal("Either Way", f.words:GetText())
    assert.same({}, env.errors)
  end)

  -- 1.5.0 (the owner: "kad dodem do nekog podrucja, pise 'kill XXXX around this area'")
  it("at an objective's area it stays, says what to do there with its count, and hides once left", function()
    local ns, env, _, _, Compass = load({ patch = function(data)
      data.quests[966][26] = { { 1, 3371, "Marine Tidehunter", 10 } }
    end })
    local f = Compass.frame
    -- the guide's target is an objective of 966 (the waypoint stays where it is)
    local spot = { mapID = 1439, x = 37.4, y = 40.1 }
    ns.MapPins.wayTarget = function() return spot end
    ns.MapPins.task = function() return { actions = { { 966, "objective", 1 } } } end
    Compass.refresh()
    assert.equal("Kill Marine Tidehunter", f.words:GetText())
    stand(1439, 37.4, 44.0) -- 39 yd: arrived
    tick(f)
    assert.is_true(shown(f))
    assert.equal("Kill Marine Tidehunter around this area  0/10", f.words:GetText())
    assert.is_false(f.arrow:IsShown())
    -- still within COMPASS_AREA_YD: the same
    stand(1439, 37.4, 50.1) -- 100 yd
    tick(f)
    assert.is_true(shown(f))
    assert.equal("Kill Marine Tidehunter around this area  0/10", f.words:GetText())
    -- left the area: hidden until the next target
    stand(1439, 37.4, 60.0)
    tick(f)
    assert.is_false(f:IsShown())
    Compass.refresh()
    assert.is_false(f:IsShown())
    assert.same({}, env.errors)
  end)

  it("hides when the game clears the waypoint (or another one replaces it)", function()
    local ns, env, fake, _, Compass = load()
    local f = Compass.frame
    fake.setUserWaypoint(nil)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    assert.same({}, env.errors)
  end)

  it("hides while the guide is paused or off; Resume and turning it on show it at once", function()
    local ns, env, _, _, Compass = load()
    local f, Guide = Compass.frame, ns.UI.Guide
    Guide.pause()
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    assert.equal("", f.words:GetText()) -- no stale words while hidden
    Guide.continue()
    assert.is_true(shown(f))
    ns.Settings.set("guide", false)
    assert.is_false(f:IsShown())
    ns.Settings.set("guide", true)
    assert.is_true(shown(f))
    assert.equal("Pick up The Blackwood Corrupted from Sentinel Shaya", f.words:GetText())
    assert.same({}, env.errors)
  end)

  it("hides without a target", function()
    local _, env, fake, _, Compass = load({ state = "H20" }) -- no recommended zone, no route
    assert.is_false(Compass.frame:IsShown())
    assert.equal(0, #fake.waypoints)
    assert.same({}, env.errors)
  end)

  it("the setting \"Show the compass\" turns it off and on", function()
    local ns, env, _, _, Compass = load()
    local f = Compass.frame
    assert.is_true(ns.Settings.get("compass"))
    ns.Settings.set("compass", false)
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    ns.Settings.set("compass", true)
    assert.is_true(shown(f))
    -- off at login
    local _, env2, _, _, Compass2 = load({ db = { settings = { compass = false } } })
    assert.is_false(Compass2.frame:IsShown())
    assert.same({}, env.errors)
    assert.same({}, env2.errors)
  end)

  it("does no OnUpdate work while hidden", function()
    local ns, _, _, _, Compass = load()
    local f = Compass.frame
    ns.UI.Guide.pause()
    local reads = world.reads
    assert.is_nil(f:GetScript("OnUpdate"))
    for _, e in ipairs({ "USER_WAYPOINT_UPDATED", "SUPER_TRACKING_CHANGED", "PLAYER_ENTERING_WORLD" }) do
      ns.Events.dispatch(e)
    end
    ns.Advisor.compute()
    assert.equal(reads, world.reads)
    assert.is_false(f:IsShown())
  end)

  -----------------------------------------------------------------------------
  -- Distance and direction sources, and their fallbacks.
  -----------------------------------------------------------------------------
  it("the distance is the game's (C_Navigation) while our waypoint is super-tracked", function()
    local ns, env, _, _, Compass = load()
    local f = Compass.frame
    world.nav, world.navState = 230, 2 -- InRange
    tick(f)
    assert.equal("100 yd", f.distance:GetText()) -- not super-tracked: from the world positions
    world.tracking = true
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    tick(f)
    assert.equal("230 yd", f.distance:GetText())
    world.navState = 1 -- Occluded still counts
    tick(f)
    assert.equal("230 yd", f.distance:GetText())
    world.navState = 0 -- Invalid: the world positions again
    tick(f)
    assert.equal("100 yd", f.distance:GetText())
    -- the game's distance says arrived: within MapPins.ARRIVAL_YARDS, the edge included
    world.navState, world.nav = 2, 41
    tick(f)
    assert.is_true(shown(f))
    world.nav = 40
    tick(f)
    assert.is_false(f:IsShown())
    assert.same({}, env.errors)
  end)

  it("without a readable facing (nil or secret) the arrow hides; the icon and the distance stay", function()
    local _, env, fake, _, Compass = load()
    local f = Compass.frame
    world.facing = nil
    tick(f)
    assert.is_false(f.arrow:IsShown())
    assert.is_true(fake.visible(f.icon))
    assert.equal("100 yd", f.distance:GetText())
    assert.is_true(fake.visible(f.distance))
    world.facing = fake.SECRET
    tick(f)
    assert.is_false(f.arrow:IsShown())
    world.facing = 0
    tick(f)
    assert.is_true(f.arrow:IsShown())
    assert.same({}, env.errors)
  end)

  it("on another continent the arrow and the distance hide and the words stay", function()
    local ns, env, fake, _, Compass = load()
    local f = Compass.frame
    -- the game's distance is on offer (super-tracked, in range) ...
    world.tracking, world.nav, world.navState = true, 230, 2
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    tick(f)
    assert.equal("230 yd", f.distance:GetText())
    -- ... and still not shown on another continent
    stand(1432, 50, 50)
    tick(f)
    assert.is_true(shown(f))
    assert.is_false(f.arrow:IsShown())
    assert.is_false(f.distance:IsShown())
    assert.is_true(fake.visible(f.icon))
    assert.is_true(fake.visible(f.words))
    assert.equal("Pick up The Blackwood Corrupted from Sentinel Shaya", f.words:GetText())
    -- the words move up under the icon
    assert.equal(select(5, f.words:GetPoint(1)), select(5, f.distance:GetPoint(1)))
    -- back on the target's continent
    stand(1439, 37.4, 50.1)
    tick(f)
    assert.is_true(f.arrow:IsShown())
    assert.is_true(f.distance:IsShown())
    assert.equal("230 yd", f.distance:GetText())
    assert.same({}, env.errors)
  end)

  it("without a readable position (an instance) the arrow hides; the distance is the game's or none", function()
    local ns, env, fake, _, Compass = load()
    local f = Compass.frame
    world.x = nil
    tick(f)
    assert.is_false(f.arrow:IsShown())
    assert.is_false(f.distance:IsShown())
    assert.is_true(fake.visible(f.words))
    world.tracking, world.nav, world.navState = true, 230, 2
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    tick(f)
    assert.is_true(f.distance:IsShown())
    assert.equal("230 yd", f.distance:GetText())
    assert.is_false(f.arrow:IsShown())
    -- a secret position counts as none
    world.x, world.y = fake.SECRET, fake.SECRET
    world.tracking = false
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    tick(f)
    assert.is_false(f.distance:IsShown())
    assert.same({}, env.errors)
  end)

  it("a Turn-in journey's ride shows its words", function()
    local ns, env, _, _, Compass = load({ state = ui.g18({ [1081] = { complete = true } }) })
    local f = Compass.frame
    assert.is_true((ns.UI.Journey.start()))
    stand(1439, 32, 50)
    tick(f)
    assert.is_true(shown(f))
    assert.equal("Take the boat to Loch Modan", f.words:GetText())
    assert.equal("60 yd", f.distance:GetText())
    assert.same({}, env.errors)
  end)

  it("every client API is optional", function()
    local missing = { "UnitPosition", "GetPlayerFacing", "C_Navigation", "C_Texture", "MenuUtil" }
    -- wraps = false: no GetWorldPosFromMapPos, no IsSuperTrackingUserWaypoint either
    local ns, env, fake, _, Compass = load({ without = missing, wraps = false })
    local f = Compass.frame
    assert.is_true(shown(f))
    assert.is_false(f.arrow:IsShown())
    assert.is_false(f.distance:IsShown())
    assert.equal("Pick up The Blackwood Corrupted from Sentinel Shaya", f.words:GetText())
    tick(f)
    f:GetScript("OnMouseUp")(f, "RightButton")
    assert.is_nil(fake.menu)
    ns.UI.Guide.pause()
    assert.is_false(f:IsShown())
    assert.same({}, env.errors)
  end)

  -----------------------------------------------------------------------------
  -- 1.3.0 (Contract C): along the way on the map.
  -----------------------------------------------------------------------------
  describe("along the way on the map", function()
    -- The target (Sentinel Shaya, 37.4, 40.1) is at world (599, 626) and the player 100 yd south
    -- of it at (499, 626), facing north. The way goes round: 100 yd east, 100 north, 100 west.
    local function wayRound()
      return { version = 1, mapID = 1, n = 4, first = 1, x = { 499, 499, 599, 599 }, y = { 626, 526, 526, 626 },
        tx = 599, ty = 626, corpse = false, partial = false }
    end

    local function withWay(w)
      local ns, env, fake, out, Compass = load()
      ns.Way.current = function() return w end
      tick(Compass.frame)
      return ns, env, Compass.frame
    end

    it("the arrow points COMPASS_AHEAD_YD (40) along the way from its start; the yards stay the target's", function()
      local w = wayRound()
      local ns, env, f = withWay(w)
      assert.equal(40, ns.Tuning.WAY.COMPASS_AHEAD_YD)
      assert.near(-PI / 2, rotation(f.arrow), 1e-6) -- east, along the way: not north at the target
      assert.equal("100 yd", f.distance:GetText())
      world.facing = 3 * PI / 2 -- facing east: ahead
      tick(f)
      assert.near(0, rotation(f.arrow), 1e-6)
      -- further on, the point ahead turns the corner: the player and the way's start at (499, 546)
      world.facing = 0
      stand(1439, 45.4, 50.1)
      w.x[1], w.y[1] = 499, 546
      tick(f)
      assert.near(-PI / 4, rotation(f.arrow), 1e-6) -- (519, 526): north-east
      assert.equal("128 yd", f.distance:GetText())
      assert.same({}, env.errors)
    end)

    it("off the way (more than OFF_YD from its start) it points straight at the target", function()
      local w = wayRound()
      w.x[1], w.y[1] = 499, 660 -- the way's start 34 yd west of the player
      local _, env, f = withWay(w)
      assert.near(0, rotation(f.arrow), 1e-6)
      w.x[1], w.y[1] = 499, 650 -- 24 yd: on it; 40 yd along is (499, 610)
      tick(f)
      assert.near(-PI / 2, rotation(f.arrow), 1e-6)
      assert.same({}, env.errors)
    end)

    it("a way to another target or on another continent, no way, or no Core/Way: straight at the target", function()
      local w = wayRound()
      w.tx = 0
      local ns, env, f = withWay(w)
      assert.near(0, rotation(f.arrow), 1e-6)
      w.tx, w.mapID = 599, 0
      world.facing = 0.5
      tick(f)
      assert.near(-0.5, rotation(f.arrow), 1e-6)
      ns.Way.current = function() return nil end
      world.facing = 0.25
      tick(f)
      assert.near(-0.25, rotation(f.arrow), 1e-6)
      ns.Way = nil -- an update applied with a /reload only
      world.facing = 0
      tick(f)
      assert.near(0, rotation(f.arrow), 1e-6)
      assert.same({}, env.errors)
    end)
  end)

  it("the icon: the user waypoint's pin, else the quest waypoint icon, else our shield", function()
    -- without the map pin atlas: the quest waypoint icon
    local noPin = { C_Texture = function(t)
      local get = t.GetAtlasInfo
      t.GetAtlasInfo = function(a) if a ~= ICON then return get(a) end end
      return t
    end }
    local _, env, _, _, Compass = load({ atlases = { QUEST_ICON, ARROW }, wrap = noPin })
    assert.equal(QUEST_ICON, Compass.frame.icon:GetAtlas())
    assert.equal(ARROW, Compass.frame.arrow:GetAtlas())
    -- without the arrow atlas: the minimap arrow beside the game's pin
    local _, env2, _, _, Compass2 = load({ atlases = {} })
    assert.equal(ICON, Compass2.frame.icon:GetAtlas())
    assert.equal("Interface\\Minimap\\MinimapArrow", Compass2.frame.arrow:GetTexture())
    -- without any: our shield and the minimap arrow
    local _, env3, _, _, Compass3 = load({ noAtlas = true })
    local f = Compass3.frame
    assert.is_nil(f.icon:GetAtlas())
    assert.equal("Interface\\AddOns\\LevelingAdvisor\\Media\\PinShield", f.icon:GetTexture())
    assert.equal("Interface\\Minimap\\MinimapArrow", f.arrow:GetTexture())
    assert.is_true(f.arrow:IsShown())
    for _, e in ipairs({ env, env2, env3 }) do assert.same({}, e.errors) end
  end)

  it("the text follows the text size (the addon's font objects)", function()
    local ns, env, _, _, Compass = load({ fonts = true })
    local f = Compass.frame
    assert.equal(ns.UI.Style.font("GameFontNormal"), f.distance:GetFontObject())
    assert.equal(ns.UI.Style.font("GameFontHighlightSmall"), f.words:GetFontObject())
    local w, h = f:GetSize()
    local wordsY = select(5, f.words:GetPoint(1))
    local below = lastCall(f, "SetClampRectInsets")[4]
    ns.Settings.set("fontScale", 1.25)
    -- the frame keeps its size; the words move down under the bigger distance, and the clamp
    -- rect takes in the taller lines
    assert.same({ w, h }, { f:GetSize() })
    assert.is_true(select(5, f.words:GetPoint(1)) < wordsY)
    assert.is_true(lastCall(f, "SetClampRectInsets")[4] < below)
    assert.same({}, env.errors)
  end)

  it("keeps its size: a line coming or going never moves the icon, whatever point a drag saved", function()
    local ns, env, _, _, Compass = load({ db = { settings = { compassPos =
      { point = "BOTTOM", relPoint = "BOTTOMLEFT", x = 600, y = 300 } } } })
    local f = Compass.frame
    assert.same({ "BOTTOM", env.UIParent, "BOTTOMLEFT", 600, 300 }, { f:GetPoint(1) })
    local size = { f:GetSize() }
    local set = ui.spy(f, "SetPoint")
    local sized = { ui.spy(f, "SetSize"), ui.spy(f, "SetHeight"), ui.spy(f, "SetWidth") }
    stand(1432, 50, 50) -- the distance goes
    tick(f)
    assert.is_false(f.distance:IsShown())
    stand(1439, 37.4, 50.1) -- and comes back
    tick(f)
    ns.Settings.set("fontScale", 1.25)
    ns.UI.Guide.pause() -- the words go
    ns.UI.Guide.continue()
    assert.same(size, { f:GetSize() })
    assert.equal(0, set.n)
    for _, spy in ipairs(sized) do assert.equal(0, spy.n) end
    assert.same({ "CENTER", f, "CENTER", 0, 0 }, { f.icon:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("keeps long words on the screen: at most WORDS_W wide on one line, inside the clamp rect", function()
    local _, env, _, _, Compass = load()
    local f = Compass.frame
    assert.equal(WORDS_W, f.words:GetWidth())
    assert.is_false(f.words.wordWrap)
    assert.same({ 1 }, lastCall(f.words, "SetMaxLines"))
    assert.is_true(f.clamped)
    local w = f:GetWidth()
    local insets = lastCall(f, "SetClampRectInsets")
    -- the words' width on each side, nothing above, both lines below
    assert.same({ -(WORDS_W - w) / 2, (WORDS_W - w) / 2, 0 }, { insets[1], insets[2], insets[3] })
    assert.is_true(insets[4] <= -(14 + 2 + 14))
    assert.same({}, env.errors)
  end)

  it("one SUPER_TRACKING_CHANGED refreshes it once", function()
    -- the way on the map off: it would read the position too (Core/Way.lua)
    local ns, _, _, _, Compass = load({ db = { settings = { wayMap = false, wayMinimap = false } } })
    local reads = world.reads
    ns.Events.dispatch("SUPER_TRACKING_CHANGED")
    assert.equal(reads + 1, world.reads) -- each refresh while shown updates once
    assert.is_true(Compass.frame:IsShown())
  end)

  it("speaks the client's language", function()
    local _, env, _, _, Compass = load({ globals = { GetLocale = function() return "deDE" end } })
    assert.equal("100 m", Compass.frame.distance:GetText())
    assert.same({}, env.errors)
  end)

  -----------------------------------------------------------------------------
  -- Moving it.
  -----------------------------------------------------------------------------
  describe("its size (compassScale)", function()
    it("scales the frame at login and live; icon, arrow and text go with it", function()
      local ns, env, _, _, Compass = load({ db = { settings = { compassScale = 1.5 } } })
      local f = Compass.frame
      assert.equal(1.5, f:GetScale())
      ns.Settings.set("compassScale", 0.8)
      assert.equal(0.8, f:GetScale())
      ns.Settings.set("compassScale", 9) -- out of range: clamped
      assert.equal(2.0, f:GetScale())
      assert.same({}, env.errors)
    end)

    it("is 1 by default", function()
      local _, _, _, _, Compass = load()
      assert.equal(1, Compass.frame:GetScale())
    end)

    it("keeps the on-screen spot across a scale change: the offsets are in the frame's own scale", function()
      local ns, env, _, _, Compass = load({ db = { settings = { compassScale = 1, compassPos =
        { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 } } } })
      local f = Compass.frame
      ns.Settings.set("compassScale", 2)
      local p, rel, rp, x, y = f:GetPoint(1)
      assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT" }, { p, rel, rp })
      assert.near(300, x * 2, EPS) -- the same 300 px on screen
      assert.near(700, y * 2, EPS)
      ns.Settings.set("compassScale", 0.6)
      _, _, _, x, y = f:GetPoint(1)
      assert.near(300, x * 0.6, EPS)
      assert.near(700, y * 0.6, EPS)
      -- the saved spot is on-screen px: it never changes with the scale
      assert.same({ point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 }, ns.Settings.get("compassPos"))
      assert.same({}, env.errors)
    end)

    it("a spot saved at one scale loads in the same place at another", function()
      local _, _, _, _, Compass = load({ db = { settings = { compassScale = 2, compassPos =
        { point = "TOP", relPoint = "BOTTOMLEFT", x = 500, y = 600 } } } })
      local _, _, _, x, y = Compass.frame:GetPoint(1)
      assert.near(500, x * 2, EPS)
      assert.near(600, y * 2, EPS)
    end)

    it("a drag at a scale saves on-screen px", function()
      local ns, env, _, _, Compass = load({ db = { settings = { compassScale = 2 } } })
      local f = Compass.frame
      f:GetScript("OnDragStart")(f, "LeftButton")
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 150, 350) -- own-scale offsets
      f:GetScript("OnDragStop")(f)
      assert.same({ point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 }, ns.Settings.get("compassPos"))
    end)

    it("the default spot keeps its distance from the top at any scale", function()
      local ns, env, _, _, Compass = load()
      ns.Settings.set("compassScale", 2)
      local p, rel, rp, x, y = Compass.frame:GetPoint(1)
      assert.same({ "TOP", env.UIParent, "TOP", 0 }, { p, rel, rp, x })
      assert.near(-40, y * 2, EPS)
    end)

    it("in combat the spot is kept too", function()
      local ns, _, fake, _, Compass = load({ db = { settings = { compassPos =
        { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 } } } })
      fake.combat(true)
      ns.Settings.set("compassScale", 2)
      local _, _, _, x, y = Compass.frame:GetPoint(1)
      assert.near(300, x * 2, EPS)
      assert.near(700, y * 2, EPS)
    end)
  end)

  describe("its place", function()
    it("a drag saves the spot per account; it holds at login; reset clears it", function()
      local ns, env, fake, _, Compass = load()
      local f = Compass.frame
      assert.same({ "LeftButton" }, f.drag)
      assert.is_true(f.mouse)
      f:GetScript("OnDragStart")(f, "LeftButton")
      assert.is_true(f.moving)
      f:ClearAllPoints() -- where the client leaves it
      f:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 300, 700)
      f:GetScript("OnDragStop")(f)
      assert.is_false(f.moving)
      local saved = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 }
      assert.same(saved, ns.Settings.get("compassPos"))
      assert.same(saved, ns.db.settings.compassPos) -- per account
      -- at login
      local _, env2, _, _, Compass2 = load({ db = { settings = { compassPos = saved } } })
      assert.same({ "TOPLEFT", env2.UIParent, "BOTTOMLEFT", 300, 700 }, { Compass2.frame:GetPoint(1) })
      -- reset: back at the top of the screen
      assert.is_true(Compass.resetPosition())
      assert.is_nil(ns.Settings.get("compassPos"))
      assert.equal(1, f:GetNumPoints())
      assert.same(default(env), { f:GetPoint(1) })
      -- no drag in combat
      fake.combat(true)
      f:GetScript("OnDragStart")(f, "LeftButton")
      assert.is_false(f.moving)
      assert.same({}, env.errors)
      assert.same({}, env2.errors)
    end)

    it("a fight ends a drag under way and keeps the spot", function()
      local ns, env, _, _, Compass = load()
      local f = Compass.frame
      f:GetScript("OnDragStart")(f, "LeftButton")
      f:ClearAllPoints()
      f:SetPoint("TOP", env.UIParent, "BOTTOMLEFT", 500, 600)
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      assert.is_false(f.moving)
      assert.same({ point = "TOP", relPoint = "BOTTOMLEFT", x = 500, y = 600 }, ns.Settings.get("compassPos"))
      assert.same({}, env.errors)
    end)

    it("in combat a reset waits for the end of the fight; the compass still shows and turns", function()
      local ns, env, fake, _, Compass = load({ db = { settings = { compassPos =
        { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 } } } })
      local f = Compass.frame
      fake.combat(true)
      local set = ui.spy(f, "SetPoint")
      assert.is_false(Compass.resetPosition())
      assert.equal(0, set.n)
      assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 300, 700 }, { f:GetPoint(1) })
      world.facing = PI / 2
      tick(f)
      assert.near(-PI / 2, rotation(f.arrow), EPS)
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.same(default(env), { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("the right-click menu: Reset position and Hide the compass", function()
      local ns, env, fake, out, Compass = load({ db = { settings = { compassPos =
        { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 } } } })
      local f = Compass.frame
      f:GetScript("OnMouseUp")(f, "LeftButton")
      assert.is_nil(fake.menu)
      f:GetScript("OnMouseUp")(f, "RightButton")
      assert.equal(f, fake.menu.owner)
      assert.equal("Leveling Advisor", fake.menu.title)
      assert.same({ "Reset position", "Hide the compass" }, ui.labels(fake))
      ui.button(fake, "Reset position").fn()
      assert.is_nil(ns.Settings.get("compassPos"))
      assert.same(default(env), { f:GetPoint(1) })
      -- in combat it says the move waits
      ns.Settings.set("compassPos", { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 1, y = 2 })
      fake.combat(true)
      f:GetScript("OnMouseUp")(f, "RightButton")
      ui.button(fake, "Reset position").fn()
      assert.equal(PREFIX .. "The compass goes back to its default spot after the fight.", out[#out])
      fake.combat(false)
      f:GetScript("OnMouseUp")(f, "RightButton")
      ui.button(fake, "Hide the compass").fn()
      assert.is_false(ns.Settings.get("compass"))
      assert.is_false(f:IsShown())
      assert.equal(PREFIX .. "The compass is hidden. Turn it back on in /advisor settings.", out[#out])
      assert.same({}, env.errors)
    end)
  end)

  -----------------------------------------------------------------------------
  -- /advisor compass reset, /advisor debug, the settings.
  -----------------------------------------------------------------------------
  it("/advisor compass reset puts it back; in combat after the fight; the help lists it", function()
    local pos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 }
    local ns, env, fake, out, Compass = load({ db = { settings = { compassPos = pos } } })
    local f = Compass.frame
    ns.Slash.handle("compass reset")
    assert.is_nil(ns.Settings.get("compassPos"))
    assert.same(default(env), { f:GetPoint(1) })
    assert.equal(PREFIX .. "The compass is back in its default spot.", out[#out])
    ns.Settings.set("compassPos", pos)
    fake.combat(true)
    ns.Slash.handle("compass reset")
    assert.equal(PREFIX .. "The compass goes back to its default spot after the fight.", out[#out])
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same(default(env), { f:GetPoint(1) })
    ns.Slash.handle("compass")
    assert.equal(PREFIX .. "Usage: /advisor compass reset", out[#out])
    ns.Slash.handle("help")
    assert.is_true(ui.saidExactly(out, "  /advisor compass reset — put the compass back in its default spot"))
    assert.same({}, env.errors)
  end)

  it("/advisor debug has a compass line", function()
    local ns, env, _, out = load()
    ns.Slash.handle("debug")
    assert.is_true(ui.said(out, "compass: shown"))
    assert.same({}, env.errors)
  end)
end)
