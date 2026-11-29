local _, ns = ...

-- Ranks up to MAX_ZONES zones by XP value minus travel cost. Only quests the
-- engine recommends count (Candidates.recommendable: yellow and green quests,
-- plus turn-ins), each weighted by its colour (Tuning.FIT_WEIGHT).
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
local function reasonFor(db, state, zone, isHere, green, total)
  if isHere then return ns.L["You are here — finish before you leave"] end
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

function ZoneScore.rank(db, state, candidates, reach)
  local T = ns.Tuning
  local factionID = ns.Eligibility.FACTION_ID[state.faction]
  reach = reach or ns.Travel.fromPlayer(db, state)

  -- group counted candidates by zone, in ascending quest ID order
  local byZone, zoneOrder = {}, {}
  local sorted = {}
  for _, c in ipairs(candidates) do
    if countable(c) then sorted[#sorted + 1] = c end
  end
  table.sort(sorted, function(a, b) return a.quest.id < b.quest.id end)
  for _, c in ipairs(sorted) do
    local m = c.quest.zone
    if m and usableZone(db:zone(m), factionID) then
      if not byZone[m] then byZone[m] = {}; zoneOrder[#zoneOrder + 1] = m end
      local list = byZone[m]
      list[#list + 1] = c
    end
  end

  local zones = {}
  for _, mapID in ipairs(zoneOrder) do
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

    local score, xp, chainSet, chains, green = 0, 0, {}, 0, 0
    for _, c in ipairs(list) do
      local q = c.quest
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

    local isHere = (mapID == state.mapID)
    if not isHere then
      score = score - ns.Travel.costTo(db, reach, state, { mapID, 50, 50 })
    end
    local z = db:zone(mapID)
    local reason, via = reasonFor(db, state, mapID, isHere, green, #list)
    zones[#zones + 1] = {
      mapID = mapID, name = z.name, minLevel = z.minLevel, maxLevel = z.maxLevel,
      questCount = #list, xp = xp, chains = chains, isHere = isHere, score = score,
      reason = reason, reasonVia = via,
    }
  end

  -- the player's zone comes first only with enough quests that fit their level
  local function pinned(z) return z.isHere and z.questCount >= T.HERE_MIN_QUESTS end
  table.sort(zones, function(a, b)
    local pa, pb = pinned(a), pinned(b)
    if pa ~= pb then return pa end
    if a.score ~= b.score then return a.score > b.score end
    return a.mapID < b.mapID
  end)
  for i = #zones, T.MAX_ZONES + 1, -1 do zones[i] = nil end
  return zones
end
