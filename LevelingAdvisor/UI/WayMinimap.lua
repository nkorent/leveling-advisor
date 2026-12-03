local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.WayMinimap = ns.UI.WayMinimap or {}
local WayMinimap = ns.UI.WayMinimap
local call, method = ns.Util.call, ns.Util.method
local number, readable = ns.Util.readableNumber, ns.Util.readable

-- The way on the minimap (0.10.0; docs/superpowers/specs/2026-12-03-map-trail-design.md,
-- "Drawing"): gold dots along the walking way to the guide's waypoint (Core/Way.lua, the plan's
-- Contract W), light brown (Style.REVIVE) on the way back to the corpse (w.corpse, 1.1.1).
--   * The frame: ours, a child of Minimap with all its points on it, one level up (over the map's
--     art, under its buttons), the mouse off. Nothing is written to Minimap: no script, no hook,
--     no zoom, no ping. A hidden minimap hides our frame, and the client then runs no OnUpdate.
--   * Scale: k = (Minimap:GetWidth() / 2) / C_Minimap.GetViewRadius() px per yard. The radius
--     already follows the zoom and indoors, so there are no zoom tables.
--   * Rotation: with the CVar rotateMinimap on, unless C_Minimap.IsRotateMinimapIgnored(), the
--     map turns so the facing (GetPlayerFacing) is up; no facing then, no dots.
--   * The dots: DOT_GAP_PX apart on the screen at every zoom, i.e. DOT_GAP_PX / k yards along the
--     way: a dense line close in, no clutter far out. They sit at whole multiples of that spacing
--     back from the way's end, so they stay put on the ground as the player walks, also while
--     Core/Way.lua moves the way's start (point w.first) to the player's place on it. They run
--     from the player's spot on the leg into point w.first to the farthest point of the way inside
--     the round edge (further on when the way leaves the circle and comes back). When that part
--     needs more than MAX_DOTS, the spacing widens by whole steps of DOT_GAP_PX: the part inside
--     the edge is never cut short. The sizes are Tuning.WAY's MINIMAP_DOT_PX and MINIMAP_MAX_DOTS.
--     The way back to the corpse ends CORPSE_CLEAR_PX short of it: our frame is over the
--     minimap's own icons, and the client's tombstone there stays clear.
--   * The round edge: a dot past it, less its size, is hidden in our code (Minimap clips no
--     child). A square-minimap addon would cut the corners: an accepted limit.
--   * Updates: an OnUpdate while a way exists and the setting wayMinimap is on (nil is on), at
--     most 30 a second. Each reads the player's spot, the width, the radius, the rotation and the
--     facing, and returns at once when none of them nor the way changed; else it finds how far the
--     way stays inside the edge (only the legs that can come that near) and places the dots, a
--     few multiplies and one SetPoint each. It makes no table and no closure.
--   * Nothing shows in an instance (no UnitPosition), on another continent than the way's, or
--     without Minimap, C_Minimap.GetViewRadius or UnitPosition. A fault stops the updates with one
--     report; the next way or setting change starts them again.

local MAX_DOTS = ns.Tuning.WAY.MINIMAP_MAX_DOTS -- the pool's cap: regions cannot be destroyed
local DOT_GAP_PX = ns.Tuning.WAY.MINIMAP_DOT_PX -- px between two dots on the minimap, at every zoom
local DOT_PX = 5 -- a dot's size on the minimap
local CORPSE_CLEAR_PX = 8 -- no dot this close to the corpse: half the client's tombstone and more
local INTERVAL = 1 / 30 -- s between updates: at most 30 a second
local GOLD, REVIVE, DISC = ns.UI.Style.GOLD, ns.UI.Style.REVIVE, ns.UI.Style.DISC

---------------------------------------------------------------------------
-- The math (pure). World positions: x grows to the north, y to the west, in yards. Offsets from
-- the minimap's centre (the player): right and up, in px.
---------------------------------------------------------------------------
-- px per yard for a minimap `width` px wide that shows `radius` yards each way, or nil.
function WayMinimap.scale(width, radius)
  if not (width and radius and width > 0 and radius > 0) then return nil end
  return width / 2 / radius
end

-- The sin and cos of the facing the minimap turns by (radians, 0 = north, counter-clockwise),
-- or nil without a facing. Not rotating is sin 0, cos 1.
function WayMinimap.turn(facing)
  if type(facing) ~= "number" or facing ~= facing then return nil end
  return math.sin(facing), math.cos(facing)
end

-- The world spot (wx, wy) seen from the player at (px, py) on a minimap of k px per yard, turned
-- by the facing whose sin and cos are s, c.
function WayMinimap.offset(px, py, wx, wy, k, s, c)
  local e, n = py - wy, wx - px -- yards east and north of the player
  return (e * c + n * s) * k, (n * c - e * s) * k
end

-- Whether a dot at offset (x, y) lies within the round edge of a minimap `width` px wide.
function WayMinimap.inside(x, y, width)
  local r = width / 2 - DOT_PX
  return r > 0 and x * x + y * y <= r * r
