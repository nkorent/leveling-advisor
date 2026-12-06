-- 0.9.0 Task 4b (owner, 2026-11-30 20:44): "can you show more than just 2 steps? maybe 10 steps?
-- because some quests can be done at the same time." The Leveling Advisor section shows up to
-- `sectionSteps` next lines (setting, default 10, 1-10). 1.4.0 (the owner: "Next" was hard to
-- read): one line per quest of a step, numbered by step ("2. " from the step after the current one;
-- a step's later quests indented), the quest's name first (in the title colour) for an objective,
-- with its count. The book keeps 8.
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
    opts.patch = patch
    ns, env, fake = ui.load(opts)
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
    it("is per account, 10 by default, 1 to 10 in steps of 1, and no compute when it changes", function()
      load()
      assert.equal(10, ns.Settings.DEFAULTS.sectionSteps)
      assert.same({ min = 1, max = 10, step = 1 }, ns.Settings.RANGES.sectionSteps)
      assert.is_nil(ns.Settings.ENGINE.sectionSteps)
      assert.is_nil(ns.Settings.PER_CHARACTER.sectionSteps)
      assert.equal(10, ns.Settings.number("sectionSteps"))
      ns.db.settings.sectionSteps = 99
      assert.equal(10, ns.Settings.number("sectionSteps"))
      ns.db.settings.sectionSteps = 0
      assert.equal(1, ns.Settings.number("sectionSteps"))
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
      -- numbered by step from 2, in order; a step's later quests (indented) carry no number; a
      -- step the box has no words for is its title
      local expect = 2
      for i = 1, 10 do
        local text = f.next[i]:GetText()
        local n = tonumber(text:match("^(%d+)%. "))
        if n then
          assert.equal(expect, n, text)
          local s = route.steps[n]
          if not (s.words or s.line) then assert.equal(n .. ". " .. s.title, text) end
          expect = expect + 1
        else
          assert.is_truthy(text:find("^%s+"), text)
        end
      end
      assert.same({}, env.errors)
    end)

    it("shows the steps the route has when there are fewer", function()
      load()
      local long = longPlan(5)
      -- steps 2 to 5; a step with two quests is two lines
      local last = 0
      for i = 1, 10 do
        if fake.visible(f.next[i]) then last = tonumber(f.next[i]:GetText():match("^(%d+)%. ")) or last end
      end
      assert.equal(5, last)
      assert.is_true(visibleNext() >= 4)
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
        -- the line's step: its number, or the number of the line above it (a step's later quest)
        local n
        for j = i, 1, -1 do
          n = tonumber(f.next[j]:GetText():match("^(%d+)%. "))
          if n then break end
        end
        local s = long.steps[n]
        assert.same({ s.mapID, s.x, s.y }, { show.calls[#show.calls][1], show.calls[#show.calls][2],
          show.calls[#show.calls][3] })
      end
      assert.equal(3, show.n)
      assert.same({}, env.errors)
    end)

    it("with 1 step shown: the \"Next:\" label and exactly one line, and the lines come back at 3", function()
      load()
      longPlan(14)
      ns.Settings.set("sectionSteps", 1)
      fake.flush()
      assert.equal(1, visibleNext())
      assert.is_true(fake.visible(f.nextLabel))
      assert.is_false(fake.visible(f.next[2]))
      ns.Settings.set("sectionSteps", 3)
      fake.flush()
      assert.equal(3, visibleNext())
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
      ns.Settings.set("sectionSteps", 2)
      fake.flush()
      assert.equal(2, visibleNext())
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
      -- one line per quest: the first numbered, the second indented; each with its quest and count
      local first, second = f.next[1]:GetText(), f.next[2]:GetText()
      assert.is_truthy(first:find("^2%. |cff%x+The Tower of Althalaxx|r: Kill Marine Tidehunter  0/10$"))
      assert.is_truthy(second:find("^%s+|cff%x+[^|]+|r: Kill Young Panther  0/4$"))
      assert.is_truthy(f.next[3]:GetText():find("^3%. "))
    end)

    it("an objective step with no index lists its objectives; a single action stays as it was", function()
      load()
      local words = ns.UI.Model.boxWords({ { 966, "objective", 1 } }, ns.Advisor.last.state, ns.Advisor.db)
      assert.equal("Kill Marine Tidehunter", words)
      longPlan(3, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 } } }
      end)
      assert.is_truthy(f.next[1]:GetText():find("^2%. |cff%x+The Tower of Althalaxx|r: Kill Marine Tidehunter  0/10$"))
    end)

    it("a long line is cut to the section's width: one line, never wrapped", function()
      load()
      longPlan(4, function(steps)
        steps[2] = { mapID = 1439, x = 50, y = 50, actions = { { 966, "objective", 1 }, { 4763, "objective", 1 },
          { 966, "turnin" }, { 4763, "pickup" } } }
      end)
      local fs = f.next[1]
      assert.is_false(fs.wordWrap)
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

    local function pitch()
      local _, _, _, _, y1 = f.next[1]:GetPoint(1)
      local _, _, _, _, y2 = f.next[2]:GetPoint(1)
      return y1 - y2
    end

    it("shows fewer lines when the section would run past the bottom, never more than asked", function()
      load()
      longPlan(14)
      assert.equal(10, visibleNext())
      local full = f:GetHeight()
      local p = pitch()
      assert.is_true(p > 0)
      -- room for exactly 6 lines under the block: the section 4 lines shorter than with all 10
      topAt(full - 4 * p + 1)
      Section.refresh()
      fake.flush()
      assert.equal(6, visibleNext())
      assert.is_true(f:GetHeight() <= full - 4 * p)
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
      topAt(f:GetHeight() - 10 * pitch() - 1) -- no room even under the block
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
