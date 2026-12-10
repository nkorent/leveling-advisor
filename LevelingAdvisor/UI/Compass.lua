local addonName, ns = ...; ns.UI = ns.UI or {}; ns.UI.Compass = ns.UI.Compass or {}
local Compass = ns.UI.Compass
local call, method = ns.Util.call, ns.Util.method
local number, readable = ns.Util.readableNumber, ns.Util.readable
local L, Locale = ns.L, ns.Locale
local Style = ns.UI.Style

-- The on-screen compass (0.7.0; docs/superpowers/specs/2026-11-29-compass-design.md): a small
-- frame of our own at the top of the screen that points at the guide's waypoint.
--   * The look is the game's waypoint (Blizzard_QuestNavigation's SuperTrackedFrame): the icon it
--     shows for a user waypoint (Waypoint-MapPin-Tracked, the player's map pin; else
--     Navigation-Tracked-Icon, else our shield) with the Navigation-Tracked-Arrow (else the
--     minimap arrow) on a circle round it, turned towards the target from where the player faces.
--     Under it the distance ("230 yd") and, small and dim, the step's words (the section's first
--     line: Model.boxWords, or the title it heads the step with), at most WORDS_W wide. No
--     background, no border.
--   * The frame is the circle alone and never changes size, so the icon stays put whatever point
--     a drag saved; the lines hang under it, and the clamp rect takes them in, so no drag pushes
--     them off the screen.
--   * Its size is the setting compassScale (0.7.1): the frame's scale. Its spot is kept in screen px
--     (Style.mover, scaled), so a new size never moves it.
--   * It shows while the guide runs and its waypoint is up (UI/Guide.lua, MapPins.taskPlace):
--     at once on Resume, on turning the guide on, when a journey starts and on every new target.
--     It hides when the player is within MapPins.ARRIVAL_YARDS (until the next target), except at an
--     objective's area (1.5.0): it then says "Kill Young Panther around this area 3/10", with no
--     arrow or distance, until the player is Tuning.WAY.COMPASS_AREA_YD away or the target changes. It
--     also hides when the
--     guide is paused or off, without a target, and with the setting "compass" off.
--   * While the player is a ghost (1.1.1, MapPins.wayTarget) it points at the corpse instead and
--     its words are "Run back to your corpse"; with the corpse not found it hides. The distance is
--     then the world positions' alone.
--   * Direction: the bearing from the player to the target in world coordinates (UnitPosition,
--     C_Map.GetWorldPosFromMapPos: x grows to the north, y to the west), less GetPlayerFacing
--     (0 = north, counter-clockwise). Texture:SetRotation turns counter-clockwise, as
--     SuperTrackedFrame's SetRotation(-angle) of an angle measured clockwise from up.
--   * Along the way (1.3.0, Contract C): while the way on the map (Core/Way.lua) leads to this
--     target on the player's continent and the player is on it (within Tuning.WAY.OFF_YD of its
--     start w.first, the player's place on it), the bearing is to the way's point
--     COMPASS_AHEAD_YD along it from there (Compass.ahead), so the arrow follows the road through
--     the passes. Without a way, off it, or without Core/Way (an update applied with a /reload
--     only): at the target, as before. The distance stays the target's.
--   * Distance: C_Navigation.GetDistance while our waypoint is super-tracked and the game has a
--     target (GetTargetState in range or occluded), else from the world positions.
--   * Without a readable facing or position (an instance) the arrow hides; on another
--     continent the arrow and the distance hide and the words stay.
--   * Cost: an OnUpdate only while it is shown, at most 20 updates a second, with no tables
--     made per update. Nothing runs while it is hidden.
--   * Insecure and never protected: it shows and turns in combat; a new place waits for the
--     end of the fight (Style.mover: a drag saves compassPos per account).
-- Every client API is optional; a value the client keeps secret is never compared.

