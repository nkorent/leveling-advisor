local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.QuestInfo = ns.UI.QuestInfo or {}
local QuestInfo = ns.UI.QuestInfo
local Style = ns.UI.Style
local call, method = ns.Util.call, ns.Util.method
local L, Locale = ns.L, ns.Locale

-- Pure helpers shared by the book's quest rows, detail page and search.

-- Same files as the map pins use when an atlas is missing.
QuestInfo.MARKER_FILES = {
  QuestNormal = "Interface\\GossipFrame\\AvailableQuestIcon",
  QuestTurnin = "Interface\\GossipFrame\\ActiveQuestIcon",
}

-- state: "available" | "complete" | "progress" | "done" | "unavailable".
-- Returns { atlas, desaturated } or { file } (the done check): shared tables, read-only
-- (every list row asks for one on each render).
local MARKERS = {
  complete = { atlas = "QuestTurnin", desaturated = false },
  progress = { atlas = "QuestTurnin", desaturated = true },
  done = { file = "Interface\\Buttons\\UI-CheckBox-Check" },
  unavailable = { atlas = "QuestNormal", desaturated = true },
  available = { atlas = "QuestNormal", desaturated = false },
}
function QuestInfo.marker(state)
  return MARKERS[state] or MARKERS.available
end

-- Names. Quest, NPC, zone and item names show in the client's language (UI/Names.lua
-- through Util.name), the data name until the game has the client's. The `names`
-- argument of the helpers below (optional) is a resolver of the same shape,
-- names(kind, id, fallback) -> name: the task box model passes its own to stay pure.
local gameName = ns.Util.name

local function nameOf(names, kind, id, fallback)
  return (names or gameName)(kind, id, fallback)
end

-- A place's name, or nil: an NPC's (kind 1; the data's name until the client's is
-- known), an object's own name from the data (kind 2: objects have no name lookup).
function QuestInfo.placeName(db, place, names)
  if type(place) ~= "table" then return nil end
  if place.kind == 2 then return place.name end
  if place.kind ~= 1 then return nil end
  local npc = method(db, "npc", place.id)
  return nameOf(names, "npc", place.id, type(npc) == "table" and npc[1] or nil)
end
QuestInfo.npcName = QuestInfo.placeName -- older callers

-- A zone's name, or nil for a map that is not a zone of the data.
function QuestInfo.zoneName(db, mapID)
  local z = mapID and method(db, "zone", mapID)
  if type(z) ~= "table" then return nil end
  return gameName("zone", mapID, z.name)
end

-- A quest's title: the client's, else the data's (fallback).
function QuestInfo.questName(questID, fallback)
  return gameName("quest", questID, fallback)
end

-- What an objective (Contract A field 26) is called: an NPC's or an item's name in the
-- client's language once known; an object's or a free text's as the data has it.
function QuestInfo.objectiveName(o, names)
  if type(o) ~= "table" then return nil end
  if o.kind == 1 then return nameOf(names, "npc", o.id, o.name) end
  if o.kind == 3 then return nameOf(names, "item", o.id, o.name) end
  return o.name
end

-- Localized class name for a class file ("DRUID"), else Title-case.
function QuestInfo.className(file)
  if type(file) ~= "string" then return nil end
  local names = type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE
  return (names and names[file]) or (file:sub(1, 1):upper() .. file:sub(2):lower())
end

-- The place a quest row is about: the turn-in when complete, else the giver.
-- `state` is the row state ("complete") or the player state (its log).
function QuestInfo.place(db, q, state)
  if type(q) ~= "table" then return nil end
  local complete = state == "complete"
  if type(state) == "table" and type(state.log) == "table" then
    complete = state.log[q.id] ~= nil and state.log[q.id].complete and true or false
  end
  if complete and q.turnIn then return q.turnIn, true end
  return q.giver, false
end

