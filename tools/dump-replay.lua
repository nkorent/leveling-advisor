-- Replays an "/advisor dump" (decoded by tools/dump-decode.py) on the shipped data: what the
-- guide decides for that character, the zones it ranks and the steps it leads through.
--   tools/dump-decode.py dump.txt /tmp/dump.lua && luajit tools/dump-replay.lua /tmp/dump.lua
local RE = loadfile("tools/route-eval.lua")("--lib")
local ns = RE.ns
local db = ns.DB.new(RE.load(RE.ROOT, true).Data)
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
