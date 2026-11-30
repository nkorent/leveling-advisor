local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.MapPulse = ns.UI.MapPulse or {}

-- The map pulse (0.8.0): a pulsing gold ring on the world map at a place a click on the Leveling
-- Advisor section shows (UI/Section.lua), until the map closes.
--   * MapPulse.show(mapID, x, y) opens the world map on map mapID (Nav.openMap: in combat after
--     the fight, and the ring with it) and rings the spot (x, y: 0-100 on that map). A new show
--     moves the ring. Neither the waypoint nor the guide changes.
--   * The ring: the minimap's gold pulse glow (atlas GarrLanding-CircleGlow, Blizzard_Minimap's
--     looping pulse on the forever branch) when the client has it, else the map ping's own ring
--     (MapPinPingTemplate's Expand texture, forever branch) in the addon's gold. One looping
--     AnimationGroup scales it and fades it out and back (BOUNCE).
--   * It is drawn on our own frame under the map's canvas (Style.mapFrame), like the journey's
--     line: no data provider, pin or overlay frame, and the mouse off. It shows on the clicked map,
--     on the continent the spot lies on and, for a capital, on the zone map it lies in
--     (Geo.mapPoint). A pan moves the canvas and the ring with it; an OnUpdate, which the client
--     runs only while the ring shows, lays it out again when the shown map, the canvas size or the
--     zoom changes (the ring keeps its size on screen).
--   * The map closing (EventRegistry's WorldMapOnHide) takes it away: the frame hides and the
--     pulse stops, so nothing runs until the next show. A map that does not open keeps no ring.
-- Fail-soft: without the world map, its canvas or AnimationGroup nothing errors (the map is still
-- asked for; without an AnimationGroup the ring holds still).
local MapPulse = ns.UI.MapPulse
local Style = ns.UI.Style
local method = ns.Util.method
local inCombat = ns.Util.inCombat

local RING_PX = 56 -- the ring's size on screen
local GLOW = "GarrLanding-CircleGlow"
local PING = "Interface\\Minimap\\UI-Minimap-Ping-Expand"
local LEVEL_TYPE = "PIN_FRAME_LEVEL_QUEST_PING" -- where the map's own pings show
local PULSE_S = 0.8 -- one way of the pulse: out, then back (BOUNCE)
local SCALE_FROM, SCALE_TO = 0.8, 1.2
local ALPHA_FROM, ALPHA_TO = 1, 0.45
local GOLD = Style.GOLD

local frame, canvas -- our frame under the canvas (Style.mapFrame), made on the first show
local ring, pulse -- the ring texture and its AnimationGroup (nil without one)
local spot = {} -- the place rung: mapID, x, y (0-100); mapID nil: no ring
local view = {} -- what the ring is laid out for: mapID, w, h, scale
local stale = false -- the spot moved since the ring was laid out
local pending = false -- a show in combat: the ring waits for the map, which opens after the fight

---------------------------------------------------------------------------
-- The ring.
---------------------------------------------------------------------------
local function animate(kind, from, to)
  local a = method(pulse, "CreateAnimation", kind)
  if kind == "Scale" then
    method(a, "SetScaleFrom", from, from)
    method(a, "SetScaleTo", to, to)
  else
    method(a, "SetFromAlpha", from)
    method(a, "SetToAlpha", to)
  end
  method(a, "SetDuration", PULSE_S)
  method(a, "SetSmoothing", "IN_OUT")
end

-- The ring and its pulse on our frame, made once.
local function makeRing(f)
  ring = f:CreateTexture(nil, "OVERLAY")
  if not Style.setTexture(ring, GLOW, PING) then ring:SetVertexColor(GOLD[1], GOLD[2], GOLD[3]) end
  ring:SetBlendMode("ADD")
  ring:Hide()
  local g = method(ring, "CreateAnimationGroup")
  if type(g) ~= "table" then return end
  pulse = g
  method(g, "SetLooping", "BOUNCE")
  animate("Scale", SCALE_FROM, SCALE_TO)
  animate("Alpha", ALPHA_FROM, ALPHA_TO)
end

-- Lays the ring out on the shown map: at the spot in canvas units, RING_PX on screen at the zoom;
-- hidden where the shown map has no such spot or nothing is readable.
local function layout(mapID, w, h, scale)
  view.mapID, view.w, view.h, view.scale = mapID, w, h, scale
  local A = ns.Advisor
  local nx, ny = ns.Geo.mapPoint(A and A.db, mapID, spot.mapID, spot.x, spot.y)
  if not (nx and w and h) then
    ring:Hide()
    return
  end
  local size = RING_PX / scale
  ring:SetSize(size, size)
  ring:ClearAllPoints()
  ring:SetPoint("CENTER", frame, "TOPLEFT", nx * w, -ny * h)
  ring:Show()
end

-- Lays the ring out again when the spot, the shown map, the canvas size or the zoom changed. A new
-- spot or map reads the frame level again from the map's level manager, as the journey's line does.
local function update()
  local mapID, w, h, scale = Style.mapView(canvas)
  if stale or mapID ~= view.mapID then Style.mapLevel(frame, LEVEL_TYPE) end
  if stale or mapID ~= view.mapID or w ~= view.w or h ~= view.h or scale ~= view.scale then
    stale = false
    layout(mapID, w, h, scale)
  end
end

-- No ring: the frame hides (no OnUpdate) and the pulse stops.
local function clear()
  spot.mapID = nil
  if pulse then method(pulse, "Stop") end
  if frame then frame:Hide() end
end

-- Every layout, the first one too (showRing), runs here: an error is reported once, not once a
-- frame, and the ring goes until the next show.
local function onUpdate()
  local ok, err = pcall(update)
  if ok then return end
  clear()
  ns.Util.report(err)
end

-- The map closed. A ring still waiting for the end of the fight stays: the map opens then.
local function onMapHide()
  if not pending then clear() end
end

-- Our frame under the canvas, made on first use -> the frame, or nil (no map or canvas, or in
-- combat: Style.mapFrame).
local function install()
  if frame then return frame end
  local f, c = Style.mapFrame(LEVEL_TYPE)
  if not f then return nil end
  frame, canvas = f, c
  makeRing(f)
  f:SetScript("OnUpdate", onUpdate)
  Style.onMapEvent("WorldMapOnHide", onMapHide, MapPulse)
  return f
end

-- The map was asked to open at the spot: the ring shows and pulses there now, or goes when the
-- map did not open or there is nothing to draw on.
local function showRing()
  if spot.mapID == nil then return end
  local f = method(WorldMapFrame, "IsVisible") == true and install() or nil
  if not f then
    clear()
    return
  end
  f:Show()
  onUpdate()
  if pulse and spot.mapID ~= nil then method(pulse, "Play") end
end

---------------------------------------------------------------------------
-- Showing a place.
---------------------------------------------------------------------------
-- Opens the world map on map mapID and rings the spot x, y (0-100) there until the map closes.
-- Nothing for a place without a map ID or numbers.
function MapPulse.show(mapID, x, y)
  if mapID == nil or type(x) ~= "number" or type(y) ~= "number" then return end
  spot.mapID, spot.x, spot.y = mapID, x, y
  stale = true
  ns.UI.Nav.openMap(mapID)
  if inCombat() then
    pending = true
    return
  end
  pending = false
  showRing()
end

-- Registered after Nav's (TOC order): the map it opens after the fight is open by now.
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if not pending then return end
  pending = false
  showRing()
end)
