local _, ns = ...

-- The Turn-in journey's walking legs over the walk graph (1.3.0, the plan's Contract M; spec
-- docs/superpowers/specs/2026-12-05-130-passes-design.md, Goal 4): searched in the background, so
-- UI/JourneyMap.lua draws each leg as gold dots along the ground and through the passes.
--   * A leg: the walk before step i of the journey, i >= 2, from the step before's point (or where
--     it lands, when it is a ride: its arrive) to step i's point, through step i's crossings
--     (step.via, Contract J: the passes' indexes in walking order). The first leg starts at the
--     player: it is the way's (Core/Way.lua searches it, UI/WayMap.lua draws it), never searched
--     here. A Turn-in journey ends with a turn-in, so no leg follows a last ride.
--   * The search: WalkRoute.chainJob (Contract C) over the way's walk graph (Way.graph) through the
--     leg's points in world yards (Util.placeWorld for its ends, the crossings' wx, wy), as a job of
--     the scheduler (Scheduler:addJob: WalkRoute's slices). One leg at a time, in journey order, and
--     only a leg whose ends and crossings lie on the player's continent.
--   * When: a check every Tuning.WAY.CHECK_S on our own frame while legs are left to search, the
--     first one CHECK_S after the journey changed, so the way's own search, which starts at once,
--     comes first. A search starts only out of combat, with the setting wayMap on (nil is on), while
--     the way's own search is neither wanted nor running (Way.searching) and no other job holds the
--     search's arrays (WalkRoute.busy; a WalkRoute job takes them at its first run). A leg under way
--     gives way: the way's search wanted, the setting turned off, or before its first slice another
--     job holding the arrays cancels it at its next slice, and it is tried again later, as is a leg
--     another job superseded. (Way.searching stays true in a flight after a new target: legs wait.)
--   * The cache: the legs searched, kept by their end points and crossings, so a re-plan reuses
--     them; at most Tuning.WAY.LEG_MAX, each of at most LEG_POINTS points (a longer walk is thinned
--     evenly, its ends kept). A leg not found, or found only in part, is kept as not found: the map
--     draws its line through the passes. A full cache makes room from the legs the journey no longer
--     has; when every one is the journey's, the legs past them stay lines.
--   * Without the passes (ns.Passes.get, Contract P), WalkRoute.chainJob or busy, Way.searching or
--     Way.graph, the walk data or the scheduler, nothing is searched: the map draws today's line.
--   * Cost: no table per frame; the frame runs only while legs are left to search.
--
-- JourneyWalks.want(steps): the journey's steps (UI/Journey.lua's Journey.steps(1)), or nil when none
--   runs: the legs to search.
-- JourneyWalks.walk(steps, i) -> w | nil: step i's leg, found: w.cont its continent (the instance map),
--   w.x[1..w.n], w.y[1..w.n] its points in world yards. nil when not found (yet). Read only.
-- JourneyWalks.onChange(fn): fn() when a leg's search ended.
local JourneyWalks = {}
ns.JourneyWalks = JourneyWalks

local Util = ns.Util
local call, number, readable = Util.call, Util.readableNumber, Util.readable
local unpackPoint = ns.Geo.unpackPoint
local floor = math.floor

-- The player's faction as WalkRoute takes it, as Core/Way.lua gives it: the other's towns cost more.
local FACTION = { Alliance = 1, Horde = 2 }

local steps          -- the journey's steps (want), or nil
local cache = {}     -- the legs searched: { fm, fx, fy, tm, tx, ty, via, nv, found, cont, n, x, y }
local job, jobLeg    -- the search under way and the leg it fills
local told = {}      -- the onChange listeners
local frame, ticking, elapsed = nil, false, 0
local xs, ys = {}, {} -- a leg's points in world yards
local out = { n = 0, x = {}, y = {} } -- the search's walk, kept in its leg when found
-- the search's options: each end joins the nearest nodes of each layer (the player will stand
-- at the start, as at the way's start; 1.4.0: the end too, as the way's target, so a stop in a
-- cave is reached through its entrance)
local opts = { out = out, fromLayer = false, toLayer = false }
local spot = {}      -- a point for Util.placeWorld

local function tell()
  for i = 1, #told do Util.safe(told[i]) end
end

