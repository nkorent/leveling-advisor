-- UI/QuestItem.lua (1.1.0 Task 6): the active step's quest item left of the section's block, on
-- our own secure button (SecureActionButtonTemplate, type "item"), as Blizzard's quest tracker
-- shows one beside a quest (Blizzard_ObjectiveTrackerShared.lua, forever branch: the log entry's
-- special item, GetQuestLogSpecialItemInfo). Changes wait for the end of a fight; a shown button
-- keeps working in it. Without the API there is no button.
local ui = require("spec.helpers.ui")

local FILE = "UI/QuestItem.lua"
local NAME = "LevelingAdvisorQuestItemButton"
local SECURE = "SecureActionButtonTemplate"
local GAP = 4 -- between the button and the block
local BOWL = { icon = 135003, link = "|cffffffff|Hitem:12346::::::::18:::::::::|h[Empty Cleansing Bowl]|h|r" }
local TALISMAN = { icon = 135004, link = "|cffffffff|Hitem:12355::::::::18:::::::::|h[Talisman of Corruption]|h|r" }

-- CreateFrame that makes a Cooldown (CooldownFrameTemplate) as the client does: SetCooldown and
-- Clear keep what its swipe shows (cd.swipe = { start, duration }, nil when clear).
local function withCooldown(create)
  return function(kind, name, parent, template)
    if kind ~= "Cooldown" then return create(kind, name, parent, template) end
    local cd = create("Frame", name, parent)
    cd.template = template
    function cd:SetCooldown(start, duration) self.swipe = { start, duration } end
    function cd:Clear() self.swipe = nil end
    return cd
  end
end

local function load(opts)
  opts = opts or {}
  opts.state = opts.state or "S18"
  opts.chardb = opts.chardb or { settings = { guide = false } } -- no guide waypoint of its own
  opts.wrap = opts.wrap or { CreateFrame = withCooldown }
  local ns, env, fake = ui.load(opts) -- the TOC lists FILE right after UI/Section.lua
  fake.flush()
  return ns, env, fake
end

-- The quest log, in order: quests[i] = { id, item = BOWL or nil, charges, complete, whenComplete,
-- cooldown = { start, duration, enable } } at log index i. GetQuestLogSpecialItemInfo(index) and
-- GetQuestLogSpecialItemCooldown(index) answer for it as the client does. Returns quests.
local function setLog(env, fake, quests)
  local index = {}
  for i, q in ipairs(quests) do
    fake.setLog(q.id, { complete = q.complete == true })
    index[q.id] = i
  end
  env.C_QuestLog.GetLogIndexForQuestID = function(id) return index[id] end
  env.GetQuestLogSpecialItemInfo = function(i)
    local q = quests[i]
    if q and q.item then return q.item.link, q.item.icon, q.charges or 1, q.whenComplete == true end
  end
  env.GetQuestLogSpecialItemCooldown = function(i)
    local c = quests[i] and quests[i].cooldown or { 0, 0, 1 }
    return c[1], c[2], c[3]
  end
  return quests
end

-- Our waypoint with a task: the section's block shows its step.
local function step(ns, fake, actions)
  assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
    task = { actions = actions } }, { quiet = true }))
  fake.flush()
end

local function button(fake) return fake.named(NAME) end

-- The button's place on the screen (the fake lays nothing out).
local function placed(b, left, top)
  b.GetLeft = function() return left end
  b.GetTop = function() return top end
end

local function besideBlock(ns, b)
  return { "TOPRIGHT", ns.UI.Section.frame.block, "TOPLEFT", -GAP, 0 }
end

