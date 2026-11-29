local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.JourneyMap = ns.UI.JourneyMap or {}

-- The Turn-in journey's line on the world map (0.7.0): from the player through the steps left
-- that lie on the shown map, in the addon's gold over a darker, wider underline.
--   * JourneyMap.points(mapID, steps, player, db): the pure part, the journey's points on the
--     shown map.
--   * The line: Line regions on our own frame under WorldMapFrame:GetCanvas(), one pooled pair
--     (line and underline) per segment, positioned in canvas units.
-- Forever's gamepad interface runs the map's Lua from secure code and walks the map's data
-- providers and pins (Blizzard_MapCanvas.lua:1245), so the line adds neither: no data provider,
-- no pin, no overlay frame, no hook, and nothing is written to the map's frames. Our frame is
-- made with no parent, then put under the canvas with all its points on it and the mouse off
-- (no click, no tooltip).
-- Redraws come from an OnUpdate on our frame, which the client runs only while the frame is
-- visible: the map open and a journey running (no journey: the frame is hidden). It compares
-- the shown map, the canvas size and its scale (the zoom), and reads the player's spot every
-- SPOT_S and as the map opens (EventRegistry's WorldMapOnShow); the lines are laid out again
-- only when one of them or the journey changed. A move moves the line's start alone; the points
-- are computed again only for a new map, a journey change, or the player coming onto or leaving
-- the shown map. Closing the map needs no handler: the frame just stops updating, and a journey
-- change meanwhile is drawn when the map opens. Placing the frame waits for the end of combat.
-- Without CreateLine, WorldMapFrame or its canvas nothing is drawn and nothing errors.
local JourneyMap = ns.UI.JourneyMap
local Journey = ns.UI.Journey
local TM = ns.TravelMemory
local call, method = ns.Util.call, ns.Util.method
local number = ns.Util.readableNumber

-- Regions cannot be destroyed: the pool never holds more segments than this (two Lines each).
JourneyMap.MAX_SEGMENTS = 128
local SPOT_S = 0.25 -- the player's spot is read this often while the line shows
local MIN_PX = 4    -- a segment shorter than this on screen is left out (a Line drops a sliver)
local LINE_PX, UNDER_PX = 3, 5 -- the widths on screen: a zoom keeps them
local GOLD = ns.UI.Style.GOLD
local GOLD_ALPHA = 0.9
local UNDER = { 0.10, 0.07, 0.03, 0.8 }
local LEVEL_TYPE = "PIN_FRAME_LEVEL_QUEST_BLOB" -- over the map's art and fog, under its pins
-- A step of these kinds lands with no line across the land.
local TELEPORT = { hearth = true, portal = true }

---------------------------------------------------------------------------
-- The points.
---------------------------------------------------------------------------
-- Point (m, x, y: 0-100 on zone m) on the shown map mapID -> nx, ny (0-1), or nil: on the zone's
-- own map; on the continent the zone lies on (Geo.continentPoint: its rect there; a zone without
-- a continent is on none); and for a capital (kind "city") on a zone map of its continent where it
-- lands inside that map (Orgrimmar on Durotar). Only capitals: zone rects are bounding boxes that
-- overlap, so a neighbour's point can land inside a zone's rect.
local function place(db, mapID, m, x, y)
  if m == nil or type(x) ~= "number" or type(y) ~= "number" then return nil end
  if m == mapID then return x / 100, y / 100 end
  if type(db) ~= "table" then return nil end
  local c, cx, cy = ns.Geo.continentPoint(db, m, x, y)
  if c == nil then return nil end
  if c == mapID then return cx, cy end
  if db:zone(m).kind ~= "city" then return nil end
  local shown = db:zone(mapID)
  if not (shown and shown.continent == c) then return nil end
  local zx, zy = ns.Geo.fromContinent(db, mapID, cx, cy)
  if zx and zx >= 0 and zx <= 100 and zy >= 0 and zy <= 100 then return zx / 100, zy / 100 end
  return nil
end

-- The journey on the shown map mapID -> { { nx, ny, gap = true|nil }, ... } (0-1 on that map):
-- the player ({ mapID, x, y } or { mapID =, x =, y = }; nil or without a position: left out),
-- then each step's point in order: a turn-in's spot, a ride's departure and then its landing
-- (`arrive`). Only points on that map are listed: on a zone map those in the zone (and in a
-- capital inside it), on a continent map those on the continent. A segment joins a point to the one before it, unless
-- the point has gap: the first point, one whose point before in the journey is not on this map
-- (no line bridges what the map does not show), and the landing of a Hearthstone or a portal.
-- Pure: db is the data (Core/DB.lua), only read for a continent map.
function JourneyMap.points(mapID, steps, player, db)
  local out = {}
  if mapID == nil then return out end
  local joined = false -- the point before in the journey is on this map
  local function add(m, x, y, cut)
    local nx, ny = place(db, mapID, m, x, y)
    if nx then
      out[#out + 1] = { nx, ny, gap = (cut or not joined) or nil }
      joined = true
    else
      joined = false
    end
  end
  if type(player) == "table" then add(ns.Geo.unpackPoint(player)) end
  for _, s in ipairs(type(steps) == "table" and steps or {}) do
    if type(s) == "table" then
      add(s.mapID, s.x, s.y)
      local a = s.kind ~= "turnin" and s.arrive
      if type(a) == "table" then
        local m, x, y = ns.Geo.unpackPoint(a)
        add(m, x, y, TELEPORT[s.kind])
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- The line.
---------------------------------------------------------------------------
local frame          -- our frame under the canvas; nil: not placed yet; false: no line can show
local canvas         -- WorldMapFrame:GetCanvas()
local pending = false -- a journey started in combat: the frame is placed after it
local pool = {}      -- { line, under } per segment, made on first use
local shown = 0      -- the segments in use: pool[1..shown]
local noLines = false -- CreateLine gave no Line: not tried again
local pts = {}       -- the points the lines show
local playerOn = false -- pts[1] is the player's point
local stale = true   -- the journey changed since the points were computed
local view = {}      -- what the lines are laid out for: mapID, w, h, scale
local spot = {}      -- the player's spot last read: mapID, x, y
local waited = 0     -- seconds since the spot was read

local function data() return ns.Advisor and ns.Advisor.db end

-- Reads the player's spot (TravelMemory.playerSpot) -> true when it changed since the last read.
local function readSpot()
  waited = 0
  local m, x, y = call(TM and TM.playerSpot)
  if m == spot.mapID and x == spot.x and y == spot.y then return false end
  spot.mapID, spot.x, spot.y = m, x, y
  return true
end

-- Our frame over the map's art and fog of war and under its pins, at the level the map's own
-- level manager gives (read only).
local function level()
  local levels = method(WorldMapFrame, "GetPinFrameLevelsManager")
  local l = number(method(levels, "GetValidFrameLevel", LEVEL_TYPE))
  if l and l ~= method(frame, "GetFrameLevel") then frame:SetFrameLevel(l) end
end

local function newLine(layer)
  local l = call(frame.CreateLine, frame, nil, layer)
  return type(l) == "table" and l or nil
end

-- Segment i's lines, made on first use; nil past the pool's bound or without Lines.
local function segment(i)
  local seg = pool[i]
  if seg or noLines or i > JourneyMap.MAX_SEGMENTS then return seg end
  local under = newLine("BORDER")
  local line = under and newLine("ARTWORK")
  if not line then
    noLines = true
    if under then method(under, "Hide") end
    return nil
  end
  under:SetColorTexture(UNDER[1], UNDER[2], UNDER[3], UNDER[4])
  line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], GOLD_ALPHA)
  seg = { line = line, under = under }
  pool[i] = seg
  return seg
