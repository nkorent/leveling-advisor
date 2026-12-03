-- Timed quests (1.1.0, the owner's report of 2026-12-03: "it told me to take a timed quest with a
-- 2-hour limit, and then it did not take me to do it first, it sent me around"). The plan side
-- (Core/Plan.lua: a quest that comes into the log with a timer reorders the plan in place; the
-- optimizer's order keeps it) and the section (UI/Section.lua: "29:41 left" on the active step, and
-- a warning when the route needs more than Tuning.TIMED_WARN_SHARE of the time left). The engine's
-- rule is spec/engine/timed_spec.lua's.
local ui = require("spec.helpers.ui")

local DARKSHORE = 1439
local T = 4763 -- The Blackwood Corrupted: picked up at 37.4, 40.1, its objective at 52.5, 33.4

local function at(s, x, y)
  s.x, s.y = x, y
  return s
end

-- G18 (ui.g18) with extra log entries, the player at x, y.
local function g18(x, y, log)
  return at(ui.g18(log), x or 38, y or 41)
end
-- 4763 just taken where it is given; `left`: its timer's seconds left (nil: not timed).
local function took(left, x, y)
  return g18(x or 37.4, y or 40.1, { [T] = { complete = false, timeLeft = left } })
end

local function labels(steps)
  local out = {}
  for i, s in ipairs(steps) do
    local l = {}
    for j, a in ipairs(s.actions) do l[j] = a[1] .. ":" .. a[2] end
    out[i] = l
  end
  return out
end

local EITHER = { "7003:pickup", "7003:turnin" } -- Either Way at 40, 40
local LOST_MINE = { "1000:pickup", "1000:objective", "1000:turnin" } -- at 60.3, 20.3
local ALTHALAXX = { "966:objective", "966:turnin", "967:pickup", "967:objective", "967:turnin" } -- 55.6, 25.5

describe("a timed quest and the plan", function()
  local ns, env, fake, A

  local function load(state)
    ns, env, fake = ui.load({ state = state or g18(), chardb = { settings = { guide = false } } })
    A = ns.Advisor
  end

  local function plan()
    local p = A.plan(DARKSHORE)
    fake.flush()
    return p
  end

  local function result(state)
    fake.setState(state)
    return A.plan(DARKSHORE)
  end

  local function current(p)
    return ns.UI.Model.route(p, A.last.state, A.db).current
  end

  -- The fixture's plan for G18 (spec/addon/follow_plan_spec.lua): 1 4763's pickup, 2 Either Way,
  -- 3 4763's objective, 4 The Lost Mine, 5 The Tower of Althalaxx, 6 4763's turn-in.
  local PLAN = { { "4763:pickup" }, EITHER, { "4763:objective" }, LOST_MINE, ALTHALAXX, { "4763:turnin" } }

  it("a timed quest picked up mid-route: its objective and turn-in follow at once, in place", function()
    load()
    local p = plan()
    assert.same(PLAN, labels(p.steps))
    local routes = ui.spy(ns.Engine, "route")
    local told = 0
    A.onPlan(function(_, which) if which == p then told = told + 1 end end)
    assert.equal(p, result(took(7200)))
    -- Either Way lies on the way to the objective (40 yd off it); The Lost Mine and Althalaxx go
    -- after the turn-in
    assert.same({ { "4763:pickup" }, EITHER, { "4763:objective" }, { "4763:turnin" }, LOST_MINE, ALTHALAXX },
      labels(p.steps))
    assert.equal(2, current(p))
    assert.equal(0, routes.n) -- no re-plan: the plan's own order, changed in place
    fake.flush()
    assert.equal(1, told) -- the views redraw on a later frame
    -- the next results change nothing
    local steps = p.steps
    assert.equal(p, result(took(7190)))
    assert.equal(steps, p.steps)
    assert.same({}, env.errors)
  end)

  it("without a timer the plan is today's: the same order, untouched", function()
    load()
    local p = plan()
    local steps = p.steps
    assert.equal(p, result(took(nil)))
    assert.equal(steps, p.steps)
    assert.same(PLAN, labels(p.steps))
    assert.same({}, env.errors)
  end)

  it("an in-log timed quest with 30 min left comes first in a new plan, and after the optimizer", function()
    load(took(1800, 38, 41))
    local p = A.plan(DARKSHORE)
    -- Either Way (26 yd off the way to the objective) first, then 4763's objective and turn-in
    local want = { EITHER, { "4763:objective" }, { "4763:turnin" } }
    assert.same(want, { labels(p.steps)[1], labels(p.steps)[2], labels(p.steps)[3] })
    fake.flush() -- the optimizer's order replaces the steps
    assert.same(want, { labels(p.steps)[1], labels(p.steps)[2], labels(p.steps)[3] })
    assert.same({}, env.errors)
  end)

  it("the optimizer's order swapped in after the pickup keeps the timed block", function()
    load()
    local p = A.plan(DARKSHORE) -- its optimizer's job waits for the next frame
    assert.is_true(p.improving)
    assert.equal(p, result(took(7200)))
    fake.flush()
    assert.is_nil(p.improving)
    -- the pickup done is left out of the optimizer's order (swapIn)
    assert.same({ EITHER, { "4763:objective" }, { "4763:turnin" }, LOST_MINE, ALTHALAXX }, labels(p.steps))
    assert.same({}, env.errors)
  end)
end)

describe("TaskBox.timedLine", function()
  local ns = ui.load({ noData = true })
  local line = ns.UI.TaskBox.timedLine

  it("warns only when the route needs more than 0.8 of the time left", function()
    assert.equal(0.8, ns.Tuning.TIMED_WARN_SHARE)
    assert.is_nil(line(T, 480, 600))
    assert.same({ text = "Timed: about 9 min needed, 10 min left", done = false, warn = true, questID = T },
      line(T, 540, 600))
    -- whole minutes, at least one; an hour and more as hours and minutes
    assert.equal("Timed: about 1 min needed, 1 min left", line(T, 20, 20).text)
    assert.equal("Timed: about 1 h 5 min needed, 1 h 0 min left", line(T, 3900, 3600).text)
  end)
end)

describe("the section with a timed quest", function()
  -- The guide is on: the section shows the plan's current step.
  local function load(state, allowed)
    local ns, env, fake = ui.load({ state = state, chardb = {},
      globals = { C_QuestLog = { GetTimeAllowed = allowed } } })
    fake.useClock()
    ns.UI.Section.refresh()
    fake.flush()
    return ns, env, fake, ns.UI.Section.frame
  end

  -- At 4763's objective (52.5, 33.4) with its timer at 29:41 (5419 of 7200 s gone): the plan's
  -- first step is that objective.
  local function atObjective(left)
    return g18(52.5, 33.4, { [T] = { complete = false, timeLeft = left } })
  end
  local function timer(total, elapsed)
    return function(id)
      if id == T then return total, elapsed end
      return nil
    end
  end

  local function lineTexts(f)
    local out = {}
    for _, r in ipairs(f.lines) do
      if r:IsShown() then out[#out + 1] = r.text:GetText() end
    end
    return out
  end

  it("shows the time left on the active step of a timed quest, counted down once a second", function()
    local ns, env, fake, f = load(atObjective(1781), timer(7200, 5419))
    assert.equal("The Blackwood Corrupted", f.title:GetText())
    assert.equal("29:41 left", f.timeLeft:GetText())
    assert.is_true(fake.visible(f.timeLeft))
    -- under the title, over the lines
    assert.is_true(select(5, f.timeLeft:GetPoint(1)) < select(5, f.title:GetPoint(1)))
    assert.is_true(select(5, f.lines[1]:GetPoint(1)) < select(5, f.timeLeft:GetPoint(1)))
    local tick = f.clock:GetScript("OnUpdate")
    assert.is_function(tick)
    local set = ui.spy(f.timeLeft, "SetFormattedText")
    local plain = ui.spy(f.timeLeft, "SetText")
    fake.advance(0.5)
    tick(f.clock, 0.5)
    assert.equal("29:41 left", f.timeLeft:GetText())
    assert.equal(0, set.n) -- the same second: nothing set
    fake.advance(0.5)
    tick(f.clock, 0.5)
    assert.equal("29:40 left", f.timeLeft:GetText())
    fake.advance(1)
    tick(f.clock, 1)
    assert.equal("29:39 left", f.timeLeft:GetText())
    assert.equal(2, set.n) -- once a second, through SetFormattedText (no string made per tick)
    assert.equal(0, plain.n)
    -- past an hour: h:mm:ss
    fake.advance(-3600)
    tick(f.clock, 1)
    assert.equal("1:29:39 left", f.timeLeft:GetText())
    assert.same({}, env.errors)
  end)

  it("says the time left in the client's language", function()
    for code, want in pairs({ deDE = "noch 29:41", ruRU = "осталось 29:41", zhCN = "剩余29:41",
        frFR = "il reste 29:41" }) do
      local ns, env, fake = ui.load({ state = atObjective(1781), chardb = {},
        globals = { C_QuestLog = { GetTimeAllowed = timer(7200, 5419) }, GetLocale = function() return code end } })
      fake.useClock()
      ns.UI.Section.refresh()
      fake.flush()
      assert.equal(want, ns.UI.Section.frame.timeLeft:GetText(), code)
      assert.same({}, env.errors)
    end
  end)

  it("a step of a quest that is not timed shows no time left, and the clock stops", function()
    local _, env, fake, f = load(atObjective(nil), timer(nil))
    assert.equal("The Blackwood Corrupted", f.title:GetText())
    assert.is_false(fake.visible(f.timeLeft))
    assert.is_false(f.clock:IsShown())
    assert.same({}, env.errors)
  end)

  it("no timer API: no time left and no warning (today's section)", function()
    local _, env, fake, f = load(atObjective(nil), nil)
    assert.is_false(fake.visible(f.timeLeft))
    assert.is_false(f.clock:IsShown())
    -- the fixture's 4763 names no objective: the step's one line, nothing more
    assert.same({ "Go to the waypoint" }, lineTexts(f))
    assert.same({}, env.errors)
  end)

  it("warns when the route needs more than 0.8 of the time left", function()
    local state = g18(38, 41, { [T] = { complete = false, timeLeft = 60 } })
    local ns, env, fake, f = load(state, timer(600, 540))
    local A = ns.Advisor
    local plan = A.routePlan()
    local need = ns.Estimate.timedNeed(A.db, A.last.state, plan.steps, T, function(a)
      return A.actionDone(a[1], a[2], A.last.state, a[3])
    end)
    assert.is_true(need > 0.8 * 60)
    local minutes = math.max(1, math.floor(need / 60 + 0.5))
    local text = "Timed: about " .. minutes .. " min needed, 1 min left"
    local row
    for _, r in ipairs(f.lines) do
      if r:IsShown() and r.text:GetText() == text then row = r end
    end
    assert.is_truthy(row, "the warning line")
    assert.same({ 1, 0.125, 0.125 }, { row.text:GetTextColor() })
    -- with an hour left, none
    local _, env2, _, f2 = load(g18(38, 41, { [T] = { complete = false, timeLeft = 3600 } }), timer(7200, 3600))
    for _, r in ipairs(f2.lines) do
      assert.is_falsy(r:IsShown() and (r.text:GetText() or ""):find("^Timed:"))
    end
    assert.same({}, env.errors)
    assert.same({}, env2.errors)
  end)
end)
