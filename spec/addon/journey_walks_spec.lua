-- Core/JourneyWalks.lua and UI/JourneyMap.lua: the Turn-in journey's walking legs on the world map
-- as gold dots along the ground and through the passes between zones (1.3.0 Task 4, the plan's
-- Contract M; spec docs/superpowers/specs/2026-12-05-130-passes-design.md, Goal 4).
-- The other tasks' parts are faked exactly as their contracts state them: the passes (Contract P,
-- ns.Passes.get() -> P with the per-crossing arrays), step.via (Contract J: the crossings of the walk
-- before the step, in walking order), WalkRoute.chainJob and WalkRoute.busy (Contract C) and
-- Way.searching (Contract C). The walk graph is the way's (Way.graph).
local ui = require("spec.helpers.ui")
local FOUR, withDone, vector = ui.FOUR, ui.withDone, ui.vector

local WALKS = "Core/JourneyWalks.lua"

local function listed()
  for _, f in ipairs(ui.FILES) do
    if f == WALKS then return true end
  end
  return false
end

-- ui.load with Core/JourneyWalks.lua after Core/Way.lua, where Task 5 lists it in the TOC (until
-- then the TOC leaves it out, and ui.FILES with it).
local function loadWithWalks(opts)
  if listed() then return ui.load(opts) end
  local all = ui.FILES
  local files = {}
  for _, f in ipairs(all) do
    files[#files + 1] = f
    if f == "Core/Way.lua" then files[#files + 1] = WALKS end
  end
  assert(#files == #all + 1, "Core/Way.lua is not in the TOC")
  ui.FILES = files
  local ok, ns, env, fake, out = pcall(ui.load, opts)
  ui.FILES = all
  if not ok then error(ns, 0) end
  return ns, env, fake, out
end

-- ui.load without Core/JourneyWalks.lua: an update applied with a /reload only.
local function loadWithoutWalks(opts)
  if listed() then return ui.withoutFiles({ WALKS }, ui.load, opts) end
  return ui.load(opts)
end

---------------------------------------------------------------------------
-- The fake world.
---------------------------------------------------------------------------
-- Kalimdor (1414) is instance map 1: its map point (cx, cy) (0-1) lies at world x 10000 - 10000 cy
-- (north) and y 10000 - 10000 cx (west). A zone's map point lies through its rect on Kalimdor
-- (spec/fixtures/data_small.lua's): Darkshore (1439) above Ashenvale (1440), Durotar (1411) east.
local RECTS = {
  [1439] = { 0.38, 0.52, 0.12, 0.33 },
  [1440] = { 0.30, 0.55, 0.33, 0.50 },
  [1411] = { 0.58, 0.70, 0.42, 0.62 },
}

-- Map m's point (x, y) (0-1) -> its continent (1), world x and y; nil for a map off the world.
local function world(m, x, y)
  local r = RECTS[m]
  if r then
    x, y = r[1] + x * (r[2] - r[1]), r[3] + y * (r[4] - r[3])
  elseif m ~= 1414 then
    return nil
  end
  return 1, 10000 - 10000 * y, 10000 - 10000 * x
end

-- The same for x, y 0-100: the world place (x, y) of a step's point.
local function worldOf(m, x, y)
  local _, wx, wy = world(m, x / 100, y / 100)
  return wx, wy
end

-- The canvas is 1000 x 500: a zone map's point (0-100), and a zone's point on Kalimdor's map.
local function onZone(x, y) return x * 10, -y * 5 end
local function onKalimdor(m, x, y)
  local r = RECTS[m]
  return (r[1] + x / 100 * (r[2] - r[1])) * 1000, -(r[3] + y / 100 * (r[4] - r[3])) * 500
end

---------------------------------------------------------------------------
-- Contract P's passes and Contract J's steps.
---------------------------------------------------------------------------
-- Crossing 1: from Darkshore into Ashenvale at Darkshore (45, 99). Crossing 2: back, at Ashenvale
-- (57, 1). Each is { from, to, x, y, inst, wx, wy }, the world place rounded to the yard.
local CROSSINGS = { { 1439, 1440, 45, 99 }, { 1440, 1439, 57, 1 } }

local function passes()
  local P = { n = #CROSSINGS, from = {}, to = {}, x = {}, y = {}, inst = {}, wx = {}, wy = {} }
  for c, k in ipairs(CROSSINGS) do
    local wx, wy = worldOf(k[1], k[3], k[4])
    P.from[c], P.to[c], P.x[c], P.y[c], P.inst[c] = k[1], k[2], k[3], k[4], 1
    P.wx[c], P.wy[c] = math.floor(wx + 0.5), math.floor(wy + 0.5)
  end
  -- Journey prices its own legs straight here (the steps are the spec's): JourneyWalks reads only the
  -- crossings' places
  function P.has() return false end
  return P
end

local function turnin(m, x, y, via, quest)
  return { kind = "turnin", mapID = m, x = x, y = y, quests = { quest or 965 }, label = "Stop", via = via }
end

local function flight(m, x, y, am, ax, ay)
  return { kind = "flight", mapID = m, x = x, y = y, to = am, label = "Durotar", departure = "Ashenvale",
    arrive = { mapID = am, x = ax, y = ay } }
end

-- The journey: a stop in Darkshore (the first leg, from the player: the way's), a second one there,
-- a stop in Ashenvale through crossing 1, the flight master in Ashenvale and the flight to Durotar,
-- and a stop there from where the flight lands.
local function journey()
  return {
    turnin(1439, 40, 50, nil, 965),
    turnin(1439, 60, 70, nil, 966),
    turnin(1440, 50, 50, { 1 }, 4730),
    flight(1440, 60, 60, 1411, 50, 50),
    turnin(1411, 40, 40, nil, 1081),
  }
end

---------------------------------------------------------------------------
-- The world map's Lines (as journeymap_spec has them).
---------------------------------------------------------------------------
local Line = {}
Line.__index = Line
function Line:SetThickness(t) self.thickness = t end
function Line:SetStartPoint(point, rel, x, y) self.from = { point, rel, x, y } end
function Line:SetEndPoint(point, rel, x, y) self.to = { point, rel, x, y } end
function Line:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Line:Show() self.shown = true end
function Line:Hide() self.shown = false end

describe("the journey's walking legs on the world map", function()
  local ns, env, fake, wm, canvas, J, JW
  local made, steps, P, jobs, flags, answer, wayNow, wayListeners, pos
  local GRAPH = { graph = true } -- the way's walk graph (Way.graph)

  -- Contract C's chain search, faked: it records the points it is given (copied) and is done in its
  -- second slice with answer(rec, job).
  local function chainJob(g, mapID, xs, ys, n, opts, sliced)
    local rec = { g = g, mapID = mapID, n = n, x = {}, y = {}, opts = opts, sliced = sliced, runs = 0, cancels = 0 }
    for i = 1, n do rec.x[i], rec.y[i] = xs[i], ys[i] end
    local job = { out = opts.out, stats = {}, done = false, found = false }
    rec.job = job
    -- as WalkRoute's: the search's arrays are held (WalkRoute.busy) from its first run to its end
    local function release()
      if rec.runs > 0 then flags.busy = false end
    end
    function job.cancel()
      rec.cancels = rec.cancels + 1
      if not job.done then
        job.done, job.reason = true, "cancelled"
        release()
      end
    end
    function job.run()
      if job.done then return true end
      rec.runs = rec.runs + 1
      flags.busy = true
      if rec.runs < 2 then return false end
      answer(rec, job)
      job.done = true
      release()
      return true
    end
    jobs[#jobs + 1] = rec
    return job
  end

  -- Found: the walk runs through the chain's points.
  local function found(rec, job)
    local out = job.out
    for i = 1, rec.n do out.x[i], out.y[i] = rec.x[i], rec.y[i] end
    out.n, out.first, job.found = rec.n, 1, true
  end
  local function noway(_, job) job.out.n, job.found, job.reason = 0, false, "noway" end
  local function superseded(_, job) job.found, job.reason = false, "superseded" end

  -- The player's map and position (0-100) as the client reports them, and their world place.
  local function stand(mapID, x, y)
    env.C_Map.GetBestMapForUnit = function() return mapID end
    env.C_Map.GetPlayerMapPosition = function(m)
      if m == mapID then return vector(x / 100, y / 100) end
    end
    env.UnitOnTaxi = function() return false end
    pos.x, pos.y = worldOf(mapID, x, y)
  end

  -- The addon with the journey `opts.steps` (default journey()) started from Darkshore (30, 40).
  local function load(opts)
    opts = opts or {}
    made = { lines = {} }
    canvas = nil
    pos = { instance = 1 }
    local levels = {}
    function levels:GetValidFrameLevel() return 2006 end
    local function createLine(self, _, layer)
      local l = setmetatable({ owner = self, layer = layer, shown = true }, Line)
      made.lines[#made.lines + 1] = l
      return l
    end
    local wrap = {
      CreateFrame = function(orig)
        return function(kind, name, parent, template)
          local f = orig(kind, name, parent, template)
          rawset(f, "CreateLine", createLine)
          return f
        end
      end,
      WorldMapFrame = function(map)
        canvas = map._new("Frame", nil, map)
        canvas:SetSize(1000, 500)
        map.GetCanvas = function() return canvas end
        map.GetCanvasScale = function() return 1 end
        map.GetPinFrameLevelsManager = function() return levels end
        return map
      end,
      -- before the addon loads: Util.placeWorld keeps a map it could not place out for a while
      C_Map = function(m)
        m.GetWorldPosFromMapPos = function(mapID, p)
          local c, wx, wy = world(mapID, p.x, p.y)
          if c then return c, vector(wx, wy) end
        end
        return m
      end,
    }
    local globals = {
      UnitPosition = function()
        if pos.x == nil then return nil end
        return pos.x, pos.y, 0, pos.instance
      end,
      UnitLevel = function() return 18 end,
      CreateVector2D = function(x, y) return { x = x, y = y } end,
    }
    local load = opts.plain and loadWithoutWalks or loadWithWalks
    ns, env, fake = load({ state = withDone(FOUR), worldMap = true, wrap = wrap, globals = globals })
    fake.flush()
    wm = env.WorldMapFrame
    J = ns.UI.Journey
    JW = ns.JourneyWalks
    -- the contracts
    P = passes()
    ns.Passes = { get = function() return P end }
    flags = { searching = false, busy = false }
    wayNow, wayListeners = nil, {}
    ns.Way = {
      current = function() return wayNow end,
      onChange = function(fn) wayListeners[#wayListeners + 1] = fn end,
      progressed = function() end,
      searching = function() return flags.searching end,
      graph = function() return GRAPH end,
    }
    ns.UI.WayMap.hook()
    jobs, answer = {}, found
    ns.WalkRoute.busy = function() return flags.busy end
    ns.WalkRoute.chainJob = chainJob
    steps = opts.steps or journey()
    J.steps = function() return steps end
    stand(1439, 30, 40)
    assert.is_true(J.start())
  end

  -- A second of the background check's frame (its OnUpdate runs while it is shown).
  local function tick()
    local f = JW.frame
    if f and f:IsShown() then
      local fn = f:GetScript("OnUpdate")
      if fn then fn(f, 1) end
    end
  end

  -- The legs' searches: a check, then the scheduler's slices, `times` times.
  local function settle(times)
    for _ = 1, times or 1 do
      tick()
      fake.flush()
    end
  end

  -- The journey changed (a re-plan): the listeners are told.
  local function replan(list)
    steps = list
    assert.is_true(J.start())
  end

  -- The way to point (m, x, y) shows (UI/WayMap.lua), or none.
  -- partial: the way stops short of it (Contract W's w.partial, Task 3).
  local function wayTo(m, x, y, partial)
    if m then
      local tx, ty = worldOf(m, x, y)
      wayNow = { version = 1, mapID = 1, n = 2, first = 1, x = { pos.x, tx }, y = { pos.y, ty }, tx = tx, ty = ty,
        partial = partial or false }
    else
      wayNow = nil
    end
    for _, fn in ipairs(wayListeners) do fn() end
  end

  -- The journey's frame under the canvas: the first one there (the journey starts before any way).
  local function ours() return canvas and (canvas:GetChildren()) end

  local function tickMap()
    local f = ours()
    if f and f:IsVisible() then
      local fn = f:GetScript("OnUpdate")
      if fn then fn(f, 0.02) end
    end
  end

  local function open(mapID)
    wm:SetMapID(mapID)
    wm:Show()
    tickMap()
  end

  -- The gold segments shown, as { x1, y1, x2, y2 } (canvas units), in pool order.
  local function segments()
    local out = {}
    for _, l in ipairs(made.lines) do
      if l.layer == "ARTWORK" and l.shown and l.owner:IsVisible() then
        out[#out + 1] = { l.from[3], l.from[4], l.to[3], l.to[4] }
      end
    end
    return out
  end

  local function drawn(expected)
    local got = segments()
    assert.equal(#expected, #got, "segments")
    for i, e in ipairs(expected) do
      for k = 1, 4 do assert.near(e[k], got[i][k], 1e-3, "segment " .. i) end
    end
  end

  -- The journey's dots shown, as { x, y } canvas units, in pool order.
  local function dots()
    local out = {}
    local f = ours()
    if not f then return out end
    for _, t in ipairs({ f:GetRegions() }) do
      if t:IsShown() and f:IsVisible() then
        local p = t.points[1]
        assert.equal("CENTER", p[1])
        assert.equal(f, p[2])
        assert.equal("TOPLEFT", p[3])
        out[#out + 1] = { p[4], p[5] }
      end
    end
    return out
  end

  -- Whether every dot lies on the segment (ax, ay)-(bx, by), within 1e-6.
  local function onSegment(d, ax, ay, bx, by)
    for _, p in ipairs(d) do
      local cross = (bx - ax) * (p[2] - ay) - (by - ay) * (p[1] - ax)
      if math.abs(cross) > 1e-6 * math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) then return false end
    end
    return true
  end

  local function noErrors() assert.same({}, env.errors) end

  -- The points the n-th search was given, as { { x, y }, ... }.
  local function chainOf(n)
    local j, out = jobs[n], {}
    for i = 1, j.n do out[i] = { j.x[i], j.y[i] } end
    return out
  end
  local function at(m, x, y) return { worldOf(m, x, y) } end

  -- The n-th search was given these points (world yards, to 1e-6).
  local function searched(expected, n)
    local got = chainOf(n)
    assert.equal(#expected, #got, "points")
    for i, e in ipairs(expected) do
      assert.near(e[1], got[i][1], 1e-6, "point " .. i)
      assert.near(e[2], got[i][2], 1e-6, "point " .. i)
    end
  end

  -----------------------------------------------------------------------------
  -- The background searches.
  -----------------------------------------------------------------------------
  it("searches the legs after the first one at a time, in journey order, through their crossings", function()
    load()
    assert.equal(0, #jobs) -- the first check comes a second after the journey changed
    tick()
    assert.equal(1, #jobs)
    -- leg 2: from stop 1 to stop 2, on continent 1, in slices, over the way's walk graph
    local j = jobs[1]
    assert.equal(GRAPH, j.g)
    assert.equal(1, j.mapID)
    assert.is_true(j.sliced)
    searched({ at(1439, 40, 50), at(1439, 60, 70) }, 1)
    -- the player's faction and level; the start joins the nearest nodes of each layer
    assert.equal(1, j.opts.faction)
    assert.equal(18, j.opts.level)
    assert.is_false(j.opts.fromLayer)
    tick()
    assert.equal(1, #jobs) -- one at a time: its slices run in the scheduler
    fake.flush()
    assert.equal(2, j.runs)
    tick()
    -- leg 3: into Ashenvale through crossing 1's world place
    searched({ at(1439, 60, 70), { P.wx[1], P.wy[1] }, at(1440, 50, 50) }, 2)
    fake.flush()
    tick()
    -- leg 4: to the flight master; leg 5: from where the flight lands
    searched({ at(1440, 50, 50), at(1440, 60, 60) }, 3)
    fake.flush()
    tick()
    searched({ at(1411, 50, 50), at(1411, 40, 40) }, 4)
    settle(3)
    assert.equal(4, #jobs) -- the first leg, from the player, is never searched here
    for i = 2, 5 do assert.is_table(JW.walk(steps, i)) end
    assert.is_nil(JW.walk(steps, 1))
    assert.is_false(JW.frame:IsShown()) -- nothing left: the check stops
    noErrors()
  end)

  it("starts a search only while neither the way's own search nor another job searches", function()
    load()
    flags.searching = true
    tick()
    assert.equal(0, #jobs)
    flags.searching, flags.busy = false, true
    tick()
    assert.equal(0, #jobs)
    flags.busy = false
    tick()
    assert.equal(1, #jobs)
    noErrors()
  end)

  it("a superseded leg is tried again, and a leg gives way to the way's own search", function()
    load()
    answer = superseded
    settle()
    assert.equal(1, #jobs)
    assert.is_nil(JW.walk(steps, 2))
    answer = found
    tick()
    assert.equal(2, #jobs)
    assert.same(chainOf(1), chainOf(2)) -- the same leg again
    fake.flush()
    assert.is_table(JW.walk(steps, 2))
    -- the way's own search is wanted while leg 3 runs: it is cancelled at its next slice
    tick()
    assert.equal(3, #jobs)
    flags.searching = true
    fake.flush()
    assert.equal(0, jobs[3].runs)
    assert.is_true(jobs[3].cancels >= 1)
    assert.is_nil(JW.walk(steps, 3))
    tick()
    assert.equal(3, #jobs) -- waits while the way searches
    flags.searching = false
    tick()
    assert.equal(4, #jobs)
    assert.same(chainOf(3), chainOf(4))
    fake.flush()
    assert.is_table(JW.walk(steps, 3))
    noErrors()
  end)

  it("keeps a leg not found as not found: it is not searched again", function()
    load()
    answer = noway
    settle(4)
    assert.equal(4, #jobs)
    settle(2)
    assert.equal(4, #jobs)
    for i = 2, 5 do assert.is_nil(JW.walk(steps, i)) end
    -- one found in part only (Contract C's partial) counts as not found
    load()
    answer = function(rec, job)
      found(rec, job)
      job.partial, job.reason = true, "noway"
    end
    settle()
    assert.is_nil(JW.walk(steps, 2))
    noErrors()
  end)

  it("reuses the legs found across a re-plan, and keeps at most LEG_MAX of them", function()
    load()
    assert.equal(12, ns.Tuning.WAY.LEG_MAX)
    settle(4)
    assert.equal(4, #jobs)
    -- a re-plan: new step tables with the same points and crossings, and one stop more
    local list = journey()
    list[6] = turnin(1411, 45, 45, nil, 1081)
    replan(list)
    settle(3)
    assert.equal(5, #jobs) -- only the new leg
    searched({ at(1411, 40, 40), at(1411, 45, 45) }, 5)
    for i = 2, 6 do assert.is_table(JW.walk(list, i)) end
    -- another crossing makes another leg
    local other = journey()
    other[3].via = { 2 }
    assert.is_nil(JW.walk(other, 3))
    -- a journey of 16 stops: the first 12 legs after the first are searched and kept
    list = {}
    for i = 1, 16 do list[i] = turnin(1439, 10 + i * 5, 50) end
    replan(list)
    settle(20)
    assert.equal(5 + 12, #jobs)
    for i = 2, 13 do assert.is_table(JW.walk(list, i)) end
    for i = 14, 16 do assert.is_nil(JW.walk(list, i)) end
    -- the legs the journey no longer has made room
    local kept = 0
    for i = 2, 6 do
      if JW.walk(journey(), i) then kept = kept + 1 end
    end
    assert.equal(0, kept)
    noErrors()
  end)

  it("keeps at most LEG_POINTS points of a walk: its ends, and points evenly between", function()
    load()
    assert.equal(256, ns.Tuning.WAY.LEG_POINTS)
    answer = function(rec, job)
      local out = job.out
      for i = 1, 600 do
        out.x[i], out.y[i] = rec.x[1] + i, rec.y[1]
      end
      out.n, job.found = 600, true
    end
    settle()
    local w = JW.walk(steps, 2)
    assert.equal(256, w.n)
    assert.equal(1, w.cont)
    assert.equal(jobs[1].x[1] + 1, w.x[1])
    assert.equal(jobs[1].x[1] + 600, w.x[256])
    for i = 2, 256 do
      local d = w.x[i] - w.x[i - 1]
      assert.is_true(d >= 2 and d <= 3)
    end
    noErrors()
  end)

  -----------------------------------------------------------------------------
  -- The drawing.
  -----------------------------------------------------------------------------
  it("draws a found leg as gold dots along its walk, and the line no more there", function()
    load()
    open(1439)
    settle() -- leg 2 found
    tickMap()
    -- leg 2 runs from (400, -250) to (600, -350) on Darkshore's canvas: 223.6 units, a dot every 12
    local d = dots()
    assert.equal(19, #d)
    assert.near(400, d[1][1], 1e-6)
    assert.near(-250, d[1][2], 1e-6)
    for i = 2, #d do
      assert.near(12, math.sqrt((d[i][1] - d[i - 1][1]) ^ 2 + (d[i][2] - d[i - 1][2]) ^ 2), 1e-6)
    end
    assert.is_true(onSegment(d, 400, -250, 600, -350))
    -- the way's look: gold discs 6 px wide
    for _, t in ipairs({ ours():GetRegions() }) do
      assert.equal("Interface\\CharacterFrame\\TempPortraitAlphaMask", t.texture)
      assert.same({ 1.0, 0.82, 0.0 }, { t.vertex[1], t.vertex[2], t.vertex[3] })
      assert.equal(6, t.width)
      assert.equal(6, t.height)
    end
    -- the line: from the player to stop 1, then from stop 2 to crossing 1 (leg 3 not found yet)
    local px, py = onZone(30, 40)
    drawn({ { px, py, 400, -250 }, { 600, -350, 450, -495 } })
    -- leg 3 found: its dots run from stop 2 to the crossing, and on (off this map) to Ashenvale
    settle()
    tickMap()
    drawn({ { px, py, 400, -250 } })
    d = dots()
    assert.is_true(#d > 19)
    local leg3 = {}
    for i = 20, #d do leg3[#leg3 + 1] = d[i] end
    assert.is_true(onSegment(leg3, 600, -350, 450, -495))
    noErrors()
  end)

  it("a leg not found yet, or not at all, is the line through its crossings, never straight across the border", function()
    load()
    open(1439)
    local px, py = onZone(30, 40)
    -- Darkshore: the player, stops 1 and 2, crossing 1 at the zone's edge; Ashenvale is not on it
    drawn({ { px, py, 400, -250 }, { 400, -250, 600, -350 }, { 600, -350, 450, -495 } })
    -- Ashenvale: from crossing 1 at its top edge to stop 3, then to the flight master
    wm:SetMapID(1440)
    tickMap()
    local cx = (0.38 + 0.45 * 0.14 - 0.30) / 0.25 * 1000
    local cy = -((0.12 + 0.99 * 0.21) - 0.33) / 0.17 * 500
    drawn({ { cx, cy, 500, -250 }, { 500, -250, 600, -300 } })
    -- Kalimdor: stop 2, crossing 1, stop 3, not stop 2 straight to stop 3
    wm:SetMapID(1414)
    tickMap()
    local k = {
      { onKalimdor(1439, 30, 40) }, { onKalimdor(1439, 40, 50) }, { onKalimdor(1439, 60, 70) },
      { onKalimdor(1439, 45, 99) }, { onKalimdor(1440, 50, 50) }, { onKalimdor(1440, 60, 60) },
      { onKalimdor(1411, 50, 50) }, { onKalimdor(1411, 40, 40) },
    }
    local expected = {}
    for i = 2, #k do expected[i - 1] = { k[i - 1][1], k[i - 1][2], k[i][1], k[i][2] } end
    drawn(expected)
    -- not found at all: the same line, and no dots
    answer = noway
    settle(4)
    tickMap()
    drawn(expected)
    assert.same({}, dots())
    noErrors()
  end)

  it("the first leg is left to the way: never searched here, and while a way to the stop shows, not drawn", function()
    -- stop 1 lies in Ashenvale, through crossing 1 from the player in Darkshore
    load({ steps = { turnin(1440, 50, 50, { 1 }, 965), turnin(1440, 60, 60, nil, 966) } })
    open(1439)
    local px, py = onZone(30, 40)
    drawn({ { px, py, 450, -495 } }) -- no way: the line from the player to the crossing
    settle(3)
    assert.equal(1, #jobs)
    searched({ at(1440, 50, 50), at(1440, 60, 60) }, 1) -- leg 2 only
    wayTo(1440, 50, 50)
    tickMap()
    drawn({}) -- the way's dots are the first leg: neither its line nor its crossing
    wayTo(1440, 60, 60) -- a way to something else leaves the line whole
    tickMap()
    drawn({ { px, py, 450, -495 } })
    wayTo(1440, 50, 50, true) -- a way that stops short of the stop (a piece not found) too
    tickMap()
    drawn({ { px, py, 450, -495 } })
    noErrors()
  end)

  it("gives way before its first run to a job that took the search's arrays meanwhile, never to its own hold", function()
    load()
    tick()
    assert.equal(1, #jobs)
    flags.busy = true -- another job took the search's arrays before the leg's first slice
    fake.flush()
    assert.equal(0, jobs[1].runs)
    assert.is_true(jobs[1].cancels >= 1)
    assert.is_nil(JW.walk(steps, 2))
    flags.busy = false
    tick()
    assert.equal(2, #jobs)
    fake.flush() -- the leg's own hold from its first slice does not stop it
    assert.equal(2, jobs[2].runs)
    assert.is_table(JW.walk(steps, 2))
    assert.is_false(flags.busy)
    noErrors()
  end)

  it("rides keep their line: the flight from its flight master to where it lands", function()
    load()
    settle(4)
    open(1414)
    -- leg 1 (no way) and the flight are lines; legs 2 to 5 are dots
    local px, py = onKalimdor(1439, 30, 40)
    local ax, ay = onKalimdor(1439, 40, 50)
    local fx, fy = onKalimdor(1440, 60, 60)
    local lx, ly = onKalimdor(1411, 50, 50)
    drawn({ { px, py, ax, ay }, { fx, fy, lx, ly } })
    assert.is_true(#dots() > 0)
    noErrors()
  end)

  it("searches nothing in combat or with the setting off, and draws found legs as lines with it off", function()
    load()
    fake.combat(true)
    tick()
    assert.equal(0, #jobs)
    fake.combat(false)
    settle()
    assert.equal(1, #jobs)
    open(1439)
    assert.equal(19, #dots())
    ns.Settings.set("wayMap", false)
    tickMap()
    assert.same({}, dots())
    local px, py = onZone(30, 40)
    drawn({ { px, py, 400, -250 }, { 400, -250, 600, -350 }, { 600, -350, 450, -495 } })
    settle(2)
    assert.equal(1, #jobs)
    ns.Settings.set("wayMap", true)
    settle()
    assert.equal(2, #jobs)
    tickMap()
    assert.is_true(#dots() > 19)
    noErrors()
  end)

  it("in an instance or on another continent nothing is searched until the player is back", function()
    load()
    pos.x = nil -- an instance: no world place
    tick()
    assert.equal(0, #jobs)
    pos.x, pos.y, pos.instance = 100, 100, 0 -- the Eastern Kingdoms
    tick()
    assert.equal(0, #jobs)
    stand(1439, 30, 40)
    pos.instance = 1
    tick()
    assert.equal(1, #jobs)
    noErrors()
  end)

  describe("without the data or the other tasks' parts", function()
    local cases = {
      { "no passes", function() ns.Passes = nil end },
      { "no passes data", function() P = nil end },
      { "no WalkRoute.chainJob", function() ns.WalkRoute.chainJob = nil end },
      { "no WalkRoute.busy", function() ns.WalkRoute.busy = nil end },
      { "no Way.searching", function() ns.Way.searching = nil end },
      { "no walk graph", function() ns.Way.graph = function() return nil end end },
      { "no Way.graph", function() ns.Way.graph = nil end },
    }
    for _, case in ipairs(cases) do
      it(case[1] .. ": nothing is searched, and nothing errors", function()
        load()
        case[2]()
        settle(3)
        assert.equal(0, #jobs)
        open(1439)
        assert.same({}, dots())
        noErrors()
      end)
    end

    it("without the passes the line is today's: straight from stop to stop", function()
      load()
      ns.Passes = nil
      open(1439)
      local px, py = onZone(30, 40)
      drawn({ { px, py, 400, -250 }, { 400, -250, 600, -350 } })
      noErrors()
    end)

    it("without Core/JourneyWalks.lua (a /reload-only update) the line still goes through the crossings", function()
      load({ plain = true })
      assert.is_nil(ns.JourneyWalks)
      open(1439)
      local px, py = onZone(30, 40)
      drawn({ { px, py, 400, -250 }, { 400, -250, 600, -350 }, { 600, -350, 450, -495 } })
      assert.same({}, dots())
      noErrors()
    end)
  end)
end)

describe("Way.graph", function()
  it("is the walk graph the way searches on, made once; nil without the walk data", function()
    local ns = ui.load({ noData = true })
    assert.is_nil(ns.Way.graph())
    ns = ui.load({ noData = true })
    ns.Data = ns.Data or {}
    ns.Data.walk = { [1] = {} }
    local g, made = {}, 0
    ns.WalkGraph.new = function(data)
      made = made + 1
      assert.equal(ns.Data.walk, data)
      return g
    end
    assert.equal(g, ns.Way.graph())
    assert.equal(g, ns.Way.graph())
    assert.equal(1, made)
  end)
end)
