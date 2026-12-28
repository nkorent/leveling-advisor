local _, ns = ...

-- The optimised leveling guide (1.9.0, the owner 2026-12-11: a guide that "fakat tocno zna svaki
-- korak gdje ici, koji quest sve skupiti, kada predati, gdje ici u tranziciju za iducu zonu").
-- Pure Lua. With the setting "fixedGuide" on, the route is not ranked and optimized from the
-- character's state: it follows a fixed order of steps written for their race and class
-- (Data/Guides.lua: the order of Questfarer's guides, read as data by pipeline/guides.py).
--
--   * The chain: the main guides of the character's race, one after the other (each names its
--     `next`), with their class's quest guides put in where their level begins.
--   * The place in it is worked out from the character, never recorded step by step: a quest
--     completed or in the log is taken, a quest they cannot take (wrong class, a step skipped
--     before it, ignored, grey) is passed over. Only the part they are on is kept (state.guided.part),
--     so a guide read again goes on, not back; a character who turns it on at level 40 starts at
--     the part for level 40.
--   * A segment: the open steps from the first one on, while they stay on one map. Its map is the
--     zone the route goes on in (Engine.compute puts it first), and its steps are that zone's
--     route (Engine.route), in the guide's order, in Route.forZone's shape. The rides there, the
--     trainer stops and the way are the engine's own, as for the live guide.
--   * A stop (`special`): a flight master to learn ("f") or an inn to bind at ("h"), shown before
--     the route's step while it is the first thing open (UI/Guide.lua).
--   * A level the next steps need ("l"): the guide steps aside (`fill`, the owner 2026-12-11: "u
--     wow forever grinda nebi trebalo biti"). Until the level is reached the live recommendation
--     leads, with the other quests of the data (never the guide's own: their order is its
--     business); the stop itself ("Reach level N") shows only when that has nothing to do either.
--     Once the level is there, the other quests still carried are finished first, no new one
--     taken (`closing`): the log is not left to fill up with half-done quests.
local Guided = {}
ns.Guided = Guided

local EMPTY = {}
local RACE = { Human = 1, Orc = 2, Dwarf = 4, NightElf = 8, Scourge = 16, Tauren = 32, Gnome = 64, Troll = 128 }
local SKYBORNE = { Alliance = 2 ^ 32, Horde = 2 ^ 33 }
local KIND = { a = "pickup", c = "objective", t = "turnin" }
-- consecutive actions this near (yards, one map) are one step: one stop at a hub
local STEP_YD = 60
-- the segment read ahead: at most this many actions (a zone's part is 20 to 150 steps)
local MAX_ACTIONS = 120

local function raceIs(token, state)
  if token == "Skyborne" then
    return state.raceMask == SKYBORNE.Alliance or state.raceMask == SKYBORNE.Horde
  end
  return state.raceMask == RACE[token]
end

local function forRace(list, state)
  if type(list) ~= "table" or #list == 0 then return true end
  for _, token in ipairs(list) do
    if raceIs(token, state) then return true end
  end
  return false
end

local function split(text, sep)
  local out = {}
  for part in (text .. sep):gmatch("(.-)" .. sep) do out[#out + 1] = part end
  return out
end

local function set(text)
  if text == "" then return nil end
  local out = {}
  for _, v in ipairs(split(text, ",")) do out[v] = true end
  return out
end

-- A guide's steps, decoded once (kept on the guide: only the guides a character follows are).
-- Step: { kind, ids, x, y, mapID, classes, races, optional, elite, text, level, key }.
function Guided.steps(guide)
  if guide.decoded then return guide.decoded end
  local out = {}
  for i, line in ipairs(split(guide.steps or "", "\n")) do
    local f = split(line, "\t")
    local ids = {}
    for _, id in ipairs(split(f[2] or "", "+")) do ids[#ids + 1] = tonumber(id) end
    local kind = f[1]
    if kind and kind ~= "" then
      out[#out + 1] = {
        kind = kind, ids = ids, x = tonumber(f[3]), y = tonumber(f[4]),
        mapID = tonumber(f[5]) or guide.map, classes = set(f[6] or ""),
        races = (f[7] or "") ~= "" and split(f[7], ",") or nil,
        optional = (f[8] or ""):find("o", 1, true) ~= nil, elite = (f[8] or ""):find("e", 1, true) ~= nil,
        text = f[9], level = kind == "l" and ids[1] or nil, key = guide.name .. "#" .. i,
      }
    end
  end
  guide.decoded = out
  return out
end

local function guidesOf(db)
  local g = type(db) == "table" and type(db.data) == "table" and db.data.guides
  return type(g) == "table" and type(g.list) == "table" and g.list or nil
end

-- Whether the data has guides at all (the switch is shown only then).
function Guided.available(db)
  return guidesOf(db) ~= nil
end

-- The chain for a character: the main guides from their race's first on, the class guides put in
-- before the first main guide that begins at their level or later. Cached for the last character.
local chainKey, chainList
function Guided.chain(db, state)
  local list = guidesOf(db)
  if not (list and type(state) == "table") then return EMPTY end
  local key = tostring(state.faction) .. "|" .. tostring(state.raceMask) .. "|" .. tostring(state.classFile)
  if chainKey == key and chainList then return chainList end
  local byName, pointed, mains, sides = {}, {}, {}, {}
  for _, g in ipairs(list) do
    if g.faction == state.faction and forRace(g.races, state) then
      if g.side then
        if g.class and g.class == state.classFile then sides[#sides + 1] = g end
      else
        mains[#mains + 1] = g
        byName[g.name] = g
      end
    end
  end
  for _, g in ipairs(mains) do
    if g.next and byName[g.next] then pointed[g.next] = true end
  end
  -- the first guide: one nothing leads to, the lowest; with several, the one written for the
  -- fewest races (the race's own start before a shared one)
  local root
  for _, g in ipairs(mains) do
    if not pointed[g.name] then
      local n, rn = g.races and #g.races or 99, root and (root.races and #root.races or 99)
      if not root or g.lo < root.lo or (g.lo == root.lo and n < rn) then root = g end
    end
  end
  local chain, seen = {}, {}
  while root and not seen[root] do
    seen[root] = true
    chain[#chain + 1] = root
    root = root.next and byName[root.next] or nil
  end
  table.sort(sides, function(a, b)
    if a.lo ~= b.lo then return a.lo < b.lo end
    return a.name < b.name
  end)
  for _, side in ipairs(sides) do
    local at = #chain + 1
    for i, g in ipairs(chain) do
      if not g.side and g.lo >= side.lo then at = i; break end
    end
    table.insert(chain, at, side)
  end
  chainKey, chainList = key, chain
  return chain
end

-- Where a character who has no part yet begins: the first main guide that reaches their level,
-- and the class guides right before it.
local function startIndex(chain, level)
  local at = #chain
  for i, g in ipairs(chain) do
    if not g.side and g.hi >= level then at = i; break end
  end
  while at > 1 and chain[at - 1].side do at = at - 1 end
  return math.max(at, 1)
end

local function indexOfPart(chain, name)
  for i, g in ipairs(chain) do
    if g.name == name then return i end
  end
  return nil
end

-- A copy of `state` the scan plays ahead in: completed and the log grow as its steps are taken.
local function virtual(state)
  local v = {}
  for k, val in pairs(state) do v[k] = val end
  local real = type(state.completed) == "table" and state.completed or EMPTY
  v.completed = setmetatable({}, { __index = real })
  v.log = {}
  for id, e in pairs(type(state.log) == "table" and state.log or EMPTY) do v.log[id] = e end
  return v
end

local function stepFits(step, state, eliteOff)
  if step.classes and not step.classes[state.classFile] then return false end
  if step.races and not forRace(step.races, state) then return false end
  if eliteOff and step.elite then return false end
  return true
end

-- Every quest the chain names (kept on the chain).
local function chainQuests(chain)
  if chain.quests then return chain.quests end
  -- read from the packed lines, not through Guided.steps: decoding the whole chain would keep
  -- some 7000 step tables for a set of IDs
  local ids = {}
  for _, g in ipairs(chain) do
    for kind, list in (g.steps or ""):gmatch("(%a)\t([%d+]*)[^\n]*") do
      if KIND[kind] then
        for id in list:gmatch("%d+") do ids[tonumber(id)] = true end
      end
    end
  end
  chain.quests = ids
  return ids
end

-- Whether the prerequisites our data names for `q` and the character lacks are all quests the
-- chain never does. The guide's order was checked against the quest data it was written from, so
-- a prerequisite it leaves out is one the game does not ask for (a breadcrumb our data counts as
-- required); one it does name and the character skipped is a real gap.
local function guideVouches(q, v, chain)
  local ids, prereq = chainQuests(chain), type(q.prereq) == "table" and q.prereq or EMPTY
  for _, id in ipairs(prereq.all or EMPTY) do
    if not v.completed[id] and ids[id] then return false end
  end
  local any = prereq.any or EMPTY
  local met = #any == 0
  for _, id in ipairs(any) do
    if v.completed[id] then met = true end
  end
  if not met then
    for _, id in ipairs(any) do
      if ids[id] then return false end
    end
  end
  return true
end

-- The quests that are only handed in (Core/Adapter.lua's hand-ins, 1.8.3), as a set, once per db.
local handInsOf = setmetatable({}, { __mode = "k" })
local function handIns(db)
  local set = handInsOf[db]
  if not set then
    set = {}
    for _, id in ipairs(type(db.handIns) == "function" and db:handIns() or EMPTY) do set[id] = true end
    handInsOf[db] = set
  end
  return set
end

-- One step played in the virtual state `v` -> a list of open actions it adds, or "level", N when
-- an accept needs level N first. A quest the data does not know, or the character cannot take, is
-- passed over.
local function play(db, step, v, real, out, chain)
  local kind = KIND[step.kind]
  for _, id in ipairs(step.ids) do
    local inLog = v.log[id] ~= nil
    if v.completed[id] then
      -- done
    elseif step.kind == "a" and handIns(db)[id] then
      -- a quest that is only handed in is never picked up: its steps count once the character's
      -- state carries it (Adapter.addHandIns: they may take it and its item has a place, or they
      -- hold the item), the item first, then the hand-in
    elseif step.kind == "a" then
      if not inLog then
        local q = db:quest(id)
        local result, reason
        if type(q) == "table" then result, reason = ns.Eligibility.check(db, q, v) end
        -- "too-high": the guide takes a quest early and does it later, on purpose
        if result == "eligible" or result == "soon" or reason == "level" or reason == "too-high"
            or (reason == "prereq" and guideVouches(q, v, chain)) then
          local need = q.requiredLevel or 0
          if need > (real.level or 0) then return "level", need end
          v.log[id] = {}
          out[#out + 1] = { id, kind, nil, mapID = step.mapID, x = step.x, y = step.y }
        elseif reason == "prereq" and type(q) == "table" then
          -- the guide takes a quest at the NPC where the one before it is handed in a line
          -- later: it waits for that hand-in
          v.waiting = v.waiting or {}
          v.waiting[#v.waiting + 1] = { id = id, q = q, mapID = step.mapID, x = step.x, y = step.y }
        end
      end
    elseif inLog then
      if step.kind == "c" then
        local entry = real.log and real.log[id]
        if not (type(entry) == "table" and entry.complete) then
          out[#out + 1] = { id, kind, nil, mapID = step.mapID, x = step.x, y = step.y }
        end
      else
        v.log[id] = nil
        v.completed[id] = true
        out[#out + 1] = { id, kind, nil, mapID = step.mapID, x = step.x, y = step.y }
        -- the quests that waited for this hand-in at this map are taken now
        for i = #(v.waiting or EMPTY), 1, -1 do
          local w = v.waiting[i]
          if w.mapID == step.mapID and not v.log[w.id] and not v.completed[w.id]
              and ns.Eligibility.check(db, w.q, v) == "eligible" then
            table.remove(v.waiting, i)
            v.log[w.id] = {}
            out[#out + 1] = { w.id, "pickup", nil, mapID = w.mapID, x = w.x, y = w.y }
          end
        end
      end
    end
  end
  return nil
end

local function hasPoint(p)
  return type(p.mapID) == "number" and type(p.x) == "number" and type(p.y) == "number"
end

-- The open actions, in order, as route steps: consecutive actions near each other are one step.
local function toSteps(db, actions, state)
  local steps, cur = {}, nil
  for _, a in ipairs(actions) do
    local near = cur and cur.mapID == a.mapID
      and (ns.Geo.distance(db, { cur.mapID, cur.x, cur.y }, { a.mapID, a.x, a.y }) or math.huge) <= STEP_YD
    if not near then
      cur = { mapID = a.mapID, x = a.x, y = a.y, actions = {},
        counts = { pickup = 0, objective = 0, turnin = 0 }, xp = 0, guided = true }
      steps[#steps + 1] = cur
    end
    cur.actions[#cur.actions + 1] = { a[1], a[2], a[3] }
    cur.counts[a[2]] = cur.counts[a[2]] + 1
    if a[2] == "turnin" then
      local q = db:quest(a[1])
      if q then cur.xp = cur.xp + (ns.XP.estimate(q, state.level, state.recordedXP) or 0) end
    end
  end
  return steps
end

-- Whether the log holds a quest that is none of the chain's and that the live recommendation can
-- lead on with: finished with a place to hand it in, or with an objective that has a place. Not
-- an ignored one, a dungeon quest or a hand-in quest (Adapter.addHandIns).
-- The quests of the log that are none of the chain's and that can be led on with on `mapID`:
-- { id, kind, objective index, mapID, x, y } each, a finished one with its hand-in there, another
-- with each objective place there that is still open. Not an ignored one, a dungeon quest or a
-- hand-in quest (Adapter.addHandIns).
local function othersOn(db, state, chain, mapID)
  local own, out = chainQuests(chain), {}
  local ignored = type(state.ignored) == "table" and state.ignored or EMPTY
  for id, e in pairs(type(state.log) == "table" and state.log or EMPTY) do
    local q = not own[id] and not ignored[id] and type(e) == "table" and not e.handIn and db:quest(id)
    if type(q) == "table" and not q.dungeonQuest then
      if e.complete then
        local p = q.turnIn or q.giver
        if type(p) == "table" and hasPoint(p) and p.mapID == mapID then
          out[#out + 1] = { id, "turnin", nil, mapID = p.mapID, x = p.x, y = p.y }
        end
      else
        local seen = {}
        for _, p in ipairs(type(q.points) == "table" and q.points or EMPTY) do
          local i = type(p.objective) == "table" and p.objective.index or 0
          local prog = type(e.objectives) == "table" and e.objectives[i] or nil
          if not seen[i] and hasPoint(p) and p.mapID == mapID and not (type(prog) == "table" and prog.finished) then
            seen[i] = true
            out[#out + 1] = { id, "objective", i ~= 0 and i or nil, mapID = p.mapID, x = p.x, y = p.y }
          end
        end
      end
    end
  end
  table.sort(out, function(x, y)
    if x[1] ~= y[1] then return x[1] < y[1] end
    return (x[3] or 0) < (y[3] or 0)
  end)
  return out
end

-- The quests that are taken, done and handed in on one map, by that map, once per db: what a
-- zone has to offer besides the route's own quests.
local zoneQuestsOf = setmetatable({}, { __mode = "k" })
local function zoneQuests(db, mapID)
  local index = zoneQuestsOf[db]
  if not index then
    index = {}
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local g = type(q) == "table" and q.giver
      -- one the guide can lead through: nothing to do but talk, or a place for what there is to do
      local led = not (type(q) == "table" and type(q.objectives) == "table" and q.objectives[1])
        or (type(q.points) == "table" and q.points[1] ~= nil)
      if type(g) == "table" and g.kind ~= 3 and hasPoint(g) and led and not q.dungeonQuest
          and ns.Candidates.oneMap(q) and not ns.Candidates.skipped(db, q) then
        index[g.mapID] = index[g.mapID] or {}
        table.insert(index[g.mapID], id)
      end
    end
    zoneQuestsOf[db] = index
  end
  return index[mapID] or EMPTY
end

-- More of the zone (1.11.0): quests of the segment's zone that are none of the route's, to take
-- with its steps: taken, done and handed in in that zone, yellow or green for the character, and
-- only while the log has room (Tuning.ROUTE_MERGE_LOG_MAX). The route alone has too few quests
-- for the levels it asks for; taking the zone's others while there keeps the character at its
-- level without a trip elsewhere later. -> the pickup actions.
local function zoneExtras(db, state, chain, mapID, room)
  local out = {}
  if room <= 0 then return out end
  local own = chainQuests(chain)
  local ignored = type(state.ignored) == "table" and state.ignored or EMPTY
  local log = type(state.log) == "table" and state.log or EMPTY
  local done = type(state.completed) == "table" and state.completed or EMPTY
  local eliteOff = type(state.settings) == "table" and state.settings.elite == false
  for _, id in ipairs(zoneQuests(db, mapID)) do
    if not own[id] and not ignored[id] and log[id] == nil and not done[id] then
      local q = db:quest(id)
      if ns.Candidates.fits(ns.Candidates.fitOf(q, state)) and not (eliteOff and ns.Candidates.isGroupQuest(q))
          and ns.Eligibility.check(db, q, state) == "eligible" then
        local g = q.giver
        out[#out + 1] = { id, "pickup", nil, mapID = g.mapID, x = g.x, y = g.y }
        if #out >= room then break end
      end
    end
  end
  return out
end

-- `list` in nearest-first order from `from` ({ mapID, x, y }).
local function nearestFirst(db, list, from)
  local out = {}
  while #list > 0 do
    local best, bestD
    for i, a in ipairs(list) do
      local d = ns.Detours.walk(db, from, { a.mapID, a.x, a.y }) or math.huge
      if not bestD or d < bestD then best, bestD = i, d end
    end
    local a = table.remove(list, best)
    out[#out + 1] = a
    from = { a.mapID, a.x, a.y }
  end
  return out
end

-- Whether the log holds such a quest for the zone the character stands in (1.11.0: the quests
-- carried from a gap are finished where the character is; one whose place is elsewhere waits
-- until the route is in its zone, where it is handed in with the zone's own steps. Before, each
-- sent the character across the world for one hand-in).
local function carriesOthers(db, state, chain)
  return othersOn(db, state, chain, state.mapID)[1] ~= nil
end

local scans = setmetatable({}, { __mode = "k" })

local function blocked(step, held)
  for _, id in ipairs(step.ids) do
    if held[id] then return true end
  end
  return false
end

-- Whether an accept step from a part ahead is left for its own part: a quest of it is too far
-- above the character, or the log (the virtual one, without the hand-in entries) is full enough.
local function tooMuch(db, step, v, level)
  local T = ns.Tuning
  local n = 0
  for _, e in pairs(v.log) do
    if not (type(e) == "table" and e.handIn) then n = n + 1 end
  end
  if n >= T.ROUTE_MERGE_LOG_MAX then return true end
  for _, id in ipairs(step.ids) do
    local q = db:quest(id)
    if type(q) == "table" and (q.level or 0) > level + T.ROUTE_MERGE_QUEST_ABOVE then return true end
  end
  return false
end

local function scanOnce(db, state, chain, passed, exclude)
  local T = ns.Tuning
  local saved = state.guided
  local done = type(saved.done) == "table" and saved.done or EMPTY
  local at = saved.part and indexOfPart(chain, saved.part) or startIndex(chain, state.level or 1)
  local eliteOff = type(state.settings) == "table" and state.settings.elite == false
  local v = virtual(state)
  local res = { chain = chain, steps = EMPTY, actions = {} }
  local segMap, first, stopped, held
  local i = at
  while i <= #chain and not stopped do
    local guide = chain[i]
    -- Zone by zone (1.10.0, 1.11.0): the steps of one zone are done in one visit. A part the
    -- character has outgrown (`behind`), and a part that begins within Tuning.ROUTE_MERGE_AHEAD
    -- levels of the character (`ahead`), give their steps in the segment's zone to the segment;
    -- their steps elsewhere wait for the visit there. The written order sent a character to the
    -- same zone every level or two for a few quests each. From an `ahead` part a quest is taken
    -- only when it is at most ROUTE_MERGE_QUEST_ABOVE levels above the character and the log has
    -- room (ROUTE_MERGE_LOG_MAX).
    local level = state.level or 0
    local behind = not guide.side and (guide.hi or math.huge) <= level
    local ahead = not behind and not guide.side and (guide.lo or math.huge) <= level + T.ROUTE_MERGE_AHEAD
    -- past the parts within reach the zone's visit ends
    if first and guide ~= first and not behind and not ahead and not guide.side then break end
    for _, step in ipairs(Guided.steps(guide)) do
      -- a step on a map the data has no zone for (a continent map) leads nowhere
      if stepFits(step, state, eliteOff) and db:zone(step.mapID) then
        if KIND[step.kind] and exclude and step.mapID == exclude then
          -- the zone left for later (a lone hand-in, Guided.scan): its steps and their quests wait
          held = held or {}
          for _, id in ipairs(step.ids) do held[id] = true end
        elseif KIND[step.kind] and held and blocked(step, held) then
          -- a quest whose earlier step was left for another zone waits for that zone
        elseif KIND[step.kind] and segMap and (behind or ahead) and (step.mapID ~= segMap
            or (ahead and step.kind == "a" and guide ~= first and tooMuch(db, step, v, level))) then
          -- this step is another zone's, or one to leave for its own part: its quests wait
          held = held or {}
          for _, id in ipairs(step.ids) do held[id] = true end
        elseif KIND[step.kind] then
          local before = #res.actions
          local why, need = play(db, step, v, state, res.actions, chain)
          if why == "level" and first and guide ~= first and (behind or ahead) then
            -- a quest of a later part that asks for a level the character lacks waits for its part
            held = held or {}
            for _, id in ipairs(step.ids) do held[id] = true end
          elseif why == "level" and need > (guide.hi or math.huge) then
            -- a quest that asks for a level above its own part's top is left out, the part is
            -- not held up for it (1.15.0: a part for 50-52 takes a quest the data gives at 55)
            held = held or {}
            for _, id in ipairs(step.ids) do held[id] = true end
          elseif why == "level" then
            if not first then
              res.special = { kind = "l", level = need, mapID = step.mapID, x = step.x, y = step.y, key = step.key }
              first = guide
            end
            stopped = true
          elseif #res.actions > before then
            first = first or guide
            local a = res.actions[before + 1]
            segMap = segMap or a.mapID
            if a.mapID ~= segMap or #res.actions > MAX_ACTIONS then
              for j = #res.actions, before + 1, -1 do res.actions[j] = nil end
              stopped = true
            end
          end
        elseif step.kind == "l" and first and guide ~= first and ahead then
          -- a level asked for in a later part does not end the zone's visit: what is taken from
          -- that part is held to the character's level one quest at a time (tooMuch)
        elseif step.kind == "l" then
          if (state.level or 0) < (step.level or 0) then
            if not first then
              res.special = { kind = "l", level = step.level, mapID = step.mapID, x = step.x, y = step.y,
                key = step.key }
              first = guide
            end
            stopped = true
          end
        elseif not done[step.key] and not passed[step.key] and not first and hasPoint(step) then
          -- a flight master or an inn, the first thing open
          res.special = { kind = step.kind, text = step.text, mapID = step.mapID, x = step.x, y = step.y,
            key = step.key }
          first = guide
          segMap = step.mapID
        end
      end
      if stopped then break end
    end
    if not first then at = i + 1 end
    i = i + 1
  end
  res.index = math.min(at, #chain)
  res.part = first or chain[res.index]
  res.finished = first == nil
  return res, segMap
end

-- A dungeon run (the owner, 2026-12-11: the guide "te vodi i kroz sve dungeon questove (i one koje
-- moras rijesiti prije nego bi imao sve moguce questove za taj dungeon) i onda te vodi i u dungeon
-- i govori ti sto u dungeonu raditi"). Between two parts of the chain, once the character is at a
-- dungeon's best level and it has quests to do for them (Engine/Dungeons.lua's rank: its listed
-- quests and every step of the chains that lead to them), the guide turns to the dungeon:
--   * outside: each quest to do is picked up; a chain step is done and handed in (the next step
--     opens with the next result), nearest first;
--   * then the stop "d" at the entrance, with the dungeon quests of the log to do inside;
--   * after the run, the finished quests are handed in, and the chain goes on.
-- A chain step counts whatever it pays (grey too): it is done for the quest it opens. A quest
-- with no objective (a letter to carry, someone to talk to) is handed in straight away. A dungeon
-- quest handed in inside (no hand-in place in the data) is the run's own business.
-- -> actions (nearest first, all maps), inside (the dungeon quests of the log still to do), the
-- rank entry; nil when the dungeon no longer fits the character or has nothing left.
local function dungeonRun(db, state, key, rank)
  local entry
  for _, e in ipairs(rank) do
    if e.key == key then entry = e end
  end
  if not entry then
    -- the character outgrew the dungeon during the run: what the log still holds of it is finished
    local d = db:dungeon(key)
    if type(d) ~= "table" then return nil end
    entry = { key = key, d = d, open = {} }
    for _, id in ipairs(d.quests or EMPTY) do
      if type(state.log) == "table" and state.log[id] ~= nil then entry.open[#entry.open + 1] = id end
    end
  end
  local log = type(state.log) == "table" and state.log or EMPTY
  local todo, inside = {}, {}
  local function add(id, kind, p)
    if type(p) == "table" and hasPoint(p) then
      todo[#todo + 1] = { id, kind, nil, mapID = p.mapID, x = p.x, y = p.y }
    end
  end
  for _, id in ipairs(entry.open) do
    local q = db:quest(id)
    local e = log[id]
    if type(q) ~= "table" then
      -- not in the data: nothing to lead to
    elseif e == nil then
      add(id, "pickup", q.giver)
    elseif type(e) == "table" and e.complete then
      add(id, "turnin", q.turnIn or q.giver)
    elseif q.dungeonQuest then
      inside[#inside + 1] = id
    elseif type(q.objectives) ~= "table" or q.objectives[1] == nil then
      add(id, "turnin", q.turnIn or q.giver)
    else
      add(id, "objective", type(q.points) == "table" and q.points[1] or nil)
    end
  end
  if #todo == 0 and #inside == 0 then return nil end
  -- nearest first from where the character stands; a place with no distance (another continent) last
  local actions, from = {}, { state.mapID, state.x, state.y }
  while #todo > 0 do
    local best, bestD
    for i, a in ipairs(todo) do
      local d = ns.Detours.walk(db, from, { a.mapID, a.x, a.y }) or math.huge
      if not bestD or d < bestD then best, bestD = i, d end
    end
    local a = table.remove(todo, best)
    actions[#actions + 1] = a
    from = { a.mapID, a.x, a.y }
  end
  return actions, inside, entry
end

-- What a dungeon's listed quests are worth to the character, in levels: their XP at the dungeon's
-- best level over the XP that level takes; and the level from which every one of them can be
-- taken (its required level, and no more than Tuning.MAX_LEVELS_ABOVE above the character).
local function dungeonWorth(db, state, e)
  local best, xp, req, seen = e.bestLevel or 0, 0, 0, {}
  for _, id in ipairs(e.d.quests or EMPTY) do
    local q = not seen[id] and db:quest(id)
    seen[id] = true
    if q then
      local _, why = ns.Eligibility.check(db, q, state)
      if why ~= "faction" and why ~= "race" and why ~= "class" then
        xp = xp + (ns.XP.estimate(q, best, state.recordedXP) or 0)
        req = math.max(req, q.requiredLevel or 0, (q.level or 0) - ns.Tuning.MAX_LEVELS_ABOVE)
      end
    end
  end
  return xp / (ns.Tuning.XP_TO_LEVEL[best] or math.huge), req
end

-- Whether the route runs dungeon `e` for the character, and from which level every quest of it
-- can be taken. The character's own choice comes first (state.guided.pick[key], "/advisor dungeon
-- <key> on|off"); then every dungeon with quests when the setting routeAllDungeons is on; else
-- only one whose quests pay (Tuning.ROUTE_DUNGEON_MIN_WORTH of a level: a run for one or two
-- quests is not worth leaving the route for).
local function dungeonWanted(db, state, saved, e)
  local pick
  if type(saved.pick) == "table" then pick = saved.pick[e.key] end
  if pick == false then return false end
  local worth, req = dungeonWorth(db, state, e)
  local all = type(state.settings) == "table" and state.settings.routeAllDungeons == true
  return pick == true or all or worth >= ns.Tuning.ROUTE_DUNGEON_MIN_WORTH, req
end
Guided.dungeonWorth = dungeonWorth

-- Every live dungeon of the character's side, lowest first, for "/advisor dungeon":
-- { key, name, minLevel, maxLevel, on (the route runs it), pick (the character's own choice) }.
function Guided.dungeonList(db, state, pick)
  local out, factionID = {}, ns.Eligibility.FACTION_ID[state.faction]
  local saved = { pick = pick }
  for _, key in ipairs(db:dungeonKeys()) do
    local d = db:dungeon(key)
    if type(d) == "table" and d.live and d.minLevel and d.maxLevel and not ns.Eligibility.otherFaction(d.faction, factionID) then
      local e = { key = key, d = d, bestLevel = ns.Dungeons.bestLevel(d) }
      local choice
      if type(pick) == "table" then choice = pick[key] end
      out[#out + 1] = { key = key, name = d.name, minLevel = d.minLevel, maxLevel = d.maxLevel,
        on = dungeonWanted(db, state, saved, e) == true, pick = choice }
    end
  end
  table.sort(out, function(a, b)
    if a.minLevel ~= b.minLevel then return a.minLevel < b.minLevel end
    return a.key < b.key
  end)
  return out
end

-- The dungeon the guide turns to: the first of the rank with quests to do that the route runs
-- (dungeonWanted), unless it was run or skipped (`ended`: the ones that ended in this very scan).
-- At a boundary between two parts (`boundary`): a dungeon whose entrance is in the zone the
-- character stands in or the one the route goes on in (`nextMap`) as soon as every quest of it
-- can be taken (a level into its range), any other once the character has reached its best
-- level. In the middle of a part only a level after that, so that a dungeon whose levels fall
-- inside one long part is not missed.
local function dungeonDue(db, state, saved, rank, ended, boundary, nextMap)
  local was = type(saved.dungeons) == "table" and saved.dungeons or EMPTY
  local level = state.level or 0
  for _, e in ipairs(rank) do
    if #e.open > 0 and not was[e.key] and not ended[e.key] then
      local wanted, req = dungeonWanted(db, state, saved, e)
      if wanted then
        local m = ns.Geo.unpackPoint(e.d.entrance or EMPTY)
        local near = boundary and m ~= nil and (m == state.mapID or m == nextMap)
        local at = near and math.max((e.d.minLevel or 0) + 1, req) or ((e.bestLevel or math.huge) + (boundary and 0 or 1))
        if level >= at then return e.key end
      end
    end
  end
  return nil
end

-- On the way (1.10.0): while the route is in a zone, what a dungeon it will run asks for in that
-- very zone is done with the zone's own steps (its quests taken, its chain steps done and handed
-- in), so that the run itself starts with less of a tour. Only a dungeon the character is in the
-- level range of, and only once every quest of it can be taken.
local function onTheWay(db, state, saved, rank, res, segMap)
  local was = type(saved.dungeons) == "table" and saved.dungeons or EMPTY
  local have = {}
  for _, a in ipairs(res.actions) do have[a[1] .. a[2]] = true end
  for _, e in ipairs(rank) do
    if #e.open > 0 and not was[e.key] and #res.actions < MAX_ACTIONS then
      local wanted, req = dungeonWanted(db, state, saved, e)
      if wanted and (state.level or 0) >= req then
        for _, a in ipairs(dungeonRun(db, state, e.key, rank) or EMPTY) do
          if a.mapID == segMap and not have[a[1] .. a[2]] then
            have[a[1] .. a[2]] = true
            res.actions[#res.actions + 1] = a
          end
        end
      end
    end
  end
end

-- The guide's place for `state` (with state.guided, the character's saved table: part, done):
--   { part, index, chain, mapID, steps, actions, special, passed, finished, dungeon, dungeonsEnded }
-- mapID: the segment's map (the stop's when nothing else is open); steps: the segment as route
-- steps; special: the stop that comes first, { kind = "l"|"f"|"h", level, text, mapID, x, y, key };
-- passed: the keys of the stops passed over (a flight master or an inn on another map with
-- nothing to do there is not worth the trip), for the caller to keep in state.guided.done;
-- dungeon: the key of the dungeon run under way (the caller keeps it in state.guided.dungeon);
-- dungeonsEnded: the keys of the ones that just ended (kept in state.guided.dungeons);
-- fill: the level the guide waits for while the live recommendation leads (closing: the level is
-- there, the other quests carried are finished first; the caller keeps state.guided.filling
-- while either holds);
-- finished: the chain has nothing left. nil when the guide is off or the data has no guide for
-- the character. Worked out once per state.
function Guided.scan(db, state)
  if type(state) ~= "table" or not Guided.on(state) then return nil end
  if scans[state] ~= nil then return scans[state] or nil end
  local chain = Guided.chain(db, state)
  if #chain == 0 then
    scans[state] = false
    return nil
  end
  local passed, res, segMap = {}, nil, nil
  for _ = 1, 20 do
    res, segMap = scanOnce(db, state, chain, passed)
    local sp = res.special
    if not (sp and sp.kind ~= "l" and sp.mapID ~= state.mapID and #res.actions == 0) then break end
    passed[sp.key] = true
    res.special = nil
  end
  res.passed = passed
  -- A lone hand-in in another zone (1.11.0): not worth the trip on its own. The route goes on
  -- with what comes after it; the hand-in is made when the route is in that zone for more, or
  -- when nothing else is left. The part stays the hand-in's, so nothing of it is lost.
  if #res.actions == 1 and res.actions[1][2] == "turnin" and not res.special and segMap ~= state.mapID then
    local alt, altMap = scanOnce(db, state, chain, passed, segMap)
    if #alt.actions > 0 and not alt.special then
      alt.label, alt.part, alt.index, alt.passed = alt.part, res.part, res.index, passed
      res, segMap = alt, altMap
    end
  end
  -- a dungeon run: one under way (saved.dungeon), or one due between two parts; when one ends, the
  -- next one due follows at once
  local saved = state.guided
  local key = saved.dungeon
  local boundary = key ~= nil or (res.part ~= nil and res.part.name ~= saved.part)
  if ns.Dungeons then
    local rank, ended = ns.Dungeons.rank(db, state, true), {}
    key = key or dungeonDue(db, state, saved, rank, ended, boundary, segMap)
    while key do
      local actions, inside, entry = dungeonRun(db, state, key, rank)
      if actions then
        res.dungeon, res.finished, res.special, res.actions, segMap = key, false, nil, {}, nil
        for _, a in ipairs(actions) do
          segMap = segMap or a.mapID
          if a.mapID ~= segMap then break end
          res.actions[#res.actions + 1] = a
        end
        if #actions == 0 then
          local d = entry.d
          local m, x, y = ns.Geo.unpackPoint(d.entrance or EMPTY)
          res.special = { kind = "d", text = d.name, mapID = m, x = x, y = y, key = "dungeon:" .. key,
            quests = inside }
        end
        break
      end
      ended[key] = true
      res.dungeonsEnded = res.dungeonsEnded or {}
      res.dungeonsEnded[#res.dungeonsEnded + 1] = key
      key = dungeonDue(db, state, saved, rank, ended, true, segMap)
    end
  end
  if not res.dungeon then
    -- the zone is finished before it is left: the other quests carried that have something to do
    -- where the character stands come before a segment elsewhere
    local here = othersOn(db, state, chain, state.mapID)
    if here[1] and segMap ~= state.mapID then
      res.actions, res.special, res.finished, res.hold, segMap = {}, nil, false, true, state.mapID
    end
    if segMap and (#res.actions > 0 or res.hold) then
      local own = #res.actions
      local tail = segMap == state.mapID and here or othersOn(db, state, chain, segMap)
      -- a finished quest of the route that is handed in in this zone and is not among the
      -- segment's steps (one left for later, above) goes with it
      local have, ids = {}, chainQuests(chain)
      for _, a in ipairs(res.actions) do have[a[1]] = true end
      for id, e in pairs(type(state.log) == "table" and state.log or EMPTY) do
        local q = ids[id] and not have[id] and type(e) == "table" and e.complete and not e.handIn and db:quest(id)
        local p = type(q) == "table" and (q.turnIn or q.giver)
        if type(p) == "table" and hasPoint(p) and p.mapID == segMap and own > 0 then
          tail[#tail + 1] = { id, "turnin", nil, mapID = p.mapID, x = p.x, y = p.y }
        end
      end
      -- more of the zone, while the character is not ahead of the route's part
      local n = 0
      for _, e in pairs(type(state.log) == "table" and state.log or EMPTY) do
        if not (type(e) == "table" and e.handIn) then n = n + 1 end
      end
      for _, a in ipairs(res.actions) do
        if a[2] == "pickup" then n = n + 1 end
      end
      if not res.hold and res.part and (state.level or 0) <= (res.part.hi or 0) then
        for _, a in ipairs(zoneExtras(db, state, chain, segMap, ns.Tuning.ROUTE_MERGE_LOG_MAX - n)) do
          tail[#tail + 1] = a
        end
      end
      local last = res.actions[own]
      local from = last and { last.mapID, last.x, last.y } or { state.mapID, state.x, state.y }
      for _, a in ipairs(nearestFirst(db, tail, from)) do
        if #res.actions < MAX_ACTIONS then res.actions[#res.actions + 1] = a end
      end
      if ns.Dungeons and own > 0 then
        onTheWay(db, state, saved, ns.Dungeons.rank(db, state, true), res, segMap)
      end
    end
  end
  res.steps = toSteps(db, res.actions, state)
  -- a level to reach first: the live recommendation fills the gap (no zone pinned, no route);
  -- then what it left in the log is finished before the guide goes on
  if not res.dungeon and not res.finished then
    if res.special and res.special.kind == "l" then
      res.fill, res.fillNext = res.special.level, res.special.mapID
    elseif saved.filling and carriesOthers(db, state, chain) then
      res.fill, res.closing, res.special = state.level or 0, true, nil
    end
  end
  res.mapID = not res.fill and (segMap or (res.special and res.special.mapID)) or nil
  scans[state] = res
  return res
end

-- Whether the fixed guide names the zone and the route for `state` now: it is on, has a place,
-- and is not waiting for a level (`fill`).
function Guided.leads(db, state)
  local res = db and Guided.scan(db, state)
  return res ~= nil and not res.fill
end

-- While the live recommendation fills a gap: what it may not take, { skip = the guide's own
-- quests (a set), closed = true when no new quest is taken at all, wide = true once the quests of
-- one zone ran out and those that lead elsewhere count too (the caller's state.guided.fillWide),
-- here = the character's zone, next = the zone the route goes on in }. nil while the guide leads
-- or is off.
function Guided.filling(db, state)
  if not Guided.on(state) then return nil end
  local res = db and Guided.scan(db, state)
  if not (res and res.fill) then return nil end
  return { skip = chainQuests(res.chain), closed = res.closing == true,
    wide = type(state.guided) == "table" and state.guided.fillWide == true,
    here = state.mapID, next = res.fillNext }
end

-- The place worked out for `state` is dropped (its saved table changed under it).
function Guided.forget(state)
  scans[state] = nil
end

-- Whether the fixed guide leads for `state`: the setting is on and the character's table is there.
function Guided.on(state)
  return type(state) == "table" and type(state.guided) == "table"
    and type(state.settings) == "table" and state.settings.fixedGuide == true
end

-- The zone the guide goes on in, for the ranked `zones` (Engine.compute): its entry moved first,
-- made when the ranking has none.
function Guided.pin(db, state, zones)
  local res = Guided.scan(db, state)
  local mapID = res and res.mapID
  if not mapID then return zones end
  local entry
  for i, z in ipairs(zones) do
    if z.mapID == mapID then entry = table.remove(zones, i); break end
  end
  if not entry then
    local z = db:zone(mapID)
    if not z then return zones end
    local quests = {}
    for _, a in ipairs(res.actions) do quests[a[1]] = true end
    local n = 0
    for _ in pairs(quests) do n = n + 1 end
    local xp = 0
    for _, s in ipairs(res.steps) do xp = xp + s.xp end
    entry = { mapID = mapID, name = z.name, minLevel = z.minLevel, maxLevel = z.maxLevel, questCount = n,
      xp = xp, chains = 0, isHere = mapID == state.mapID, score = 0, expiring = 0 }
  end
  entry.guided, entry.reason, entry.reasonVia = true, ns.L["Next on your optimised route"], nil
  table.insert(zones, 1, entry)
  return zones
end

-- The zone's route while the guide leads: the segment's steps for its map, nothing for another.
function Guided.route(db, state, mapID)
  local res = Guided.scan(db, state)
  if not res or res.mapID ~= mapID then return {} end
  return res.steps
end

-- The parts that follow the one the character is on, for the "Ahead" list:
-- { { mapID, level, name }, ... }, at most `n`. A dungeon the route will run (dungeonWanted) stands
-- where it is expected (1.11.0): after the first part in the zone of its entrance that reaches the
-- level its quests can be taken at, else before the first part that reaches its best level:
-- { mapID (the entrance's), level, name, dungeon = key }.
function Guided.ahead(db, state, n)
  local res = Guided.scan(db, state)
  if not res then return nil end
  local saved = type(state.guided) == "table" and state.guided or EMPTY
  local was = type(saved.dungeons) == "table" and saved.dungeons or EMPTY
  local after, before = {}, {}
  if ns.Dungeons and not (type(state.settings) == "table" and state.settings.dungeons == false) then
    local factionID = ns.Eligibility.FACTION_ID[state.faction]
    for _, key in ipairs(db:dungeonKeys()) do
      local d = db:dungeon(key)
      if type(d) == "table" and d.live and d.minLevel and d.maxLevel and not was[key] and key ~= res.dungeon
          and (state.level or 0) <= d.maxLevel and not ns.Eligibility.otherFaction(d.faction, factionID) then
        local e = { key = key, d = d, bestLevel = ns.Dungeons.bestLevel(d) }
        local wanted, req = dungeonWanted(db, state, saved, e)
        if wanted then
          local m = ns.Geo.unpackPoint(d.entrance or EMPTY)
          local early, placed = math.max(d.minLevel + 1, req), false
          local entry = { mapID = m, level = e.bestLevel, name = d.name, dungeon = key }
          for i = res.index, #res.chain do
            local g = res.chain[i]
            if not g.side and g.map == m and (g.hi or 0) >= early and (g.lo or 0) <= e.bestLevel then
              after[i] = after[i] or {}
              table.insert(after[i], entry)
              placed = true
              break
            end
          end
          for i = res.index, #res.chain do
            local g = res.chain[i]
            if not placed and not g.side and (g.hi or 0) >= e.bestLevel and i > res.index then
              before[i] = before[i] or {}
              table.insert(before[i], entry)
              placed = true
            end
          end
        end
      end
    end
  end
  local out = {}
  local function add(x)
    if #out < n then out[#out + 1] = x end
  end
  for i = res.index, #res.chain do
    local g = res.chain[i]
    for _, d in ipairs(before[i] or EMPTY) do add(d) end
    if not g.side then add({ mapID = g.map, level = g.hi, name = g.name }) end
    for _, d in ipairs(after[i] or EMPTY) do add(d) end
    if #out >= n then break end
  end
  return out
end

-- What tells one segment from another, for the plan's key (Core/PlanRules.lua): the part, the
-- first open action and how many follow. "" while the guide does not lead.
function Guided.key(db, state)
  local res = db and Guided.scan(db, state)
  if not res then return "" end
  if res.fill then return "g:fill:" .. tostring(res.fill) end
  local a = res.actions[1]
  return table.concat({ "g", tostring(res.dungeon or (res.part and res.part.name)), tostring(res.mapID),
    a and (a[1] .. a[2]) or "", #res.actions }, ":")
end
