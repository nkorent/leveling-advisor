local _, ns = ...

-- The way on the map (0.10.0; docs/superpowers/specs/2026-12-03-map-trail-design.md, "The way, in
-- game"; the plan's Contract W): the walking way from the player to the guide's target over the walk
-- graph (Engine/WalkGraph.lua over Data/Walk*.lua), found by Engine/WalkRoute.lua in the scheduler's
-- slices (Scheduler:addJob). UI/WayMap.lua and UI/WayMinimap.lua draw it.
--   * The target: the guide's spot, or the corpse while the player is a ghost, which UI/Guide.lua
--     registers (Way.useTarget: MapPins.wayTarget, the compass's too; Core reads no UI module),
--     turned into world yards once per target (Util.placeWorld). The target joins the floor layer
--     when its map is a cave or building map, else the nearest nodes of each layer (1.4.0, the
--     owner: "trebao bi te fino vodit do ulaza u cave"): a quest's place in a cave lies on the
--     zone's map with no height, so the search takes the cheaper of the ground above and the cave's
--     floor below, and a mountain over a cave is no way there. The player joins the floor
--     layer on such a map; elsewhere their layer is not known (UnitPosition's height is not read),
--     so they join the nearest nodes of each layer: at Stormwind's flight master the ground nodes
--     alone lead nowhere.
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
--   * Through the passes (1.3.0; docs/superpowers/specs/2026-12-05-130-passes-design.md, Contract
--     C): when the target's zone is not the player's and the passes (ns.Passes.get(), Contract P)
--     know both, the way is WalkRoute.chainJob through the crossings of the cheapest chain between
--     them (P:search seeded with the straight world yards from the player to each crossing out of
--     their zone on their continent, P:finish with the straight yards from each crossing into the
--     target's zone to the target, P:chain), one search per piece, so a road that bends far from
--     the straight line is still found. A zone is the one a map counts as (Adapter.zoneOf, as
--     Adapter.spot: a cave's or building's map counts as its zone): the player's
--     (C_Map.GetBestMapForUnit) and the target spot's. A target past MAX_WAY_YD straight, in the
--     player's zone, in a zone the passes lack, with no chain of them joining the two, or without
--     the passes (none shipped, an update applied with a /reload only, an error: reported): one
--     search, as before. A piece after the first with no way: the way is drawn up to where the
--     pieces found end (w.partial), and walking to its end ends it, as any way.
--   * Another job that takes the search's arrays (a background search must not: Way.searching)
--     makes the way look again at the next check; the way drawn stays meanwhile.
--
-- Way.current() -> w or nil: w = { version, mapID, n, x, y, first, tx, ty, corpse, partial }
--   (Contract W): world yards of the continent mapID from the player (1) to the target (n), drawn
--   from w.first; tx, ty the target. The arrays are reused; version changes with each new way.
--   corpse (1.1.1): true when the target spot says corpse = true (the revive run,
--   MapPins.wayTarget), so the views draw that way in Style.REVIVE; false otherwise. partial
--   (1.3.0): true when the way ends at a pass short of the target (point n is that pass).
-- Way.onChange(fn): fn() when a way is set or cleared. Way.progressed(fn): fn() when its start
--   moved. Way.useTarget(fn): fn() -> the guide's spot { mapID, x, y } (0-100) or nil. Way.refresh():
--   checks now (a new target, a setting, an event); the UI calls it when the target may have
--   changed. Way.debugLine(). Way.graph() -> the walk graph the way searches on (made at the first
--   call), or nil without the data: Core/JourneyWalks.lua's searches share it and its tiles.
-- Way.searching() -> bool (1.3.0, Contract C): the way's own search is under way, or wanted (it
--   waits for the end of a fight, a flight's landing, or the next check after another job took its
--   arrays). A background search starts only while this and WalkRoute.busy() are false.
local Way = {}
ns.Way = Way

local Util = ns.Util
local call, number, readable = Util.call, Util.readableNumber, Util.readable
local huge = math.huge

local FACTION = { Alliance = 1, Horde = 2 }
-- the map types (Enum.UIMapType) of a cave or a building: the floor layer
local FLOOR_MAPS = { [4] = true, [5] = true } -- Dungeon, Micro

-- The way (Contract W): one table, its arrays reused (WalkRoute's out).
local w = { version = 0, mapID = nil, n = 0, first = 1, x = {}, y = {}, tx = nil, ty = nil, corpse = false,
  partial = false }
local shown = false -- w holds a way: current() returns it
local changed, moved = {}, {} -- the onChange and progressed listeners
-- the target: the guide's spot (MapPins' table), its continent, world place and layer
local place, tcont, tx, ty, tlayer
-- the search
local job -- the WalkRoute job under way, or nil
local due -- a search is due: why ("target", "jump", "off", "again"), or nil
local graph -- the walk graph, made at the first search; false: no data
local searchedAt = -huge -- `now` when the last search started
-- for /advisor debug; status "searching" and "waiting" are Way.searching()'s
local status, why, stats, crossed = "none", nil, nil, 0
-- the way through the passes: the passes (Contract P) and the player at (sx, sy) on continent
-- sHere while P:search and P:finish run; the chain's crossings (P:chain's out); its points (xs, ys)
local P, sx, sy, sHere
local via, xs, ys = { n = 0 }, {}, {}
local api -- Adapter.realApi(), made at the first chain (only its parent read is used); false: none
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

-- Where the guide's target is: told by the UI, which knows (UI/Guide.lua); with no one to say,
-- there is none.
local targetOf
local function guideTarget()
  return call(targetOf)
end

function Way.useTarget(fn)
  targetOf = fn
end

-- Whether uiMap mapID is a cave or building map (its nodes are on the floor layer).
local function floorMap(mapID)
  local M = C_Map
  local info = mapID and type(M) == "table" and readable(call(M.GetMapInfo, mapID)) or nil
  local kind = type(info) == "table" and number(info.mapType) or nil
  return kind ~= nil and FLOOR_MAPS[kind] == true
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
Way.graph = walkGraph

-- A new target (or none): the old way leads elsewhere.
local function setTarget(p)
  place, tcont, tx, ty, tlayer = p, nil, nil, nil, 0
  if p then
    tcont, tx, ty = Util.placeWorld(p)
    tlayer = floorMap(p.mapID) and 1 or false
  end
  due, restX, restY = p and "target" or nil, nil, nil
  clear(p and "searching" or "none")
end

-- The search's end: the way, or none; another job took its arrays: looked for again at the next
-- check (still "searching"), the way drawn stays.
local function settle(j, here)
  job, stats = nil, j.stats
  if j.reason == "superseded" then
    due = "again"
    return
  end
  if j.found then
    w.version, w.mapID, w.tx, w.ty = w.version + 1, here, tx, ty
    w.corpse, w.partial = place.corpse == true, j.partial == true
    shown, offCount = true, 0
    status, why = w.partial and "partial" or "found", w.partial and j.reason or nil
    tell(changed)
  else
    clear("noway", j.reason)
  end
end

-- The passes (Contract P), or nil: none shipped, or an update applied with a /reload only.
local function passes()
  local Ps = ns.Passes
  return type(Ps) == "table" and call(Ps.get) or nil
end

-- The zone uiMap mapID counts as (Adapter.zoneOf), or nil.
local function zoneOf(mapID)
  local A = ns.Adapter
  if not (mapID and type(A) == "table") then return nil end
  if api == nil then api = call(A.realApi) or false end
  if not api then return mapID end
  local Ad = ns.Advisor
  return call(A.zoneOf, api, type(Ad) == "table" and Ad.db or nil, mapID)
end

-- P:search's seed and P:finish's tail: straight world yards from the player to a crossing out of
-- their zone, and from a crossing into the target's to the target; a crossing on another
-- continent is not used.
local function seed(c)
  if P.inst[c] ~= sHere then return nil end
  return Util.dist(sx, sy, P.wx[c], P.wy[c])
end

local function tail(c)
  if P.inst[c] ~= sHere then return huge end
  return Util.dist(P.wx[c], P.wy[c], tx, ty)
end

-- The way through the passes from the player at (px, py) on continent `here` (on uiMap
-- playerMap) to the target: the count of its points in xs, ys (the player, each crossing's world
-- place in walking order, the target), or nil for one search.
local function chainPoints(px, py, here, playerMap)
  local p = passes()
  if not p then return nil end
  local from, to = zoneOf(playerMap), zoneOf(place.mapID)
  if not (from and to and from ~= to and p:has(from) and p:has(to)) then return nil end
  P, sx, sy, sHere = p, px, py, here
  local _, c = p:finish(p:search(from, seed), to, tail)
  if not c then return nil end
  p:chain(c, via)
  xs[1], ys[1] = px, py
  for i = 1, via.n do xs[i + 1], ys[i + 1] = p.wx[via[i]], p.wy[via[i]] end
  local n = via.n + 2
  xs[n], ys[n] = tx, ty
  return n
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
  local playerMap = type(M) == "table" and number(call(M.GetBestMapForUnit, "player")) or nil
  local opts = {
    out = w,
    faction = FACTION[readable(call(UnitFactionGroup, "player"))],
    level = number(call(UnitLevel, "player")),
    fromLayer = floorMap(playerMap) and 1 or false,
    toLayer = tlayer,
    clock = type(debugprofilestop) == "function" and debugprofilestop or nil,
  }
  local n = Util.dist(px, py, tx, ty) <= ns.Tuning.WAY.MAX_WAY_YD
    and Util.safe(chainPoints, px, py, here, playerMap) or nil
  crossed = n and n - 2 or 0
  local j
  if n then
    j = R.chainJob(g, here, xs, ys, n, opts, true)
  else
    j = R.job(g, here, px, py, tx, ty, opts, true)
  end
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
  if here ~= lastHere or (lastX and Util.dist(px, py, lastX, lastY) > W.JUMP_YD) then due = due or "jump" end
  lastX, lastY, lastHere = px, py, here
  if shown then
    offCount = offYd > W.OFF_YD and offCount + 1 or 0
    if offCount >= W.OFF_CHECKS and not job and now - searchedAt >= W.AGAIN_S then due = due or "off" end
  elseif not job and restX and Util.dist(px, py, restX, restY) > W.RETRY_YD and now - searchedAt >= W.AGAIN_S then
    due = due or "again"
  end
  if due then search(px, py, here) end
end

local function stepNow()
  local px, py, here = Util.playerWorld()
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

function Way.searching()
  return status == "searching" or status == "waiting"
end

function Way.debugLine()
  local s = stats or {}
  local where = place and string.format("%s %.1f,%.1f", tostring(place.mapID), number(place.x) or 0,
    number(place.y) or 0) or "none"
  return string.format("way: %s (%s), target %s on %s, player on %s, points %d from %d, passes %d, nodes %d, expanded %d, retried %s, length %.0f yd, cost %.0f, search %.1f ms in %d slices (longest %.1f ms)",
    status, tostring(why), where, tostring(tcont), tostring(lastHere), shown and w.n or 0, shown and w.first or 0,
    crossed, s.touched or 0, s.expanded or 0, tostring(s.retried == true), s.length or 0, s.cost or 0,
    s.usedMs or 0, s.slices or 0, s.longestSliceMs or 0)
end

local function refresh() Way.refresh() end

ns.Settings.onChange(function(key)
  if key == "wayMap" or key == "wayMinimap" then refresh() end
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "USER_WAYPOINT_UPDATED" }) do
  ns.Events.on(event, refresh)
end
ns.Init.onReady(function()
  local f = Util.safe(CreateFrame, "Frame")
  if type(f) ~= "table" then return end
  f:Hide()
  frame = f
  Way.frame = f
  refresh()
end)