local NAME = "LevelingAdvisorCompass"
-- the icon: the game's user waypoint pin, else its quest waypoint icon, else ICON_FILE
local ICON_ATLASES = { "Waypoint-MapPin-Tracked", "Navigation-Tracked-Icon" }
local ARROW_ATLAS = "Navigation-Tracked-Arrow"
local ICON_FILE = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\PinShield"
local ARROW_FILE = "Interface\\Minimap\\MinimapArrow"
local ICON = 28 -- px: the icon's longer side, and the arrow's distance from the icon's centre
local ARROW = 16 -- px: the fallback arrow
local DEFAULT_Y = -40 -- px from the top of the screen: under the minimap row
local INTERVAL = 0.05 -- s between updates: 20 a second
local TURN = 0.005 -- rad: a smaller turn leaves the arrow as it is
local TEXT_GAP = 2 -- px between the distance and the words
local WORDS_W = 220 -- px: the words' widest; longer words are cut short with "..."
local LINE_H = 14 -- px: a line of text, when the client cannot say
local DIM = { 0.62, 0.62, 0.62 } -- the words: the section's dim colour
local TWO_PI = 2 * math.pi
local SAME_TARGET_YD = 1 -- the way's target and ours: one spot's world place, both from Util.placeWorld
local NAV = type(Enum) == "table" and type(Enum.NavigationState) == "table" and Enum.NavigationState or {}
local OCCLUDED, IN_RANGE = NAV.Occluded or 1, NAV.InRange or 2

