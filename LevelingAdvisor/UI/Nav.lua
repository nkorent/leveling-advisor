local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Nav = ns.UI.Nav or {}

-- Show on Map: a waypoint for a quest or a place (the game's super-track
-- pinpoint marks it), or our focus pin when the client cannot set one; then open
-- the world map there. In combat the map waits for PLAYER_REGEN_ENABLED.
local Nav = ns.UI.Nav
local QuestInfo = ns.UI.QuestInfo
local call, method = ns.Util.call, ns.Util.method
local L, Locale = ns.L, ns.Locale

local pending -- map to open after combat (the latest request wins)

-- Nav.placeFor's place kind -> the action of the waypoint's task there.
local ACTION = { giver = "pickup", turnin = "turnin", objective = "objective" }

local hasPoint = QuestInfo.hasPoint

-- Pure but for the label, the quest's title in the client's language (Util.name).
-- Returns place { mapID, x, y, label, who } and kind "giver" | "turnin" | "objective", or
-- nil when the quest or its coordinates are unknown. who (MapPins.whoAt) is who is at a
-- giver or turn-in place, for the focus pin; nil for an objective. A quest in the log whose
-- turn-in place is unknown (QuestInfo.turnInSpot) is the turn-in at its giver's spot, the one
-- place known, and names no one there.
function Nav.placeFor(db, questID, state)
  local q = method(db, "quest", questID)
  if type(q) ~= "table" then return nil end
  local entry = type(state) == "table" and type(state.log) == "table" and state.log[questID]
  local chosen, kind, named
  if not entry then
    chosen, kind, named = q.giver, "giver", true
  elseif not entry.complete and q.points and q.points[1] then
    chosen, kind = q.points[1], "objective"
  else
    local spot = QuestInfo.turnInSpot(q)
    chosen, kind, named = spot or q.giver, "turnin", spot ~= nil
  end
  if not hasPoint(chosen) then return nil end
  local who = named and call(ns.MapPins and ns.MapPins.whoAt, db, chosen) or nil
  return { mapID = chosen.mapID, x = chosen.x, y = chosen.y, label = ns.Util.name("quest", questID, q.name),
    who = who }, kind
end

local inCombat = ns.Util.inCombat

local function doOpen(mapID)
  if type(OpenWorldMap) == "function" then
    call(OpenWorldMap, mapID)
    return
  end
  if type(WorldMapFrame) ~= "table" then return end
  if type(ShowUIPanel) == "function" then
    call(ShowUIPanel, WorldMapFrame)
  else
    method(WorldMapFrame, "Show")
  end
  method(WorldMapFrame, "SetMapID", mapID)
end

function Nav.openMap(mapID)
  if inCombat() then
    if pending == nil then ns.Util.say(L["The map opens after the fight."]) end
    pending = mapID
    return
  end
  doOpen(mapID)
end

ns.Events.on("PLAYER_REGEN_ENABLED", function()
  local id = pending
  pending = nil
  if id ~= nil then Nav.openMap(id) end
end)

local function closeBook()
  if ns.UI.close then ns.UI.close() end
end

-- quest: optional { id, name, level, xp } for the pin's tooltip. A working
-- waypoint is the one marker (and clears an earlier focus pin); the focus pin
-- is the fallback when the waypoint fails. who (optional, { kind, id, name }) is who
-- is at the place: the focus pin names them, so an NPC there can be marked.
local function pinTo(place, kind, quest, task, who)
  local entry = { mapID = place.mapID, x = place.x, y = place.y,
    quests = { quest or { name = place.label } }, task = task }
  if ns.MapPins.setWaypoint(entry) then
    ns.MapPins.setFocus(nil)
    return
  end
  entry.kind = kind == "turnin" and "turnin" or "pickup"
  entry.who = who
  ns.MapPins.setFocus(entry)
end

-- task: optional { actions = { { questID, kind }, ... }, objectiveIndex } the
-- waypoint is for; who: optional, who is at the place (pinTo).
function Nav.showPlace(place, label, kind, task, who)
  if not hasPoint(place) then return false end
  local p = { mapID = place.mapID, x = place.x, y = place.y, label = label or place.label }
  pinTo(p, kind, nil, task, who)
  closeBook()
  Nav.openMap(p.mapID)
  return true
end

function Nav.showQuest(questID)
  local A = ns.Advisor
  local db, last = A and A.db, A and A.last
  local place, kind = Nav.placeFor(db, questID, last and last.state)
  local q = method(db, "quest", questID)
  local name = type(q) == "table" and q.name and ns.Util.name("quest", questID, q.name)
    or Locale.format("quest %s", tostring(questID))
  if not place then
    ns.Util.say(Locale.format("No map position known for %s.", name))
    return false
  end
  local tracked = false
  if kind == "objective" and type(C_SuperTrack) == "table" then
    local ok = type(C_SuperTrack.SetSuperTrackedQuestID) == "function"
      and pcall(C_SuperTrack.SetSuperTrackedQuestID, questID)
    if ok then
      ns.Util.say(Locale.format("Tracking %s on the map.", name))
      tracked = true
      ns.MapPins.setTrackedTask(questID, { actions = { { questID, "objective" } } })
    end
  end
  if not tracked then
    local quest = { id = questID, name = name, level = q.level, xp = q.xp }
    local task = { actions = { { questID, ACTION[kind] or "pickup" } } }
    if kind == "objective" then
      -- no focus pin: a pickup pin for a quest already in the log would be stale
      ns.MapPins.setWaypoint({ mapID = place.mapID, x = place.x, y = place.y, quests = { quest }, task = task })
    else
      pinTo(place, kind, quest, task, place.who)
    end
  end
  closeBook()
  Nav.openMap(place.mapID)
  return true
end