end

local function lay(l, x1, y1, x2, y2, width)
  l:SetThickness(width)
  l:SetStartPoint("TOPLEFT", frame, x1, y1)
  l:SetEndPoint("TOPLEFT", frame, x2, y2)
  l:Show()
end

-- The points as lines on a canvas of w x h at scale: canvas units, the widths and the shortest
-- segment divided by the scale so a zoom keeps them on screen.
local function layout(w, h, scale)
  view.w, view.h, view.scale = w, h, scale
  local n = 0
  if w and h and w > 0 and h > 0 then
    local min = MIN_PX / scale
    for i = 2, #pts do
      local a, b = pts[i - 1], pts[i]
      if not b.gap then
        local x1, y1, x2, y2 = a[1] * w, -a[2] * h, b[1] * w, -b[2] * h
        local dx, dy = x2 - x1, y2 - y1
        if dx * dx + dy * dy >= min * min then
          local seg = segment(n + 1)
          if not seg then break end
          n = n + 1
          lay(seg.under, x1, y1, x2, y2, UNDER_PX / scale)
          lay(seg.line, x1, y1, x2, y2, LINE_PX / scale)
        end
      end
    end
  end
  for i = n + 1, shown do
    pool[i].under:Hide()
    pool[i].line:Hide()
  end
  shown = n
