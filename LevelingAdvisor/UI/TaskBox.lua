local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.TaskBox = ns.UI.TaskBox or {}
local TaskBox = ns.UI.TaskBox
local method, nonEmpty = ns.Util.method, ns.Util.nonEmpty
local L, Locale = ns.L, ns.Locale

-- The task box model: what to do at the waypoint, pure (no frames, no API calls). The
-- first open action of the task decides the content; a quest with no usable data gives
-- the single line "Go to the waypoint". A Turn-in journey's ride (task.travel, UI/Journey.lua)
-- is a title alone ("Take the boat to Loch Modan"); a flight is "Go to the flight master in
-- Ironforge, Dun Morogh", its one line "Fly to Thelsamar, Loch Modan" (0.9.0). Names come from
-- the resolver the caller passes (the Leveling Advisor section, UI/Section.lua, passes Util.name:
-- the client's names, UI/Names.lua), else from the data. The section shows it (0.7.0; the
-- 0.5.0–0.6.x box frame is gone).

local MAX_QUESTS = 3
local FALLBACK = L["Go to the waypoint"]

-- `fallback`: the box knows nothing better to say (UI/Model.lua keeps its own step title then).
local function waypointModel(title)
  return { title = title, lines = { { text = FALLBACK, done = false } }, fallback = true }
end

-- The data names: the resolver without `names` (QuestInfo.dataName).
local dataName = ns.UI.QuestInfo.dataName

-- A line that names an NPC to mark: its name and its NPC ID (nil when the data has none),
-- which Mark.markable needs to tell whether the client knows that name. The same shape
-- with or without a resolver.
local function setMark(line, name, id)
  line.mark, line.markID = name, id
end

