-- 0.9.1 Task 1: the client calls behind "skip a step, abandon its quest, clean up its items".
local addon = require("spec.helpers.addon")
local H = require("spec.helpers.engine")

local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/DB.lua", "Core/Adapter.lua" }

local function load(extra)
  local ns, env = addon.load(FILES, extra)
  return ns, env
end

describe("Adapter.abandonQuest", function()
  local function questLog(order, over)
    local sel = 77
    local Q = {
      GetSelectedQuest = function() return sel end,
      SetSelectedQuest = function(id) order[#order + 1] = "select " .. id; sel = id end,
      SetAbandonQuest = function() order[#order + 1] = "setAbandon" end,
      AbandonQuest = function() order[#order + 1] = "abandon" end,
    }
    for k, v in pairs(over or {}) do Q[k] = v end
    return Q
  end

  it("selects, sets, abandons, then restores the old selection", function()
    local order = {}
    local ns = load({ C_QuestLog = questLog(order) })
    assert.is_true(ns.Adapter.abandonQuest(5))
    assert.same({ "select 5", "setAbandon", "abandon", "select 77" }, order)
  end)

  it("returns false and changes nothing when an API is missing", function()
    local order = {}
    local Q = questLog(order)
    Q.AbandonQuest = nil
    local ns = load({ C_QuestLog = Q })
    assert.is_false(ns.Adapter.abandonQuest(5))
    assert.same({}, order)
  end)

  it("returns false when there is no C_QuestLog", function()
    local ns = load({ C_QuestLog = false })
    assert.is_false(ns.Adapter.abandonQuest(5))
  end)

  -- 0.9.1 Task 2: the items the game says it removes itself (GetAbandonQuestItems), read once
  -- the quest is set to be abandoned and before it is.
  it("also returns the items the game removes itself, read between SetAbandonQuest and AbandonQuest", function()
    local order = {}
    local ns = load({ C_QuestLog = questLog(order, {
      GetAbandonQuestItems = function() order[#order + 1] = "items"; return { 7628, 7629 } end,
    }) })
    local ok, items = ns.Adapter.abandonQuest(5)
    assert.is_true(ok)
    assert.same({ 7628, 7629 }, items)
    assert.same({ "select 5", "setAbandon", "items", "abandon", "select 77" }, order)
  end)

  it("gives no item list without the API, on its error or for a secret one, and abandons all the same", function()
    local order = {}
    local ns = load({ C_QuestLog = questLog(order) })
    local ok, items = ns.Adapter.abandonQuest(5)
    assert.is_true(ok)
    assert.is_nil(items)
    local order2 = {}
    local ns2 = load({ C_QuestLog = questLog(order2, { GetAbandonQuestItems = function() error("x") end }) })
    ok, items = ns2.Adapter.abandonQuest(5)
    assert.is_true(ok)
    assert.is_nil(items)
    assert.same({ "select 5", "setAbandon", "abandon", "select 77" }, order2)
    local ns3, env3 = load({ C_QuestLog = questLog({}, { GetAbandonQuestItems = function() return "S" end }) })
    env3.issecretvalue = function(v) return v == "S" end
    ok, items = ns3.Adapter.abandonQuest(5)
    assert.is_true(ok)
    assert.is_nil(items)
  end)

  it("returns false and restores the selection when a call errors", function()
    local order = {}
    local ns = load({ C_QuestLog = questLog(order, { SetAbandonQuest = function() error("boom") end }) })
    assert.is_false(ns.Adapter.abandonQuest(5))
    assert.same({ "select 5", "select 77" }, order)
  end)
end)

describe("Adapter.inLog", function()
  it("reads IsOnQuest first (it sees a quest under a collapsed header), else GetLogIndexForQuestID", function()
    local ns = load({ C_QuestLog = { IsOnQuest = function(id) return id == 5 end,
      GetLogIndexForQuestID = function() return nil end } })
    assert.is_true(ns.Adapter.inLog(5))
    assert.is_false(ns.Adapter.inLog(6))
    local ns2 = load({ C_QuestLog = { GetLogIndexForQuestID = function(id) return id == 5 and 3 or nil end } })
    assert.is_true(ns2.Adapter.inLog(5))
    assert.is_false(ns2.Adapter.inLog(6))
  end)

  it("is nil when it cannot tell: no API, an error, a secret value", function()
    assert.is_nil(load({ C_QuestLog = false }).Adapter.inLog(5))
    assert.is_nil(load({ C_QuestLog = {} }).Adapter.inLog(5))
    assert.is_nil(load({ C_QuestLog = { IsOnQuest = function() error("x") end } }).Adapter.inLog(5))
    local ns, env = load({ C_QuestLog = { GetLogIndexForQuestID = function() return "S" end } })
    env.issecretvalue = function(v) return v == "S" end
    assert.is_nil(ns.Adapter.inLog(5))
  end)
end)

describe("Adapter.questItemsInBags", function()
  local function bags(slots)
    -- slots[bag][slot] = { id, count }
    return {
      GetContainerNumSlots = function(bag) return slots[bag] and #slots[bag] or 0 end,
      GetContainerItemID = function(bag, slot) local s = slots[bag][slot]; return s and s[1] end,
      GetContainerItemInfo = function(bag, slot) local s = slots[bag][slot]; return s and { stackCount = s[2] } end,
    }
  end

  it("lists the wanted items with bag, slot and count", function()
    local ns = load({ C_Container = bags({ [0] = { { 7628, 1 }, { 2589, 20 } }, [2] = { { 7628, 1 } } }) })
    assert.same({ { itemID = 7628, bag = 0, slot = 1, count = 1 }, { itemID = 7628, bag = 2, slot = 1, count = 1 } },
      ns.Adapter.questItemsInBags({ 7628 }))
  end)

  it("skips secret ids and unreadable counts", function()
    local C = bags({ [0] = { { 7628, 1 }, { 7628, 1 } } })
    local ns, env = load({ C_Container = C })
    local base = env.issecretvalue
    env.issecretvalue = function(v) return v == "S" or base(v) end
    C.GetContainerItemID = function(_, slot) return slot == 1 and "S" or 7628 end
    C.GetContainerItemInfo = function() return { stackCount = "S" } end
    assert.same({}, ns.Adapter.questItemsInBags({ 7628 }))
  end)

  it("is empty without the API, and a failing bag does not stop the others", function()
    local ns = load({ C_Container = false })
    assert.same({}, ns.Adapter.questItemsInBags({ 7628 }))
    local C = bags({ [1] = { { 7628, 3 } } })
    local base = C.GetContainerNumSlots
    C.GetContainerNumSlots = function(bag) if bag == 0 then error("x") end return base(bag) end
    local ns2 = load({ C_Container = C })
    assert.same({ { itemID = 7628, bag = 1, slot = 1, count = 3 } }, ns2.Adapter.questItemsInBags({ 7628 }))
  end)

  it("is empty for no wanted items", function()
    local ns = load({ C_Container = bags({ [0] = { { 7628, 1 } } }) })
    assert.same({}, ns.Adapter.questItemsInBags({}))
  end)
end)

describe("Adapter.destroyAt", function()
  local function setup(over)
    local calls = {}
    local extra = {
      C_Container = {
        PickupContainerItem = function(b, s) calls[#calls + 1] = "pickup " .. b .. " " .. s end,
        GetContainerItemID = function() return 7628 end,
      },
      GetCursorInfo = function() return nil end,
      DeleteCursorItem = function() calls[#calls + 1] = "delete" end,
      ClearCursor = function() calls[#calls + 1] = "clear" end,
    }
    for k, v in pairs(over or {}) do extra[k] = v end
    local ns = load(extra)
    return ns, calls
  end

  it("picks the item up and deletes it", function()
    local ns, calls = setup()
    assert.is_true(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({ "pickup 1 4", "delete" }, calls)
  end)

  it("refuses when the cursor holds something", function()
    local ns, calls = setup({ GetCursorInfo = function() return "item" end })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({}, calls)
  end)

  it("refuses in combat", function()
    local ns, calls = setup({ InCombatLockdown = function() return true end })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({}, calls)
  end)

  it("clears the cursor and returns false on an error", function()
    local ns, calls = setup({ DeleteCursorItem = function() error("boom") end })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({ "pickup 1 4", "clear" }, calls)
  end)

  it("returns false without the delete API", function()
    local ns, calls = setup({ DeleteCursorItem = false })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({}, calls)
  end)

  it("clears the cursor and returns false when the delete silently leaves the item on it", function()
    local held, calls
    local ns
    ns, calls = setup({
      GetCursorInfo = function() return held end,
      C_Container = {
        PickupContainerItem = function() calls[#calls + 1] = "pickup"; held = "item" end,
        GetContainerItemID = function() return 7628 end,
      },
    })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    assert.same({ "pickup", "delete", "clear" }, calls)
  end)

  it("refuses without touching the cursor when the slot holds another or an unreadable item", function()
    local calls = {}
    local ns = setup({ C_Container = { PickupContainerItem = function() calls[#calls + 1] = "pickup" end,
      GetContainerItemID = function() return 2589 end } })
    assert.is_false(ns.Adapter.destroyAt(1, 4, 7628))
    local calls2 = {}
    local ns2 = setup({ C_Container = { PickupContainerItem = function() calls2[#calls2 + 1] = "pickup" end,
      GetContainerItemID = function() return nil end } })
    assert.is_false(ns2.Adapter.destroyAt(1, 4, 7628))
    assert.same({}, calls)
    assert.same({}, calls2)
  end)

  it("never uses the confirm-delete paths", function()
    local ns, calls = setup({
      StaticPopup_Show = function() calls[#calls + 1] = "popup" end,
      C_Item = { DeleteItem = function() calls[#calls + 1] = "C_Item.DeleteItem" end },
    })
    ns.Adapter.destroyAt(1, 4, 7628)
    assert.same({ "pickup 1 4", "delete" }, calls)
  end)
end)

describe("Adapter.itemClass", function()
  it("reads C_Item.GetItemInfoInstant's classID", function()
    local ns = load({ C_Item = { GetItemInfoInstant = function(id) return id, "t", "s", "", 1, 12, 0 end } })
    assert.equals(12, ns.Adapter.itemClass(7628))
  end)
  it("falls back to the global GetItemInfoInstant", function()
    local ns = load({ C_Item = false, GetItemInfoInstant = function(id) return id, "t", "s", "", 1, 7, 0 end })
    assert.equals(7, ns.Adapter.itemClass(2589))
  end)
  it("is nil without an API, on an error, or for a secret value", function()
    assert.is_nil(load({ C_Item = false, GetItemInfoInstant = false }).Adapter.itemClass(1))
    assert.is_nil(load({ C_Item = { GetItemInfoInstant = function() error("x") end } }).Adapter.itemClass(1))
    local ns, env = load({ C_Item = { GetItemInfoInstant = function() return 1, "t", "s", "", 1, "S" end } })
    local base = env.issecretvalue
    env.issecretvalue = function(v) return v == "S" or base(v) end
    assert.is_nil(ns.Adapter.itemClass(1))
  end)
end)

describe("Adapter.logQuestIDs", function()
  it("lists the log's quests (no headers, no hidden; a secret ID is skipped), nil when unreadable", function()
    local entries = { { isHeader = true, questID = 0 }, { questID = 5 }, { questID = 6, isHidden = true },
      { questID = "S" }, { questID = 7 } }
    local ns, env = load({ C_QuestLog = { GetNumQuestLogEntries = function() return #entries end,
      GetInfo = function(i) return entries[i] end } })
    env.issecretvalue = function(v) return v == "S" end
    assert.same({ 5, 7 }, ns.Adapter.logQuestIDs())
    assert.is_nil(load({ C_QuestLog = {} }).Adapter.logQuestIDs())
    assert.is_nil(load({ C_QuestLog = { GetNumQuestLogEntries = function() error("x") end,
      GetInfo = function() end } }).Adapter.logQuestIDs())
  end)
end)

describe("DB:questItems", function()
  it("gives every item a quest lists, provided and required of any class, without duplicates", function()
    local ns = addon.load(FILES)
    local data = { quests = {
      [1] = { "Q", 2, nil, nil, 1, 1, 1, 1, 0, nil, nil, nil, nil, nil,
        { provided = { 9001, 5 }, required = { { 9001, 1 }, { 2589, 10 } } } },
      [2] = { "R", 2, nil, nil, 1, 1, 1, 1, 0 },
    }, zones = {} }
    local d = ns.DB.new(data)
    assert.same({ 9001, 5, 2589 }, d:questItems(1))
    assert.same({}, d:questItems(2))
    assert.same({}, d:questItems(99))
  end)
end)

describe("DB:leftoverItems", function()
  local function db(items)
    local ns = addon.load(FILES)
    local data = { quests = { [1] = { "Q", 2, nil, nil, 1, 1, 1, 1, 0, nil, nil, nil, nil, nil, items } }, zones = {} }
    return ns.DB.new(data)
  end
  local QUEST = 12
  local classOf = function(id) return id >= 9000 and QUEST or 7 end

  it("gives every provided item and the required quest-class items, without duplicates", function()
    local d = db({ provided = { 9001, 9001, 5 }, required = { { 9001, 1 }, { 9002, 3 }, { 2589, 10 } } })
    assert.same({ 9001, 5, 9002 }, d:leftoverItems(1, classOf))
  end)

  it("treats an unknown class as not a quest item", function()
    local d = db({ required = { { 9002, 1 } } })
    assert.same({}, d:leftoverItems(1, function() return nil end))
  end)

  it("is empty for an unknown quest or a quest without items", function()
    assert.same({}, db(nil):leftoverItems(1, classOf))
    assert.same({}, db(nil):leftoverItems(99, classOf))
  end)

  ;(H.haveData() and describe or pending)("on the shipped data", function()
    local real
    setup(function()
      local ns = addon.load(FILES)
      H.loadData(ns)
      real = ns.DB.new(ns.Data)
    end)
    it("8 A Rogue's Deal provides 7628", function()
      assert.same({ 7628 }, real:leftoverItems(8, function() return QUEST end))
    end)
    it("1648 requires Linen Cloth (2589, a trade good): nothing to clean up", function()
      assert.same({}, real:leftoverItems(1648, function() return 7 end))
    end)
  end)
end)
