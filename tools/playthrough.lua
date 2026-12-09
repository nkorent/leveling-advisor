-- Playthrough simulator (1.8.0): one character follows the guide from level 1 to 60 on the shipped
-- data, zone plan after zone plan, and the run says how long it took and which way it went. Used
-- to compare races, classes and variations of the engine's rules on numbers. Run from the repo root:
--   luajit tools/playthrough.lua --race human --class WARRIOR
--   luajit tools/playthrough.lua --list                    the characters (race class), one per line
-- Options: --policy top|rate|rateN (which ranked zone the character goes on in, below);
-- --set K=V (Tuning K = V, dotted keys reach sub-tables; repeatable); --elite (group quests on);
-- --kill F (XP from kills per quest XP, default 1); --to N (stop at level N, default 60);
-- --plans N (at most N plans, default 900); --path (print the zones in order); --zones (the same as
-- map:level pairs, a path for --follow); --follow PATH (below); --quests (print the quests handed in).
--
-- The model. Each round the engine ranks the zones for the character as the addon does
-- (Engine.compute) and routes one (Engine.route); the character plays that plan to its end: a
-- pickup puts the quest in the log, an objective action finishes that objective, a turn-in pays
-- XP.estimate at the level reached by then. Time is the route evaluator's (tools/route-eval.lua:
-- the walk at 7 yd/s, 11.2 yd/s from level 40, the zone links' rides, 30 s per action), always
-- this tree's, also for an engine of another root (LA_ROOT=dir: dir/LevelingAdvisor).
--   * Kills: every quest XP point brings `kill` more from the mobs on the way (default 1: quests
--     are about half of a character's XP).
--   * No dungeons, and no group quests unless --elite.
--   * Nothing to do (no ranked zone has a step): the character grinds the level out on mobs of
--     their level (45 + 5 x level XP every 25 s) and the run counts it (grindHours).
--   * Policies. top: the first ranked zone with steps, as the guide goes on. rate: of the ranked
--     zones with steps, the one whose plan pays the most XP per second, the trip there counted.
--     explore: as top, but each round with probability --explore P (default 0.25) a later ranked
--     zone with steps is taken instead, drawn by --seed N: the path search's runs (the best of many
--     seeds is a path the greedy choice does not find).
-- No clock; the only randomness is explore's seeded generator: the same input gives the same run.
local RE = loadfile("tools/route-eval.lua")("--lib", os.getenv("LA_ROOT") ~= "" and os.getenv("LA_ROOT") or nil)
local ns = RE.ns

-- race -> faction, mask, where a new character stands (the first quest giver's place)
local RACES = {
  { "human", "Alliance", 1, { 1429, 48.2, 42.9 } },
  { "dwarf", "Alliance", 4, { 1426, 29.9, 71.2 } },
  { "nightelf", "Alliance", 8, { 1438, 58.7, 44.3 } },
  { "gnome", "Alliance", 64, { 1426, 29.9, 71.2 } },
  { "skyborne-a", "Alliance", 2 ^ 32, { 2521, 43.8, 24.1 } },
  { "orc", "Horde", 2, { 1411, 43.3, 68.5 } },
  { "undead", "Horde", 16, { 1420, 30.9, 66.1 } },
  { "tauren", "Horde", 32, { 1412, 44.9, 77.0 } },
  { "troll", "Horde", 128, { 1411, 43.3, 68.5 } },
  { "skyborne-h", "Horde", 2 ^ 33, { 2521, 43.8, 24.1 } },
}
local CLASSES = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128,
  WARLOCK = 256, DRUID = 1024 }
-- the Classic pairs; the Skyborne take every class of their faction (their pairs are not in the data)
local PAIRS = {
  human = "WARRIOR PALADIN ROGUE PRIEST MAGE WARLOCK", dwarf = "WARRIOR PALADIN HUNTER ROGUE PRIEST",
  nightelf = "WARRIOR HUNTER ROGUE PRIEST DRUID", gnome = "WARRIOR ROGUE MAGE WARLOCK",
  ["skyborne-a"] = "WARRIOR PALADIN HUNTER ROGUE PRIEST MAGE WARLOCK DRUID",
  orc = "WARRIOR HUNTER ROGUE SHAMAN WARLOCK", undead = "WARRIOR ROGUE PRIEST MAGE WARLOCK",
  tauren = "WARRIOR HUNTER SHAMAN DRUID", troll = "WARRIOR HUNTER ROGUE PRIEST SHAMAN MAGE",
  ["skyborne-h"] = "WARRIOR HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID",
}

