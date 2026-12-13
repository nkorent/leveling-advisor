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
  -- while it waits for a level (1.11.0): the gap is filled where the character stands, then in
  -- the zone the route goes on in, and only then elsewhere, in a zone with enough quests to be
  -- worth the trip (Tuning.FILL_MIN_QUESTS; any zone once nothing else is left, fill.wide); the quests carried from it are finished in the
  -- character's zone only
  local fill = ns.Guided and ns.Guided.filling and ns.Guided.filling(db, state)
  if fill then
    local first, rest = {}, {}
    for _, z in ipairs(zones) do
      if z.mapID == fill.here then table.insert(first, 1, z)
      elseif z.mapID == fill.next and not fill.closed then first[#first + 1] = z
      elseif not fill.closed and (fill.wide or (z.questCount or 0) >= ns.Tuning.FILL_MIN_QUESTS) then rest[#rest + 1] = z end
    end
    for _, z in ipairs(rest) do first[#first + 1] = z end
    zones = first
  end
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
  -- The optimised leveling guide (1.9.0): its steps for the zone. 1.12.0 (the owner, 2026-12-13:
  -- "max xp per hour bez nepotrebnih povrataka na isto mjesto"): which quests are done here is the
  -- route's, but their order within the visit is the optimizer's, as the live route's is. The
  -- written order joined from several parts went back to one quest giver again and again
  -- (measured on a level 1-60 run: 16 % less walking, fewer visits per quest giver). The quest
  -- rules hold: a pickup before its objectives, those before the turn-in, a follow-up after its
  -- prerequisite.
  if ns.Guided and ns.Guided.leads(db, state) then
    local written = ns.Guided.route(db, state, mapID)
    if #written < 3 or not ns.RouteImprove then return written end
    local steps = {} -- a list of its own: the scan's is kept as written
    for i, s in ipairs(written) do steps[i] = s end
    local xpOf = {}
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do
        if xpOf[a[1]] == nil then
          local q = db:quest(a[1])
          xpOf[a[1]] = q and ns.XP.estimate(q, state.level, state.recordedXP) or 0
        end
      end
    end
    -- the kept target (the step the player is doing) stays first
    local fixed = 0
    if type(keep) == "table" then
      for i, s in ipairs(steps) do
        for _, a in ipairs(s.actions) do
          if fixed == 0 and a[1] == keep[1] and a[2] == keep[2] then
            table.insert(steps, 1, table.remove(steps, i))
            fixed = 1
          end
        end
      end
    end
    local start = state.mapID == mapID and state.x and state.y
      and { mapID = state.mapID, x = state.x, y = state.y } or nil
    -- away from the zone the legs lead to step 1 (Core/Plan.lua): it stays
    local opts = { clock = clock, xpOf = xpOf, fixed = start and fixed or 1 }
    if sliced then return steps, ns.RouteImprove.job(db, steps, start, opts, true) end
    return (ns.RouteImprove.improve(db, steps, start, opts))
  end
  return ns.Route.forZone(db, state, mapID, candidatesFor(db, state, rec), {
    dungeonKey = rec and rec.dungeon and rec.dungeon.key,
    clock = clock,
    keep = keep,
    sliced = sliced,
  })
end
