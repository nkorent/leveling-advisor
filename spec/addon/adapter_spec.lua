local addon = require("spec.helpers.addon")
local H = require("spec.helpers.engine")

local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua" }

local function fakeApi(over)
  local api = {
    faction = function() return "Alliance" end,
    race = function() return 4 end,
    class = function() return "DRUID", 11 end,
    level = function() return 18 end,
    xp = function() return 4500 end,
    xpMax = function() return 7300 end,
    mapID = function() return 1439 end,
    position = function() return 0.374, 0.401 end,
    completed = function() return { 965, 1000 } end,
    logEntries = function() return { [966] = { complete = false }, [4730] = { complete = true } } end,
    greyAtOrBelow = function() return nil end,
  }
  for k, v in pairs(over or {}) do api[k] = v end
  return api
end

local function setup()
  local ns, env = addon.load(FILES)
  ns.db = { settings = {}, recorder = { xp = { [966] = { [18] = 700 } } } }
  return ns, env
end

describe("Adapter.snapshot", function()
  it("builds Contract B for a level-18 Night Elf Druid", function()
    local ns = setup()
    local chardb = { ignored = { [55] = true } }
    local s = ns.Adapter.snapshot(fakeApi(), ns.db, chardb)
    assert.equals("Alliance", s.faction)
    assert.equals(8, s.raceMask)
    assert.equals(1024, s.classMask)
    assert.equals("DRUID", s.classFile)
    assert.equals(18, s.level)
    assert.equals(4500, s.xp)
    assert.equals(7300, s.xpMax)
    assert.equals(1439, s.mapID)
    assert.equals(37.4, s.x)
    assert.equals(40.1, s.y)
    assert.is_false(s.log[966].complete)
    assert.is_true(s.log[4730].complete)
    assert.is_true(s.completed[965])
    assert.equals(ns.db.recorder.xp, s.recordedXP)
    assert.same({ elite = true, dungeons = true }, s.settings)
  end)

  it("returns a new table each call", function()
    local ns = setup()
    local a = ns.Adapter.snapshot(fakeApi(), ns.db, { ignored = {} })
    local b = ns.Adapter.snapshot(fakeApi(), ns.db, { ignored = {} })
    assert.are_not.equal(a, b)
  end)

  it("leaves mapID, x, y nil in an instance and never calls position", function()
    local ns = setup()
    local called = 0
    local api = fakeApi({
      mapID = function() return nil end,
      position = function() called = called + 1; return 0.1, 0.2 end,
    })
    local s = ns.Adapter.snapshot(api, ns.db, { ignored = {} })
    assert.is_nil(s.mapID)
    assert.is_nil(s.x)
    assert.is_nil(s.y)
    assert.equals(0, called)
  end)

  it("keeps mapID with nil x/y when the position is unavailable (instance map)", function()
    local ns = addon.load({
      "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua",
      "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua", "Engine/XP.lua",
      "Engine/Geo.lua", "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua",
      "Engine/Travel.lua", "Engine/Candidates.lua", "Engine/ZoneScore.lua",
      "Engine/Sections.lua", "Engine/Dungeons.lua", "Engine/Route.lua",
      "Engine/RouteImprove.lua", "Engine/Engine.lua",
    })
    ns.db = { settings = {}, recorder = { xp = {} } }
    local api = fakeApi({
      mapID = function() return 227 end, -- an instance uiMapID
      position = function() return nil end,
    })
    local s = ns.Adapter.snapshot(api, ns.db, { ignored = {} })
    assert.equals(227, s.mapID)
    assert.is_nil(s.x)
    assert.is_nil(s.y)
    local rec = ns.Engine.compute(ns.DB.new(H.data()), s)
    assert.is_table(rec)
    assert.is_table(rec.zones)
    assert.is_table(rec.sections)
    assert.is_true(rec.dungeon == nil or type(rec.dungeon) == "table")
  end)

  it("drops a Neutral faction", function()
    local ns = setup()
    local s = ns.Adapter.snapshot(fakeApi({ faction = function() return "Neutral" end }), ns.db, { ignored = {} })
    assert.is_nil(s.faction)
  end)

  it("maps the Forever Skyborne races to their ChrRaces bits (race only)", function()
    local ns = setup()
    local function masks(raceID, classID)
      local s = ns.Adapter.snapshot(fakeApi({
        race = function() return raceID end,
        class = function() return "WARRIOR", classID end,
      }), ns.db, { ignored = {} })
      return s.raceMask, s.classMask
    end
    assert.equals(2 ^ 32, (masks(95, 1)))          -- High Order Skyborne
    assert.equals(2 ^ 33, (masks(96, 1)))          -- Windshaper Skyborne
    assert.equals(4294967296, (masks(95, 1)))      -- exact, not a 32-bit wrap
    assert.equals(256, (masks(9, 1)))              -- Goblin: 2^(id-1)
    assert.equals(1, (masks(1, 1)))
    local _, classMask = masks(95, 11)
    assert.equals(1024, classMask)                 -- the class mask stays 2^(id-1)
  end)

  it("gives nil masks when race or class are unknown", function()
    local ns = setup()
    local s = ns.Adapter.snapshot(fakeApi({
      race = function() return nil end,
      class = function() return nil end,
    }), ns.db, { ignored = {} })
    assert.is_nil(s.raceMask)
    assert.is_nil(s.classMask)
  end)

  it("copies ignored", function()
    local ns = setup()
    local chardb = { ignored = { [55] = true } }
    local s = ns.Adapter.snapshot(fakeApi(), ns.db, chardb)
    assert.is_true(s.ignored[55])
    s.ignored[56] = true
    assert.is_nil(chardb.ignored[56])
  end)

  it("feeds Engine.compute from an instance snapshot (Review Focus 2)", function()
    local ns = addon.load({
      "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua",
      "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua", "Engine/XP.lua",
      "Engine/Geo.lua", "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua",
      "Engine/Travel.lua", "Engine/Candidates.lua", "Engine/ZoneScore.lua",
      "Engine/Sections.lua", "Engine/Dungeons.lua", "Engine/Route.lua",
      "Engine/RouteImprove.lua", "Engine/Engine.lua",
    })
    ns.db = { settings = {}, recorder = { xp = {} } }
    local api = fakeApi({ mapID = function() return nil end })
    local s = ns.Adapter.snapshot(api, ns.db, { ignored = {} })
    local rec = ns.Engine.compute(ns.DB.new(H.data()), s)
    assert.is_table(rec)
    assert.is_table(rec.zones)
    assert.is_table(rec.sections)
    assert.is_true(rec.dungeon == nil or type(rec.dungeon) == "table")
  end)
end)

