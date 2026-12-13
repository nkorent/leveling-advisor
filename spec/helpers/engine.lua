-- Engine spec helper.
--   load()   -> fresh ns with every existing engine file loaded in TOC order
--               (files not written yet are skipped).
--   data()   -> Data table from spec/fixtures/data_small.lua. The fixture is
--               run like a generated addon file, as chunk("LevelingAdvisor", ns)
--               into a fresh ns (so it starts with `local _, ns = ...` and sets
--               ns.Data); data() returns ns.Data. Loaded lazily on call.
--   states   -> S18/S20/H20 from spec.helpers.states, loaded lazily on access.
--   dbWith(ns, edit) -> ns.DB over a fresh data() after edit(data); edit gets the whole Data
--               table (data.quests, data.zones, data.dungeons, ...).
--   copyRec(r) -> a shallow copy of a record (a quest row to add or change in dbWith).
--   busiestZone(db) -> the zone with the most quests (the first in zoneIDs order on a tie).
--   exists(path), DATA_FILES, haveData(), loadData(ns) -> the generated Data/ guard of the real-data
--               specs: the file list, whether every file is present, and loading them into ns.
--   seconds(ns, db, steps, start, opts) -> the seconds to play steps in the route cost model.
--   rng(seed)  -> a seeded generator: each call gives the next number in [0, 1).
-- Record shapes: steps have `actions` = list of {questID, kind}; sections have
-- `key` and `rows` (each with `questID`); dungeons have `pickups` (questID).
local ADDON = "LevelingAdvisor"
local DIR = ADDON
local chunkOf = require("spec.helpers.chunk")

local FILES = {
  "Core/Locale.lua", "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua", "Engine/XP.lua",
  "Engine/Geo.lua", "Engine/Detours.lua", "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua",
  "Engine/Travel.lua", "Engine/Passes.lua", "Engine/Journey.lua", "Engine/JourneyOrder.lua", "Engine/Candidates.lua",
  "Engine/ZoneScore.lua", "Engine/Sections.lua", "Engine/Dungeons.lua", "Engine/Route.lua", "Engine/Guided.lua",
  "Engine/RouteImprove.lua", "Engine/WalkGraph.lua", "Engine/WalkRoute.lua", "Engine/Estimate.lua",
  "Engine/Along.lua", "Engine/Training.lua", "Engine/Vendoring.lua", "Engine/Engine.lua", "Engine/Forecast.lua",
}

local function exists(path)
  local f = io.open(path, "r")
  if f then f:close() end
  return f ~= nil
end

local M = {}

M.exists = exists
M.DATA_FILES = { "Meta", "Zones", "NPCs", "Dungeons", "Quests", "Detours", "Spawns", "Trainers", "Vendors", "Guides" }

-- The seconds to play steps from start (nil: from the first step) in the route cost model
-- (RouteImprove.legSeconds and actionSeconds): what the specs compare routes by.
function M.seconds(ns, db, steps, start, opts)
  local total, prev, per = 0, start, ns.RouteImprove.actionSeconds(opts)
  for _, s in ipairs(steps) do
    total = total + ns.RouteImprove.legSeconds(db, prev, s, opts) + per * #(s.actions or {})
    prev = s
  end
  return total
end

function M.haveData()
  for _, f in ipairs(M.DATA_FILES) do
    if not exists(DIR .. "/Data/" .. f .. ".lua") then return false end
  end
  return true
end

-- Run every generated Data file into ns, the way the client loads the TOC.
function M.loadData(ns)
  for _, f in ipairs(M.DATA_FILES) do
    chunkOf(DIR .. "/Data/" .. f .. ".lua")(ADDON, ns)
  end
  return ns
end

function M.load()
  local ns = {}
  for _, f in ipairs(FILES) do
    local path = DIR .. "/" .. f
    if exists(path) then chunkOf(path)(ADDON, ns) end
  end
  return ns
end

function M.data()
  local ns = {}
  chunkOf("spec/fixtures/data_small.lua")(ADDON, ns)
  return ns.Data
end

M.states = setmetatable({}, { __index = function(t, k)
  local s = require("spec.helpers.states")
  for key, v in pairs(s) do rawset(t, key, v) end
  return rawget(t, k)
end })

function M.dbWith(ns, edit)
  local data = M.data()
  edit(data)
  return ns.DB.new(data)
end

function M.copyRec(r)
  local out = {}
  for k, v in pairs(r) do out[k] = v end
  return out
end

function M.busiestZone(db)
  local busiest, most = nil, -1
  for _, id in ipairs(db:zoneIDs()) do
    local n = #db:questsInZone(id)
    if n > most then busiest, most = id, n end
  end
  return busiest
end

-- The specs' LCG (seed = (seed * 1103515245 + 12345) % 2^31): the same seed gives the same
-- numbers on every run.
function M.rng(seed)
  return function()
    seed = (seed * 1103515245 + 12345) % 2147483648
    return seed / 2147483648
  end
end

function M.with(base, overrides)
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(overrides or {}) do out[k] = v end
  return out
end

function M.ids(section)
  local out = {}
  for i, row in ipairs(section.rows) do out[i] = row.questID end
  return out
end

function M.keys(sections)
  local out = {}
  for i, s in ipairs(sections) do out[i] = s.key end
  return out
end

-- The first element of list that pred accepts, and its index; nil when none does.
local function first(list, pred)
  for i, v in ipairs(list) do
    if pred(v) then return v, i end
  end
  return nil
end

function M.find(sections, key)
  return (first(sections, function(s) return s.key == key end))
end

function M.stepOf(steps, questID, kind)
  local _, i = first(steps, function(step)
    return first(step.actions, function(a) return a[1] == questID and a[2] == kind end) ~= nil
  end)
  return i
end

function M.candidateFor(candidates, questID)
  return (first(candidates, function(c) return c.quest.id == questID end))
end

function M.pickupFor(dungeon, questID)
  return (first(dungeon.pickups, function(p) return p.questID == questID end))
end

-- Every row's questID across all sections, in display order.
function M.rowIDs(sections)
  local out = {}
  for _, section in ipairs(sections) do
    for _, row in ipairs(section.rows) do out[#out + 1] = row.questID end
  end
  return out
end

function M.pickupIDs(dungeon)
  local out = {}
  for i, p in ipairs(dungeon.pickups) do out[i] = p.questID end
  return out
end

return M
