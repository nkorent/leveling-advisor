-- Fixed guide simulator (1.9.0): every race and class follows the optimised leveling guide
-- (Engine/Guided.lua) from level 1 on the shipped data, and the run says how far the guide leads,
-- how much is ground out and which of its steps the data cannot serve. Run from the repo root:
--   luajit tools/guided-sim.lua                 every race and class, one line each
--   luajit tools/guided-sim.lua undead MAGE -v  one character, its parts in order
--   luajit tools/guided-sim.lua -d              with the dungeon runs: one line per dungeon and side
--   luajit tools/guided-sim.lua orc MAGE -d -v  one character, each dungeon run step by step
-- A dungeon run (-d): the quests are picked up and the chain steps done as the guide lists them,
-- at the entrance every quest it names is finished, and the hand-ins follow.
-- The model is the playthrough's (tools/playthrough.lua): a pickup puts the quest in the log, an
-- objective finishes it, a turn-in pays XP.estimate at the level reached by then, and every quest
-- XP point brings `KILL` more from the mobs on the way. At a level the guide asks for the live
-- recommendation leads (Engine.compute and Engine.route, as in the addon: the guide steps aside),
-- one plan after the other; only when that has nothing to do is the level ground out (groundXP).
local RE = loadfile("tools/route-eval.lua")("--lib")
local ns = RE.ns
local db = ns.DB.new(RE.load(RE.ROOT, true).Data)
local G = ns.Guided
local KILL = tonumber(os.getenv("KILL")) or 1
-- experiments: AHEAD, QABOVE, LOGMAX override the zone-by-zone tuning
for env, key in pairs({ AHEAD = "ROUTE_MERGE_AHEAD", QABOVE = "ROUTE_MERGE_QUEST_ABOVE", LOGMAX = "ROUTE_MERGE_LOG_MAX", FILLMIN = "FILL_MIN_QUESTS" }) do
  if os.getenv(env) then ns.Tuning[key] = tonumber(os.getenv(env)) end
end
local RACES = {
  { "human", "Alliance", 1, { 1429, 48.2, 42.9 } }, { "dwarf", "Alliance", 4, { 1426, 29.9, 71.2 } },
  { "nightelf", "Alliance", 8, { 1438, 58.7, 44.3 } }, { "gnome", "Alliance", 64, { 1426, 29.9, 71.2 } },
  { "skyborne-a", "Alliance", 2 ^ 32, { 2521, 43.8, 24.1 } }, { "orc", "Horde", 2, { 1411, 43.3, 68.5 } },
  { "undead", "Horde", 16, { 1420, 30.9, 66.1 } }, { "tauren", "Horde", 32, { 1412, 44.9, 77.0 } },
  { "troll", "Horde", 128, { 1411, 43.3, 68.5 } }, { "skyborne-h", "Horde", 2 ^ 33, { 2521, 43.8, 24.1 } },
}
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_MASK = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128,
  WARLOCK = 256, DRUID = 1024 }
local need = RE.XP_TO_LEVEL
HOPS = { fill = 0, stop = 0, route = 0 }
local verbose, dungeons = false, false
for _, a in ipairs(arg) do
  if a == "-v" then verbose = true end
  if a == "-d" then dungeons = true end
end
local FACTION_ID = { Alliance = 1, Horde = 2 }

