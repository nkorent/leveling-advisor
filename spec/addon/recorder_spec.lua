local addon = require("spec.helpers.addon")

local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Recorder.lua" }

local function fakeApi(o)
  o = o or {}
  local api = {
    questID = function() return 4763 end,
    npcGUID = function() return "Creature-0-1-1-1-3649-0" end,
    mapID = function() return 1439 end,
    position = function() return 0.374, 0.401 end,
    rewardXP = function() return 1700 end,
    numChoices = function() return 3 end,
    choiceLink = function(i)
      local ids = { 15204, 15202, 15203 }
      return "|cff0070dd|Hitem:" .. ids[i] .. "::::::::18:::::|h[Item]|h|r"
    end,
    numRewards = function() return 0 end,
    rewardLink = function() return nil end,
    level = function() return 18 end,
    now = function() return 5000 end,
    gossipAvailable = function() return { { questID = 100, questLevel = 12 }, { questID = 101, questLevel = 14 } } end,
    greetingAvailable = function() return { { questID = 200, questLevel = 20 } } end,
  }
  for k, v in pairs(o) do api[k] = v end
  return api
end

local function setup(api, settings)
  local ns = addon.load(FILES)
  ns.db = { settings = settings or {}, recorder = { xp = {}, levels = {}, details = {}, accepted = {} } }
  return ns, ns.Recorder.new(ns.db.recorder, api or fakeApi())
end

