-- 1.6.0 (the owner, 2026-12-07: mark the quest rewards that are upgrades for the character): UI/Upgrades.lua
-- on a fake client, a level 52 warrior who wields two one-handers.
local ui = require("spec.helpers.ui")

describe("Upgrades", function()
  local ARMOR, WEAPON, PLATE, MAIL, CLOTH, SWORD1, AXE1, STAFF = 4, 2, 4, 3, 1, 7, 0, 10
  -- id -> { name, ilvl, minLevel, equipLoc, classID, subclassID, stats }
  local ITEMS, WORN, STATS
  local ns, env, fake, U

  local function link(id) return "|cff0070dd|Hitem:" .. id .. "|h[" .. ITEMS[id][1] .. "]|h|r" end
  local function idOf(item)
    if type(item) == "number" then return item end
    return tonumber(tostring(item):match("item:(%d+)"))
  end

  local function load(class, extra)
    ITEMS = {
      -- worn
      [1] = { "Old Visor", 45, 40, "INVTYPE_HEAD", ARMOR, PLATE, { ITEM_MOD_STRENGTH_SHORT = 10 } },
      [2] = { "Blade of the Wretched", 52, 49, "INVTYPE_WEAPON", WEAPON, SWORD1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 35.7 } },
      [3] = { "Axe of Rin'ji", 50, 48, "INVTYPE_WEAPON", WEAPON, AXE1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 35 } },
      [4] = { "Blood Ritual Ring", 48, 43, "INVTYPE_FINGER", ARMOR, 0, { ITEM_MOD_STAMINA_SHORT = 13 } },
      [5] = { "Ogre Horn Ring", 40, 35, "INVTYPE_FINGER", ARMOR, 0, { ITEM_MOD_STAMINA_SHORT = 10 } },
      -- rewards
      [101] = { "Lionheart Helm", 56, 50, "INVTYPE_HEAD", ARMOR, PLATE, { ITEM_MOD_STRENGTH_SHORT = 18 } },
      [102] = { "Robe of the Magi", 60, 50, "INVTYPE_CHEST", ARMOR, CLOTH, { ITEM_MOD_INTELLECT_SHORT = 20 } },
      [103] = { "Chain Coif", 60, 50, "INVTYPE_HEAD", ARMOR, MAIL, { ITEM_MOD_STRENGTH_SHORT = 15 } },
      [104] = { "Fine Sword", 55, 50, "INVTYPE_WEAPON", WEAPON, SWORD1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 36.5 } },
      [105] = { "Dull Sword", 45, 40, "INVTYPE_WEAPON", WEAPON, SWORD1, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 30 } },
      [106] = { "Band of Grit", 45, 40, "INVTYPE_FINGER", ARMOR, 0, { ITEM_MOD_STAMINA_SHORT = 12 } },
      [107] = { "Staff of Wisdom", 60, 50, "INVTYPE_2HWEAPON", WEAPON, STAFF, { ITEM_MOD_INTELLECT_SHORT = 20,
        ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 50 } },
      [108] = { "Future Helm", 70, 58, "INVTYPE_HEAD", ARMOR, PLATE, { ITEM_MOD_STRENGTH_SHORT = 30 } },
      [109] = { "Cloak of Grit", 50, 45, "INVTYPE_CLOAK", ARMOR, CLOTH, { ITEM_MOD_STAMINA_SHORT = 10 } },
    }
    WORN = { [1] = 1, [16] = 2, [17] = 3, [11] = 4, [12] = 5 }
    STATS = {}
    local loaded = {}
    for id in pairs(ITEMS) do loaded[id] = true end
    local requests = {}
    local globals = {
      UnitClass = function() return class or "Warrior", class or "WARRIOR" end,
      UnitLevel = function() return 52 end,
      GetInventoryItemLink = function(_, slot) local id = WORN[slot]; return id and link(id) or nil end,
      C_Item = {
        GetItemInfo = function(item)
          local id = idOf(item)
          local it = ITEMS[id]
          if not (it and loaded[id]) then return nil end
          return it[1], link(id), 3, it[2], it[3], "t", "s", 1, it[4], 1000 + id, 0, it[5], it[6]
        end,
        GetItemStats = function(l) local it = ITEMS[idOf(l)]; return it and it[7] or nil end,
        RequestLoadItemDataByID = function(id) requests[#requests + 1] = id end,
      },
    }
    for k, v in pairs(extra and extra.globals or {}) do globals[k] = v end
    ns, env, fake = ui.load({ noData = true, questFrame = extra and extra.questFrame, globals = globals })
    U = ns.UI.Upgrades
    return loaded, requests
  end

  it("a better plate helm is an upgrade; cloth, mail and an intellect staff are not, for a warrior", function()
    load()
    local up, slot = U.check(101)
    assert.is_true(up)
    assert.is_string(slot)
    assert.is_false((U.check(102))) -- cloth, intellect
    assert.is_false((U.check(103))) -- mail at 52 (plate from 40)
    assert.is_false((U.check(107))) -- a two-hander for a dual wielder, intellect too
    assert.is_false((U.check(108))) -- needs level 58
    assert.is_true((U.check(109))) -- a cloak is any class's; the back slot is empty
  end)

  it("a one-hander beats the weaker of the two worn by its damage per second; rings the weaker ring", function()
    load()
    assert.is_true((U.check(104))) -- 36.5 over the axe's 35
    assert.is_false((U.check(105))) -- 30
    assert.is_true((U.check(106))) -- item level 45 over the Ogre Horn Ring's 40
  end)

  it("picks the reward with the most gain, and none when none is an upgrade", function()
    load()
    local i, item = U.best({ 105, 104, 101 })
    assert.equal(3, i) -- the helm: 11 item levels over 1.5 dps
    assert.equal(101, item)
    assert.is_nil(U.best({ 102, 103, 105 }))
  end)

  it("an item not loaded yet is asked for, counts as none, and is compared once it arrives", function()
    local loaded, requests = load()
    loaded[101] = nil
    assert.is_false((U.check(101)))
    assert.same({ 101 }, requests)
    loaded[101] = true
    local version = U.version
    ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 101, true)
    assert.equal(version + 1, U.version)
    assert.is_true((U.check(101)))
    assert.same({}, env.errors)
  end)

  it("a mage takes the cloth robe, not the plate helm", function()
    load("MAGE")
    assert.is_true((U.check(102)))
    assert.is_false((U.check(101)))
  end)

  it("names a quest's best upgrade among its data rewards", function()
    load()
    local db = { quest = function(_, id)
      if id == 7 then return { rewards = { choice = { { 105, 1 }, { 101, 1 }, { 104, 1 } } } } end
      if id == 8 then return { rewards = { fixed = { { 102, 1 } } } } end
      return { }
    end }
    local id, info = U.forQuest(db, 7)
    assert.equal(101, id)
    assert.equal("Lionheart Helm", info.name)
    assert.is_nil(U.forQuest(db, 8))
    assert.is_nil(U.forQuest(db, 9))
  end)

  it("the reward page: the ribbon names the best reward for you, none when none is an upgrade", function()
    local choices = { 105, 101 }
    load(nil, { questFrame = true, globals = {
      GetNumQuestChoices = function() return #choices end,
      GetQuestItemLink = function(_, i) return choices[i] and link(choices[i]) or nil end,
    } })
    env.QuestFrame:Show()
    ns.Events.dispatch("QUEST_COMPLETE")
    local f = env.LevelingAdvisorGiverRibbon
    assert.is_truthy(f)
    assert.is_true(f:IsShown())
    assert.equal("Best reward for you", f.laTitle:GetText())
    assert.is_truthy(f.laReason:GetText():find("Lionheart Helm", 1, true))
    choices = { 105, 102 }
    ns.Events.dispatch("QUEST_COMPLETE")
    assert.is_false(f:IsShown())
    assert.same({}, env.errors)
  end)
end)
