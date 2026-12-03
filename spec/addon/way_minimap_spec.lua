-- UI/WayMinimap.lua: gold dots along the way on the minimap (0.10.0 Task 4; design
-- docs/superpowers/specs/2026-12-03-map-trail-design.md, "Drawing"; the way is the plan's
-- Contract W, faked here as Core/Way.lua will give it).
--
-- Conventions (as in spec/addon/compass_spec.lua):
--   * world positions (UnitPosition): x grows to the north, y to the west, in yards;
--   * GetPlayerFacing: radians, 0 = north, counter-clockwise (pi/2 west, pi south, 3pi/2 east);
--   * a rotating minimap turns so that the facing is up;
--   * an offset from the minimap's centre (the player) is (right, up) in px, as SetPoint takes it.
--
-- Most of these load Core/Util, Init and Settings with a lean widget fake: its methods are the
-- real widget types' (ui.API, checked below) and none of them makes a table, so the Lua heap can
-- be counted across updates. Minimap itself only answers reads: a write to it (SetScript,
-- HookScript, SetZoom, a SetPoint ...) raises, as a call of a missing method does.
local addon = require("spec.helpers.addon")
local chunkOf = require("spec.helpers.chunk")
local ui = require("spec.helpers.ui")

local PI = math.pi
local EPS = 1e-9
local FILE = "UI/WayMinimap.lua"
local MAX_DOTS = 48 -- the pool's cap (the spec: at most 48)
local GOLD = { 1.0, 0.82, 0.0 }
local BROWN = { 0.78, 0.60, 0.40 } -- the way back to the corpse (1.1.1: Style.REVIVE)
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local DT = 1 / 30 -- one frame long enough for an update

---------------------------------------------------------------------------
-- The pure math.
---------------------------------------------------------------------------
describe("WayMinimap math", function()
  local WM
  setup(function()
    WM = ui.load({ noData = true }).UI.WayMinimap
  end)

  it("scale: (the minimap's width / 2) / the view radius, px per yard; nil without both", function()
    assert.near(70 / 233.33, WM.scale(140, 233.33), EPS)
    assert.near(1.0, WM.scale(200, 100), EPS)
    -- zooming in halves the radius and doubles the scale
    assert.near(2 * WM.scale(140, 200), WM.scale(140, 100), EPS)
    assert.is_nil(WM.scale(nil, 100))
    assert.is_nil(WM.scale(140, nil))
    assert.is_nil(WM.scale(140, 0))
    assert.is_nil(WM.scale(0, 100))
  end)

  describe("offset(px, py, wx, wy, k, sin, cos): a world spot from the player, in px", function()
    local function at(wx, wy, x, y, k, s, c)
      local ox, oy = WM.offset(0, 0, wx, wy, k or 1, s or 0, c or 1)
      assert.near(x, ox, EPS)
      assert.near(y, oy, EPS)
    end

    it("not rotating (sin 0, cos 1): north is up, east right, west left, south down", function()
      at(100, 0, 0, 100) -- north
      at(0, -100, 100, 0) -- east (y grows to the west)
      at(0, 100, -100, 0) -- west
      at(-100, 0, 0, -100) -- south
      at(30, -40, 20, 15, 0.5) -- 40 yd east, 30 north, scaled by k
      -- from a player away from the origin
      local ox, oy = WM.offset(-7000, 1200, -6900, 1150, 0.3, 0, 1)
      assert.near(15, ox, EPS)
      assert.near(30, oy, EPS)
    end)

    it("rotating: the facing is up, at facings 0, pi/2, pi and -pi/2 (WM.turn)", function()
      local function facing(f, north, east)
        local s, c = WM.turn(f)
        at(100, 0, north[1], north[2], 1, s, c)
        at(0, -100, east[1], east[2], 1, s, c)
      end
      facing(0, { 0, 100 }, { 100, 0 }) -- facing north: as not rotating
      facing(PI / 2, { 100, 0 }, { 0, -100 }) -- facing west: north to the right, east behind
      facing(PI, { 0, -100 }, { -100, 0 }) -- facing south: north behind, east to the left
      facing(-PI / 2, { -100, 0 }, { 0, 100 }) -- facing east: north to the left, east ahead
      facing(3 * PI / 2, { -100, 0 }, { 0, 100 }) -- GetPlayerFacing's east
      -- a spot straight ahead is always up
      for f = 0, 6, 0.5 do
        local s, c = WM.turn(f)
        local ox, oy = WM.offset(0, 0, math.cos(f) * 50, math.sin(f) * 50, 1, s, c)
        assert.near(0, ox, 1e-6)
        assert.near(50, oy, 1e-6)
      end
    end)

    it("turn: the facing's sin and cos; nil without a facing", function()
      local s, c = WM.turn(PI / 2)
      assert.near(1, s, EPS)
      assert.near(0, c, EPS)
      assert.is_nil(WM.turn(nil))
      assert.is_nil(WM.turn(0 / 0))
      assert.is_nil(WM.turn("1"))
    end)
  end)

  it("inside(x, y, width): within the round edge, less a dot; corners of the square are out", function()
    assert.is_true(WM.inside(0, 0, 140))
    assert.is_true(WM.inside(0, 55, 140))
    assert.is_true(WM.inside(-55, 0, 140))
    assert.is_true(WM.inside(40, 40, 140)) -- 56.6 px from the centre
    assert.is_false(WM.inside(0, 70, 140)) -- on the edge: the dot would stick out
    assert.is_false(WM.inside(0, -71, 140))
    assert.is_false(WM.inside(52, 52, 140)) -- 73.5 px: inside the square, outside the circle
    assert.is_false(WM.inside(65, 65, 140))
    assert.is_true(WM.inside(0, 100, 280)) -- a wider minimap
  end)
end)

