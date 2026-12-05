local _, ns = ...

-- The Turn-in journey planner (0.7.0): the fastest order, with its travel legs, to hand in
-- every completed quest in the log from where the player stands. Pure Lua: no client API, no
-- clock of its own (opts.clock only times the order job's slices), no randomness (the order
-- search's generator is seeded), so the same input always gives the same plan.
--
-- Journey.plan(db, state, opts[, sliced]) -> plan | nil, reason[, skipped]
--   opts (each field optional): speed (yd/s: TravelMemory.speed()), swim (yd/s in the water:
--   TravelMemory.swimSpeed()), flights (the known flight points: TravelMemory.flights(db)),
--   hearth ({ point = {mapID, x, y}, name }: TravelMemory.hearth(), given only when the
--   Hearthstone is ready); clock, sliceMs, sliceMoves (the order job's slices: JourneyOrder.job).
--   The plan is in the fastest order (0.9.0 Task 2d: Engine/JourneyOrder.lua). sliced: the plan is
--   in today's order (below), and plan.job finds the fastest: job.run() does one slice of it and
--   returns true once done; then job.result is the plan in the fastest order (the plan itself when
--   today's order is the fastest; else the same as an unsliced plan). A job whose search breaks
--   throws its error once; run again, it is done with the plan itself (today's order). Without
--   Engine/JourneyOrder.lua (a /reload after the update, before a client restart) the plan is
--   today's order, with no job.
--   plan = { steps = { step, ... }, seconds = n, skipped = { questID, ... } }. A step is
--   { kind, mapID, x, y, label, to, quests, npcID, seconds, arrive, departure, via }:
--     "turnin": at the NPC or object; quests (ascending) are the completed quests handed in
--       there, label is its data name (the turn-in's, else its NPC's) and npcID its NPC ID
--       (nil for an object);
--     "boat" | "zeppelin" | "tram" | "portal": at the departure; to is the arrival zone and
--       label its name;
--     "flight": at the start flight point (its flight master: the step's waypoint); to is the end
--       point's zone and label its name; departure is the start point's name (0.9.0: "Go to the
--       flight master in <departure>", then "Fly to <label>"). A name is the client's, else its zone's;
--     "hearth": where the player stands when using it; to is the bind zone and label the
--       bind's name;
--     "swim": where the swim starts; to is the far zone and label its name.
--   A travel step's arrive = { mapID, x, y } is where it lands. A step's seconds are the walk
--   from the step before plus its own ride (a turn-in has the walk only), so the steps add up
--   to plan.seconds. A step's via (1.3.0) = { c1, c2, ... } are the crossings of that walk
--   through the passes (P's indexes, in walking order: from the step before's point, from where
--   the ride before lands, or from the player), nil when it crosses none; a hearth's is nil.
--   skipped (ascending) are the completed quests left to the player: a
--   turn-in with no point, one in a zone the player cannot enter (the other faction's capital,
--   a zone not live or not in the data), or one no way leads to, neither from the player nor,
--   with the Hearthstone, from the bind spot.
--   reason: "nothing" (no completed quest with a reachable turn-in; skipped then lists the
--   completed quests left to the player, maybe none) or "nowhere" (the player's map is not in
--   the data, or there is no position).
--
-- Journey.legs(db, state, from, to, opts) -> steps, seconds | nil, reason (0.9.0 Task 3: the zone
--   route goes on into the next zone with them)
--   The rides from point `from` to point `to` ({ mapID, x, y }, either form), planned as a
--   Turn-in journey to one stop at `to` (the same graph, costs and Hearthstone rule; state gives
--   the faction, opts as Journey.plan's): its travel steps in order ("boat" | "zeppelin" | "tram"
--   | "portal" | "flight" | "hearth" | "swim", as above), without a turn-in. {} when walking is
--   the way. seconds: the whole trip to `to` (its steps' seconds and the walk after the last;
--   1.1.0, the cards' estimates). reason: "nowhere" (from or to is no point of the data, or to is in a zone the player
--   cannot enter) or "unreachable" (no way leads there, neither from `from` nor, with the
--   Hearthstone, from the bind spot). The steps carry via as the plan's; the walk after the last
--   one is Journey.walkVia's.
--
-- Journey.walkVia(db, from, to) -> yards, via | nil (1.3.0, Contract J; its callers' fourth
--   argument, opts, is not needed: yards depend on no speed)
--   The leg on foot from point `from` to point `to` ({ mapID, x, y }, either form) as the planner
--   prices it (the cost model below): its yards and via, the crossings of its chain through the
--   passes in walking order (nil: none; a swim's yards are the straight line's, with no via). nil
--   when no leg on foot joins them (another continent, a landmass that takes no swim) or either
--   is no point of the data. The Turn-in journey's map (UI/JourneyMap.lua) draws the walk after a
--   last ride by it.
--
-- Journey.landed(db, step, mapID, x, y, taxi, inTo) -> whether the player at mapID (x, y) has
--   landed from travel step `step` (a turn-in never lands): in its `to` zone when the ride leaves
--   its own zone, off the taxi, and not standing in `to` already when the step became current
--   (inTo: a flight from across the border back into the zone, the Darnassus portal down to
--   Rut'theran taken from Teldrassil); or within JOURNEY.ARRIVE_YDS of where it lands (a
--   flight's end point, a Hearthstone within one zone; only with a position). A flight is one
--   step from its flight master (the waypoint) to where it lands: reaching the flight master is
--   not the flight. The Turn-in journey (UI/Journey.lua) and the zone route's legs
--   (Core/PlanLegs.lua) move on by it.
--
-- The cost model (seconds, Tuning.JOURNEY). Nodes: the player, the stops (one per turn-in
-- NPC or object), the zone links' departure and arrival points (merged where they coincide)
-- and the known flight points. Edges:
--   * a leg on foot between two nodes on one continent (straight, the yards Geo.distance's from
--     positions worked out once per node). A node's landmass is its zone area's when one of
--     the zone's `areas` holds it (Rut'theran Village's shore below Teldrassil's tree top), else
--     its zone's `landmass`:
--     - a walk, yards / speed, within one landmass, or where either node has none in the data
--       (one continent then counts as one landmass). Between two zones that both have passes
--       (1.3.0: ns.Passes, Contract P) the walk goes through them: straight from the start to a
--       crossing out of its zone (on its map), the passes' walks from crossing to crossing, then
--       straight from the last crossing (its x, y on its `from` map) to the end; the least such
--       chain, however much longer than the straight line (no walk crosses the mountains between
--       Arathi and The Hinterlands). One continent of the data is one instance map, and walks
--       in one zone stay straight. With no chain between the two zones, or without the passes,
--       the walk is the straight line, as before: a gap in the data drops no stop. A walk can
--       differ from its way back (a one-way ledge);
--     - a swim, yards / swim * SWIM_EFFORT, between two landmasses: the whole leg is priced as
--       swum, and the effort makes a swim win only when it is clearly faster (the owner's rule);
--       the swim step's seconds (and plan.seconds) are its own time, yards / swim.
--     A landmass with `swim = false` (Teldrassil's tree top) has no leg on foot in or out,
--     neither a swim nor a walk from a node with no landmass: only its links and the Hearthstone
--     reach it. A zone with no continent (Zephras Isle, Riverglades) has no leg on foot to
--     another zone either;
--   * a link (boat, zeppelin, tram, portal): departure -> arrival, LINK_S[kind], when the
--     player's faction may take it and both zones are enterable (Travel.enterable);
--   * a flight between two known flight points on one continent (flights fly straight, passes
--     or not): yards * FLIGHT_DETOUR / FLIGHT_YDS + FLIGHT_OVERHEAD_S.
-- A straight walk is never longer than a walk through a third point, so the player and the
-- stops were never worth passing through. Through the passes a walk by a third point can come
-- out shorter than the chain (its straight ends cut corners the zone's real walk goes round),
-- but that is the straight lines' error, not a way: the planner still passes through no stop.
-- Each Dijkstra (one per source: the player, the bind spot, each stop) runs over the transit
-- nodes (link points and flight points) only, and a stop costs the cheaper of walking there
-- (its own chain) or from a transit node. A swim starts at a node, so a shorter swim from
-- another stop's shore is found by the order (that stop first), not inside a leg; from a link
-- or flight point it is found inside the leg.
-- The passes are searched once from each node a walk starts from: each transit node when the
-- transit part is built, each point and each transit node (its walks to the stops) per plan, and
-- each walk across zones once more when its steps are made (its via).
-- Today's order (0.7.0; the fastest one starts from it): the nearest neighbour from the player,
-- then 2-opt over the open path (the start is fixed, the end is free). Costs are asymmetric
-- (one-way links), so a reversed run is priced backwards. The Hearthstone is tried as the first
-- leg (the order searched again from the bind spot) and before each later leg (both halves then
-- shortened again); the single best saving is kept when it is at least HEARTH_MIN_GAIN_S. A stop
-- only the bind spot reaches (from an island with no boat) puts a BIG leg in the order, and the
-- stone saves about BIG there, so it is used for that leg. When the player reaches no stop without it, the first
-- leg is BIG: the stone becomes the first leg, or the stops before it are dropped as
-- unreachable, which again makes it the first step.
-- The transit part (the link and flight nodes and the costs between them) is kept from one call
-- to the next with the same data, faction, speeds, flight points and passes (addTransit): only
-- the points and their costs are worked out again.
local Journey = {}
ns.Journey = Journey

local sqrt = math.sqrt
local INF = math.huge
-- An unreachable leg in the stop-to-stop costs: finite, so 2-opt's sums and differences stay
-- numbers, and far above any real journey.
local BIG = 1e9
local EPS = ns.Tuning.JOURNEY.EPS_S -- seconds a 2-opt move or a Hearthstone choice must win by
local FLIGHT = -1 -- a flight in the transit edge kinds (0: a leg on foot; a link: its index)

---------------------------------------------------------------------------
-- Nodes. A plan's graph g keeps per-node arrays: the points 1..g.P (the stops 1..g.S, then
-- the player, then the bind spot when there is one), then the transit nodes g.P+1..g.P+g.T.
---------------------------------------------------------------------------

local NONE = {}

-- The landmass at (x, y) of zone z, and whether a swim may reach or leave it: the landmass of
-- the zone's area holding the point, else the zone's. -> landmass (false: none in the data), swims
local function landAt(z, x, y)
  if not z then return false, true end
  for _, a in ipairs(z.areas or NONE) do
    local r = a.rect
    if x >= r[1] and x <= r[2] and y >= r[3] and y <= r[4] then return a.landmass or false, a.swim ~= false end
  end
  return z.landmass or false, z.swim ~= false
end

-- Node i at mapID (x, y): its zone's yards per 1 %, its continent position in yards when its
-- zone has a rect on a continent with yards (Geo.distance's two cases), and its landmass
-- (landAt).
-- Point mapID (x, y) on its continent -> the continent and its position there in yards, or nil
-- when its zone has no rect on a continent with yards.
local function continentYards(db, mapID, x, y)
  local cont, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
  local c = cont and db:continent(cont)
  local yards = c and c.yards
  if yards and yards[1] and yards[2] then return cont, cx * yards[1], cy * yards[2] end
  return nil
end

local function setNode(g, i, mapID, x, y)
  local db = g.db
  local w, h = ns.Geo.zoneYards(db, mapID)
  g.map[i], g.x[i], g.y[i], g.zw[i], g.zh[i] = mapID, x, y, w / 100, h / 100
  g.land[i], g.swims[i] = landAt(db:zone(mapID), x, y)
  local cont, px, py = continentYards(db, mapID, x, y)
  g.cont[i], g.px[i], g.py[i] = cont or false, px or 0, py or 0
  g.inP[i] = g.pass ~= nil and g.pass:has(mapID)
end

-- Geo.distance between nodes i and j -> yards, or nil when no walk joins them.
local function walkYards(g, i, j)
  local map = g.map
  if map[i] == map[j] then
    local dx, dy = (g.x[j] - g.x[i]) * g.zw[i], (g.y[j] - g.y[i]) * g.zh[i]
    return sqrt(dx * dx + dy * dy)
  end
  local c = g.cont[i]
  if c and c == g.cont[j] then
    local dx, dy = g.px[j] - g.px[i], g.py[j] - g.py[i]
    return sqrt(dx * dx + dy * dy)
  end
  return nil
end

---------------------------------------------------------------------------
-- The passes (1.3.0, Contract P: ns.Passes, Engine/Passes.lua over Data/Passes.lua): P, the
-- crossings between zones, or nil without them (a /reload-only update lacks the files, or no
-- data). P:search runs from a node over P's own arrays; its seed and tail below read the
-- upvalues set just before (no closure per search).
---------------------------------------------------------------------------

local function passesNow()
  local Passes = ns.Passes
  return Passes and Passes.get() or nil
end

-- The crossings, for the data and the passes they were worked out for (one entry): cx[c], cy[c]
-- their continent yards (from x, y on the `from` map; false where that map has none), cont[c]
-- that continent (false: none), slot[c] the crossing's place among its continent's crossings (a
-- transit node's row, below), and into[zone] the crossings into each zone that end a walk there
-- (P.tails, as P:finish reads them).
local placed = {}

local function crossingsOn(db, P)
  if placed.db == db and placed.P == P then return placed end
  local cx, cy, cont, slot, into, count = {}, {}, {}, {}, {}, {}
  for c = 1, P.n do
    local k, px, py = continentYards(db, P.from[c], P.x[c], P.y[c])
    cx[c], cy[c], cont[c] = px or false, py or false, k or false
    if k then
      count[k] = (count[k] or 0) + 1
      slot[c] = count[k]
    end
    -- a crossing that ends no walk (P.tails, its landing never leads to the zone's ground) is none
    if not P.tails or P.tails[c] then
      local list = into[P.to[c]]
      if not list then
        list = {}
        into[P.to[c]] = list
      end
      list[#list + 1] = c
    end
  end
  placed = { db = db, P = P, cx = cx, cy = cy, cont = cont, slot = slot, into = into }
  return placed
end

-- seed: the search's start node (its x, y and its zone's yards per 1 %) and P's x, y.
-- tail: the walk's end node (its continent yards) and the crossings' continent yards.
local fromX, fromY, fromW, fromH, PX, PY
local toX, toY, CX, CY

-- The walk from the start to crossing c, out of the start's zone: on the start's own map.
local function seed(c)
  local dx, dy = (PX[c] - fromX) * fromW, (PY[c] - fromY) * fromH
  return sqrt(dx * dx + dy * dy)
end

-- The walk from crossing c to the end, in continent yards (INF when c's map has none).
local function tail(c)
  local x = CX[c]
  if not x then return INF end
  local dx, dy = toX - x, toY - CY[c]
  return sqrt(dx * dx + dy * dy)
end

-- g.d: the yards to stand at each crossing having crossed it, from node i (P:search). One search
-- serves each walk from i until a search from another node (g.src). g.d is P's own array, so
-- emit, which a sliced plan's job runs frames later (after other code's searches), clears g.src.
local function searchFrom(g, i)
  if g.src == i then return end
  local P = g.pass
  fromX, fromY, fromW, fromH, PX, PY = g.x[i], g.y[i], g.zw[i], g.zh[i], P.x, P.y
  g.d, g.src = P:search(g.map[i], seed), i
end

-- Whether the walk from node i to node j may go through the passes: their maps are two zones
-- that both have passes. The caller has the rest of Contract J's rule: one continent (which is
-- one instance map) and one landmass.
local function passable(g, i, j)
  return g.inP[i] and g.inP[j] and g.map[i] ~= g.map[j]
end

-- The least chain through the passes from node i to node j (passable) -> its yards and its last
-- crossing, or nil when no chain joins them.
local function passChain(g, i, j)
  searchFrom(g, i)
  toX, toY, CX, CY = g.px[j], g.py[j], g.cross.cx, g.cross.cy
  local yd, c = g.pass:finish(g.d, g.map[j], tail)
  if c and yd < INF then return yd, c end
  return nil
end

-- Transit node u's row (the transit part keeps it): row[slot[c]] = g.d[c] for each crossing c of
-- its continent, from one search; nil when its zone has no passes or no continent. The walks
-- from u to the stops are read from it (rowChain), with no search per plan.
local function transitRow(g, u)
  local i = g.P + u
  local k = g.cont[i]
  if not (g.inP[i] and k) then return nil end
  searchFrom(g, i)
  local d, cont, slot, row = g.d, g.cross.cont, g.cross.slot, {}
  for c = 1, g.pass.n do
    if cont[c] == k then row[slot[c]] = d[c] end
  end
  return row
end

-- passChain's yards (P:finish's least sum) from node i's transit row instead of a search, or nil.
local function rowChain(g, row, i, j)
  local cross, k = g.cross, g.cont[i]
  local into, cont, slot = cross.into[g.map[j]], cross.cont, cross.slot
  if not into then return nil end
  toX, toY, CX, CY = g.px[j], g.py[j], cross.cx, cross.cy
  local best = INF
  for n = 1, #into do
    local c = into[n]
    if cont[c] == k then
      local v = row[slot[c]] + tail(c)
      if v < best then best = v end
    end
  end
  if best < INF then return best end
  return nil
end

-- The leg on foot from node i to node j -> its yards, whether it is a swim, and the last crossing
-- of its chain through the passes (nil: none crossed, or read from `row`), or nil when no leg
-- joins them (see the cost model above). Between two landmasses, or a landmass and a node with
-- none in the data, there is a leg only when both sides take swims. row (optional): i's transit
-- row, read for the chain instead of a search.
local function onFoot(g, i, j, row)
  local yd = walkYards(g, i, j)
  if not yd then return nil end
  local li, lj = g.land[i], g.land[j]
  if li ~= lj then
    if not (g.swims[i] and g.swims[j]) then return nil end
    if li and lj then return yd, true end
    -- none in the data: one continent, one landmass
  end
  if passable(g, i, j) then
    local through, c
    if row then through = rowChain(g, row, i, j) else through, c = passChain(g, i, j) end
    if through then return through, false, c end
  end
  return yd, false
end

-- The leg on foot from node i to node j -> seconds, INF when none joins them (row: onFoot's).
local function legCost(g, i, j, row)
  local yd, swim = onFoot(g, i, j, row)
  if not yd then return INF end
  if swim then return yd * g.swimRate end
  return yd / g.speed
end

local function zoneName(db, mapID)
  local z = db:zone(mapID)
  return z and z.name
end

-- A turn-in's data name: its own, else its NPC's (kind 1; Data/NPCs.lua: { name, ... }).
local function placeName(db, t)
  if t.name ~= nil or t.kind ~= 1 then return t.name end
  local npc = db:npc(t.id)
  return type(npc) == "table" and npc[1] or nil
end

-- The stops: the completed quests' turn-ins, in ascending quest ID order, one stop per point.
-- An NPC's turn-ins share its point (one stop), unless the NPC moves: a few NPCs and objects
-- take turn-ins in two places, each its own stop. The quests that cannot be stops go to
-- skipped.
local function gatherStops(g, state, factionID, skipped)
  local db, ids = g.db, {}
  for id, entry in pairs(type(state.log) == "table" and state.log or {}) do
    if type(id) == "number" and type(entry) == "table" and entry.complete == true then ids[#ids + 1] = id end
  end
  table.sort(ids)
  local bySpot, S = {}, 0
  for _, id in ipairs(ids) do
    local q = db:quest(id)
    local t = q and q.turnIn
    if not (t and t.mapID ~= nil and type(t.x) == "number" and type(t.y) == "number")
        or not ns.Travel.enterable(db:zone(t.mapID), factionID) then
      skipped[#skipped + 1] = id
    else
      local spot = t.mapID .. ":" .. t.x .. ":" .. t.y
      local stop = bySpot[spot]
      if not stop then
        S = S + 1
        stop = { quests = {}, label = placeName(db, t), npcID = t.kind == 1 and t.id or nil,
          mapID = t.mapID, x = t.x, y = t.y }
        g.stops[S] = stop
        bySpot[spot] = stop
      end
      stop.quests[#stop.quests + 1] = id
    end
  end
  g.S = S
end

-- The transit node at mapID (x, y): one per point (keys: "mapID:x:y" -> index).
local function linkNode(g, keys, mapID, x, y)
  local key = mapID .. ":" .. x .. ":" .. y
  local t = keys[key]
  if t then return t end
  t = g.T + 1
  g.T = t
  keys[key] = t
  setNode(g, g.P + t, mapID, x, y)
  return t
end

-- The links the player may take: kinds with a LINK_S cost (walk links need no step), the
-- player's faction or none, both zones enterable. g.links[n] = { kind, to, from, arrive, cost }
-- (from and arrive are transit indices), in zone ID then link order.
local function addLinks(g, factionID)
  local db, LINK_S, enterable = g.db, ns.Tuning.JOURNEY.LINK_S, ns.Travel.enterable
  local keys = {}
  for _, id in ipairs(db:zoneIDs()) do
    local z = db:zone(id)
    if enterable(z, factionID) then
      for _, l in ipairs(z.links or {}) do
        local cost = LINK_S[l.kind]
        if cost and type(l.x) == "number" and type(l.y) == "number"
            and (l.faction == nil or l.faction == factionID) and enterable(db:zone(l.to), factionID) then
          local a = ns.Travel.arrivalPoint(db, l.to, id, l.kind)
          local from = linkNode(g, keys, id, l.x, l.y)
          local arrive = linkNode(g, keys, a[1], a[2], a[3])
          if from ~= arrive then
            g.links[#g.links + 1] = { kind = l.kind, to = l.to, from = from, arrive = arrive, cost = cost }
          end
        end
      end
    end
  end
end

-- The known flight points in enterable zones of the data, each once (by nodeID), in the
-- given order. g.flight[t] is the record of transit node t.
local function addFlights(g, flights, factionID)
  if type(flights) ~= "table" then return end
  local db, seen = g.db, {}
  for _, f in ipairs(flights) do
    if type(f) == "table" and type(f.x) == "number" and type(f.y) == "number"
        and not (f.nodeID ~= nil and seen[f.nodeID])
        and ns.Travel.enterable(db:zone(f.mapID), factionID) then
      if f.nodeID ~= nil then seen[f.nodeID] = true end
      local t = g.T + 1
      g.T = t
      setNode(g, g.P + t, f.mapID, f.x, f.y)
      g.flight[t] = f
    end
  end
end

---------------------------------------------------------------------------
-- Costs. Flat matrices, row-major: E/EK transit x transit (the cheapest edge and its kind),
-- Pw points x transit (walks from the point), Tw stops x transit (walks from the transit node:
-- a one-way crossing makes a walk differ from its way back), Q points x stops (walks), C points
-- x stops (the costs), pred points x transit and last points x stops (the paths).
---------------------------------------------------------------------------

-- E and EK, and each transit node's row (transitRow: its one search serves its walks in E too).
local function buildTransit(g)
  local T, P = g.T, g.P
  local J = ns.Tuning.JOURNEY
  local E, EK, rows, cont, flight = {}, {}, {}, g.cont, g.flight
  for u = 1, T do
    rows[u] = transitRow(g, u) or false
    local base = (u - 1) * T
    for v = 1, T do
      E[base + v] = u ~= v and legCost(g, P + u, P + v) or INF
      EK[base + v] = 0
    end
  end
  for n, l in ipairs(g.links) do
    local e = (l.from - 1) * T + l.arrive
    if l.cost < E[e] then E[e], EK[e] = l.cost, n end
  end
  for u = 1, T do
    local c = flight[u] and cont[P + u]
    if c then
      local base = (u - 1) * T
      for v = 1, T do
        if v ~= u and flight[v] and cont[P + v] == c then
          local cost = walkYards(g, P + u, P + v) * J.FLIGHT_DETOUR / J.FLIGHT_YDS + J.FLIGHT_OVERHEAD_S
          if cost < E[base + v] then E[base + v], EK[base + v] = cost, FLIGHT end
        end
      end
    end
  end
  g.E, g.EK, g.rows = E, EK, rows
end

-- The per-node arrays (setNode's), copied for the transit nodes.
local NODE_FIELDS = { "map", "x", "y", "zw", "zh", "cont", "px", "py", "land", "swims", "inP" }

-- The graph's static part, kept from the last build (0.9.0 Task 3: Journey.legs runs inside a
-- zone plan): the transit nodes (their per-node values, indexed 1..T), the links, the flight
-- points, their costs E and EK and their rows, for the data, the faction, the speeds, the flight points
-- (the list itself: TravelMemory.flights gives the same list until one is added) and the passes
-- it was built for. One entry: a build with any other of those builds it again. It is read only.
local static = {}

-- g's transit nodes, links, flights and costs E and EK (g.P and g.speed, g.swimRate set): the
-- kept static part when it was built for the same inputs, else built and kept.
local function addTransit(g, factionID, flights)
  local s, P = static, g.P
  if s.db == g.db and s.factionID == factionID and s.speed == g.speed and s.swimRate == g.swimRate
      and s.flights == flights and s.pass == g.pass then
    for _, f in ipairs(NODE_FIELDS) do
      local from, to = s[f], g[f]
      for t = 1, s.T do to[P + t] = from[t] end
    end
    g.T, g.links, g.flight, g.E, g.EK, g.rows = s.T, s.links, s.flight, s.E, s.EK, s.rows
    return
  end
  addLinks(g, factionID)
  addFlights(g, flights, factionID)
  buildTransit(g)
  s = { db = g.db, factionID = factionID, speed = g.speed, swimRate = g.swimRate, flights = flights,
    pass = g.pass, T = g.T, links = g.links, flight = g.flight, E = g.E, EK = g.EK, rows = g.rows }
  for _, f in ipairs(NODE_FIELDS) do
    local from, to = g[f], {}
    for t = 1, g.T do to[t] = from[P + t] end
    s[f] = to
  end
  static = s
end

-- Pw, Q and Tw: the walks from each point (one search of the passes each), then to each stop
-- from each transit node (read from its row: no search).
local function buildPoints(g)
  local T, P, S = g.T, g.P, g.S
  local Pw, Q, Tw = {}, {}, {}
  for k = 1, P do
    local tb = (k - 1) * T
    for t = 1, T do
      Pw[tb + t] = legCost(g, k, P + t)
    end
    local sb = (k - 1) * S
    for j = 1, S do
      Q[sb + j] = k == j and 0 or legCost(g, k, j)
    end
  end
  for t = 1, T do
    for j = 1, S do
      Tw[(j - 1) * T + t] = legCost(g, P + t, j, g.rows[t] or nil)
    end
  end
  g.Pw, g.Q, g.Tw = Pw, Q, Tw
end

-- Dijkstra from point k over the transit nodes (dense: an array scan per step), then each
-- stop's cost from k: C (BIG when nothing leads there) and last (the transit node walked
-- from, 0: walked straight from k). pred holds the transit path (0: walked from k).
local function costsFrom(g, k)
  local T, S = g.T, g.S
  local E, Pw, Tw, Q, C, pred, last, dist, done = g.E, g.Pw, g.Tw, g.Q, g.C, g.pred, g.last, g.dist, g.done
  local kb = (k - 1) * T
  for t = 1, T do
    dist[t], done[t], pred[kb + t] = Pw[kb + t], false, 0
  end
  for _ = 1, T do
    local u, du = 0, INF
    for t = 1, T do
      if not done[t] and dist[t] < du then u, du = t, dist[t] end
    end
    if u == 0 then break end
    done[u] = true
    local ub = (u - 1) * T
    for v = 1, T do
      if not done[v] then
        local d = du + E[ub + v]
        if d < dist[v] then dist[v], pred[kb + v] = d, u end
      end
    end
  end
  local sb = (k - 1) * S
  for j = 1, S do
    local best, via = Q[sb + j], 0
    local jb = (j - 1) * T
    for t = 1, T do
      local d = dist[t] + Tw[jb + t]
      if d < best then best, via = d, t end
    end
    C[sb + j] = best < BIG and best or BIG
    last[sb + j] = via
  end
end

---------------------------------------------------------------------------
-- The order: the open path start -> order[lo] -> ... -> order[hi] over stop indices.
---------------------------------------------------------------------------

local function pathCost(g, start, order, lo, hi)
  local C, S = g.C, g.S
  local total, prev = 0, start
  for k = lo, hi do
    local s = order[k]
    total = total + C[(prev - 1) * S + s]
    prev = s
  end
  return total
end

-- order[1..n] = the stops cand[1..n], each the cheapest from the one before (from start
-- first); a tie goes to the stop earlier in cand.
local function nearest(g, start, cand, n, order)
  local C, S, used = g.C, g.S, g.used
  for m = 1, n do used[cand[m]] = false end
  local cur = start
  for k = 1, n do
    local best, pick = INF, nil
    local base = (cur - 1) * S
    for m = 1, n do
      local s = cand[m]
      if not used[s] then
        local c = C[base + s]
        if c < best then best, pick = c, s end
      end
    end
    used[pick] = true
    order[k] = pick
    cur = pick
  end
end

local function reverse(order, i, j)
  while i < j do
    order[i], order[j] = order[j], order[i]
    i, j = i + 1, j - 1
  end
end

-- fwd[k] / bwd[k]: the cost of order[lo..k] walked forwards / backwards.
local function prefix(C, S, order, lo, hi, fwd, bwd)
  fwd[lo], bwd[lo] = 0, 0
  for k = lo + 1, hi do
    local a, b = order[k - 1], order[k]
    fwd[k] = fwd[k - 1] + C[(a - 1) * S + b]
    bwd[k] = bwd[k - 1] + C[(b - 1) * S + a]
  end
end

-- 2-opt over the open path from start (fixed) through order[lo..hi] (the end is free):
-- reverses order[i..j] while that shortens the path, a reversed run priced backwards from the
-- prefix sums in O(1) a move. At most MAX_2OPT_MOVES moves are evaluated.
local function twoOpt(g, start, order, lo, hi)
  if hi - lo < 1 then return end
  local C, S, fwd, bwd = g.C, g.S, g.fwd, g.bwd
  local budget = ns.Tuning.JOURNEY.MAX_2OPT_MOVES
  prefix(C, S, order, lo, hi, fwd, bwd)
  local improved = true
  while improved and budget > 0 do
    improved = false
    for i = lo, hi - 1 do
      local j = i + 1
      while j <= hi and budget > 0 do
        budget = budget - 1
        local pb = ((i == lo) and start - 1 or order[i - 1] - 1) * S
        local oi, oj = order[i], order[j]
        local old = C[pb + oi] + fwd[j] - fwd[i]
        local new = C[pb + oj] + bwd[j] - bwd[i]
        if j < hi then
          local nx = order[j + 1]
          old = old + C[(oj - 1) * S + nx]
          new = new + C[(oi - 1) * S + nx]
        end
        if new < old - EPS then
          reverse(order, i, j)
          prefix(C, S, order, lo, hi, fwd, bwd)
          improved = true
          j = i + 1
        else
          j = j + 1
        end
      end
      if budget <= 0 then break end
    end
  end
end

-- The stops before the stone at order[at] that the walk up to it cannot reach (a BIG leg: only
-- the bind spot leads there) move to just after it, in their order. -> the stone's new place.
local function afterStone(g, order, at)
  local C, S, moved = g.C, g.S, g.moved
  local kept, m, prev = 0, 0, g.PLAYER
  for k = 1, at - 1 do
    local s = order[k]
    if C[(prev - 1) * S + s] < BIG then
      kept = kept + 1
      order[kept] = s
      prev = s
    else
      m = m + 1
      moved[m] = s
    end
  end
  for i = 1, m do order[kept + i] = moved[i] end
  return kept + 1
end

-- The Hearthstone's place in order[1..n] -> the position of the stop it comes before (1: the
-- first leg), or nil when no place saves HEARTH_MIN_GAIN_S. As the first leg the order is
-- searched again from the bind spot (2-opt from today's order and from a nearest-neighbour
-- one); before a later leg i the stops before it are shortened again from the player, any of
-- them still out of reach moves after the stone, and the ones after it are shortened from the
-- bind spot. order is changed only when the Hearthstone is used.
local function placeHearth(g, order, cand, n)
  local J = ns.Tuning.JOURNEY
  local C, S, BIND = g.C, g.S, g.BIND
  local base = pathCost(g, g.PLAYER, order, 1, n)
  local a, b = {}, {}
  for k = 1, n do a[k] = order[k] end
  twoOpt(g, BIND, a, 1, n)
  nearest(g, BIND, cand, n, b)
  twoOpt(g, BIND, b, 1, n)
  local best, bestCost = a, pathCost(g, BIND, a, 1, n)
  local bCost = pathCost(g, BIND, b, 1, n)
  if bCost < bestCost - EPS then best, bestCost = b, bCost end
  local bestSave, at = base - (J.HEARTH_S + bestCost), 1
  local bb = (BIND - 1) * S
  for i = 2, n do
    local s = order[i]
    local save = C[(order[i - 1] - 1) * S + s] - (J.HEARTH_S + C[bb + s])
    if save > bestSave + EPS then bestSave, at = save, i end
  end
  if bestSave < J.HEARTH_MIN_GAIN_S then return nil end
  if at == 1 then
    for k = 1, n do order[k] = best[k] end
  else
    twoOpt(g, g.PLAYER, order, 1, at - 1)
    at = afterStone(g, order, at)
    twoOpt(g, BIND, order, at, n)
  end
  return at
end

---------------------------------------------------------------------------
-- Steps.
---------------------------------------------------------------------------

local function pointOf(g, i)
  return { mapID = g.map[i], x = g.x[i], y = g.y[i] }
end

-- Adds the crossings of the last search's chain to crossing c to the walk since the last step
-- (g.via, in walking order).
local function addVia(g, c)
  local out = g.pass:chain(c, g.chainOut)
  local via = g.via or {}
  for k = 1, out.n do via[#via + 1] = out[k] end
  g.via = via
end

-- The crossings of the walk since the last step, for the step made now (nil: none), and a new walk.
local function takeVia(g)
  local via = g.via
  g.via = nil
  return via
end

-- The ride from transit node u to v (a link or a flight), after `seconds` of walking to u.
local function rideStep(g, u, v, kind, seconds)
  local from, to = g.P + u, g.P + v
  local step = { mapID = g.map[from], x = g.x[from], y = g.y[from], seconds = seconds, arrive = pointOf(g, to),
    via = takeVia(g) }
  if kind == FLIGHT then
    step.kind, step.to = "flight", g.map[to]
    step.label = g.flight[v].name or zoneName(g.db, g.map[to])
    step.departure = g.flight[u].name or zoneName(g.db, g.map[from])
  else
    local l = g.links[kind]
    step.kind, step.to, step.label = l.kind, l.to, zoneName(g.db, l.to)
  end
  return step
end

-- The leg on foot from node i to node j costing `cost`, after `walked` seconds on foot: a walk
-- adds to the walk (and its crossings to g.via), a swim is a step of its own, at its own time (the
-- effort only steers). -> the walk since the last step, and the seconds the step took (0 without one).
local function footLeg(g, steps, i, j, cost, walked)
  local yd, swim, c = onFoot(g, i, j)
  if not swim then
    if c then addVia(g, c) end
    return walked + cost, 0
  end
  local seconds = walked + yd / g.swim
  steps[#steps + 1] = { kind = "swim", mapID = g.map[i], x = g.x[i], y = g.y[i], to = g.map[j],
    label = zoneName(g.db, g.map[j]), seconds = seconds, arrive = pointOf(g, j), via = takeVia(g) }
  return 0, seconds
end

-- Appends the way from point k to stop j: a step per ride and per swim on it. -> the seconds of
-- the steps appended (C's cost, a swim at its own time), and the walk after the last of them (its
-- crossings left in g.via).
local function addTravel(g, steps, k, j)
  local T, S, P = g.T, g.S, g.P
  local E, EK, Pw, pred, chain = g.E, g.EK, g.Pw, g.pred, g.chain
  local kb = (k - 1) * T
  local m, t = 0, g.last[(k - 1) * S + j]
  while t ~= 0 do
    m = m + 1
    chain[m] = t
    t = pred[kb + t]
  end
  local walked, total, prev, took = 0, 0, 0, 0
  for idx = m, 1, -1 do
    local u = chain[idx]
    if prev == 0 then
      walked, took = footLeg(g, steps, k, P + u, Pw[kb + u], walked)
    else
      local e = (prev - 1) * T + u
      local kind = EK[e]
      if kind == 0 then
        walked, took = footLeg(g, steps, P + prev, P + u, E[e], walked)
      else
        local step = rideStep(g, prev, u, kind, walked + E[e])
        steps[#steps + 1] = step
        walked, took = 0, step.seconds
      end
    end
    total = total + took
    prev = u
  end
  if prev == 0 then
    walked, took = footLeg(g, steps, k, j, g.Q[(k - 1) * S + j], walked)
  else
    walked, took = footLeg(g, steps, P + prev, j, g.Tw[(j - 1) * T + prev], walked)
  end
  return total + took, walked
end

-- Appends the leg from point k to stop j: its rides and swims (addTravel), then the turn-in.
-- -> the leg's seconds, summed step by step.
local function addLeg(g, steps, k, j)
  local total, walked = addTravel(g, steps, k, j)
  local stop = g.stops[j]
  steps[#steps + 1] = { kind = "turnin", mapID = stop.mapID, x = stop.x, y = stop.y, label = stop.label,
    quests = stop.quests, npcID = stop.npcID, seconds = walked, via = takeVia(g) }
  return total + walked
end

-- Appends the Hearthstone, used at point prev. -> the bind spot's point, where it lands.
local function addHearth(g, steps, prev)
  local bind, hearth = g.BIND, g.hearth
  steps[#steps + 1] = { kind = "hearth", mapID = g.map[prev], x = g.x[prev], y = g.y[prev], to = g.map[bind],
    label = type(hearth.name) == "string" and hearth.name or zoneName(g.db, g.map[bind]),
    seconds = ns.Tuning.JOURNEY.HEARTH_S, arrive = pointOf(g, bind) }
  return bind
end

---------------------------------------------------------------------------
-- The plan.
---------------------------------------------------------------------------

-- nil, "nothing" and the quests left to the player, ascending.
local function nothing(skipped)
  table.sort(skipped)
  return nil, "nothing", skipped
end

-- A plan's graph g, with the passes now (g.pass, nil without them; g.cross their crossings'
-- places).
local function newGraph(db)
  local pass = passesNow()
  return {
    db = db, map = {}, x = {}, y = {}, zw = {}, zh = {}, cont = {}, px = {}, py = {}, land = {}, swims = {},
    inP = {}, stops = {}, links = {}, flight = {}, T = 0,
    pass = pass, cross = pass and crossingsOn(db, pass), chainOut = {},
  }
end

-- Whether (mapID, x, y) is a point of the data.
local function known(db, mapID, x, y)
  return mapID ~= nil and db:zone(mapID) ~= nil and type(x) == "number" and type(y) == "number"
end

-- The graph's points (its stops g.stops[1..g.S], then the player at mapID (x, y), then the bind
-- spot when the data knows its map), its transit nodes and every cost from each point (the cost
-- model above). Sets g.PLAYER, g.BIND (nil without the bind spot), g.P and g.hearth.
local function build(g, mapID, x, y, opts, factionID)
  local db, J = g.db, ns.Tuning.JOURNEY
  local speed, swim = opts.speed, opts.swim
  if type(speed) ~= "number" or not (speed > 0) or speed == INF then speed = J.WALK_YDS end
  if type(swim) ~= "number" or not (swim > 0) or swim == INF then swim = J.SWIM_YDS end
  g.speed, g.swim, g.swimRate = speed, swim, J.SWIM_EFFORT / swim

  local S = g.S
  for j = 1, S do
    local s = g.stops[j]
    setNode(g, j, s.mapID, s.x, s.y)
  end
  local PLAYER = S + 1
  setNode(g, PLAYER, mapID, x, y)
  local P = PLAYER
  local hearth = type(opts.hearth) == "table" and opts.hearth or nil
  if hearth and type(hearth.point) == "table" then
    local m, hx, hy = ns.Geo.unpackPoint(hearth.point)
    if known(db, m, hx, hy) then
      P = P + 1
      g.BIND = P
      setNode(g, P, m, hx, hy)
    end
  end
  g.P, g.PLAYER, g.hearth = P, PLAYER, hearth

  addTransit(g, factionID, opts.flights)
  buildPoints(g)
  g.C, g.pred, g.last, g.dist, g.done = {}, {}, {}, {}, {}
  for k = 1, P do costsFrom(g, k) end
  g.used, g.fwd, g.bwd, g.chain, g.moved = {}, {}, {}, {}, {}
end

-- The plan's graph and the stops it orders: g (build's), the candidates cand[1..n] (the stops some
-- way leads to, from the player or, with the stone, from the bind spot; ascending) and skipped (the
-- quests left to the player so far). -> g, cand, n, skipped | nil, reason, skipped
local function prepare(db, state, opts)
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  local g = newGraph(db)
  local skipped = {}
  gatherStops(g, state, factionID, skipped)
  local S = g.S
  if S == 0 then return nothing(skipped) end
  if not known(db, state.mapID, state.x, state.y) then return nil, "nowhere" end
  build(g, state.mapID, state.x, state.y, opts, factionID)

  -- Stops nothing leads to, from the player or (with the stone) from the bind spot, are left
  -- to the player.
  local C, cand, n = g.C, {}, 0
  local pb, bb = (g.PLAYER - 1) * S, g.BIND and (g.BIND - 1) * S
  for j = 1, S do
    if C[pb + j] < BIG or (bb and C[bb + j] < BIG) then
      n = n + 1
      cand[n] = j
    else
      for _, id in ipairs(g.stops[j].quests) do skipped[#skipped + 1] = id end
    end
  end
  if n == 0 then return nothing(skipped) end
  return g, cand, n, skipped
end

-- The plan of order[1..n] with the Hearthstone before order[at] (nil: not used), the quests in
-- `skipped` left to the player (the list is not changed).
local function emit(g, order, n, at, skipped)
  local J, C, S = ns.Tuning.JOURNEY, g.C, g.S
  local left = {}
  for i = 1, #skipped do left[i] = skipped[i] end
  -- a sliced plan's job emits frames later, after other code may have searched the passes
  g.src, g.via = nil, nil
  local steps, total, prev, turnins = {}, 0, g.PLAYER, 0
  for k = 1, n do
    local j = order[k]
    if k == at then
      prev = addHearth(g, steps, prev)
      total = total + J.HEARTH_S
    end
    -- A leg the order could not make finite (a one-way link with no way back): left out.
    if C[(prev - 1) * S + j] < BIG then
      total = total + addLeg(g, steps, prev, j)
      turnins = turnins + 1
      prev = j
    else
      for _, id in ipairs(g.stops[j].quests) do left[#left + 1] = id end
    end
  end
  if turnins == 0 then return nothing(left) end
  table.sort(left)
  return { steps = steps, seconds = total, skipped = left }
end

function Journey.plan(db, state, opts, sliced)
  opts = opts or {}
  local g, cand, n, skipped = prepare(db, state, opts)
  if not g then return nil, cand, n end
  -- today's order (0.7.0), then the fastest one (Engine/JourneyOrder.lua) from it
  local order = {}
  nearest(g, g.PLAYER, cand, n, order)
  twoOpt(g, g.PLAYER, order, 1, n)
  local at = g.BIND and placeHearth(g, order, cand, n)
  -- a /reload after an update that added Engine/JourneyOrder.lua does not load it (a new TOC file
  -- needs a client restart): today's order then, sliced or not, without a job
  if not ns.JourneyOrder then return emit(g, order, n, at, skipped) end
  local search = ns.JourneyOrder.job({ C = g.C, S = g.S, start = g.PLAYER, bind = g.BIND,
    order = order, n = n, at = at }, opts, sliced)
  if not sliced then
    search.run()
    return emit(g, search.order, n, search.at, skipped)
  end
  local plan, reason, left = emit(g, order, n, at, skipped)
  if not plan then return nil, reason, left end
  local job = { stats = search.stats, done = false }
  job.run = function()
    if job.done then return true end
    if not search.run() then return false end
    job.done = true
    job.result = search.better and emit(g, search.order, n, search.at, skipped) or plan
    return true
  end
  plan.job = job
  return plan
end

-- The plan's graph before its order (tools/journey-eval.lua and the specs price orders with it):
-- -> g, cand, n | nil, reason, skipped, as Journey.plan's. Read only: g.stops (the stops, by
-- index), g.S, g.C (row-major points x stops: C[(k - 1) * g.S + j] is the cost from point k to stop
-- j; BIG when nothing leads there), g.PLAYER and g.BIND (their point indices; BIND nil without the
-- stone); cand[1..n] the stops it orders.
function Journey.graph(db, state, opts)
  local g, cand, n = prepare(db, state, opts or {})
  if not g then return nil, cand, n end
  return g, cand, n
end

function Journey.legs(db, state, from, to, opts)
  opts = opts or {}
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  local fm, fx, fy = ns.Geo.unpackPoint(from)
  local tm, tx, ty = ns.Geo.unpackPoint(to)
  if not (known(db, fm, fx, fy) and known(db, tm, tx, ty) and ns.Travel.enterable(db:zone(tm), factionID)) then
    return nil, "nowhere"
  end
  local g = newGraph(db)
  g.stops[1], g.S = { mapID = tm, x = tx, y = ty }, 1
  build(g, fm, fx, fy, opts, factionID)
  -- the one stop: its cost from point k is C[k]
  local C, prev = g.C, g.PLAYER
  if not (C[prev] < BIG or (g.BIND and C[g.BIND] < BIG)) then return nil, "unreachable" end
  local steps, order, seconds = {}, { 1 }, 0
  if g.BIND and placeHearth(g, order, order, 1) then
    prev = addHearth(g, steps, prev)
    seconds = steps[1].seconds
  end
  local rides, walk = addTravel(g, steps, prev, 1)
  return steps, seconds + rides + walk
end

function Journey.walkVia(db, from, to)
  local fm, fx, fy = ns.Geo.unpackPoint(from)
  local tm, tx, ty = ns.Geo.unpackPoint(to)
  if not (known(db, fm, fx, fy) and known(db, tm, tx, ty)) then return nil end
  local g = newGraph(db)
  setNode(g, 1, fm, fx, fy)
  setNode(g, 2, tm, tx, ty)
  local yd, _, c = onFoot(g, 1, 2)
  if c then addVia(g, c) end
  return yd, g.via
end

local spot = {} -- the player's spot for a distance, reused

function Journey.landed(db, s, mapID, x, y, taxi, inTo)
  if s.kind == "turnin" then return false end
  if mapID == s.to and s.to ~= s.mapID and not taxi and not inTo then return true end
  if type(s.arrive) ~= "table" or x == nil or y == nil then return false end
  spot.mapID, spot.x, spot.y = mapID, x, y
  local yards = ns.Geo.distance(db, spot, s.arrive)
  return type(yards) == "number" and yards <= ns.Tuning.JOURNEY.ARRIVE_YDS
end
