-- Replays an "/advisor dump" (decoded by tools/dump-decode.py) on the shipped data: what the
-- guide decides for that character, the zones it ranks and the steps it leads through.
--   tools/dump-decode.py dump.txt /tmp/dump.lua && luajit tools/dump-replay.lua /tmp/dump.lua
local RE = loadfile("tools/route-eval.lua")("--lib")
local ns = RE.ns
local data = RE.load(RE.ROOT, true).Data
local db = ns.DB.new(data)
-- the passes between zones, for the Turn-in route's walks (Engine/Passes.lua reads ns.Data.passes)
ns.Data = ns.Data or {}
ns.Data.passes = ns.Data.passes or data.passes
local dump = dofile(arg[1])
local state = dump.state
local done = {}
for _, id in ipairs(state.completed or {}) do done[id] = true end
state.completed, state.guided = done, dump.guided
state.ignored, state.log, state.recordedXP = state.ignored or {}, state.log or {}, {}
local function zone(m) local z = m and db:zone(m); return z and z.name or tostring(m) end
local function steps(list, n)
  for i, s in ipairs(list or {}) do
    if i > n then break end
    for _, a in ipairs(s.actions or {}) do
      local q = db:quest(a[1])
      print(string.format("    %-22s %-9s %s (%s, level %s)%s", zone(s.mapID), tostring(a[2]), q and q.name or "?", tostring(a[1]),
        tostring(q and q.level), q and q.dungeonQuest and " [dungeon]" or ""))
    end
  end
end
print(string.format("addon %s  %s  class %s  level %s  at %s %.1f,%.1f", tostring(dump.addon), tostring(state.faction),
  tostring(state.classFile), tostring(state.level), zone(state.mapID), state.x or 0, state.y or 0))
print("settings:")
for k, v in pairs(state.settings or {}) do print("  ", k, tostring(v)) end
print("log:")
for id, e in pairs(state.log) do
  local q = db:quest(id)
  print(string.format("  %s %s%s", tostring(id), q and q.name or "(not in data)", type(e) == "table" and e.complete and " (complete)" or ""))
end
if ns.Guided.leads(db, state) or (state.settings and state.settings.fixedGuide) then
  local res = ns.Guided.scan(db, state)
  print(string.format("route: part %s, map %s, dungeon %s, fill %s, closing %s, finished %s", tostring(res.part and res.part.name),
    zone(res.mapID), tostring(type(res.dungeon) == "table" and res.dungeon.key or res.dungeon), tostring(res.fill),
    tostring(res.closing), tostring(res.finished)))
  steps(res.steps, 25)
end
local rec = ns.Engine.compute(db, state)
print("zones:")
for i, z in ipairs(rec.zones) do
  if i > 5 then break end
  print(string.format("  %s: %s quests%s", zone(z.mapID), tostring(z.questCount), z.errand and " (errand)" or ""))
  if i <= 2 then steps(ns.Engine.route(db, state, z.mapID, rec), 12) end
end

-- The Turn-in route (dumps of 1.14.2 and later carry `travel`): what the character saw, and the
-- plan the shipped data gives from the same travel facts.
local travel = dump.travel
if type(travel) == "table" then
  local function line(st)
    return string.format("    %-8s %-22s %5.1f,%5.1f  -> %s  %s  %ss", tostring(st.kind), zone(st.mapID), st.x or 0, st.y or 0,
      st.to and zone(st.to) or "", tostring(st.label or ""), tostring(st.seconds and math.floor(st.seconds) or "?"))
  end
  print(string.format("travel: speed %s, swim %s, %d flight points placed of %s saved", tostring(travel.speed),
    tostring(travel.swim), #(travel.flights or {}), tostring(travel.saved)))
  for _, f in ipairs(travel.flights or {}) do
    print(string.format("    flight point %-28s %-22s %5.1f,%5.1f", tostring(f.name), zone(f.mapID), f.x or 0, f.y or 0))
  end
  local b = travel.bind
  if b then print(string.format("  bind: %s (%s %.1f,%.1f), stone %s", tostring(b.name), zone(b.mapID), b.x or 0, b.y or 0,
    travel.hearth and "ready" or "not ready")) end
  print("turn-in route in the dump:")
  for _, st in ipairs(travel.journey or {}) do print(line(st)) end
  local h = travel.hearth
  local plan, why = ns.Journey.plan(db, state, { speed = travel.speed, swim = travel.swim, flights = travel.flights,
    hearth = h and { point = { mapID = h.mapID, x = h.x, y = h.y }, name = h.name } or nil })
  print("turn-in route planned again:", plan and (math.floor(plan.seconds) .. "s") or tostring(why))
  for _, st in ipairs(plan and plan.steps or {}) do print(line(st)) end
end
