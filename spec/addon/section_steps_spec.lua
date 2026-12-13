-- 0.9.0 Task 4b (owner, 2026-11-30 20:44): "can you show more than just 2 steps? maybe 10 steps?
-- because some quests can be done at the same time." The Leveling Advisor section shows up to
-- `sectionSteps` next steps (setting, default 10, 1-10), one card per step. 1.5.0 (the owner:
-- "Next" should be clearer, a rough overview of the quests): a card is the step's number and place
-- ("2. Darkshore"; a pickup's or turn-in's NPC), then each quest's name in the title colour and,
-- under it, what to do there with its count ("Turn in ~880 XP", "Pick up"). The book keeps 8.
local ui = require("spec.helpers.ui")

local WIDTH_LINE = 240 -- the section's text column: CONTENT_W (260 - 20)

describe("Section: more steps", function()
  -- two quests with a kill objective each, so one step can hold both
  local function patch(data)
    data.quests[966][26] = { { 1, 3371, "Marine Tidehunter", 10 } }
    data.quests[4763][26] = { { 1, 3372, "Young Panther", 4 } }
  end

  local ns, env, fake, Section, f

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or ui.g18()
    opts.chardb = opts.chardb or {}
    opts.patch = opts.patch or patch
    ns, env, fake = ui.load(opts)
    -- the most steps (5 by default since 1.5.0), as these specs were written for
    if not opts.defaultSteps then ns.Settings.set("sectionSteps", 10) end
    fake.flush()
    Section = ns.UI.Section
    f = Section.frame
  end

  -- The guide's plan with `n` steps: the fixture's 6, cycled (the same quests, again open).
  local function longPlan(n, edit)
    local p = ns.Advisor.plan(1439)
    local steps = {}
    for i = 1, n do steps[i] = p.steps[(i - 1) % 6 + 1] end
    if edit then edit(steps) end
    local long = { mapID = 1439, steps = steps }
    ui.spy(ns.Advisor, "routePlan", function() return long end)
    Section.refresh()
    fake.flush()
    return long
  end

  local function visibleNext()
    local n = 0
    for i = 1, 10 do
      if f.next[i] and fake.visible(f.next[i]) then n = n + 1 end
    end
    return n
  end

  describe("the setting sectionSteps", function()
    it("is per account, 5 by default (1.5.0; 10 before), 3 to 10 in steps of 1 (1.12.0; from 1 before), and no compute when it changes", function()
      load({ defaultSteps = true })
      assert.equal(5, ns.Settings.DEFAULTS.sectionSteps) -- 1.5.0: a step is a card
      assert.same({ min = 3, max = 10, step = 1 }, ns.Settings.RANGES.sectionSteps)
      assert.is_nil(ns.Settings.ENGINE.sectionSteps)
      assert.is_nil(ns.Settings.PER_CHARACTER.sectionSteps)
      assert.equal(5, ns.Settings.number("sectionSteps"))
      ns.db.settings.sectionSteps = 99
      assert.equal(10, ns.Settings.number("sectionSteps"))
      ns.db.settings.sectionSteps = 0
      assert.equal(3, ns.Settings.number("sectionSteps"))
      assert.is_string(ns.Settings.tip("sectionSteps"))
    end)
  end)

  describe("the leveling route", function()
    it("shows up to 10 next steps, in the plan's order, from the step after the current one", function()
      load()
      local long = longPlan(14)
      local route = ns.UI.Model.yourRoute(long, ns.Advisor.last.state, ns.Advisor.db, 11)
      assert.equal(11, #route.steps)
      assert.equal(10, visibleNext())
      assert.is_nil(f.next[11])
      -- a card per step, numbered from 2; a step the box has no words for is its title
      for i = 1, 10 do
        local text = f.next[i]:GetText()
        -- 1.12.0: the number stands in the card's round badge, not in its text
        assert.equal(tostring(i + 1), f.nextBadges[i].number:GetText())
        assert.is_true(fake.visible(f.nextBadges[i]))
        assert.is_nil(text:find("^%d+%. "), text)
        local s = route.steps[i + 1]
        if not (s.words or s.line) then assert.equal(s.title, text) end
      end
      assert.same({}, env.errors)
    end)

    it("shows the steps the route has when there are fewer", function()
      load()
      local long = longPlan(5)
      assert.equal(4, visibleNext())
      assert.is_false(fake.visible(f.next[5]))
      assert.same({}, env.errors)
    end)

    it("the book still shows 8 steps; the section's longer route is the same plan, asked for more", function()
      load()
      local long = longPlan(14)
      local Model = ns.UI.Model
      assert.equal(8, #Model.yourRoute(long, ns.Advisor.last.state, ns.Advisor.db).steps)
      assert.equal(8, #Model.topRoute(ns.Advisor.last.state, ns.Advisor.db).steps)
      assert.equal(10, #Model.yourRoute(long, ns.Advisor.last.state, ns.Advisor.db, 10).steps)
      assert.equal(14, Model.yourRoute(long, ns.Advisor.last.state, ns.Advisor.db, 10).count)
    end)

    it("each line keeps the click: the step's place on the map, with the ring", function()
      load()
      local long = longPlan(14)
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      for _, i in ipairs({ 1, 5, 10 }) do
        local hit = f.nextHits[i]
        assert.is_true(fake.visible(hit))
        hit:GetScript("OnMouseUp")(hit, "LeftButton")
        local s = long.steps[i + 1]
        assert.same({ s.mapID, s.x, s.y }, { show.calls[#show.calls][1], show.calls[#show.calls][2],
          show.calls[#show.calls][3] })
      end
      assert.equal(3, show.n)
      assert.same({}, env.errors)
    end)

    it("with 3 steps shown (the least, 1.12.0): the \"Next:\" label and exactly three lines, and more come back at 5", function()
      load()
      longPlan(14)
      ns.Settings.set("sectionSteps", 1)
      fake.flush()
      assert.equal(3, visibleNext())
      assert.is_true(fake.visible(f.nextLabel))
      assert.is_false(fake.visible(f.next[4]))
      assert.is_false(fake.visible(f.nextBadges[4]))
      ns.Settings.set("sectionSteps", 5)
      fake.flush()
      assert.equal(5, visibleNext())
      assert.same({}, env.errors)
    end)

    it("a count change redraws at once from the same lines: no route is computed again", function()
      load()
      longPlan(14)
      local route = ui.spy(ns.UI.Model, "yourRoute")
      ns.Settings.set("sectionSteps", 4)
      fake.flush()
      assert.equal(4, visibleNext())
      local h4 = f:GetHeight()
      ns.Settings.set("sectionSteps", 3)
      fake.flush()
      assert.equal(3, visibleNext())
      assert.is_true(f:GetHeight() < h4)
      ns.Settings.set("sectionSteps", 10)
      fake.flush()
      assert.equal(10, visibleNext())
      assert.equal(0, route.n)
      assert.same({}, env.errors)
    end)

    it("building the lines allocates once per plan: a refresh with nothing changed reads the cache", function()
      load()
      longPlan(14)
      local route = ui.spy(ns.UI.Model, "yourRoute")
      for _ = 1, 5 do
        Section.refresh()
        fake.flush()
      end
      assert.equal(0, route.n)
    end)
  end)

  describe("one line per step", function()
    it("a step with several actions at one place joins their words with ' + '", function()
      load()
      longPlan(4, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 }, { 4763, "objective", 1 } } }
      end)
      -- one card, as a quest reads in the game's tracker (1.13.0): the zone in white, then each
      -- quest in gold flush under it and its things to do with the count as a dashed line
      assert.equal("|cffffffffDarkshore|r\n|cffffd100The Tower of Althalaxx|r\n- Kill Marine Tidehunter  0/10\n"
        .. "|cffffd100The Blackwood Corrupted|r\n- Kill Young Panther  0/4", f.next[1]:GetText())
      -- the label has a line of its own: the cards start at the section's left edge, under it,
      -- and stand apart
      local _, _, _, labelX, labelY = f.nextLabel:GetPoint(1)
      local _, _, _, badgeX, badgeY = f.nextBadges[1]:GetPoint(1)
      local _, _, _, textX, textY = f.next[1]:GetPoint(1)
      local _, _, _, _, secondY = f.next[2]:GetPoint(1)
      assert.equal(0, labelX)
      assert.equal(0, badgeX)
      assert.equal(ns.UI.Style.STEP_BADGE_SIZE + 4, textX)
      assert.is_true(textY < labelY and badgeY < labelY)
      assert.is_true(textY - secondY >= f.next[1]:GetStringHeight() + 4 + 8)
      assert.equal("3", f.nextBadges[2].number:GetText())
      assert.equal(3, visibleNext())
    end)

    it("a card counts from the quest log: 3/10 once three are killed (1.6.2)", function()
      load()
      fake.setLog(966, { complete = false, objectives = { { text = "Marine Tidehunter slain: 3/10", type = "monster",
        finished = false, numFulfilled = 3, numRequired = 10 } } })
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 } } }
      end)
      assert.equal("|cffffffffDarkshore|r\n|cffffd100The Tower of Althalaxx|r\n- Kill Marine Tidehunter  3/10",
        f.next[1]:GetText())
    end)

    it("a turn-in shows the quest's rewards as icons, each with the item's tooltip (1.6.2)", function()
      load({ patch = function(data)
        patch(data)
        data.quests[966][16] = { choice = { { 15204, 1 }, { 15202, 1 } }, fixed = { { 15203, 1 } } }
      end })
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "turnin" } } }
      end)
      local text = f.next[1]:GetText()
      assert.is_truthy(text:find("\n- Turn in", 1, true))
      -- "Rewards", then a clear line as high as the icons the section lays over it (1.13.0)
      assert.is_truthy(text:find("\n- Rewards\n|TInterface\\Common\\spacer:26:1|t", 1, true))
      assert.equal(26, f.nextIcons[1][1]:GetWidth())
      local icons = f.nextIcons[1]
      assert.same({ 15204, 15202, 15203 }, { icons[1].laItem, icons[2].laItem, icons[3].laItem })
      assert.is_true(fake.visible(icons[1]))
      icons[1]:GetScript("OnEnter")(icons[1])
      assert.is_true(fake.tooltip:IsShown())
      -- a card with no turn-in has none
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 } } }
      end)
      assert.is_false(fake.visible(icons[1]))
      assert.same({}, env.errors)
    end)

    it("a card whose quest has an item to use gets the item's button left of its number (1.6.3)", function()
      load()
      fake.setLog(966, { complete = false })
      env.C_QuestLog.GetLogIndexForQuestID = function(id) return id == 966 and 1 or nil end
      env.GetQuestLogSpecialItemInfo = function(i)
        if i == 1 then return "|cffffffff|Hitem:12346::::::::18:::::::::|h[Empty Cleansing Bowl]|h|r", 135003, 1, false end
      end
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 } } }
      end)
      local b = fake.named("LevelingAdvisorQuestItemButton2")
      assert.is_true(b:IsShown())
      assert.equal("item:12346", b:GetAttribute("item"))
      assert.same({ "TOPRIGHT", f.block, "TOPLEFT", -4, select(5, f.next[1]:GetPoint(1)) }, { b:GetPoint(1) })
      -- the next card has no such quest
      assert.is_nil(fake.named("LevelingAdvisorQuestItemButton3"))
      assert.same({}, env.errors)
    end)

    it("an objective step with no index lists its objectives; a single action stays as it was", function()
      load()
      local words = ns.UI.Model.boxWords({ { 966, "objective", 1 } }, ns.Advisor.last.state, ns.Advisor.db)
      assert.equal("Kill Marine Tidehunter", words)
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 } } }
      end)
      assert.equal("|cffffffffDarkshore|r\n|cffffd100The Tower of Althalaxx|r\n- Kill Marine Tidehunter  0/10",
        f.next[1]:GetText())
    end)

    it("a long line wraps within the section's width, it is not cut (1.13.0)", function()
      load()
      longPlan(4, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 }, { 4763, "objective", 1 },
          { 966, "turnin" }, { 4763, "pickup" } } }
      end)
      local fs = f.next[1]
      assert.is_true(fs.wordWrap)
      assert.is_true(fs:GetWidth() <= WIDTH_LINE)
      assert.is_true(fs:GetWidth() > 0)
      assert.is_true(f.next[1]:GetText():find(" + ", 1, true) ~= nil)
    end)

    it("the joined line is the Model's: the step keeps its words and title for the book", function()
      load()
      local plan = ns.Advisor.plan(1439)
      local step = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 }, { 4763, "objective", 1 } } }
      local p = { mapID = 1439, steps = { plan.steps[1], step } }
      local route = ns.UI.Model.yourRoute(p, ns.Advisor.last.state, ns.Advisor.db)
      assert.equal("Kill Marine Tidehunter", route.steps[2].words)
      assert.equal("Kill Marine Tidehunter", route.steps[2].title)
      assert.equal("Kill Marine Tidehunter + Kill Young Panther", route.steps[2].line)
      -- a step with one thing to do has no separate line
      assert.is_nil(route.steps[1].line)
    end)
  end)

  describe("the screen's bottom", function()
    -- the section's top at `top` (px, the client's GetTop)
    local function topAt(top) f.GetTop = function() return top end end

    -- card i's top, and the y under it (its text's height, at least a line's 12, and the gap of 4):
    -- the cards differ in height since their text wraps (1.13.0)
    local function topOf(i)
      local _, _, _, _, y = f.next[i]:GetPoint(1)
      return y
    end
    local function below(i)
      return topOf(i) - math.max(f.next[i]:GetStringHeight(), 12) - 4
    end

    it("shows fewer lines when the section would run past the bottom, never more than asked", function()
      load()
      longPlan(14)
      assert.equal(10, visibleNext())
      local full = f:GetHeight()
      local p = below(6) - below(10)
      assert.is_true(p > 0)
      -- room for exactly 6 lines under the block: the section shorter by the last 4 than with all 10
      topAt(full - p + 1)
      Section.refresh()
      fake.flush()
      assert.equal(6, visibleNext())
      assert.is_true(f:GetHeight() <= full - p)
      -- the screen grows: the lines come back
      topAt(5000)
      Section.refresh()
      fake.flush()
      assert.equal(10, visibleNext())
      -- the setting still caps: 3 asked, plenty of room
      ns.Settings.set("sectionSteps", 3)
      fake.flush()
      assert.equal(3, visibleNext())
      assert.same({}, env.errors)
    end)

    it("shows none when not even one fits, and all of them without a readable top", function()
      load()
      longPlan(14)
      topAt(f:GetHeight() - (topOf(1) - below(10)) - 1) -- no room even under the block
      Section.refresh()
      fake.flush()
      assert.equal(0, visibleNext())
      assert.is_false(fake.visible(f.nextLabel))
      f.GetTop = function() return nil end
      Section.refresh()
      fake.flush()
      assert.equal(10, visibleNext())
      assert.same({}, env.errors)
    end)
  end)
end)
