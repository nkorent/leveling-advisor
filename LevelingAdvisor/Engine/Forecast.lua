local _, ns = ...

-- The way ahead (1.8.0, the Leveling Guide's "Ahead"): the zones the guide is expected to lead
-- through next, worked out from the character's state now, never from a recorded path (the owner,
-- 2026-12-09: a fixed order of zones breaks as soon as the character levels faster or slower than
-- the run it was recorded on; docs: playthrough-2026-12-09). Pure: no WoW globals.
-- One round is one zone: the engine ranks the zones (Engine.compute), the first with a route is
-- played to its end on a copy of the state (a pickup puts the quest in the log, an objective
-- finishes, a turn-in completes the quest and pays its XP, with Tuning.FORECAST_KILL_SHARE more
-- from the creatures on the way), and the next round ranks again from there. A caller plays one round per frame (Forecast.round).
local Forecast = {}
ns.Forecast = Forecast

local EMPTY = {}

local function copy(t)
  local out = {}
  for k, v in pairs(t or EMPTY) do out[k] = v end
  return out
end

-- The state after `steps` (Route.forZone's) are played from `state`, at `level` and `frac` of it
-- (Estimate.replay's): a new table; completed and log are copies, a log entry played is a new one.
local function after(db, state, steps, level, frac)
  local s = copy(state)
  s.completed, s.log = copy(state.completed), copy(state.log)
  s.travelTo = nil -- the zone the route is committed to now pins nothing later
  local touched = {}
  local function entry(id)
    if not touched[id] then
      local e = copy(s.log[id])
      e.objectives = copy(e.objectives)
      s.log[id], touched[id] = e, true
    end
    return s.log[id]
  end
  for _, step in ipairs(steps) do
    for _, a in ipairs(step.actions or EMPTY) do
      local id, kind = a[1], a[2]
      if kind == "pickup" then
        s.log[id], touched[id] = { complete = false, objectives = {} }, true
      elseif kind == "objective" and s.log[id] then
        local e = entry(id)
        if a[3] then e.objectives[a[3]] = { finished = true } else e.plain = true end
      elseif kind == "turnin" then
        s.completed[id], s.log[id] = true, nil
      end
    end
    s.mapID, s.x, s.y = step.mapID, step.x, step.y
  end
  -- a quest played is complete once each of its points is done (one without points: at once)
  for id in pairs(touched) do
    local e, q = s.log[id], db:quest(id)
    if e and type(q) == "table" then
      local open = false
      for _, p in ipairs(q.points or EMPTY) do
        local i = type(p.objective) == "table" and p.objective.index or nil
        if i then
          if not (e.objectives[i] and e.objectives[i].finished) then open = true end
        elseif not e.plain then
          open = true
        end
      end
      if not open then e.complete = true end
    end
  end
  local size = ns.Tuning.XP_TO_LEVEL[level]
  s.level, s.xp, s.xpMax = level, size and math.floor(frac * size) or 0, size
  return s
end

-- One round from `state` (rec: its recommendation when the caller has it, else computed here).
-- Returns the zone played { mapID, errand, turnins, pickups, level, frac } (errand: a stop on the
-- way, ZoneScore's; turnins and pickups: the quests handed in and taken there; level and frac: the
-- level reached and the share of it) and the state after it; nil when no ranked zone has a route.
function Forecast.round(db, state, rec)
  rec = rec or ns.Engine.compute(db, state)
  local candidates = ns.Engine.candidates(db, state, rec)
  local dungeonKey = rec.dungeon and rec.dungeon.key
  for _, z in ipairs(rec.zones or EMPTY) do
    local steps = ns.Route.forZone(db, state, z.mapID, candidates, { improve = false, dungeonKey = dungeonKey })
    if steps and steps[1] then
      local turnins, pickups = 0, 0
      for _, step in ipairs(steps) do
        for _, a in ipairs(step.actions or EMPTY) do
          if a[2] == "turnin" then turnins = turnins + 1 elseif a[2] == "pickup" then pickups = pickups + 1 end
        end
      end
      local _, _, level, frac = ns.Estimate.replay(db, state, steps, { killShare = ns.Tuning.FORECAST_KILL_SHARE })
      return { mapID = z.mapID, errand = z.errand or nil, turnins = turnins, pickups = pickups, level = level,
        frac = frac }, after(db, state, steps, level, frac)
    end
  end
  return nil
end

-- The next `n` zones from `state`, all at once (the tools and the specs; the addon plays a round
-- per frame). Zones in a row that are the same one are one entry (its last).
function Forecast.build(db, state, rec, n)
  local out = {}
  for _ = 1, n do
    local zone, nextState = Forecast.round(db, state, rec)
    if not zone then break end
    local last = out[#out]
    if last and last.mapID == zone.mapID then
      zone.turnins, zone.pickups = zone.turnins + last.turnins, zone.pickups + last.pickups
      out[#out] = zone
    else
      out[#out + 1] = zone
    end
    state, rec = nextState, nil
  end
  return out
end