end

---------------------------------------------------------------------------
-- State: none of it is made per update.
---------------------------------------------------------------------------
local frame -- WayMinimap.frame, made at login
local dots, lit = {}, {} -- the pool's textures, and whether each is shown
local used = 0 -- dots[1..used] were placed by the last draw (some hidden by the edge)
local cum = {} -- cum[i]: yards along the way from point 1 to point i, for the way `measured`
local measured, mFirst, mX, mY -- that way's version, and its start then (w.first and its place)
local ticking = false -- the OnUpdate is set
local elapsed = 0
local tint = GOLD -- the pool's colour: REVIVE on the way back to the corpse (w.corpse)
-- what the dots show: the spot, scale, turn, width, way version and first point
local lastX, lastY, lastK, lastS, lastC, lastW, lastVersion, lastFirst

local function hideDots()
  for i = 1, used do
    if lit[i] then
      dots[i]:Hide()
      lit[i] = false
    end
  end
  used = 0
  lastVersion = nil -- the next update draws
end

-- Texture i of the pool, made on first use.
local function dot(i)
  local t = dots[i]
  if t then return t end
  t = frame:CreateTexture(nil, "OVERLAY")
  t:SetTexture(DISC)
  t:SetSize(DOT_PX, DOT_PX)
  t:SetVertexColor(tint[1], tint[2], tint[3])
  t:Hide()
  dots[i], lit[i] = t, false
  return t
end

-- The pool in way w's colour: painted again only when it changes (a new way).
local function paint(w)
  local c = w.corpse == true and REVIVE or GOLD
  if c == tint then return end
  tint = c
  for i = 1, #dots do dots[i]:SetVertexColor(c[1], c[2], c[3]) end
end

-- Dot i at offset (x, y), or hidden past the round edge.
local function place(i, x, y, width)
  local t = dot(i)
  if not WayMinimap.inside(x, y, width) then
    if lit[i] then
      t:Hide()
      lit[i] = false
    end
    return
  end
  t:SetPoint("CENTER", frame, "CENTER", x, y)
  if not lit[i] then
    t:Show()
    lit[i] = true
  end
end

local function measure(w)
  local x, y = w.x, w.y
  cum[1] = 0
  for i = 2, w.n do
    local dx, dy = x[i] - x[i - 1], y[i] - y[i - 1]
    cum[i] = cum[i - 1] + math.sqrt(dx * dx + dy * dy)
  end
  measured, mFirst = w.version, w.first
  mX, mY = x[mFirst], y[mFirst]
end

-- How far along the way its farthest point within r yards of the player at (px, py) lies, from
-- the player's spot on the leg into point i (t of the way along it, d0 along the way) on; d0 when
-- none. Past `stop` no point of the way comes within r: the way's end is too far from the player
-- for the way left, so most of a long way is never looked at.
local function reach(w, i, t, d0, px, py, r)
  local n, x, y = w.n, w.x, w.y
  local ex, ey = x[n] - px, y[n] - py
  local stop = cum[n] - (math.sqrt(ex * ex + ey * ey) - r)
  local far, from, r2 = d0, t, r * r
  while i <= n and cum[i - 1] < stop do
    -- the leg from point i - 1 at u = 0 to point i at u = 1 is within r for u in [u1, u2]
    local ax, ay = x[i - 1] - px, y[i - 1] - py
    local dx, dy = x[i] - x[i - 1], y[i] - y[i - 1]
    local a, b = dx * dx + dy * dy, ax * dx + ay * dy
    local disc = b * b - a * (ax * ax + ay * ay - r2)
    if a > 0 and disc >= 0 then
      local q = math.sqrt(disc)
      local u1, u2 = (-b - q) / a, (-b + q) / a
      if u2 >= from and u1 <= 1 then
        far = cum[i - 1] + (u2 < 1 and u2 or 1) * (cum[i] - cum[i - 1])
      end
    end
    from = 0
    i = i + 1
  end
  return far
end

