local _, ns = ...

-- A plan's legs (0.9.0 Task 3, split out of Core/Plan.lua): away from its zone a plan leads there first,
-- by the rides the Turn-in route would take from where the player stands (Journey.legs). This
-- file makes them (set), follows them as the player lands and boards (follow), tells whether the
-- player has left their way (offPath) and goes on with them at a resume. They read the client's
-- clock and the taxi; the plan, the state and the data come in as arguments.
local Legs = {}
if not ns.PlanRules then return end
ns.PlanLegs = Legs

local Advisor = ns.Advisor
local scan = ns.PlanRules.scan

local onTaxi = ns.Util.onTaxi

-- The client's clock in seconds (GetTime), or nil without a readable one.
local function clock() return ns.Util.readableNumber(ns.Util.call(GetTime)) end

-- The plan's legs from where the player stands in `state` to `step` (its current step), with
-- what the character knows of travel (TravelMemory.opts): {} for a walk, nil in the zone or
-- without a way there. A planner that breaks is reported, and the plan has none.
local function setLegs(plan, state, db, step)
  plan.legs, plan.leg, plan.legFrom, plan.inTo, plan.boarded = nil, 1, state.mapID, false, nil
  plan.refs.legsFor, plan.hopFor = state, nil
  if not step or state.mapID == plan.mapID then return end
  plan.legSpot = { mapID = state.mapID, x = state.x, y = state.y }
  local TM = ns.TravelMemory
  local opts = type(TM) == "table" and ns.Util.call(TM.opts, db) or nil
  local legs = ns.Util.safe(ns.Journey.legs, db, state, state, step, opts)
  if type(legs) ~= "table" then return end
  plan.legs, plan.inTo = legs, legs[1] ~= nil and legs[1].to == state.mapID
end