-- What a dungeon's listed quests came to for the character: done, and the rest by reason.
local function coverage(d, state)
  local done, rest = 0, {}
  for _, id in ipairs(d.quests or {}) do
    local q = db:quest(id)
    if state.completed[id] then
      done = done + 1
    elseif not q then
      rest[#rest + 1] = id .. ":not-in-data"
    else
      local status, why = ns.Eligibility.check(db, q, state)
      if why ~= "faction" and why ~= "race" and why ~= "class" then
        rest[#rest + 1] = id .. ":" .. (state.log[id] and "in-log" or tostring(why or status))
      end
    end
  end
  return done, rest
end

local function run(race, class)
  local state = { faction = race[2], raceMask = race[3], classFile = class, classMask = CLASS_MASK[class], level = 1, xp = 0,
    mapID = race[4][1], x = race[4][2], y = race[4][3], completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = false, dungeons = dungeons, fixedGuide = true }, guided = { done = {}, dungeons = {} } }
  local runs, cur = {}, nil
  local function gain(xp)
    state.xp = state.xp + xp
    while need[state.level] and state.xp >= need[state.level] do
      state.xp = state.xp - need[state.level]
      state.level = state.level + 1
    end
  end
  local function fresh() -- a new state table: the scan is kept per state
    local s = {}
    for k, v in pairs(state) do s[k] = v end
    state = s
  end
  local ground, turnins, rounds, parts, last, stuck, maps, filled = 0, 0, 0, {}, nil, nil, 0, 0
  local peak = 0
  local chain = G.chain(db, state)
  if #chain == 0 then return { none = true } end
  -- with the dungeon runs the guide is played to its end: the last dungeons are best at 59
  while (dungeons or state.level < 60) and rounds < 5000 do
    rounds = rounds + 1
    local carried = 0
    for _ in pairs(state.log) do carried = carried + 1 end
    if carried > peak then peak = carried end
    fresh()
    local res = G.scan(db, state)
    if not res or res.finished then break end
    for _, k in ipairs(res.dungeonsEnded or {}) do state.guided.dungeons[k] = true end
    state.guided.dungeon = res.dungeon
    state.guided.filling = res.fill ~= nil or nil
    if cur and cur.key ~= res.dungeon then
      cur.done, cur.rest = coverage(db:dungeon(cur.key), state)
      cur.endLevel, cur = state.level, nil
    end
    if res.dungeon and not cur then
      cur = { key = res.dungeon, level = state.level, pickups = 0, chain = 0, turnins = 0, inside = 0, maps = {},
        nmaps = 0, rounds = 0, log = {}, listed = {} }
      for _, id in ipairs(db:dungeon(cur.key).quests or {}) do cur.listed[id] = true end
      runs[#runs + 1] = cur
    end
    if cur then
      cur.rounds = cur.rounds + 1
      if cur.rounds > 400 then stuck = "dungeon " .. cur.key; break end
    end
    state.guided.part = res.part.name
    for k in pairs(res.passed) do state.guided.done[k] = true end
    if res.part ~= last then
      last = res.part
      parts[#parts + 1] = string.format("%s @%d", res.part.name, state.level)
    end
    local sp = res.special
    if not res.fill then state.guided.fillWide = nil end
    if res.fill then
      -- the live recommendation fills the gap: the first ranked zone with steps, played to its end
      local steps
      local function live(n)
        local rec = ns.Engine.compute(db, state)
        for i, z in ipairs(rec.zones) do
          if i > n then break end
          local r = ns.Engine.route(db, state, z.mapID, rec)
          if r and #r > 0 then return r end
        end
      end
      steps = live(res.closing and 2 or 99)
      if not steps and not res.closing and not state.guided.fillWide then
        -- Advisor.compute's rule: no quest of one zone is left, the ones that lead elsewhere count
        state.guided.fillWide = true
        fresh()
        res = G.scan(db, state)
        steps = live(99)
      end
      if not steps and res.closing then
        state.guided.filling = nil -- nothing to lead to: the guide goes on (Advisor.compute's rule)
      elseif not steps then
        local from = state.level
        ground = ground + (need[state.level] - state.xp)
        gain(need[state.level] - state.xp)
        if verbose then parts[#parts + 1] = string.format("   grind %d -> %d", from, state.level) end
      else
        if verbose then
          local seq, lastm = {}, state.mapID
          for _, step in ipairs(steps) do if step.mapID ~= lastm then seq[#seq + 1] = (db:zone(step.mapID) or {}).name or "?"; lastm = step.mapID end end
          parts[#parts + 1] = string.format("   %s L%d need %d from %s: %d steps -> %s", res.closing and "closing" or "fill", state.level, res.fill,
            (db:zone(state.mapID) or {}).name or "?", #steps, table.concat(seq, " > "))
        end
        for _, step in ipairs(steps) do
          if not res.closing and state.level >= res.fill then break end -- the level is there: the next scan decides
          for _, a in ipairs(step.actions) do
            local id, kind, e = a[1], a[2], state.log[a[1]]
            if kind == "pickup" then
              state.log[id] = { complete = false, objectives = {} }
            elseif kind == "objective" and e then
              e.objectives = e.objectives or {}
              if a[3] then e.objectives[a[3]] = { finished = true } else e.plain = true end
            elseif kind == "turnin" then
              local q = db:quest(id)
              state.completed[id], state.log[id] = true, nil
              turnins, filled = turnins + 1, filled + 1
              gain((ns.XP.estimate(q, state.level, state.recordedXP) or 0) * (1 + KILL))
            end
          end
          if step.mapID ~= nil and step.mapID ~= state.mapID then maps = maps + 1; HOPS.fill = HOPS.fill + 1 end
          state.mapID, state.x, state.y = step.mapID, step.x, step.y
        end
        for id, e in pairs(state.log) do
          local open = false
          for _, p in ipairs(db:quest(id).points or {}) do
            local i = type(p.objective) == "table" and p.objective.index or nil
            if not ((i and e.objectives and e.objectives[i] and e.objectives[i].finished) or (not i and e.plain)) then open = true end
          end
          if not open then e.complete = true end
        end
      end
    elseif sp and sp.kind == "d" then
      if not (sp.mapID and sp.x and sp.y) then stuck = "dungeon " .. cur.key .. " (no entrance)"; break end
      if not cur.entered then
        cur.entered = true
        cur.inside = #sp.quests
        cur.log[#cur.log + 1] = string.format("   ENTER %s on map %s with %d quests", sp.text, sp.mapID, #sp.quests)
      end
      for _, id in ipairs(sp.quests) do
        local q = db:quest(id)
        local t = q and (q.turnIn or q.giver)
        if t and t.mapID and t.x then
          state.log[id] = { complete = true, objectives = {} }
        else -- handed in inside
          state.log[id] = nil
          state.completed[id] = true
          cur.turnins = cur.turnins + 1
          gain((ns.XP.estimate(q, state.level, state.recordedXP) or 0))
        end
        cur.log[#cur.log + 1] = string.format("     inside: %d %s", id, q and q.name or "?")
      end
      if sp.mapID ~= nil and sp.mapID ~= state.mapID then maps = maps + 1; HOPS.stop = HOPS.stop + 1 end
      state.mapID, state.x, state.y = sp.mapID, sp.x, sp.y
    elseif sp then
      state.guided.done[sp.key] = true
      if sp.mapID ~= nil and sp.mapID ~= state.mapID then maps = maps + 1; HOPS.stop = HOPS.stop + 1 end
      state.mapID, state.x, state.y = sp.mapID, sp.x, sp.y
    elseif #res.actions == 0 then
      stuck = res.part.name
      break
    else
      for _, a in ipairs(res.actions) do
        local id, kind = a[1], a[2]
        if cur then
          local q = db:quest(id)
          if not cur.maps[a.mapID] then cur.maps[a.mapID] = true; cur.nmaps = cur.nmaps + 1 end
          if kind == "pickup" then cur.pickups = cur.pickups + 1 end
          if kind == "turnin" then cur.turnins = cur.turnins + 1 end
          if kind == "turnin" and not cur.listed[id] then cur.chain = cur.chain + 1 end
          cur.log[#cur.log + 1] = string.format("   %-9s %d %s%s  [map %s]", kind, id, q and q.name or "?",
            cur.listed[id] and "" or " (chain)", a.mapID)
        end
        if kind == "pickup" then
          -- a quest with nothing to do but talk is ready to hand in at once (Adapter's talkTo)
          local q = db:quest(id)
          state.log[id] = { complete = q ~= nil and not (q.objectives or {})[1] and not (q.points or {})[1], objectives = {} }
        elseif kind == "objective" then
          state.log[id] = { complete = true, objectives = {} }
        else
          local q = db:quest(id)
          local xp = q and ns.XP.estimate(q, state.level, state.recordedXP) or 0
          state.log[id] = nil
          state.completed[id] = true
          turnins = turnins + 1
          gain(xp * (1 + KILL))
        end
        if a.mapID ~= nil and a.mapID ~= state.mapID then maps = maps + 1; HOPS.route = HOPS.route + 1 end
        state.mapID, state.x, state.y = a.mapID, a.x, a.y
      end
    end
  end
  local left = 0
  for _ in pairs(state.log) do left = left + 1 end
  if os.getenv("LOGDUMP") then
    local own = {}
    for _, g in ipairs(chain) do
      for list in (g.steps or ""):gmatch("%a\t([%d+]*)[^\n]*") do
        for id in list:gmatch("%d+") do own[tonumber(id)] = true end
      end
    end
    for id, e in pairs(state.log) do
      local q = db:quest(id)
      local t = q.turnIn or q.giver or {}
      print(string.format("LOG %d %s own=%s complete=%s dungeon=%s points=%d objectives=%d turnin=%s lvl=%s", id, q.name, tostring(own[id] or false),
        tostring(e.complete), tostring(q.dungeonQuest), #(q.points or {}), #(q.objectives or {}), tostring(t.mapID), tostring(q.level)))
    end
  end
  if cur then
    cur.done, cur.rest = coverage(db:dungeon(cur.key), state)
    cur.endLevel, cur.open = state.level, true
  end
  return { runs = runs, faction = race[2], filled = filled, peak = peak, level = state.level, ground = ground, turnins = turnins, parts = parts, stuck = stuck,
    chain = #chain, left = left, maps = maps, rounds = rounds }
end

local only, onlyClass = nil, nil
for _, a in ipairs(arg) do
  if a ~= "-v" and a ~= "-d" then if only then onlyClass = a else only = a end end
end
local byDungeon = {}
print(string.format("%-11s %-8s %5s %7s %6s %8s %6s %5s %5s %s", "race", "class", "level", "turnins", "filled", "groundXP", "zones", "inlog", "peak", "note"))
for _, race in ipairs(RACES) do
  if not only or only == race[1] then
    for _, class in ipairs(CLASSES) do
      if not onlyClass or onlyClass == class then
        local r = run(race, class)
        if r.none then
          print(string.format("%-11s %-8s no guide", race[1], class))
        else
          print(string.format("%-11s %-8s %5d %7d %6d %8d %6d %5d %5d %s", race[1], class, r.level, r.turnins, r.filled, r.ground,
            r.maps, r.left, r.peak, r.stuck and ("STUCK in " .. r.stuck) or (r.rounds >= 5000 and "ROUNDS" or "")))
          if verbose and not dungeons then for _, p in ipairs(r.parts) do print("  " .. p) end end
          if dungeons then
            for _, d in ipairs(r.runs) do
              local agg = byDungeon[d.key .. " " .. r.faction] or { n = 0, lo = 99, hi = 0, pickups = 0, chain = 0,
                inside = 0, turnins = 0, maps = 0, done = 0, rest = {}, never = 0 }
              byDungeon[d.key .. " " .. r.faction] = agg
              agg.n, agg.lo, agg.hi = agg.n + 1, math.min(agg.lo, d.level), math.max(agg.hi, d.level)
              agg.pickups, agg.chain, agg.inside = agg.pickups + d.pickups, agg.chain + d.chain, agg.inside + d.inside
              agg.turnins, agg.maps, agg.done = agg.turnins + d.turnins, agg.maps + d.nmaps, agg.done + d.done
              if not d.entered then agg.never = agg.never + 1 end
              for _, x in ipairs(d.rest) do agg.rest[x] = (agg.rest[x] or 0) + 1 end
              if verbose then
                print(string.format("  %s at %d (to %d): %d pickups, %d chain hand-ins, %d inside, %d hand-ins, %d maps, %d listed done%s",
                  d.key, d.level, d.endLevel, d.pickups, d.chain, d.inside, d.turnins, d.nmaps, d.done, d.open and " OPEN" or ""))
                for _, l in ipairs(d.log) do print(l) end
                if #d.rest > 0 then print("   left: " .. table.concat(d.rest, " ")) end
              end
            end
          end
        end
      end
    end
  end
end

if dungeons then
  print("")
  print(string.format("%-14s %5s %7s %7s %6s %6s %7s %5s %5s %5s  %s", "dungeon side", "chars", "levels", "pickups", "chain",
    "inside", "handins", "maps", "done", "noent", "left (quest:reason xchars)"))
  local keys = {}
  for k in pairs(byDungeon) do keys[#keys + 1] = k end
  table.sort(keys)
  local ran = {}
  for _, k in ipairs(keys) do
    local a = byDungeon[k]
    ran[k] = true
    local rest = {}
    for x, n in pairs(a.rest) do rest[#rest + 1] = x .. " x" .. n end
    table.sort(rest)
    print(string.format("%-14s %5d %3d-%-3d %7.1f %6.1f %6.1f %7.1f %5.1f %5.1f %5d  %s", k, a.n, a.lo, a.hi, a.pickups / a.n,
      a.chain / a.n, a.inside / a.n, a.turnins / a.n, a.maps / a.n, a.done / a.n, a.never, table.concat(rest, " ")))
  end
  for _, key in ipairs(db:dungeonKeys()) do
    local d = db:dungeon(key)
    for side, fid in pairs(FACTION_ID) do
      if d.live and not ns.Eligibility.otherFaction(d.faction, fid) and not ran[key .. " " .. side] then
        print(string.format("%-14s never run (levels %s-%s, %d quests listed)", key .. " " .. side, tostring(d.minLevel),
          tostring(d.maxLevel), #(d.quests or {})))
      end
    end
  end
end

io.stderr:write(string.format("HOPS route %d fill %d stop %d\n", HOPS.route, HOPS.fill, HOPS.stop))
