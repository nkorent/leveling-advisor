-- Hub metrics of the optimised route (1.12.0), to judge a route the way hand-written guides are
-- built: how many quest pickups and hand-ins one visit to a quest giver's place serves, how many
-- visits serve only one, how often a place is visited again, and the yards walked. One character
-- plays the route from level 1 on the shipped data (levels are taken at the route's level stops,
-- the fill between them is not played). Run from the repo root:
--   luajit tools/guided-metrics.lua [faction raceMask classFile classMask]
--   IMPROVE=1 luajit tools/guided-metrics.lua ...   the visit's steps in the optimizer's order
--                                                   (Engine.route's, as in game since 1.12.0)
--   STRAIGHT=1 ...                                  the order worked out by straight lines (before
--                                                   1.13.0: no detours, Engine/Detours.lua)
-- The yards walked are the walk's either way: the straight line plus a zone's detour.
-- A place: pickups and hand-ins within 4 map units of each other on one map; an objective between
-- two ends the visit.
local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.loadData({}).Data)
local faction, race, class, cmask = arg[1] or "Horde", tonumber(arg[2] or 2), arg[3] or "WARRIOR", tonumber(arg[4] or 1)
local start = { Horde = { 1411, 43, 68 }, Alliance = { 1429, 48, 42 } }
local s = { faction = faction, raceMask = race, classFile = class, classMask = cmask, level = 1,
  mapID = start[faction][1], x = start[faction][2], y = start[faction][3], completed = {}, log = {}, ignored = {},
  recordedXP = {}, settings = { elite = false, dungeons = false, fixedGuide = true }, guided = { done = {} } }
local detours = db.data.detours
if os.getenv("STRAIGHT") then db.data.detours = nil end
local acts = {} -- { kind, mapID, x, y, level }
for _ = 1, 3000 do
  local now = {} for k, v in pairs(s) do now[k] = v end s = now
  local res = ns.Guided.scan(db, s)
  if not res or res.finished then break end
  s.guided.part = res.part.name
  for k in pairs(res.passed) do s.guided.done[k] = true end
  local sp = res.special
  if sp and sp.kind == "l" then s.level = sp.level elseif sp then s.guided.done[sp.key] = true end
  if #res.actions == 0 and not sp then break end
  local list = res.actions
  if os.getenv("IMPROVE") and #res.steps > 1 then
    local t0 = os.clock()
    local ok, steps, st = pcall(ns.RouteImprove.improve, db, res.steps, { mapID = s.mapID, x = s.x, y = s.y }, { fixed = 0 })
    local dt = os.clock() - t0
    TT = (TT or 0) + dt; TN = (TN or 0) + 1; if dt > (TMAX or 0) then TMAX = dt; TSTEPS = #res.steps end
    if ok and steps then
      list = {}
      for _, st in ipairs(steps) do
        for _, a in ipairs(st.actions) do list[#list + 1] = { a[1], a[2], a[3], mapID = st.mapID, x = st.x, y = st.y } end
      end
    else FAILS = (FAILS or 0) + 1; ERR = steps end
  end
  for _, a in ipairs(list) do
    if a[2] == "pickup" then s.log[a[1]] = {}
    elseif a[2] == "objective" then s.log[a[1]] = { complete = true }
    else s.log[a[1]] = nil; s.completed[a[1]] = true end
    acts[#acts + 1] = { a[2], a.mapID, a.x, a.y, s.level }
    s.mapID, s.x, s.y = a.mapID, a.x, a.y
  end
end
db.data.detours = detours
local function report(lo, hi)
  local visits, cur, obj, yards, zoneChanges, lastMap = {}, nil, 0, 0, 0, nil
  local px, py, pm
  local n = 0
  for _, a in ipairs(acts) do
    if a[5] >= lo and a[5] <= hi then
      n = n + 1
      if pm == a[2] then
        yards = yards + (ns.Detours.walk(db, { pm, px, py }, { a[2], a[3], a[4] }) or 0)
      elseif pm then zoneChanges = zoneChanges + 1 end
      pm, px, py = a[2], a[3], a[4]
      if a[1] == "objective" then
        obj = obj + 1; cur = nil
      else
        if cur and cur.m == a[2] and math.sqrt((cur.x - a[3]) ^ 2 + (cur.y - a[4]) ^ 2) <= 4 then
          cur.n = cur.n + 1
        else
          cur = { m = a[2], x = a[3], y = a[4], n = 1 }; visits[#visits + 1] = cur
        end
      end
    end
  end
  local hubs, tx, single = {}, 0, 0
  for _, v in ipairs(visits) do
    tx = tx + v.n
    if v.n == 1 then single = single + 1 end
    local found
    for _, h in ipairs(hubs) do
      if h.m == v.m and math.sqrt((h.x - v.x) ^ 2 + (h.y - v.y) ^ 2) <= 4 then h.c = h.c + 1; found = true; break end
    end
    if not found then hubs[#hubs + 1] = { m = v.m, x = v.x, y = v.y, c = 1 } end
  end
  if #visits == 0 then return end
  table.sort(hubs, function(a, b) return a.c > b.c end)
  print(string.format("L%2d-%2d actions %4d hubvisits %3d tx/visit %.1f single %3d (%d%%) hubs %3d visits/hub %.1f obj %3d zonechanges %2d walk %dk yd  top hub visits: %d %d %d",
    lo, hi, n, #visits, tx / #visits, single, 100 * single / #visits, #hubs, #visits / #hubs, obj, zoneChanges,
    yards / 1000, hubs[1].c, hubs[2] and hubs[2].c or 0, hubs[3] and hubs[3].c or 0))
end
print(faction, race, class, "actions", #acts, "level", s.level, "improve fails", FAILS, ERR)
if TN then print(string.format("improve: %d calls, mean %.1f ms, max %.1f ms (%d steps)", TN, 1000 * TT / TN, 1000 * TMAX, TSTEPS)) end
for _, b in ipairs({ { 1, 6 }, { 7, 12 }, { 13, 17 }, { 18, 22 }, { 23, 30 }, { 31, 40 }, { 41, 50 }, { 51, 60 }, { 1, 60 } }) do report(b[1], b[2]) end
