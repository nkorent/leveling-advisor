-- UI/WayMap.lua: the way's gold dots on the world map (0.10.0 Task 3; spec
-- docs/superpowers/specs/2026-12-03-map-trail-design.md, Drawing). ns.Way is faked exactly as
-- Contract W says: current() -> { version, mapID, n, first, x, y } (world yards), onChange(fn),
-- progressed(fn). The dots are textures of our own frame under WorldMapFrame:GetCanvas().
local ui = require("spec.helpers.ui")
local vector = ui.vector


---------------------------------------------------------------------------
-- The pure math.
---------------------------------------------------------------------------
describe("WayMap's world to map math", function()
  local WM
  setup(function()
    local ns = ui.load({ noData = true })
    WM = ns.UI.WayMap
  end)

  it("the transform from the two corners: map x runs against world y, map y against world x", function()
    -- (0,0) is world x 1000, y 2000; (1,1) is world x 0, y 1000 (x grows north, y west)
    local t = WM.transform(1000, 2000, 0, 1000)
    local nx, ny = WM.toMap(t, 1000, 2000)
    assert.near(0, nx, 1e-9); assert.near(0, ny, 1e-9)
    nx, ny = WM.toMap(t, 0, 1000)
    assert.near(1, nx, 1e-9); assert.near(1, ny, 1e-9)
    nx, ny = WM.toMap(t, 750, 1250) -- a quarter down, three quarters across
    assert.near(0.75, nx, 1e-9); assert.near(0.25, ny, 1e-9)
    nx, ny = WM.toMap(t, 1500, 2500) -- off the map: outside 0-1
    assert.near(-0.5, nx, 1e-9); assert.near(-0.5, ny, 1e-9)
  end)

  it("no transform from degenerate or missing corners", function()
    assert.is_nil(WM.transform(5, 5, 5, 9))
    assert.is_nil(WM.transform(5, 5, 9, 5))
    assert.is_nil(WM.transform(nil, 5, 9, 9))
  end)

  it("dots along a polyline, every spacing from the first point, carrying over corners", function()
    local xs, ys = { 0, 0, 0, 10 }, { 0, 10, 20, 20 }
    local ox, oy = {}, {}
    local n = WM.along(xs, ys, 1, 4, 4, ox, oy, 100)
    -- legs 10, 10, 10 (30 yd): dots at 0, 4, 8, 12, 16, 20, 24, 28
    assert.equal(8, n)
    assert.same({ 0, 0, 0, 0, 0, 0, 4, 8 }, { ox[1], ox[2], ox[3], ox[4], ox[5], ox[6], ox[7], ox[8] })
    assert.same({ 0, 4, 8, 12, 16, 20, 20, 20 }, { oy[1], oy[2], oy[3], oy[4], oy[5], oy[6], oy[7], oy[8] })
  end)

  it("with a canvas rectangle only the dots inside are kept and counted", function()
    local xs, ys = { -10, 30 }, { -5, -5 } -- along y = -5, from x -10 to 30
    local ox, oy = {}, {}
    assert.equal(3, WM.along(xs, ys, 1, 2, 10, ox, oy, 100, 20, 10)) -- x 0, 10, 20
    assert.same({ 0, 10, 20 }, { ox[1], ox[2], ox[3] })
    assert.equal(2, WM.along(xs, ys, 1, 2, 10, ox, oy, 2, 20, 10))
  end)

  it("starts at w.first, stops at the cap, and a lone or empty way gives its point or nothing", function()
    local xs, ys = { 100, 0, 0 }, { 100, 0, 10 }
    local ox, oy = {}, {}
    assert.equal(3, WM.along(xs, ys, 2, 3, 4, ox, oy, 100)) -- 0, 4, 8 on the 10 yd leg
    assert.equal(2, WM.along(xs, ys, 2, 3, 4, ox, oy, 2))
    assert.equal(1, WM.along(xs, ys, 3, 3, 4, ox, oy, 100))
    assert.equal(0, WM.along(xs, ys, 4, 3, 4, ox, oy, 100))
    assert.equal(0, WM.along(xs, ys, 1, 0, 4, ox, oy, 100))
  end)
end)

