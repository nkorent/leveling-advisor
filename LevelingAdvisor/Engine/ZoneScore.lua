local _, ns = ...

-- Ranks up to MAX_ZONES zones by XP value minus travel cost. Only quests the
-- engine recommends count (Candidates.recommendable: yellow and green quests,
-- plus turn-ins), each weighted by its colour (Tuning.FIT_WEIGHT). The value also counts what
-- the zone's quests would lose if left for later (green before grey, 0.9.0): its expiring value,
-- each quest's XP times the share it loses at the player's next level (XP.loss), at
-- Tuning.ZONE_GREEN_URGENCY, only while no zone is pinned. The player's zone stays pinned first
-- while it has Tuning.HERE_MIN_QUESTS quests: the evaluation found leaving it for expiring greens
-- elsewhere does not pay, and that the zones after it, reached levels later, are not better
-- ordered by what they lose at the next level now (0.9.0 Task 2 report). While the player travels
-- to a zone the guide leads them to (state.travelTo, 0.9.0 Task 3), that zone holds the pin in
-- place of the player's own when it has quests to rank: a zone the trip passes through does not
-- take it over, and the player's zone is no "finish before you leave" then.
local ZoneScore = {}
ns.ZoneScore = ZoneScore

-- The text: ns.L and ns.Locale, read when the text is made (Core/Locale.lua; on a load
-- without it, Core/Util.lua's English fallback, which loads after the engine).

local function countable(c)
  return ns.Candidates.recommendable(c) and not c.quest.dungeonQuest
end

local function usableZone(z, factionID)
  if not (z and z.live) then return false end
  if z.kind ~= nil then return false end    -- cities and battlegrounds are not leveling zones
  return not ns.Eligibility.otherFaction(z.faction, factionID)
end

-- What the trip to `point` costs a zone's score: Travel's cost in XP, at Tuning.ZONE_TRAVEL_WEIGHT.
local function tripCost(db, reach, state, point)
  return ns.Travel.costTo(db, reach, state, point) * ns.Tuning.ZONE_TRAVEL_WEIGHT
end

-- A city the player can hand quests in at (1.8.0): their own faction's, or a neutral one.
local function ownCity(z, factionID)
  return z ~= nil and z.live and z.kind == "city" and not ns.Eligibility.otherFaction(z.faction, factionID)
end

-- Where a counted quest is done next (1.8.0): the point the zone route acts on it at (Route's
-- entries): a finished quest's turn-in, a quest to take's giver, a quest in progress's first
-- objective point not done yet. nil with no such point in a zone of the data: the quest counts in
-- its own zone (data field 8).
local function nextPoint(db, state, c)
  local q = c.quest
  local p
  if c.status == "complete" then
    p = q.turnIn or q.giver
  elseif c.status == "eligible" then
    p = q.giver
  else
    for _, point in ipairs(q.points or {}) do
      local o = point.objective
      if not ns.Eligibility.objectiveDone(state, q.id, type(o) == "table" and o.index or nil) then
        p = point
        break
      end
    end
  end
  if p and p.mapID and p.x and p.y and db:zone(p.mapID) then return p end
  return nil
end

-- What handing in quest q unlocks (1.8.0): the XP of the quests that wait only for it and that the
-- player would be recommended once it is done (level fit, not skipped), each at its fit's weight.
-- One link of the chain: what those unlock in turn is not counted.
local function unlocks(db, state, q)
  local U = ns.Unlock
  if not (U and U.followers) then return 0 end
  local eliteOff = state.settings and state.settings.elite == false
  local sum, after = 0, nil
  for _, id in ipairs(U.followers(db, q.id)) do
    local f = db:quest(id)
    if f and not f.dungeonQuest and not (eliteOff and ns.Candidates.isGroupQuest(f))
        and not ns.Candidates.skipped(db, f) and ns.Eligibility.check(db, f, state) == nil then
      if not after then
        after = {}
        for k, v in pairs(state) do after[k] = v end
        after.completed = setmetatable({ [q.id] = true }, { __index = state.completed or {} })
      end
      local fit = ns.Candidates.fitOf(f, state)
      if ns.Eligibility.check(db, f, after) == "eligible" and ns.Candidates.fitsQuest(fit, f) then
        sum = sum + (ns.XP.estimate(f, state.level, state.recordedXP) or 0) * (ns.Tuning.FIT_WEIGHT[fit] or 1)
      end
    end
  end
  return sum
end

-- The reason that names a link. The pipeline labels a walk link "walk <direction>" and
-- a transport "<kind> to <zone name>"; those read as whole keys, the zone name in its
-- slot. Any other label (curated text) is shown as it is.
local function walkReason(direction)
  if direction == "north" then return ns.L["Next zone — walk north"] end
  if direction == "south" then return ns.L["Next zone — walk south"] end
  if direction == "east" then return ns.L["Next zone — walk east"] end
  if direction == "west" then return ns.L["Next zone — walk west"] end
  return nil
end

-- "Alternative — boat to <zone>" for a transport kind, nil for another kind. The book
-- calls it again with the zone's name in the client's language (UI/Model.lua).
function ZoneScore.transportReason(kind, name)
  if kind == "boat" then return ns.Locale.format("Alternative — boat to %s", name) end
  if kind == "zeppelin" then return ns.Locale.format("Alternative — zeppelin to %s", name) end
  if kind == "tram" then return ns.Locale.format("Alternative — tram to %s", name) end
  if kind == "portal" then return ns.Locale.format("Alternative — portal to %s", name) end
  if kind == "flight" then return ns.Locale.format("Alternative — flight to %s", name) end
  return nil
end

-- A ranked zone's reason with the zone called `name` (the client's name for it, which
-- the book and the chat summary show): a transport to the zone names it so.
function ZoneScore.reasonNamed(z, name)
  if z.reasonVia and name ~= z.name then return ZoneScore.transportReason(z.reasonVia, name) or z.reason end
  return z.reason
