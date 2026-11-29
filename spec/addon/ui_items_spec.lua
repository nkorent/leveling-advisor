local ui = require("spec.helpers.ui")

describe("quest items and rewards", function()
  local ns, env, fake, db, state, Items

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    -- these tests are about the sections' rows: "Your route" (ui_main_route_spec) starts
    -- collapsed, so every row stays in its section (0.6.1 Task 14)
    opts.chardb = opts.chardb or { collapsed = { route = true } }
    ns, env, fake = ui.load(opts)
    db, state, Items = ns.Advisor.db, ns.Advisor.last.state, ns.UI.Items
  end
  local function zero() return 0 end
  local function patch(d)
    d.quests[4763][15] = { provided = { 12346 }, required = { { 12355, 1 } } }
    local r = d.quests[4763][16]
    r.rep = { { "Darnassus", 150 } }
  end
  local function btn() return Items.newButton(fake.newFrame("Frame"), 37) end

  it("model from the database", function()
    load({ patch = patch })
    local m = Items.model(db, db:quest(4763), state, { count = zero })
    assert.same({ { itemID = 12346, note = "given" } }, m.provided)
    assert.same({ { itemID = 12355, count = 1, have = 0, note = "needed" } }, m.required)
    assert.same({ 15204, 15202, 15203 }, { m.choice[1].itemID, m.choice[2].itemID, m.choice[3].itemID })
    assert.equal("You will be able to choose one of these rewards:", m.choiceLabel)
    assert.is_nil(m.fixedLabel)
    assert.same({ "Experience: ~1,700", "Darnassus reputation +150" }, m.lines)
    assert.is_true(m.hasRewards)
  end)

  it("a reputation line names the faction in the client's language when the data has its ID", function()
    load({ patch = function(d)
      patch(d)
      d.quests[4763][16].rep = { { "Darnassus", 150, 69 }, { "The Watchers", 25 } }
    end, globals = { GetLocale = function() return "deDE" end } })
    fake.factionNames[69] = "Darnassus-DE"
    local m = Items.model(db, db:quest(4763), state, { count = zero })
    assert.equal("Ruf bei Darnassus-DE: +150", m.lines[2])
    assert.equal("Ruf bei The Watchers: +25", m.lines[3])
  end)

  it("on an English client the reputation line keeps the data's name", function()
    load({ patch = function(d)
      patch(d)
      d.quests[4763][16].rep = { { "Darnassus", 150, 69 } }
    end })
    fake.factionNames[69] = "Something Else"
    local m = Items.model(db, db:quest(4763), state, { count = zero })
    assert.same({ "Experience: ~1,700", "Darnassus reputation +150" }, m.lines)
  end)

  it("live log rewards win", function()
    load()
    local live = { choice = { { itemID = 7750, count = 1, usable = true } }, fixed = { { itemID = 7751, count = 1 } },
      money = 0, xp = 3300 }
    local m = Items.model(db, db:quest(4763), state, { count = zero, live = live })
    assert.equal(7750, m.choice[1].itemID)
    assert.equal(7751, m.fixed[1].itemID)
    assert.equal("You will also receive:", m.fixedLabel)
    assert.equal("Experience: 3,300", m.lines[1])
  end)

  it("fixed only uses You will receive:, money and spell lines", function()
    load()
    local q = { id = 1, level = 10, xp = 0, rewards = { fixed = { { 15204, 1 } }, money = 12403, spellID = 5061 } }
    local m = Items.model(db, q, state, { count = zero, spellName = function() return "Aquatic Form" end })
    assert.equal("You will receive:", m.fixedLabel)
    assert.is_nil(m.choiceLabel)
    assert.same({ "Money: 1g 24s 3c", "You will learn: Aquatic Form" }, m.lines)
    m = Items.model(db, q, state, { count = zero, spellName = function() return nil end })
    assert.equal("You will learn a spell.", m.lines[2])
  end)

  it("no rewards gives no Rewards section", function()
    load({ patch = function(d) d.quests[7003][17] = 0 end })
    local q = { id = 1, level = 10, xp = 0, rewards = {} }
    assert.is_false(Items.model(db, q, state, { count = zero }).hasRewards)
    local d = ns.UI.QuestDetail.new(fake.newFrame("Frame"))
    d:show(7003)
    assert.is_falsy(fake.visible(fake.text("Rewards")))
  end)

  it("canUse", function()
    local c = Items.canUse
    assert.is_false(c("DRUID", 2, 19))
    assert.is_true(c("DRUID", 4, 2, "INVTYPE_LEGS"))
    assert.is_false(c("DRUID", 4, 4, "INVTYPE_CHEST"))
    assert.is_false(c("DRUID", 4, 6, "INVTYPE_SHIELD"))
    assert.is_true(c("DRUID", 4, 1, "INVTYPE_CLOAK"))
    assert.is_true(c("DRUID", 4, 0, "INVTYPE_HOLDABLE"))
    assert.is_true(c("DRUID", 0, 0))
    assert.is_true(c("MAGE", 2, 15))
    assert.is_false(c("MAGE", 2, 4))
    assert.is_false(c("WARRIOR", 2, 19))
    assert.is_true(c("NOPE", 4, 4, "INVTYPE_CHEST"))
  end)

  it("Review Focus 3: icon at once, name after load, quality border", function()
    load()
    local b = btn(); Items.setItem(b, { itemID = 15204 })
    assert.equal(135473, fake.itemButtonTexture[b])
    assert.are_not.equal("Moonstone Wand", b.laName:GetText())
    fake.loadItems(15204)
    assert.equal("Moonstone Wand", b.laName:GetText())
    assert.same({ b, 2, 15204 }, fake.lastQuality)
  end)

  it("Review Focus 3: a recycled button ignores the late load of its old item", function()
    load()
    local b = btn()
    Items.setItem(b, { itemID = 15204 }); Items.setItem(b, { itemID = 15202 })
    fake.loadItems(15202); fake.loadItems(15204)
    assert.equal("Wildkeeper Leggings", b.laName:GetText())
  end)

  it("red tint for a wand on a druid; live usable wins", function()
    load({ state = ui.with("S18", { classFile = "DRUID" }) })
    local b = btn(); Items.setItem(b, { itemID = 15204 })
    assert.same({ 1, 0.1, 0.1 }, fake.itemButtonVertex[b])
    local b2 = btn(); Items.setItem(b2, { itemID = 15204, usable = true })
    assert.is_nil(fake.itemButtonVertex[b2])
    local b3 = btn(); Items.setItem(b3, { itemID = 15202 })
    assert.is_nil(fake.itemButtonVertex[b3])
  end)

  it("a recycled button loses the red tint of the item it showed before", function()
    load({ state = ui.with("S18", { classFile = "DRUID" }) })
    local b = btn()
    Items.setItem(b, { itemID = 15204 })   -- wand: a druid cannot use it
    assert.same({ 1, 0.1, 0.1 }, fake.itemButtonVertex[b])
    Items.setItem(b, { itemID = 15202 })   -- leggings: usable
    assert.same({ 1, 1, 1 }, fake.itemButtonVertex[b])
    Items.setItem(b, { itemID = 15204, usable = true })
    assert.same({ 1, 1, 1 }, fake.itemButtonVertex[b])
    Items.setItem(b, { itemID = 15204 })
    assert.same({ 1, 0.1, 0.1 }, fake.itemButtonVertex[b])
  end)

  it("tooltip with the advisor note", function()
    load()
    local b = btn(); Items.setItem(b, { itemID = 12355, count = 1, have = 0, note = "needed" }, "The Blackwood Corrupted")
    fake.enter(b)
    assert.equal(12355, fake.tooltip.itemID)
    assert.is_true(fake.tooltip.shown)
    local last = fake.tooltip.lines[#fake.tooltip.lines]
    assert.equal("Leveling Advisor: needed for The Blackwood Corrupted", last[1])
  end)

  it("Shift/Ctrl click goes through HandleModifiedItemClick; no link says so", function()
    load()
    env.IsShiftKeyDown = function() return true end
    local b = btn(); Items.setItem(b, { itemID = 15204 })
    fake.click(b)
    assert.equal(0, #fake.itemClicks)
    assert.truthy(fake.out[#fake.out]:find("No link for this item yet", 1, true))
    fake.loadItems(15204)
    fake.click(b)
    assert.equal(1, #fake.itemClicks)
    assert.truthy(fake.itemClicks[1]:find("item:15204", 1, true))
    assert.same({}, env.errors)
  end)

  it("a plain click on a detail item button does nothing", function()
    load()
    local b = btn(); Items.setItem(b, { itemID = 15204 })
    local n = #fake.out
    fake.click(b)
    assert.equal(0, #fake.itemClicks)
    assert.equal(n, #fake.out)
    fake.loadItems(15204)
    fake.click(b)
    assert.equal(0, #fake.itemClicks)
  end)

  it("a button reused for an uncached item loses the old quality border", function()
    load()
    fake.loadItems(15204)
    local b = btn()
    Items.setItem(b, { itemID = 15204 })
    assert.same({ b, 2, 15204 }, fake.lastQuality)
    Items.setItem(b, { itemID = 15202 })
    assert.equal(b, fake.lastQuality[1])
    assert.is_nil(fake.lastQuality[2])
  end)

  it("a failing Item:CreateFromItemID does not break setItem", function()
    load()
    env.Item = { CreateFromItemID = function() error("boom") end }
    local b = btn()
    Items.setItem(b, { itemID = 15204 })
    assert.equal(135473, fake.itemButtonTexture[b])
    assert.same({}, env.errors)
  end)

  it("cosmetic armor is never unusable", function()
    load()
    assert.is_true(Items.canUse("MAGE", 4, 5, "INVTYPE_CHEST"))
    assert.is_true(Items.canUse("WARRIOR", 4, 5, "INVTYPE_HEAD"))
  end)

  it("falls back to the global item APIs without C_Item", function()
    local g = {
      GetItemInfoInstant = function(id) return id, "t", "s", "INVTYPE_LEGS", 777, 4, 2 end,
      GetItemInfo = function(id) return "Global Item", "|Hitem:" .. id .. "|h[Global Item]|h", 2 end,
      GetItemCount = function() return 4 end,
    }
    load({ without = { "C_Item" }, globals = g })
    env.IsShiftKeyDown = function() return true end
    local b = btn(); Items.setItem(b, { itemID = 15204 })
    assert.equal(777, fake.itemButtonTexture[b])
    assert.equal("Global Item", b.laName:GetText())
    fake.click(b)
    assert.truthy(fake.itemClicks[1]:find("item:15204", 1, true))
    assert.equal(4, Items.realEnv(1).count(15204))
    assert.same({}, env.errors)
  end)

  it("required count shows 0/1 on the Count text, never through SetItemButtonCount", function()
    load()
    local b = btn(); Items.setItem(b, { itemID = 12355, count = 1, have = 0 })
    assert.equal("0/1", b.Count:GetText())
    assert.is_nil(fake.itemButtonCount[b])
    local b2 = btn(); Items.setItem(b2, { itemID = 15204, count = 3 })
    assert.equal(3, fake.itemButtonCount[b2])
  end)

  ---------------------------------------------------------------------------
  -- Addendum (Task 8): "Up to Snuff needs 15 snuffs, but it says 0/1".
  ---------------------------------------------------------------------------
  local function snuff(count)
    return function(d)
      d.quests[4763][15] = { required = { { 12355, count } } }
      d.quests[4763][26] = { { 3, 12355, "Talisman of Corruption", count } }
    end
  end

  it("required item: a known count shows have/count, an unknown count just have", function()
    load({ patch = snuff(15) })
    local m = Items.model(db, db:quest(4763), state, { count = function() return 4 end })
    assert.same({ { itemID = 12355, count = 15, have = 4, note = "needed" } }, m.required)
    load({ patch = snuff(nil) })
    m = Items.model(db, db:quest(4763), state, { count = function() return 4 end })
    assert.same({ { itemID = 12355, have = 4, note = "needed" } }, m.required)
    local b = btn(); Items.setItem(b, { itemID = 12355, count = 15, have = 4 })
    assert.equal("4/15", b.Count:GetText())
    local b2 = btn(); Items.setItem(b2, { itemID = 12355, have = 0 })
    assert.equal("0", b2.Count:GetText())
    assert.is_nil(fake.itemButtonCount[b2])
  end)

  it("required item: the quest log's numRequired and numFulfilled win", function()
    load({ patch = snuff(nil) })
    local live = {
      { text = "Talisman of Corruption: 3/15", type = "item", finished = false, numFulfilled = 3, numRequired = 15 },
    }
    local m = Items.model(db, db:quest(4763), state, { count = function() return 9 end, objectives = live })
    assert.same({ { itemID = 12355, count = 15, have = 3, note = "needed" } }, m.required)
    -- the static count loses to the log too
    load({ patch = snuff(1) })
    m = Items.model(db, db:quest(4763), state, { count = function() return 9 end, objectives = live })
    assert.same({ 15, 3 }, { m.required[1].count, m.required[1].have })
    -- an entry of another type, or another item, is not this item's
    m = Items.model(db, db:quest(4763), state, { count = function() return 9 end, objectives = {
      { text = "Talisman of Corruption slain: 3/15", type = "monster", numFulfilled = 3, numRequired = 15 },
      { text = "Wolf Meat: 2/4", type = "item", numFulfilled = 2, numRequired = 4 } } })
    assert.same({ 1, 9 }, { m.required[1].count, m.required[1].have })
    -- no objective name in the data: the item's own name (GetItemInfo) is used
    load({ patch = function(d) d.quests[4763][15] = { required = { { 12355 } } } end })
    m = Items.model(db, db:quest(4763), state, { count = function() return 0 end, objectives = live,
      itemName = function(id) return id == 12355 and "Talisman of Corruption" or nil end })
    assert.same({ 15, 3 }, { m.required[1].count, m.required[1].have })
  end)

  it("realEnv reads the live objectives by questID, fail-soft", function()
    load({ patch = snuff(nil) })
    assert.is_nil(Items.realEnv(4763).objectives)
    fake.setLog(4763, { choices = {}, rewards = {}, objectives = {
      { text = "Talisman of Corruption: 2/5", type = "item", finished = false, numFulfilled = 2, numRequired = 5 } } })
    local env1 = Items.realEnv(4763)
    assert.equal("Talisman of Corruption: 2/5", env1.objectives[1].text)
    fake.loadItems(12355)
    assert.equal("Talisman of Corruption", env1.itemName(12355))
    local m = Items.model(db, db:quest(4763), state, env1)
    assert.same({ 5, 2 }, { m.required[1].count, m.required[1].have })
    env.C_QuestLog.GetQuestObjectives = function() error("boom") end
    assert.is_nil(Items.realEnv(4763).objectives)
    local d = ns.UI.QuestDetail.new(fake.newFrame("Frame"))
    d:show(4763)
    assert.same({}, env.errors)
  end)

  it("the detail page shows 0/15 for Up to Snuff-like data, never 0/1", function()
    load({ patch = snuff(15) })
    local d = ns.UI.QuestDetail.new(fake.newFrame("Frame"))
    d:show(4763)
    local b = fake.find(function(w) return w.laItemID == 12355 and w.laNote == "needed" end)
    assert.equal("0/15", b.Count:GetText())
    load({ patch = snuff(nil) })
    d = ns.UI.QuestDetail.new(fake.newFrame("Frame"))
    d:show(4763)
    b = fake.find(function(w) return w.laItemID == 12355 and w.laNote == "needed" end)
    assert.equal("0", b.Count:GetText())
  end)

  it("the detail page shows provided, required and reward buttons", function()
    load({ patch = patch })
    local d = ns.UI.QuestDetail.new(fake.newFrame("Frame"))
    d:show(4763)
    assert.is_truthy(fake.visible(fake.text("Provided item")))
    assert.is_truthy(fake.visible(fake.text("Required item")))
    assert.is_truthy(fake.visible(fake.text("Rewards")))
    assert.is_truthy(fake.visible(fake.text("You will be able to choose one of these rewards:")))
    assert.is_truthy(fake.visible(fake.text("Darnassus reputation +150")))
    assert.is_nil(fake.text("Provided items"))
  end)

  it("realEnv reads the log by questID", function()
    load()
    assert.is_nil(Items.liveRewards(4763))
    fake.setLog(4763, { choices = { { "Wand", 1, 1, 2, true, 15204 } }, rewards = {}, money = 0, xp = 3300 })
    local live = Items.liveRewards(4763)
    assert.equal(15204, live.choice[1].itemID)
    assert.equal(3300, live.xp)
    assert.same({}, live.fixed)
  end)

  it("rows show up to three reward icons", function()
    load()
    ns.UI.open()
    local function minis(id)
      local rf = fake.rowFrame(id)
      return fake.findAll(function(w) return w.laMini and w.laItemID and w:IsVisible() and w.parent and w.parent.parent == rf end)
    end
    local f = fake.rowFrame(4763)
    assert.truthy(f)
    local ids = {}
    for _, w in ipairs(minis(4763)) do ids[#ids + 1] = w.laItemID end
    assert.same({ 15204, 15202, 15203 }, ids)
    assert.equal(0, #minis(7003))
  end)

  -- I6 (final review): the ItemButton art is drawn for 37 px, so the mini
  -- buttons are 37 px buttons scaled down (slot frame and border shrink too).
  it("mini reward buttons are 37 px item buttons scaled to 22 px", function()
    load()
    local b = Items.newButton(fake.newFrame("Frame"), 22, true)
    assert.same({ 37, 37 }, { b.width, b.height })
    assert.near(22 / 37, b:GetScale(), 1e-9)
    ns.UI.open()
    local f = fake.rowFrame(4763)
    local mini = fake.find(function(w) return w.laMini and w.laItemID == 15203 and w.parent and w.parent.parent == f end)
    -- the anchor offset is in the button's own (scaled) units: 26 + 8 px from the row's edge
    local _, _, _, x = mini:GetPoint(1)
    assert.near(-(26 + 8) * 37 / 22, x, 1e-6)
  end)

  -- The reward name sits on Blizzard's UI-QuestItemNameFrame plate, as in
  -- LargeItemButtonTemplate: the plate at RIGHT -10, the name 90 x 36 at the
  -- plate's LEFT +15, so its text wraps inside the plate's visible box.
  it("the reward name sits inside the plate like Blizzard's reward button", function()
    load()
    local b = btn()
    assert.same({ 128, 64 }, { b.laPlate:GetWidth(), b.laPlate:GetHeight() })
    local p, rel, relPoint, x, y = b.laPlate:GetPoint(1)
    assert.equal("LEFT", p)
    assert.equal(b, rel)
    assert.equal("RIGHT", relPoint)
    assert.same({ -10, 0 }, { x, y })

    assert.same({ 90, 36 }, { b.laName:GetWidth(), b.laName:GetHeight() })
    local np, nrel, nrelPoint, nx, ny = b.laName:GetPoint(1)
    assert.equal("LEFT", np)
    assert.equal(b.laPlate, nrel)
    assert.equal("LEFT", nrelPoint)
    assert.same({ 15, 0 }, { nx, ny })
    assert.is_true(b.laName.wordWrap)
    assert.equal("MIDDLE", b.laName.justifyV)

    local function called(w, name, arg)
      for _, c in ipairs(w.calls) do
        if c[1] == name and c[2] == arg then return true end
      end
      return false
    end
    assert.is_true(called(b.laName, "SetMaxLines", 3))
    assert.is_true(called(b.laName, "SetNonSpaceWrap", true))
  end)
end)