---------------------------------------------------------------------------
-- The lean fake client.
---------------------------------------------------------------------------
local counts -- setPoint: SetPoint calls on our textures; reset by load
local FRAME, TEXTURE = {}, {}
local FRAME_MT, TEXTURE_MT = { __index = FRAME }, { __index = TEXTURE }

for _, m in ipairs({ FRAME, TEXTURE }) do
  function m:Show() self.shown = true end
  function m:Hide() self.shown = false end
  function m:IsShown() return self.shown end
  function m:IsVisible()
    local w = self
    while w do
      if not w.shown then return false end
      w = w.parent
    end
    return true
  end
  function m:GetParent() return self.parent end
  function m:SetPoint(point, rel, relPoint, x, y)
    if self.kind == "Texture" then counts.setPoint = counts.setPoint + 1 end
    self.point, self.rel, self.relPoint, self.x, self.y = point, rel, relPoint, x, y
  end
  function m:ClearAllPoints() self.point, self.allPoints = nil, nil end
  function m:SetAllPoints(rel) self.allPoints = rel or self.parent end
  function m:SetSize(w, h) self.width, self.height = w, h end
  function m:GetWidth() return self.width or 0 end
  function m:GetHeight() return self.height or 0 end
end
function FRAME:SetScript(name, fn) self.scripts[name] = fn end
function FRAME:GetScript(name) return self.scripts[name] end
function FRAME:HookScript() error("no hook") end
function FRAME:RegisterEvent(e) self.events[e] = true end
function FRAME:UnregisterEvent(e) self.events[e] = nil end
function FRAME:EnableMouse(v) self.mouse = v and true or false end
function FRAME:IsMouseEnabled() return self.mouse end
function FRAME:SetFrameLevel(l) self.level = l end
function FRAME:GetFrameLevel() return self.level or 0 end
-- A texture's anchor fields exist from the start, so its first SetPoint grows no table of the fake.
function FRAME:CreateTexture(name, layer)
  local t = setmetatable({ kind = "Texture", parent = self, shown = true, name = name, layer = layer,
    point = false, rel = false, relPoint = false, x = 0, y = 0 }, TEXTURE_MT)
  self.regions[#self.regions + 1] = t
  return t
end
function TEXTURE:SetTexture(file) self.file = file end
function TEXTURE:SetVertexColor(r, g, b, a) self.color = { r, g, b, a } end
function TEXTURE:SetDrawLayer(layer) self.layer = layer end

local function newFrame(parent)
  return setmetatable({ kind = "Frame", parent = parent, shown = true, scripts = {}, events = {}, regions = {} },
    FRAME_MT)
end

describe("the lean widget fake", function()
  it("has only methods of the real widget types", function()
    for k in pairs(FRAME) do assert.is_true(ui.API.Frame[k] == true, "Frame:" .. k) end
    for k in pairs(TEXTURE) do assert.is_true(ui.API.Texture[k] == true, "Texture:" .. k) end
  end)
end)

---------------------------------------------------------------------------
-- The dots.
---------------------------------------------------------------------------
describe("the minimap dots", function()
  local ns, env, WM, world, way, mm

  -- Minimap answers reads only (140 x 140 at level 2); the test hides and shows it.
  local function minimap()
    local m = { shown = true, width = 140, height = 140 }
    function m:GetWidth() return self.width end
    function m:GetHeight() return self.height end
    function m:GetFrameLevel() return 2 end
    function m:IsShown() return self.shown end
    function m:IsVisible() return self.shown end
    return m
  end

  -- Contract W: current(), onChange(fn), progressed(fn); one way table whose arrays are reused.
  local function fakeWay()
    local W = { fns = {}, t = { version = 0, mapID = 1, n = 0, first = 1, x = {}, y = {} } }
    W.api = {
      current = function() return W.w end,
      onChange = function(fn) W.fns[#W.fns + 1] = fn end,
      progressed = function() end,
    }
    function W.notify()
      for _, fn in ipairs(W.fns) do fn() end
    end
    -- A new way through pts ({ {x, y}, ... } world yards) from point `first` (default 2) on;
    -- corpse: the way back to the player's corpse (w.corpse).
    function W.set(pts, first, mapID, corpse)
      local t = W.t
      t.version = t.version + 1
      t.mapID = mapID or 1
      t.corpse = corpse
      t.n = #pts
      t.first = first or 2
      for i, p in ipairs(pts) do t.x[i], t.y[i] = p[1], p[2] end
      W.w = t
      W.notify()
    end
    function W.clear()
      W.w = nil
      W.notify()
    end
    return W
  end

  -- opts: globals (more or other env globals), without (globals removed), db (LevelingAdvisorDB),
  -- way (pts set before login).
  local function load(opts)
    opts = opts or {}
    world = { x = 0, y = 0, instance = 1, facing = 0, radius = 200, rotate = false, ignored = false, reads = 0 }
    counts = { setPoint = 0 }
    mm = minimap()
    local globals = {
      CreateFrame = function(kind, _, parent)
        assert.equal("Frame", kind)
        return newFrame(parent)
      end,
      Minimap = mm,
      C_Minimap = {
        GetViewRadius = function() return world.radius end,
        IsRotateMinimapIgnored = function() return world.ignored end,
      },
      C_CVar = {
        GetCVarBool = function(name)
          if name == "rotateMinimap" then return world.rotate end
        end,
      },
      UnitPosition = function(unit)
        assert(unit == "player")
        world.reads = world.reads + 1
        if world.x == nil then return nil end
        return world.x, world.y, 0, world.instance
      end,
      GetPlayerFacing = function() return world.facing end,
      LevelingAdvisorDB = opts.db,
    }
    for k, v in pairs(opts.globals or {}) do globals[k] = v end
    ns, env = addon.load({ "Core/Util.lua", "Engine/Tuning.lua", "Core/Init.lua", "Core/Settings.lua" }, globals)
    for _, k in ipairs(opts.without or {}) do env[k] = nil end
    -- what loads before UI/WayMinimap.lua in the TOC
    ns.UI = { Style = { GOLD = GOLD, REVIVE = BROWN, DISC = DISC } }
    way = fakeWay()
    ns.Way = way.api
    if opts.way then way.set(opts.way) end
    local chunk = chunkOf("LevelingAdvisor/" .. FILE)
    setfenv(chunk, env)
    chunk("LevelingAdvisor", ns)
    ns.Events.dispatch("ADDON_LOADED", "LevelingAdvisor")
    ns.Events.dispatch("PLAYER_LOGIN")
    WM = ns.UI.WayMinimap
    return WM.frame
  end

  -- n frames of dt seconds; as on the client, OnUpdate runs only while our frame is visible
  local function step(n, dt)
    local f = WM.frame
    for _ = 1, n or 1 do
      local fn = f:GetScript("OnUpdate")
      if fn and f:IsVisible() then fn(f, dt or DT) end
    end
  end

  -- The shown dots in the pool's order (along the way): { {x, y}, ... } px from the centre.
  local function dots()
    local out = {}
    for _, t in ipairs(WM.frame.regions) do
      if t.shown then out[#out + 1] = { t.x, t.y } end
    end
    return out
  end

  local function radial(d) return math.sqrt(d[1] * d[1] + d[2] * d[2]) end

  -- A straight way from (x1, y1) to (x2, y2).
  local function line(x1, y1, x2, y2) return { { x1, y1 }, { x2, y2 } } end
  local NORTH = line(0, 0, 1000, 0)

  local function noErrors() assert.same({}, env.errors) end

  -----------------------------------------------------------------------------
  -- The frame.
  -----------------------------------------------------------------------------
  it("is our own child frame of Minimap: all its points on it, the mouse off, one level up", function()
    local f = load()
    assert.equal(mm, f:GetParent())
    assert.equal(mm, f.allPoints)
    assert.is_false(f:IsMouseEnabled())
    assert.equal(3, f:GetFrameLevel())
    -- no way yet: hidden, and no OnUpdate
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    noErrors()
  end)

  it("shows with a way: gold discs 10 px apart along the way, ahead of the player", function()
    local f = load()
    way.set(NORTH)
    assert.is_true(f:IsShown())
    assert.is_function(f:GetScript("OnUpdate"))
    step()
    local d = dots()
    assert.is_true(#d >= 3, #d .. " dots")
    local t = f.regions[1]
    assert.equal(DISC, t.file)
    assert.same(GOLD, { t.color[1], t.color[2], t.color[3] })
    assert.equal("CENTER", t.point)
    assert.equal(f, t.rel)
    assert.equal("CENTER", t.relPoint)
    -- straight up, 10 px apart, the first within one spacing of the player
    local gap = d[2][2] - d[1][2]
    assert.near(10, gap, 1e-6)
    for i, p in ipairs(d) do
      assert.near(0, p[1], EPS)
      if i > 1 then assert.near(gap, p[2] - d[i - 1][2], 1e-6) end
    end
    assert.is_true(d[1][2] > 0 and d[1][2] <= gap + EPS)
    -- up to the round edge (70 px) and no further
    assert.is_true(d[#d][2] <= 70)
    assert.is_true(d[#d][2] + gap > 60)
    noErrors()
  end)

  it("draws the way back to the corpse (w.corpse) light brown; the next way gold again, on the same textures", function()
    local f = load()
    way.set(NORTH, nil, nil, true)
    step()
    local n, pool = #dots(), #f.regions
    assert.is_true(n >= 3, n .. " dots")
    for _, t in ipairs(f.regions) do
      assert.same(BROWN, { t.color[1], t.color[2], t.color[3] })
      assert.is_nil(t.color[4]) -- the dots' usual alpha
    end
    way.set(NORTH)
    step()
    assert.equal(n, #dots())
    assert.equal(pool, #f.regions)
    for _, t in ipairs(f.regions) do assert.same(GOLD, { t.color[1], t.color[2], t.color[3] }) end
    noErrors()
  end)

  it("ends the way back to the corpse 8 px short of it: the client's tombstone under our frame stays clear", function()
    -- 100 yd north at 0.35 px a yard: the corpse 35 px up, dots 10 px apart back from it
    load()
    way.set(line(0, 0, 100, 0))
    step()
    local d = dots()
    assert.near(35, d[#d][2], 1e-6) -- the gold way's last dot is on its target, as before
    way.set(line(0, 0, 100, 0), nil, nil, true)
    step()
    local c = dots()
    assert.equal(#d - 1, #c)
    assert.near(25, c[#c][2], 1e-6)
    for i = 1, #c do assert.same(d[i], c[i]) end
    noErrors()
  end)

  it("draws from the player's spot on a long straight leg, not from the leg's far end", function()
    -- one leg of 1000 yd: point 2 is far beyond the minimap's edge
    local f = load({ way = NORTH })
    world.x = 400
    step()
    local d = dots()
    assert.is_true(#d >= 3)
    assert.is_true(d[1][2] > 0)
    assert.near(0, d[1][1], EPS)
    assert.equal(f, WM.frame)
  end)

  it("keeps the dots on the ground as the player walks: the ones behind vanish", function()
    load({ way = NORTH })
    step()
    local k = 70 / 200
    local gap = dots()[2][2] - dots()[1][2]
    local spacing = gap / k -- yards between two dots
    for _, px in ipairs({ 3, 7.5, 21, 100.25, 377 }) do
      world.x = px
      step()
      local d = dots()
      assert.is_true(#d >= 3)
      for _, p in ipairs(d) do
        local north = px + p[2] / k -- the dot's world spot
        local m = (1000 - north) / spacing
        assert.near(math.floor(m + 0.5), m, 1e-6) -- on the way's own grid of spots, back from its end
        assert.is_true(p[2] > 0) -- ahead of the player
      end
      assert.is_true(d[1][2] <= gap + EPS)
    end
  end)

  it("keeps the dots on the ground while Core/Way moves the way's start to the player", function()
    -- north 100 yd, then west 300 yd; the player walks the second leg, and point `first` (2, the
    -- leg's start) is moved to their place on it, as WalkRoute.advance does
    load({ way = { { 0, 0 }, { 100, 0 }, { 100, 300 } } })
    local k = 70 / 200
    local spacing = 10 / k
    for _, py in ipairs({ 10, 40, 75.5, 120 }) do
      way.t.first = 2
      way.t.x[2], way.t.y[2] = 100, py
      world.x, world.y = 100, py
      step()
      local d = dots()
      assert.is_true(#d >= 3)
      for i, p in ipairs(d) do
        assert.near(0, p[2], EPS) -- on the leg west
        local wy = py - p[1] / k -- the dot's world spot (y grows to the west)
        assert.is_true(wy > py)
        local m = (300 - wy) / spacing
        assert.near(math.floor(m + 0.5), m, 1e-6) -- where it was: whole spacings back from the end
        if i > 1 then assert.near(-10, p[1] - d[i - 1][1], 1e-6) end -- 10 px apart
      end
    end
    noErrors()
  end)

  it("follows the way round its bends, from point `first` on", function()
    -- north 100 yd, then west 300 yd; the player stands on the second leg (first = 3)
    load({ way = { { 0, 0 }, { 100, 0 }, { 100, 300 } } })
    way.t.first = 3
    world.x, world.y = 100, 40
    step()
    local d = dots()
    assert.is_true(#d >= 3)
    for _, p in ipairs(d) do
      assert.is_true(p[1] < 0) -- west: to the left
      assert.near(0, p[2], EPS) -- on the leg the player walks
    end
  end)

  -----------------------------------------------------------------------------
  -- Scale and rotation.
  -----------------------------------------------------------------------------
  it("spaces the dots 10 px apart at every zoom, closest indoor to widest outdoor", function()
    load({ way = NORTH })
    local yards = {} -- the yards between two dots, per radius
    for _, r in ipairs({ 25, 60, 120, 200, 233.33, 400 }) do
      world.radius = r -- C_Minimap.GetViewRadius: the zoom, indoors or out
      step()
      local d = dots()
      local k = 70 / r -- px per yard on the 140 px minimap
      -- the same few dots on the screen at every zoom: no clutter far out, a dense line close in
      assert.is_true(#d >= 5 and #d <= 7, r .. ": " .. #d)
      -- the first within one spacing ahead of the player, at whole spacings back from the end
      assert.is_true(d[1][2] > 0 and d[1][2] <= 10 + 1e-6)
      local m = (1000 - d[1][2] / k) / (10 / k)
      assert.near(math.floor(m + 0.5), m, 1e-6)
      for i = 2, #d do assert.near(10, d[i][2] - d[i - 1][2], 1e-6) end
      yards[r] = 10 / k
    end
    assert.near(10 * 25 / 70, yards[25], 1e-9) -- 3.6 yd between dots at the closest zoom
    assert.near(10 * 233.33 / 70, yards[233.33], 1e-9) -- 33 yd at the widest
  end)

  it("scales with Minimap:GetWidth: a bigger minimap shows more dots, still 10 px apart", function()
    load({ way = NORTH })
    step()
    local small = #dots()
    mm.width = 280 -- a bigger minimap (Edit Mode)
    step()
    local big = dots()
    assert.is_true(#big >= 2 * small)
    for i = 2, #big do assert.near(10, big[i][2] - big[i - 1][2], 1e-6) end
    assert.is_true(big[#big][2] <= 140)
    assert.is_true(big[#big][2] + 10 > 130) -- up to the wider edge
  end)

  it("rotates with the rotateMinimap CVar, by GetPlayerFacing", function()
    load({ way = NORTH })
    world.rotate = true
    local function check(facing, sx, sy)
      world.facing = facing
      step()
      local d = dots()
      assert.is_true(#d >= 3, tostring(facing))
      for _, p in ipairs(d) do
        local r = radial(p)
        assert.near(sx * r, p[1], 1e-6)
        assert.near(sy * r, p[2], 1e-6)
      end
    end
    check(0, 0, 1) -- facing north: the way goes up
    check(PI / 2, 1, 0) -- facing west: north is to the right
    check(PI, 0, -1) -- facing south: north is behind
    check(3 * PI / 2, -1, 0) -- facing east: north is to the left
  end)

  it("does not rotate when C_Minimap.IsRotateMinimapIgnored() or the CVar is off", function()
    load({ way = NORTH })
    world.rotate, world.ignored, world.facing = true, true, PI / 2
    step()
    for _, p in ipairs(dots()) do assert.near(0, p[1], EPS) end
    world.rotate, world.ignored = false, false
    world.facing = nil -- no facing is needed while not rotating
    step()
    local d = dots()
    assert.is_true(#d >= 3)
    for _, p in ipairs(d) do assert.near(0, p[1], EPS) end
  end)

  it("hides the dots while rotating without a facing", function()
    load({ way = NORTH })
    world.rotate = true
    step()
    assert.is_true(#dots() >= 3)
    world.facing = nil
    step()
    assert.same({}, dots())
    world.facing = 0
    step()
    assert.is_true(#dots() >= 3)
    noErrors()
  end)

  it("clips at the round edge, in our code: a diagonal way shows no more dots than a straight one", function()
    load({ way = NORTH })
    step()
    local straight = #dots()
    way.set(line(0, 0, 1000 / math.sqrt(2), -1000 / math.sqrt(2))) -- north-east, as long
    step()
    local d = dots()
    assert.equal(straight, #d)
    for _, p in ipairs(d) do
      assert.is_true(radial(p) <= 70)
      assert.near(p[1], p[2], 1e-6)
    end
  end)

  -----------------------------------------------------------------------------
  -- The pool and the cost.
  -----------------------------------------------------------------------------
  -- A zigzag round the player (at 0, 0), all of it inside the edge (185.7 yd at radius 200): from
  -- the player to (-half, 60), then `legs` legs of 2 * half yd west to east and back, 12 yd apart.
  local function zigzag(legs, half)
    local pts, east = { { 0, 0 } }, false
    for j = 1, legs do
      local y = 60 - (j - 1) * 12
      local a, b = -half, half
      if east then a, b = half, -half end
      pts[#pts + 1] = { a, y }
      pts[#pts + 1] = { b, y }
      east = not east
    end
    return pts
  end

  it("widens the spacing to whole 10 px steps when the part inside the edge needs more than 48 dots", function()
    -- 11 legs of 240 yd: about 2,900 yd inside the edge, 1,000 px at 10 px per dot
    load({ way = zigzag(11, 120) })
    step()
    local d = dots()
    assert.is_true(#d <= MAX_DOTS and #d >= 30, #d .. " dots")
    -- along one leg (same x) the dots are 30 px apart: three 10 px steps
    local gaps = 0
    for i = 2, #d do
      if math.abs(d[i][1] - d[i - 1][1]) < 1e-6 then
        assert.near(30, math.abs(d[i][2] - d[i - 1][2]), 1e-6)
        gaps = gaps + 1
      end
    end
    assert.is_true(gaps > 10)
    -- never cut short: the last leg (60 yd east of the player: 21 px right) has its dots
    local last = 0
    for _, p in ipairs(d) do
      if math.abs(p[1] - 21) < 1e-6 then last = last + 1 end
    end
    assert.is_true(last >= 2, last .. " dots on the last leg")
  end)

  it("draws the part of the way that comes back inside the edge", function()
    -- north out of the circle, 60 yd east, then south back across it
    load({ way = { { 0, 0 }, { 300, 0 }, { 300, -60 }, { -300, -60 } } })
    step()
    local out, back, above, below = 0, 0, false, false
    for _, p in ipairs(dots()) do
      assert.is_true(radial(p) <= 70)
      if math.abs(p[1]) < 1e-6 then out = out + 1 end
      if math.abs(p[1] - 21) < 1e-6 then
        back = back + 1
        above, below = above or p[2] > 0, below or p[2] < 0
      end
    end
    assert.is_true(out >= 5)
    assert.is_true(back >= 10)
    assert.is_true(above and below)
  end)

  it("pools at most 48 textures, and reuses them for every way", function()
    local f = load({ way = zigzag(1, 100) })
    step()
    local first = f.regions[1]
    local most = 0
    for legs = 1, 15 do
      for _, half in ipairs({ 90, 100, 110, 120 }) do
        way.set(zigzag(legs, half))
        step()
        most = math.max(most, #dots())
        assert.is_true(#dots() <= MAX_DOTS)
        assert.is_true(#f.regions <= MAX_DOTS)
      end
    end
    assert.is_true(most >= 40, "at most " .. most)
    assert.equal(first, f.regions[1])
    -- a short way uses a few and hides the rest
    way.set(line(0, 0, 50, 0))
    step()
    assert.is_true(#dots() < 5)
  end)

  it("updates at most 30 times a second", function()
    load({ way = NORTH })
    for _, fps in ipairs({ 30, 60, 120, 144, 240 }) do
      local before = world.reads
      step(fps, 1 / fps) -- one second
      local n = world.reads - before
      assert.is_true(n <= 30, fps .. " fps: " .. n)
      assert.is_true(n >= 20, fps .. " fps: " .. n)
    end
  end)

  it("moves nothing while nothing changed", function()
    load({ way = NORTH })
    world.rotate = true
    step()
    local placed = counts.setPoint
    assert.is_true(placed > 0)
    step(30)
    assert.equal(placed, counts.setPoint)
    world.facing = 0.1 -- a turn
    step()
    assert.is_true(counts.setPoint > placed)
    placed = counts.setPoint
    world.radius = 150 -- a zoom
    step()
    assert.is_true(counts.setPoint > placed)
    placed = counts.setPoint
    world.x = 1 -- a step
    step()
    assert.is_true(counts.setPoint > placed)
  end)

  it("makes no table per update: 1,000 updates while walking and turning leave the heap as it was", function()
    local f = load({ way = line(0, 0, 3000, 0) })
    world.rotate = true
    for _ = 1, 200 do -- the pool is made: as the player walks, a dot more fits at times
      world.x = world.x + 0.25
      step()
    end
    local pool = #f.regions
    local fn = f:GetScript("OnUpdate")
    -- counted with the JIT off: LuaJIT's trace compiler keeps its own objects in the same count,
    -- and the client has no JIT
    local jitOn = jit and jit.status()
    if jitOn then jit.off() end
    finally(function()
      collectgarbage("restart")
      if jitOn then jit.on() end
    end)
    local placed = counts.setPoint
    collectgarbage("collect")
    collectgarbage("stop")
    local k0 = collectgarbage("count")
    for _ = 1, 1000 do
      world.x = world.x + 0.25
      world.facing = world.facing + 0.002
      fn(f, DT)
    end
    local kb = collectgarbage("count") - k0
    collectgarbage("restart")
    assert.equal(0, kb)
    assert.equal(pool, #f.regions)
    assert.is_true(counts.setPoint - placed >= 1000 * 5) -- every update placed the dots
  end)

  -----------------------------------------------------------------------------
  -- Nothing.
  -----------------------------------------------------------------------------
  it("shows nothing without a way, and stops updating when the way is cleared", function()
    local f = load()
    step()
    assert.same({}, dots())
    way.set(NORTH)
    step()
    assert.is_true(#dots() >= 3)
    way.clear()
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    assert.same({}, dots())
    noErrors()
  end)

  it("shows nothing with the setting wayMinimap off; on by default", function()
    local f = load({ way = NORTH })
    assert.is_true(ns.Settings.get("wayMinimap"))
    step()
    assert.is_true(#dots() >= 3)
    ns.Settings.set("wayMinimap", false)
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    assert.same({}, dots())
    way.set(NORTH) -- a new way while off
    step()
    assert.is_false(f:IsShown())
    ns.Settings.set("wayMinimap", true)
    step()
    assert.is_true(#dots() >= 3)
    -- off at login
    f = load({ way = NORTH, db = { settings = { wayMinimap = false } } })
    step()
    assert.is_false(f:IsShown())
    assert.is_nil(f:GetScript("OnUpdate"))
    noErrors()
  end)

  it("runs nothing while the minimap is hidden (our frame is its child)", function()
    load({ way = NORTH })
    step()
    mm.shown = false
    local before = world.reads
    step(30)
    assert.equal(before, world.reads)
    mm.shown = true
    step()
    assert.equal(before + 1, world.reads)
  end)

  it("shows nothing in an instance or on another continent than the way's", function()
    load({ way = NORTH })
    step()
    assert.is_true(#dots() >= 3)
    world.x = nil -- UnitPosition gives nothing in an instance
    step()
    assert.same({}, dots())
    world.x, world.instance = 0, 0 -- the Eastern Kingdoms; the way is on Kalimdor (1)
    step()
    assert.same({}, dots())
    world.instance = 1
    step()
    assert.is_true(#dots() >= 3)
    noErrors()
  end)

  it("shows nothing without a readable view radius or width", function()
    load({ way = NORTH })
    for _, r in ipairs({ 0, -5, 0 / 0, false }) do
      world.radius = r or nil
      step()
      assert.same({}, dots(), tostring(r))
    end
    world.radius = 200
    step()
    assert.is_true(#dots() >= 3)
    mm.width = 0
    step()
    assert.same({}, dots())
    noErrors()
  end)

  for _, case in ipairs({
    { "Minimap", { without = { "Minimap" } } },
    { "C_Minimap", { without = { "C_Minimap" } } },
    { "C_Minimap.GetViewRadius", { globals = { C_Minimap = {} } } },
    { "UnitPosition", { without = { "UnitPosition" } } },
    { "CreateFrame", { without = { "CreateFrame" } } },
  }) do
    it("makes nothing and raises nothing without " .. case[1], function()
      local opts = case[2]
      opts.way = NORTH
      load(opts)
      assert.is_nil(WM.frame)
      way.set(line(0, 0, 0, 500))
      ns.Settings.set("wayMinimap", true)
      way.clear()
      noErrors()
    end)
  end

  it("stops on a fault and reports it once; the next way starts it again", function()
    local f = load({ way = NORTH })
    step()
    way.t.n = 5 -- points 3 to 5 are missing: the math raises
    way.t.version = way.t.version + 1
    step(10)
    assert.equal(1, #env.errors)
    assert.is_nil(f:GetScript("OnUpdate"))
    assert.same({}, dots())
    way.set(NORTH)
    step()
    assert.is_true(#dots() >= 3)
    assert.equal(1, #env.errors)
  end)
end)

---------------------------------------------------------------------------
-- In the whole addon, with the strict widget fake.
---------------------------------------------------------------------------
describe("the minimap dots in the whole addon", function()
  it("loads with every other file and draws through the real widget API", function()
    local world = { x = 0, y = 0 }
    local ns, env, fake = ui.load({
      noData = true,
      minimap = true,
      globals = {
        C_Minimap = { GetViewRadius = function() return 200 end },
        UnitPosition = function() return world.x, world.y, 0, 1 end,
        GetPlayerFacing = function() return 0 end,
      },
    })
    local WM = ns.UI.WayMinimap
    local f = WM.frame
    assert.equal(env.Minimap, f:GetParent())
    assert.is_false(f:IsShown()) -- no target: no way
    -- Core/Way.lua's way, faked (spec/addon/way_spec.lua drives the views with the real one): north
    local w = { version = 1, mapID = 1, n = 2, first = 2, x = { 0, 1000 }, y = { 0, 0 } }
    ns.Way = { current = function() return w end, onChange = function() end, progressed = function() end }
    ns.Settings.set("wayMinimap", true)
    assert.is_true(f:IsShown())
    f:GetScript("OnUpdate")(f, DT)
    local shown = 0
    for _, t in ipairs({ f:GetRegions() }) do
      if fake.visible(t) then shown = shown + 1 end
    end
    assert.is_true(shown >= 3)
    assert.same({}, env.errors)
  end)
end)
