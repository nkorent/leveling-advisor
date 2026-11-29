-- The map pin's XML wiring (UI/MapPins.xml) and the pins as the shared map canvas fake
-- (spec/helpers/mapcanvas.lua) acquires them from that template, on the strict widget fake.
local ui = require("spec.helpers.ui")
local mapcanvas = require("spec.helpers.mapcanvas")

local XML = "LevelingAdvisor/UI/MapPins.xml"
local TEMPLATE = "LevelingAdvisorMapPinTemplate"

describe("MapPins.xml wiring", function()
  local tpl = mapcanvas.template(XML, TEMPLATE)

  it("declares the pin template: a virtual 16 x 18 Frame with the mouse enabled", function()
    assert.is_truthy(tpl)
    assert.equal("Frame", tpl.frameType)
    assert.is_true(tpl.virtual)
    assert.is_true(tpl.enableMouse)
    assert.same({ 16, 18 }, tpl.size)
  end)

  it("names the mixin global that MapPins.lua defines", function()
    local _, env = ui.load({ noData = true })
    assert.equal("LevelingAdvisorMapPinMixin", tpl.mixin)
    local mx = env[tpl.mixin]
    assert.is_table(mx)
    -- the pin mixin itself, built on MapCanvasPinMixin
    assert.is_function(mx.OnAcquired)
    assert.is_function(mx.LAOnClick)
    assert.equal(env.MapCanvasPinMixin.UseFrameLevelType, mx.UseFrameLevelType)
  end)

  -- The canvas's AcquirePin calls OnLoad and sets the mouse scripts itself, and asserts that
  -- a new pin frame has no OnEnter / OnLeave script (Blizzard_MapCanvas.lua:291-322).
  it("declares no <Scripts>: the canvas gives the pin its OnLoad call and mouse handlers", function()
    local _, env = ui.load({ noData = true })
    local mx = env[tpl.mixin]
    assert.same({}, tpl.scripts)
    for _, m in ipairs({ "OnLoad", "OnClick", "OnMouseEnter", "OnMouseLeave" }) do
      assert.is_function(mx[m], m .. " is not on the mixin")
    end
  end)
end)