-- In the plan's zone (1.7.0, the owner: flying can beat walking through the whole zone): when the
-- way from where the player stands to `step` (the plan's current step, once per step) is faster by
-- flight (Journey.legs with the known flight points and the player's speed, no Hearthstone), its
-- flights are the plan's legs, shown and followed as the legs from away are ("Go to the flight
-- master in ..., fly to ..."); a way with any other ride, or on foot, gives none.
local function hopLegs(plan, state, db, step)
  if plan.hopFor ~= step then
    plan.hopFor = step
    plan.legs, plan.leg, plan.boarded = nil, 1, nil
    local TM = ns.TravelMemory
    local opts = type(TM) == "table" and ns.Util.call(TM.opts, db) or nil
    if step and type(opts) == "table" and type(opts.flights) == "table" and opts.flights[2] then
      opts.hearth = nil
      local legs = ns.Util.safe(ns.Journey.legs, db, state, state, step, opts)
      local flying = type(legs) == "table" and legs[1] ~= nil
      for i = 1, flying and #legs or 0 do
        if legs[i].kind ~= "flight" then flying = false end
      end
      if flying then
        plan.legs, plan.legFrom, plan.inTo = legs, state.mapID, legs[1].to == state.mapID
        plan.legSpot = { mapID = state.mapID, x = state.x, y = state.y }
      end
    end
  end
  if plan.legs then
    Legs.follow(plan, state, db)
    -- landed from the last one: the step is the target again
    if not plan.legs[plan.leg] then plan.legs = nil end
  end
end

-- The rides the player boards at their start (offPath: riding one is on the way). A
-- flight is on the taxi, and the Hearthstone is used where the player stands.
local BOARDED = { boat = true, zeppelin = true, tram = true, portal = true, swim = true }

-- Marks done the legs the player has landed from in `state` (Journey.landed: the Turn-in
-- journey's rule; inTo: they stood in the current leg's `to` since it became current) and a flight
-- they are on the taxi of (1.3.0), and the
-- current ride boarded once they stand at its start (within Tuning.JOURNEY.BOARD_YDS: the guide
-- asks for a result when its waypoint there is reached).
local function followLegs(plan, state, db)
  local legs = plan.legs
  local leg = legs and legs[plan.leg]
  if not leg then return end
  local zone = state.mapID
  if zone ~= leg.to then plan.inTo = false end
  local taxi = onTaxi()
  -- On the taxi the current flight is taken (1.3.0, the owner): the guide points at the next point
  -- from the air, not at the town flown from.
  if taxi and leg and leg.kind == "flight" then
    plan.leg = plan.leg + 1
    leg = legs[plan.leg]
    plan.inTo = leg ~= nil and leg.to == zone
  end
  while leg and ns.Journey.landed(db, leg, zone, state.x, state.y, taxi, plan.inTo) do
    plan.leg = plan.leg + 1
    leg = legs[plan.leg]
    plan.inTo = leg ~= nil and leg.to == zone
  end
  if leg and BOARDED[leg.kind] and plan.boarded ~= plan.leg then
    local yards = ns.Geo.distance(db, state, leg)
    if yards and yards <= ns.Tuning.JOURNEY.BOARD_YDS then
      plan.boarded, plan.boardedAt = plan.leg, clock()
    end
  end
end

-- Whether point p is off the straight way from `from` to `to`: the detour through it is more than
-- Tuning.ROUTE_OFF_YD, or ROUTE_LEG_OFF_SHARE of the way's length (a walk between rides bends with
-- its roads). nil when the yards are not known (across continents, a zone without one).
local function offLine(db, from, to, p)
  local distance = ns.Geo.distance
  local toP, fromTo, fromP = distance(db, p, to), distance(db, from, to), distance(db, from, p)
  if not (toP and fromTo and fromP) then return nil end
  local T = ns.Tuning
  return fromP + toP - fromTo > math.max(T.ROUTE_OFF_YD, T.ROUTE_LEG_OFF_SHARE * fromTo)
end

-- Whether the player rides the current leg `cur` (leg i), boarded at its start (followLegs): its
-- known route, from its departure to where it lands. -> true, false (off the ride), or nil (no
-- ride under way: the way's own rule).
--   * Between two points the data places on one continent (the tram, a portal, a boat or a
--     zeppelin within a continent, a swim), the player rides it while within the corridor of
--     its dock-to-dock line (offLine), and is off it outside.
--   * Across continents, or from a zone without one (Riverglades), the data has no line: the
--     ride is known by its time. For twice Tuning.JOURNEY.LINK_S of its kind after boarding (the
--     route's own ride, its wait included) wherever the player is seen they ride it (the sea, the
--     coast of the departure zone, a zone flown over); after that the way's rule applies again,
--     so a player back on land in the departure zone, away from the dock, is off the way. Without
--     a clock it is ridden until it lands.
local function riding(plan, state, db, cur, i)
  if plan.boarded ~= i then return nil end
  local off = offLine(db, cur, cur.arrive, state)
  if off ~= nil then return not off end
  local t, at = clock(), plan.boardedAt
  local limit = 2 * (ns.Tuning.JOURNEY.LINK_S[cur.kind] or tonumber(cur.seconds) or 0)
  if not (t and at) or t - at <= limit then return true end
  return nil
end

-- Away from the zone, off the way to it, in a zone of the data and never in the air (a flight
-- crosses zones off the way). Without a way there: in another zone than where it was planned.
-- With one (its legs, {} for a walk), the way runs from the last leg's landing (where they were
-- planned before the first) to the next leg's start (with none left, `step`, the plan's step):
--   * the Hearthstone is used where the player stands: off in a zone that is neither its own nor
--     where it lands;
--   * a ride under way (riding) is on its own known route: off only when the player has left it;
--   * else off the way's straight line (offLine), when the yards are known; across continents, in
--     a zone that is none of the current leg's start and end, the next leg's start and where the
--     last leg landed (the Turn-in journey's rule).
local function offPath(plan, state, db, step)
  local zone = state.mapID
  if zone == nil or zone == plan.mapID or db:zone(zone) == nil or onTaxi() then return false end
  local legs = plan.legs
  if not legs then return zone ~= plan.legFrom end
  local i = plan.leg or 1
  local cur, nxt, before = legs[i], legs[i + 1], legs[i - 1]
  if cur and cur.kind == "hearth" then return zone ~= cur.mapID and zone ~= cur.to end
  local ride = cur and riding(plan, state, db, cur, i)
  if ride ~= nil then return not ride end
  local off = offLine(db, before and before.arrive or plan.legSpot, cur or step, state)
  if off ~= nil then return off end
  if cur and (zone == cur.mapID or zone == cur.to) then return false end
  if nxt and zone == nxt.mapID then return false end
  if before then return zone ~= before.to end
  return zone ~= plan.legFrom
end

-- At a resume, whether the player already rides the plan's current leg though no result saw them
-- at its dock (the guide was paused or off on the way there): on its known route past the dock.
--   * Within one continent: inside the dock-to-dock corridor (offLine) and nearer to where it
--     lands than the dock is.
--   * Across continents (the data has no line there, nor water): on a map the data does not know
--     (the sea; no zone's land), or past the dock on the way into it (the way from the last landing,
--     or from where the legs were planned, goes on over the dock: a coastal dock's water side).
local function onRide(plan, state, db)
  local cur = plan.legs[plan.leg]
  if not (cur and BOARDED[cur.kind]) or plan.boarded == plan.leg then return false end
  if db:zone(state.mapID) == nil then return true end
  local off = offLine(db, cur, cur.arrive, state)
  if off ~= nil then
    local left, all = ns.Geo.distance(db, state, cur.arrive), ns.Geo.distance(db, cur, cur.arrive)
    return not off and left ~= nil and all ~= nil and left < all
  end
  local before = plan.legs[plan.leg - 1]
  return offLine(db, before and before.arrive or plan.legSpot, state, cur) == false
end

-- The guide resumed following the route (a pause, a Turn-in route, turned on): the plan's legs go
-- on from where the player stands, the trip kept. Already on its current ride, that ride is
-- boarded now (onRide); else its legs are made again from here, unless this result made them
-- already, or the player is on a ride boarded at its dock or at sea (no known map to plan from).
local function resumeLegs(plan, state, db)
  if onRide(plan, state, db) then
    plan.boarded, plan.boardedAt, plan.strikes = plan.leg, clock(), 0
    return
  end
  if plan.refs.legsFor == state or plan.boarded == plan.leg or db:zone(state.mapID) == nil then return end
  local current = scan(plan, state, db)
  setLegs(plan, state, db, current and plan.steps[current])
  plan.strikes = 0
end

-- The plan's i-th leg left (1, the default: the current one), or nil (0.9.0 Task 3).
function Advisor.leg(plan, i)
  local legs = type(plan) == "table" and plan.legs
  return legs and legs[plan.leg + (i or 1) - 1] or nil
end

-- Whether the player rides the plan's current leg (boarded at its start): the guide points ahead,
-- at where it lands.
function Advisor.boarded(plan)
  return type(plan) == "table" and plan.legs ~= nil and plan.boarded ~= nil and plan.boarded == plan.leg
end

Legs.set, Legs.follow, Legs.offPath, Legs.resume, Legs.hop = setLegs, followLegs, offPath, resumeLegs, hopLegs
