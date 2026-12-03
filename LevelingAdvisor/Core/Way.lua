local _, ns = ...

-- The way on the map (0.10.0; docs/superpowers/specs/2026-12-03-map-trail-design.md, "The way, in
-- game"; the plan's Contract W): the walking way from the player to the guide's target over the walk
-- graph (Engine/WalkGraph.lua over Data/Walk*.lua), found by Engine/WalkRoute.lua in the scheduler's
-- slices (Scheduler:addJob). UI/WayMap.lua and UI/WayMinimap.lua draw it.
--   * The target: MapPins.guideTarget() (the compass's too), turned into world yards once per
--     target (Util.worldPos). The target joins the ground layer, or the floor layer when its map is
--     a cave or building map. The player joins the floor layer on such a map; elsewhere their layer
--     is not known (UnitPosition's height is not read), so they join the nearest nodes of each
--     layer: at Stormwind's flight master the ground nodes alone lead nowhere.
--   * Looked for (the numbers are Tuning.WAY's): a new target; a new continent, leaving an
--     instance, or a jump of more than JUMP_YD between two checks (the Hearthstone, a portal, a
--     taxi landing; nothing is looked for in flight); more than OFF_YD off the way on OFF_CHECKS
--     checks in a row; with no way (none found, or the way ended), going RETRY_YD from where that
--     was settled. A search starts at most every AGAIN_S after the last, but at once for a new
--     target or a jump.
--   * Not looked for: in combat (the search waits for the end of the fight; the way drawn stays
--     and keeps its progress); with both settings wayMap and wayMinimap off (nothing runs);
--     without a target; with the player in an instance or on another continent than the target;
--     on a continent the walk data does not cover; without the data or the engine's files (an
--     update applied with a /reload only). Then there is no way, and no error.
--   * Progress: every PROGRESS_S WalkRoute.advance moves the way's start (w.first, and that point
--     to the player's place on the way); the progressed listeners are told when it moved. Within
--     DONE_YD of the target the way ends.
--   * Cost: one OnUpdate on our own frame while a target exists and a setting is on; it does
--     nothing between steps of PROGRESS_S and makes no table.
--
-- Way.current() -> w or nil: w = { version, mapID, n, x, y, first, tx, ty } (Contract W): world
--   yards of the continent mapID from the player (1) to the target (n), drawn from w.first; tx, ty
--   the target. The arrays are reused; version changes with each new way.
-- Way.onChange(fn): fn() when a way is set or cleared. Way.progressed(fn): fn() when its start
--   moved. Way.refresh(): checks now (a new target, a setting, an event). Way.debugLine().
local Way = {}
ns.Way = Way

local Util = ns.Util
local call, number, readable = Util.call, Util.readableNumber, Util.readable
local sqrt, huge = math.sqrt, math.huge

local FACTION = { Alliance = 1, Horde = 2 }
-- the map types (Enum.UIMapType) of a cave or a building: the floor layer
local FLOOR_MAPS = { [4] = true, [5] = true } -- Dungeon, Micro

-- The way (Contract W): one table, its arrays reused (WalkRoute's out).
local w = { version = 0, mapID = nil, n = 0, first = 1, x = {}, y = {}, tx = nil, ty = nil }
local shown = false -- w holds a way: current() returns it
local changed, moved = {}, {} -- the onChange and progressed listeners
-- the target: the guide's spot (MapPins' table), its continent, world place and layer
local place, tcont, tx, ty, tlayer
-- the search
local job -- the WalkRoute job under way, or nil
local due -- a search is due: why ("target", "jump", "off", "again"), or nil
local graph -- the walk graph, made at the first search; false: no data
local searchedAt = -huge -- `now` when the last search started
local status, why, stats = "none", nil, nil -- for /advisor debug
-- the player at the last check (lastHere: the continent; nil in an instance), and where the way
-- was settled when there is none (the last search's start, or where it ended)
local lastX, lastY, lastHere, restX, restY
local offYd, offCount = 0, 0
-- the clock: seconds of our OnUpdate
local frame, ticking, elapsed, now, nextCheck = nil, false, 0, 0, 0

local function tell(list)
  for i = 1, #list do Util.safe(list[i]) end
end

function Way.current()
  if shown then return w end
  return nil
end

function Way.onChange(fn) changed[#changed + 1] = fn end
function Way.progressed(fn) moved[#moved + 1] = fn end

local function dist(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  return sqrt(dx * dx + dy * dy)
end

-- No way: the search under way dropped, the listeners told when a way was shown.
local function clear(s, reason)
  if job then
    job.cancel()
    job = nil
  end
  status, why, offCount = s, reason, 0
  if shown then
    shown = false
    tell(changed)
  end
end

local function enabled()
  local S = ns.Settings
  return S.get("wayMap") ~= false or S.get("wayMinimap") ~= false
end

local function guideTarget()
  local MP = ns.MapPins
  return type(MP) == "table" and call(MP.guideTarget) or nil
end

-- Whether uiMap mapID is a cave or building map (its nodes are on the floor layer).
local function floorMap(mapID)
  local M = C_Map
  local info = mapID and type(M) == "table" and readable(call(M.GetMapInfo, mapID)) or nil
  local kind = type(info) == "table" and number(info.mapType) or nil
  return kind ~= nil and FLOOR_MAPS[kind] == true
end

-- The player's world place and continent, or nil (an instance).
local function position()
  local x, y, _, here = call(UnitPosition, "player")
  x, y, here = number(x), number(y), number(here)
  if not (x and y and here) then return nil end
  return x, y, here
end

-- Whether the walk data covers continent `here`.
local function covered(here)
  local D = ns.Data
  return type(D) == "table" and type(D.walk) == "table" and D.walk[here] ~= nil
end

local function walkGraph()
  if graph == nil then
    local G, D = ns.WalkGraph, ns.Data
    graph = type(G) == "table" and type(D) == "table" and type(D.walk) == "table" and G.new(D.walk) or false
  end
  return graph or nil
end

-- A new target (or none): the old way leads elsewhere.
local function setTarget(p)
  place, tcont, tx, ty, tlayer = p, nil, nil, nil, 0
  if p then
    tcont, tx, ty = Util.worldPos(p.mapID, (number(p.x) or 0) / 100, (number(p.y) or 0) / 100)
    tlayer = floorMap(p.mapID) and 1 or 0
  end
  due, restX, restY = p and "target" or nil, nil, nil
  clear(p and "searching" or "none")
end

-- The search's end: the way, or none.
local function settle(j, here)
  job, stats = nil, j.stats
  if j.found then
    w.version, w.mapID, w.tx, w.ty = w.version + 1, here, tx, ty
    shown, status, why, offCount = true, "found", nil, 0
    tell(changed)
  else
    clear("noway", j.reason)
  end
end

-- A search from (px, py) on continent `here` to the target, as a job of the scheduler; the way
-- drawn stays until it ends. In combat it waits (`due` stays set).
local function search(px, py, here)
  if Util.inCombat() then
    status = "waiting" -- for the end of the fight
    return
  end
  due = nil
  local R, A = ns.WalkRoute, ns.Advisor
  local S = type(A) == "table" and A.scheduler or nil
  local g = walkGraph()
  if not (g and type(R) == "table" and S) then return clear("nodata") end
  if job then job.cancel() end
  status, why = "searching", nil
  searchedAt, restX, restY, offCount = now, px, py, 0
  local M = C_Map
  local opts = {
    out = w,
    faction = FACTION[readable(call(UnitFactionGroup, "player"))],
    level = number(call(UnitLevel, "player")),
    fromLayer = floorMap(type(M) == "table" and number(call(M.GetBestMapForUnit, "player")) or nil) and 1 or false,
    toLayer = tlayer,
    clock = type(debugprofilestop) == "function" and debugprofilestop or nil,
  }
  local j = R.job(g, here, px, py, tx, ty, opts, true)
  job = j
  local function slice()
    if job ~= j then
      j.cancel()
      return true
    end
    local ok, done = pcall(j.run)
    if not ok then
      job = nil
      clear("noway", "error")
      error(done, 0) -- the scheduler reports it
    end
    if done then settle(j, here) end
    return done
  end
  if not pcall(S.addJob, S, slice) then clear("noway", "scheduler") end
end

-- Every PROGRESS_S: the way's start follows the player; the way ends at the target.
local function progress(px, py, here)
  if not (shown and px and here == w.mapID) then return end
  local f0 = w.first
  local x0, y0 = w.x[f0], w.y[f0]
  local first, off = ns.WalkRoute.advance(w, px, py, f0)
  offYd = off or 0
  if first > w.n then
    restX, restY = px, py
    return clear("arrived")
  end
  w.first = first
  if first ~= f0 or w.x[first] ~= x0 or w.y[first] ~= y0 then tell(moved) end
end

-- Every CHECK_S: the target, where the player is, and whether a search is due.
local function check(px, py, here)
  local W = ns.Tuning.WAY
  local p = guideTarget()
  if p ~= place then
    setTarget(p)
  elseif p and not tcont then
    setTarget(p) -- the client may know the map by now
  end
  if not p then return clear("none") end
  if not tcont then return clear("noway", "unmapped") end
  if not px then
    lastHere = nil
    return clear("noway", "instance")
  end
  if here ~= tcont then
    lastHere = here
    return clear("noway", "continent")
  end
  if not covered(here) then
    lastHere = here
    return clear("nodata", "continent")
  end
  if Util.onTaxi() then return end -- the landing is a jump from where the flight began
  if here ~= lastHere or (lastX and dist(px, py, lastX, lastY) > W.JUMP_YD) then due = due or "jump" end
  lastX, lastY, lastHere = px, py, here
  if shown then
    offCount = offYd > W.OFF_YD and offCount + 1 or 0
    if offCount >= W.OFF_CHECKS and not job and now - searchedAt >= W.AGAIN_S then due = due or "off" end
  elseif not job and restX and dist(px, py, restX, restY) > W.RETRY_YD and now - searchedAt >= W.AGAIN_S then
    due = due or "again"
  end
  if due then search(px, py, here) end
end

local function stepNow()
  local px, py, here = position()
  progress(px, py, here)
  if now >= nextCheck then
    nextCheck = now + ns.Tuning.WAY.CHECK_S
    check(px, py, here)
  end
end

local function stop(s)
  setTarget(nil)
  lastX, lastY, lastHere = nil, nil, nil
  clear(s)
  if ticking then
    frame:SetScript("OnUpdate", nil)
    frame:Hide()
    ticking = false
  end
end

-- An error stops the way (one report, not four a second); the next refresh starts it again.
local function safeStep()
  local ok, err = pcall(stepNow)
  if not ok then
    stop("error")
    Util.report(err)
  end
end

local function onUpdate(_, dt)
  elapsed = elapsed + (type(dt) == "number" and dt or 0)
  if elapsed < ns.Tuning.WAY.PROGRESS_S then return end
  now = now + elapsed
  elapsed = 0
  safeStep()
end

function Way.refresh()
  if not frame then return end
  if not enabled() then return stop("off") end
  if guideTarget() == nil then return stop("none") end
  if not ticking then
    ticking, elapsed = true, 0
    frame:SetScript("OnUpdate", onUpdate)
    frame:Show()
  end
  nextCheck = now
  safeStep()
end

function Way.debugLine()
  local s = stats or {}
  local where = place and string.format("%s %.1f,%.1f", tostring(place.mapID), number(place.x) or 0,
    number(place.y) or 0) or "none"
  return string.format("way: %s (%s), target %s on %s, player on %s, points %d from %d, nodes %d, expanded %d, retried %s, length %.0f yd, cost %.0f, search %.1f ms in %d slices (longest %.1f ms)",
    status, tostring(why), where, tostring(tcont), tostring(lastHere), shown and w.n or 0, shown and w.first or 0,
    s.touched or 0, s.expanded or 0, tostring(s.retried == true), s.length or 0, s.cost or 0, s.usedMs or 0,
    s.slices or 0, s.longestSliceMs or 0)
end

local function refresh() Way.refresh() end

ns.Settings.onChange(function(key)
  if key == "wayMap" or key == "wayMinimap" then refresh() end
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "USER_WAYPOINT_UPDATED" }) do
  ns.Events.on(event, refresh)
end
-- UI/MapPins.lua and UI/Guide.lua load after this file: their news is listened to from login
ns.Init.onReady(function()
  local f = Util.safe(CreateFrame, "Frame")
  if type(f) ~= "table" then return end
  f:Hide()
  frame = f
  Way.frame = f
  local MP, G = ns.MapPins, ns.UI and ns.UI.Guide
  if type(MP) == "table" and type(MP.onWaypoint) == "function" then MP.onWaypoint(refresh) end
  if type(G) == "table" and type(G.onChange) == "function" then G.onChange(refresh) end
  refresh()
end)
