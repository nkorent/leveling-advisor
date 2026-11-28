local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Model = ns.UI.Model or {}
local Model = ns.UI.Model
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- Pure view models for the book. No widgets, no client calls but the names: quest,
-- NPC and zone names are the client's (UI/Names.lua through Util.name and QuestInfo),
-- the data's until the game has them; on an English client always the data's.
local gameName = ns.Util.name

local function statsLine(questCount, xp, chains)
  local s = Locale.plural(questCount or 0, "%d quests for you") .. " · " .. Locale.format("~%s XP", Style.number(xp or 0))
  if (chains or 0) > 0 then s = s .. " · " .. Locale.plural(chains, "%d chains") end
  return s
end

-- A zone card's reason. One that names a transport to the zone ("Alternative — boat to
-- <zone>") names it in the client's language.
local function zoneReason(z, name)
  local ZS = ns.ZoneScore
  if type(ZS) == "table" and type(ZS.reasonNamed) == "function" then return ZS.reasonNamed(z, name) end
  return z.reason
end

-- The character line, up to three zone cards and the dungeon card of the main
-- page's left side. `info` is UI.playerInfo(): { name, race, className,
-- rested, zoneName }.
function Model.left(rec, state, db, info)
  rec, state, info = rec or {}, state or {}, info or {}
  local zone = db and db:zone(state.mapID)
  local zoneName = type(zone) == "table" and zone.name and gameName("zone", state.mapID, zone.name) or info.zoneName

  local who = {}
  if info.name then who[#who + 1] = info.name end
  local kind = {}
  if info.race then kind[#kind + 1] = info.race end
  if info.className then kind[#kind + 1] = info.className end
  if #kind > 0 then who[#who + 1] = table.concat(kind, " ") end
  if zoneName then who[#who + 1] = zoneName end

  local xp, xpMax = tonumber(state.xp) or 0, tonumber(state.xpMax) or 0
  local right = Locale.format("Level %s", tostring(state.level or "?"))
  if xpMax > 0 then right = right .. " · " .. Locale.format("%d%%", math.floor(xp / xpMax * 100)) end

  local left = {
    char = { left = table.concat(who, " · "), right = right, xp = xp, xpMax = xpMax, rested = tonumber(info.rested) or 0 },
    zones = {},
  }
  for i, z in ipairs(rec.zones or {}) do
    local name = gameName("zone", z.mapID, z.name)
    left.zones[i] = {
      mapID = z.mapID, name = name, levels = Style.levels(z.minLevel, z.maxLevel),
      stats = statsLine(z.questCount, z.xp, z.chains), reason = zoneReason(z, name), isHere = z.isHere and true or false,
    }
  end
  local d = rec.dungeon
  if d then
    left.dungeon = {
      key = d.key, name = d.name, levels = Style.levels(d.minLevel, d.maxLevel),
      group = Locale.plural(d.groupSize or 5, "%d players"),
      stats = statsLine(d.questCount, d.xp, 0), reason = d.reason,
      artMapID = d.entrance and d.entrance.mapID,
    }
  end
  return left
end

local EMPTY_TEXT = L["Nothing to do right here. Pick one of the recommended zones."]

-- The right page's list elements: a header per section, then its quest rows
-- unless the section is collapsed (`collapsed[key]`). The Later section is the other way
-- round: closed unless `laterOpen` (the character's `ui.laterOpen`). With no
-- recommended section (none at all, or only Later) the list starts with a line
-- that says so.
function Model.questList(rec, collapsed, laterOpen)
  collapsed = collapsed or {}
  local out = {}
  local recommended = 0
  for _, s in ipairs(rec and rec.sections or {}) do
    if s.key ~= "later" then recommended = recommended + 1 end
    local closed
    if s.key == "later" then closed = not laterOpen else closed = collapsed[s.key] and true or false end
    out[#out + 1] = { kind = "header", key = s.key, title = s.title, count = #s.rows,
      collapsed = closed, height = 26 }
    if not closed then
      for _, row in ipairs(s.rows) do
        out[#out + 1] = { kind = "quest", row = row, sectionKey = s.key, height = 44 }
      end
    end
  end
  if recommended == 0 then table.insert(out, 1, { kind = "text", text = EMPTY_TEXT, height = 40 }) end
  return out
end

---------------------------------------------------------------------------
-- The zone route (page left of the zone view).
---------------------------------------------------------------------------
local WHAT = { pickup = L["pick up"], objective = L["objectives"], turnin = L["turn in"] }
local DROPPED = L["no longer available"]
local KIND_ORDER = { "pickup", "objective", "turnin" }

-- "Pick up 2" and the like: one part of a step's line.
local function subPart(kind, n)
  if kind == "pickup" then return Locale.format("Pick up %d", n) end
  if kind == "objective" then return Locale.format("Objectives %d", n) end
  return Locale.format("Turn in %d", n)
end

local function actionDone(id, kind, state)
  local A = ns.Advisor
  return A and A.actionDone and A.actionDone(id, kind, state) or false
end

-- The yellow "!" only for a quest the player can pick up now; a later
-- chain step, a "soon" quest or anything else not eligible gets the grey one.
local function canPickUp(db, id, state)
  local A = ns.Advisor
  return type(A) == "table" and type(A.canPickUp) == "function" and A.canPickUp(db, id, state) == true
end

-- A planned quest ruled out since the plan was made.
local function questDropped(db, id, state)
  local A = ns.Advisor
  return type(A) == "table" and type(A.questDropped) == "function" and A.questDropped(db, id, state) == true
end

local function liveState(id, state, db)
  local log = type(state.log) == "table" and state.log[id] or nil
  if type(state.completed) == "table" and state.completed[id] then return "done" end
  if type(log) == "table" and log.complete then return "complete" end
  if log then return "progress" end
  if not canPickUp(db, id, state) then return "unavailable" end
  return "available"
end

local function stepTitle(step, db, zoneName)
  local coords = Style.coords(step.x, step.y)
  local npcName
  for _, a in ipairs(step.actions or {}) do
    if not npcName and (a[2] == "pickup" or a[2] == "turnin") then
      local q = db and db:quest(a[1])
      local place = type(q) == "table" and (a[2] == "pickup" and q.giver or q.turnIn) or nil
      npcName = ns.UI.QuestInfo.npcName(db, place)
    end
  end
  if npcName then return npcName end
  if (step.counts and (step.counts.pickup or 0) + (step.counts.turnin or 0) or 0) == 0 then
    return Locale.format("Objectives near %s", coords)
  end
  return zoneName .. " " .. coords
end

local function stepSub(step)
  local parts = {}
  for _, kind in ipairs(KIND_ORDER) do
    local n = step.counts and step.counts[kind] or 0
    if n > 0 then parts[#parts + 1] = subPart(kind, n) end
  end
  if (step.xp or 0) > 0 then parts[#parts + 1] = Locale.format("~%s XP", Style.number(step.xp)) end
  return table.concat(parts, " · ")
end

local function copyActions(list)
  local out = {}
  for _, a in ipairs(list or {}) do out[#out + 1] = { a[1], a[2] } end
  return out
end

-- plan: Advisor.plan(mapID); nil for a nil plan.
function Model.route(plan, state, db, selectedID)
  if type(plan) ~= "table" then return nil end
  state = state or {}
  local zone = db and db:zone(plan.mapID)
  local zoneName = type(zone) == "table" and zone.name and gameName("zone", plan.mapID, zone.name) or L["Zone"]
  local out = { steps = {} }
  local leftQuests = {}
  local current
  for i, step in ipairs(plan.steps or {}) do
    local quests, byID = {}, {}
    local stepDone = true
    for _, a in ipairs(step.actions or {}) do
      local id, kind = a[1], a[2]
      local line = byID[id]
      if not line then
        local q = db and db:quest(id)
        line = { questID = id, name = type(q) == "table" and q.name and gameName("quest", id, q.name)
            or Locale.format("Quest %s", tostring(id)),
          kinds = {}, state = liveState(id, state, db), done = true, selected = id == selectedID,
          dropped = questDropped(db, id, state) }
        byID[id] = line
        quests[#quests + 1] = line
      end
      line.kinds[kind] = true
      -- a ruled-out quest neither blocks its step nor counts as left: the
      -- route can still finish (the plan is rebuilt after combat)
      if not actionDone(id, kind, state) and not line.dropped then
        line.done = false
        stepDone = false
        leftQuests[id] = true
      end
    end
    for _, line in ipairs(quests) do
      local w = {}
      for _, k in ipairs(KIND_ORDER) do
        if line.kinds[k] then w[#w + 1] = WHAT[k] end
      end
      line.what = line.dropped and DROPPED or table.concat(w, ", ")
      line.kinds = nil
    end
    if not stepDone and not current then current = i end
    out.steps[i] = { index = i, title = stepTitle(step, db, zoneName), sub = stepSub(step),
      done = stepDone, current = false, quests = quests,
      place = { mapID = step.mapID, x = step.x, y = step.y },
      actions = copyActions(step.actions) }
  end
  if current then out.steps[current].current = true end
  out.current = current
  local n = 0
  for _ in pairs(leftQuests) do n = n + 1 end
  local levels = type(zone) == "table" and zone.minLevel and zone.maxLevel
    and Style.levels(zone.minLevel, zone.maxLevel) or nil
  out.header = zoneName .. (levels and (" · " .. levels) or "") .. " · " .. Locale.plural(n, "%d quests left")
  if #out.steps == 0 then
    out.progress = L["Nothing to do here right now."]
  elseif current then
    out.progress = Locale.format("Your route · step %d of %d", current, #out.steps)
  else
    out.progress = L["Your route is done."]
  end
  return out
end

---------------------------------------------------------------------------
-- The dungeon page ("Before You Go" route).
---------------------------------------------------------------------------
-- d: rec.dungeon; nil without one. Quests come from the data's dungeon record.
function Model.dungeon(d, state, db)
  if type(d) ~= "table" then return nil end
  state = state or {}
  local QI = ns.UI.QuestInfo
  local steps, done = {}, 0
  local current
  for i, p in ipairs(d.pickups or {}) do
    local q = db and db:quest(p.questID)
    local name = type(q) == "table" and q.name and gameName("quest", p.questID, q.name)
      or Locale.format("Quest %s", tostring(p.questID))
    local zone = QI.zoneName(db, p.mapID)
    local isDone = actionDone(p.questID, "pickup", state)
    local sub
    if isDone then
      sub = L["In your quest log"]
      done = done + 1
    else
      sub = type(q) == "table" and QI.npcName(db, q.giver) or L["Not picked up yet"]
    end
    if not isDone and not current then current = i end
    steps[i] = { index = i, title = zone and (zone .. " — " .. name) or name, sub = sub, done = isDone,
      current = false,
      quests = { { questID = p.questID, name = name, what = WHAT.pickup, state = liveState(p.questID, state, db),
        done = isDone } },
      place = { mapID = p.mapID, x = p.x, y = p.y } }
  end
  local e = d.entrance or {}
  local known = e.mapID ~= nil and type(e.x) == "number" and type(e.y) == "number"
  local coords = known and Style.coords(e.x, e.y) or L["Entrance unknown"]
  local zoneName = known and QI.zoneName(db, e.mapID) or nil
  local place = known and { mapID = e.mapID, x = e.x, y = e.y } or nil
  local n = #steps + 1
  steps[n] = { index = n, title = L["Dungeon entrance"] .. (zoneName and (" — " .. zoneName) or ""),
    sub = coords, done = false, current = current == nil, entrance = true, quests = {}, place = place }
  if current then steps[current].current = true end

  local entry = db and db:dungeon(d.key)
  return {
    title = d.name,
    header = L["Before You Go · pick these up first"],
    progress = Locale.format("%d of %d done", done, #(d.pickups or {})),
    steps = steps,
    info = {
      meta = Locale.format("Level %s@@a level range, 22–28", Style.levels(d.minLevel, d.maxLevel)) .. " · " .. Locale.plural(d.groupSize or 5, "%d players")
        .. " · " .. Locale.plural(d.questCount or 0, "%d quests") .. " · " .. Locale.format("~%s XP from quests", Style.number(d.xp or 0)),
      why = d.reason,
      entrance = (zoneName and (zoneName .. " ") or "") .. coords,
      place = place,
    },
    quests = type(entry) == "table" and entry.quests or {},
  }
end
