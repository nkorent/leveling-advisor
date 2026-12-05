local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.WayMap = ns.UI.WayMap or {}

-- The way (Core/Way.lua, Contract W) on the world map (0.10.0): gold dots 12 px apart on screen
-- along it, from the first point still ahead (w.first) to its end, on the map shown.
--   * WayMap.transform / toMap / along: the pure part. The world (x north, y west, in yards) to a
--     map's 0-1 from its two corners, and the dots' places along a polyline.
--   * The dots: discs (Style.DISC, tinted Style.GOLD, or Style.REVIVE on the way back to the
--     corpse: w.corpse, 1.1.1) on our own frame under
--     WorldMapFrame:GetCanvas(), one pooled texture each, at most MAX_DOTS, 6 px wide whatever
--     the zoom.
--   * The Turn-in journey's legs (UI/JourneyMap.lua, 1.3.0) are drawn with the same parts: the pure
--     ones, a map's transform from its corners as read here (WayMap.transformOf), the dot
--     (WayMap.newDot) and SPACING_GROWTH.
-- As JourneyMap does it (see there for why): no data provider, no pin, no hook, nothing written to
-- the map's frames. Our frame (Style.mapFrame) goes under the canvas with all its points on it
-- and the mouse off, so a pan moves it along. Its OnUpdate runs only while the frame is visible
-- (the map open, a way showing) and lays the dots out again when the way's version or first, its
-- start (Way.progressed), the shown map, the canvas size or the zoom changed; no table is made
-- per update. Nothing is drawn with no way, with the setting wayMap off (nil is on), without
-- C_Map's corner API, on a map of another continent than the way's, or without the map. Placing
-- the frame waits for the end of combat. The sizes are Tuning.WAY's MAP_DOT_PX, MAP_DOT_SIZE_PX
-- and MAP_MAX_DOTS.
local WayMap = ns.UI.WayMap
local Style = ns.UI.Style
local WAY = ns.Tuning.WAY
local call = ns.Util.call
local number = ns.Util.readableNumber