---------------------------------------------------------------------------
-- The math (pure). World coordinates: x grows to the north, y to the west. Angles in radians,
-- 0 = north and counter-clockwise, as GetPlayerFacing gives them.
---------------------------------------------------------------------------
local function finite(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- The bearing from the player (px, py) to the target (tx, ty), in (-pi, pi]: 0 north, pi/2
-- west, -pi/2 east, pi south. nil at the target itself or without numbers.
function Compass.bearing(px, py, tx, ty)
  if not (finite(px) and finite(py) and finite(tx) and finite(ty)) then return nil end
  local dx, dy = tx - px, ty - py
  if dx == 0 and dy == 0 then return nil end
  return math.atan2(dy, dx)
end

-- Where the target is from where the player faces, in (-pi, pi]: 0 ahead, pi/2 to the left,
-- -pi/2 to the right, pi behind. nil without a bearing or a facing.
function Compass.relative(bearing, facing)
  if not (finite(bearing) and finite(facing)) then return nil end
  local r = (bearing - facing) % TWO_PI
  if r > math.pi then r = r - TWO_PI end
  return r
end

-- Yards between two world positions, or nil without numbers.
function Compass.distance(px, py, tx, ty)
  if not (finite(px) and finite(py) and finite(tx) and finite(ty)) then return nil end
  return ns.Util.dist(px, py, tx, ty)
end

-- The point yd (> 0) along the way w (Contract W: w.x, w.y, w.n) from its start w.first, or its
-- last point when the rest is shorter; nil when no point is left from w.first. No table made.
function Compass.ahead(w, yd)
  local X, Y, n, i = w.x, w.y, w.n, w.first
  if not (i and n and i >= 1 and i <= n) then return nil end
  local x, y, left = X[i], Y[i], yd
  while i < n do
    local nx, ny = X[i + 1], Y[i + 1]
    local d = ns.Util.dist(x, y, nx, ny)
    if d > 0 and d >= left then
      local t = left / d
      return x + (nx - x) * t, y + (ny - y) * t
    end
    left, x, y, i = left - d, nx, ny, i + 1
  end
  return x, y
end

-- The arrow's offset from the icon's centre for a turn `rel` (Compass.relative): on a circle of
-- `radius` px, straight up for 0, to the left for pi/2.
function Compass.arrowOffset(rel, radius)
  return -math.sin(rel) * radius, math.cos(rel) * radius
end

---------------------------------------------------------------------------
-- State.
---------------------------------------------------------------------------
local frame -- Compass.frame, made at login
local mover -- Style.mover
local place -- the guide's waypoint it points at (MapPins' spot { mapID, x, y }, 0-100), or nil
local tcont, tx, ty -- that spot's continent and world position, or nil
local reached = false -- the player arrived at `place`: hidden until the next target
-- At an objective's area (1.5.0, the owner: "kad dodem do nekog podrucja, pise 'kill XXXX around
-- this area'"): the words say what to do there with its count, and no arrow or distance shows,
-- until the player is Tuning.WAY.COMPASS_AREA_YD away (then it hides, as `reached`) or the target
-- changes. areaWords: those words for the current objective target, nil for any other.
local area, areaWords = false, nil
local navOurs = false -- our waypoint is super-tracked: C_Navigation's distance is ours
local ticking = false -- the OnUpdate is set
local elapsed = 0
local diameter = 2 * ICON -- px: the circle the arrow turns on, the frame's width and height
local arrowOn, lastRel = false, nil
local distanceOn, shownYards = false, nil
local wordsText -- the words shown, or nil
local land = "unknown" -- the player's continent against the target's: "same", "other" (debug)
local look = "atlas" -- the waypoint art: "atlas" (the game's) or "own" (debug)

---------------------------------------------------------------------------
-- Layout: the icon in the centre of the frame, the arrow round it; under the frame the distance
-- and then the words (up under the icon while there is no distance). The frame keeps its size.
---------------------------------------------------------------------------
-- One line of fs: the client's line height, else its text's height, else LINE_H.
local function lineHeight(fs)
  local h = number(method(fs, "GetLineHeight"))
  if not (h and h > 0) then h = number(method(fs, "GetStringHeight")) end
  if h and h > 0 then return math.ceil(h) end
  return LINE_H
end

local function layout()
  if not frame then return end
  local d, w = frame.distance, frame.words
  local dh = lineHeight(d) + TEXT_GAP
  d:SetShown(distanceOn)
  w:ClearAllPoints()
  w:SetPoint("TOP", frame, "BOTTOM", 0, distanceOn and -dh or 0)
  w:SetShown(wordsText ~= nil)
  -- the clamp rect takes in both lines and the words' width, whichever show now: it never
  -- changes with them, so a line coming or going never moves the frame
  local side = math.max(0, (WORDS_W - diameter) / 2)
  frame:SetClampRectInsets(-side, side, 0, -(dh + lineHeight(w)))
end

local function setWords(text)
  if type(text) ~= "string" or text == "" then text = nil end
  if text == wordsText then return end
  wordsText = text
  frame.words:SetText(text or "")
  layout()
end

-- The distance line: whole yards, or hidden for nil.
local function showYards(yards)
  local n = yards and math.floor(yards + 0.5) or nil
  if n and n ~= shownYards then
    shownYards = n
    frame.distance:SetText(Locale.format("%d yd", n))
  end
  if (n ~= nil) ~= distanceOn then
    distanceOn = n ~= nil
    layout()
  end
end

-- The arrow turned by rel (Compass.relative) and on its circle, or hidden for nil. A turn under
-- TURN leaves it as it is.
local function pointArrow(rel)
  local a = frame.arrow
  if rel == nil then
    if arrowOn then
      a:Hide()
      arrowOn = false
    end
    return
  end
  if not arrowOn then
    a:Show()
    arrowOn, lastRel = true, nil
  end
  if lastRel and math.abs(rel - lastRel) < TURN then return end
  lastRel = rel
  a:SetRotation(rel)
  a:SetPoint("CENTER", frame.icon, "CENTER", Compass.arrowOffset(rel, ICON))
end

---------------------------------------------------------------------------
-- Reading the client: none of these make a table of ours.
---------------------------------------------------------------------------
-- The game's distance to our waypoint while it is super-tracked and the game has a target
-- (in range or occluded), else nil.
local function navYards()
  local N = C_Navigation
  if not navOurs or type(N) ~= "table" then return nil end
  if type(N.GetTargetState) == "function" then
    local state = number(call(N.GetTargetState))
    if state ~= OCCLUDED and state ~= IN_RANGE then return nil end
  end
  local d = number(call(N.GetDistance))
  if d and d > 0 then return d end
  return nil
end

---------------------------------------------------------------------------
-- Showing, hiding and the update.
---------------------------------------------------------------------------
local onUpdate -- below

-- Hidden it keeps no words: the next show reads them afresh.
local function hide()
  if ticking then
    frame:SetScript("OnUpdate", nil)
    ticking = false
  end
  if mover then mover.stopDrag() end
  frame:Hide()
  if wordsText then
    wordsText = nil
    frame.words:SetText("")
  end
end

local function show()
  frame:Show()
  if not ticking then
    elapsed = 0
    frame:SetScript("OnUpdate", onUpdate)
    ticking = true
  end
end

-- Where the arrow aims from the player at (px, py) on continent `here` (the target's): the way's
-- point COMPASS_AHEAD_YD ahead while the way leads to our target and the player is on it, else
-- the target. Reads Way.current() each update and makes no table.
local function aim(px, py, here)
  local Way = ns.Way
  local w = type(Way) == "table" and call(Way.current) or nil
  if type(w) ~= "table" or w.mapID ~= here or type(w.tx) ~= "number" or type(w.ty) ~= "number"
      or math.abs(w.tx - tx) > SAME_TARGET_YD or math.abs(w.ty - ty) > SAME_TARGET_YD then
    return tx, ty
  end
  local W = ns.Tuning.WAY
  local fx, fy = w.x[w.first], w.y[w.first]
  if type(fx) ~= "number" or type(fy) ~= "number" or ns.Util.dist(px, py, fx, fy) > W.OFF_YD then
    return tx, ty
  end
  local ax, ay = Compass.ahead(w, W.COMPASS_AHEAD_YD)
  if ax then return ax, ay end
  return tx, ty
end

-- One update: the distance, arrival, and the arrow.
local function tick()
  local px, py, here = ns.Util.playerWorld()
  local known = here ~= nil and tcont ~= nil
  local same = known and here == tcont and tx ~= nil
  land = not known and "unknown" or (same and "same" or "other")
  local yards
  if not known or same then
    yards = navYards()
    if yards == nil and same then yards = Compass.distance(px, py, tx, ty) end
  end
  if yards and yards <= ns.MapPins.ARRIVAL_YARDS and areaWords then
    if not area then
      area = true
      setWords(areaWords)
    end
  elseif yards and yards <= ns.MapPins.ARRIVAL_YARDS then
    reached = true
    hide()
    return
  end
  if area then
    if yards and yards > ns.Tuning.WAY.COMPASS_AREA_YD then
      area, reached = false, true
      hide()
      return
    end
    pointArrow(nil)
    showYards(nil)
    return
  end
  local rel
  if same then
    local bearing = Compass.bearing(px, py, aim(px, py, here)) or Compass.bearing(px, py, tx, ty)
    rel = Compass.relative(bearing, number(call(GetPlayerFacing)))
  end
  pointArrow(rel)
  showYards(yards)
end

-- An error stops the updates (one report, not twenty a second); the next refresh starts them.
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

-- The guide's target, or the corpse while the player is a ghost (MapPins.wayTarget, shared with
-- the way on the map), while the setting is on; else nil. After arrival it holds, and the compass
-- stays hidden (`reached`) until the next target.
local function wanted()
  if ns.Settings.get("compass") == false then return nil end
  return ns.MapPins.wayTarget()
end

local function superTracked()
  local ST = C_SuperTrack
  return type(ST) == "table" and readable(call(ST.IsSuperTrackingUserWaypoint)) == true
end

-- The step's words: a pickup's or a turn-in's are "Pick up: <quest>" and "Turn in: <quest>" (the
-- owner, 2026-12-10: the quest's name alone, or a line that names no quest, says too little;
-- "3 quests" for several at one place; "Pick up 3 quests from X" stays); else the section's first
-- line for the task ("Kill Young Panther", Model.boxWords), else the title of the box's model (a journey ride's "Take the boat to
-- Wetlands", or the quest's name when the data says nothing better), else the waypoint's zone.
-- One model at most: boxWords gives the one it read.
-- The second value: the words at an objective's area ("Kill Young Panther around this area 3/10",
-- 1.5.0), for a task whose first action is an objective with words; else nil.
-- The step's first open action, as the box reads it (TaskBox.model), or nil.
local function firstOpen(actions, state)
  for _, a in ipairs(actions) do
    if type(a) == "table" and not ns.Advisor.actionDone(a[1], a[2], state, ns.UI.TaskBox.actionIndex(a)) then return a end
  end
