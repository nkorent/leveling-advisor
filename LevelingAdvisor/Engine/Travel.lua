local _, ns = ...

-- Travel costs between zones: Dijkstra over the zone-link graph.
-- Costs are in XP (yards * TRAVEL_XP_PER_YD + LINK_XP[kind]).
local Travel = {}
ns.Travel = Travel

-- Zone faction is a questing affinity, not a wall: only the other faction's
-- capital (a city) is closed to a traveller. Also the Turn-in journey's rule (Journey.lua).
local EMPTY = {}

local function enterable(z, factionID)
  if z == nil or not z.live then return false end
  local enemyCapital = z.kind == "city" and ns.Eligibility.otherFaction(z.faction, factionID)
  return not enemyCapital
end
Travel.enterable = enterable

-- The point where a traveller lands in `to` after taking a `kind` link from `from`: the
-- link back's departure, else the zone's middle. A new { mapID, x, y } each call.
local function arrivalPoint(db, to, from, kind)
  local z = db:zone(to)
  for _, l in ipairs(z and z.links or {}) do
    if l.to == from and l.kind == kind then return { to, l.x or 50, l.y or 50 } end
  end
  return { to, 50, 50 }
end
Travel.arrivalPoint = arrivalPoint

function Travel.fromPlayer(db, state)
  local reach = {}
  if not (state and state.mapID) then return reach end
  local T = ns.Tuning
  local factionID = ns.Eligibility.FACTION_ID[state.faction]

  -- The graph's nodes: every zone, plus the player's map when the data has no zone for it
  -- (a copy then: zoneIDs is shared).
  local nodes = db:zoneIDs()
  if not db:zone(state.mapID) then
    nodes = { unpack(nodes) }
    nodes[#nodes + 1] = state.mapID
  end

  reach[state.mapID] = {
    xp = 0,
    arrive = (state.x and state.y) and { state.mapID, state.x, state.y } or { state.mapID, 50, 50 },
  }

  local linked = {} -- the zones with links, in zoneIDs order
  for _, id in ipairs(db:zoneIDs()) do
    local z = db:zone(id)
    if z and z.links and z.links[1] then linked[#linked + 1] = id end
  end

  local done = {}
  while true do
    local cur, curXP
    for _, id in ipairs(nodes) do
      local r = reach[id]
      if r and not done[id] and (curXP == nil or r.xp < curXP) then cur, curXP = id, r.xp end
    end
    if not cur then break end
    done[cur] = true

    -- From where the traveller stands in `cur`, every link they can walk to: the zone's own, and
    -- (1.8.0) those of the other zones of its continent. The data's links are the rides (boat,
    -- zeppelin, tram, portal); the walk between neighbouring zones is the straight line, as costTo
    -- prices it. Before, a ride that leaves from the next zone was not found: from Orgrimmar or The
    -- Barrens every zone of the Eastern Kingdoms cost the flat CONTINENT_CHANGE_XP.
    local node = reach[cur]
    local here = db:zone(cur)
    for _, from in ipairs(linked) do
      local z = db:zone(from)
      -- another zone's links: its rides only, on this continent, in a zone the traveller may enter
      local other = from ~= cur
      local near = not other or (here ~= nil and z.continent == here.continent and enterable(z, factionID))
      for _, l in ipairs(near and z.links or EMPTY) do
        local target = db:zone(l.to)
        if not done[l.to] and not (other and l.kind == "walk")
          and (l.faction == nil or l.faction == factionID)
          and enterable(target, factionID) then
          local yards = ns.Geo.distance(db, node.arrive, { from, l.x, l.y })
          if yards or not other then
            local cost = node.xp + (yards or 0) * T.TRAVEL_XP_PER_YD + (T.LINK_XP[l.kind] or 0)
            local existing = reach[l.to]
            if existing == nil or cost < existing.xp then
              reach[l.to] = { xp = cost, arrive = arrivalPoint(db, l.to, from, l.kind) }
            end
          end
        end
      end
    end
  end
  return reach
end

function Travel.costTo(db, reach, state, point)
  local T = ns.Tuning
  local mapID = ns.Geo.unpackPoint(point)
  -- the walk straight there, when one continent holds both
  local from = { state.mapID, state.x or 50, state.y or 50 }
  local yards = state.mapID and ns.Geo.distance(db, from, point)
  local best = yards and yards * T.TRAVEL_XP_PER_YD or nil
  -- or a ride into the point's zone, or (1.8.0) into another zone and the walk from where it lands
  local zone = mapID and db:zone(mapID)
  for id, landed in pairs(reach) do
    local z = db:zone(id)
    if (best == nil or landed.xp < best) and (id == mapID or (z and zone and z.continent == zone.continent)) then
      local walk = ns.Geo.distance(db, landed.arrive, point)
      local cost = walk and landed.xp + walk * T.TRAVEL_XP_PER_YD
      if cost and (best == nil or cost < best) then best = cost end
    end
  end
  return best or T.CONTINENT_CHANGE_XP
end