-- Pickup or turn-in. A turn-in: the place's line, then the quest names when there are several.
-- A pickup is one line, "Pick up Quest A, Quest B from Marshal Dughan" (0.9.0): the first
-- MAX_QUESTS names, then "+N more"; the line wraps in the block. `words` (several quests only)
-- is the compact form for one-line places: "Pick up 4 quests from Marshal Dughan".
local function placeModel(db, q, qname, group, kind, names)
  local QI = ns.UI.QuestInfo
  local place = q[kind == "pickup" and "giver" or "turnIn"]
  local title = #group > 1 and Locale.plural(#group, "%d quests") or qname
  local name = type(place) == "table" and nonEmpty(QI.placeName(db, place, names)) or nil
  if not name then return waypointModel(title) end
  local npc = place.kind == 1
  local text
  if kind == "pickup" then
    text = Locale.format("Pick up %s from %s", ns.Util.nameList(group, MAX_QUESTS), name)
  else
    text = npc and Locale.format("Turn in to %s", name) or Locale.format("Turn in at %s", name)
  end
  local lines = { { text = text, done = false } }
  if npc then setMark(lines[1], name, place.id) end
  -- the one-line places (the compass, "Next:") count several pickups instead of naming them
  local words = kind == "pickup" and #group > 1
    and Locale.plural(#group, "Pick up %d quests from %s", Locale.number(#group), name) or nil
  if kind ~= "pickup" and #group > 1 then
    for i = 1, math.min(#group, MAX_QUESTS) do
      lines[#lines + 1] = { text = group[i], done = false }
    end
    if #group > MAX_QUESTS then
      lines[#lines + 1] = { text = Locale.plural(#group - MAX_QUESTS, "+%d more"), done = false }
    end
  end
  return { title = title, lines = lines, words = words }
end

-- `live` is the quest's live objective list, or nil when it has none (not in the log).
-- Live entries are matched by the data or client name, else by position among the
-- quest's objectives `objs` (QuestInfo.liveProgress). The line names its quest and objective
-- (questID, objectiveIndex): a click on it in the section shows that objective's place.
local function objectiveLine(q, o, live, names, objs)
  local QI = ns.UI.QuestInfo
  if not nonEmpty(o.name) then return nil end
  local name = nonEmpty(QI.objectiveName(o, names)) or o.name
  local progress, entry = QI.liveProgress(live, o.name, nil, o, objs)
  if progress and progress.done then return nil end
  -- the live count; the data's only without a live list (one the line is not
  -- found in shows no count); never a count of nothing
  local need
  if progress then
    need = progress.need
  elseif type(live) ~= "table" then
    need = tonumber(o.count)
  end
  if need and need <= 0 then need = nil end
  local line = { done = false, questID = q.id, objectiveIndex = o.index }
  if o.kind == 1 then
    line.text = QI.isTalkTo(o, q.objectiveText) and Locale.format("Talk to %s", name) or Locale.format("Kill %s", name)
  elseif o.kind == 3 then
    line.text = Locale.format("Collect %s", name)
    line.sub = QI.objectiveSources(o, names)
  elseif o.kind == 2 then
    line.text = Locale.format("Look for %s", name)
  else
    -- kind 4 (an event or area): the live objective text, as the quest log words it
    -- (with its count), else the name
    line.text = type(entry) == "table" and nonEmpty(entry.text) or name
  end
  if need and o.kind ~= 4 then
    line.progress = (progress and progress.have or 0) .. "/" .. need
  end
  local mark, id = QI.markName(nil, { kind = "objective", objective = o }, names)
  if mark then setMark(line, mark, id) end
  return line
end

local function objectivesModel(q, qname, task, liveFor, names)
  local objs = type(q.objectives) == "table" and q.objectives or nil
  if not objs or #objs == 0 then return waypointModel(qname) end
  local live = type(liveFor) == "function" and liveFor(q.id) or nil
  local ordered = {}
  for _, o in ipairs(objs) do
    if type(o) == "table" then
      if task.objectiveIndex and o.index == task.objectiveIndex then
        table.insert(ordered, 1, o)
      else
        ordered[#ordered + 1] = o
      end
    end
  end
  local lines = {}
  for _, o in ipairs(ordered) do
    lines[#lines + 1] = objectiveLine(q, o, live, names, objs)
  end
  if #lines == 0 then return waypointModel(qname) end
  return { title = qname, lines = lines }
end

-- The objective index a task's action counts by: its own third element (a route step's, the
-- guide's waypoint task), else nil. With it an objective is done once that objective is
-- finished, as the route counts it. The task's objectiveIndex only puts that
-- objective first: a mini map point's task stays until its quest is complete, as before.
-- The section's live check (Advisor.liveActionDone) counts by it too.
local function indexOf(a)
  if a[2] ~= "objective" then return nil end
  return a[3]
end
TaskBox.actionIndex = indexOf

-- A Turn-in journey's ride: the name of where it leads. A flight's end point and the
-- Hearthstone's bind are the client's own names (the label); otherwise the zone `to`'s name
-- through the resolver, else the label, else its map ID.
local function travelName(t, db, names)
  if t.kind == "flight" or t.kind == "hearth" then
    local own = nonEmpty(t.label)
    if own then return own end
  end
  local z = t.to ~= nil and method(db, "zone", t.to) or nil
  local data = type(z) == "table" and nonEmpty(z.name) or nil
  return (data and nonEmpty(names("zone", t.to, data))) or data or nonEmpty(t.label)
    or Locale.format("map %s", tostring(t.to))
end

-- travel = { kind, to, label, departure } (Engine/Journey.lua's step kinds): the title says the
-- ride, with no lines (the section's place line, where it starts, follows the title). A flight
-- with its departure (the client's name of the flight point it leaves from, where the waypoint
-- is) is titled to that flight master, its one line the flight (0.9.0); without one, the flight
-- alone. An unknown kind goes to the waypoint.
-- "Ratchet, The Barrens" -> "Ratchet": a node's name without its zone, for the one-line words.
local function firstPart(name) return name:match("^([^,]+)") or name end

local function travelModel(t, db, names)
  local name, k = travelName(t, db, names), t.kind
  local title
  if k == "flight" and nonEmpty(t.departure) then
    return { title = Locale.format("Go to the flight master in %s", t.departure),
      lines = { { text = Locale.format("Fly to %s", name), done = false } },
      words = Locale.format("Go to the flight master in %s, fly to %s", firstPart(t.departure), firstPart(name)) }
  elseif k == "boat" then
    title = Locale.format("Take the boat to %s", name)
  elseif k == "zeppelin" then
    title = Locale.format("Take the zeppelin to %s", name)
  elseif k == "tram" then
    title = Locale.format("Take the tram to %s", name)
  elseif k == "portal" then
    title = Locale.format("Take the portal to %s", name)
  elseif k == "flight" then
    title = Locale.format("Fly to %s", name)
  elseif k == "hearth" then
    title = Locale.format("Use your Hearthstone (%s)", name)
  elseif k == "swim" then
    title = Locale.format("Swim to %s", name)
  else
    return waypointModel(name)
  end
  return { title = title, lines = {} }
end

-- `task` is { actions = { {questID, kind[, objectiveIndex]}, ... }, objectiveIndex = n|nil } (MapPins.task),
-- or a journey's ride { travel = { kind, to, label, departure } } (the title alone, `lines` empty;
-- a flight's one line is the flight, and its `words` both in one line for the places that show one);
-- `liveFor(questID)` gives the quest's live objectives or nil; `names` (optional) is
-- names(kind, id, fallback) -> the name to show (kind "quest", "npc", "item" or "zone"), the
-- data names without it. Returns the model { title, lines = { {text, progress, done,
-- mark, markID, sub, questID, objectiveIndex}, ... }, fallback }, or nil when there is no task or
-- every action is done (fallback: true for the single "Go to the waypoint" line of a quest with
-- no usable data). markID is the marked NPC's ID, set with mark (nil for a drop source of data
-- without fromIds), with or without `names`. questID and objectiveIndex: an objective's line
-- names its quest and the objective's index (data field 26), else both are nil.
function TaskBox.model(task, db, state, liveFor, names)
  names = type(names) == "function" and names or dataName
  if type(task) == "table" and type(task.travel) == "table" then return travelModel(task.travel, db, names) end
  if type(task) ~= "table" or type(task.actions) ~= "table" then return nil end
  local open = {}
  for _, a in ipairs(task.actions) do
    if type(a) == "table" and not ns.Advisor.actionDone(a[1], a[2], state, indexOf(a)) then
      open[#open + 1] = a
    end
  end
  local first = open[1]
  if not first then return nil end
  local kind = first[2]
  local q = method(db, "quest", first[1])
  if type(q) ~= "table" then return waypointModel(L["Quest"]) end
  local qname = nonEmpty(q.name) and (nonEmpty(names("quest", q.id, q.name)) or q.name) or L["Quest"]
  if kind == "objective" then return objectivesModel(q, qname, task, liveFor, names) end

  -- Open pickups (turn-ins) at the same place as the first: one box for all of them.
  local field = kind == "pickup" and "giver" or "turnIn"
  local here = type(q[field]) == "table" and q[field] or nil
  local group = { qname }
  for i = 2, #open do
    local a = open[i]
    if a[2] == kind and here then
      local other = method(db, "quest", a[1])
      local p = type(other) == "table" and other[field] or nil
      if type(p) == "table" and p.kind == here.kind and p.id == here.id and nonEmpty(other.name) then
        group[#group + 1] = nonEmpty(names("quest", other.id, other.name)) or other.name
      end
    end
  end
  return placeModel(db, q, qname, group, kind, names)
end