function JourneyWalks.onChange(fn)
  if type(fn) == "function" then told[#told + 1] = fn end
end

local function enabled() return ns.Settings.get("wayMap") ~= false end

-- The passes (Contract P), or nil.
local function passes()
  local Ps = ns.Passes
  local P = type(Ps) == "table" and call(Ps.get) or nil
  if type(P) == "table" then return P end
  return nil
end

-- Whether the way's own search is wanted or running (Way.searching); true when it cannot tell.
local function waySearching()
  local Way = ns.Way
  return type(Way) ~= "table" or call(Way.searching) ~= false
end

-- Step i's leg in list -> the point it starts at (the step before's, or where that ride lands) and
-- step i; nil without both steps.
local function legOf(list, i)
  local s, b = list[i], list[i - 1]
  if type(s) ~= "table" or type(b) ~= "table" then return nil end
  local a = b.kind ~= "turnin" and type(b.arrive) == "table" and b.arrive or b
  return a, s
end

-- Whether leg e runs from point a to step s, through s's crossings.
local function same(e, a, s)
  local fm, fx, fy = unpackPoint(a)
  local tm, tx, ty = unpackPoint(s)
  if e.fm ~= fm or e.fx ~= fx or e.fy ~= fy or e.tm ~= tm or e.tx ~= tx or e.ty ~= ty then return false end
  local via = type(s.via) == "table" and s.via or nil
  local nv = via and #via or 0
  if e.nv ~= nv then return false end
  for k = 1, nv do
    if e.via[k] ~= via[k] then return false end
  end
  return true
end

local function entryOf(a, s)
  for k = 1, #cache do
    if same(cache[k], a, s) then return cache[k] end
  end
  return nil
end

-- Whether the journey has leg e.
local function wanted(e)
  for i = 2, steps and #steps or 0 do
    local a, s = legOf(steps, i)
    if a and same(e, a, s) then return true end
  end
  return false
end

