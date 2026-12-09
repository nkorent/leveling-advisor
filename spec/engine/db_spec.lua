local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.data())

describe("DB", function()
  it("decodes positional quest fields", function()
    local q = db:quest(4763)
    assert.equals("The Blackwood Corrupted", q.name)
    assert.equals(15, q.requiredLevel); assert.equals(18, q.level)
    assert.same({ kind = 1, id = 3649, mapID = 1439, x = 37.4, y = 40.1 }, q.giver)
    assert.same({ kind = 1, id = 3649, mapID = 1439, x = 37.4, y = 40.1 }, q.turnIn)
    assert.same({ 4762 }, q.prereq.all); assert.same({}, q.prereq.any)
    assert.equals(15204, q.rewards.choice[1][1])
    assert.same({ { mapID = 1439, x = 52.5, y = 33.4 } }, q.points)
    assert.is_nil(q.chain)
  end)
  it("decodes chain, prereqs and empty tables", function()
    assert.same({ id = 965, index = 2, length = 6 }, db:quest(966).chain)
    local q = db:quest(1081)
    assert.same({}, q.prereq.all); assert.same({}, q.prereq.any)
    assert.same({}, q.exclusiveTo); assert.same({}, q.points)
    assert.same({ 7004, 965 }, db:quest(7003).prereq.any)
    assert.same({ 965 }, db:quest(7005).exclusiveTo)
    assert.equals(966, db:quest(7006).breadcrumbOf)
    assert.is_nil(db:quest(7007).requiredLevel)
    assert.equals(15, db:quest(7008).requiredMaxLevel)
    assert.is_nil(db:quest(7003).requiredMaxLevel)
  end)
  it("decodes an object place name", function()
    local data = H.data()
    local r = {}
    for k, v in pairs(data.quests[4763]) do r[k] = v end
    r[11] = { 2, 31, 1429, 50, 60, "Wanted Poster" }
    data.quests[7010] = r
    local d = ns.DB.new(data)
    assert.equals("Wanted Poster", d:quest(7010).giver.name)
    assert.is_nil(d:quest(4763).giver.name)
  end)
  it("decodes field 25 unavailableAfter (empty list when absent)", function()
    local data = H.data()
    local r = {}
    for k, v in pairs(data.quests[7003]) do r[k] = v end
    r[25] = { 1302, 420 }
    data.quests[7009] = r
    local d = ns.DB.new(data)
    assert.same({ 1302, 420 }, d:quest(7009).unavailableAfter)
    assert.same({}, d:quest(7003).unavailableAfter)
  end)
  it("decodes field 26 objectives and the field 13 objective index", function()
    local data = H.data()
    local r = {}
    for k, v in pairs(data.quests[4763]) do r[k] = v end
    r[13] = { { 1439, 45.2, 35.2, 2 }, { 1439, 46.0, 36.0 }, { 1440, 10.0, 10.0, 1 } }
    r[26] = {
      { 1, 6, "Kobold Vermin", 10 },
      { 3, 750, "Tough Wolf Meat", 8, { "Young Wolf", "Timber Wolf" }, 1, true, { 299, 69 } },
      { 4, nil, nil, nil },
    }
    data.quests[7010] = r
    local d = ns.DB.new(data)
    local q = d:quest(7010)
    assert.equals(3, #q.objectives)
    assert.same({ index = 1, kind = 1, id = 6, name = "Kobold Vermin", count = 10 }, q.objectives[1])
    assert.same({ index = 2, kind = 3, id = 750, name = "Tough Wolf Meat", count = 8,
      from = { "Young Wolf", "Timber Wolf" }, fromKind = 1, fromMore = true, fromIds = { 299, 69 } }, q.objectives[2])
    assert.same({ index = 3, kind = 4 }, q.objectives[3])
    -- the {mapID, x, y} reading is unchanged; an indexed point also has its objective
    assert.same({ 1439, 45.2, 35.2 }, { q.points[1].mapID, q.points[1].x, q.points[1].y })
    assert.equals(q.objectives[2], q.points[1].objective)
    assert.is_nil(q.points[2].objective)
    assert.equals(q.objectives[1], q.points[3].objective)
    -- the from list is a copy
    q.objectives[2].from[1] = "changed"
    assert.equals("Young Wolf", data.quests[7010][26][2][5][1])
    -- an index without an objective (bad data) is ignored
    r[13] = { { 1439, 1, 2, 9 } }
    data.quests[7011] = r
    assert.is_nil(ns.DB.new(data):quest(7011).points[1].objective)
    -- no field 26: an empty list
    assert.same({}, db:quest(4763).objectives)
  end)
  it("decodes flags", function()
    local q = db:quest(1100)
    assert.is_true(q.newInForever); assert.is_true(q.unverified); assert.is_false(q.elite)
    assert.is_true(db:quest(1000).elite); assert.is_true(db:quest(1275).dungeonQuest)
    assert.is_true(db:quest(5061).classQuest); assert.is_false(db:quest(5061).repeatable)
    assert.equals("BFD", db:quest(1275).dungeonKey); assert.equals(5, db:quest(1275).groupSize)
  end)
  it("caches decoded quests while something holds them", function()
    local held = db:quest(965)
    collectgarbage(); collectgarbage()
    assert.equals(held, db:quest(965))
  end)
  -- Memory (1.7.1): the quests decoded stay (a compute does not unpack those in reach again), up
  -- to a cap; then the cache starts again.
  it("keeps the decoded quests, and starts again at the cap", function()
    local d = ns.DB.new(H.data())
    local q = d:quest(965)
    assert.equals(q, d:quest(965))
    assert.equals(1, d.cached)
    d.cached = 1000 -- CACHE_MAX
    local other = d:quest(4763)
    assert.equals(1, d.cached)
    assert.equals(other, d:quest(4763))
    assert.are_not.equal(q, d:quest(965)) -- decoded again on demand
  end)
  it("reads a quest's level without decoding it", function()
    local d = ns.DB.new(H.data())
    assert.equals(18, d:questLevel(4763))
    assert.is_nil(d:questLevel(123456))
    assert.equals(0, d.cached) -- nothing was cached by the read
  end)
  -- Raw reads: a screen or an index over thousands of quests reads fields straight from the
  -- data, never decoding a quest it only filters.
  it("reads a quest's name, gate and prerequisites without decoding it", function()
    local db = ns.DB.new(H.data())
    assert.equals("The Blackwood Corrupted", db:questName(4763))
    local faction, raceMask, classMask, prereq = db:gate(4763)
    local q = H.data().quests[4763]
    assert.same({ q[2], q[3], q[4], q[19] }, { faction, raceMask, classMask, prereq })
    local all, any = db:questPrereqs(4763)
    assert.same({ { 4762 }, nil }, { all, any })
    all, any = db:questPrereqs(7003)
    assert.same({ nil, { 7004, 965 } }, { all, any })
    assert.is_nil(db:questPrereqs(1081)) -- no prerequisites
    assert.is_nil(db:questName(123456))
    assert.is_nil(db:gate(123456))
    assert.is_nil(db:questPrereqs(123456))
    assert.equals(0, db.cached) -- nothing was cached by the reads
  end)
  -- 1.7.1: a quest shipped as its packed record (pipeline/emit.py pack_quest) reads as its record does
  it("reads a packed quest: its head without unpacking, the quest on demand", function()
    local data = H.data()
    local rec = data.quests[4763]
    data.quests[4763] = "18,1439,1,,,4762|;The Blackwood Corrupted\t1, nil, nil, 15, 18, 1, 1439, 0, nil, "
      .. "{1, 3649, 1439, 37.0, 40.0}, {1, 3649, 1439, 37.0, 40.0}, {{1439, 50.5, 34.5}}, \"Do \\\"it\\\".\", nil, nil, "
      .. "1350, 1, {all = {4762}}"
    local d = ns.DB.new(data)
    assert.equals(18, d:questLevel(4763))
    assert.equals("The Blackwood Corrupted", d:questName(4763))
    assert.same({ { 4762 } }, { d:questPrereqs(4763) })
    assert.same({ 1, nil, nil, { all = { 4762 } } }, { d:gate(4763) })
    assert.equals(0, d.cached)
    local found = false
    for _, id in ipairs(d:questsInZone(1439)) do found = found or id == 4763 end
    assert.is_true(found)
    local q = d:quest(4763)
    assert.same({ "The Blackwood Corrupted", 18, 15, 1350, 'Do "it".' }, { q.name, q.level, q.requiredLevel, q.xp, q.objectiveText })
    assert.same({ 4762 }, q.prereq.all)
    assert.equals("The Blackwood Corrupted", d:record(4763)[1])
    assert.is_table(rec)
  end)
  it("reads a class's trainers from their packed string (1.8.0)", function()
    local data = H.data()
    data.trainers = { format = 1, WARRIOR = "911\t1\t1429\t50.2\t42.3\tLlane Beshere\n3353\t2\t1454\t80\t32.5\tGrezz Ragefist" }
    local d = ns.DB.new(data)
    assert.same({
      { id = 911, faction = 1, mapID = 1429, x = 50.2, y = 42.3, name = "Llane Beshere" },
      { id = 3353, faction = 2, mapID = 1454, x = 80, y = 32.5, name = "Grezz Ragefist" },
    }, d:trainers("WARRIOR"))
    assert.same({}, d:trainers("MAGE"))
    assert.same({}, d:trainers(nil))
    data.trainers = nil
    assert.same({}, ns.DB.new(data):trainers("WARRIOR"))
  end)
  it("reads a stub's prerequisites raw", function()
    local data = H.data()
    data.questStubs = { [6564] = { "Damp Note", 60, 58, 2, 178, 1, { all = { 6000 }, any = { 5 } } },
      [6000] = { "Bare Stub" } }
    local d = ns.DB.new(data)
    assert.same({ { 6000 }, { 5 } }, { d:stubPrereqs(6564) })
    assert.is_nil(d:stubPrereqs(6000))
    assert.is_nil(d:stubPrereqs(123456))
  end)
  it("indexes quests by giver zone", function()
    assert.same({ 991, 1007, 1010, 1100, 6382, 6563 }, db:questsInZone(1440))
    assert.same({}, db:questsInZone(9999))
  end)
  it("lists ids sorted", function()
    local ids = db:questIDs()
    assert.equals(840, ids[1]); assert.equals(7008, ids[#ids])
    local sorted = {}
    for i, id in ipairs(ids) do sorted[i] = id end
    table.sort(sorted)
    assert.same(sorted, ids)
  end)
  -- The engine relies on this (Candidates, Route and Travel do not sort again).
  it("questIDs, questsInZone and zoneIDs are ascending for any insertion order", function()
    local quests, zones = {}, {}
    local seed = 7
    local function nextID() seed = (seed * 1103515245 + 12345) % 2147483648; return 1 + seed % 50000 end
    for _ = 1, 400 do
      local id, map = nextID(), 1400 + nextID() % 5
      quests[id] = { "q" .. id, 1, 0, 0, 1, 1, 1, map, 0, nil, { 1, 1, map, 50, 50 } }
      zones[2000 + nextID() % 300] = { name = "z" }
    end
    local big = ns.DB.new({ quests = quests, zones = zones })
    local function ascending(list)
      for i = 2, #list do if list[i - 1] >= list[i] then return false end end
      return #list > 1
    end
    assert.is_true(ascending(big:questIDs()))
    assert.is_true(ascending(big:zoneIDs()))
    for map = 1400, 1404 do assert.is_true(ascending(big:questsInZone(map)), map) end
  end)
  -- Memory and time: a compute asks for the lists again and again; they are built once.
  it("questIDs and zoneIDs hand out the same read-only list each call", function()
    assert.equals(db:questIDs(), db:questIDs())
    assert.equals(db:zoneIDs(), db:zoneIDs())
  end)
  it("exposes npcs, zones, continents, dungeons", function()
    assert.equals("Sentinel Shaya", db:npc(3649)[1])
    assert.equals("Darkshore", db:zone(1439).name)
    assert.same({ 1411, 1432, 1439, 1440 }, db:zoneIDs())
    assert.equals("Kalimdor", db:continent(1414).name)
    assert.equals("Blackfathom Deeps", db:dungeon("BFD").name)
    assert.same({ "BFD", "WC" }, db:dungeonKeys())
  end)
  it("decodes zone kind; unknown values are nil", function()
    local data = H.data()
    data.zones[1439].kind = "city"
    data.zones[1440].kind = "battleground"
    data.zones[1432].kind = "dungeon"
    local d = ns.DB.new(data)
    assert.equals("city", d:zone(1439).kind)
    assert.equals("battleground", d:zone(1440).kind)
    assert.is_nil(d:zone(1432).kind)
    assert.is_nil(d:zone(1411).kind)
    assert.equals("Darkshore", d:zone(1439).name)
  end)
  it("decodes quest stubs (Contract A questStubs)", function()
    local data = H.data()
    data.questStubs = {
      [6564] = { "Damp Note", 60, 58, 2, 178, 1, { all = { 6000 }, any = { 5 } },
        { kind = 3, name = "Damp Note", mapID = 1440 }, "no-giver-coords" },
      [6000] = { "Bare Stub", nil, nil, nil, nil, nil, nil, nil, "needs-rep" },
    }
    local d = ns.DB.new(data)
    assert.same({ id = 6564, name = "Damp Note", level = 60, requiredLevel = 58, faction = 2,
      raceMask = 178, classMask = 1, prereq = { all = { 6000 }, any = { 5 } },
      start = { kind = 3, name = "Damp Note", mapID = 1440 }, reason = "no-giver-coords" }, d:stub(6564))
    local bare = d:stub(6000)
    assert.same({ all = {}, any = {} }, bare.prereq)
    assert.is_nil(bare.start); assert.is_nil(bare.faction); assert.is_nil(bare.level)
    assert.equals("needs-rep", bare.reason)
    assert.equals(d:stub(6564), d:stub(6564)) -- cached
    assert.is_nil(d:stub(123456))
    assert.is_nil(d:quest(6564))
  end)
  it("has no stubs when the data has no questStubs table", function()
    assert.is_nil(db:stub(6564))
  end)
  it("returns nil for unknown ids", function() assert.is_nil(db:quest(123456)) end)
  it("fixture states are independent", function()
    local S = H.states
    assert.equals(18, S.S18.level); assert.equals(20, S.S20.level)
    assert.is_not.equals(S.S18.completed, S.S20.completed)
    assert.equals(2, S.H20.raceMask)
  end)
end)