describe("Adapter.realApi", function()
  it("is fail-soft when every WoW global is missing", function()
    local ns = addon.load(FILES, { UnitFactionGroup = false })
    local api = ns.Adapter.realApi()
    assert.is_nil(api.faction())
    assert.is_nil(api.race())
    assert.is_nil(api.class())
    assert.is_nil(api.level())
    assert.is_nil(api.mapID())
    assert.is_nil(api.position(1))
    assert.same({}, api.completed())
    assert.same({}, api.logEntries())
    assert.is_nil(api.greyAtOrBelow())
  end)

  it("reads the WoW API and skips headers and hidden entries", function()
    local infos = {
      { questID = 1, isHeader = true },
      { questID = 966, isComplete = false },
      { questID = 2, isHidden = true },
      { questID = 4730, isComplete = false },
    }
    local ns = addon.load(FILES, {
      UnitRace = function() return "Night Elf", "NightElf", 4 end,
      UnitClass = function() return "Druid", "DRUID", 11 end,
      UnitLevel = function() return 18 end,
      C_Map = {
        GetBestMapForUnit = function() return 1439 end,
        GetPlayerMapPosition = function() return { GetXY = function() return 0.374, 0.401 end } end,
      },
      C_QuestLog = {
        GetAllCompletedQuestIDs = function() return { 965 } end,
        GetNumQuestLogEntries = function() return #infos end,
        GetInfo = function(i) return infos[i] end,
        IsComplete = function(id) return id == 4730 end,
      },
    })
    local api = ns.Adapter.realApi()
    assert.equals(4, api.race())
    local cname, cid = api.class()
    assert.equals("DRUID", cname)
    assert.equals(11, cid)
    assert.equals(18, api.level())
    assert.equals(1439, api.mapID())
    assert.equals(0.374, api.position(1439))
    assert.same({ 965 }, api.completed())
    local log = api.logEntries()
    assert.is_nil(log[1])
    assert.is_nil(log[2])
    assert.is_false(log[966].complete)
    assert.is_true(log[4730].complete)
  end)

  it("a snapshot walks the quest log once (its entries and the grey level)", function()
    local infos = {
      { questID = 1, isHeader = true },
      { questID = 966, level = 18 },
      { questID = 4730, level = 12 },
    }
    local counts = { num = 0, info = 0 }
    local ns = addon.load(FILES, {
      UnitLevel = function() return 18 end,
      UnitQuestTrivialLevelRange = function() return 5 end,
      C_QuestLog = {
        GetNumQuestLogEntries = function() counts.num = counts.num + 1; return #infos end,
        GetInfo = function(i) counts.info = counts.info + 1; return infos[i] end,
        IsComplete = function(id) return id == 4730 end,
        IsQuestTrivial = function(id) return id == 4730 end,
      },
    })
    ns.db = { settings = {} }
    local s = ns.Adapter.snapshot(ns.Adapter.realApi(), ns.db, {}, nil)
    assert.same({ num = 1, info = 3 }, counts)
    assert.same({ [966] = { complete = false }, [4730] = { complete = true } }, s.log)
    assert.equal(12, s.greyAtOrBelow)
    -- the next snapshot (a new api) reads the log again
    ns.Adapter.snapshot(ns.Adapter.realApi(), ns.db, {}, nil)
    assert.same({ num = 2, info = 6 }, counts)
  end)

  it("returns {} when the log iteration throws", function()
    local ns = addon.load(FILES, {
      C_QuestLog = {
        GetNumQuestLogEntries = function() return 1 end,
        GetInfo = function() error("boom") end,
      },
    })
    assert.same({}, ns.Adapter.realApi().logEntries())
  end)
end)