end

local function stepWords()
  local task = call(ns.MapPins.task)
  local A = ns.Advisor
  local state, db = A.last and A.last.state, A.db
  local words, m
  if type(task) == "table" and type(task.actions) == "table" then
    words, m = ns.Util.safe(ns.UI.Model.boxWords, task.actions, state, db)
  elseif type(task) == "table" then
    m = ns.Util.safe(ns.UI.TaskBox.model, task, db, state, nil, ns.Util.name)
  end
  local first = type(task) == "table" and type(task.actions) == "table" and firstOpen(task.actions, state)
  if first and type(m) == "table" and not m.words and type(m.title) == "string" then
    if first[2] == "pickup" then
      words = Locale.format("Pick up: %s", m.title)
    elseif first[2] == "turnin" then
      words = Locale.format("Turn in: %s", m.title)
    end
  end
  local here
  if words and type(first) == "table" and first[2] == "objective" then
    local line = type(m) == "table" and type(m.lines) == "table" and m.lines[1]
    local count = type(line) == "table" and line.progress
    here = Locale.format("%s around this area", words) .. (count ~= nil and ("  " .. tostring(count)) or "")
  end
  return words or (type(m) == "table" and (m.words or m.title)) or (place and ns.Util.mapName(db, place.mapID)) or nil,
    here