-- The dots ahead of the player at (px, py): from their spot on the leg into point w.first to the
-- farthest point of the way inside the round edge, DOT_GAP_PX apart (or a whole multiple of it,
-- so MAX_DOTS cover that part), at whole spacings back from the way's end. A new way, or a start
-- moved (w.first, or the point there), is measured again.
local function draw(w, px, py, k, s, c, width)
  paint(w)
  local f = w.first
  if w.version ~= measured or f ~= mFirst or w.x[f] ~= mX or w.y[f] ~= mY then measure(w) end
  local n, x, y = w.n, w.x, w.y
  local i = w.first
  if not i or i < 2 then i = 2 end
  local r = (width / 2 - DOT_PX) / k -- the round edge, in yards from the player
  local count = 0
  if i <= n and r > 0 then
    -- how far along the way the player is: their spot on the leg from point i - 1 to i
    local ax, ay = x[i - 1], y[i - 1]
    local len = cum[i] - cum[i - 1]
    local t = 0
    if len > 0 then
      t = ((px - ax) * (x[i] - ax) + (py - ay) * (y[i] - ay)) / (len * len)
      if t < 0 then t = 0 elseif t > 1 then t = 1 end
    end
    local d0 = cum[i - 1] + t * len
    local far = reach(w, i, t, d0, px, py, r)
    if w.corpse == true and far > cum[n] - CORPSE_CLEAR_PX / k then far = cum[n] - CORPSE_CLEAR_PX / k end
    local gap = DOT_GAP_PX / k
    local spacing = gap * math.max(1, math.ceil((far - d0) / (MAX_DOTS * gap)))
    -- the first whole spacing back from the end that lies past the player
    local at = cum[n] - math.ceil((cum[n] - d0) / spacing - 1) * spacing
    if at <= d0 then at = at + spacing end
    while count < MAX_DOTS and at <= far do
      while i < n and cum[i] < at do i = i + 1 end
      local a = cum[i - 1]
      local f = (at - a) / (cum[i] - a) -- cum[i - 1] < at <= cum[i]
      local dx, dy = WayMinimap.offset(px, py, x[i - 1] + (x[i] - x[i - 1]) * f,
        y[i - 1] + (y[i] - y[i - 1]) * f, k, s, c)
      count = count + 1
      place(count, dx, dy, width)
      at = at + spacing
    end
  end
  for j = count + 1, used do
    if lit[j] then
      dots[j]:Hide()
      lit[j] = false
    end
  end
  used = count
end

---------------------------------------------------------------------------
-- Showing, hiding and the update.
---------------------------------------------------------------------------
local onUpdate -- below

local function hide()
  hideDots()
  if ticking then
    frame:SetScript("OnUpdate", nil)
    ticking = false
  end
  frame:Hide()
end

-- Whether the minimap turns with the player: the CVar, unless the client ignores it.
local function rotating()
  local M, CV = C_Minimap, C_CVar
  if type(M) == "table" and readable(call(M.IsRotateMinimapIgnored)) == true then return false end
  local get = type(CV) == "table" and CV.GetCVarBool or GetCVarBool
  return readable(call(get, "rotateMinimap")) == true
end

local function tick()
  local Way = ns.Way
  local w = type(Way) == "table" and call(Way.current) or nil
  if type(w) ~= "table" then
    hide()
    return
  end
  local px, py, here = ns.Util.playerWorld()
  local width = number(method(Minimap, "GetWidth"))
  local M = C_Minimap
  local k = WayMinimap.scale(width, type(M) == "table" and number(call(M.GetViewRadius)) or nil)
  local s, c = 0, 1
  if rotating() then s, c = WayMinimap.turn(number(call(GetPlayerFacing))) end
  if not (px and py and k and s) or here ~= w.mapID then
    hideDots()
    return
  end
  if px == lastX and py == lastY and k == lastK and s == lastS and c == lastC and width == lastW
    and w.version == lastVersion and w.first == lastFirst then return end
  lastX, lastY, lastK, lastS, lastC, lastW, lastVersion, lastFirst = px, py, k, s, c, width, w.version, w.first
  draw(w, px, py, k, s, c, width)
end

function onUpdate(_, dt)
  elapsed = elapsed + (type(dt) == "number" and dt or 0)
  if elapsed < INTERVAL then return end
  elapsed = 0
  local ok, err = pcall(tick)
  if not ok then
    hide()
    ns.Util.report(err)
  end
end

-- Shown and updating while a way exists and the setting is on; else hidden, with no OnUpdate.
local function sync()
  if not frame then return end
  local Way = ns.Way
  local w = ns.Settings.get("wayMinimap") ~= false and type(Way) == "table" and call(Way.current) or nil
  if type(w) ~= "table" then
    hide()
    return
  end
  lastVersion = nil
  frame:Show()
  if not ticking then
    elapsed = INTERVAL -- the next frame draws
    frame:SetScript("OnUpdate", onUpdate)
    ticking = true
  end
end

---------------------------------------------------------------------------
-- Build and wiring.
---------------------------------------------------------------------------
local function build()
  local M = C_Minimap
  if type(Minimap) ~= "table" or type(CreateFrame) ~= "function" or type(UnitPosition) ~= "function"
    or type(M) ~= "table" or type(M.GetViewRadius) ~= "function" then return nil end
  local f = CreateFrame("Frame", nil, Minimap)
  f:Hide()
  f:SetAllPoints(Minimap)
  f:EnableMouse(false)
  local level = number(method(Minimap, "GetFrameLevel"))
  if level then f:SetFrameLevel(level + 1) end
  return f
end

if type(ns.Settings) == "table" then
  ns.Settings.onChange(function(key)
    if key == "wayMinimap" then sync() end
  end)
end
ns.Init.onReady(function()
  local f = ns.Util.safe(build)
  if type(f) ~= "table" then return end
  frame = f
  WayMinimap.frame = f
  local Way = ns.Way
  if type(Way) == "table" and type(Way.onChange) == "function" then Way.onChange(sync) end
  sync()
end)