end

-- The reason, and for a transport to the reason's zone its kind (the reason's `via`).
local function linkReason(db, l)
  if l.kind == "walk" then
    local direction = type(l.label) == "string" and l.label:match("^walk (%a+)$")
    return walkReason(direction) or ns.Locale.format("Next zone — %s", l.label)
  end
  local to = db:zone(l.to)
  local name = type(to) == "table" and to.name
  if name and l.label == l.kind .. " to " .. name then
    local text = ZoneScore.transportReason(l.kind, name)
    if text then return text, l.kind end
  end
  return ns.Locale.format("Alternative — %s", l.label)
end

-- green: how many of the zone's counted quests are eligible green ones (not logged); total: all of them.
-- Returns the reason and, for a transport to the zone, its kind (linkReason).
local function reasonFor(db, state, zone, isHere, green, total, errand)
  if isHere then return ns.L["You are here — finish before you leave"] end
  if errand then return ns.Locale.plural(total, "On your way — %d quests to turn in or pick up") end
  if green * 2 > total then
    return ns.Locale.plural(green, "Catch up — %d quests you skipped at your level")
  end
  local here = state.mapID and db:zone(state.mapID)
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  for _, l in ipairs(here and here.links or {}) do
    -- never name the other faction's transport
    local usable = not ns.Eligibility.otherFaction(l.faction, factionID)
    if l.to == zone and usable then return linkReason(db, l) end
  end
  return ns.L["Most XP for your level"]
end
ZoneScore.reasonFor = reasonFor