end

local function update()
  local p = wanted()
  if p ~= place then
    place, reached, area = p, false, false
    tcont, tx, ty = ns.Util.placeWorld(p)
  elseif p and not tcont then
    tcont, tx, ty = ns.Util.placeWorld(p) -- the client may know the map by now
  end
  if not p or reached then
    hide()
    return
  end
  -- the way back to the corpse: the game's navigation may track the corpse or our waypoint, so
  -- its distance is not read
  local corpse = p.corpse == true
  navOurs = not corpse and superTracked()
  local words, here = stepWords()
  areaWords = not corpse and here or nil
  if not areaWords then area = false end
  setWords(corpse and L["Run back to your corpse"] or (area and areaWords) or words)
  show()
  tick()
end

-- Shows or hides the compass for the guide's waypoint now, and updates it once.
function Compass.refresh()
  if frame then ns.Util.safe(update) end
end

---------------------------------------------------------------------------
-- Its place, the menu and the /advisor debug line.
---------------------------------------------------------------------------
local function defaultSpot()
  return "TOP", "TOP", 0, DEFAULT_Y
end

-- "Reset position" and /advisor compass reset: back to the top of the screen. True when moved
-- now, false when the move waits for the end of the fight, nil without the frame.
function Compass.resetPosition()
  return Style.resetSpot(mover, "compassPos")
end

local function resetFromMenu()
  if Compass.resetPosition() == false then
    ns.Util.say(L["The compass goes back to its default spot after the fight."])
  end
end

local function hideCompass()
  ns.Settings.set("compass", false)
  ns.Util.say(Locale.format("The compass is hidden. Turn it back on in %s.", "/advisor settings"))
end

-- Reset position, Hide the compass. Without MenuUtil there is no menu.
local function openMenu(owner)
  Style.contextMenu(owner, Style.TITLE, function(root)
    Style.menuButton(root, L["Reset position"], resetFromMenu, L["Moves the compass back to the top of the screen."])
    Style.menuButton(root, L["Hide the compass"], hideCompass,
      L["Turns the compass off. You can turn it back on in the settings."])
  end)
end

function Compass.debugLine()
  if not frame then return "compass: unavailable" end
  local status = frame:IsShown() and "shown" or (ns.Settings.get("compass") == false and "off"
    or (reached and "reached" or "hidden"))
  local where = place and string.format("%s %.1f,%.1f", tostring(place.mapID), tonumber(place.x) or 0,
    tonumber(place.y) or 0) or "none"
  return string.format("compass: %s, target %s, continent %s, distance %s, arrow %s, spot %s, look %s",
    status, where, land, distanceOn and tostring(shownYards) or "none", arrowOn and "on" or "off",
    tostring(mover and mover.where), look)
end

---------------------------------------------------------------------------
-- Build and wiring.
---------------------------------------------------------------------------
-- An atlas's width and height when the client has it, else nil.
local function atlasSize(atlas)
  local info = type(C_Texture) == "table" and call(C_Texture.GetAtlasInfo, atlas) or nil
  if type(info) ~= "table" then return nil end
  local w, h = number(info.width), number(info.height)
  if w and h and w > 0 and h > 0 then return w, h end
  return nil
end

