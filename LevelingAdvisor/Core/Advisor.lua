local _, ns = ...

-- Glue between the adapter, the scheduler and the pure engine.
local Advisor = {}
ns.Advisor = Advisor

local listeners = {}
local windowShown = false
local mapShown = false
local inited = false

local inCombat = ns.Util.inCombat
local L, Locale = ns.L, ns.Locale

local function now()
  if type(debugprofilestop) == "function" then return debugprofilestop() end
  return nil
end

function Advisor.onUpdate(fn)
  listeners[#listeners + 1] = fn
end

function Advisor.isShown() return windowShown end

-- UI/Window.lua calls this when the book opens or closes.
function Advisor.setWindowShown(shown)
  windowShown = shown and true or false
  if windowShown and ns.Plan then ns.Util.safe(ns.Plan.follow) end -- the book shows the route
  if windowShown and Advisor.scheduler then Advisor.scheduler:onShow() end
end

-- The world map counts like the window: computes are allowed while it is open
-- (UI/MapPins.lua calls this from the map's OnShow / OnHide).
function Advisor.setMapShown(shown)
  mapShown = shown and true or false
  if mapShown and Advisor.scheduler then Advisor.scheduler:onShow() end
end

local function computeAllowed() return windowShown or mapShown end

local progressPending = false -- the next result has seen the progress asked (Advisor.progressed)

-- The guide saw progress (UI/Guide.lua, at most once per Guide.PROGRESS_ASK_S, while the guide
-- runs or the book is open: the book's "Your route" reads the same plan), or was resumed: the
-- next result is marked as having seen it (last.progressed, the guide's baseline of the log).
-- Progress re-plans nothing by itself (0.9.0 Task 2c): the plan marks its actions done in place,
-- and Advisor.plan makes it again only on its own triggers.
function Advisor.progressed()
  progressPending = true
end

local guidedTable -- defined below
local LOST_ASKS, LOST_ASK_S = 10, 3 -- a lost character's place is asked for again: times, seconds apart
local lostAsks = 0

-- The optimised leveling guide's saved table for the character (1.9.0, LevelingAdvisorCharDB.guided:
-- part, the guide they are on; done, the stops visited; at, the stop they stand at), set on the
-- state while the setting is on (Engine/Guided.lua reads state.guided); nil while it is off. A stop
-- they stood at (Advisor.guidedArrived) and walked away from is visited.
local STOP_LEFT_YD = 40
guidedTable = function(state)
  local chardb = ns.chardb
  if not (ns.Guided and type(state) == "table" and type(chardb) == "table"
      and type(state.settings) == "table" and state.settings.fixedGuide == true) then return nil end
  -- the character's own zone (Advisor.chooseZone) leads meanwhile: the optimised route waits
  if chardb.ownZone ~= nil then return nil end
  local saved = chardb.guided
  if type(saved) ~= "table" then
    saved = {}
    chardb.guided = saved
  end
  if type(saved.done) ~= "table" then saved.done = {} end
  -- the character's own choice of dungeons (Advisor.guidedPick) outlives "Start over"
  saved.pick = type(chardb.routeDungeons) == "table" and chardb.routeDungeons or nil
  local at = saved.at
  if type(at) == "table" then
    local yards = ns.Geo.distance(Advisor.db, { state.mapID, state.x, state.y }, { at[2], at[3], at[4] })
    if state.mapID ~= at[2] or (yards or 0) > STOP_LEFT_YD then
      saved.done[at[1]], saved.at = true, nil
    end
  end
  state.guided = saved
  return saved
end

-- Whether the live recommendation `rec` has a step to lead to in one of its first two zones.
local function liveStep(rec, state)
  local zones = type(rec) == "table" and type(rec.zones) == "table" and rec.zones or {}
  for i = 1, math.min(2, #zones) do
    local steps = ns.Engine.route(Advisor.db, state, zones[i].mapID, rec)
    if type(steps) == "table" and steps[1] ~= nil then return true end
  end
  return false
end

-- The stop the guide shows now (Guided.scan's special on the last result), or nil.
function Advisor.guidedStop()
  local last = Advisor.last
  local res = last and Advisor.db and ns.Guided and ns.Guided.scan(Advisor.db, last.state)
  return res and res.special or nil, res
end

-- The character reached the stop the guide led to (UI/Guide.lua: its waypoint was cleared there).
function Advisor.guidedArrived(key)
  local stop = Advisor.guidedStop()
  local saved = type(ns.chardb) == "table" and ns.chardb.guided
  if not (stop and stop.key == key and (stop.kind == "f" or stop.kind == "h") and type(saved) == "table") then
    return
  end
  saved.at = { key, stop.mapID, stop.x, stop.y }
end

-- The flight map opened ("f") or the Hearthstone was bound ("h") at the stop the guide shows:
-- it is visited, and a fresh result moves the guide on.
local STOP_NEAR_YD = 100
function Advisor.guidedVisited(kind)
  local stop = Advisor.guidedStop()
  local saved = type(ns.chardb) == "table" and ns.chardb.guided
  local last = Advisor.last
  if not (stop and stop.kind == kind and type(saved) == "table" and type(saved.done) == "table") then return false end
  local state = last.state
  local yards = ns.Geo.distance(Advisor.db, { state.mapID, state.x, state.y }, { stop.mapID, stop.x, stop.y })
  local api = Advisor.api or ns.Adapter.realApi()
  local mapID, x, y = ns.Adapter.spot(api, Advisor.db)
  if mapID ~= nil then yards = ns.Geo.distance(Advisor.db, { mapID, x, y }, { stop.mapID, stop.x, stop.y }) end
  if not yards or yards > STOP_NEAR_YD then return false end
  saved.done[stop.key], saved.at = true, nil
  if Advisor.scheduler then Advisor.scheduler:request("open") end
  return true
end

-- The dungeon run under way is left out (the guide page's "Skip this dungeon"): the route goes on
-- with the next zone, and that dungeon is not turned to again.
function Advisor.guidedSkipDungeon()
  local saved = type(ns.chardb) == "table" and ns.chardb.guided
  if not (type(saved) == "table" and saved.dungeon) then return end
  if type(saved.dungeons) ~= "table" then saved.dungeons = {} end
  saved.dungeons[saved.dungeon], saved.dungeon = true, nil
  if Advisor.scheduler then Advisor.scheduler:request("open") end
end

-- The character's own choice for one dungeon of the optimised route ("/advisor dungeon <key>
-- on|off|auto"): true, the route runs it; false, it never does; nil, the route decides. A run that
-- was skipped or done counts again when it is switched on.
function Advisor.guidedPick(key, value)
  local c = ns.chardb
  if type(c) ~= "table" then return end
  if type(c.routeDungeons) ~= "table" then c.routeDungeons = {} end
  c.routeDungeons[key] = value
  local saved = c.guided
  if type(saved) == "table" then
    if value == true and type(saved.dungeons) == "table" then saved.dungeons[key] = nil end
    if value == false and saved.dungeon == key then saved.dungeon = nil end
  end
  if Advisor.scheduler then Advisor.scheduler:request("open") end
end

-- The optimised guide finds the character's place again (the guide page's "Find my place on the
-- route"; 1.12.0, the owner 2026-12-13: from the character's progress, not from scratch): the kept
-- part, the dungeon under way and the widened fill are forgotten, so the place is worked out again
-- from the level, the quests done and the log. The stops visited (flight paths, inns) and the
-- dungeons done or skipped stay.
function Advisor.guidedRestart()
  local saved = type(ns.chardb) == "table" and ns.chardb.guided
  if type(saved) == "table" then
    saved.part, saved.at, saved.dungeon, saved.fillWide, saved.filling = nil, nil, nil, nil, nil
  end
  if Advisor.scheduler then Advisor.scheduler:request("open") end
end

---------------------------------------------------------------------------
-- The character's own way (1.14.0; the owner, 2026-12-13: "bas ne zelim lvlati u tanarisu ...
-- zelim bas ici sad questati u silithus recimo ili winterspring. kako pokrenem guide za
-- winterspring onda"): a zone the player chose to quest in, and dungeons whose quests they chose
-- to pick up.
--   * The zone (LevelingAdvisorCharDB.ownZone): the route is committed to it (Plan.commit), so
--     the guide leads there and through its quests; the optimised route waits meanwhile
--     (guidedTable). It ends when the player says so (Advisor.chooseZone(nil): "Recommended
--     guide") or by itself once the route goes on to another zone (the zone's quests ran out:
--     Core/PlanRoute.lua's own rule), said once in chat.
--   * The dungeons (LevelingAdvisorCharDB.routeDungeons[key] = true, the table "/advisor dungeon"
--     writes): the recommendation prefers a picked dungeon with quests to do (Engine/Dungeons.lua,
--     state.dungeonPicks), so its pickups join the zone routes; the optimised route runs it.
---------------------------------------------------------------------------
local choiceListeners = {}
local ownFresh = false -- chosen since the last result the route went on with

-- fn(): the chosen zone or a dungeon pick changed.
function Advisor.onChoice(fn)
  if type(fn) == "function" then choiceListeners[#choiceListeners + 1] = fn end
end

local function toldChoice()
  for i = 1, #choiceListeners do ns.Util.safe(choiceListeners[i]) end
end

-- The zone the character chose to quest in, or nil (the guide chooses).
function Advisor.ownZone()
  local c = ns.chardb
  return type(c) == "table" and tonumber(c.ownZone) or nil
end

-- The guide leads to zone mapID and through its quests; nil: it chooses the zones itself again.
-- The route is planned at once (Advisor.planFromHere), after the fight when in combat.
function Advisor.chooseZone(mapID)
  local c = ns.chardb
  if type(c) ~= "table" or c.ownZone == mapID then return end
  c.ownZone, ownFresh = mapID, mapID ~= nil
  if inCombat() or not ns.Util.safe(Advisor.planFromHere, mapID) then
    ns.Util.safe(ns.Plan and ns.Plan.commit, mapID)
    if Advisor.scheduler then Advisor.scheduler:request("open") end
  end
  toldChoice()
end

-- The route went on with a result: a chosen zone it left behind is over.
local function ownZoneOver()
  local own, Plan = Advisor.ownZone(), ns.Plan
  local last = Advisor.last
  if not (own and Plan and last and Plan.route.at == last) then return end
  local fresh = ownFresh
  ownFresh = false
  if Plan.route.zone == own or Plan.route.zone == nil then return end
  ns.chardb.ownZone = nil
  local name = ns.Util.mapName(Advisor.db, own, L["Zone"])
  ns.Util.say(fresh and Locale.format("%s has nothing for you to do right now. The guide chooses your zone.", name)
    or Locale.format("%s is done. The guide chooses your zones again.", name))
  if Advisor.scheduler then Advisor.scheduler:request("open") end
  toldChoice()
end

-- Whether the character chose to pick up dungeon `key`'s quests.
function Advisor.dungeonPicked(key)
  local c = ns.chardb
  return type(c) == "table" and type(c.routeDungeons) == "table" and c.routeDungeons[key] == true
end

-- The choice for dungeon `key`: on (true) or back to the guide's own (false).
function Advisor.pickDungeon(key, on)
  Advisor.guidedPick(key, on and true or nil)
  toldChoice()
end

-- What a result costs (1.12.0, the owner 2026-12-13: "addon je poceo zderati previse resursa. igra
-- flickera"). The engine reads every quest of the data for one recommendation (measured on the
-- shipped data: 85 % of a result's time and 1.6 MB of garbage), and a result was made for every
-- objective count that moved: every kill of a kill quest. So a result asked by the scheduler
-- (`light`: an event, the guide's progress ask) is made from what changed:
--   * engineKey(state): everything the recommendation is decided from but the place within the
--     zone and the objectives' counts. The same key within Tuning.RESULT_REUSE_YD of where the
--     recommendation was made: the last recommendation stands, with the new state (the views
--     read the counts and the place from it);
--   * with the counts, the bags' hand-in items, the XP and the place to RESULT_STILL of a map
--     unit the same too: nothing changed, no result (QUEST_LOG_UPDATE comes for much that is
--     none of the advisor's), unless the guide waits for one (Advisor.progressed).
-- A result asked for directly (Advisor.compute(): "Recalculate route", /advisor) is always whole.
local function plain(v, depth, out)
  if type(v) ~= "table" then
    out[#out + 1] = tostring(v)
    return
  end
  if depth <= 0 then
    out[#out + 1] = "{}"
    return
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
  out[#out + 1] = "{"
  for i = 1, #keys do
    out[#out + 1] = tostring(keys[i])
    plain(v[keys[i]], depth - 1, out)
  end
  out[#out + 1] = "}"
end

-- -> the engine's key, the key of everything else a view shows
local function stateKeys(state)
  local out, rest = {}, {}
  local n = 0
  for _ in pairs(type(state.completed) == "table" and state.completed or {}) do n = n + 1 end
  local due = ns.Vendoring and ns.Vendoring.due(state)
  plain({ state.faction, state.raceMask, state.classMask, state.level, state.trained, state.mapID,
    state.greyAtOrBelow, n, state.vendorSeen, due and due.sell, due and due.repair, due and due.urgent,
    state.travelTo, state.travel and state.travel.speed }, 1, out)
  plain(state.ignored, 1, out)
  plain(state.settings, 2, out)
  plain(state.guided, 3, out)
  plain(state.dungeonPicks, 1, out)
  n = 0
  for _ in pairs(type(state.travel) == "table" and type(state.travel.flights) == "table" and state.travel.flights or {}) do
    n = n + 1
  end
  out[#out + 1] = tostring(n)
  local ids = {}
  for id in pairs(type(state.log) == "table" and state.log or {}) do ids[#ids + 1] = id end
  table.sort(ids, function(x, y) return tostring(x) < tostring(y) end)
  for i = 1, #ids do
    local e = state.log[ids[i]]
    out[#out + 1] = tostring(ids[i])
    if type(e) == "table" then
      out[#out + 1] = (e.complete and "c" or "") .. (e.handIn and "h" or "")
      for index, o in pairs(type(e.objectives) == "table" and e.objectives or {}) do
        if type(o) == "table" then
          if o.finished then out[#out + 1] = "f" .. tostring(index) end
          rest[#rest + 1] = tostring(ids[i]) .. ":" .. tostring(index) .. "=" .. tostring(o.have) .. "/" .. tostring(o.need)
        end
      end
    end
  end
  table.sort(rest)
  plain(state.handInItems, 1, rest)
  local still = ns.Tuning.RESULT_STILL
  rest[#rest + 1] = string.format("%s|%s|%s|%s", tostring(state.xp), tostring(state.xpMax),
    tostring(type(state.x) == "number" and math.floor(state.x / still)),
    tostring(type(state.y) == "number" and math.floor(state.y / still)))
  return table.concat(out, ","), table.concat(rest, ",")
end

-- light (the scheduler's): reuse what stands, as above
function Advisor.compute(route, light)
  if not Advisor.db then return nil, "no-data" end
  Advisor.computes = (Advisor.computes or 0) + 1
  local api = Advisor.api or ns.Adapter.realApi()
  local t0 = now()
  local state = ns.Adapter.snapshot(api, ns.db, ns.chardb, Advisor.db)
  -- a character whose place is not known yet (Adapter.snapshot's `lost`): no recommendation is
  -- made from nowhere; the last result stands and the place is asked for again shortly, a few
  -- times (after that the next quest or zone event asks)
  if type(state) == "table" and state.lost then
    lostAsks = lostAsks + 1
    if lostAsks <= LOST_ASKS and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
      C_Timer.After(LOST_ASK_S, function()
        if Advisor.scheduler then Advisor.scheduler:request("zone") end
      end)
    end
    return nil, "lost"
  end
  lostAsks = 0
  local Plan = ns.Plan
  if type(state) == "table" and Plan then state.travelTo = Plan.travelTo(state) end
  -- what the zone routes time their legs with (Route.legs, 1.7.0): the player's speed, mounted,
  -- and the known flight points
  local TM = ns.TravelMemory
  if type(state) == "table" and TM then
    state.travel = { speed = ns.Util.call(TM.speed), flights = ns.Util.call(TM.flights, Advisor.db) }
  end
  local saved = guidedTable(state)
  -- the dungeons the character chose (Engine/Dungeons.lua prefers them)
  local chardb = ns.chardb
  state.dungeonPicks = type(chardb) == "table" and type(chardb.routeDungeons) == "table" and chardb.routeDungeons or nil
  local key, rest = stateKeys(state)
  local prev = Advisor.last
  local rec
  if light and prev and prev.key == key and prev.rec then
    if prev.rest == rest and not progressPending then
      Advisor.skipped = (Advisor.skipped or 0) + 1
      return prev.rec
    end
    local at = prev.madeAt
    local yards = at and ns.Geo.distance(Advisor.db, { state.mapID, state.x, state.y }, at)
    if yards and yards <= ns.Tuning.RESULT_REUSE_YD then
      rec = prev.rec
      Advisor.reused = (Advisor.reused or 0) + 1
    end
  end
  local reused = rec ~= nil
  rec = rec or ns.Engine.compute(Advisor.db, state)
  if saved and not reused then
    -- the optimised guide's place is kept: the part the character is on, the stops passed over
    local res = ns.Guided.scan(Advisor.db, state)
    if res then
      if res.part then saved.part = res.part.name end
      for key in pairs(res.passed) do saved.done[key] = true end
      -- a dungeon run begun or ended (Guided's dungeonRun)
      for _, key in ipairs(res.dungeonsEnded or {}) do
        if type(saved.dungeons) ~= "table" then saved.dungeons = {} end
        saved.dungeons[key] = true
      end
      saved.dungeon = res.dungeon
      -- the live recommendation fills a level gap (Guided's fill): kept so that what it left in
      -- the log is finished before the guide goes on
      saved.filling = res.fill ~= nil or nil
      -- closing (the other quests carried are finished first) with no step the live
      -- recommendation can lead to: the guide goes on at once
      if res.closing and not liveStep(rec, state) then
        saved.filling = nil
        ns.Guided.forget(state)
        rec = ns.Engine.compute(Advisor.db, state)
      elseif not res.fill then
        saved.fillWide = nil
      elseif not res.closing and not saved.fillWide and not liveStep(rec, state) then
        -- no quest of one zone is left to fill the gap with: the ones that lead elsewhere count too
        saved.fillWide = true
        ns.Guided.forget(state)
        rec = ns.Engine.compute(Advisor.db, state)
      end
    end
  end
  local t1 = now()
  Advisor.last = { state = state, rec = rec, ms = (t0 and t1) and (t1 - t0) or nil, key = key, rest = rest,
    madeAt = reused and prev.madeAt or { state.mapID, state.x, state.y } }
  -- the guide's place moved in this result (its stops, its part): the key of the state as it is now
  if saved and not reused then Advisor.last.key = stateKeys(state) end
  if progressPending then
    -- marked on the result (last.progressed): it has seen every progress asked about before it
    progressPending, Advisor.last.progressed = false, true
  end
  -- the route across zones (Core/PlanRoute.lua) goes on with each result while it is followed
  -- (Plan.followed), or for `route` (the /advisor chat summary); the zone it is committed to is
  -- pinned while the player stands elsewhere (state.travelTo above)
  if Plan and (route == true or Plan.followed()) then
    ns.Util.safe(Plan.onResult, Advisor.last)
    ns.Util.safe(ownZoneOver)
  end
  for i = 1, #listeners do ns.Util.safe(listeners[i], rec, Advisor.last) end
  return rec
end

-- keep (optional): the target to keep as the first stop (a re-plan's, Advisor.plan). With the
-- scheduler (Advisor.init) the route comes as the greedy steps and the job that optimizes them in
-- slices (Engine.route's sliced), else optimized at once.
function Advisor.route(mapID, keep)
  if inCombat() then return nil end
  local last = Advisor.last
  if not (Advisor.db and last) then return nil end
  local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
  return ns.Engine.route(Advisor.db, last.state, mapID, last.rec, clock, keep, Advisor.scheduler ~= nil)
end

-- Whether one route action is already done in `state` (pure; nil-safe). An objective
-- with its index (a step action's third element) is done once that objective is finished
-- (the log's per-objective progress) or its quest is complete; without the index only
-- with its quest (Eligibility.objectiveDone).
function Advisor.actionDone(questID, kind, state, objectiveIndex)
  if type(state) ~= "table" then return false end
  local completed, log = state.completed, state.log
  if type(completed) == "table" and completed[questID] then return true end
  if type(log) ~= "table" then return false end
  if kind == "pickup" then return log[questID] ~= nil end
  if kind == "objective" then return ns.Eligibility.objectiveDone(state, questID, objectiveIndex) end
  return false
end

-- Whether one route action looks done in the live quest log (C_QuestLog), which
-- moves before the next compute: a quest flagged completed is done; a pickup is
-- done once the quest is in the log, an objective once its objective is finished
-- (with the index; the client's list read as the snapshot reads it) or the quest is
-- complete, a turn-in only once flagged. An item the log's quests share (1.1.0 Task 8, the last
-- snapshot's) is not the client's to judge: its objective is done once the bags hold what all those
-- quests need now (Adapter.coveredNow), and the client's complete flag counts only while the quest
-- collects none (Adapter.shortNow). Fail-soft: without the API nothing is done.
function Advisor.liveActionDone(questID, kind, objectiveIndex)
  local Q = C_QuestLog
  if type(Q) ~= "table" or questID == nil then return false end
  local call = ns.Util.call
  if call(Q.IsQuestFlaggedCompleted, questID) then return true end
  if kind == "pickup" then
    local i = call(Q.GetLogIndexForQuestID, questID)
    return type(i) == "number" and i > 0
  end
  if kind ~= "objective" then return false end
  local state, A = Advisor.last and Advisor.last.state, ns.Adapter
  -- a hand-in quest (Adapter.addHandIns) is not in the client's log: its item against the bags
  local entry = type(state) == "table" and type(state.log) == "table" and state.log[questID]
  if type(entry) == "table" and entry.handIn then
    local q = ns.Util.method(Advisor.db, "quest", questID)
    local o = type(q) == "table" and objectiveIndex ~= nil and q.objectives[objectiveIndex]
    local p = o and type(entry.objectives) == "table" and entry.objectives[objectiveIndex]
    local have = o and p and A.itemCount(o.id)
    return have ~= nil and have ~= false and have >= p.need
  end
  local shared = A.sharedOf(state, questID, objectiveIndex)
  if shared then return A.coveredNow(shared) end
  if call(Q.IsComplete, questID) == true and not A.shortNow(state, questID) then return true end
  if objectiveIndex == nil then return false end
  local q = ns.Util.method(Advisor.db, "quest", questID)
  local progress = type(q) == "table"
    and ns.Adapter.objectiveProgress(q.objectives, ns.Adapter.liveObjectives(questID), objectiveIndex)
  local o = progress and progress[objectiveIndex]
  return type(o) == "table" and o.finished == true
end

local function check(db, questID, state)
  local E = ns.Eligibility
  if type(state) ~= "table" or type(E) ~= "table" or type(E.check) ~= "function" then return nil end
  local q = ns.Util.method(db, "quest", questID)
  if type(q) ~= "table" then return nil end
  local ok, result, reason = pcall(E.check, db, q, state)
  if not ok then return nil end
  return result, reason, q
end

-- Whether the player can pick the quest up right now (Eligibility "eligible").
-- The one rule for every "!" the addon shows (map pins, route lines): a later
-- chain step, a "soon" quest, a quest in the log or any doubt is not a pickup.
function Advisor.canPickUp(db, questID, state)
  return check(db, questID, state) == "eligible"
end

-- Whether a planned quest can no longer be done at all: not in the log, not
-- completed, and ruled out for good since the plan was made (an exclusive
-- branch taken, a blocker completed, a breadcrumb's target picked up,
-- ignored, ...). A chain step waiting for its prerequisite is not dropped,
-- unless that prerequisite is dropped itself. `gone` (optional): a set of
-- quest IDs that count as dropped (a plan's quests not turned in after all:
-- Core/PlanRules.lua's lostActions).
local function dropped(db, questID, state, depth, gone)
  if depth > 8 then return false end
  local completed, log = state.completed, state.log
  if (type(completed) == "table" and completed[questID]) or (type(log) == "table" and log[questID]) then
    return false
  end
  if gone and gone[questID] then return true end
  local result, reason, q = check(db, questID, state)
  if result == nil and reason == nil then return false end -- unknown: not ours to drop
  if result == "eligible" or result == "soon" then return false end
  if reason ~= "prereq" then return true end
  local prereq = q.prereq or {}
  for _, p in ipairs(prereq.all or {}) do
    if dropped(db, p, state, depth + 1, gone) then return true end
  end
  local any = prereq.any or {}
  if #any == 0 then return false end
  for _, p in ipairs(any) do
    if not dropped(db, p, state, depth + 1, gone) then return false end
  end
  return true
end

function Advisor.questDropped(db, questID, state, gone)
  if type(state) ~= "table" then return false end
  return dropped(db, questID, state, 0, gone)
end

-- The character stands at a trainer's window (TRAINER_SHOW, 1.8.0). At a class trainer of theirs
-- they have trained at their level (LevelingAdvisorCharDB.trained: Engine/Training.lua's rule, the
-- guide's trainer stop), and a fresh result moves the guide on. The trainer is known by the NPC's
-- ID (npcID: the "npc" unit's, read here when not given), or, when the client hides it, by standing
-- within TRAINER_AT_YARDS of one. A profession or riding trainer is none of them.
local TRAINER_AT_YARDS = 30
function Advisor.atTrainer(npcID)
  local db, chardb, Training = Advisor.db, ns.chardb, ns.Training
  if not (db and type(chardb) == "table" and Training) then return false end
  local api = Advisor.api or ns.Adapter.realApi()
  local mapID, x, y = ns.Adapter.spot(api, db)
  local who = { faction = api.faction(), classFile = (api.class()), level = api.level(), mapID = mapID, x = x, y = y }
  if type(who.level) ~= "number" then return false end
  if npcID == nil and type(UnitGUID) == "function" then
    npcID = ns.Util.npcIDFromGUID(ns.Util.readable(ns.Util.call(UnitGUID, "npc")))
  end
  local theirs
  if npcID ~= nil then
    theirs = Training.isTrainer(db, who, npcID)
  else
    local _, yards = Training.nearest(db, who)
    theirs = yards ~= nil and yards <= TRAINER_AT_YARDS
  end
  if not theirs then return false end
  chardb.trained = who.level
  if Advisor.scheduler then Advisor.scheduler:request("open") end
  return true
end

-- The character opened a vendor's window (MERCHANT_SHOW, 1.11.0) while selling or repairing was
-- due: the guide's vendor stop ends there, whatever they sell (LevelingAdvisorCharDB.vendorSeen:
-- "repair" at a vendor who repairs, else "sell"; Core/Adapter.lua forgets it once nothing is due).
function Advisor.atVendor(repairs)
  local chardb, last = ns.chardb, Advisor.last and Advisor.last.state
  if not (type(chardb) == "table" and last and ns.Vendoring and ns.Vendoring.due(last)) then return false end
  if repairs == nil and type(CanMerchantRepair) == "function" then
    repairs = ns.Util.readable(ns.Util.call(CanMerchantRepair)) == true
  end
  if repairs or chardb.vendorSeen ~= "repair" then chardb.vendorSeen = repairs and "repair" or "sell" end
  if Advisor.scheduler then Advisor.scheduler:request("open") end
  return true
end

-- deps (optional, for tests): api, after, inCombat
function Advisor.init(deps)
  if inited then return end
  inited = true
  deps = deps or {}
  Advisor.api = deps.api

  local data = ns.Data
  if type(data) == "table" and type(data.quests) == "table" and next(data.quests) ~= nil then
    local ok, res = pcall(ns.DB.new, data)
    if ok then
      Advisor.db = res
    else
      Advisor.loadError = tostring(res)
    end
  end

  local after = deps.after or function(...) return C_Timer.After(...) end
  local compute = Advisor.compute
  Advisor.scheduler = ns.Scheduler.new({
    after = after,
    inCombat = deps.inCombat or inCombat,
    isShown = computeAllowed,
    run = function() return compute(nil, true) end,
  })

  local function request(reason)
    return function() Advisor.scheduler:request(reason) end
  end
  for _, e in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }) do
    ns.Events.on(e, request("quest"))
  end
  -- an item of a hand-in quest came or went (no quest of the log: the client sends no log update)
  local bags = request("quest")
  ns.Events.on("BAG_UPDATE_DELAYED", function()
    if ns.Adapter.handInsMoved(Advisor.last and Advisor.last.state) then bags() end
  end)
  ns.Events.on("PLAYER_LEVEL_UP", request("level"))
  ns.Events.on("ZONE_CHANGED_NEW_AREA", request("zone"))
  ns.Events.on("PLAYER_REGEN_ENABLED", function() Advisor.scheduler:onCombatEnd() end)
  ns.Events.on("TRAINER_SHOW", function() Advisor.atTrainer() end)
  -- selling and repairing (1.11.0): a vendor's window, and the bags or the gear changing what is due
  ns.Events.on("MERCHANT_SHOW", function() Advisor.atVendor() end)
  local gear = request("gear")
  local gearApi -- made once: the bags change at every loot
  local function gearMoved()
    gearApi = gearApi or Advisor.api or ns.Adapter.realApi()
    local api, V, last = gearApi, ns.Vendoring, Advisor.last and Advisor.last.state
    if not (V and last and type(api.bagsFree) == "function") then return end
    local now = V.due({ bagsFree = api.bagsFree(), durability = api.durability() })
    local was = V.due(last)
    if (now and (now.sell and 1 or 0) + (now.repair and 2 or 0) + (now.urgent and 4 or 0) or 0)
        ~= (was and (was.sell and 1 or 0) + (was.repair and 2 or 0) + (was.urgent and 4 or 0) or 0) then
      gear()
    end
  end
  ns.Events.on("BAG_UPDATE_DELAYED", gearMoved)
  ns.Events.on("UPDATE_INVENTORY_DURABILITY", gearMoved)
  -- the optimised guide's stops (1.9.0): a flight master's map opened, the Hearthstone bound
  ns.Events.on("TAXIMAP_OPENED", function() Advisor.guidedVisited("f") end)
  ns.Events.on("HEARTHSTONE_BOUND", function() Advisor.guidedVisited("h") end)
  -- only a setting the engine reads changes the result; every other one's listener redraws
  -- from the last result itself (the guide, turned on, asks for its own)
  local settingsChanged = request("settings")
  ns.Settings.onChange(function(key)
    if ns.Settings.ENGINE[key] then settingsChanged() end
  end)

  -- Local quest recorder (in addition to the scheduler wiring above).
  local rec = ns.Recorder.new(ns.db.recorder, deps.recorderApi or ns.Recorder.realApi())
  Advisor.recorder = rec
  ns.Events.on("QUEST_DETAIL", function() rec:onDetail() end)
  ns.Events.on("GOSSIP_SHOW", function() rec:onGossip() end)
  ns.Events.on("QUEST_GREETING", function() rec:onGreeting() end)
  ns.Events.on("QUEST_COMPLETE", function() rec:onComplete() end)
  ns.Events.on("QUEST_TURNED_IN", function(questID, xpReward) rec:onTurnedIn(questID, xpReward) end)
  ns.Events.on("QUEST_ACCEPTED", function(a, b) rec:onAccepted(a, b) end)
end

---------------------------------------------------------------------------
-- Chat summary (pure but for the names: zone and quest names are the client's,
-- UI/Names.lua through Util.name, the data's until the game has them).
---------------------------------------------------------------------------
-- route (optional): the book's "Your route" (UI/Model.lua Model.topRoute). Its shown
-- steps come first, as on the book's main page: each step's number and title, then
-- its open quests ("Name — pick up"), then "+M more steps". A quest of a shown step is
-- not repeated in the sections below it, and a section left without rows is left out.
local function routeLines(lines, route)
  lines[#lines + 1] = string.format("%s (%d):", tostring(route.title), route.count or 0)
  for _, step in ipairs(route.steps or {}) do
    lines[#lines + 1] = string.format("  %d. %s", step.index or 0, tostring(step.title))
    for _, q in ipairs(step.quests or {}) do
      if not q.done then lines[#lines + 1] = "     " .. tostring(q.name) .. " — " .. tostring(q.what) end
    end
  end
  if (route.more or 0) > 0 then
    lines[#lines + 1] = "  " .. Locale.plural(route.more, "+%d more steps")
  end
end

function Advisor.summaryLines(rec, route)
  local lines = {}
  if not rec then return lines end
  local gameName = ns.Util.name
  local zones = rec.zones or {}
  if #zones > 0 then
    lines[#lines + 1] = L["Zones:"]
    for i, z in ipairs(zones) do
      local name = gameName("zone", z.mapID, z.name)
      local reason = ns.ZoneScore and ns.ZoneScore.reasonNamed and ns.ZoneScore.reasonNamed(z, name) or z.reason
      lines[#lines + 1] = "  " .. Locale.format("%d. %s (%d–%d) — %s, ~%d XP — %s",
        i, tostring(name), z.minLevel or 0, z.maxLevel or 0,
        Locale.plural(z.questCount or 0, "%d quests"), math.floor((z.xp or 0) + 0.5), tostring(reason))
    end
  end
  local d = rec.dungeon
  if d then
    lines[#lines + 1] = Locale.format("Dungeon: %s (%d–%d) — %s",
      tostring(d.name), d.minLevel or 0, d.maxLevel or 0, tostring(d.reason))
  end
  local covered
  if type(route) == "table" then
    routeLines(lines, route)
    covered = type(route.quests) == "table" and route.quests or {}
  end
  for _, s in ipairs(rec.sections or {}) do
    local rows = s.rows or {}
    if covered then
      local left = {}
      for _, r in ipairs(rows) do
        if not covered[r.questID] then left[#left + 1] = r end
      end
      rows = left
    end
    if #rows > 0 or not covered then
      lines[#lines + 1] = string.format("%s (%d):", tostring(s.title), #rows)
    end
    for _, r in ipairs(rows) do
      local name = r.name and gameName("quest", r.questID, r.name)
      local line = string.format("  [%s] %s", tostring(r.level), tostring(name))
      if r.yards then line = line .. " — " .. Locale.format("%d yd", math.floor(r.yards + 0.5)) end
      if r.soon then line = line .. " " .. L["(soon)"] end
      if r.state == "complete" then line = line .. " " .. L["(ready)"] end
      lines[#lines + 1] = line
    end
  end
  return lines
end