describe("Recorder", function()
  it("records quest details", function()
    local ns, rec = setup()
    rec:onDetail()
    local d = ns.db.recorder.details[4763]
    assert.same({ npcID = 3649, mapID = 1439, x = 37.4, y = 40.1, xp = 1700, level = 18,
      choices = { 15204, 15202, 15203 }, rewards = {}, seen = 1, at = 5000 }, d)
    assert.equals(1700, ns.db.recorder.xp[4763][18])
    rec:onDetail()
    assert.equals(2, ns.db.recorder.details[4763].seen)
  end)

  it("ignores nil or zero questID", function()
    local ns, rec = setup(fakeApi({ questID = function() return 0 end }))
    rec:onDetail(); rec:onComplete(); rec:onTurnedIn(0, 100)
    assert.same({}, ns.db.recorder.details)
    assert.same({}, ns.db.recorder.xp)
  end)

  it("records turn-in XP at the level seen at QUEST_COMPLETE", function()
    local lvl = 18
    local ns, rec = setup(fakeApi({ level = function() return lvl end }))
    rec:onComplete()
    lvl = 19
    rec:onTurnedIn(4763, 1700)
    assert.equals(1700, ns.db.recorder.xp[4763][18])
    assert.is_nil(ns.db.recorder.xp[4763][19])
  end)

  it("records turn-in at current level without onComplete", function()
    local ns, rec = setup()
    rec:onTurnedIn(55, 300)
    assert.equals(300, ns.db.recorder.xp[55][18])
  end)

  it("records nothing for zero XP", function()
    local ns, rec = setup()
    rec:onTurnedIn(4763, 0)
    assert.same({}, ns.db.recorder.xp)
  end)

  it("caps accepted at 500", function()
    local ns, rec = setup()
    for i = 1, 501 do rec:onAccepted(i) end
    local a = ns.db.recorder.accepted
    assert.equals(500, #a)
    assert.equals(2, a[1][1])
    assert.equals(501, a[500][1])
    assert.equals(5000, a[1][2])
  end)

  it("parses accepted argument forms", function()
    assert.equals(4763, addon.load(FILES).Recorder.questIDFromAccepted(3, 4763))
    assert.equals(4763, addon.load(FILES).Recorder.questIDFromAccepted(4763))
  end)

  it("stores gossip and greeting levels", function()
    local ns, rec = setup()
    rec:onGossip(); rec:onGreeting()
    assert.same({ [100] = 12, [101] = 14, [200] = 20 }, ns.db.recorder.levels)
  end)

  it("writes nothing when the setting is off", function()
    local ns, rec = setup(nil, { recorder = false })
    rec:onDetail(); rec:onGossip(); rec:onGreeting(); rec:onComplete()
    rec:onTurnedIn(4763, 1700); rec:onAccepted(4763)
    local r = ns.db.recorder
    assert.same({}, r.details); assert.same({}, r.xp); assert.same({}, r.levels)
    assert.same({}, r.accepted)
  end)

  -- A secret value cannot be compared, measured or matched (the client hides it); it is marked
  -- here by its value, as issecretvalue says it, and type() still reads its real type.
  describe("with secret values", function()
    local SECRET_GUID, SECRET_NUM = "Creature-0-9-9-9-9999-0", -777
    local function secretLoad(globals)
      globals.issecretvalue = function(v) return v == SECRET_GUID or v == SECRET_NUM end
      local ns, env = addon.load(FILES, globals)
      env._G = env -- the recorder reads the client's functions through _G
      return ns
    end

    it("npcIDFromGUID gives no id for a secret GUID", function()
      local ns = secretLoad({})
      assert.is_nil(ns.Util.npcIDFromGUID(SECRET_GUID)) -- it would read 9999
      assert.equals(3649, ns.Util.npcIDFromGUID("Creature-0-1-1-1-3649-0"))
    end)

    it("realApi reads no secret GUID, id, position, level, XP or time", function()
      local ns = secretLoad({
        UnitGUID = function() return SECRET_GUID end,
        GetQuestID = function() return SECRET_NUM end,
        GetRewardXP = function() return SECRET_NUM end,
        UnitLevel = function() return SECRET_NUM end,
        time = function() return SECRET_NUM end,
        GetNumQuestChoices = function() return SECRET_NUM end,
        C_Map = {
          GetBestMapForUnit = function() return SECRET_NUM end,
          GetPlayerMapPosition = function()
            return { GetXY = function() return SECRET_NUM, 0.5 end }
          end,
        },
      })
      local api = ns.Recorder.realApi()
      assert.is_nil(api.npcGUID())
      assert.is_nil(api.questID())
      assert.is_nil(api.rewardXP())
      assert.is_nil(api.level())
      assert.is_nil(api.now())
      assert.is_nil(api.mapID())
      assert.is_nil(api.position(1))
      assert.equals(0, api.numChoices())
    end)

    it("realApi still reads readable values", function()
      local ns = secretLoad({
        UnitGUID = function() return "Creature-0-1-1-1-3649-0" end,
        GetQuestID = function() return 4763 end,
        GetRewardXP = function() return 1700 end,
        UnitLevel = function() return 18 end,
        GetNumQuestChoices = function() return 2 end,
        C_Map = {
          GetBestMapForUnit = function() return 1439 end,
          GetPlayerMapPosition = function() return { GetXY = function() return 0.374, 0.401 end } end,
        },
      })
      local api = ns.Recorder.realApi()
      assert.same({ "Creature-0-1-1-1-3649-0", 4763, 1700, 18, 1439, 2 },
        { api.npcGUID(), api.questID(), api.rewardXP(), api.level(), api.mapID(), api.numChoices() })
      assert.same({ 0.374, 0.401 }, { api.position(1) })
    end)

    it("a detail read with a secret GUID and position still records the rest", function()
      local ns = secretLoad({
        UnitGUID = function() return SECRET_GUID end,
        C_Map = { GetPlayerMapPosition = function() return { GetXY = function() return SECRET_NUM, 0.5 end } end },
      })
      ns.db = { settings = { recorder = true }, recorder = { xp = {}, levels = {}, details = {}, accepted = {} } }
      local api = fakeApi({ npcGUID = ns.Recorder.realApi().npcGUID, position = ns.Recorder.realApi().position })
      ns.Recorder.new(ns.db.recorder, api):onDetail()
      local d = ns.db.recorder.details[4763]
      assert.is_nil(d.npcID)
      assert.is_nil(d.x); assert.is_nil(d.y)
      assert.equals(1700, d.xp)
    end)
  end)

  it("realApi is fail-soft with no globals", function()
    local ns = addon.load(FILES)
    local api = ns.Recorder.realApi()
    assert.is_nil(api.questID())
    assert.equals(0, api.numChoices())
    assert.same({}, api.gossipAvailable())
    assert.same({}, api.greetingAvailable())
    assert.is_nil(api.position(1))
  end)
end)
