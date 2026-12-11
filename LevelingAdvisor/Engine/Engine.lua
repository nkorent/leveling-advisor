local _, ns = ...

-- Facade: the whole Recommendation (zones, dungeon, sections, and `here`: ZoneScore's player's
-- zone, why the guide may leave it) in one call.
local Engine = {}
ns.Engine = Engine

-- The candidate scan covers every quest in the DB, so Engine.route reuses the
-- one compute did. Keyed by the recommendation compute returned (weakly, so it
-- goes when the recommendation does) and only honoured for the same db, the
-- same state table AND the same state fingerprint (level, position, the sizes
-- of completed/log/ignored and the number of complete log entries). An
-- in-place edit that changes the fingerprint therefore rebuilds the candidates
-- instead of routing on stale ones. The fingerprint is cheap, not exhaustive:
-- prefer passing a fresh state snapshot when anything changes.
local reusable = setmetatable({}, { __mode = "k" })

local function count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

local function fingerprint(state)
  local done = 0
  for _, e in pairs(state.log or {}) do
    if type(e) == "table" and e.complete then done = done + 1 end
  end
  return table.concat({
    tostring(state.level), tostring(state.mapID), tostring(state.x), tostring(state.y),
    count(state.completed), count(state.log), count(state.ignored), done,
  }, "|")
end

function Engine.compute(db, state)
  local candidates = ns.Candidates.build(db, state)
  local reach = ns.Travel.fromPlayer(db, state)
  local zones, here = ns.ZoneScore.rank(db, state, candidates, reach)
  -- the optimised leveling guide (1.9.0): the zone its next steps are in goes first
  if ns.Guided and ns.Guided.on(state) then zones = ns.Guided.pin(db, state, zones) end
  local sections = ns.Sections.build(db, state, candidates, zones)
  local dungeon = ns.Dungeons.recommend(db, state)
  local rec = { zones = zones, dungeon = dungeon, sections = sections, here = here }
  reusable[rec] = { db = db, state = state, candidates = candidates, print = fingerprint(state) }
  return rec
end

-- The candidates to route on: the ones compute built for rec when the reuse rule above
-- holds (same db, same state table, same fingerprint), else a fresh build.
local function candidatesFor(db, state, rec)
  local seen = rec and reusable[rec]
  if seen and seen.db == db and seen.state == state and seen.print == fingerprint(state) then
    return seen.candidates
  end
  return ns.Candidates.build(db, state)
end

-- The candidates the estimates route on (Estimate.zone): candidatesFor, public.
Engine.candidates = candidatesFor

-- clock: optional function returning milliseconds; keep: optional current target to keep as
-- the first stop ({ questID, kind, objectiveIndex }, Route.forZone's opts.keep); sliced: return
-- the greedy route and the job that optimizes it in slices (RouteImprove.job), not the optimized
-- route
function Engine.route(db, state, mapID, rec, clock, keep, sliced)
  -- the optimised leveling guide (1.9.0): its steps in its own order, nothing to optimize
  if ns.Guided and ns.Guided.leads(db, state) then
    return ns.Guided.route(db, state, mapID)
  end
  return ns.Route.forZone(db, state, mapID, candidatesFor(db, state, rec), {
    dungeonKey = rec and rec.dungeon and rec.dungeon.key,
    clock = clock,
    keep = keep,
    sliced = sliced,
  })
end