describe("the quest item button", function()
  it("shows the step's quest item left of the section's block, on our own secure item button", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL, charges = 3 } })
    step(ns, fake, { { 966, "objective" } })
    local Section = ns.UI.Section
    assert.is_true(Section.frame:IsShown())
    local b = button(fake)
    assert.is_truthy(b)
    assert.is_true(b:IsShown())
    assert.equal(SECURE, b.template)
    assert.is_true((b:IsProtected()))
    -- on UIParent, not inside the section: the section stays a plain frame
    assert.equal(env.UIParent, b:GetParent())
    assert.is_false((Section.frame:IsProtected()))
    assert.equal(1, b:GetNumPoints())
    assert.same(besideBlock(ns, b), { b:GetPoint(1) })
    assert.same({ 26, 26 }, { b:GetSize() })
    -- the item action: the item by ID, on the up click whatever ActionButtonUseKeyDown says
    assert.equal("item", b:GetAttribute("type"))
    assert.equal("item:12346", b:GetAttribute("item"))
    assert.is_false(b:GetAttribute("useOnKeyDown"))
    -- the item's icon and count
    assert.equal(BOWL.icon, b.icon:GetTexture())
    assert.equal("3", b.Count:GetText())
    assert.is_true(b.Count:IsShown())
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("shows a count above 1 only, as Blizzard's item buttons do", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL, charges = 1 } })
    step(ns, fake, { { 966, "objective" } })
    assert.is_false(button(fake).Count:IsShown())
  end)

  it("shows the item's cooldown, and in combat the shown button's cooldown and count follow", function()
    local ns, env, fake = load()
    local quests = setLog(env, fake, { { id = 966, item = BOWL, charges = 2, cooldown = { 100, 30, 1 } } })
    step(ns, fake, { { 966, "objective" } })
    local b = button(fake)
    assert.equal("CooldownFrameTemplate", b.cooldown.template)
    assert.same({ 100, 30 }, b.cooldown.swipe)
    placed(b, 900, 600)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    quests[1].cooldown = { 200, 60, 1 }
    quests[1].charges = 5
    ns.Events.dispatch("BAG_UPDATE_COOLDOWN")
    assert.same({ 200, 60 }, b.cooldown.swipe)
    ns.Events.dispatch("BAG_UPDATE_DELAYED")
    assert.equal("5", b.Count:GetText())
    -- the cooldown is over (or not running: enable 0)
    quests[1].cooldown = { 0, 0, 1 }
    ns.Events.dispatch("BAG_UPDATE_COOLDOWN")
    assert.is_nil(b.cooldown.swipe)
    assert.is_true(b:IsShown())
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("its tooltip is the item's: the quest log's special item, else the item's link", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 1000 }, { id = 966, item = BOWL } })
    step(ns, fake, { { 966, "objective" } })
    local b = button(fake)
    fake.enter(b)
    assert.equal(b, fake.tooltip:GetOwner())
    assert.equal(BOWL.link, fake.tooltip.link)
    assert.is_true(fake.tooltip:IsShown())
    fake.leave(b)
    assert.is_false(fake.tooltip:IsShown())
    -- the client's own tooltip of the log entry's item (log index 2 here)
    local asked
    fake.tooltip.SetQuestLogSpecialItem = function(_, index) asked = index end
    fake.enter(b)
    assert.equal(2, asked)
    assert.is_true(fake.tooltip:IsShown())
    fake.leave(b)
    assert.same({}, env.errors)
  end)

  it("is not there for a step whose quests have no item or are not in the log", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966 } })
    step(ns, fake, { { 966, "objective" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake)) -- never made
    -- a pickup: the quest is not in the log yet
    step(ns, fake, { { 4763, "pickup" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake))
    assert.same({}, env.errors)
  end)

  it("a complete quest's item shows only when the client says so (showItemWhenComplete)", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL, complete = true } })
    step(ns, fake, { { 966, "turnin" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake))
    setLog(env, fake, { { id = 966, item = BOWL, complete = true, whenComplete = true } })
    ns.UI.Section.refresh()
    fake.flush()
    assert.is_true(button(fake):IsShown())
  end)

  it("a quest the client flags complete but that still collects a shared item keeps its item button", function()
    local ns, env, fake = load()
    local POUCH = 5100
    fake.itemCounts[POUCH] = 7
    setLog(env, fake, { { id = 966, item = BOWL, complete = true } })
    ns.Advisor.last = { state = { log = { [966] = { complete = false,
      shared = { { index = 1, itemID = POUCH, have = 7, need = 10, quests = 2 } } } } } }
    step(ns, fake, { { 966, "turnin" } })
    assert.is_true(button(fake):IsShown()) -- 7 of 10: the quests sharing it are not covered
    fake.itemCounts[POUCH] = 10 -- the bags cover both quests now: complete, so the item goes
    ns.UI.Section.refresh()
    fake.flush()
    assert.is_false(button(fake):IsShown())
    assert.same({}, env.errors)
  end)

  it("follows the active step: its first quest in the log with an item", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966 }, { id = 1000, item = BOWL }, { id = 967, item = TALISMAN } })
    step(ns, fake, { { 4763, "pickup" }, { 966, "objective" }, { 1000, "objective" }, { 967, "objective" } })
    local b = button(fake)
    assert.equal("item:12346", b:GetAttribute("item"))
    assert.equal(BOWL.icon, b.icon:GetTexture())
    -- the next step
    step(ns, fake, { { 967, "objective" } })
    assert.is_true(b:IsShown())
    assert.equal("item:12355", b:GetAttribute("item"))
    assert.equal(TALISMAN.icon, b.icon:GetTexture())
    fake.enter(b)
    assert.equal(TALISMAN.link, fake.tooltip.link)
    fake.leave(b)
    -- a step without an item
    step(ns, fake, { { 966, "objective" } })
    assert.is_false(b:IsShown())
    -- folded, the section shows no block: no button either; unfolded it is back
    step(ns, fake, { { 1000, "objective" } })
    assert.is_true(b:IsShown())
    ns.Settings.set("sectionCollapsed", true)
    fake.flush()
    assert.is_false(b:IsShown())
    ns.Settings.set("sectionCollapsed", false)
    fake.flush()
    assert.is_true(b:IsShown())
    assert.same(besideBlock(ns, b), { b:GetPoint(1) })
    -- the section turned off
    ns.Settings.set("taskBox", false)
    fake.flush()
    assert.is_false(ns.UI.Section.frame:IsShown())
    assert.is_false(b:IsShown())
    assert.equal(1, #fake.findAll(function(w) return w.template == SECURE and w.name == NAME end))
    assert.same({}, env.errors)
  end)

  it("in combat nothing secure changes until PLAYER_REGEN_ENABLED; the shown button stays and keeps its item", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL }, { id = 967, item = TALISMAN }, { id = 1000 } })
    step(ns, fake, { { 966, "objective" } })
    local b = button(fake)
    placed(b, 900, 600)
    -- just before the lockdown it lets go of the section's block and stays where it is
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(1, b:GetNumPoints())
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 900, 600 }, { b:GetPoint(1) })
    fake.combat(true)
    -- the section shows the next step at once; the button waits
    step(ns, fake, { { 967, "objective" } })
    assert.is_true(b:IsShown())
    assert.equal("item:12346", b:GetAttribute("item"))
    assert.equal(BOWL.icon, b.icon:GetTexture())
    step(ns, fake, { { 1000, "objective" } }) -- no item: it still shows
    assert.is_true(b:IsShown())
    ns.Settings.set("sectionCollapsed", true)
    fake.flush()
    assert.is_true(b:IsShown())
    ns.Settings.set("sectionCollapsed", false)
    step(ns, fake, { { 967, "objective" } })
    assert.same({}, fake.blocked) -- nothing protected was tried
    -- after the fight: the new step's item, beside the block again
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_true(b:IsShown())
    assert.equal("item:12355", b:GetAttribute("item"))
    assert.equal(TALISMAN.icon, b.icon:GetTexture())
    assert.same(besideBlock(ns, b), { b:GetPoint(1) })
    fake.flush()
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("a hidden button has no anchor to the block: out of combat after an item goes, and at combat start", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL }, { id = 1000 } })
    step(ns, fake, { { 966, "objective" } })
    local b = button(fake)
    assert.same(besideBlock(ns, b), { b:GetPoint(1) })
    step(ns, fake, { { 1000, "objective" } })
    assert.is_false(b:IsShown())
    assert.equal(0, b:GetNumPoints())
    -- a hidden button at the start of a fight is not on the block either
    b:SetPoint("TOPRIGHT", ns.UI.Section.frame.block, "TOPLEFT", -GAP, 0)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(0, b:GetNumPoints())
    assert.is_false(b:IsShown())
    assert.same({}, fake.blocked)
  end)

  it("a step with an item that comes in combat gets its button after the fight; one without hides then", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL }, { id = 1000 } })
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    step(ns, fake, { { 966, "objective" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake)) -- no secure frame is made in combat
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    local b = button(fake)
    assert.is_true(b:IsShown())
    assert.equal("item:12346", b:GetAttribute("item"))
    -- a fight that ends on a step without an item
    placed(b, 900, 600)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    step(ns, fake, { { 1000, "objective" } })
    assert.is_true(b:IsShown())
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_false(b:IsShown())
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("without the client's quest item API there is no button and no error", function()
    local ns, env, fake = load()
    setLog(env, fake, { { id = 966, item = BOWL } })
    env.GetQuestLogSpecialItemInfo = nil
    step(ns, fake, { { 966, "objective" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake))
    assert.same({}, env.errors)
  end)

  it("without the secure template (or the Cooldown type) it does without, with no error", function()
    -- the client refuses the secure template: no button
    local ns, env, fake = load({ wrap = { CreateFrame = function(create)
      return function(kind, name, parent, template)
        if template == SECURE then error("no secure template") end
        return create(kind, name, parent, template)
      end
    end } })
    setLog(env, fake, { { id = 966, item = BOWL } })
    step(ns, fake, { { 966, "objective" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(button(fake))
    assert.same({}, env.errors)
    -- no Cooldown frame type: the button without its swipe
    ns, env, fake = load({ wrap = {} })
    setLog(env, fake, { { id = 966, item = BOWL, cooldown = { 100, 30, 1 } } })
    step(ns, fake, { { 966, "objective" } })
    local b = button(fake)
    assert.is_true(b:IsShown())
    assert.is_nil(b.cooldown)
    ns.Events.dispatch("BAG_UPDATE_COOLDOWN")
    assert.same({}, env.errors)
  end)

  it("a client without UI/QuestItem.lua (an update loaded with a /reload only): the section alone", function()
    local ns, env, fake = ui.withoutFiles({ FILE }, ui.load, { state = "S18", chardb = { settings = { guide = false } } })
    fake.flush()
    setLog(env, fake, { { id = 966, item = BOWL } })
    step(ns, fake, { { 966, "objective" } })
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.is_nil(ns.UI.QuestItem)
    assert.is_nil(button(fake))
    assert.same({}, env.errors)
  end)

  -- 1.6.3 (the owner: "the item I have to use in a quest, left of the part where that quest is
  -- numbered"): each "Next:" card whose quests have an item to use gets its own button left of the
  -- card's number, at the card's top: card "2." LevelingAdvisorQuestItemButton2, and so on.
  describe("on the \"Next:\" cards (1.6.3)", function()
    local CARD = "2. Here\n    Quest\n        Do it"
    local function cards(ns, fake, steps)
      local lines = {}
      for i = 1, #steps do lines[i] = CARD:gsub("^2", tostring(i + 1)) end
      ns.UI.Section.setNext(lines, nil, steps)
      fake.flush()
    end
    local function cardTop(ns, i) return select(5, ns.UI.Section.frame.next[i]:GetPoint(1)) end
    local function beside(ns, y) return { "TOPRIGHT", ns.UI.Section.frame.block, "TOPLEFT", -GAP, y } end

    it("a card's quest item sits left of the card's number, on its own secure item button", function()
      local ns, env, fake = load()
      setLog(env, fake, { { id = 966, item = BOWL }, { id = 967, item = TALISMAN, charges = 4 }, { id = 1000 } })
      step(ns, fake, { { 966, "objective" } })
      cards(ns, fake, { { kind = "step", quests = { 1000, 967 } }, { kind = "step", quests = { 1000 } },
        { kind = "travel" } })
      local b = fake.named(NAME .. "2")
      assert.is_true(b:IsShown())
      assert.equal(SECURE, b.template)
      assert.equal(env.UIParent, b:GetParent())
      assert.equal("item", b:GetAttribute("type"))
      assert.equal("item:12355", b:GetAttribute("item")) -- the card's first quest with an item
      assert.equal(TALISMAN.icon, b.icon:GetTexture())
      assert.equal("4", b.Count:GetText())
      assert.is_true(cardTop(ns, 1) < 0)
      assert.same(beside(ns, cardTop(ns, 1)), { b:GetPoint(1) })
      -- the block's own button stays the block's
      assert.equal("item:12346", button(fake):GetAttribute("item"))
      assert.same(besideBlock(ns, button(fake)), { button(fake):GetPoint(1) })
      -- cards without an item to use (or a ride) get none
      assert.is_nil(fake.named(NAME .. "3"))
      assert.is_nil(fake.named(NAME .. "4"))
      -- its tooltip is the log entry's item (log index 2)
      local asked
      fake.tooltip.SetQuestLogSpecialItem = function(_, index) asked = index end
      fake.enter(b)
      assert.equal(2, asked)
      fake.leave(b)
      assert.same({}, fake.blocked)
      assert.same({}, env.errors)
    end)

    it("a card's button shows without one on the block, and one that would overlap the button above goes under it", function()
      local ns, env, fake = load()
      setLog(env, fake, { { id = 966, item = BOWL }, { id = 967, item = TALISMAN }, { id = 1000 } })
      step(ns, fake, { { 1000, "objective" } })
      cards(ns, fake, { { kind = "step", quests = { 966 } }, { kind = "step", quests = { 967 } } })
      assert.is_nil(button(fake))
      local b2, b3 = fake.named(NAME .. "2"), fake.named(NAME .. "3")
      assert.same(beside(ns, cardTop(ns, 1)), { b2:GetPoint(1) })
      -- the cards are shorter than a button here: the second goes under the first
      local y3 = math.min(cardTop(ns, 2), cardTop(ns, 1) - 26 - GAP)
      assert.same(beside(ns, y3), { b3:GetPoint(1) })
      assert.equal("item:12355", b3:GetAttribute("item"))
      assert.same({}, env.errors)
    end)

    it("follows the cards: gone with its card or its item, hidden while folded, and waits out a fight", function()
      local ns, env, fake = load()
      setLog(env, fake, { { id = 966, item = BOWL }, { id = 967, item = TALISMAN }, { id = 1000 } })
      step(ns, fake, { { 1000, "objective" } })
      cards(ns, fake, { { kind = "step", quests = { 967 } } })
      local b = fake.named(NAME .. "2")
      assert.is_true(b:IsShown())
      -- the card's quest has no item now
      cards(ns, fake, { { kind = "step", quests = { 1000 } } })
      assert.is_false(b:IsShown())
      assert.equal(0, b:GetNumPoints())
      -- back, then no card at all
      cards(ns, fake, { { kind = "step", quests = { 967 } } })
      assert.is_true(b:IsShown())
      cards(ns, fake, {})
      assert.is_false(b:IsShown())
      -- folded: none; unfolded: back
      cards(ns, fake, { { kind = "step", quests = { 967 } } })
      ns.Settings.set("sectionCollapsed", true)
      fake.flush()
      assert.is_false(b:IsShown())
      ns.Settings.set("sectionCollapsed", false)
      fake.flush()
      assert.is_true(b:IsShown())
      -- a fight: it lets go of the block and stays; the cards change, it waits
      placed(b, 880, 560)
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 880, 560 }, { b:GetPoint(1) })
      fake.combat(true)
      cards(ns, fake, { { kind = "step", quests = { 966 } } })
      assert.is_true(b:IsShown())
      assert.equal("item:12355", b:GetAttribute("item"))
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.equal("item:12346", b:GetAttribute("item"))
      assert.same(beside(ns, cardTop(ns, 1)), { b:GetPoint(1) })
      assert.same({}, fake.blocked)
      assert.same({}, env.errors)
    end)

    it("a card past the shown steps (Settings sectionSteps) gets no button", function()
      local ns, env, fake = load()
      setLog(env, fake, { { id = 966, item = BOWL }, { id = 967, item = TALISMAN }, { id = 1000 } })
      ns.Settings.set("sectionSteps", 3) -- the least (1.12.0)
      step(ns, fake, { { 1000, "objective" } })
      cards(ns, fake, { { kind = "step", quests = { 966 } }, { kind = "step", quests = { 1000 } },
        { kind = "step", quests = { 1000 } }, { kind = "step", quests = { 967 } } })
      assert.is_true(fake.named(NAME .. "2"):IsShown())
      assert.is_nil(fake.named(NAME .. "5"))
      assert.same({}, env.errors)
    end)
  end)
end)