WayMap.DOT_SPACING_PX = WAY.MAP_DOT_PX -- between dots on screen: a zoom and a map change keep it
WayMap.TARGET_TOL_YD = 5   -- a stop this close to the way's target is where the way leads
-- Regions cannot be destroyed: the pool never holds more dots than this.
WayMap.MAX_DOTS = WAY.MAP_MAX_DOTS
-- A way with more dots than MAX_DOTS on the view is spaced wider by this (the journey's legs too).
WayMap.SPACING_GROWTH = 1.5
local SPACING_GROWTH = WayMap.SPACING_GROWTH
local DOT_PX = WAY.MAP_DOT_SIZE_PX -- a dot's width on screen: a zoom keeps it
local LEVEL_TYPE = "PIN_FRAME_LEVEL_QUEST_BLOB" -- over the map's art and fog, under its pins
local sqrt = math.sqrt

---------------------------------------------------------------------------
-- The pure part.
---------------------------------------------------------------------------
-- The transform of a map from its corners' world places: (0,0) is world (x0, y0), (1,1) is (x1, y1)
-- (C_Map.GetWorldPosFromMapPos) -> { left, right, top, bottom }, or nil for a missing or flat map.
function WayMap.transform(x0, y0, x1, y1)
  if type(x0) ~= "number" or type(y0) ~= "number" or type(x1) ~= "number" or type(y1) ~= "number"
    or x0 == x1 or y0 == y1 then
    return nil
  end
  return { left = y0, right = y1, top = x0, bottom = x1 }
end

-- A world place on the map: its 0-1 x and y (outside 0-1 when off the map). Map x runs against
-- world y, and map y against world x.
function WayMap.toMap(t, wx, wy)
  return (t.left - wy) / (t.left - t.right), (t.top - wx) / (t.top - t.bottom)
end

-- Whether (x, y) is inside the canvas rectangle (x 0..w, y -h..0), or always without w.
local function keep(x, y, w, h)
  return not w or (x >= 0 and x <= w and y <= 0 and y >= -h)
end

-- Dots every `spacing` along the polyline of points first..n (xs, ys), the first at the first
-- point, or `phase` along from it (0 <= phase < spacing) -> ox[1..c], oy[1..c] filled, and c (at
-- most max: a result of max may mean more were left out). With w and h only the dots inside the
-- canvas rectangle (x 0..w, y -h..0) are kept and counted; the walk still passes the rest.
function WayMap.along(xs, ys, first, n, spacing, ox, oy, max, w, h, phase)
  if first < 1 or n < first or max < 1 then return 0 end
  local c = 0
  local need = phase or 0 -- from the start of the leg to the next dot
  if need <= 0 then
    local x0, y0 = xs[first], ys[first]
    if keep(x0, y0, w, h) then
      c = 1
      ox[1], oy[1] = x0, y0
    end
    need = spacing
  end
  for i = first + 1, n do
    local ax, ay, bx, by = xs[i - 1], ys[i - 1], xs[i], ys[i]
    local len = sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local t = need
    while t <= len do
      local x, y = ax + (bx - ax) * t / len, ay + (by - ay) * t / len
      if keep(x, y, w, h) then
        if c >= max then return c end
        c = c + 1
        ox[c], oy[c] = x, y
      end
      t = t + spacing
    end
    need = t - len
  end
  return c
end

---------------------------------------------------------------------------
-- Whether a way shows, and who is told when that changes.
---------------------------------------------------------------------------
local told = {} -- fn(): the way, or whether it shows, changed (JourneyMap)

-- Called when a way is set or cleared, and when the setting changes.
function WayMap.onChange(fn)
  told[#told + 1] = fn
end

-- The way, or nil.
local function current()
  local Way = ns.Way
  if type(Way) ~= "table" then return nil end
  local w = call(Way.current)
  if type(w) == "table" then return w end
  return nil
end

-- Whether the way leads to map point (x, y: 0-100) of map mapID: its target (w.tx, w.ty, world
-- yards on the way's continent) is within TARGET_TOL_YD of that point's world place, and the way
-- reaches it (not w.partial: 1.3.0, a way that stops short where a piece was not found).
function WayMap.leadsTo(mapID, x, y)
  local w = current()
  local tx, ty = w and number(w.tx), w and number(w.ty)
  local px, py = number(x), number(y)
  if not (tx and ty and px and py and WayMap.corner) or w.partial == true then return false end
  local continent, wx, wy = WayMap.corner(mapID, px / 100, py / 100)
  if continent ~= w.mapID then return false end
  local tol = WayMap.TARGET_TOL_YD
  return math.abs(wx - tx) <= tol and math.abs(wy - ty) <= tol
end

-- Whether a way exists and the player has not turned it off on the map (nil is on).
function WayMap.shows()
  return current() ~= nil and ns.Settings.get("wayMap") ~= false
end

---------------------------------------------------------------------------
-- The map's corners, once per map.
---------------------------------------------------------------------------
local corners = {} -- mapID -> { continent, transform }; only what was read

-- Map mapID's world place at its map point (px, py) -> continent, x, y; nil without the API.
local corner = ns.Util.worldPos
WayMap.corner = corner

-- Map mapID's transform when the map lies on `continent`; nil otherwise or when unreadable.
local function transformOf(mapID, continent)
  local c = corners[mapID]
  if not c then
    local c0, x0, y0 = corner(mapID, 0, 0)
    local c1, x1, y1 = corner(mapID, 1, 1)
    local t = c0 and c0 == c1 and WayMap.transform(x0, y0, x1, y1)
    if not t then return nil end
    c = { c0, t }
    corners[mapID] = c
  end
  if c[1] ~= continent then return nil end
  return c[2]
end
WayMap.transformOf = transformOf -- UI/JourneyMap.lua's dots read the same corners

---------------------------------------------------------------------------
-- The dots.
---------------------------------------------------------------------------
local frame          -- our frame under the canvas; nil: not placed yet; false: no dots can show
local canvas         -- WorldMapFrame:GetCanvas()
local pending = false -- a way came in combat: the frame is placed after it
local pool = {}      -- the dot textures, made on first use
local shown = 0      -- the dots in use: pool[1..shown]
local noDots = false -- a texture could not be made: not tried again
local cx, cy = {}, {} -- the way's points in canvas units, and then the dots' places
local dx, dy = {}, {}
local view = {}      -- what is laid out: version, first, mapID, w, h, scale
local tint = Style.GOLD -- the pool's colour: Style.REVIVE on the way back to the corpse (w.corpse)

-- A dot of the way's look on frame f: a disc (Style.DISC) on its OVERLAY layer, tinted c ->
-- the texture, or nil when none can be made. UI/JourneyMap.lua's dots are these too.
function WayMap.newDot(f, c)
  local ok, t = pcall(Style.texture, f, "OVERLAY", nil, Style.DISC)
  if not ok or type(t) ~= "table" then return nil end
  t:SetVertexColor(c[1], c[2], c[3])
  return t
end

local function dot(i)
  local d = pool[i]
  if d or noDots or i > WayMap.MAX_DOTS then return d end
  local t = WayMap.newDot(frame, tint)
  if not t then
    noDots = true
    return nil
  end
  pool[i] = t
  return t
end

-- The pool in way w's colour: painted again only when it changes (a new way).
local function paint(w)
  local c = w.corpse == true and Style.REVIVE or Style.GOLD
  if c == tint then return end
  tint = c
  for i = 1, #pool do pool[i]:SetVertexColor(c[1], c[2], c[3]) end
end

-- The dots of way w on map mapID, a canvas of cw x ch at scale: canvas units, spaced
-- DOT_SPACING_PX / scale along the way as drawn there, the size the same: a zoom keeps both on
-- screen. They sit at whole spacings back from the way's end, so a start that moves with the
-- player (Way.progressed) never moves them. More dots than MAX_DOTS on the view widen the
-- spacing; the far end is never cut.
local function layout(w, mapID, cw, ch, scale)
  paint(w)
  local n = 0
  local t = mapID and cw and ch and cw > 0 and ch > 0 and transformOf(mapID, w.mapID)
  if t then
    local k, length = 0, 0
    for i = w.first, w.n do
      k = k + 1
      local nx, ny = WayMap.toMap(t, w.x[i], w.y[i])
      cx[k], cy[k] = nx * cw, -ny * ch
      if k > 1 then length = length + sqrt((cx[k] - cx[k - 1]) ^ 2 + (cy[k] - cy[k - 1]) ^ 2) end
    end
    local px = 1 / scale
    local spacing = WayMap.DOT_SPACING_PX * px
    local max = WayMap.MAX_DOTS
    n = WayMap.along(cx, cy, 1, k, spacing, dx, dy, max, cw, ch, length % spacing)
    while n >= max do
      spacing = spacing * SPACING_GROWTH
      n = WayMap.along(cx, cy, 1, k, spacing, dx, dy, max, cw, ch, length % spacing)
    end
    local size = DOT_PX * px
    for i = 1, n do
      local d = dot(i)
      if not d then
        n = i - 1
        break
      end
      d:SetSize(size, size)
      d:SetPoint("CENTER", frame, "TOPLEFT", dx[i], dy[i])
      d:Show()
    end
  end
  for i = n + 1, shown do pool[i]:Hide() end
  shown = n
end

local function update()
  local w = current()
  if not w then return end -- the frame is hidden then (sync)
  local mapID, cw, ch, scale = Style.mapView(canvas)
  local version, first = w.version, w.first
  if version ~= view.version or first ~= view.first or mapID ~= view.mapID
    or cw ~= view.w or ch ~= view.h or scale ~= view.scale then
    view.version, view.first, view.mapID, view.w, view.h, view.scale = version, first, mapID, cw, ch, scale
    layout(w, mapID, cw, ch, scale)
  end
end

-- An error is reported once, not once a frame: the dots are off until the next reload.
local function onUpdate(self)
  local ok, err = pcall(update)
  if ok then return end
  frame = false
  self:SetScript("OnUpdate", nil)
  self:Hide()
  ns.Util.report(err)
end

local function hasTextures(f) return type(f.CreateTexture) == "function" end

-- Our frame, placed under the canvas on first use (Style.mapFrame) -> the frame, or nil (no map
-- or canvas yet, in combat, or no textures).
local function install()
  if frame ~= nil then return frame or nil end
  local f, c = Style.mapFrame(LEVEL_TYPE, hasTextures)
  if not f then
    if c == "combat" then pending = true elseif c == "unusable" then frame = false end
    return nil
  end
  f:SetScript("OnUpdate", onUpdate)
  frame, canvas = f, c
  return f
end

-- Shown while a way shows (laid out again at the next update), hidden otherwise.
local function sync()
  for i = 1, #told do ns.Util.safe(told[i]) end
  if not WayMap.shows() then
    if frame then frame:Hide() end
    return
  end
  local f = install()
  if not f then return end
  view.version = nil -- the way may be a new one
  f:Show()
end

-- The way's start moved with the player: laid out again at the next update.
local function onProgress() view.first = nil end

-- Listens to ns.Way (Core/Way.lua; a spec's stand-in replaces it): once per table.
local hookedTo
function WayMap.hook()
  local Way = ns.Way
  if hookedTo == Way or type(Way) ~= "table" or type(Way.onChange) ~= "function" then return end
  hookedTo = Way
  Way.onChange(sync)
  if type(Way.progressed) == "function" then Way.progressed(onProgress) end
  sync()
end

if type(ns.Settings) == "table" then
  ns.Settings.onChange(function(key)
    if key == "wayMap" then sync() end
  end)
end
ns.Events.on("PLAYER_LOGIN", WayMap.hook)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if not pending then return end
  pending = false
  sync()
end)
ns.Events.on("ADDON_LOADED", function(name)
  if name == "Blizzard_WorldMap" and frame == nil then sync() end
end)
WayMap.hook()