-- Returns the ranked zones and the player's zone when it is a leveling zone of theirs, else nil:
-- { mapID, quests (the quests it counts, as its pin does), moreAt (the lowest level at most
-- Tuning.MORE_AT_LEVELS above the player's at which a later quest there turns yellow:
-- Difficulty.goodAt; nil for none) }. The Leveling Advisor section says with it why the guide
-- leaves the zone (1.1.1).
function ZoneScore.rank(db, state, candidates, reach)
  local T = ns.Tuning
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  reach = reach or ns.Travel.fromPlayer(db, state)

  -- group counted candidates by the zone they are done in next (nextPoint; the candidates are in
  -- ascending quest ID order): a leveling zone, or a city of the player's (an errand, below). The lowest level a later quest of the player's zone turns yellow at,
  -- within MORE_AT_LEVELS
  local byZone, zoneOrder, at, turnins = {}, {}, {}, {}
  local moreAt, moreMax = nil, state.level and state.level + T.MORE_AT_LEVELS
  for _, c in ipairs(candidates) do
    local own = c.quest.zone
    if countable(c) then
      local p = nextPoint(db, state, c)
      local m = p and p.mapID or own
      local z = m and db:zone(m)
      if not usableZone(z, factionID) and not (p and ownCity(z, factionID)) then
        -- no place the route goes to: it counts in its own zone, as before 1.8.0
        m, p = own, nil
        z = m and db:zone(m)
        if not usableZone(z, factionID) then m = nil end
      end
      if m then
        if not byZone[m] then byZone[m] = {}; zoneOrder[#zoneOrder + 1] = m end
        local list = byZone[m]
        list[#list + 1] = c
        if p and (at[m] == nil or (c.status == "complete" and not turnins[m])) then at[m] = p end
        turnins[m] = turnins[m] or c.status == "complete" or nil
      end
    elseif c.status == "later" and own == state.mapID and moreMax and not c.quest.dungeonQuest then
      local level = ns.Difficulty.goodAt(c.quest)
      if level > state.level and level <= moreMax and (moreAt == nil or level < moreAt) then moreAt = level end
    end
  end

  -- the pinned zone: the one travelled to, else the player's with enough quests
  local here = byZone[state.mapID]
  local yours = usableZone(db:zone(state.mapID), factionID)
    and { mapID = state.mapID, quests = here and #here or 0, moreAt = moreAt } or nil
  local pin
  if state.travelTo ~= nil and byZone[state.travelTo] then
    pin = state.travelTo
  elseif here and #here >= T.HERE_MIN_QUESTS then
    pin = state.mapID
  end
  local travelling = pin ~= nil and pin == state.travelTo and pin ~= state.mapID
  -- the expiring value weighs only on a choice made now: not while a zone is pinned
  local urgency = pin and 0 or T.ZONE_GREEN_URGENCY
  -- Errands (1.8.0, the owner: a quest taken in one zone and handed in in another belongs in the
  -- guide where it fits, "sa nekim errand runom ili usput"): a trip to hand quests in and take
  -- the ones waiting there. A city of the player's is one (finished quests handed in there, quests
  -- it gives), and so is a zone that counts only finished quests. Its cost is the detour it makes
  -- on the way to the zone the route would go on in (`onward`: the best other zone that is not the
  -- player's), and its value also counts what the turn-ins unlock. One that pays for its detour
  -- goes before the zones the route goes on in; the others wait at their score (more quests for
  -- the same place, or a route that passes nearer, make them pay).
  local errand = {}
  for _, mapID in ipairs(zoneOrder) do
    local only = true
    if db:zone(mapID).kind == nil then
      for _, c in ipairs(byZone[mapID]) do
        if c.status ~= "complete" then only = false; break end
      end
    end
    errand[mapID] = only and mapID ~= pin and mapID ~= state.mapID and at[mapID] or nil
  end
  local zones, onward = {}, nil
  for pass = 1, 2 do -- the zones to go on in first: the errands are priced against the best of them
  for _, mapID in ipairs(zoneOrder) do
    if (errand[mapID] ~= nil) == (pass == 2) then
    local list = byZone[mapID]
    local points = {}
    for i, c in ipairs(list) do
      local g = c.quest.giver or {}
      points[i] = { g.mapID or mapID, g.x or 50, g.y or 50, c.quest.id }
    end
    local sharing = {}
    for _, hub in ipairs(ns.Hubs.cluster(db, points, T.HUB_RADIUS_YD)) do
      for _, id in ipairs(hub.members) do sharing[id] = #hub.members end
    end

    local score, xp, chainSet, chains, green, expiring = 0, 0, {}, 0, 0, 0
    for _, c in ipairs(list) do
      local q = c.quest
      expiring = expiring + (q.xp or 0) * ns.XP.loss(state.level, q.level)
      local hubFactor = 1 + math.min(T.HUB_BONUS * ((sharing[q.id] or 1) - 1), T.HUB_BONUS_CAP)
      local solo = ns.Candidates.isGroupQuest(q) and T.ELITE_SOLO_FACTOR or 1
      -- a turn-in is worth its full XP whatever its colour: the trip is made anyway
      local weight = c.status == "complete" and T.FIT_WEIGHT.yellow or (T.FIT_WEIGHT[c.fit] or 1)
      score = score + c.xp * solo * hubFactor * weight
      xp = xp + c.xp
      if c.status == "eligible" and c.fit == "green" then green = green + 1 end
      if q.chain and q.chain.id and not chainSet[q.chain.id] then
        chainSet[q.chain.id] = true
        chains = chains + 1
      end
    end

    score = score + urgency * expiring
    local isHere = (mapID == state.mapID)
    local stop = errand[mapID]
    if stop then
      for _, c in ipairs(list) do
        if c.status == "complete" then score = score + unlocks(db, state, c.quest) end
      end
      local there = tripCost(db, reach, state, stop)
      if onward then
        local to = { onward.mapID, 50, 50 }
        local from = { faction = state.faction, mapID = stop.mapID, x = stop.x, y = stop.y }
        local back = tripCost(db, ns.Travel.fromPlayer(db, from), from, to)
        there = math.max(0, there + back - tripCost(db, reach, state, to))
      end
      score = score - there
    elseif not isHere then
      score = score - tripCost(db, reach, state, { mapID, 50, 50 })
    end
    local z = db:zone(mapID)
    local reason, via = reasonFor(db, state, mapID, isHere and not travelling, green, #list, stop ~= nil)
    local zone = {
      mapID = mapID, name = z.name, minLevel = z.minLevel, maxLevel = z.maxLevel,
      questCount = #list, xp = xp, chains = chains, isHere = isHere, score = score, expiring = expiring,
      reason = reason, reasonVia = via, errand = stop ~= nil or nil,
      turnins = stop ~= nil and turnins[mapID] or nil,
    }
    zones[#zones + 1] = zone
    if not stop and not isHere and (onward == nil or score > onward.score) then onward = zone end
    end
  end
  end

  -- the pinned zone comes first: the player's only with enough quests that fit their level
  -- then the errands with a quest to hand in that pay for their detour, the best first; any other
  -- errand (one that does not pay, a city with only quests to take) ranks by its score with the rest
  local function pinned(z) return z.mapID == pin end
  local function pays(z) return z.turnins ~= nil and z.score > 0 end
  for i = #zones, 1, -1 do -- a city with only quests to take that is not worth its trip is no zone
    local z = zones[i]
    if z.errand and not z.turnins and z.score <= 0 then table.remove(zones, i) end
  end
  table.sort(zones, function(a, b)
    local pa, pb = pinned(a), pinned(b)
    if pa ~= pb then return pa end
    pa, pb = pays(a), pays(b)
    if pa ~= pb then return pa end
    if a.score ~= b.score then return a.score > b.score end
    return a.mapID < b.mapID
  end)
  -- a city with only quests to take never comes before the player's own zone while that has a quest
  -- (a new character with one quest at hand is not sent off to the city for its deliveries)
  for i, z in ipairs(zones) do
    if z.errand and not z.turnins then
      for j = i + 1, #zones do
        if zones[j].isHere then table.insert(zones, i, table.remove(zones, j)); break end
      end
      break
    end
  end
  for i = #zones, T.MAX_ZONES + 1, -1 do zones[i] = nil end
  return zones, yours
end
