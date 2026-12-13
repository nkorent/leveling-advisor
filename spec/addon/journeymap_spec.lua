-- UI/JourneyMap.lua: the Turn-in journey's line on the world map (0.7.0 Task 7; spec
-- docs/superpowers/specs/2026-11-29-turnin-journey-design.md, Goal 6). JourneyMap.points is the
-- pure part: the journey's points on the shown map (0-1), with a gap where the line breaks. The
-- line itself is Line regions on our own frame under WorldMapFrame:GetCanvas(): no data
-- provider, no pin, no overlay frame (the 0.7.0 global constraints).
local ui = require("spec.helpers.ui")

-- Four 0-1 decimals: the points' arithmetic is not exact.
local function r4(v) return math.floor(v * 1e4 + 0.5) / 1e4 end

-- pts as { { nx, ny, gap } } rounded, for assert.same.
local function shape(pts)
  local out = {}
  for i, p in ipairs(pts) do out[i] = { r4(p[1]), r4(p[2]), p.gap == true } end
  return out
end

---------------------------------------------------------------------------
-- The points.
---------------------------------------------------------------------------
describe("JourneyMap.points", function()
  local JM
  setup(function()
    local ns = ui.load({ noData = true })
    JM = ns.UI.JourneyMap
  end)

  -- Continent 100 holds zone 10 (its top-left quarter) and zone 11 (its bottom-right quarter);
  -- continent 200 is zone 20 alone; 2548 (Riverglades) has no continent.
  local ZONES = {
    [10] = { continent = 100, rect = { 0, 0.5, 0, 0.5 } },
    [11] = { continent = 100, rect = { 0.5, 1, 0.5, 1 } },
    [20] = { continent = 200, rect = { 0, 1, 0, 1 } },
    [2548] = { rect = { 0.4, 0.5, 0.4, 0.5 } },
  }
  -- Durotar (1411), Orgrimmar (1454, a capital) and the Barrens (1413) with their real rects on
  -- Kalimdor (1414): the Barrens' rect reaches over Durotar's, half of Orgrimmar's lies north of it.
  ZONES[1411] = { continent = 1414, rect = { 0.5170977711677551, 0.6607805490493774, 0.4480282664299011, 0.5917111039161682 } }
  ZONES[1454] = { continent = 1414, kind = "city",
    rect = { 0.5637855529785156, 0.6018999814987183, 0.4290521740913391, 0.4671807289123535 } }
  ZONES[1413] = { continent = 1414, rect = { 0.3924934267997742, 0.6678571701049805, 0.456010639667511, 0.7314027547836304 } }
  ZONES[1412] = { continent = 1414, rect = { 0.3963996767997742, 0.5636333227157593, 0.5108683109283447, 0.6780736446380615 } }
  local db = {}
  function db:zone(id) return ZONES[id] end
  function db:continent(id) return (id == 100 or id == 200) and {} or nil end

  local function turnin(m, x, y) return { kind = "turnin", mapID = m, x = x, y = y, quests = { 1 } } end
  local function ride(kind, m, x, y, am, ax, ay)
    return { kind = kind, mapID = m, x = x, y = y, to = am, arrive = { mapID = am, x = ax, y = ay } }
  end
  local player = { mapID = 10, x = 10, y = 20 }

  it("on a zone map: the player, then the steps in that zone in order; a step elsewhere breaks the line", function()
    local steps = { turnin(10, 20, 30), turnin(10, 40, 40), turnin(11, 50, 50), turnin(20, 5, 5), turnin(10, 60, 70) }
    assert.same({
      { 0.1, 0.2, true }, -- the player starts the line
      { 0.2, 0.3, false },
      { 0.4, 0.4, false },
      { 0.6, 0.7, true }, -- after two steps off this map: no segment bridges them
    }, shape(JM.points(10, steps, player, db)))
  end)

  it("on a zone map the player in another zone is left out: the first step there starts the line", function()
    local steps = { turnin(11, 20, 20), turnin(11, 30, 30) }
    assert.same({ { 0.2, 0.2, true }, { 0.3, 0.3, false } }, shape(JM.points(11, steps, player, db)))
  end)

  it("on a continent map: the player and every step on that continent, through the zones' rects", function()
    local steps = { turnin(10, 50, 50), turnin(11, 50, 50), turnin(10, 100, 100) }
    assert.same({
      { 0.05, 0.1, true },
      { 0.25, 0.25, false },
      { 0.75, 0.75, false },
      { 0.5, 0.5, false },
    }, shape(JM.points(100, steps, player, db)))
  end)

  it("the other continent's steps and a zone without a continent are left out, and nothing bridges them", function()
    local steps = { turnin(10, 50, 50), turnin(20, 50, 50), turnin(11, 0, 0), turnin(2548, 50, 50), turnin(11, 100, 100) }
    assert.same({
      { 0.05, 0.1, true },
      { 0.25, 0.25, false },
      { 0.5, 0.5, true }, -- zone 20 is on continent 200
      { 1, 1, true },     -- Riverglades has no continent
    }, shape(JM.points(100, steps, player, db)))
    -- continent 200's own map shows its step alone
    assert.same({ { 0.5, 0.5, true } }, shape(JM.points(200, steps, player, db)))
    -- Riverglades' own map shows its step, by its zone coordinates
    assert.same({ { 0.5, 0.5, true } }, shape(JM.points(2548, steps, player, db)))
  end)

  it("on a zone map a capital inside the zone is on it too (Orgrimmar on Durotar), a neighbour is not", function()
    local org = { mapID = 1454, x = 50, y = 80 }
    local steps = {
      turnin(1454, 50, 70), -- the Valley of Strength
      turnin(1411, 45, 10),
      turnin(1413, 52, 30), -- the Barrens, inside Durotar's rect: not a city, left out
      turnin(1454, 31, 37), -- Grommash Hold: north of Durotar's map, left out
      turnin(1411, 50, 50),
    }
    assert.same({
      { 0.4576, 0.0802, true }, -- the player in Orgrimmar
      { 0.4576, 0.0537, false },
      { 0.45, 0.1, false },
      { 0.5, 0.5, true },
    }, shape(JM.points(1411, steps, org, db)))
    -- Orgrimmar's own map shows its steps by its coordinates: Durotar is not a city
    assert.same({ { 0.5, 0.8, true }, { 0.5, 0.7, false }, { 0.31, 0.37, true } },
      shape(JM.points(1454, steps, org, db)))
    -- a zone the capital is not in shows none of it
    assert.same({}, JM.points(1412, steps, org, db))
  end)

  it("a boat, zeppelin, tram, flight or swim goes from its departure to its landing", function()
    for _, kind in ipairs({ "boat", "zeppelin", "tram", "flight", "swim" }) do
      local steps = { ride(kind, 10, 50, 50, 11, 50, 50), turnin(11, 100, 100) }
      assert.same({
        { 0.05, 0.1, true }, { 0.25, 0.25, false }, { 0.75, 0.75, false }, { 1, 1, false },
      }, shape(JM.points(100, steps, player, db)), kind)
      -- the departure's zone map ends at the departure; the landing's starts the line again
      assert.same({ { 0.1, 0.2, true }, { 0.5, 0.5, false } }, shape(JM.points(10, steps, player, db)), kind)
      assert.same({ { 0.5, 0.5, true }, { 1, 1, false } }, shape(JM.points(11, steps, player, db)), kind)
    end
  end)

  it("a Hearthstone or a portal lands with no line across the land", function()
    for _, kind in ipairs({ "hearth", "portal" }) do
      local steps = { ride(kind, 10, 10, 20, 11, 50, 50), turnin(11, 100, 100) }
      assert.same({
        { 0.05, 0.1, true }, { 0.05, 0.1, false }, { 0.75, 0.75, true }, { 1, 1, false },
      }, shape(JM.points(100, steps, player, db)), kind)
    end
  end)

  it("the player as { mapID, x, y }; without a position or a player the first step starts the line", function()
    local steps = { turnin(10, 20, 30) }
    assert.same({ { 0.1, 0.2, true }, { 0.2, 0.3, false } }, shape(JM.points(10, steps, { 10, 10, 20 }, db)))
    assert.same({ { 0.2, 0.3, true } }, shape(JM.points(10, steps, { mapID = 10 }, db)))
    assert.same({ { 0.2, 0.3, true } }, shape(JM.points(10, steps, nil, db)))
  end)

  it("no map, no steps or no data: nothing, and a zone map needs no data", function()
    assert.same({}, JM.points(nil, { turnin(10, 20, 30) }, player, db))
    assert.same({ { 0.1, 0.2, true } }, shape(JM.points(10, {}, player, db)))
    assert.same({ { 0.1, 0.2, true } }, shape(JM.points(10, nil, player, db)))
    assert.same({ { 0.1, 0.2, true }, { 0.2, 0.3, false } }, shape(JM.points(10, { turnin(10, 20, 30) }, player, nil)))
    assert.same({}, JM.points(100, { turnin(10, 20, 30) }, player, nil))
  end)
end)