describe("Adapter grey level", function()
  it("greyLevel", function()
    local ns = addon.load(FILES)
    local g = ns.Adapter.greyLevel
    assert.equal(32, g(38, 5, {}))
    assert.is_nil(g(38, nil, {}))
    assert.is_nil(g(38, 0, { { level = 33, trivial = true } }))
    assert.equal(33, g(38, 5, { { level = 33, trivial = true } }))
    assert.equal(31, g(38, 5, { { level = 32, trivial = false } }))
    assert.equal(32, g(38, 5, { { level = 20, trivial = true }, { level = 40, trivial = nil } }))
  end)

  it("realApi.greyAtOrBelow reads UnitQuestTrivialLevelRange and the log", function()
    local infos = {
      { questID = 1, isHeader = true, level = 99 },
      { questID = 7, level = 33 },
      { questID = 8, level = 40 },
    }
    local ns = addon.load(FILES, {
      UnitLevel = function() return 38 end,
      UnitQuestTrivialLevelRange = function() return 5 end,
      C_QuestLog = {
        GetNumQuestLogEntries = function() return #infos end,
        GetInfo = function(i) return infos[i] end,
        IsQuestTrivial = function(id) return id == 7 end,
      },
    })
    assert.equal(33, ns.Adapter.realApi().greyAtOrBelow())
  end)

  it("realApi.greyAtOrBelow works without a log and fails soft", function()
    local ns = addon.load(FILES, {
      UnitLevel = function() return 38 end,
      UnitQuestTrivialLevelRange = function() return 5 end,
    })
    assert.equal(32, ns.Adapter.realApi().greyAtOrBelow())
  end)
end)