-- "Turn in: Marine Tidehunter · 134 yd · ~880 XP"
function QuestInfo.subLine(db, row, state)
  if row.later and row.goodAt then
    if row.state == "progress" then return Locale.format("In your log — better at level %d", row.goodAt) end
    return Locale.format("Good at level %d", row.goodAt)
  end
  local place, isTurnIn
  if row.state == "complete" then
    place, isTurnIn = QuestInfo.place(db, method(db, "quest", row.questID), "complete")
  end
  if not place then place, isTurnIn = row.giver, false end
  local parts = {}
  local known = type(place) == "table"
  local here = known and type(state) == "table" and place.mapID == state.mapID
  local who = known and QuestInfo.npcName(db, place) or nil
  if who and isTurnIn then who = Locale.format("Turn in: %s", who) end
  if known and place.mapID and not here then
    local zone = QuestInfo.zoneName(db, place.mapID)
    if zone then who = who and (who .. ", " .. zone) or zone end
  end
  if who then parts[#parts + 1] = who end
  if here and row.yards then parts[#parts + 1] = Locale.format("%d yd", math.floor(row.yards + 0.5)) end
  if (row.xp or 0) > 0 then parts[#parts + 1] = Locale.format("~%s XP", Style.number(row.xp)) end
  return table.concat(parts, " · ")
end

-- "Chain 15/21": a chain position (QuestInfo.chainPosition).
function QuestInfo.chainText(pos)
  return Locale.format("Chain %d/%d", pos.index, pos.length)
end

-- Tag chips for a row: { { text, color } } in display order. `q` is the DB quest. With `db`
-- and `state`, the first chip is the quest's "Chain n/m" (QuestInfo.chainPosition, the count
-- the Unlock Path uses); without them, or for a quest on no chain, there is no chain chip.
function QuestInfo.tags(row, q, db, state)
  local out, t = {}, row.tags or {}
  local soft = Style.INK_SOFT
  local pos = db and state and row.questID and QuestInfo.chainPosition(db, row.questID, state)
  if pos then out[#out + 1] = { text = QuestInfo.chainText(pos), color = soft } end
  if t.class then
    local c = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[t.class]
    out[#out + 1] = { text = QuestInfo.className(t.class),
      color = c and { c.r, c.g, c.b } or soft }
  end
  if t.group then out[#out + 1] = { text = Locale.plural(t.group, "%d players"), color = soft } end
  if t.elite then out[#out + 1] = { text = L["Elite"], color = soft } end
  if row.soon and q and q.requiredLevel then
    out[#out + 1] = { text = Locale.format("Unlocks at %d", q.requiredLevel), color = soft }
  end
  if t.unverified then out[#out + 1] = { text = L["unverified"], color = soft } end
  return out
end

---------------------------------------------------------------------------
-- Availability, rows, chains, "Why Now" and the detail model.
---------------------------------------------------------------------------
local function firstMissingPrereq(q, state)
  local completed = state.completed or {}
  local prereq = q.prereq or {}
  for _, p in ipairs(prereq.all or {}) do
    if not completed[p] then return p end
  end
  return (prereq.any or {})[1]
end

-- ns.Unlock[name](db, questID, state), or nil. Fail-soft: a file added in an update is not
-- loaded until the client restarts (/reload is not enough), so Engine/Unlock.lua may be
-- missing. An error inside it is reported, never raised, so the page or row still renders.
local function fromUnlock(name, db, questID, state)
  local Unlock = ns.Unlock
  local f = type(Unlock) == "table" and Unlock[name]
  if type(f) ~= "function" then return nil end
  local ok, result = pcall(f, db, questID, state)
  if ok then return result end
  local handler = ns.Util.call(geterrorhandler)
  if handler then pcall(handler, result) end
  return nil
end

-- A quest's unlock path (Unlock.path), or nil.
function QuestInfo.unlockPath(db, questID, state)
  return fromUnlock("path", db, questID, state)
end

-- A quest's chain position { index, length } (Unlock.position), or nil: every "Chain n/m" and
-- "step n of m" text comes from here, so it counts the quests the Unlock Path counts.
function QuestInfo.chainPosition(db, questID, state)
  return fromUnlock("position", db, questID, state)
end

-- A quest's unlock path (Engine/Unlock.lua) with more than one quest left and a step to
-- start: "Needs 4 earlier quests first. Start with The Stagnant Oasis." and
-- "Needs 4 earlier quests"; a blocked path says so; nil otherwise.
local function pathTexts(path)
  if type(path) ~= "table" then return nil end
  if path.blocked then
    return L["Needs earlier quests that are not available to your character."], L["Needs unavailable quests"]
  end
  if (path.remaining or 0) <= 1 or not path.first then return nil end
  local step = path.steps[path.first]
  local n = path.remaining
  local start = step.name and Locale.format("Start with %s.", tostring(QuestInfo.questName(step.questID, step.name)))
    or L["Start with Unknown quest.@@the quest's name is not known"]
  return Locale.plural(n, "Needs %d earlier quests first.") .. " " .. start,
    Locale.plural(n, "Needs %d earlier quests")
end

-- One entry per Eligibility reason code: function(db, q, state, path) -> text, short.
-- `path` is the quest's unlock path when the caller has it.
local REASONS = {
  completed = function() return L["You have completed this quest."], L["Completed"] end,
  ignored = function() return L["You are ignoring this quest."], L["Ignored"] end,
  ["no-data"] = function() return L["Not enough data to recommend this quest."], L["No data"] end,
  faction = function(_, q)
    if q.faction == 1 then return L["Alliance only."], L["Alliance only"] end
    if q.faction == 2 then return L["Horde only."], L["Horde only"] end
    return L["Other faction only."], L["Other faction only"]
  end,
  race = function() return L["Not available to your race."], L["Other race"] end,
  class = function() return L["Not available to your class."], L["Other class"] end,
  exclusive = function() return L["You did a quest that rules this one out."], L["Ruled out"] end,
  unavailable = function() return L["You did a quest that rules this one out."], L["Ruled out"] end,
  breadcrumb = function() return L["You already have the quest it leads to."], L["Not needed"] end,
  prereq = function(db, q, state, path)
    local text, short = pathTexts(path)
    if text then return text, short end
    local p = firstMissingPrereq(q, state)
    local pq = p and method(db, "quest", p)
    local name = type(pq) == "table" and pq.name and QuestInfo.questName(p, pq.name)
    return name and Locale.format("Needs %s first.", name) or L["Needs an earlier quest first."],
      L["Needs an earlier quest"]
  end,
  level = function(_, q)
    return Locale.format("Requires level %d.", q.requiredLevel), Locale.format("Requires level %d", q.requiredLevel)
  end,
  ["max-level"] = function(_, q)
    return Locale.format("Only up to level %d.", q.requiredMaxLevel), L["Too late"]
  end,
  ["too-high"] = function(_, q)
    return Locale.format("Quest level %d is too high for you yet.", q.level), L["Too high"]
  end,
  grey = function() return L["Too low for your level (grey)."], L["Grey"] end,
}

-- -> status ("available" | "soon" | "progress" | "complete" | "done" | "unavailable"),
-- long text, short text, and for "unavailable" the Eligibility reason. `path` (optional,
-- Unlock.path of q) words a quest locked behind earlier quests.
function QuestInfo.availability(db, q, state, path)
  local E = ns.Eligibility
  local ok, result, reason = pcall(E.check, db, q, state)
  if not ok then return "unavailable", L["Not enough data to recommend this quest."], L["No data"] end
  if result == "eligible" then return "available", L["You can pick it up now."], L["Available"] end
  if result == "soon" then
    return "soon", Locale.format("Unlocks at level %d.", q.requiredLevel), Locale.format("Unlocks at %d", q.requiredLevel)
  end
  if reason == "in-log" then
    if E.logState(state, q.id) == "complete" then
      return "complete", L["Ready to turn in."], L["Ready to turn in"]
    end
    return "progress", L["In your quest log."], L["In your log"]
  end
  if reason == "completed" then return "done", REASONS.completed() end
  local f = REASONS[reason] or REASONS["no-data"]
  local text, short = f(db, q, state, path)
  return "unavailable", text, short, reason
end

-- Yards from the player to a place (nil without the player's position); the
-- giver box uses it.
local function dist(db, state, point)
  if not (state.mapID and state.x and state.y and point) then return nil end
  return (ns.Geo.distance(db, { state.mapID, state.x, state.y }, point))
end

-- Class files by class ID; a class mask bit is 2^(classID - 1).
local CLASS_FILES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN",
  "MAGE", "WARLOCK", "MONK", "DRUID", "DEMONHUNTER", "EVOKER" }

local function hasBit(mask, bit)
  return math.floor(mask / bit) % 2 == 1
end

-- The class a class quest is for. The player's own class when the quest
-- allows it (or names no class); otherwise the quest's one class; nil when it
-- allows several other classes (the "Other class" status says enough).
local function classTag(q, state)
  if not q.classQuest then return nil end
  local mask, mine = q.classMask, state.classMask
  if type(mask) ~= "number" or (type(mine) == "number" and mine > 0 and hasBit(mask, mine)) then
    return state.classFile
  end
  local found
  for i, file in ipairs(CLASS_FILES) do
    if hasBit(mask, 2 ^ (i - 1)) then
      if found then return nil end
      found = file
    end
  end
  return found
end

-- A Contract C row for any quest in the DB (nil otherwise).
function QuestInfo.row(db, questID, state)
  local q = method(db, "quest", questID)
  if type(q) ~= "table" or type(state) ~= "table" then return nil end
  local status, _, short = QuestInfo.availability(db, q, state)
  local g = q.giver or {}
  return {
    questID = q.id,
    name = q.name,
    level = q.level,
    color = ns.Difficulty.color(q.level, state.level, state.greyAtOrBelow),
    state = status == "soon" and "available" or status,
    soon = status == "soon",
    xp = ns.XP.estimate(q, state.level, state.recordedXP),
    giver = { mapID = g.mapID, x = g.x, y = g.y, kind = g.kind, id = g.id },
    yards = ns.Sections.yards(db, state, q, status),
    short = short,
    -- no chain numbers: QuestInfo.tags shows the chain position when it renders the row
    tags = {
      class = classTag(q, state),
      elite = q.elite and true or false,
      group = (q.groupSize and q.groupSize >= 2) and q.groupSize or nil,
      unverified = q.unverified and true or false,
    },
  }
end

-- List order of a row's status: what can be acted on now, then soon, done,
-- then quests the player cannot take.
local STATUS_GROUP = { available = 0, progress = 0, complete = 0, soon = 1, done = 2, unavailable = 3 }
QuestInfo.STATUS_GROUP = STATUS_GROUP -- Search orders its matches by it

function QuestInfo.statusGroup(row)
  if type(row) ~= "table" then return 3 end
  if row.soon then return STATUS_GROUP.soon end
  return STATUS_GROUP[row.state] or 3
end

-- The row's status text ("Horde only", "Completed", "Unlocks at 22", ...) when
-- it cannot be acted on now; nil for available, in-progress and complete rows.
function QuestInfo.statusText(row)
  if QuestInfo.statusGroup(row) == 0 then return nil end
  return row.short
end

-- chainID -> { [index] = questID }, built once per db.
local chainIndexes = setmetatable({}, { __mode = "k" })

local function chainIndex(db)
  local idx = chainIndexes[db]
  if idx then return idx end
  idx = {}
  for _, id in ipairs(method(db, "questIDs") or {}) do
    local q = method(db, "quest", id)
    if type(q) == "table" and q.chain and q.chain.id and q.chain.index then
      local c = idx[q.chain.id]
      if not c then c = {}; idx[q.chain.id] = c end
      c[q.chain.index] = id
    end
  end
  chainIndexes[db] = idx
  return idx
end

-- XP of this chain step and every later step not completed; nil without a
-- chain of 2+ steps or when fewer than 2 steps count.
function QuestInfo.chainXP(db, q, state)
  local chain = type(q) == "table" and q.chain
  if not (chain and chain.id and chain.index and (chain.length or 0) >= 2) then return nil end
  local steps = chainIndex(db)[chain.id]
  if not steps then return nil end
  local total, count = 0, 0
  for index, id in pairs(steps) do
    if index >= chain.index and not (state.completed and state.completed[id]) then
      local sq = id == q.id and q or method(db, "quest", id)
      if type(sq) == "table" then
        total = total + ns.XP.estimate(sq, state.level, state.recordedXP)
        count = count + 1
      end
    end
  end
  if count < 2 then return nil end
  return total
end

local function dungeonName(db, key)
  local d = key and method(db, "dungeon", key)
  return type(d) == "table" and d.name or tostring(key)
end

-- The reason this quest is shown; the first rule that applies wins.
function QuestInfo.why(db, q, state, source)
  source = type(source) == "table" and source or {}
  if ns.Eligibility.logState(state, q.id) == "complete" then
    local who = QuestInfo.npcName(db, q.turnIn)
    return who and Locale.format("It is complete: turn it in to %s.", who)
      or L["It is complete: turn it in to the quest giver."]
  end
  -- the source only explains quests that can still be picked up or are underway
  local status, text = QuestInfo.availability(db, q, state)
  if status ~= "available" and status ~= "soon" and status ~= "progress" then return text end
  local section = source.section
  if section == "later" then
    local good = source.goodAt or ns.Difficulty.goodAt(q)
    return Locale.format("Too high for now — good at level %d.", good)
  end
  if section == "here" then
    if source.yards then
      return Locale.format("Its quest giver is %d yd from you.", math.floor(source.yards + 0.5))
    end
    return L["Its quest giver is close to you."]
  elseif section == "class" then
    local class = QuestInfo.className(state.classFile)
    return class and Locale.format("A %s class quest.", class)
      or L["A class class quest.@@the player's class is not known"]
  elseif section == "chains" then
    local pos = QuestInfo.chainPosition(db, q.id, state)
    if not pos then return L["The next step of a chain you have started."] end
    return Locale.format("The next step of a chain you have started (step %d of %d).", pos.index, pos.length)
  elseif section == "next" then
    local zone = QuestInfo.zoneName(db, q.zone)
    return zone and Locale.format("One of the first quests in %s, your next recommended zone.", zone)
      or L["One of the first quests in that zone, your next recommended zone."]
  end
  if source.stepIndex then
    local text = source.zoneName
      and Locale.format("Step %d of your %s route.", source.stepIndex, tostring(source.zoneName))
      or Locale.format("Step %d of your zone route.", source.stepIndex)
    if (source.others or 0) > 0 then
      text = text .. " " .. Locale.plural(source.others, "Done together with %d other quests there.")
    end
    return text
  end
  if source.dungeon then
    return Locale.format("A quest for %s: pick it up before you go.", dungeonName(db, source.dungeon))
  end
  return text
end

local STATE_WORDS = { available = L["Not picked up yet"], progress = L["In your quest log"],
  complete = L["Ready to turn in"], done = L["Completed"] }

local function placeTitle(db, place)
  local zone = QuestInfo.zoneName(db, place.mapID)
  if place.kind == 2 then return L["An object"] .. (zone and (", " .. zone) or "") end
  if place.kind == 3 then return L["Starts from an item"] end
  local name = QuestInfo.npcName(db, place) or L["Quest giver"]
  return name .. (zone and (", " .. zone) or "")
end

local function turnInPart(db, q)
  local g, t = q.giver, q.turnIn
  if type(t) ~= "table" then return nil end
  if type(g) == "table" and g.kind == t.kind and g.id == t.id then return " · " .. L["turn in to the same NPC"] end
  local name = QuestInfo.npcName(db, t)
  return name and (" · " .. Locale.format("turn in to %s", name)) or nil
end

-- `startText`: the whole status of a quest locked behind its unlock path (pathTexts).
local function giverBox(db, q, state, status, short, startText)
  local place = QuestInfo.place(db, q, state)
  if type(place) ~= "table" then return nil end
  local status_text = startText
  if not status_text then
    local word = STATE_WORDS[status]
    if status == "soon" then word = Locale.format("Unlocks at level %d", q.requiredLevel) end
    status_text = word or short
    local d = dist(db, state, place)
    if d then status_text = status_text .. " · " .. Locale.format("%d yd", math.floor(d + 0.5)) end
    if status ~= "complete" and status ~= "done" then
      status_text = status_text .. (turnInPart(db, q) or "")
    end
  end
  return {
    title = placeTitle(db, place),
    coords = place.x and place.y and Style.coords(place.x, place.y) or nil,
    status = status_text,
    place = { mapID = place.mapID, x = place.x, y = place.y },
  }
end

-- The model of the quest detail page (nil when the quest is not in the DB).
function QuestInfo.detail(db, questID, state, source)
  local q = method(db, "quest", questID)
  local row = QuestInfo.row(db, questID, state)
  if type(q) ~= "table" or not row then return nil end
  local unlock = QuestInfo.unlockPath(db, questID, state)
  local status, _, short, reason = QuestInfo.availability(db, q, state, unlock)
  local startText = reason == "prereq" and (pathTexts(unlock)) or nil
  local d = {
    questID = q.id, title = QuestInfo.questName(q.id, q.name), level = q.level, color = row.color, state = status,
    requiredText = q.requiredLevel and Locale.format("Requires level %d", q.requiredLevel) or nil,
    giver = giverBox(db, q, state, status, short, startText),
    why = QuestInfo.why(db, q, state, source),
    objective = q.objectiveText,
    unlock = unlock,
  }
  -- the chain position counts the quests the Unlock Path counts, with or without a path
  local pos = QuestInfo.chainPosition(db, questID, state)
  if pos then
    d.chainText = QuestInfo.chainText(pos) .. (pos.index == pos.length and (" · " .. L["last step"]) or "")
  end
  -- the chain has its own text; the chips (no db and state: no chain chip) are the other tags
  d.tags = QuestInfo.tags(row, q)
  if row.xp > 0 then d.xpText = Locale.format("~%s XP", Style.number(row.xp)) end
  local chainXP = QuestInfo.chainXP(db, q, state)
  if chainXP and chainXP > row.xp then
    d.chainXpText = Locale.format("~%s XP for the rest of the chain", Style.number(chainXP))
  end
  return d
end

---------------------------------------------------------------------------
-- Mini map model (spec 5.6): the quest's giver, turn-in and objectives on the
-- map that holds most of them.
---------------------------------------------------------------------------
local MERGE_DISTANCE = 0.5 -- map units (0-100)

local function hasXY(p)
  return type(p) == "table" and p.mapID ~= nil and type(p.x) == "number" and type(p.y) == "number"
end

-- "Quest giver: Name", or the bare word without a name.
local function labelFor(db, kind, place)
  local who = QuestInfo.placeName(db, place)
  if kind == "both" then
    return who and Locale.format("Quest giver and turn-in: %s", who) or L["Quest giver and turn-in"]
  elseif kind == "giver" then
    return who and Locale.format("Quest giver: %s", who) or L["Quest giver"]
  end
  return who and Locale.format("Turn in: %s", who) or L["Turn in"]
end

-- Pure. Returns { mapID, mapName (nil for a zone not in the data), points, others, complete,
-- questID, objectiveText }
-- or nil when no point of the quest has coordinates. A giver or turn-in point carries
-- its place (the one its label names); a giver and turn-in close together share one
-- point of kind "giver" with merged = true, which also carries the giver's place
-- (giverPlace). An objective point carries its objective (Contract A field 26,
-- DB-decoded) and is labelled with its name. No player position (no player dot).
function QuestInfo.miniMap(db, q, state)
  if type(q) ~= "table" then return nil end
  local cand = {}
  if hasXY(q.giver) then cand[#cand + 1] = { kind = "giver", place = q.giver } end
  if hasXY(q.turnIn) then cand[#cand + 1] = { kind = "turnin", place = q.turnIn } end
  for _, p in ipairs(q.points or {}) do
    if hasXY(p) then cand[#cand + 1] = { kind = "objective", place = p } end
  end
  if #cand == 0 then return nil end

  local counts, order = {}, {}
  for _, c in ipairs(cand) do
    local id = c.place.mapID
    if not counts[id] then counts[id] = 0; order[#order + 1] = id end
    counts[id] = counts[id] + 1
  end
  -- most candidates wins; a tie goes to the giver's map, then the turn-in's
  -- (the candidates are in that order)
  local mapID, best = nil, 0
  for _, id in ipairs(order) do
    if counts[id] > best then mapID, best = id, counts[id] end
  end

  local giver, turnin
  local points = {}
  for _, c in ipairs(cand) do
    if c.place.mapID == mapID then
      if c.kind == "giver" then giver = c.place
      elseif c.kind == "turnin" then turnin = c.place end
    end
  end
  if giver and turnin and math.abs(giver.x - turnin.x) <= MERGE_DISTANCE
    and math.abs(giver.y - turnin.y) <= MERGE_DISTANCE then
    points[#points + 1] = { kind = "giver", merged = true, x = giver.x, y = giver.y, place = turnin,
      giverPlace = giver, label = labelFor(db, "both", turnin) }
  else
    if giver then points[#points + 1] = { kind = "giver", x = giver.x, y = giver.y, place = giver,
      label = labelFor(db, "giver", giver) } end
    if turnin then points[#points + 1] = { kind = "turnin", x = turnin.x, y = turnin.y, place = turnin,
      label = labelFor(db, "turnin", turnin) } end
  end
  local others, otherIdx = {}, {}
  local objectivePoints = {}
  for _, c in ipairs(cand) do
    local p = c.place
    if p.mapID == mapID then
      if c.kind == "objective" then
        local o = type(p.objective) == "table" and p.objective or nil
        objectivePoints[#objectivePoints + 1] = { kind = "objective", x = p.x, y = p.y,
          label = QuestInfo.objectiveName(o) or L["Objective"], objective = o, order = #objectivePoints + 1 }
      end
    else
      local o = otherIdx[p.mapID]
      if not o then
        o = { mapID = p.mapID, name = QuestInfo.zoneName(db, p.mapID) or Locale.format("map %s", tostring(p.mapID)), count = 0 }
        otherIdx[p.mapID] = o
        others[#others + 1] = o
      end
      o.count = o.count + 1
    end
  end

  -- the dots of one objective together, in objective order (unknown ones last); stable
  table.sort(objectivePoints, function(a, b)
    local ia = a.objective and a.objective.index or math.huge
    local ib = b.objective and b.objective.index or math.huge
    if ia ~= ib then return ia < ib end
    return a.order < b.order
  end)
  for _, p in ipairs(objectivePoints) do
    p.order = nil
    points[#points + 1] = p
  end

  local mm = { mapID = mapID, mapName = QuestInfo.zoneName(db, mapID), points = points, others = others,
    questID = q.id, objectiveText = q.objectiveText,
    objectiveTotal = type(q.objectives) == "table" and #q.objectives or nil }
  local _, complete = QuestInfo.place(db, q, state)
  mm.complete = complete and true or false
  return mm
end

local function nonEmpty(s)
  return type(s) == "string" and s ~= "" and s or nil
end

-- name and its NPC's ID (nil when the data has none), or nil without a name.
local function npcMark(name, id)
  name = nonEmpty(name)
  if not name then return nil end
  return name, id
end

-- Pure but for the names (the client's, or the `names` resolver's). The NPC a
-- Shift+click on a mini map point marks (design 2026-11-28, Calls settled 8): its
-- name and NPC ID, or nil. A giver or turn-in point at an NPC gives that NPC; a kill or
-- talk-to objective (kind 1) its NPC; an item objective (kind 3) its drop source when
-- that is exactly one NPC, whose ID is the data's fromIds[1] (without it, no ID: Mark.markable
-- then marks it on an English client only). Objects, other objectives and unknown names
-- give nil, and so does a merged giver and turn-in point whose giver is someone else
-- (the world map's rule for a pin that merges two NPCs).
function QuestInfo.markName(db, point, names)
  if type(point) ~= "table" then return nil end
  if point.kind == "giver" or point.kind == "turnin" then
    local place = point.place
    if type(place) ~= "table" or place.kind ~= 1 then return nil end
    if point.merged then
      local giver = point.giverPlace
      if not (type(giver) == "table" and giver.kind == place.kind and giver.id == place.id) then return nil end
    end
    return npcMark(QuestInfo.placeName(db, place, names), place.id)
  end
  local o = point.kind == "objective" and point.objective or nil
  if type(o) ~= "table" then return nil end
  if o.kind == 1 then return npcMark(nameOf(names, "npc", o.id, o.name), o.id) end
  if o.kind == 3 and o.fromKind == 1 and type(o.from) == "table" and #o.from == 1 and not o.fromMore then
    local id = type(o.fromIds) == "table" and o.fromIds[1] or nil
    return npcMark(id and nameOf(names, "npc", id, o.from[1]) or o.from[1], id)
  end
  return nil
end

---------------------------------------------------------------------------
-- Objectives (Contract A field 26): live progress and the mini map tooltip.
---------------------------------------------------------------------------
local LIGHT = { 0.8, 0.8, 0.8 }
local GREY = { 0.62, 0.62, 0.62 }
local DONE = { 0.1, 1, 0.1 }
local KIND_WORDS = { [1] = L["Kill"], [2] = L["Object · use or collect"], [3] = L["Item"], [4] = L["Objective"] }

-- C_QuestLog.GetQuestObjectives(questID) for a quest in the player's log, else nil.
-- Fail-soft: a missing or failing API reads as no live data.
function QuestInfo.liveObjectives(questID)
  local log = type(C_QuestLog) == "table" and C_QuestLog or nil
  if not (log and questID) or not call(log.GetLogIndexForQuestID, questID) then return nil end
  local list = call(log.GetQuestObjectives, questID)
  return type(list) == "table" and list or nil
end

-- A live objective's text is "Name: 3/8" or, count first, "3/8 Name" (kills: "... slain").
local SUFFIX, PREFIX = ":?%s*(%d+)%s*/%s*(%d+)%s*$", "^%s*(%d+)%s*/%s*(%d+)%s*"

local function counts(entry)
  local have, need = tonumber(entry.numFulfilled), tonumber(entry.numRequired)
  if not (have and need) and type(entry.text) == "string" then
    local h, n = entry.text:match(SUFFIX)
    if not h then h, n = entry.text:match(PREFIX) end
    have, need = have or tonumber(h), need or tonumber(n)
  end
  return have, need
end

local fold = ns.Util.fold

local function liveLabel(text)
  return fold((text:gsub(SUFFIX, ""):gsub(PREFIX, "")))
end

local LIVE_TYPE = { [1] = "monster", [2] = "object", [3] = "item" }

local function progressOf(e)
  local have, need = counts(e)
  if not need then return nil end
  have = have or 0
  return { have = have, need = need, done = e.finished == true or have >= need }
end

-- The live entry whose label is one of the folded `keys`: an exact label wins; several
-- partial matches are ambiguous (nil).
local function findByName(list, keys, wantType)
  local exact, partial = nil, {}
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.text) == "string" and (not wantType or e.type == wantType) then
      local label = liveLabel(e.text)
      local hit, part = false, false
      for _, key in ipairs(keys) do
        if label == key or label == key .. " slain" then hit = true
        elseif label:find(key, 1, true) then part = true end
      end
      if hit then exact = exact or e elseif part then partial[#partial + 1] = e end
    end
  end
  return exact or (#partial == 1 and partial[1]) or nil
end

-- The live entry of the objective called `name` (its text holds the name; "Name: 3/8",
-- "3/8 Name", "Name slain: 3/8"), with type `wantType` when given. An exact label wins;
-- several partial matches are ambiguous (nil). Returns { have, need, done } or nil.
-- `objective` (field-26 entry) adds the client's name of its NPC or item to the names
-- tried, and a fallback by position (objective.index in the live list) when the live
-- list and the data's objectives are the same length (`total`, or objective.total) and the
-- live type fits the kind (not on an English client, where names always match); kind 4 is never matched by position.
function QuestInfo.liveProgress(list, name, wantType, objective, total)
  if type(list) ~= "table" then return nil end
  local keys = {}
  if type(name) == "string" and name ~= "" then keys[1] = fold(name) end
  local o = type(objective) == "table" and objective or nil
  if o and (o.kind == 1 or o.kind == 3) and o.id then
    local kind = o.kind == 1 and "npc" or "item"
    local local_ = ns.Util.name(kind, o.id, nil)
    if type(local_) == "string" and local_ ~= "" and ns.Util.nameKnown(kind, o.id) then
      keys[#keys + 1] = fold(local_)
    end
  end
  if #keys == 0 and not o then return nil end
  local e = #keys > 0 and findByName(list, keys, wantType) or nil
  if not e and o and LIVE_TYPE[o.kind] and Locale.code ~= "enUS" then
    total = tonumber(total or o.total)
    local at = list[tonumber(o.index)]
    if total and total == #list and type(at) == "table" and at.type == LIVE_TYPE[o.kind]
      and (not wantType or at.type == wantType) then
      e = at
    end
  end
  return e and progressOf(e) or nil
end

local function says(text, ...)
  if type(text) ~= "string" then return false end
  local low = text:lower()
  for _, word in ipairs({ ... }) do
    if low:find("%f[%a]" .. word .. "%f[%A]") then return true end
  end
  return false
end

-- An NPC objective without a count whose quest text says speak or talk: a talk-to.
function QuestInfo.isTalkTo(o, objectiveText)
  return o.kind == 1 and o.count == nil and says(objectiveText, "speak", "talk")
end

-- "Item · 8 needed", "Kill · 10 needed", "Talk to", "Object · use or collect", "Objective".
function QuestInfo.objectiveKind(o, need, objectiveText)
  if QuestInfo.isTalkTo(o, objectiveText) then return L["Talk to"] end
  local text = KIND_WORDS[o.kind] or L["Objective"]
  if need then text = text .. " · " .. Locale.format("%d needed", need) end
  return text
end

-- "Drops from: Young Wolf, Timber Wolf, …" / "Found in: Old Crate", or nil.
-- NPC sources show in the client's language when the data has their ids (fromIds); `names` is
-- the optional resolver of the helpers above.
function QuestInfo.objectiveSources(o, names)
  if type(o.from) ~= "table" or #o.from == 0 then return nil end
  local list = {}
  local ids = o.fromKind == 1 and type(o.fromIds) == "table" and o.fromIds or nil
  for i = 1, math.min(#o.from, 3) do
    local name = tostring(o.from[i])
    list[i] = ids and ids[i] and tostring(nameOf(names, "npc", ids[i], name)) or name
  end
  if o.fromMore or #o.from > 3 then list[#list + 1] = "…" end
  list = table.concat(list, ", ")
  if o.fromKind == 2 then return Locale.format("Found in: %s", list) end
  return Locale.format("Drops from: %s", list)
end

-- Tooltip lines { {text, r, g, b}, ... } of an objective dot. `point` is a mini map
-- model point, `model` the mini map model (its objectiveText), `live` the quest's
-- live objectives (QuestInfo.liveObjectives) or nil. Live counts win over the data.
function QuestInfo.objectiveTooltip(point, model, live)
  local o = type(point.objective) == "table" and point.objective or nil
  local lines = { { QuestInfo.objectiveName(o) or L["Objective"], 1, 1, 1 } }
  if o then
    local progress = QuestInfo.liveProgress(live, o.name, nil, o, model and model.objectiveTotal)
    lines[#lines + 1] = { QuestInfo.objectiveKind(o, (progress and progress.need) or o.count,
      model and model.objectiveText), LIGHT[1], LIGHT[2], LIGHT[3] }
    local sources = QuestInfo.objectiveSources(o)
    if sources then lines[#lines + 1] = { sources, LIGHT[1], LIGHT[2], LIGHT[3] } end
    if progress then
      local c = progress.done and DONE or { 1, 1, 1 }
      lines[#lines + 1] = { Locale.format("Progress: %d/%d", progress.have, progress.need), c[1], c[2], c[3] }
    end
  end
  lines[#lines + 1] = { string.format("%.1f, %.1f", tonumber(point.x) or 0, tonumber(point.y) or 0)
    .. " · " .. L["Click: set waypoint"], GREY[1], GREY[2], GREY[3] }
  return lines
end