local opt = { policy = "top", kill = 1, to = 60, plans = 900, set = {} }
do
  local i = 1
  while arg[i] do
    local a = arg[i]
    if a == "--list" then
      for _, r in ipairs(RACES) do
        for c in PAIRS[r[1]]:gmatch("%S+") do print(r[1] .. " " .. c) end
      end
      os.exit(0)
    elseif a == "--elite" then opt.elite = true
    elseif a == "--path" then opt.path = true
    elseif a == "--zones" then opt.zones = true
    elseif a == "--quests" then opt.quests = true
    elseif a == "--set" then i = i + 1; opt.set[#opt.set + 1] = arg[i]
    else
      local k = a:match("^%-%-(%a+)$")
      if not k or arg[i + 1] == nil then io.stderr:write("bad argument " .. a .. "\n"); os.exit(2) end
      i = i + 1
      opt[k] = tonumber(arg[i]) or arg[i]
    end
    i = i + 1
  end
end
for _, kv in ipairs(opt.set) do
  local k, v = kv:match("^([%w_.]+)=(.+)$")
  local t = ns.Tuning
  for part in k:gmatch("[^.]+%.") do t = t[part:sub(1, -2)] end
  t[k:match("[^.]+$")] = tonumber(v) or v
end

local race
for _, r in ipairs(RACES) do
  if r[1] == opt.race then race = r end
end
if not race or not CLASSES[opt.class or ""] then io.stderr:write("need --race and --class (see --list)\n"); os.exit(2) end

local db = ns.DB.new(RE.load(RE.ROOT, true).Data)
-- the clock: always this tree's evaluator and data, so an engine of another root (LA_ROOT: an older
-- commit, to compare) is timed by the same model
local CLOCK = loadfile("tools/route-eval.lua")("--lib")
local clockDB = CLOCK.ns.DB.new(CLOCK.load(CLOCK.ROOT, true).Data)
local function timed(st, steps, sp) return CLOCK.simulate(clockDB, st, steps, { speed = sp }) end
local need = RE.XP_TO_LEVEL
local state = { faction = race[2], raceMask = race[3], classFile = opt.class, classMask = CLASSES[opt.class],
  level = 1, xp = 0, mapID = race[4][1], x = race[4][2], y = race[4][3], completed = {}, log = {}, ignored = {},
  recordedXP = {}, settings = { elite = opt.elite or false, dungeons = false } }

local function zoneName(m) local z = db:zone(m); return z and z.name or tostring(m) end
local function speed() return state.level >= 40 and 11.2 or 7 end
local function gain(xp)
  state.xp = state.xp + xp
  while need[state.level] and state.xp >= need[state.level] do
    state.xp = state.xp - need[state.level]
    state.level = state.level + 1
  end
end

local seconds, grind, questXP, plans, errands, turnins = 0, 0, 0, 0, 0, 0
local path, handed, reached, zonesLine = {}, {}, {}, {}

local seed = tonumber(opt.seed) or 1
local function random() -- a linear congruential generator: [0, 1)
  seed = (seed * 1103515245 + 12345) % 2147483648
  return seed / 2147483648
end