-- 0.6.1 Task 13: per-objective progress (Contract B `objectives`), keyed by the data's
-- objective index (field 26), each found in the client's list the way the task box finds it
-- (QuestInfo.liveProgress). Needs the whole addon (QuestInfo) and the quest data.
describe("Adapter per-objective progress", function()
  local ui = require("spec.helpers.ui")
  -- 9301: two objectives (Thistle Boar x8, Grell x6) in the data's order
  local function patch(data)
    data.quests[9301] = { "Two Places", 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 45.0, 45.0 },
      { 1, 3002, 1439, 45.0, 45.0 }, { { 1439, 70.0, 70.0, 1 }, { 1439, 20.0, 80.0, 2 } }, "Kill them.", nil, nil,
      1000, 1, nil, nil, nil, nil, nil, nil, nil, { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } } }
    -- 9302: a kill and an item objective
    data.quests[9302] = { "Boar and Earring", 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 45.0, 45.0 },
      { 1, 3002, 1439, 45.0, 45.0 }, { { 1439, 70.0, 70.0, 1 }, { 1439, 20.0, 80.0, 2 } }, "Kill and bring.", nil, nil,
      1000, 1, nil, nil, nil, nil, nil, nil, nil, { { 1, 601, "Thistle Boar", 8 }, { 3, 603, "Grell Earring", 6 } } }
  end
  local function load(code)
    -- no state: fake.setState would replace the real snapshot
    local opts = { state = false, chardb = { settings = { guide = false } }, patch = patch }
    if code then opts.globals = { GetLocale = function() return code end } end
    local ns = ui.load(opts)
    return ns
  end
  local function api(live)
    return fakeApi({
      logEntries = function() return { [9301] = { complete = false }, [966] = { complete = false } } end,
      objectives = function(id) return live[id] end,
    })
  end
  -- the client lists Grell first: the name finds each one
  local LIVE = { [9301] = {
    { text = "Grell slain: 6/6", type = "monster", finished = true, numFulfilled = 6, numRequired = 6 },
    { text = "Thistle Boar slain: 3/8", type = "monster", finished = false, numFulfilled = 3, numRequired = 8 },
  } }

  it("keys each objective by the data's index", function()
    local ns = load()
    local s = ns.Adapter.snapshot(api(LIVE), ns.db, ns.chardb, ns.Advisor.db)
    assert.same({ [1] = { have = 3, need = 8, finished = false }, [2] = { have = 6, need = 6, finished = true } },
      s.log[9301].objectives)
    assert.is_false(s.log[9301].complete)
    -- 966's live list is unknown: no per-objective progress, the whole-quest rule
    assert.is_nil(s.log[966].objectives)
  end)

  -- Minor 7: off enUS a position match decides the route only when its live type is unique
  -- in the list; a name match always does. (The task box and tooltips keep the fallback.)
  it("off enUS an unknown name is found by its position when its type is unique in the list", function()
    local ns = load("deDE")
    local live = { [9302] = {
      { text = "Distelwildschwein getötet: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
      { text = "Grellohrring: 2/6", type = "item", finished = false, numFulfilled = 2, numRequired = 6 },
    } }
    local a = api(live)
    a.logEntries = function() return { [9302] = { complete = false } } end
    local s = ns.Adapter.snapshot(a, ns.db, ns.chardb, ns.Advisor.db)
    assert.same({ [1] = { have = 8, need = 8, finished = true }, [2] = { have = 2, need = 6, finished = false } },
      s.log[9302].objectives)
  end)

  it("off enUS a position match of a type listed twice decides nothing", function()
    local ns = load("deDE")
    local live = { [9301] = {
      { text = "Distelwildschwein getötet: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
      { text = "Knurrer getötet: 2/6", type = "monster", finished = false, numFulfilled = 2, numRequired = 6 },
    } }
    local s = ns.Adapter.snapshot(api(live), ns.db, ns.chardb, ns.Advisor.db)
    assert.is_nil(s.log[9301].objectives)
    -- the display fallback still finds it
    local q = ns.Advisor.db:quest(9301)
    assert.same({ have = 8, need = 8, done = true },
      ns.UI.QuestInfo.liveProgress(live[9301], q.objectives[1].name, nil, q.objectives[1], q.objectives))
  end)

  it("is fail-soft: no objectives API, no quest data, a failing API or no matcher", function()
    local ns = load()
    local s = ns.Adapter.snapshot(fakeApi({ logEntries = function() return { [9301] = { complete = false } } end }),
      ns.db, ns.chardb, ns.Advisor.db)
    assert.same({ complete = false }, s.log[9301])
    s = ns.Adapter.snapshot(api(LIVE), ns.db, ns.chardb, nil)
    assert.same({ complete = false }, s.log[9301])
    local broken = api(LIVE)
    broken.objectives = function() error("boom") end
    s = ns.Adapter.snapshot(broken, ns.db, ns.chardb, ns.Advisor.db)
    assert.same({ complete = false }, s.log[9301])
    ns.UI.QuestInfo = nil
    s = ns.Adapter.snapshot(api(LIVE), ns.db, ns.chardb, ns.Advisor.db)
    assert.same({ complete = false }, s.log[9301])
  end)

  it("the advisor's snapshot carries it", function()
    local ns, env, fake = ui.load({ state = false, chardb = { settings = { guide = false } }, patch = patch })
    ns.Advisor.api = api(LIVE)
    ns.Advisor.compute()
    assert.is_true(ns.Advisor.last.state.log[9301].objectives[2].finished)
  end)

  it("realApi.objectives reads C_QuestLog.GetQuestObjectives, fail-soft", function()
    local ns = addon.load(FILES, { C_QuestLog = { GetQuestObjectives = function(id) return LIVE[id] end } })
    assert.equal(LIVE[9301], ns.Adapter.realApi().objectives(9301))
    assert.is_nil(ns.Adapter.realApi().objectives(1))
    ns = addon.load(FILES, { C_QuestLog = {} })
    assert.is_nil(ns.Adapter.realApi().objectives(9301))
  end)
end)
