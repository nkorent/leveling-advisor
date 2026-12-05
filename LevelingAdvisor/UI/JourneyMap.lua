local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.JourneyMap = ns.UI.JourneyMap or {}

-- The Turn-in journey's line on the world map (0.7.0): from the player through the steps left
-- that lie on the shown map, in the addon's gold over a darker, wider underline.
--   * JourneyMap.points(mapID, steps, player, db, P, walked): the pure part, the journey's points
--     on the shown map.
--   * The line: Line regions on our own frame under WorldMapFrame:GetCanvas(), one pooled pair
--     (line and underline) per segment, positioned in canvas units.
--   * The walking legs found (1.3.0): textures on the same frame, the way's dots (below).
-- Forever's gamepad interface runs the map's Lua from secure code and walks the map's data
-- providers and pins (Blizzard_MapCanvas.lua:1245), so the line adds neither: no data provider,
-- no pin, no overlay frame, no hook, and nothing is written to the map's frames. Our frame
-- (Style.mapFrame) is made with no parent, then put under the canvas with all its points on it
-- and the mouse off (no click, no tooltip).
-- Redraws come from an OnUpdate on our frame, which the client runs only while the frame is
-- visible: the map open and a journey running (no journey: the frame is hidden). It compares
-- the shown map, the canvas size and its scale (the zoom), and reads the player's spot every
-- SPOT_S and as the map opens (EventRegistry's WorldMapOnShow); the lines are laid out again
-- only when one of them or the journey changed. A move moves the line's start alone; the points
-- are computed again only for a new map, a journey change, or the player coming onto or leaving
-- the shown map. Closing the map needs no handler: the frame just stops updating, and a journey
-- change meanwhile is drawn when the map opens. Placing the frame waits for the end of combat.
-- While a way to the next stop shows (UI/WayMap.lua) the line leaves out its first segment, the player's point:
-- the dots are that leg, and the line starts at the journey's first stop.
-- The walking legs (1.3.0, the plan's Contract M): the walk before each step goes through its
-- crossings between zones (step.via, the passes' indexes: Contract P's ns.Passes.get()), so the line
-- runs through each crossing's spot, on the maps of both zones it joins, never straight across a
-- border. A leg after the first that Core/JourneyWalks.lua found over the walk graph is drawn as gold
-- dots along the walk instead, in the way's look (UI/WayMap.lua's transform, dot and spacing), while
-- the setting wayMap is on (nil is on); the first leg is the way's. Rides keep their line. The dots
-- are laid out again only when the view or the legs change, not when the player moves.
-- Without CreateLine, WorldMapFrame or its canvas nothing is drawn and nothing errors.
local JourneyMap = ns.UI.JourneyMap
local Journey = ns.UI.Journey
local Style = ns.UI.Style
local TM = ns.TravelMemory
local Geo = ns.Geo
local WAY = ns.Tuning.WAY
local call, method = ns.Util.call, ns.Util.method

-- Regions cannot be destroyed: the pool never holds more segments than this (two Lines each).
JourneyMap.MAX_SEGMENTS = 128
local SPOT_S = 0.25 -- the player's spot is read this often while the line shows
local MIN_PX = 4    -- a segment shorter than this on screen is left out (a Line drops a sliver)
local LINE_PX, UNDER_PX = 3, 5 -- the widths on screen: a zoom keeps them
local GOLD = Style.GOLD
local GOLD_ALPHA = 0.9
local UNDER = { 0.10, 0.07, 0.03, 0.8 }
local LEVEL_TYPE = "PIN_FRAME_LEVEL_QUEST_BLOB" -- over the map's art and fog, under its pins
-- A step of these kinds lands with no line across the land.
local TELEPORT = { hearth = true, portal = true }

---------------------------------------------------------------------------
-- The points.
---------------------------------------------------------------------------
-- A point of zone m on the shown map mapID (Geo.mapPoint): its own map, its continent, and a
-- capital on the zone map it lies in.
local place = Geo.mapPoint

-- Crossing c of the passes P (Contract P) on the shown map mapID -> nx, ny (0-1), or nil: its spot on
-- the map of the zone it leaves (Geo.mapPoint: that map, and the continent's), and on the map of the
-- zone it leads into through the continent (at that zone's edge, maybe a little outside it).
local function crossingPoint(db, mapID, P, c)
  local m, x, y = P.from[c], P.x[c], P.y[c]
  local nx, ny = place(db, mapID, m, x, y)
  if nx or mapID ~= P.to[c] or type(db) ~= "table" then return nx, ny end
  local continent, cx, cy = Geo.continentPoint(db, m, x, y)
  local shown = continent and db:zone(mapID)
  if not (shown and shown.continent == continent) then return nil end
  local zx, zy = Geo.fromContinent(db, mapID, cx, cy)
  if not zx then return nil end
  return zx / 100, zy / 100
end

-- The journey on the shown map mapID -> { { nx, ny, gap = true|nil }, ... } (0-1 on that map):
-- the player ({ mapID, x, y } or { mapID =, x =, y = }; nil or without a position: left out),
-- then each step's point in order: the crossings of the walk before it (step.via, with the passes
-- P; without P none), a turn-in's spot, a ride's departure and then its landing (`arrive`). Only
-- points on that map are listed: on a zone map those in the zone (and in a capital inside it, and
-- a crossing into it), on a continent map those on the continent. A segment joins a point to the one before it, unless
-- the point has gap: the first point, one whose point before in the journey is not on this map
-- (no line bridges what the map does not show), and the landing of a Hearthstone or a portal.
-- walked[i] true: step i's walk is drawn as dots, so its point has gap and its crossings are left out.
-- Pure: db is the data (Core/DB.lua), only read for a continent map and a crossing into a zone.
function JourneyMap.points(mapID, steps, player, db, P, walked)
  local out = {}
  if mapID == nil then return out end
  local joined = false -- the point before in the journey is on this map
  local function put(nx, ny, cut)
    if nx then
      out[#out + 1] = { nx, ny, gap = (cut or not joined) or nil }
      joined = true
    else
      joined = false
    end
  end
  local function add(m, x, y, cut)
    local nx, ny = place(db, mapID, m, x, y)
    put(nx, ny, cut)
  end
  if type(player) == "table" then add(Geo.unpackPoint(player)) end
  for i, s in ipairs(type(steps) == "table" and steps or {}) do
    if type(s) == "table" then
      local dotted = type(walked) == "table" and walked[i] == true
      local via = not dotted and type(P) == "table" and type(s.via) == "table" and s.via or nil
      for k = 1, via and #via or 0 do put(crossingPoint(db, mapID, P, via[k])) end
      add(s.mapID, s.x, s.y, dotted)
      local a = s.kind ~= "turnin" and s.arrive
      if type(a) == "table" then
        local m, x, y = Geo.unpackPoint(a)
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
-- the walking legs drawn as dots: walked[i] for step i's (the points), and the found walks
-- (JourneyWalks.walk) walks[1..nWalks]
local walked, walks, nWalks = {}, {}, 0
local dots = {}      -- the dot textures, made on first use
local dotsShown = 0  -- the dots in use: dots[1..dotsShown]
local noDots = false -- a dot could not be made: not tried again
local cx, cy, ox, oy = {}, {}, {}, {} -- a walk in canvas units, and its dots' places

local function data() return ns.Advisor and ns.Advisor.db end

-- The passes (Contract P), or nil.
local function passes()
  local Ps = ns.Passes
  local P = type(Ps) == "table" and call(Ps.get) or nil
  if type(P) == "table" then return P end
  return nil
end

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
  Style.mapLevel(frame, LEVEL_TYPE)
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

-- Dot i (UI/WayMap.lua's look, gold), made on first use; nil past MAP_MAX_DOTS or when none can be made.
local function dot(WM, i)
  local d = dots[i]
  if d or noDots or i > WAY.MAP_MAX_DOTS then return d end
  d = WM.newDot(frame, GOLD)
  if not d then
    noDots = true
    return nil
  end
  dots[i] = d
  return d
end

-- The found walks' dots on the shown map, a canvas of w x h, `spacing` apart along each from its
-- start, `size` wide -> how many are shown (at most MAP_MAX_DOTS).
local function placeDots(WM, w, h, spacing, size)
  local n, max = 0, WAY.MAP_MAX_DOTS
  for k = 1, nWalks do
    local walk = walks[k]
    local t = WM.transformOf(view.mapID, walk.cont)
    if t then
      for i = 1, walk.n do
        local nx, ny = WM.toMap(t, walk.x[i], walk.y[i])
        cx[i], cy[i] = nx * w, -ny * h
      end
      local c = WM.along(cx, cy, 1, walk.n, spacing, ox, oy, max - n, w, h)
      for i = 1, c do
        local d = dot(WM, n + 1)
        if not d then return n end
        n = n + 1
        d:SetSize(size, size)
        d:SetPoint("CENTER", frame, "TOPLEFT", ox[i], oy[i])
        d:Show()
      end
      if n >= max then return n end
    end
  end
  return n
end

-- The dots on a canvas of w x h at scale, in the way's spacing and size on screen; more than
-- MAP_MAX_DOTS on the view widen the spacing (WayMap.SPACING_GROWTH).
local function layDots(w, h, scale)
  local n = 0
  local WM = ns.UI.WayMap
  if nWalks > 0 and w and h and w > 0 and h > 0 and type(WM) == "table" and type(WM.newDot) == "function"
    and type(WM.transformOf) == "function" then
    local px = 1 / scale
    local spacing, size = WAY.MAP_DOT_PX * px, WAY.MAP_DOT_SIZE_PX * px
    n = placeDots(WM, w, h, spacing, size)
    while n >= WAY.MAP_MAX_DOTS do
      spacing = spacing * WM.SPACING_GROWTH
      n = placeDots(WM, w, h, spacing, size)
    end
  end
  for i = n + 1, dotsShown do dots[i]:Hide() end
  dotsShown = n
end

-- While the way's dots show (UI/WayMap.lua) to the journey's next stop, they are the first leg:
-- the line starts at that stop, with no player point. A way to anything else leaves the line
-- whole. UI/WayMap.lua may load after this file.
local function wayShows(step)
  local WM = ns.UI.WayMap
  return type(WM) == "table" and type(step) == "table" and WM.shows()
    and WM.leadsTo(step.mapID, step.x, step.y) or false
end

-- The legs drawn as dots: the first while the way's dots lead to its stop (byWay), and each later
-- one Core/JourneyWalks.lua found, while the setting wayMap is on (nil is on).
local function walkedLegs(steps, byWay)
  for i in pairs(walked) do walked[i] = nil end
  walked[1] = byWay or nil
  nWalks = 0
  local JW = ns.JourneyWalks
  if type(JW) ~= "table" or ns.Settings.get("wayMap") == false then return end
  for i = 2, #steps do
    local w = call(JW.walk, steps, i)
    if type(w) == "table" then
      walked[i] = true
      nWalks = nWalks + 1
      walks[nWalks] = w
    end
  end
end

-- The points on map mapID from the journey and the player's spot last read.
local function recompute(mapID)
  stale, view.mapID = false, mapID
  local db = data()
  local steps = Journey.steps(1)
  local byWay = wayShows(type(steps) == "table" and steps[1] or nil)
  walkedLegs(type(steps) == "table" and steps or {}, byWay)
  pts = JourneyMap.points(mapID, steps, not byWay and spot or nil, db, passes(), walked)
  playerOn = not byWay and place(db, mapID, spot.mapID, spot.x, spot.y) ~= nil
  view.byWay = byWay
  level()
end

-- The player moved: true when the line must be laid out again. On the shown map before and after,
-- only the line's start moves; coming onto or leaving it, the points are computed again; off it
-- both times, nothing changes.
local function moved(mapID)
  if view.byWay then return false end -- no player point to move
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
  local mapID, w, h, scale = Style.mapView(canvas)
  if stale or mapID ~= view.mapID then
    readSpot()
    recompute(mapID)
    layout(w, h, scale)
    layDots(w, h, scale)
    return
  end
  local resized = w ~= view.w or h ~= view.h or scale ~= view.scale
  waited = waited + (ns.Util.readableNumber(elapsed) or 0)
  local again = resized
  if waited >= SPOT_S and readSpot() and moved(mapID) then again = true end
  if again then layout(w, h, scale) end
  if resized then layDots(w, h, scale) end -- a move leaves the dots where they are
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

local function hasLines(f) return type(f.CreateLine) == "function" end

-- Our frame, placed under the canvas on first use (Style.mapFrame) -> the frame, or nil (no map
-- or canvas yet, in combat, or no Line API).
local function install()
  if frame ~= nil then return frame or nil end
  local f, c = Style.mapFrame(LEVEL_TYPE, hasLines)
  if not f then
    if c == "combat" then pending = true elseif c == "unusable" then frame = false end
    return nil
  end
  f:SetScript("OnUpdate", onUpdate)
  frame, canvas = f, c
  Style.onMapEvent("WorldMapOnShow", onMapShow, JourneyMap)
  local WM = ns.UI.WayMap
  if type(WM) == "table" then WM.onChange(function() stale = true end) end -- a way came or went
  local JW = ns.JourneyWalks
  if type(JW) == "table" then call(JW.onChange, function() stale = true end) end -- a leg's search ended
  return f
end

-- Shown while a journey runs (its points computed again at the next update), hidden otherwise.
-- Core/JourneyWalks.lua is told the journey's steps: the legs to search.
local function sync()
  local JW = ns.JourneyWalks
  if type(JW) == "table" then call(JW.want, Journey.active() and Journey.steps(1) or nil) end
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
