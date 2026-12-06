-- UI/MapPulse.lua: the pulsing gold ring on the world map (0.8.0 Task 3; spec
-- docs/superpowers/specs/2026-11-30-080-clear-guide-modes-design.md, Goal 3). A click on the
-- Leveling Advisor section (UI/Section.lua) opens the map at a place and rings it until the map
-- closes. The ring is a texture on our own frame under WorldMapFrame:GetCanvas(), like the journey's
-- line (spec/addon/journeymap_spec.lua): no data provider, pin or overlay frame.
local ui = require("spec.helpers.ui")

local FOUR, withDone, vector = ui.FOUR, ui.withDone, ui.vector
local KILL = "Marine Tidehunter"
local GOLD = { 1.0, 0.82, 0.0 }
local RING_PX = 56 -- the ring's size on screen
local GLOW = "GarrLanding-CircleGlow" -- the minimap's pulse glow (Blizzard_Minimap, forever branch)
local PING = "Interface\\Minimap\\UI-Minimap-Ping-Expand" -- the map ping's ring (MapPinPingTemplate)

-- Quest 966 (in the S18 log) with three objectives and points that name them (field 13's 4th
-- element): the kill at 70, 30 and 57, 27 on Darkshore, the crate only in Ashenvale (1440), the
-- tower with no point; one more point names no objective.
local function withPoints(data)
  local q = data.quests[966]
  q[26] = { { 1, 3371, KILL, 10 }, { 2, 777, "Old Crate", 1 }, { 4, 0, "Explore the tower" } }
  q[13] = { { 1439, 70.0, 30.0, 1 }, { 1439, 57.0, 27.0, 1 }, { 1440, 20.0, 20.0, 2 }, { 1439, 30.0, 30.0 } }
end