-- A leg of the cache to fill: a new one while there are fewer than LEG_MAX, else one the journey no
-- longer has; nil when it has them all.
local function slot()
  if #cache < ns.Tuning.WAY.LEG_MAX then
    local e = { via = {}, nv = 0, n = 0, x = {}, y = {} }
    cache[#cache + 1] = e
    return e
  end
  for k = 1, #cache do
    if not wanted(cache[k]) then return cache[k] end
  end
  return nil
end

local function place(p)
  spot.mapID, spot.x, spot.y = unpackPoint(p)
  return Util.placeWorld(spot)
end

local function samePoint(a, s)
  local fm, fx, fy = unpackPoint(a)
  local tm, tx, ty = unpackPoint(s)
  return fm == tm and fx == tx and fy == ty
end

-- The leg from point a to step s in world yards, into xs, ys: its start, its crossings, its end ->
-- its continent and the point count; nil when a point cannot be placed or the points lie on more
-- than one continent.
local function chain(P, a, s)
  local c, x, y = place(a)
  local c2, x2, y2 = place(s)
  if not c or c2 ~= c then return nil end
  xs[1], ys[1] = x, y
  local n = 1
  local via = type(s.via) == "table" and s.via or nil
  for k = 1, via and #via or 0 do
    local v = via[k]
    local wx, wy = number(P.wx[v]), number(P.wy[v])
    if not (wx and wy) or P.inst[v] ~= c then return nil end
    n = n + 1
    xs[n], ys[n] = wx, wy
  end
  n = n + 1
  xs[n], ys[n] = x2, y2
  return c, n
end

-- Walk w's points into leg e, at most LEG_POINTS: a longer walk keeps its ends and points evenly
-- spaced between them.
local function keep(e, w)
  local n, max = w.n, ns.Tuning.WAY.LEG_POINTS
  local m, step = n, 1
  if n > max then m, step = max, (n - 1) / (max - 1) end
  for k = 1, m do
    local i = floor((k - 1) * step + 0.5) + 1
    e.x[k], e.y[k] = w.x[i], w.y[i]
  end
  e.n = m
end

-- Search j of leg e ended: found, not found, or given way (tried again later).
local function settle(j, e)
  job, jobLeg = nil, nil
  local r = j.reason
  if r == "cancelled" or r == "superseded" then return end
  local w = type(j.out) == "table" and j.out or out
  if j.found == true and j.partial ~= true and (number(w.n) or 0) >= 2 then
    keep(e, w)
    e.found = true
  else
    e.found = false
  end
  tell()
end

-- The search of leg e, from point a to step s, on continent `here`, its n points in xs, ys: a job
-- of scheduler S.
local function start(e, a, s, here, n, g, R, S)
  e.fm, e.fx, e.fy = unpackPoint(a)
  e.tm, e.tx, e.ty = unpackPoint(s)
  local via = type(s.via) == "table" and s.via or nil
  e.nv = via and #via or 0
  for k = 1, e.nv do e.via[k] = via[k] end
  e.found, e.cont, e.n = nil, here, 0
  opts.faction = FACTION[readable(call(UnitFactionGroup, "player"))]
  opts.level = number(call(UnitLevel, "player"))
  opts.clock = type(debugprofilestop) == "function" and debugprofilestop or nil
  local ok, j = pcall(R.chainJob, g, here, xs, ys, n, opts, true)
  if not ok or type(j) ~= "table" or type(j.run) ~= "function" then
    if not ok then Util.report(j) end
    e.found = false
    return tell()
  end
  job, jobLeg = j, e
  local ran = false -- from its first run on, the search may hold the search's arrays itself
  local function slice()
    if job ~= j then
      call(j.cancel)
      return true
    end
    -- it gives way before each run to the way's own search wanted, the setting turned off, and
    -- before its first run (where it takes the arrays) to another job holding them; later, a job
    -- that takes them supersedes it, and chainJob starts no piece while another job holds them
    if not enabled() or waySearching() or (not ran and call(R.busy) ~= false) then
      job, jobLeg = nil, nil
      call(j.cancel)
      return true
    end
    ran = true
    local okRun, done = pcall(j.run)
    if not okRun then
      job, jobLeg, e.found = nil, nil, false
      tell()
      error(done, 0) -- the scheduler reports it
    end
    if done then settle(j, e) end
    return done
  end
  if not pcall(S.addJob, S, slice) then
    job, jobLeg, e.found = nil, nil, false
    call(j.cancel)
  end
end

-- One check: the next leg's search starts when nothing else searches -> whether to check again
-- (false: nothing is left to search, or it cannot be).
local function check()
  if job then return true end -- its slices run in the scheduler
  if not (steps and enabled()) then return false end
  local P, R, Way, A = passes(), ns.WalkRoute, ns.Way, ns.Advisor
  local S = type(A) == "table" and A.scheduler or nil
  if not (P and S and type(R) == "table" and type(R.chainJob) == "function" and type(R.busy) == "function"
    and type(Way) == "table" and type(Way.searching) == "function" and type(Way.graph) == "function") then
    return false
  end
  if Util.inCombat() or waySearching() or call(R.busy) ~= false then return true end
  local _, _, here = Util.playerWorld()
  if not here then return true end -- in an instance
  local g = call(Way.graph)
  if not g then return false end
  local left = false -- a leg left on another continent
  for i = 2, #steps do
    local a, s = legOf(steps, i)
    local e = a and entryOf(a, s)
    if a and not (e and e.found ~= nil) and not samePoint(a, s) then
      local c, n = chain(P, a, s)
      if c == here then
        e = e or slot()
        if not e then return false end
        start(e, a, s, here, n, g, R, S)
        return true
      end
      left = left or c ~= nil
    end
  end
  return left
end

local function stopTicking()
  ticking = false
  frame:SetScript("OnUpdate", nil)
  frame:Hide()
end

-- An error stops the checks (one report); the next journey change starts them again.
local function onUpdate(_, dt)
  elapsed = elapsed + (number(dt) or 0)
  if elapsed < ns.Tuning.WAY.CHECK_S then return end
  elapsed = 0
  local ok, more = pcall(check)
  if not ok then
    stopTicking()
    Util.report(more)
  elseif not more then
    stopTicking()
  end
end

-- Checks from CHECK_S from now on, until nothing is left to search.
local function kick()
  if frame == nil then
    local f = Util.safe(CreateFrame, "Frame")
    frame = type(f) == "table" and f or false
    if frame then
      frame:Hide()
      JourneyWalks.frame = frame
    end
  end
  if not frame then return end
  elapsed = 0
  if not ticking then
    ticking = true
    frame:SetScript("OnUpdate", onUpdate)
    frame:Show()
  end
end

function JourneyWalks.want(list)
  steps = type(list) == "table" and list or nil
  if job and not (steps and wanted(jobLeg)) then
    local j = job
    job, jobLeg = nil, nil
    call(j.cancel)
  end
  if steps then kick() end
end

function JourneyWalks.walk(list, i)
  if type(list) ~= "table" or type(i) ~= "number" then return nil end
  local a, s = legOf(list, i)
  local e = a and entryOf(a, s)
  if e and e.found == true then return e end
  return nil
end

ns.Settings.onChange(function(key)
  if key == "wayMap" and steps then kick() end
end)