-- The icon ICON px on its longer side and the arrow at the same scale (the game's art), else our
-- shield and the minimap arrow. The arrow turns on a circle as far from the icon's centre as the
-- icon is wide (ICON), as on SuperTrackedFrame.
local function paint(icon, arrow)
  local iw, ih, atlas
  for _, a in ipairs(ICON_ATLASES) do
    iw, ih = atlasSize(a)
    if iw then
      atlas = a
      break
    end
  end
  local scale = 1
  if atlas then
    scale = ICON / math.max(iw, ih)
    icon:SetAtlas(atlas)
    icon:SetSize(iw * scale, ih * scale)
  else
    icon:SetTexture(ICON_FILE)
    icon:SetSize(ICON, ICON)
    look = "own"
  end
  local aw, ah = atlasSize(ARROW_ATLAS)
  local size = ARROW
  if aw then
    local k = atlas and scale or ARROW / math.max(aw, ah)
    arrow:SetAtlas(ARROW_ATLAS)
    arrow:SetSize(aw * k, ah * k)
    size = math.max(aw, ah) * k
  else
    arrow:SetTexture(ARROW_FILE)
    arrow:SetSize(ARROW, ARROW)
    look = "own"
  end
  diameter = 2 * ICON + size
end

-- One line, centred; it never wraps.
local function fontString(f, font)
  local fs = Style.text(f, font, nil, "CENTER")
  fs:SetWordWrap(false)
  method(fs, "SetMaxLines", 1)
  return fs
end

local function build()
  local f = CreateFrame("Frame", NAME, UIParent)
  f:Hide()
  f:SetFrameStrata("LOW")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  method(f, "SetDontSavePosition", true) -- the spot lives in compassPos
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function() if mover then mover.startDrag() end end)
  f:SetScript("OnDragStop", function() if mover then mover.stopDrag() end end)
  f:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then openMenu(self) end
  end)
  Style.tooltip(f, nil, L["Drag to move the compass. Right-click opens its menu."])
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.arrow = f:CreateTexture(nil, "OVERLAY")
  paint(f.icon, f.arrow)
  f:SetSize(diameter, diameter)
  f.icon:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.arrow:Hide()
  f.distance = fontString(f, "GameFontNormal")
  f.distance:SetPoint("TOP", f, "BOTTOM", 0, 0)
  f.distance:Hide()
  -- long words end in "..." rather than run off the screen
  f.words = fontString(f, "GameFontHighlightSmall")
  f.words:SetWidth(WORDS_W)
  f.words:SetTextColor(DIM[1], DIM[2], DIM[3])
  f.words:Hide()
  return f
end

local function refresh() Compass.refresh() end

-- the guide placed a waypoint, paused, resumed, or was turned on or off
if type(ns.UI.Guide) == "table" and type(ns.UI.Guide.onChange) == "function" then
  ns.UI.Guide.onChange(refresh)
end
-- our waypoint was set or let go, or the super-tracking changed (MapPins passes
-- SUPER_TRACKING_CHANGED on: it is not listened to here as well)
ns.MapPins.onWaypoint(refresh)
for _, event in ipairs({ "USER_WAYPOINT_UPDATED", "PLAYER_ENTERING_WORLD" }) do
  ns.Events.on(event, refresh)
end
-- the step's words: a new advisor result (an action done), a name in the client's language
ns.Advisor.onUpdate(refresh)
if type(ns.UI.Names) == "table" and type(ns.UI.Names.onChange) == "function" then
  ns.UI.Names.onChange(refresh)
end
-- the size: the frame scales as a whole (icon, arrow and lines) and keeps its spot on the screen
local function applyScale()
  if not frame then return end
  frame:SetScale(ns.Settings.number("compassScale"))
  if mover then mover.rescale() end
end
ns.Settings.onChange(function(key)
  if key == "compass" then
    refresh()
  elseif key == "compassScale" then
    ns.Util.safe(applyScale)
  end
end)
-- a new text size: the lines are measured again
if type(Style.onFontScale) == "function" then
  Style.onFontScale(function() ns.Util.safe(layout) end)
end
ns.Init.onReady(function()
  local f = ns.Util.safe(build)
  if type(f) ~= "table" then return end
  frame = f
  Compass.frame = f
  f:SetScale(ns.Settings.number("compassScale"))
  mover = Style.mover(f, "compassPos", defaultSpot, true)
  mover.place()
  layout()
  refresh()
end)