describe("the map pulse", function()
  local ns, env, fake, out, wm, canvas, registry, view, levels, Pulse

  -- opts: worldMap (default true), noCanvas (WorldMapFrame without GetCanvas), noAnimation (the
  -- regions have no CreateAnimationGroup), atlases, state, patch, chardb. The canvas is 1000 x 500
  -- at scale view.scale; the map's pin level manager gives 3010. OpenWorldMap shows the map at
  -- that map ID, as the client's does (WorldMapMixin:OnShow fires WorldMapOnShow).
  local function load(opts)
    opts = opts or {}
    view = { scale = 1 }
    levels = { asked = {}, level = 3010 }
    function levels:GetValidFrameLevel(t)
      self.asked[#self.asked + 1] = t
      return self.level
    end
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
    local wrap = {
      OpenWorldMap = function(orig)
        return function(mapID)
          orig(mapID)
          local map = env.WorldMapFrame
          if not map then return end
          map:SetMapID(mapID)
          if not map:IsShown() then
            map:Show()
            registry.fire("WorldMapOnShow")
          end
        end
      end,
    }
    if opts.noAnimation then
      wrap.CreateFrame = function(orig)
        return function(...)
          local f = orig(...)
          local create = f.CreateTexture
          rawset(f, "CreateTexture", function(self, ...)
            local t = create(self, ...)
            rawset(t, "CreateAnimationGroup", false)
            return t
          end)
          return f
        end
      end
    end
    if opts.worldMap ~= false and not opts.noCanvas then
      wrap.WorldMapFrame = function(map)
        canvas = map._new("Frame", nil, map)
        canvas:SetSize(1000, 500)
        map.GetCanvas = function() return canvas end
        map.GetCanvasScale = function() return view.scale end
        map.GetPinFrameLevelsManager = function() return levels end
        return map
      end
    end
    ns, env, fake, out = ui.load({ state = opts.state or "S18", patch = opts.patch, worldMap = opts.worldMap ~= false,
      wrap = wrap, atlases = opts.atlases, chardb = opts.chardb or { settings = { guide = false } },
      globals = { EventRegistry = registry } })
    fake.flush()
    wm = env.WorldMapFrame
    if wm then wm.shown = false end
    Pulse = ns.UI.MapPulse
  end

  -- Our frame: the one under the canvas with the ring (a running journey's line has a frame there
  -- too, with no texture).
  local function ours()
    if not canvas then return nil end
    for _, c in ipairs({ canvas:GetChildren() }) do
      if c:GetRegions() then return c end
    end
    return nil
  end

  local function ring()
    local f = ours()
    return f and (f:GetRegions())
  end

  local function pulse()
    local r = ring()
    return r and (r:GetAnimationGroups())
  end

  -- A frame of the client: OnUpdate runs only while it is visible (the map open, our frame shown).
  local function tick(dt)
    local f = ours()
    if f and f:IsVisible() then
      local fn = f:GetScript("OnUpdate")
      if fn then fn(f, dt or 0.02) end
    end
  end

  -- The map closes: WorldMapMixin:OnHide fires WorldMapOnHide.
  local function close()
    wm:Hide()
    registry.fire("WorldMapOnHide")
  end

  -- The ring's centre on our frame (canvas units from its top left) and its size.
  local function spot()
    local r = ring()
    local point, rel, relPoint, x, y = r:GetPoint(1)
    assert.equal("CENTER", point)
    assert.equal(ours(), rel)
    assert.equal("TOPLEFT", relPoint)
    return { x, y, r:GetWidth(), r:GetHeight() }
  end

  local function near(expected, got)
    for i = 1, #expected do assert.near(expected[i], got[i], 1e-6, "value " .. i) end
  end

  local function shownRing()
    local f, r = ours(), ring()
    return f ~= nil and f:IsVisible() and r ~= nil and r:IsShown()
  end

  it("show opens the map there and rings the spot, on our own frame under the canvas with the mouse off", function()
    load()
    assert.is_nil(ours()) -- nothing under the map until a place is shown
    Pulse.show(1439, 40, 60)
    assert.same({ 1439 }, fake.openedMaps)
    assert.equal(1439, wm:GetMapID())
    assert.is_true(wm:IsShown())
    local f = ours()
    assert.is_table(f)
    assert.equal(canvas, f:GetParent())
    assert.equal(canvas, f.allPoints)
    assert.is_false(f.mouse)
    assert.is_nil(f:GetScript("OnMouseUp"))
    assert.is_nil(f:GetScript("OnClick"))
    -- at the map's own level for a ping (Blizzard's MapPinPingTemplate uses it)
    for _, t in ipairs(levels.asked) do assert.equal("PIN_FRAME_LEVEL_QUEST_PING", t) end
    assert.equal(3010, f:GetFrameLevel())
    -- 40, 60 on a 1000 x 500 canvas
    assert.is_true(shownRing())
    near({ 400, -300, RING_PX, RING_PX }, spot())
    assert.same({}, env.errors)
  end)

  it("the ring: the minimap's gold pulse glow when the client has it, else the map ping's ring in gold", function()
    load({ atlases = { GLOW } })
    Pulse.show(1439, 40, 60)
    local r = ring()
    assert.equal(GLOW, r:GetAtlas())
    assert.equal("OVERLAY", (r:GetDrawLayer()))
    assert.equal("ADD", r:GetBlendMode())
    load()
    Pulse.show(1439, 40, 60)
    r = ring()
    assert.equal(PING, r:GetTexture())
    assert.same({ GOLD[1], GOLD[2], GOLD[3] }, { r.vertex[1], r.vertex[2], r.vertex[3] })
    assert.equal("ADD", r:GetBlendMode())
    assert.same({}, env.errors)
  end)

  it("pulses: a looping scale and alpha animation that plays while the ring shows", function()
    load()
    Pulse.show(1439, 40, 60)
    local g = pulse()
    assert.is_table(g)
    assert.equal("BOUNCE", g:GetLooping())
    assert.is_true(g:IsPlaying())
    local kinds = {}
    for _, a in ipairs({ g:GetAnimations() }) do
      kinds[a.kind] = a
      assert.is_number(a.set.SetDuration[1])
    end
    assert.same({ 0.8, 0.8 }, kinds.Scale.set.SetScaleFrom)
    assert.same({ 1.2, 1.2 }, kinds.Scale.set.SetScaleTo)
    assert.same({ 1 }, kinds.Alpha.set.SetFromAlpha)
    assert.same({ 0.45 }, kinds.Alpha.set.SetToAlpha)
    -- one group for good: a second show plays it again
    close()
    Pulse.show(1439, 10, 10)
    assert.equal(g, pulse())
    assert.equal(1, select("#", ring():GetAnimationGroups()))
    assert.is_true(g:IsPlaying())
    assert.same({}, env.errors)
  end)

  it("keeps its spot and its size on screen through a zoom, a resize and a pan", function()
    load()
    Pulse.show(1439, 40, 60)
    view.scale = 2 -- zoomed in: half the canvas units for the same pixels
    tick()
    near({ 400, -300, RING_PX / 2, RING_PX / 2 }, spot())
    canvas:SetSize(2000, 1000) -- maximized
    tick()
    near({ 800, -600, RING_PX / 2, RING_PX / 2 }, spot())
    -- a pan moves the canvas: our frame is all on it, so nothing is laid out again
    local sets = 0
    local set = ring().SetPoint
    rawset(ring(), "SetPoint", function(...) sets = sets + 1; return set(...) end)
    tick(1)
    tick(1)
    assert.equal(0, sets)
    assert.same({}, env.errors)
  end)

  it("reads its frame level again for a new spot or map, never on every frame", function()
    load()
    Pulse.show(1439, 40, 60)
    local f, asked = ours(), #levels.asked
    tick()
    tick()
    view.scale = 2
    tick()
    assert.equal(asked, #levels.asked)
    levels.level = 3020 -- a level registered later shifts the map's levels
    wm:SetMapID(1414)
    tick()
    assert.equal(asked + 1, #levels.asked)
    assert.equal(3020, f:GetFrameLevel())
    levels.level = 3030
    Pulse.show(1414, 10, 10)
    assert.equal(3030, f:GetFrameLevel())
    assert.same({}, env.errors)
  end)

  it("shows on the clicked map and on its continent; another map hides it until the clicked one is back", function()
    load()
    Pulse.show(1439, 50, 50)
    wm:SetMapID(1414) -- Kalimdor: Darkshore's rect there is 0.38-0.52 x 0.12-0.33
    tick()
    assert.is_true(shownRing())
    near({ 450, -112.5 }, spot())
    wm:SetMapID(1432) -- Loch Modan: not where the spot is
    tick()
    assert.is_false(shownRing())
    wm:SetMapID(1440) -- Ashenvale, Darkshore's neighbour on Kalimdor: not a zone it lies in
    tick()
    assert.is_false(shownRing())
    wm:SetMapID(1439)
    tick()
    assert.is_true(shownRing())
    near({ 500, -250 }, spot())
    assert.same({}, env.errors)
  end)

  it("a new show moves the ring; the map closing takes it away and nothing runs after", function()
    load()
    Pulse.show(1439, 40, 60)
    Pulse.show(1440, 20, 10)
    assert.same({ 1439, 1440 }, fake.openedMaps)
    assert.equal(1440, wm:GetMapID())
    near({ 200, -50 }, spot())
    assert.equal(1, select("#", canvas:GetChildren())) -- one frame, one ring
    close()
    local f = ours()
    assert.is_false(f:IsShown()) -- hidden: the client runs no OnUpdate for it
    assert.is_false(pulse():IsPlaying())
    -- opening the map again shows no ring
    wm:SetMapID(1440)
    wm:Show()
    registry.fire("WorldMapOnShow")
    tick()
    assert.is_false(shownRing())
    assert.same({}, env.errors)
  end)

  it("a map that does not open (no such map, a client that refuses) leaves no ring for later", function()
    load()
    env.OpenWorldMap = function() end
    Pulse.show(1439, 40, 60)
    assert.is_false(wm:IsShown())
    wm:SetMapID(1439)
    wm:Show()
    tick()
    assert.is_false(shownRing())
    assert.same({}, env.errors)
  end)

  it("in combat the map opens after the fight, and the ring with it", function()
    load()
    fake.combat(true)
    Pulse.show(1439, 40, 60)
    assert.same({}, fake.openedMaps)
    assert.is_nil(ours()) -- nothing is placed under the map in combat
    assert.is_true(ui.said(out, "The map opens after the fight."))
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same({ 1439 }, fake.openedMaps)
    assert.is_true(shownRing())
    near({ 400, -300 }, spot())
    -- placed before: a show in combat moves the ring now, the map opens after the fight
    close()
    fake.combat(true)
    Pulse.show(1439, 10, 20)
    assert.is_false(wm:IsShown())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_true(shownRing())
    near({ 100, -100 }, spot())
    -- the map open in combat: the ring moves at once where the shown map has the spot
    fake.combat(true)
    local opened = #fake.openedMaps
    Pulse.show(1439, 20, 20)
    tick()
    near({ 200, -100 }, spot())
    assert.equal(opened, #fake.openedMaps) -- the map itself waits for the end of the fight
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    near({ 200, -100 }, spot())
    assert.same({}, env.errors)
  end)

  it("a map closed in combat keeps a ring that waits for the end of the fight", function()
    load()
    Pulse.show(1439, 10, 10) -- our frame is placed, and listens for the map closing
    fake.combat(true)
    Pulse.show(1439, 40, 60)
    close()
    assert.is_false(shownRing())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_true(wm:IsShown())
    assert.is_true(shownRing())
    near({ 400, -300 }, spot())
    assert.same({}, env.errors)
  end)

  describe("fail-soft", function()
    it("without AnimationGroup the ring holds still, with no error", function()
      load({ noAnimation = true })
      Pulse.show(1439, 40, 60)
      assert.is_true(shownRing())
      assert.is_nil(pulse())
      close()
      assert.is_false(ours():IsShown())
      assert.same({}, env.errors)
    end)

    it("with no world map, or one without a canvas, the map is asked for and nothing errors", function()
      load({ worldMap = false })
      Pulse.show(1439, 40, 60)
      assert.same({ 1439 }, fake.openedMaps)
      assert.same({}, env.errors)
      load({ noCanvas = true })
      Pulse.show(1439, 40, 60)
      assert.same({ 1439 }, fake.openedMaps)
      assert.is_true(wm:IsShown())
      assert.same({}, env.errors)
    end)

    it("a place without a map or numbers shows nothing", function()
      load()
      Pulse.show(nil, 40, 60)
      Pulse.show(1439, nil, 60)
      Pulse.show(1439, "40", 60)
      assert.same({}, fake.openedMaps)
      assert.is_nil(ours())
      assert.same({}, env.errors)
    end)

    it("an error in the first layout is reported once and takes the ring away; the click goes on", function()
      load()
      Pulse.show(1439, 10, 10)
      close()
      local mapPoint = ns.Geo.mapPoint
      ns.Geo.mapPoint = function() error("no point") end
      assert.has_no.errors(function() Pulse.show(1439, 40, 60) end)
      assert.equal(1, #env.errors)
      assert.is_false(ours():IsShown())
      assert.is_false(pulse():IsPlaying())
      ns.Geo.mapPoint = mapPoint
      Pulse.show(1439, 40, 60)
      assert.is_true(shownRing())
      assert.is_true(pulse():IsPlaying())
      assert.equal(1, #env.errors)
    end)

    it("an unreadable (secret) map ID or canvas size draws nothing, with no error", function()
      load()
      Pulse.show(1439, 40, 60)
      wm.GetMapID = function() return fake.SECRET end
      tick()
      assert.is_false(shownRing())
      wm.GetMapID = function() return 1439 end
      canvas.GetWidth = function() return fake.SECRET end
      tick()
      assert.is_false(shownRing())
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
      Pulse.show(1439, 40, 60)
      view.scale = 2
      tick()
      close()
      assert.equal(0, adds.n)
      assert.equal(0, acquires.n)
      assert.equal(providers, #wm.providers)
      assert.equal(pins, #wm.pins)
      assert.same(scripts, wm.scripts)
      assert.same({}, canvas.calls)
      assert.same({}, canvas.scripts)
      assert.same({ ours() }, { canvas:GetChildren() })
    end)
  end)

  ---------------------------------------------------------------------------
  -- The Leveling Advisor section's click.
  ---------------------------------------------------------------------------
  describe("a click on the Leveling Advisor section", function()
    local function leftClick(w) w:GetScript("OnMouseUp")(w, "LeftButton") end

    -- Our waypoint for 966's objectives at 56, 26 on Darkshore, 3 kills in the log.
    local function killWaypoint()
      fake.setLog(966, { complete = false, objectives = { { text = KILL .. " slain: 3/10", type = "monster",
        finished = false, numFulfilled = 3, numRequired = 10 } } })
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective" } } } }, { quiet = true }))
      fake.flush()
    end

    it("rings the place on the right map: the title the step's, an objective line its own, else the step's", function()
      load({ patch = withPoints })
      killWaypoint()
      local f = ns.UI.Section.frame
      local wp = fake.userWaypoint
      local task = ns.MapPins.task()
      leftClick(f.block) -- the title: the step's place
      assert.equal(1439, wm:GetMapID())
      near({ 560, -130 }, spot())
      assert.equal("Kill " .. KILL, f.lines[1].text:GetText())
      leftClick(f.lines[1]) -- the kill's point nearest the step (57, 27), not its first (70, 30)
      near({ 570, -135 }, spot())
      assert.equal("Look for Old Crate", f.lines[2].text:GetText())
      leftClick(f.lines[2]) -- the crate's own point, in Ashenvale
      assert.equal(1440, wm:GetMapID())
      near({ 200, -100 }, spot())
      assert.equal("Explore the tower", f.lines[3].text:GetText())
      leftClick(f.lines[3]) -- no point of its own: the step's place
      assert.equal(1439, wm:GetMapID())
      near({ 560, -130 }, spot())
      assert.same({ 1439, 1439, 1440, 1439 }, fake.openedMaps)
      -- the waypoint and its task stay
      assert.equal(wp, fake.userWaypoint)
      assert.equal(task, ns.MapPins.task())
      close()
      assert.is_false(shownRing())
      assert.same({}, env.errors)
    end)

    it("a \"Next:\" line rings its step: the guide's route and a Turn-in journey's stops", function()
      -- the guide on: 4763's pickup (the optimizer's step 1, 0.9.0 Task 2f), then Either Way at
      -- 40, 40 and 4763's objectives at 52.5, 33.4
      load({ chardb = {} })
      local f = ns.UI.Section.frame
      assert.equal("2. Darkshore (40.0, 40.0)", f.next[1]:GetText())
      leftClick(f.nextHits[1])
      near({ 400, -200 }, spot())
      leftClick(f.nextHits[2])
      near({ 525, -167 }, spot())
      -- a journey: Gelkak Gyromast first, then Marine Tidehunter at 37, 44 and the boat at 32, 44
      load({ state = withDone(FOUR), chardb = {} })
      env.C_Map.GetBestMapForUnit = function() return 1439 end
      env.C_Map.GetPlayerMapPosition = function(m) if m == 1439 then return vector(0.38, 0.41) end end
      env.UnitOnTaxi = function() return false end
      assert.is_true(ns.UI.Journey.start())
      fake.flush()
      f = ns.UI.Section.frame
      leftClick(f.nextHits[1])
      near({ 370, -220 }, spot())
      leftClick(f.nextHits[2])
      near({ 320, -220 }, spot())
      assert.equal(1439, wm:GetMapID())
      assert.same({}, env.errors)
    end)
  end)

  -- An update applied with a /reload only leaves the file new in 0.8.0 unloaded: the section's
  -- click still opens the map there.
  it("an update loaded without UI/MapPulse.lua: a click on the section opens the map, with no error", function()
    ui.withoutFiles({ "UI/MapPulse.lua" }, load)
    assert.is_nil(ns.UI.MapPulse)
    fake.setLog(966, { complete = false })
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
      task = { actions = { { 966, "objective" } } } }, { quiet = true }))
    fake.flush()
    local block = ns.UI.Section.frame.block
    block:GetScript("OnMouseUp")(block, "LeftButton")
    assert.same({ 1439 }, fake.openedMaps)
    assert.is_nil(ours())
    assert.same({}, env.errors)
  end)
end)
