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

-- Pickup or turn-in: `entries` are the open quests of the step, { place = ..., name = ... }
-- (the first is `q`'s). One line per place (0.9.0): a pickup "Pick up Quest A, Quest B from
-- Marshal Dughan" with ALL that place's names (the line wraps in the block), a turn-in "Turn in
-- to Marshal Dughan" followed by the place's quest names when it has several (a place with
-- one quest among several places: "Turn in Quest A to Marshal Dughan"). Each NPC line
-- carries its own mark. `words` (several pickups only) is the compact form for one-line
-- places: "Pick up 4 quests from Marshal Dughan" for one giver, "Pick up 4 quests here" for
-- several; turn-ins to several places "Turn in 4 quests here" (one place: the first line).
-- A quest that starts from an item (place kind 3, 1.9.0: placed where the item drops) reads
-- "Loot <item> from <what drops it> and use it to start <quest>", in short "Loot <item> from ...".
local function placeModel(db, q, qname, entries, kind, names)
  local QI = ns.UI.QuestInfo
  local order, byKey, total, firstOK = {}, {}, 0, false
  for i, e in ipairs(entries) do
    local place = e.place
    local name = type(place) == "table"
      and nonEmpty(place.kind == 3 and place.name or QI.placeName(db, place, names)) or nil
    if name then
      local key = place.kind .. ":" .. tostring(place.id)
      local g = byKey[key]
      if not g then
        g = { place = place, name = name, quests = {} }
        byKey[key], order[#order + 1] = g, g
      end
      g.quests[#g.quests + 1] = e.name
      total = total + 1
      if i == 1 then firstOK = true end
    end
  end
  local title = total > 1 and Locale.plural(total, "%d quests") or qname
  if not firstOK then return waypointModel(title) end
  local lines, itemWords = {}, nil
  for _, g in ipairs(order) do
    local npc, line = g.place.kind == 1, nil
    if kind == "pickup" and g.place.kind == 3 then
      local from = type(g.place.from) == "table" and g.place.from[1] and ns.Util.nameList(g.place.from, #g.place.from)
      local quests = ns.Util.nameList(g.quests, #g.quests)
      line = { text = from and Locale.format("Loot %s from %s and use it to start %s", g.name, from, quests)
        or Locale.format("Find %s and use it to start %s", g.name, quests), done = false }
      if total == 1 then
        itemWords = from and Locale.format("Loot %s from %s", g.name, from) or Locale.format("Find %s", g.name)
      end
    elseif kind == "pickup" then
      line = { text = Locale.format("Pick up %s from %s", ns.Util.nameList(g.quests, #g.quests), g.name), done = false }
    else
      local one = total > 1 and #g.quests == 1 and g.quests[1] -- the title names no quest: the line does
      local text
      if one then
        text = npc and Locale.format("Turn in %s to %s", one, g.name) or Locale.format("Turn in %s at %s", one, g.name)
      else
        text = npc and Locale.format("Turn in to %s", g.name) or Locale.format("Turn in at %s", g.name)
      end
      line = { text = text, done = false }
    end
    if npc then setMark(line, g.name, g.place.id) end
    lines[#lines + 1] = line
    if kind ~= "pickup" and #g.quests > 1 then
      for _, n in ipairs(g.quests) do lines[#lines + 1] = { text = n, done = false } end
    end
  end
  local words = itemWords
  if kind == "pickup" and total > 1 then
    words = #order > 1 and Locale.plural(total, "Pick up %d quests here", Locale.number(total))
      or Locale.plural(total, "Pick up %d quests from %s", Locale.number(total), order[1].name)
  elseif kind ~= "pickup" and #order > 1 then
    words = Locale.plural(total, "Turn in %d quests here", Locale.number(total))
  end
  return { title = title, lines = lines, words = words }
end

-- Objective o's count: `live` is the quest's live objective list, or nil when it has none (not in
-- the log). Live entries are matched by the data or client name, else by position among the
-- quest's objectives `objs` (QuestInfo.liveProgress). Returns true when the live list has it done;
-- else false, "have/need" (the live count; the data's only without a live list, one the objective
-- is not found in shows no count; never a count of nothing; nil for kind 4, whose text counts
-- itself) and the live entry.
local function liveCount(o, live, objs)
  local progress, entry = ns.UI.QuestInfo.liveProgress(live, o.name, nil, o, objs)
  if progress and progress.done then return true end
  local need
  if progress then
    need = progress.need
  elseif type(live) ~= "table" then
    need = tonumber(o.count)
  end
  if need and need <= 0 then need = nil end
  local count = need and o.kind ~= 4 and ((progress and progress.have or 0) .. "/" .. need) or nil
  return false, count, entry
end

-- An item the quests of the log share (1.1.0 Task 8: Adapter.sharedOf in the player state): whether
-- the bags hold what all of them need, and its name with the bags' count against that need ("Water
-- Pouch 7/10 (2 quests)", QuestInfo.sharedName), in place of the client's count for this quest
-- alone. nil for any other objective.
local function sharedCount(state, questID, o, name)
  local s = ns.Adapter.sharedOf(state, questID, o.index)
  if not s then return nil end
  return s.have >= s.need, ns.UI.QuestInfo.sharedName(name, s)
end

-- The line names its quest and objective (questID, objectiveIndex): a click on it in the section
-- shows that objective's place.
local function objectiveLine(q, o, live, names, objs, state)
  local QI = ns.UI.QuestInfo
  if not nonEmpty(o.name) then return nil end
  local name = nonEmpty(QI.objectiveName(o, names)) or o.name
  local done, count, entry
  local served, sharedName = sharedCount(state, q.id, o, name)
  if served ~= nil then
    done, name = served, sharedName
  elseif o.first then
    -- an item the quest needs first is no objective of the client's: the bags' count, as the
    -- player state's log has it (Adapter.objectiveProgress)
    done = type(state) == "table" and ns.Eligibility.objectiveDone(state, q.id, o.index)
  else
    done, count, entry = liveCount(o, live, objs)
  end
  if done then return nil end
  local line = { done = false, questID = q.id, objectiveIndex = o.index, progress = count }
  if o.kind == 1 then
    line.text = QI.isTalkTo(o, q.objectiveText) and Locale.format("Talk to %s", name) or Locale.format("Kill %s", name)
  elseif o.kind == 3 then
    line.text = Locale.format("Collect %s", name)
    line.sub = QI.objectiveSources(o, names)
    -- the creatures it drops from, as the section's targets (1.5.0)
    line.droppers, line.dropperIds, line.droppersMore = QI.objectiveDroppers(o, names)
  elseif o.kind == 2 then
    line.text = Locale.format("Look for %s", name)
  else
    -- kind 4 (an event or area): the live objective text, as the quest log words it
    -- (with its count), else the name
    line.text = type(entry) == "table" and nonEmpty(entry.text) or name
  end
  local mark, id = QI.markName(nil, { kind = "objective", objective = o }, names)
  if mark then setMark(line, mark, id) end
  return line
end

local function objectivesModel(q, qname, task, liveFor, names, state)
  local objs = type(q.objectives) == "table" and q.objectives or nil
  if not objs or #objs == 0 then return waypointModel(qname) end
  local live = type(liveFor) == "function" and liveFor(q.id) or nil
  -- the task's objective first, then the items the quest needs first, then the others
  local ordered, firsts = {}, 0
  for _, o in ipairs(objs) do
    if type(o) == "table" then
      if task.objectiveIndex and o.index == task.objectiveIndex then
        table.insert(ordered, 1, o)
        firsts = firsts + 1
      elseif o.first then
        firsts = firsts + 1
        table.insert(ordered, firsts, o)
      else
        ordered[#ordered + 1] = o
      end
    end
  end
  local lines = {}
  for _, o in ipairs(ordered) do
    lines[#lines + 1] = objectiveLine(q, o, live, names, objs, state)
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

-- A Turn-in journey's ride: the name of where it leads. A flight's end point, the Hearthstone's
-- bind and a trainer stop's trainer (1.8.0) are the client's own names (the label); otherwise the zone `to`'s name
-- through the resolver, else the label, else its map ID.
local function travelName(t, db, names)
  if t.kind == "flight" or t.kind == "hearth" or t.kind == "train" or t.kind == "vendor" or t.kind == "flightpath" or t.kind == "bind"
      or t.kind == "dungeon" then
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
  elseif k == "train" then
    -- the guide's trainer stop (1.8.0, UI/Guide.lua): no ride, the class trainer on the way
    return { title = Locale.format("Visit your class trainer, %s", name),
      lines = { { text = L["Learn your new skills"], done = false } },
      words = Locale.format("Learn your new skills from %s", name) }
  elseif k == "vendor" then
    -- the guide's vendor stop (1.11.0, UI/Guide.lua): full bags, worn gear, or both
    if t.need == "repair" then
      return { title = Locale.format("Visit %s", name), lines = { { text = L["Repair your gear"], done = false } },
        words = Locale.format("Repair your gear at %s", name) }
    elseif t.need == "both" then
      return { title = Locale.format("Visit %s", name),
        lines = { { text = L["Sell what you do not need"], done = false }, { text = L["Repair your gear"], done = false } },
        words = Locale.format("Sell and repair at %s", name) }
    end
    return { title = Locale.format("Visit %s", name), lines = { { text = L["Sell what you do not need"], done = false } },
      words = Locale.format("Sell what you do not need to %s", name) }
  elseif k == "level" then
    -- the optimised guide's stops (1.9.0, UI/Guide.lua): the level the next steps need, a flight
    -- path to learn, an inn to bind at
    local level = tonumber(t.level) or 0
    return { title = Locale.format("Reach level %d", level),
      lines = { { text = L["Fight the creatures around here until you level up"], done = false } },
      words = Locale.format("Reach level %d: fight the creatures around here", level) }
  elseif k == "flightpath" then
    return { title = Locale.format("Get the flight path: %s", name),
      lines = { { text = L["Talk to the flight master"], done = false } },
      words = Locale.format("Get the flight path: %s", name) }
  elseif k == "bind" then
    return { title = Locale.format("Set your Hearthstone in %s", name),
      lines = { { text = L["Talk to the innkeeper and make this inn your home"], done = false } },
      words = Locale.format("Set your Hearthstone in %s", name) }
  elseif k == "dungeon" then
    -- the optimised guide's dungeon run: the dungeon quests of the log, each with what it asks for
    local lines = {}
    for _, id in ipairs(type(t.quests) == "table" and t.quests or {}) do
      local q = method(db, "quest", id)
      if type(q) == "table" then
        local parts = {}
        for _, o in ipairs(type(q.objectives) == "table" and q.objectives or {}) do
          if nonEmpty(o.name) then
            parts[#parts + 1] = ((tonumber(o.count) or 0) > 1 and (o.count .. " ") or "") .. o.name
          end
        end
        local what = #parts > 0 and table.concat(parts, ", ") or nonEmpty(q.objectiveText)
        local quest = nonEmpty(names("quest", id, q.name)) or tostring(q.name)
        lines[#lines + 1] = { text = what and (quest .. ": " .. what) or quest, done = false }
      end
    end
    return { title = Locale.format("Go into %s", name), lines = lines,
      words = Locale.format("Go into %s and do your quests there", name) }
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
-- names its quest and the objective's index (data field 26), else both are nil. `state` (the player
-- state) decides which actions are done, and counts an item the log's quests share (sharedCount:
-- "Collect Water Pouch 7/10 (2 quests)", no `progress`).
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
  if kind == "objective" then return objectivesModel(q, qname, task, liveFor, names, state) end

  -- All open pickups (turn-ins) of the step: one box, one line per place.
  local field = kind == "pickup" and "giver" or "turnIn"
  local entries = { { place = q[field], name = qname } }
  for i = 2, #open do
    local a = open[i]
    if a[2] == kind then
      local other = method(db, "quest", a[1])
      if type(other) == "table" and nonEmpty(other.name) then
        entries[#entries + 1] = { place = other[field], name = nonEmpty(names("quest", other.id, other.name)) or other.name }
      end
    end
  end
  return placeModel(db, q, qname, entries, kind, names)
end

-- Seconds in whole minutes (at least 1): "6 min", "1 h 5 min".
local function minutes(seconds)
  local m = math.max(1, math.floor(seconds / 60 + 0.5))
  if m < 60 then return Locale.format("%d min", m) end
  return Locale.format("%d h %d min", math.floor(m / 60), m % 60)
end

-- A timed quest's warning line (1.1.0): when the route needs more than Tuning.TIMED_WARN_SHARE of
-- the time left (both in seconds), "Timed: about 6 min needed, 1 min left", else nil. The line
-- names its quest; `warn`: the section shows it in red.
function TaskBox.timedLine(questID, need, left)
  if need <= ns.Tuning.TIMED_WARN_SHARE * left then return nil end
  return { text = Locale.format("Timed: about %s needed, %s left", minutes(need), minutes(left)),
    done = false, warn = true, questID = questID }
end

-- The section's "All the time" entries (1.4.0): Along.anywhere's `found` (n of them) as
-- { name, count, itemID, questID, objectiveIndex }, each counted as the along lines are (liveCount
-- or sharedCount); one done is left out. A new list.
function TaskBox.anywhere(found, n, db, liveFor, names, state)
  names = type(names) == "function" and names or dataName
  local out = {}
  for i = 1, n or 0 do
    local f = found[i]
    local o, q = f.objective, method(db, "quest", f.questID)
    local name = nonEmpty(ns.UI.QuestInfo.objectiveName(o, names)) or nonEmpty(o.name)
    local done, count, served, sharedName
    if name then served, sharedName = sharedCount(state, f.questID, o, name) end
    if served ~= nil then
      done, name = served, sharedName
    else
      done, count = liveCount(o, type(liveFor) == "function" and liveFor(f.questID) or nil,
        type(q) == "table" and q.objectives or nil)
    end
    if not done and name then
      out[#out + 1] = { name = name, count = count, itemID = f.itemID, questID = f.questID,
        objectiveIndex = f.objectiveIndex }
    end
  end
  return out
end

-- "Collect Glowcap along the way" (1.1.0): adds to model.lines, under the step's own, at most
-- Tuning.ALONG_LINES of the first n entries of `found` (Engine/Along.lua's list: objectives gathered
-- from objects by the way ahead). The owner: a step done at the same time, so each is counted live
-- as the step's objective lines are (liveCount, through `liveFor` and `names` as in TaskBox.model;
-- an item the log's quests share by the player state `state`, as theirs: sharedCount), and one the
-- live list has done is left out, as theirs are. An object to use (kind 2) is "Look
-- for … along the way". The line's `place` is the point by the way, which a click in the section
-- shows.
function TaskBox.addAlong(model, found, n, db, liveFor, names, state)
  names = type(names) == "function" and names or dataName
  local lines, shown, handIns = model.lines, 0, 0
  for i = 1, n do
    local f = found[i]
    local o, q = f.objective, method(db, "quest", f.questID)
    local name, done, count, served, sharedName
    if f.turnIn and handIns >= ns.Tuning.ALONG_TURNIN_LINES then
      name = nil -- no line: enough hand-ins listed
    elseif f.turnIn then
      handIns = handIns + 1
      -- 1.11.1: a finished quest handed in by the way; beside the ALONG_LINES of the others
      local qn = type(q) == "table" and nonEmpty(q.name)
      qn = qn and (nonEmpty(names("quest", f.questID, qn)) or qn) or L["Quest"]
      lines[#lines + 1] = { text = f.zone and Locale.format("Turn in %s before you leave this zone", qn)
        or Locale.format("Turn in %s along the way", qn), done = false,
        questID = f.questID, place = f.point }
    else
      name = nonEmpty(ns.UI.QuestInfo.objectiveName(o, names)) or nonEmpty(o.name)
      if name then served, sharedName = sharedCount(state, f.questID, o, name) end
      if served ~= nil then
        done, name = served, sharedName
      else
        done, count = liveCount(o, type(liveFor) == "function" and liveFor(f.questID) or nil,
          type(q) == "table" and q.objectives or nil)
      end
    end
    if not f.turnIn and not done and name and shown < ns.Tuning.ALONG_LINES then
      local text
      if f.rare then
        text = Locale.format("Kill %s if it is up: hard to come by, and near your way", f.rareName or name)
      elseif f.kill and o.kind == 1 then
        text = Locale.format("Kill %s along the way", name)
      elseif o.kind == 2 then
        text = Locale.format("Look for %s along the way", name)
      else
        text = Locale.format("Collect %s along the way", name)
      end
      lines[#lines + 1] = { text = text, progress = count, done = false, questID = f.questID,
        objectiveIndex = f.objectiveIndex, place = f.point }
      shown = shown + 1
    end
  end
end