---------------------------------------------------------------------------
-- The dots on the world map.
---------------------------------------------------------------------------
describe("the way's dots on the world map", function()
  local ns, env, fake, wm, canvas, WM
  local view, way, cur, listeners, progress, setting, calls

  -- World geometry (x north, y west). Each map: continent, then x and y at (0,0), then the yards
  -- x falls along map y and y falls along map x.
  local CORNERS = {
    [1439] = { 1414, 1000, 2000, 1000, 1000 }, -- Darkshore: (0,0) x 1000 y 2000; (1,1) x 0 y 1000
    [1414] = { 1414, 2000, 3000, 4000, 4000 }, -- Kalimdor, 4000 yd wide
    [1415] = { 0, 500, 500, 1000, 1000 },      -- the Eastern Kingdoms: continent 0
  }

  -- The canvas is 1000 x 500 at scale view.scale.
  local function load(opts)
    opts = opts or {}
    view = { scale = 1 }
    canvas = nil
    local levels = {}
    function levels:GetValidFrameLevel() return 2006 end
    local wrap = {}
    if opts.worldMap ~= false then
      wrap.WorldMapFrame = function(map)
        canvas = map._new("Frame", nil, map)
        canvas:SetSize(1000, 500)
        map.GetCanvas = function() return canvas end
        map.GetCanvasScale = function() return view.scale end
        map.GetPinFrameLevelsManager = function() return levels end
        return map
      end
    end
    calls = { corner = 0 }
    ns, env, fake = ui.load({ noData = true, worldMap = opts.worldMap ~= false, wrap = wrap })
    fake.flush()
    env.C_Map.GetWorldPosFromMapPos = function(m, pos)
      local c = CORNERS[m]
      if not c then return nil end
      calls.corner = calls.corner + 1
      return c[1], vector(c[2] - c[4] * pos.y, c[3] - c[5] * pos.x)
    end
    env.CreateVector2D = function(x, y) return { x = x, y = y } end
    wm = env.WorldMapFrame
    WM = ns.UI.WayMap

    -- Contract W's fake
    listeners, progress = {}, {}
    cur = nil
    ns.Way = {
      current = function() return cur end,
      onChange = function(fn) listeners[#listeners + 1] = fn end,
      progressed = function(fn) progress[#progress + 1] = fn end,
    }
    setting = nil
    local get = ns.Settings.get
    ns.Settings.get = function(key)
      if key == "wayMap" then return setting end
      return get(key)
    end
    WM.hook()
  end

  -- A way of points {x, y} on continent 1414 from the player to the target; corpse: the way back
  -- to the player's corpse (w.corpse, 1.1.1).
  local version = 0
  local function set(points, first, corpse)
    version = version + 1
    way = { version = version, mapID = 1414, n = #points, first = first or 1, x = {}, y = {}, corpse = corpse }
    for i, p in ipairs(points) do way.x[i], way.y[i] = p[1], p[2] end
    cur = way
    for _, fn in ipairs(listeners) do fn() end
  end
  local function clear()
    cur = nil
    for _, fn in ipairs(listeners) do fn() end
  end

  local function ours() return canvas and (canvas:GetChildren()) end
  local function tick(dt)
    local f = ours()
    if f and f:IsVisible() then
      local fn = f:GetScript("OnUpdate")
      if fn then fn(f, dt or 0.02) end
    end
  end
  local function open(mapID)
    wm:SetMapID(mapID)
    wm:Show()
    tick()
  end

  -- The shown dots as { x, y } canvas units, in pool order.
  local function dots()
    local out = {}
    local f = ours()
    if not f then return out end
    for _, t in ipairs({ f:GetRegions() }) do
      if t:IsShown() and f:IsVisible() then
        local p = t.points[1]
        assert.equal("CENTER", p[1])
        assert.equal(f, p[2])
        assert.equal("TOPLEFT", p[3])
        out[#out + 1] = { p[4], p[5] }
      end
    end
    return out
  end
  local function textures()
    local f = ours()
    return f and select("#", f:GetRegions()) or 0
  end

  -- 400 yd south along y = 1500 in Darkshore: map x 0.5, map y 0.1 -> 0.5
  local ROAD = { { 900, 1500 }, { 500, 1500 } }
  -- Gaps between consecutive shown dots (canvas units).
  local function gaps()
    local d, out = dots(), {}
    for i = 2, #d do out[#out + 1] = math.sqrt((d[i][1] - d[i - 1][1]) ^ 2 + (d[i][2] - d[i - 1][2]) ^ 2) end
    return out
  end

  it("is our own frame under the canvas: nothing until there is a way, all points on it, the mouse off", function()
    load()
    assert.is_nil(ours())
    set(ROAD)
    local f = ours()
    assert.is_table(f)
    assert.equal(canvas, f:GetParent())
    assert.equal(canvas, f.allPoints)
    assert.is_false(f.mouse)
    assert.equal(2006, f:GetFrameLevel())
    assert.is_nil(f:GetScript("OnClick"))
    assert.same({}, env.errors)
  end)

  it("draws gold discs 12 px apart along the way, in canvas units", function()
    load()
    set(ROAD)
    open(1439)
    local d = dots()
    assert.equal(math.floor(200 / 12) + 1, #d) -- the road is 200 canvas units long here
    for i, p in ipairs(d) do
      assert.near(500, p[1], 1e-6) -- y 1500: halfway across
      assert.near(-(250 - (#d - i) * 12), p[2], 1e-6) -- whole spacings back from the end (-250)
    end
    for _, t in ipairs({ ours():GetRegions() }) do
      assert.equal("Interface\\CharacterFrame\\TempPortraitAlphaMask", t.texture)
      assert.same({ 1.0, 0.82, 0.0 }, { t.vertex[1], t.vertex[2], t.vertex[3] })
      assert.equal(6, t.width)
      assert.equal(6, t.height)
    end
    assert.same({}, env.errors)
  end)

  it("draws the way back to the corpse (w.corpse) light brown; the next way gold again, on the same textures", function()
    load()
    set(ROAD, nil, true)
    open(1439)
    local n, made = #dots(), textures()
    assert.is_true(n > 0)
    for _, t in ipairs({ ours():GetRegions() }) do
      assert.same({ 0.78, 0.60, 0.40 }, { t.vertex[1], t.vertex[2], t.vertex[3] })
      assert.is_nil(t.vertex[4]) -- the dots' usual alpha
    end
    set(ROAD)
    tick()
    assert.equal(n, #dots())
    assert.equal(made, textures())
    for _, t in ipairs({ ours():GetRegions() }) do
      assert.same({ 1.0, 0.82, 0.0 }, { t.vertex[1], t.vertex[2], t.vertex[3] })
    end
    assert.same({}, env.errors)
  end)

  it("draws only from w.first, and progress moves the start without new textures", function()
    load()
    set({ { 900, 1500 }, { 700, 1500 }, { 500, 1500 } })
    open(1439)
    local before = dots()
    local all = #before
    local made = textures()
    way.first = 2
    for _, fn in ipairs(progress) do fn() end
    tick()
    local d = dots()
    assert.equal(math.floor(100 / 12) + 1, #d)
    assert.near(-(250 - 8 * 12), d[1][2], 1e-6) -- from x 700 (map y 0.3): the first dot past it
    assert.is_true(#d < all)
    -- the dots still ahead stay where they were
    for i = 1, #d do assert.same(before[all - #d + i], d[i]) end
    assert.equal(made, textures()) -- reused
    assert.same({}, env.errors)
  end)

  it("a new way (a new version) is drawn at the next update, also on the same arrays", function()
    load()
    set(ROAD)
    open(1439)
    way.x[1], way.y[1], way.x[2], way.y[2] = 900, 1100, 900, 1100 -- the arrays are reused...
    way.version = way.version + 1 -- ...and the version changes
    tick()
    local d = dots()
    assert.equal(1, #d)
    assert.near(900, d[1][1], 1e-6)
    assert.near(-50, d[1][2], 1e-6)
  end)

  it("only the shown map: dots off its rectangle are left out; the continent shows all of the way", function()
    load()
    -- from Darkshore (x 900) north to x 1500, out of the zone's rect (its top is x 1000)
    set({ { 900, 1500 }, { 1500, 1500 } })
    open(1439)
    local d = dots()
    assert.equal(math.floor(50 / 12) + 1, #d) -- 100 yd of it is on the zone map: 50 canvas units
    for _, p in ipairs(d) do assert.is_true(p[2] <= 0 and p[2] >= -500) end
    open(1414)
    assert.equal(math.floor(75 / 12) + 1, #dots()) -- 600 yd are 75 units on Kalimdor
    assert.same({}, env.errors)
  end)

  it("a map change redraws; a map of another continent shows nothing", function()
    load()
    set(ROAD)
    open(1439)
    local zone = dots()
    wm:SetMapID(1414)
    tick()
    local cont = dots()
    for _, g in ipairs(gaps()) do assert.near(12, g, 1e-6) end -- 12 px on the continent too
    -- Kalimdor: y 1500 -> map x (3000 - 1500) / 4000; x 900 -> map y (2000 - 900) / 4000
    assert.near(0.375 * 1000, cont[1][1], 1e-6)
    assert.near(-(0.375 * 500 - 4 * 12), cont[1][2], 1e-6) -- whole spacings back from x 500
    wm:SetMapID(1415)
    tick()
    assert.same({}, dots())
    wm:SetMapID(1439)
    tick()
    assert.same(zone, dots())
  end)

  it("a zoom keeps the dots' size on screen", function()
    load()
    set(ROAD)
    open(1439)
    view.scale = 2
    tick()
    for _, t in ipairs({ ours():GetRegions() }) do
      if t:IsShown() then assert.equal(3, t.width) end
    end
    for _, g in ipairs(gaps()) do assert.near(6, g, 1e-6) end -- 12 px on screen
    view.scale = 0.5
    tick()
    for _, t in ipairs({ ours():GetRegions() }) do
      if t:IsShown() then assert.equal(12, t.width) end
    end
    for _, g in ipairs(gaps()) do assert.near(24, g, 1e-6) end
    assert.same({}, env.errors)
  end)

  it("the canvas size changing redraws", function()
    load()
    set(ROAD)
    open(1439)
    canvas:SetSize(2000, 1000)
    tick()
    assert.near(1000, dots()[1][1], 1e-6)
  end)

  it("caches a map's corners: no corner call again for a map seen before", function()
    load()
    set(ROAD)
    open(1439)
    local n = calls.corner
    assert.is_true(n > 0)
    for _ = 1, 20 do tick() end
    wm:SetMapID(1414); tick()
    assert.equal(n + 2, calls.corner) -- Kalimdor's two corners
    wm:SetMapID(1439); tick()
    wm:SetMapID(1414); tick()
    assert.equal(n + 2, calls.corner)
  end)

  it("a long way on a continent view is drawn to its end, 12 px apart; too many dots widen the spacing", function()
    load()
    set({ { 1900, 1500 }, { -1900, 1500 } }) -- 3800 yd: map y 0.025 to 0.975 on Kalimdor
    open(1414)
    local d = dots()
    assert.near(-(487.5 - 39 * 12), d[1][2], 1e-6) -- whole spacings back from the end
    for _, g in ipairs(gaps()) do assert.near(12, g, 1e-6) end
    assert.is_true(487.5 - -d[#d][2] <= 12)
    view.scale = 10 -- 1.2 units apart would be 396 dots: wider, still to the end
    tick()
    d = dots()
    assert.is_true(#d <= WM.MAX_DOTS and #d > 100)
    assert.is_true(487.5 - -d[#d][2] <= 3)
    assert.same({}, env.errors)
  end)

  it("keeps its pool bounded and reuses it", function()
    load()
    local pts = {}
    for i = 1, 400 do pts[i] = { 900, 1000 + (i % 2) * 400 } end -- a long zigzag
    set(pts)
    open(1439)
    local max = WM.MAX_DOTS
    assert.is_true(max >= 100 and max <= 300)
    assert.is_true(#dots() <= max)
    assert.is_true(textures() <= max)
    wm:SetMapID(1414); tick(); wm:SetMapID(1439); tick()
    assert.is_true(textures() <= max)
    assert.same({}, env.errors)
  end)

  it("no way: nothing shown; clearing the way hides the dots; a new way shows them again", function()
    load()
    open(1439)
    assert.is_nil(ours())
    set(ROAD)
    tick()
    assert.is_true(#dots() > 0)
    clear()
    assert.is_false(ours():IsShown())
    assert.same({}, dots())
    set(ROAD)
    tick()
    assert.is_true(#dots() > 0)
    assert.same({}, env.errors)
  end)

  it("the setting wayMap off: nothing; nil means on; turning it back on draws", function()
    load()
    setting = false
    set(ROAD)
    open(1439)
    assert.is_nil(ours())
    assert.is_false(WM.shows())
    setting = nil
    ns.Settings.set("wayMap", true) -- the change is announced
    tick()
    assert.is_true(WM.shows())
    assert.is_true(#dots() > 0)
    setting = false
    ns.Settings.set("wayMap", false)
    assert.is_false(ours():IsShown())
    assert.same({}, env.errors)
  end)

  it("without C_Map's corner API: nothing, no error; without the world map: no frame, no error", function()
    load()
    env.C_Map.GetWorldPosFromMapPos = nil
    set(ROAD)
    open(1439)
    assert.same({}, dots())
    assert.same({}, env.errors)
    load({ worldMap = false })
    set(ROAD)
    assert.is_nil(ours())
    assert.same({}, env.errors)
  end)

  it("a way on another continent than the shown map's shows nothing", function()
    load()
    set(ROAD)
    way.mapID = 0
    way.version = way.version + 1
    open(1439)
    assert.same({}, dots())
  end)

  it("places its frame after combat, never in it", function()
    load()
    fake.combat(true)
    set(ROAD)
    assert.is_nil(ours())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_table(ours())
    open(1439)
    assert.is_true(#dots() > 0)
  end)
end)