-- --follow "map:level,map:level,...": a path to follow (a run's ZONES line: each zone visited and
-- the level reached there). Each round the character goes on in the first zone of the path whose
-- turn it is and that has steps now, among the next FOLLOW_AHEAD of them; with none, as the guide
-- goes on. The rule the addon's Leveling Guide would follow a shipped path by.
local FOLLOW_AHEAD = 6
local follow, followAt = nil, 1
if opt.follow then
  follow = {}
  for m, l in tostring(opt.follow):gmatch("(%d+):(%d+)") do follow[#follow + 1] = { tonumber(m), tonumber(l) } end
end

-- the plan to play: the zone and its steps, by the policy
local function choose(rec)
  if follow then
    -- by position (--by index, the default): the path's entries one after the other, one that has no
    -- step now passed over; by level (--by level): the first entry above the character's level
    local first = followAt
    if opt.by == "level" then
      first = #follow + 1
      for i, e in ipairs(follow) do
        if e[2] > state.level then first = i; break end
      end
    end
    local tried = {}
    for i = first, math.min(first + FOLLOW_AHEAD - 1, #follow) do
      local e = follow[i]
      if not tried[e[1]] then
        tried[e[1]] = true
        local steps = ns.Route.forZone(db, state, e[1], ns.Engine.candidates(db, state, rec), {})
        if steps and #steps > 0 then
          followAt = i + 1
          return { mapID = e[1], name = zoneName(e[1]) }, steps
        end
      end
    end
  end
  if opt.policy == "explore" then
    local found = {}
    for _, z in ipairs(rec.zones) do
      local steps = ns.Engine.route(db, state, z.mapID, rec)
      if steps and #steps > 0 then found[#found + 1] = { z, steps } end
    end
    local pick = found[1]
    if #found > 1 and random() < (tonumber(opt.explore) or 0.25) then pick = found[2 + math.floor(random() * (#found - 1))] end
    if pick then return pick[1], pick[2] end
    return nil
  end
  local best, bestSteps, bestRate
  for _, z in ipairs(rec.zones) do
    local steps = ns.Engine.route(db, state, z.mapID, rec)
    if steps and #steps > 0 then
      if opt.policy == "top" then return z, steps end
      local sim = timed(state, steps, speed())
      local rate = sim.xp / math.max(sim.seconds, 1)
      if bestRate == nil or rate > bestRate then best, bestSteps, bestRate = z, steps, rate end
    end
  end
  return best, bestSteps
end

while state.level < opt.to and plans < opt.plans do
  -- a fresh state table each round: the engine reuses its candidates for the same one
  local s = {}
  for k, v in pairs(state) do s[k] = v end
  state = s
  local rec = ns.Engine.compute(db, state)
  local zone, steps = choose(rec)
  if not zone then
    local left = need[state.level] - state.xp
    local t = left / (45 + 5 * state.level) * 25
    seconds, grind = seconds + t, grind + t
    gain(left)
    path[#path + 1] = string.format("(grind to %d)", state.level)
  else
    plans = plans + 1
    if zone.errand then errands = errands + 1 end
    seconds = seconds + timed(state, steps, speed()).seconds
    local got = 0
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        local id, kind, e = a[1], a[2], state.log[a[1]]
        if kind == "pickup" then
          state.log[id] = { complete = false, objectives = {} }
        elseif kind == "objective" and e then
          if a[3] then e.objectives[a[3]] = { finished = true } else e.plain = true end
        elseif kind == "turnin" then
          local q = db:quest(id)
          local xp = ns.XP.estimate(q, state.level, state.recordedXP) or 0
          got, questXP, turnins = got + xp, questXP + xp, turnins + 1
          gain(xp * (1 + opt.kill))
          state.completed[id], state.log[id] = true, nil
          if opt.quests then handed[#handed + 1] = string.format("%d\t%d\t%s\t%s", state.level, id, zoneName(step.mapID), q.name or "?") end
        end
      end
      state.mapID, state.x, state.y = step.mapID, step.x, step.y
    end
    -- a quest of the log is complete once each of its points is done (one without points: at once)
    for id, e in pairs(state.log) do
      local open = false
      for _, p in ipairs(db:quest(id).points or {}) do
        local i = type(p.objective) == "table" and p.objective.index or nil
        if not ((i and e.objectives[i] and e.objectives[i].finished) or (not i and e.plain)) then open = true end
      end
      if not open then e.complete = true end
    end
    path[#path + 1] = string.format("%s%s %d", zone.name, zone.errand and "*" or "", state.level)
    zonesLine[#zonesLine + 1] = zone.mapID .. ":" .. state.level
  end
  for l = 2, state.level do reached[l] = reached[l] or seconds / 3600 end
end

local carried, stuck = 0, 0
for _, e in pairs(state.log) do
  carried = carried + 1
  if e.complete then stuck = stuck + 1 end
end
local function h(l) return reached[l] and string.format("%.1f", reached[l]) or "-" end
print(string.format("RESULT\t%s\t%s\t%s\t%d\t%.1f\t%.1f\t%d\t%d\t%d\t%d\t%d\t%s\t%s\t%s\t%s\t%s", race[1], opt.class, opt.policy .. (opt.policy == "explore" and (":" .. tostring(opt.seed or 1)) or ""),
  state.level, seconds / 3600, grind / 3600, plans, errands, turnins, carried, stuck, h(10), h(20), h(30), h(40), h(50)))
if opt.path then print("PATH\t" .. table.concat(path, " > ")) end
if opt.zones then print("ZONES\t" .. table.concat(zonesLine, ",")) end
if opt.quests then for _, line in ipairs(handed) do print("QUEST\t" .. line) end end