---------------------------------------------------------------------------
-- The line on the world map.
---------------------------------------------------------------------------

-- The journey scenario of journey_runtime_spec (ui.FOUR, ui.withDone).
local FOUR, withDone, vector = ui.FOUR, ui.withDone, ui.vector

-- A Line region as the client has it (SimpleLineAPI and the texture methods used): strict, a
-- method it lacks raises.
local Line = {}
Line.__index = Line
function Line:SetThickness(t) self.thickness = t end
function Line:GetThickness() return self.thickness end
function Line:SetStartPoint(point, rel, x, y)
  self.from = { point, rel, x, y }
  self.made.sets = self.made.sets + 1
end
function Line:SetEndPoint(point, rel, x, y) self.to = { point, rel, x, y } end
function Line:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Line:Show() self.shown = true end
function Line:Hide() self.shown = false end
function Line:IsShown() return self.shown end
function Line:SetShown(v) self.shown = v and true or false end

describe("the journey line on the world map", function()
  local ns, env, fake, wm, canvas, made, levels, J
  local view -- the canvas fake's state: scale
  local registry -- EventRegistry: registry.fire(event) runs the callbacks registered for it

  -- opts: worldMap (default true), noCanvas (WorldMapFrame without GetCanvas), createLine
  -- (the frames' CreateLine: false for none, a function, or nil for the Line fake). The canvas
  -- is 1000 x 500 at scale view.scale; the map's pin level manager gives 2006.
  local function load(opts)
    opts = opts or {}
    made = { lines = {}, frames = {}, sets = 0 }
    levels = { asked = {} }
    function levels:GetValidFrameLevel(t)
      self.asked[#self.asked + 1] = t
      return 2006
    end
    view = { scale = 1 }
    canvas = nil
    local callbacks = {}
    registry = {
      RegisterCallback = function(_, event, fn, owner)
        callbacks[event] = callbacks[event] or {}
        table.insert(callbacks[event], { fn, owner })
      end,
      fire = function(event)
        for _, c in ipairs(callbacks[event] or {}) do c[1](c[2]) end
      end,
    }
    local function createLine(self, name, layer, template, sub)
      local l = setmetatable({ owner = self, layer = layer, sub = sub, shown = true, made = made }, Line)
      made.lines[#made.lines + 1] = l
      return l
    end
    local wrap = {
      CreateFrame = function(orig)
        return function(kind, name, parent, template)
          local f = orig(kind, name, parent, template)
          made.frames[#made.frames + 1] = { frame = f, parent = parent }
          if opts.createLine == nil then
            rawset(f, "CreateLine", createLine)
          else
            rawset(f, "CreateLine", opts.createLine)
          end
          return f
        end
      end,
    }
    if opts.worldMap ~= false and not opts.noCanvas then
      wrap.WorldMapFrame = function(map)
        canvas = map._new("Frame", nil, map)
        canvas:SetSize(1000, 500)
        map.GetCanvas = function() return canvas end
        map.GetCanvasScale = function() return view.scale end
        map.GetCanvasZoomPercent = function() return 0 end
        map.GetPinFrameLevelsManager = function() return levels end
        return map
      end
    end
    ns, env, fake = ui.load({ state = withDone(FOUR), worldMap = opts.worldMap ~= false, wrap = wrap,
      globals = { EventRegistry = registry } })
    fake.flush()
    wm = env.WorldMapFrame
    J = ns.UI.Journey
  end

  -- The player's map and position (0-100) as the client reports them.
  local function stand(mapID, x, y)
    env.C_Map.GetBestMapForUnit = function() return mapID end
    env.C_Map.GetPlayerMapPosition = function(m)
      if m == mapID and x then return vector(x / 100, y / 100) end
    end
    env.UnitOnTaxi = function() return false end
  end

  -- Our frame: the one under the canvas.
  local function ours()
    if not canvas then return nil end
    return (canvas:GetChildren())
  end

  -- A frame of the client: OnUpdate runs only while it is visible (the map open, our frame shown).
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

  -- The visible lines of a draw layer as { x1, y1, x2, y2 }, in pool order.
  local function segments(layer)
    local out = {}
    for _, l in ipairs(made.lines) do
      if l.layer == (layer or "ARTWORK") and l.shown and l.owner:IsVisible() then
        local f, t = l.from, l.to
        assert.equal("TOPLEFT", f[1])
        assert.equal(ours(), f[2])
        assert.equal("TOPLEFT", t[1])
        assert.equal(ours(), t[2])
        out[#out + 1] = { f[3], f[4], t[3], t[4] }
      end
    end
    return out
  end

  -- The visible segments of a draw layer (default the gold one) are these (canvas units, to 1e-6).
  local function drawn(expected, layer)
    local got = segments(layer)
    assert.equal(#expected, #got, "segments")
    for i, e in ipairs(expected) do
      for k = 1, 4 do assert.near(e[k], got[i][k], 1e-6, "segment " .. i) end
    end
  end

  local DARKSHORE = { { 380, -205, 550, -124.5 }, { 550, -124.5, 370, -220 }, { 370, -220, 320, -220 } }

  local function start()
    stand(1439, 38, 41)
    assert.is_true(J.start())
  end

  it("while a way to the journey's next stop shows, the line leaves out its first segment; a way elsewhere leaves it whole", function()
    load({ way = true })
    -- Darkshore (1439): (0,0) is world x 1000, y 2000; (1,1) is x 0, y 1000
    env.C_Map.GetWorldPosFromMapPos = function(m, pos)
      if m == 1439 then return 1414, ui.vector(1000 - 1000 * pos.y, 2000 - 1000 * pos.x) end
    end
    local listeners, current = {}, nil
    ns.Way = {
      current = function() return current end,
      onChange = function(fn) listeners[#listeners + 1] = fn end,
      progressed = function() end,
    }
    ns.UI.WayMap.hook()
    local function announce() for _, fn in ipairs(listeners) do fn() end end
    local function wayTo(tx, ty, version)
      current = { version = version, mapID = 1414, n = 1, first = 1, x = {}, y = {}, tx = tx, ty = ty }
      announce()
      tick()
    end
    start()
    open(1439)
    drawn(DARKSHORE) -- no way yet
    local stop = J.steps(1)[1] -- the next stop, as a map point (0-100)
    local sx, sy = 1000 - 10 * stop.y, 2000 - 10 * stop.x
    wayTo(sx + 2, sy - 3, 1) -- within a few yards of the stop
    drawn({ DARKSHORE[2], DARKSHORE[3] }) -- the line starts at the first stop
    stand(1439, 40, 41)
    tick(0.3) -- a move changes nothing while the way shows
    drawn({ DARKSHORE[2], DARKSHORE[3] })
    wayTo(sx + 100, sy, 2) -- a way to something else: the line is whole
    drawn({ { 400, -205, 550, -124.5 }, DARKSHORE[2], DARKSHORE[3] })
    wayTo(sx, sy, 3)
    drawn({ DARKSHORE[2], DARKSHORE[3] })
    current = nil
    announce()
    tick()
    drawn({ { 400, -205, 550, -124.5 }, DARKSHORE[2], DARKSHORE[3] }) -- the way's end: the player's point is back
    ns.Settings.set("wayMap", false)
    wayTo(sx, sy, 4)
    drawn({ { 400, -205, 550, -124.5 }, DARKSHORE[2], DARKSHORE[3] }) -- the setting off: the full line
    assert.same({}, env.errors)
  end)

  it("is our own frame under the canvas: made with no parent, all points on the canvas, the mouse off", function()
    load()
    assert.is_nil(ours()) -- nothing under the map until a journey runs
    start()
    local f = ours()
    assert.is_table(f)
    local rec
    for _, m in ipairs(made.frames) do
      if m.frame == f then rec = m end
    end
    assert.is_nil(rec.parent)
    assert.equal(canvas, f:GetParent())
    assert.equal(canvas, f.allPoints)
    assert.is_false(f.mouse)
    assert.equal(2006, f:GetFrameLevel())
    assert.same({ "PIN_FRAME_LEVEL_QUEST_BLOB" }, { levels.asked[1] })
    assert.is_nil(f:GetScript("OnClick"))
    assert.is_nil(f:GetScript("OnMouseDown"))
    assert.same({}, env.errors)
  end)

  it("with no journey, no lines are shown", function()
    load()
    stand(1439, 38, 41)
    open(1439)
    tick(1)
    assert.same({}, segments())
    assert.equal(0, #made.lines)
    assert.same({}, env.errors)
  end)

  it("draws the journey on a zone map: gold over a darker, wider underline, in canvas units", function()
    load()
    start()
    open(1439)
    drawn(DARKSHORE, "ARTWORK")
    drawn(DARKSHORE, "BORDER")
    for _, l in ipairs(made.lines) do
      if l.layer == "ARTWORK" then
        assert.equal(3, l.thickness)
        assert.same({ 1.0, 0.82, 0.0, 0.9 }, l.color)
      else
        assert.equal("BORDER", l.layer)
        assert.equal(5, l.thickness)
        assert.is_true(l.color[1] < 0.2 and l.color[4] < 1)
      end
    end
    assert.same({}, env.errors)
  end)

  it("the map ID changing redraws: the landing's zone, then the continent", function()
    load()
    start()
    open(1439)
    wm:SetMapID(1432) -- Loch Modan: the boat's landing, then 1081's turn-in
    tick()
    drawn({ { 500, -250, 350, -235 } })
    wm:SetMapID(1414) -- Kalimdor: Darkshore's rect is 0.38-0.52 x 0.12-0.33
    tick()
    drawn({ { 433.2, -103.05, 457, -86.145 }, { 457, -86.145, 431.8, -106.2 }, { 431.8, -106.2, 424.8, -106.2 } })
    wm:SetMapID(1415) -- the Eastern Kingdoms: Loch Modan's rect is 0.55-0.62 x 0.55-0.63
    tick()
    drawn({ { 585, -295, 574.5, -293.8 } })
    wm:SetMapID(1440) -- Ashenvale: no step there
    tick()
    assert.same({}, segments())
    assert.same({}, env.errors)
  end)

  it("a zoom keeps the line's width on screen and leaves out a segment shorter than 4 px", function()
    load()
    start()
    open(1414)
    assert.equal(3, #segments())
    view.scale = 2
    tick()
    assert.equal(3, #segments())
    for _, l in ipairs(made.lines) do
      if l.shown then assert.equal(l.layer == "ARTWORK" and 1.5 or 2.5, l.thickness) end
    end
    view.scale = 0.5 -- the dock is 7 canvas units from Marine Tidehunter: 3.5 px
    tick()
    drawn({ { 433.2, -103.05, 457, -86.145 }, { 457, -86.145, 431.8, -106.2 } })
    assert.same({}, env.errors)
  end)

  it("the canvas size changing redraws", function()
    load()
    start()
    open(1432)
    canvas:SetSize(2000, 1000)
    tick()
    drawn({ { 1000, -500, 700, -470 } })
  end)

  it("reads the player's spot every quarter second, once per move; a move on the map moves the start alone", function()
    load()
    start()
    open(1439) -- the draw reads the spot
    local reads = ui.spy(ns.TravelMemory, "playerSpot")
    local steps = ui.spy(J, "steps")
    local sets = made.sets
    stand(1439, 40, 41)
    tick(0.2)
    assert.equal(0, reads.n) -- not read again yet
    assert.equal(sets, made.sets)
    tick(0.1)
    assert.equal(1, reads.n)
    assert.equal(0, steps.n) -- the steps' points stay
    drawn({ { 400, -205, 550, -124.5 }, DARKSHORE[2], DARKSHORE[3] })
    sets = made.sets
    for _ = 1, 50 do tick(0.02) end
    assert.equal(sets, made.sets)
    assert.equal(0, steps.n)
    assert.same({}, env.errors)
  end)

  it("a move off the shown map rebuilds nothing; leaving or coming onto it moves the line's start", function()
    load()
    start()
    open(1439)
    local steps = ui.spy(J, "steps")
    stand(1440, 50, 50) -- Ashenvale: off the Darkshore map
    tick(0.3)
    assert.equal(1, steps.n)
    drawn({ DARKSHORE[2], DARKSHORE[3] })
    local sets = made.sets
    stand(1440, 60, 50)
    tick(0.3)
    assert.equal(1, steps.n)
    assert.equal(sets, made.sets)
    stand(1439, 38, 41)
    tick(0.3)
    assert.equal(2, steps.n)
    drawn(DARKSHORE)
    assert.same({}, env.errors)
  end)

  it("the line starts at the player's spot as soon as the map opens", function()
    load()
    start()
    open(1439)
    wm:Hide()
    stand(1439, 40, 41)
    wm:Show()
    registry.fire("WorldMapOnShow") -- WorldMapMixin:OnShow's last line
    tick(0.02)
    drawn({ { 400, -205, 550, -124.5 }, DARKSHORE[2], DARKSHORE[3] })
    assert.same({}, env.errors)
  end)

  it("follows the journey: a turn-in shortens the line, also while the map is closed", function()
    load()
    start()
    open(1439)
    ns.Events.dispatch("QUEST_TURNED_IN", 965, 100, 0)
    ns.Events.dispatch("QUEST_TURNED_IN", 966, 100, 0)
    tick()
    drawn({ { 380, -205, 370, -220 }, { 370, -220, 320, -220 } })
    wm:Hide()
    ns.Events.dispatch("QUEST_TURNED_IN", 4730, 100, 0)
    local sets = made.sets
    tick()
    assert.equal(sets, made.sets) -- closed: no work
    wm:Show()
    tick()
    drawn({ { 380, -205, 320, -220 } })
    assert.same({}, env.errors)
  end)

  it("the journey's end hides the line; a new journey shows it again", function()
    load()
    start()
    open(1439)
    J.stop("manual")
    assert.is_false(ours():IsShown())
    assert.same({}, segments())
    start()
    tick()
    drawn(DARKSHORE)
    assert.same({}, env.errors)
  end)

  it("keeps its pool of lines bounded and reuses it", function()
    load()
    start()
    open(1439)
    local many = {}
    for i = 1, 400 do
      local far = i % 2 == 0
      many[i] = { kind = "turnin", mapID = 1439, x = far and 90 or 10, y = far and 90 or 10, quests = { 965 } }
    end
    J.steps = function() return many end
    wm:SetMapID(1432)
    tick()
    wm:SetMapID(1439)
    tick()
    local max = ns.UI.JourneyMap.MAX_SEGMENTS
    assert.is_true(max >= 64 and max <= 256)
    assert.equal(max, #segments())
    assert.equal(2 * max, #made.lines)
    wm:SetMapID(1414)
    tick()
    wm:SetMapID(1439)
    tick()
    assert.equal(2 * max, #made.lines)
    assert.same({}, env.errors)
  end)

  it("places its frame after combat, never in it", function()
    load()
    fake.combat(true)
    start()
    assert.is_nil(ours())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_table(ours())
    open(1439)
    drawn(DARKSHORE)
    assert.same({}, env.errors)
  end)

  describe("fail-soft", function()
    it("without CreateLine nothing goes under the map and nothing errors", function()
      load({ createLine = false })
      start()
      open(1439)
      tick(1)
      assert.is_nil(ours())
      assert.equal(0, #made.lines)
      assert.is_true(J.active())
      assert.same({}, env.errors)
    end)

    it("a CreateLine that gives nothing or raises draws nothing, with no error", function()
      for _, fn in ipairs({ function() return nil end, function() error("no lines") end }) do
        load({ createLine = fn })
        start()
        open(1439)
        tick(1)
        assert.same({}, segments())
        assert.same({}, env.errors)
      end
    end)

    it("a journey started before the world map loads is drawn once Blizzard_WorldMap loads", function()
      load()
      local map = env.WorldMapFrame
      env.WorldMapFrame = nil
      start()
      assert.is_nil(ours())
      env.WorldMapFrame = map
      ns.Events.dispatch("ADDON_LOADED", "Blizzard_WorldMap")
      assert.is_table(ours())
      open(1439)
      drawn(DARKSHORE)
      ns.Events.dispatch("ADDON_LOADED", "Blizzard_WorldMap")
      assert.equal(1, select("#", canvas:GetChildren())) -- placed once
      assert.same({}, env.errors)
    end)

    it("with no world map, or one without a canvas, nothing is drawn and nothing errors", function()
      load({ worldMap = false })
      start()
      J.stop("manual")
      start()
      assert.same({}, env.errors)
      load({ noCanvas = true })
      start()
      wm:SetMapID(1439)
      wm:Show()
      assert.equal(0, #made.lines)
      assert.same({}, env.errors)
    end)
  end)

  -- 1.13.0 (the owner, 2026-12-13: "jel mi mozes moj put na mapi isto oznaciti brojevima na
  -- mjestima gdje moram ici i kako moram ici"): the guide's route on the map.
  describe("the guide's route", function()
    -- The visible number badges: our frame's children, as { text, x, y, scale }.
    local function badges()
      local out = {}
      for _, b in ipairs({ ours():GetChildren() }) do
        if b.number and b:IsVisible() then
          local _, _, _, x, y = b:GetPoint(1)
          out[#out + 1] = { b.number:GetText(), x, y, b.scale }
        end
      end
      return out
    end
    local function openMap(mapID)
      wm:SetMapID(mapID)
      wm:Show()
      registry.fire("WorldMapOnShow")
      tick()
    end

    it("with the map open and the guide leading: a line through the current step and the next ones, each numbered", function()
      load()
      stand(1439, 38, 41)
      ns.Advisor.compute()
      fake.flush()
      assert.is_nil(ours()) -- the map closed: nothing is read or drawn
      openMap(1439)
      local stops = ns.UI.JourneyMap.routeStops()
      assert.is_true(#stops >= 3)
      assert.equal(1, stops[1].number)
      local t = ns.UI.Guide.target()
      assert.same({ t.mapID, t.x, t.y }, { stops[1].mapID, stops[1].x, stops[1].y })
      assert.equal(2, stops[2].number)
      -- the line: from the player to stop 1, then on through the stops (those at one spot make no segment)
      local segs = segments()
      assert.is_true(#segs >= 2)
      assert.same({ 380, -205 }, { segs[1][1], segs[1][2] })
      assert.near(stops[1].x * 10, segs[1][3], 1e-6)
      assert.near(-stops[1].y * 5, segs[1][4], 1e-6)
      -- the numbers: every stop's is on a badge, 16 px above its spot; stops at one spot share one
      local seen, shown = {}, badges()
      assert.is_true(#shown >= 2)
      for _, b in ipairs(shown) do
        for n in b[1]:gmatch("%d+") do seen[tonumber(n)] = { b[2], b[3] } end
      end
      for _, s in ipairs(stops) do
        assert.is_table(seen[s.number], "stop " .. s.number)
        assert.near(s.x * 10, seen[s.number][1], 1e-6)
        assert.near(-s.y * 5 + 16, seen[s.number][2], 1e-6)
      end
      -- a zoom keeps a badge's size on screen and its spot on the map
      view.scale = 2
      tick()
      local zoomed = badges()
      assert.equal(0.5, zoomed[1][4])
      assert.near(shown[1][2] * 2, zoomed[1][2], 1e-6)
      assert.same({}, env.errors)
    end)

    it("follows the setting Steps shown, goes with the guide off, and gives way to a Turn-in journey", function()
      load()
      stand(1439, 38, 41)
      ns.Advisor.compute()
      fake.flush()
      openMap(1439)
      ns.Settings.set("sectionSteps", 3)
      tick()
      assert.is_true(#ns.UI.JourneyMap.routeStops() <= 4)
      ns.Settings.set("guide", false)
      tick()
      assert.is_nil(ns.UI.JourneyMap.routeStops())
      assert.same({}, segments())
      assert.same({}, badges())
      ns.Settings.set("guide", true)
      fake.flush()
      tick()
      assert.is_true(#badges() > 0)
      -- a journey's line has no numbers
      assert.is_true(J.start())
      tick()
      assert.same({}, badges())
      assert.is_true(#segments() > 0)
      -- the map closes: the route is not read at a new result
      J.stop("manual")
      wm:Hide()
      registry.fire("WorldMapOnHide")
      local reads = ui.spy(ns.UI.Section, "guideNext")
      ns.Advisor.compute()
      fake.flush()
      assert.equal(0, reads.n)
      assert.same({}, env.errors)
    end)
  end)

  describe("the world map stays untouched", function()
    it("adds no data provider, pin or overlay, and writes nothing to the map's frames", function()
      load()
      wm:SetMapID(1439)
      wm:Show()
      local providers, pins = #wm.providers, #wm.pins
      local scripts = {}
      for k, v in pairs(wm.scripts) do scripts[k] = v end
      local adds = ui.spy(wm, "AddDataProvider")
      local acquires = ui.spy(wm, "AcquirePin")
      start()
      local before = acquires.n -- the guide's own pins
      tick()
      view.scale = 2
      tick()
      assert.equal(before, acquires.n) -- the line acquires nothing
      assert.is_true(#segments() > 0)
      J.stop("manual")
      assert.equal(0, adds.n)
      assert.equal(providers, #wm.providers)
      assert.is_true(#wm.pins >= pins)
      for _, p in ipairs(wm.pins) do assert.is_not.equal(ours(), p) end
      assert.same(scripts, wm.scripts)
      assert.same({}, canvas.calls)
      assert.same({}, canvas.scripts)
      assert.same({ ours() }, { canvas:GetChildren() })
    end)
  end)
end)