describe("map pins on the world map canvas", function()
  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.worldMap = true
    local ns, env, fake, out = ui.load(opts)
    local wm = env.WorldMapFrame
    wm:SetMapID(opts.mapID or 1439)
    wm:Show()
    return ns, env, fake, out, wm
  end

  it("a compute before the world map has a map (never opened) acquires nothing and reports no error", function()
    local ns, env = ui.load({ state = "S18", worldMap = true })
    assert.is_nil(env.WorldMapFrame:GetMapID())
    ns.Advisor.compute()
    assert.same({}, env.WorldMapFrame.pins)
    assert.same({}, env.errors)
  end)

  it("acquires one pin per model entry from the XML template, at the model's place", function()
    local ns, env, _, _, wm = open()
    local model = ns.MapPins.model(1439)
    assert.is_true(#model >= 2)
    assert.equal(#model, #wm.pins)
    for i, pin in ipairs(wm.pins) do
      assert.equal(TEMPLATE, pin.pinTemplate)
      assert.equal("Frame", pin:GetObjectType())
      assert.equal(wm, pin:GetParent())
      assert.same({ model[i].x / 100, model[i].y / 100 }, pin.pos)
      assert.same(model[i], pin.entry)
      assert.same({ 16, 18 }, { pin:GetWidth(), pin:GetHeight() })
    end
    assert.same({}, env.errors)
  end)

  it("draws the shield and the confirmed quest atlas on the strict widgets", function()
    local _, env, _, _, wm = open()
    local pin = wm.pins[1]
    assert.equal("Interface\\AddOns\\LevelingAdvisor\\Media\\PinShield", pin.laShield:GetTexture())
    assert.equal(pin.entry.kind == "turnin" and "QuestTurnin" or "QuestNormal", pin.laGlyph:GetAtlas())
    assert.same({}, env.errors)
  end)

  it("lets right clicks through the pin frame (OnLoad, out of combat)", function()
    local _, _, _, _, wm = open()
    local pass
    for _, c in ipairs(wm.pins[1].calls) do if c[1] == "SetPassThroughButtons" then pass = c end end
    assert.same({ "SetPassThroughButtons", "RightButton" }, pass)
  end)

  it("hover through the pin's OnEnter / OnLeave scripts shows and hides the tooltip", function()
    local _, env, fake, _, wm = open()
    local pin = wm.pins[1]
    pin:GetScript("OnEnter")(pin)
    assert.equal(pin, fake.tooltip.owner)
    assert.equal("Leveling Advisor", fake.tooltip.lines[1][1])
    assert.equal(1.35, pin.laHolder:GetScale())
    pin:GetScript("OnLeave")(pin)
    assert.is_false(fake.tooltip:IsShown())
    assert.equal(1, pin.laHolder:GetScale())
    assert.same({}, env.errors)
  end)

  it("a left click through the canvas's OnMouseUp sets the waypoint once; a right click does not", function()
    local _, env, fake, _, wm = open({ chardb = { settings = { guide = false } } }) -- no guide waypoint
    local pin = wm.pins[1]
    pin:GetScript("OnMouseUp")(pin, "RightButton", true)
    assert.same({}, fake.waypoints)
    pin:GetScript("OnMouseUp")(pin, "LeftButton", true)
    assert.same({ { uiMapID = 1439, x = pin.entry.x / 100, y = pin.entry.y / 100 } }, fake.waypoints)
    assert.is_true(fake.superTracked)
    assert.same({}, env.errors)
  end)

  it("a new map releases the old pins to the pool and reuses their frames", function()
    local _, env, _, _, wm = open()
    local first = wm.pins[1]
    local n = #wm.pins
    wm:SetMapID(1440)
    for _, pin in ipairs(wm.pins) do assert.equal(1440, pin.entry.mapID) end
    wm:SetMapID(1439)
    assert.equal(n, #wm.pins)
    local reused = false
    for _, pin in ipairs(wm.pins) do if pin == first then reused = true end end
    assert.is_true(reused)
    assert.same({}, env.errors)
  end)
end)

-- 0.7.1: "the map pin doesn't show when I open the map; I have to zoom out and zoom in". The
-- canvas's AcquirePin asserts that a NEW pin frame has no OnEnter / OnLeave script of its own
-- (Blizzard_MapCanvas.lua:306-311); the template had both, so every newly made pin frame left
-- AcquirePin with an error, active but hidden and unplaced (no Show, no OnAcquired), until a
-- later refresh took the same frame from the pool again: a map change (right click out, click
-- back in). The first result after a login or /reload arrives with the map open, and its pins
-- all need new frames. The pins also draw on the top layer of the map's pins.
describe("map pins show at once, on the top layer", function()
  -- The pins the map holds as active (EnumeratePinsByTemplate, as on the client).
  local function active(wm)
    local pins = {}
    for pin in wm:EnumeratePinsByTemplate(TEMPLATE) do pins[#pins + 1] = pin end
    return pins
  end

  -- Every active pin is shown and placed at its entry on mapID; their count.
  local function allShown(wm, mapID)
    local pins = active(wm)
    for _, pin in ipairs(pins) do
      assert.is_true(pin:IsShown())
      assert.is_table(pin.entry)
      assert.equal(mapID, pin.entry.mapID)
      assert.same({ pin.entry.x / 100, pin.entry.y / 100 }, pin.pos)
    end
    return #pins
  end

  local function levelOf(wm, t) return wm:GetPinFrameLevelsManager():GetValidFrameLevel(t) end

  it("a result that comes in with the map open (the first after a login or /reload) shows its pins at once", function()
    local ns, env, fake = ui.load({ worldMap = true }) -- no result yet
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    assert.equal(0, #active(wm))
    fake.setState("S18") -- the advisor's result arrives while the map is open
    assert.is_true(#ns.MapPins.model(1439) >= 2)
    assert.equal(#ns.MapPins.model(1439), allShown(wm, 1439))
    assert.same({}, env.errors)
  end)

  -- The fake refreshes once on open; the client refreshes at least twice (SetMapID, then
  -- MapCanvas OnShow), so on the client this case only fails with the old template.
  it("the pins show as the map opens", function()
    local ns, env = ui.load({ state = "S18", worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    assert.equal(#ns.MapPins.model(1439), allShown(wm, 1439))
    assert.same({}, env.errors)
  end)

  it("a map change to a map with more pins shows every one at once", function()
    local ns, env = ui.load({ state = "S18", worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1440)
    wm:Show()
    assert.equal(#ns.MapPins.model(1440), allShown(wm, 1440))
    assert.is_true(#ns.MapPins.model(1439) > #ns.MapPins.model(1440)) -- new frames are needed
    wm:SetMapID(1439)
    assert.equal(#ns.MapPins.model(1439), allShown(wm, 1439))
    assert.same({}, env.errors)
  end)

  it("the pins draw over the game's quest and POI pins, under the waypoint and the player arrow", function()
    local _, env = ui.load({ state = "S18", worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    local pins = active(wm)
    assert.is_true(#pins >= 2)
    for _, pin in ipairs(pins) do
      assert.equal("PIN_FRAME_LEVEL_VEHICLE_BELOW_GROUP_MEMBER", pin.levelType)
      local level = levelOf(wm, pin.levelType)
      for _, below in ipairs({ "AREA_POI", "QUEST_OFFER", "VIGNETTE", "FLIGHT_POINT", "DUNGEON_ENTRANCE",
          "WORLD_QUEST", "BONUS_OBJECTIVE", "ACTIVE_QUEST", "SUPER_TRACKED_CONTENT", "SUPER_TRACKED_QUEST" }) do
        assert.is_true(level > levelOf(wm, "PIN_FRAME_LEVEL_" .. below), below)
      end
      for _, above in ipairs({ "BATTLEFIELD_FLAG", "WAYPOINT_LOCATION", "GROUP_MEMBER", "CORPSE" }) do
        assert.is_true(level < levelOf(wm, "PIN_FRAME_LEVEL_" .. above), above)
      end
    end
    assert.same({}, env.errors)
  end)

  it("takes the next type down when the client lacks the top one", function()
    local cases = {
      { drop = { "VEHICLE_BELOW_GROUP_MEMBER" }, want = "SUPER_TRACKED_QUEST" },
      { drop = { "VEHICLE_BELOW_GROUP_MEMBER", "SUPER_TRACKED_QUEST" }, want = "ACTIVE_QUEST" },
      { drop = { "VEHICLE_BELOW_GROUP_MEMBER", "SUPER_TRACKED_QUEST", "ACTIVE_QUEST" }, want = "AREA_POI" },
    }
    for _, case in ipairs(cases) do
      local _, env = ui.load({ state = "S18", worldMap = true })
      local wm = env.WorldMapFrame
      local defs = wm:GetPinFrameLevelsManager().definitions
      for _, t in ipairs(case.drop) do defs["PIN_FRAME_LEVEL_" .. t] = nil end
      wm:SetMapID(1439)
      wm:Show()
      for _, pin in ipairs(active(wm)) do assert.equal("PIN_FRAME_LEVEL_" .. case.want, pin.levelType) end
      assert.same({}, env.errors)
    end
  end)

  it("keeps the area POI type on a map without a frame-level manager", function()
    local ns, env = ui.load({ state = "S18", worldMap = true })
    local wm = env.WorldMapFrame
    wm.GetPinFrameLevelsManager = nil
    wm:SetMapID(1439)
    wm:Show()
    assert.equal(#ns.MapPins.model(1439), allShown(wm, 1439))
    for _, pin in ipairs(active(wm)) do assert.equal("PIN_FRAME_LEVEL_AREA_POI", pin.levelType) end
    assert.same({}, env.errors)
  end)
end)

-- 0.5.0 (Task 3): Shift+click on a pin whose place is an NPC marks that NPC; the cover
-- (UI/Mark.lua) is up while the mouse is over the pin and Shift is held.
describe("Shift+click marking on the world map pins", function()
  local GREY = 0.62

  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.worldMap = true
    opts.chardb = opts.chardb or { settings = { guide = false } } -- no guide waypoint
    local ns, env, fake, out = ui.load(opts)
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    return ns, env, fake, out, wm, ns.UI.Mark
  end

  -- The pin that lists quest questID.
  local function pinOf(wm, questID)
    for _, pin in ipairs(wm.pins) do
      for _, q in ipairs(pin.entry.quests) do
        if q.id == questID then return pin end
      end
    end
  end

  local function lastLine(fake)
    local l = fake.tooltip.lines[#fake.tooltip.lines]
    return { l[1], l[2], l[3], l[4] }
  end

  local function shiftLines(fake)
    local n = 0
    for _, l in ipairs(fake.tooltip.lines) do
      if tostring(l[1]):find("Shift+click", 1, true) then n = n + 1 end
    end
    return n
  end

  local function press(ns, down)
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", down and 1 or 0)
  end

  it("a markable pin shows the Shift+click line and covers on Shift", function()
    local ns, env, fake, out, wm, Mark = open()
    local pin = pinOf(wm, 4763) -- picked up from Sentinel Shaya
    assert.same({ kind = 1, id = 3649, name = "Sentinel Shaya" }, pin.entry.who)
    fake.enter(pin)
    assert.equal(pin, fake.tooltip.owner)
    assert.is_true(fake.tooltip:IsShown())
    assert.same({ "Shift+click: mark Sentinel Shaya " .. Mark.iconText(7), GREY, GREY, GREY }, lastLine(fake))
    assert.equal("Click: set waypoint", fake.tooltip.lines[#fake.tooltip.lines - 1][1])
    assert.is_nil(Mark.covering(pin)) -- Shift is up
    fake.shift = true
    press(ns, true)
    local cover = Mark.covering(pin)
    assert.is_truthy(cover)
    assert.equal(pin, cover:GetParent())
    assert.equal(pin, cover.allPoints)
    assert.equal(Mark.macro("Sentinel Shaya"), cover:GetAttribute("*macrotext1"))
    -- the Shift+click sets the waypoint, as a plain click on the pin does
    local n = #fake.waypoints
    fake.unit = { exists = true, dead = false, name = "Sentinel Shaya" }
    fake.click(cover, "LeftButton")
    assert.equal(n + 1, #fake.waypoints)
    assert.same({ uiMapID = 1439, x = pin.entry.x / 100, y = pin.entry.y / 100 }, fake.waypoints[n + 1])
    pin:GetScript("OnMouseUp")(pin, "LeftButton", true)
    assert.same(fake.waypoints[n + 1], fake.waypoints[n + 2])
    -- (the flush also runs a queued map refresh: the pin frames are acquired again)
    fake.flush()
    assert.equal("Marked Sentinel Shaya " .. Mark.iconText(7) .. ".", out[#out]:match("Marked .*$"))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("hovering with Shift already held covers at once; a right click on the cover sets no waypoint", function()
    local ns, env, fake, out, wm, Mark = open()
    fake.flush() -- the compute the open map asked for, and its redraw (it releases every pin)
    local pin = pinOf(wm, 4730) -- turned in to Marine Tidehunter
    assert.same({ kind = 1, id = 3371, name = "Marine Tidehunter" }, pin.entry.who)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    assert.is_truthy(cover)
    assert.equal(Mark.macro("Marine Tidehunter"), cover:GetAttribute("*macrotext1"))
    local lines = #out
    fake.click(cover, "RightButton")
    fake.flush()
    assert.same({}, fake.waypoints)
    assert.equal(lines, #out)
    assert.equal(cover, Mark.covering(pin)) -- still up: the release below lets it go
    assert.is_true(cover:IsShown())
    -- releasing Shift lets the cover go, so the next click lands on the pin itself
    fake.shift = false
    press(ns, false)
    assert.is_nil(Mark.covering(pin))
    assert.is_false(cover:IsShown())
    assert.same({}, env.errors)
  end)

  it("an object pin has no Shift+click line and no cover", function()
    local ns, env, fake, _, wm, Mark = open({ patch = function(d)
      d.quests[4763][11] = { 2, 9999, 1439, 37.4, 40.1, "Wanted Poster" }
    end })
    local pin = pinOf(wm, 4763)
    assert.same({ kind = 2, id = 9999, name = "Wanted Poster" }, pin.entry.who)
    fake.shift = true
    fake.enter(pin)
    assert.equal(pin, fake.tooltip.owner)
    assert.equal(0, shiftLines(fake))
    assert.equal("Click: set waypoint", lastLine(fake)[1])
    assert.is_nil(Mark.covering(pin))
    press(ns, true)
    assert.is_nil(Mark.covering(pin))
    fake.leave(pin)
    -- an NPC without a known name is not markable either
    local unnamed = pinOf(wm, 7003)
    assert.same({ kind = 1, id = 3400 }, unnamed.entry.who)
    fake.enter(unnamed)
    assert.equal(0, shiftLines(fake))
    assert.is_nil(Mark.covering(unnamed))
    assert.same({}, env.errors)
  end)

  it("the pin's OnLeave does not hide a tooltip the cover owns", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.enter(pin)
    fake.shift = true
    press(ns, true)
    local cover = Mark.covering(pin)
    -- the cover came up under the mouse: it takes the tooltip, then the pin's OnLeave runs
    fake.enter(cover)
    assert.equal(cover, fake.tooltip.owner)
    assert.equal(1, shiftLines(fake))
    assert.equal(1.35, pin.laHolder:GetScale())
    fake.leave(pin)
    assert.is_true(fake.tooltip:IsShown())
    assert.equal(cover, fake.tooltip.owner)
    assert.equal(cover, Mark.covering(pin))
    -- the mouse leaves the cover: the tooltip, the cover and the hover look go
    fake.leave(cover)
    assert.is_false(fake.tooltip:IsShown())
    assert.is_nil(Mark.covering(pin))
    assert.equal(1, pin.laHolder:GetScale())
    -- forgotten: Shift no longer covers it
    press(ns, false)
    press(ns, true)
    assert.is_nil(Mark.covering(pin))
    assert.same({}, env.errors)
  end)

  it("a Shift release with the mouse on the cover hides the cover's tooltip and lets it go", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    fake.enter(cover)
    fake.leave(pin)
    fake.shift = false
    press(ns, false)
    assert.is_nil(Mark.covering(pin))
    assert.is_false(fake.tooltip:IsShown())
    -- the client then sends the pin its OnEnter again: the tooltip is back, Shift covers again
    fake.enter(pin)
    assert.equal(pin, fake.tooltip.owner)
    fake.shift = true
    press(ns, true)
    assert.is_truthy(Mark.covering(pin))
    assert.same({}, env.errors)
  end)

  it("a released pin takes its cover along", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    fake.enter(cover)
    assert.equal(cover, fake.tooltip.owner)
    wm:SetMapID(1440) -- a map refresh releases every pin
    assert.is_nil(Mark.covering(pin))
    assert.is_false(cover:IsShown())
    assert.is_false(fake.tooltip:IsShown())
    -- the released pin is forgotten: a Shift press covers nothing
    press(ns, false)
    press(ns, true)
    assert.is_nil(Mark.covering(pin))
    assert.same({}, env.errors)
  end)

  it("a released pin takes its cover along when the pin still owns the tooltip", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    assert.is_truthy(Mark.covering(pin))
    ns.MapPins.setFocus(nil) -- redraws the shown map: the pins are released and acquired again
    assert.is_nil(Mark.covering(pin))
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, env.errors)
  end)

  it("the cover goes once the pin is no longer under the mouse or shows another entry", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    local onUpdate = cover:GetScript("OnUpdate")
    onUpdate(cover, 0.2)
    assert.equal(cover, Mark.covering(pin))
    rawset(pin, "mouseOver", nil) -- a zoom moved the pin out from under the mouse
    onUpdate(cover, 0.2)
    assert.is_nil(Mark.covering(pin))
    -- the same pin frame with another entry
    rawset(pin, "mouseOver", true)
    press(ns, true)
    cover = Mark.covering(pin)
    assert.is_truthy(cover)
    pin.entry = pinOf(wm, 4730).entry
    cover:GetScript("OnUpdate")(cover, 0.2)
    assert.is_nil(Mark.covering(pin))
    assert.same({}, env.errors)
  end)

  it("in combat the line says marking is off, and Shift makes no cover", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    fake.shift = true
    fake.enter(pin)
    assert.same({ "Shift+click marking is off in combat", GREY, GREY, GREY }, lastLine(fake))
    assert.is_nil(Mark.covering(pin))
    press(ns, true)
    assert.is_nil(Mark.covering(pin))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("combat starting or ending under the mouse redraws the tooltip's mark line", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.enter(pin)
    assert.same({ "Shift+click: mark Sentinel Shaya " .. Mark.iconText(7), GREY, GREY, GREY }, lastLine(fake))
    -- PLAYER_REGEN_DISABLED comes just before the lockdown: InCombatLockdown() is still false
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(pin, fake.tooltip.owner)
    assert.is_true(fake.tooltip:IsShown())
    assert.same({ "Shift+click marking is off in combat", GREY, GREY, GREY }, lastLine(fake))
    assert.equal(1, shiftLines(fake))
    assert.is_nil(Mark.covering(pin))
    fake.combat(true)
    fake.shift = true
    press(ns, true)
    assert.is_nil(Mark.covering(pin))
    -- the fight ends with the mouse still on the pin and Shift held: line and cover come back
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal(pin, fake.tooltip.owner)
    assert.same({ "Shift+click: mark Sentinel Shaya " .. Mark.iconText(7), GREY, GREY, GREY }, lastLine(fake))
    assert.equal(1, shiftLines(fake))
    assert.is_truthy(Mark.covering(pin))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("the redraw when combat starts makes no new cover, even with Shift held", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin) -- the cover is up, the mouse not yet on it: the pin keeps the tooltip
    assert.is_truthy(Mark.covering(pin))
    assert.equal(pin, fake.tooltip.owner)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(pin, fake.tooltip.owner)
    assert.same({ "Shift+click marking is off in combat", GREY, GREY, GREY }, lastLine(fake))
    assert.is_nil(Mark.covering(pin))
    assert.equal(0, #fake.findAll(function(w) return w.template == "InsecureActionButtonTemplate" and w:IsShown() end))
    assert.same({}, env.errors)
  end)

  it("a pin keeps its hover look while its cover has the mouse", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    -- the cover came up under the mouse: it takes the hover, then the pin's OnLeave runs
    fake.enter(cover)
    fake.leave(pin)
    assert.equal(1.35, pin.laHolder:GetScale())
    assert.equal(1, pin.laHolder:GetAlpha())
    assert.is_true(pin.laGlow:IsShown())
    -- the mouse leaves the cover: the pin rests
    fake.leave(cover)
    assert.equal(1, pin.laHolder:GetScale())
    assert.equal(0.86, pin.laHolder:GetAlpha())
    assert.is_false(pin.laGlow:IsShown())
    -- a plain leave (no cover) rests at once
    fake.shift = false
    fake.enter(pin)
    assert.equal(1.35, pin.laHolder:GetScale())
    fake.leave(pin)
    assert.equal(1, pin.laHolder:GetScale())
    assert.same({}, env.errors)
  end)

  it("a hover works out the pin's mark name once", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    local markable = ui.spy(Mark, "markable")
    fake.shift = true
    fake.enter(pin)
    assert.equal(1, markable.n)
    assert.is_truthy(Mark.covering(pin))
    assert.equal(1, shiftLines(fake))
    assert.same({}, env.errors)
  end)

  it("combat starting with the cover up hides it and its tooltip", function()
    local ns, env, fake, _, wm, Mark = open()
    local pin = pinOf(wm, 4763)
    fake.shift = true
    fake.enter(pin)
    local cover = Mark.covering(pin)
    fake.enter(cover)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    assert.is_nil(Mark.covering(pin))
    assert.is_false(cover:IsShown())
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)
end)

-- 0.3.0: the game's square user-waypoint pin ("map sharing pin", Blizzard's
-- WaypointLocationPinTemplate) is hidden while the user waypoint is the one we set; the
-- super-track pinpoint is the one marker left.
describe("the game's waypoint pin at our waypoint", function()
  local SHARING = "WaypointLocationPinTemplate"
  local GIVER = { mapID = 1439, x = 37.4, y = 40.1, quests = { { id = 4763, name = "The Blackwood Corrupted" } } }

  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.worldMap = true
    opts.waypointPin = true
    local ns, env, fake, out = ui.load(opts)
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    return ns, env, fake, out, wm
  end

  local function sharingPins(wm)
    local list = {}
    for _, pin in ipairs(wm.pins) do
      if pin.pinTemplate == SHARING then list[#list + 1] = pin end
    end
    return list
  end

  local function onlySharingPin(wm)
    local list = sharingPins(wm)
    assert.equal(1, #list)
    return list[1]
  end

  it("setWaypoint returns true and the sharing pin at our waypoint is hidden", function()
    local ns, env, fake, _, wm = open()
    assert.is_true(ns.MapPins.setWaypoint(GIVER))
    assert.is_true(fake.superTracked)
    assert.is_false(onlySharingPin(wm):IsShown())
    assert.is_true(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end)

  describe("the waypoint's task", function()
    it("a pin click stores the pin's actions, in the pin's quest order", function()
      local ns, env, fake = open()
      local pin = setmetatable({ entry = { mapID = 1439, x = 37.4, y = 40.1, quests = {
        { id = 4763, name = "A", kind = "pickup" }, { id = 965, name = "B", kind = "turnin" } } } },
        { __index = env.LevelingAdvisorMapPinMixin })
      pin:LAOnClick("LeftButton")
      assert.same({ actions = { { 4763, "pickup" }, { 965, "turnin" } } }, ns.MapPins.task())
      assert.same({}, env.errors)
    end)

    it("is nil once the waypoint is not ours, and after releaseOurs", function()
      local ns, env, fake = open()
      local task = { actions = { { 4763, "pickup" } } }
      ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {}, task = task })
      assert.same(task, ns.MapPins.task())
      fake.setUserWaypoint(1439, 0.50, 0.50)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      assert.is_nil(ns.MapPins.task())
      ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {}, task = task })
      assert.same(task, ns.MapPins.task())
      ns.MapPins.releaseOurs()
      assert.is_nil(ns.MapPins.task())
      assert.same({}, env.errors)
    end)

    it("a missing task is nil, and a failed set keeps the previous task", function()
      local ns, env = open()
      local task = { actions = { { 4763, "pickup" } } }
      ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {}, task = task })
      env.C_SuperTrack.SetSuperTrackedUserWaypoint = function() error("blocked") end
      ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {},
        task = { actions = { { 1, "turnin" } } } })
      assert.same(task, ns.MapPins.task())
    end)

    it("onWaypoint listeners fire on set and on release, fail-soft", function()
      local ns, env = open()
      local n = 0
      ns.MapPins.onWaypoint(function() error("boom") end)
      ns.MapPins.onWaypoint(function() n = n + 1 end)
      local handled = {}
      env.geterrorhandler = function() return function(e) handled[#handled + 1] = e end end
      ns.MapPins.setWaypoint(GIVER)
      assert.equal(1, n)
      ns.MapPins.releaseOurs()
      assert.equal(2, n)
      assert.equal(2, #handled)
    end)
  end)

  it("the OnAcquired hook hides it again when the map acquires it anew", function()
    local ns, env, fake, _, wm = open()
    ns.MapPins.setWaypoint(GIVER)
    fake.flush() -- setWaypoint's own deferred sweep
    local p = wm.providers
    p[1], p[#p] = p[#p], p[1] -- ours refreshes first: its sweep runs before the game's pin is back
    wm:SetMapID(1440)
    assert.equal(0, #sharingPins(wm))
    wm:SetMapID(1439) -- the pooled pin is shown by AcquirePin, then hidden by our hook
    assert.is_false(onlySharingPin(wm):IsShown()) -- before any deferred sweep
    assert.same({}, env.errors)
  end)

  it("without hooksecurefunc the sweeps hide it: after setWaypoint and on USER_WAYPOINT_UPDATED", function()
    local ns, env, fake, _, wm = open({ without = { "hooksecurefunc" } })
    ns.MapPins.setWaypoint(GIVER)
    local pin = onlySharingPin(wm)
    assert.is_false(pin:IsShown())
    fake.flush() -- setWaypoint's own deferred sweep: from here on only the event's sweeps run
    pin:Show() -- the game redraws its pin outside a map refresh
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_false(pin:IsShown())
    pin:Show()
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    pin:Show() -- the game's provider redraws after our handler
    fake.flush() -- the event's deferred sweep
    assert.is_false(pin:IsShown())
    assert.same({}, env.errors)
  end)

  it("our provider's refresh re-hides it: re-acquired on a map change (no hook), and on map show", function()
    local ns, env, _, _, wm = open({ without = { "hooksecurefunc" } })
    ns.MapPins.setWaypoint(GIVER)
    wm:SetMapID(1440)
    wm:SetMapID(1439) -- the game's provider re-acquires (shows) its pin, then ours refreshes
    assert.is_false(onlySharingPin(wm):IsShown())
    wm:Hide()
    onlySharingPin(wm):Show() -- redrawn while the map was closed
    wm:Show()
    assert.is_false(onlySharingPin(wm):IsShown())
    assert.same({}, env.errors)
  end)

  it("when our provider refreshes before the game's, the sweep a frame later hides it", function()
    local ns, env, fake, _, wm = open({ without = { "hooksecurefunc" } })
    ns.MapPins.setWaypoint(GIVER)
    fake.flush() -- setWaypoint's own deferred sweep
    local p = wm.providers
    p[1], p[#p] = p[#p], p[1] -- ours first
    wm:SetMapID(1440)
    wm:SetMapID(1439)
    assert.is_true(onlySharingPin(wm):IsShown())
    fake.flush()
    assert.is_false(onlySharingPin(wm):IsShown())
    assert.same({}, env.errors)
  end)

  it("releaseOurs (the guide turned off) shows the hidden pin again", function()
    local ns, env, fake, _, wm = open()
    ns.MapPins.setWaypoint(GIVER)
    assert.is_false(onlySharingPin(wm):IsShown())
    ns.MapPins.releaseOurs()
    assert.is_true(onlySharingPin(wm):IsShown())
    assert.is_false(ns.MapPins.isOurWaypoint())
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_true(onlySharingPin(wm):IsShown())
    assert.same({}, env.errors)
  end)

  it("a waypoint the player placed by hand keeps its pin", function()
    local ns, env, fake, _, wm = open()
    ns.MapPins.setWaypoint(GIVER)
    fake.setUserWaypoint(1439, 0.50, 0.50)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_true(onlySharingPin(wm):IsShown())
    assert.is_false(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end)

  it("a pin we hid is shown again once the waypoint is no longer ours", function()
    local ns, _, fake, _, wm = open()
    ns.MapPins.setWaypoint(GIVER)
    local pin = onlySharingPin(wm)
    assert.is_false(pin:IsShown())
    -- the waypoint moves but the game does not redraw its pin: our sweep shows it again
    fake.userWaypoint = { uiMapID = 1439, position = { x = 0.6, y = 0.6 } }
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_true(pin:IsShown())
  end)

  it("ours means the same map and a position within 0.002", function()
    local ns, _, fake = open()
    ns.MapPins.setWaypoint(GIVER)
    fake.setUserWaypoint(1439, 0.3755, 0.4025)
    assert.is_true(ns.MapPins.isOurWaypoint())
    fake.setUserWaypoint(1439, 0.377, 0.401) -- x off by 0.003
    assert.is_false(ns.MapPins.isOurWaypoint())
    fake.setUserWaypoint(1439, 0.374, 0.404) -- y off by 0.003
    assert.is_false(ns.MapPins.isOurWaypoint())
    fake.setUserWaypoint(1440, 0.374, 0.401)
    assert.is_false(ns.MapPins.isOurWaypoint())
    fake.setUserWaypoint(nil)
    assert.is_false(ns.MapPins.isOurWaypoint())
  end)

  it("a failed setWaypoint returns false and keeps the earlier waypoint ours", function()
    local ns, env, fake = open()
    ns.MapPins.setWaypoint(GIVER)
    env.C_SuperTrack.SetSuperTrackedUserWaypoint = function() error("blocked") end
    local before = fake.userWaypoint
    env.C_Map.SetUserWaypoint = function() error("blocked") end
    assert.is_false(ns.MapPins.setWaypoint({ mapID = 1440, x = 10, y = 10, quests = {} }))
    assert.equal(before, fake.userWaypoint)
    assert.is_true(ns.MapPins.isOurWaypoint())
  end)

  it("with none of the APIs nothing errors", function()
    local ns, env = ui.load({ state = "S18",
      without = { "hooksecurefunc", "WorldMapFrame", "C_Timer", "WaypointLocationPinMixin" } })
    env.C_Map.GetUserWaypoint = nil
    ns.MapPins.setWaypoint(GIVER)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.is_false(ns.MapPins.isOurWaypoint())
    ns.Slash.handle("debug")
    env.C_Map = nil
    assert.is_false(ns.MapPins.setWaypoint(GIVER))
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    assert.same({}, env.errors)
  end)

  it("a world map without pin enumeration, or one whose enumeration errors, does not error", function()
    local ns, env, fake, _, wm = open()
    rawset(wm, "EnumeratePinsByTemplate", nil)
    assert.is_true(ns.MapPins.setWaypoint(GIVER))
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    rawset(wm, "EnumeratePinsByTemplate", function() error("boom") end)
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_true(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end)

  it("a sharing pin mixin without OnAcquired is not hooked, and nothing errors", function()
    -- the world map without the game's waypoint pin provider: the mixin stays the given one
    local ns, env, fake = ui.load({ state = "S18", worldMap = true, globals = { WaypointLocationPinMixin = {} } })
    env.WorldMapFrame:SetMapID(1439)
    env.WorldMapFrame:Show()
    assert.same({}, env.WaypointLocationPinMixin)
    assert.is_false(ns.MapPins.hookSharingPin())
    assert.is_nil(env.WaypointLocationPinMixin.OnAcquired)
    assert.is_true(ns.MapPins.setWaypoint(GIVER))
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_true(ns.MapPins.isOurWaypoint())
    assert.same({}, env.errors)
  end)

  describe("/advisor debug", function()
    local function mapPinsLine(out)
      for i = #out, 1, -1 do
        if out[i]:find("map pins: ", 1, true) then return out[i] end
      end
    end

    it("lists the world map's pin templates with how many are hidden, and whose waypoint it is", function()
      local ns, env, _, out, wm = open()
      ns.MapPins.setWaypoint(GIVER)
      local n = 0
      for _, pin in ipairs(wm.pins) do
        if pin.pinTemplate == "LevelingAdvisorMapPinTemplate" then n = n + 1 end
      end
      assert.is_true(n > 0)
      ns.Slash.handle("debug")
      assert.equal("|cffffd100Leveling Advisor:|r map pins: LevelingAdvisorMapPinTemplate " .. n
        .. ", WaypointLocationPinTemplate 1 (hidden 1); waypoint: ours", mapPinsLine(out))
      -- without pinPools: EnumerateAllPins
      rawset(wm, "pinPools", nil)
      ns.Slash.handle("debug")
      assert.equal("|cffffd100Leveling Advisor:|r map pins: LevelingAdvisorMapPinTemplate " .. n
        .. ", WaypointLocationPinTemplate 1 (hidden 1); waypoint: ours", mapPinsLine(out))
      assert.same({}, env.errors)
    end)

    it("says when the waypoint is someone else's, when there is none, and when there is no map", function()
      local ns, _, fake, out = open()
      ns.Settings.set("pinsAll", false)
      fake.setUserWaypoint(1439, 0.5, 0.5)
      ns.Slash.handle("debug")
      assert.equal("|cffffd100Leveling Advisor:|r map pins: WaypointLocationPinTemplate 1; waypoint: not ours",
        mapPinsLine(out))
      fake.setUserWaypoint(nil)
      ns.Slash.handle("debug")
      assert.equal("|cffffd100Leveling Advisor:|r map pins: none; waypoint: none", mapPinsLine(out))

      local ns2, _, _, out2 = ui.load({ state = "S18" })
      ns2.Slash.handle("debug")
      assert.equal("|cffffd100Leveling Advisor:|r map pins: no world map", mapPinsLine(out2))
    end)
  end)
end)