end

-- The points on map mapID from the journey and the player's spot last read.
local function recompute(mapID)
  stale, view.mapID = false, mapID
  local db = data()
  pts = JourneyMap.points(mapID, Journey.steps(1), spot, db)
  playerOn = place(db, mapID, spot.mapID, spot.x, spot.y) ~= nil
  level()
end

-- The player moved: true when the line must be laid out again. On the shown map before and after,
-- only the line's start moves; coming onto or leaving it, the points are computed again; off it
-- both times, nothing changes.
local function moved(mapID)
  local nx, ny = place(data(), mapID, spot.mapID, spot.x, spot.y)
  if playerOn and nx then
    pts[1][1], pts[1][2] = nx, ny
    return true
  end
  if not (playerOn or nx) then return false end
  recompute(mapID)
  return true
end

local function update(elapsed)
  local map = WorldMapFrame
  local mapID = number(method(map, "GetMapID"))
  local w, h = number(method(canvas, "GetWidth")), number(method(canvas, "GetHeight"))
  local scale = number(method(map, "GetCanvasScale"))
  if not scale or scale <= 0 then scale = 1 end
  if stale or mapID ~= view.mapID then
    readSpot()
    recompute(mapID)
    layout(w, h, scale)
    return
  end
  local again = w ~= view.w or h ~= view.h or scale ~= view.scale
  waited = waited + (number(elapsed) or 0)
  if waited >= SPOT_S and readSpot() and moved(mapID) then again = true end
  if again then layout(w, h, scale) end
end

-- The map opens: the spot is read at its first update, so the line starts where the player is.
local function onMapShow()
  waited = SPOT_S
end

-- An error is reported once, not once a frame: the line is off until the next reload.
local function onUpdate(self, elapsed)
  local ok, err = pcall(update, elapsed)
  if ok then return end
  frame = false
  self:SetScript("OnUpdate", nil)
  self:Hide()
  ns.Util.report(err)
end

-- Our frame, placed under the canvas on first use -> the frame, or nil (no map or canvas yet, in
-- combat, or no Line API).
local function install()
  if frame ~= nil then return frame or nil end
  local c = method(WorldMapFrame, "GetCanvas")
  if type(c) ~= "table" or type(CreateFrame) ~= "function" then return nil end
  if ns.Util.inCombat() then
    pending = true
    return nil
  end
  local f = call(CreateFrame, "Frame")
  if type(f) ~= "table" then return nil end
  f:Hide()
  if type(f.CreateLine) ~= "function" then
    frame = false
    return nil
  end
  f:SetParent(c)
  f:SetAllPoints(c)
  f:EnableMouse(false)
  f:SetScript("OnUpdate", onUpdate)
  frame, canvas = f, c
  level()
  if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
    pcall(EventRegistry.RegisterCallback, EventRegistry, "WorldMapOnShow", onMapShow, JourneyMap)
  end
  return f
end

-- Shown while a journey runs (its points computed again at the next update), hidden otherwise.
local function sync()
  if not Journey.active() then
    if frame then frame:Hide() end
    return
  end
  local f = install()
  if not f then return end
  stale = true
  f:Show()
end

if type(Journey) == "table" and type(Journey.onChange) == "function" then
  Journey.onChange(sync)
  ns.Events.on("PLAYER_REGEN_ENABLED", function()
    if not pending then return end
    pending = false
    sync()
  end)
  ns.Events.on("ADDON_LOADED", function(name)
    if name == "Blizzard_WorldMap" and frame == nil then sync() end
  end)
end
