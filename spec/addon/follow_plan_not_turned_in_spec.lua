-- 0.9.0 final review, Important 1: a quest of the plan that leaves the log complete is taken for a
-- turn-in the completed list (C_QuestLog.GetAllCompletedQuestIDs) has not caught up with yet. Three
-- never catch up: a finished quest abandoned, a talk-to quest abandoned (counted complete since
-- Task 2e) and a repeatable quest turned in (the client never lists one as completed). When the
-- quest is still in neither the log nor the completed list on the next result, and the plan does
-- not pick it up again, its actions are dropped as progress is marked: no re-plan, a step left
-- with nothing goes, and the guide moves on to the next step. So do the actions of a quest the
-- plan picks up after it (a later quest of its chain, which waits for it). A real turn-in whose
-- completed flag arrives one result late is counted done, not dropped.
local ui = require("spec.helpers.ui")

local DARKSHORE = 1439
-- Patched in: a talk-to quest (nothing to do before its turn-in: our data has no objective and no
-- point, the client lists none) and a repeatable kill quest (flag 16), each at a place of its own.
local TALK, REPEAT = 9401, 9411

local function row(name, flags, place, points, objectives)
  local npc = { 1, 3002, DARKSHORE, place[1], place[2] }
  return { name, 1, nil, nil, 15, 18, 1, DARKSHORE, flags, nil, npc, npc, points, name .. ".",
    nil, nil, 1000, 1, nil, nil, nil, nil, nil, nil, nil, objectives }
end

local function patch(data)
  data.quests[TALK] = row("Speak with Thundris", 0, { 45.0, 30.0 })
  data.quests[REPEAT] = row("Thistle Fur Bounty", 16, { 30.0, 30.0 },
    { { DARKSHORE, 31.0, 31.0, 1 } }, { { 1, 801, "Thistle Boar", 5 } })
end

-- The actions of a step as "id:kind" strings.
local function acts(step)
  local out = {}
  for _, a in ipairs(step.actions) do out[#out + 1] = a[1] .. ":" .. a[2] end
  return out
end

-- Whether some step of the plan has an action of quest id.
local function holds(plan, id)
  for _, step in ipairs(plan.steps) do
    for _, a in ipairs(step.actions) do if a[1] == id then return true end end
  end
  return false
end

describe("A quest that leaves the log complete but is never turned in (0.9.0 final review I1)", function()
  local ns, env, fake, A, routes

  -- The guide on, the plan made for `state` (or by the client `api` the snapshot reads) and its
  -- optimizer's order in.
  local function load(state, api)
    ns, env, fake = ui.load({ state = state, patch = patch, chardb = { settings = { guide = true } } })
    A = ns.Advisor
    A.api = api
    fake.flush()
  end

  -- From here on, Engine.route's calls for Darkshore (a plan made again).
  local function watch()
    routes = 0
    local route = ns.Engine.route
    ns.Engine.route = function(...)
      if select(3, ...) == DARKSHORE then routes = routes + 1 end
      return route(...)
    end
  end

  -- An advisor result for `state` (a Contract B table), its frames run; the route's plan.
  local function result(state)
    fake.setState(state)
    fake.flush()
    return A.routePlan()
  end

  local function current(plan)
    local route = ns.UI.Model.route(plan, A.last.state, A.db)
    return route.current and plan.steps[route.current]
  end

  local function target()
    local t = ns.UI.Guide.target()
    return { t.questID, t.kind }
  end

  it("a finished quest abandoned: its step goes on the second result, with the chain's next quest", function()
    -- G18 beside Gelkak with The Tower of Althalaxx part 2 (966) complete: step 1 turns it in and
    -- does part 3 (967), which waits for it
    local function at(s) s.x, s.y = 55.0, 26.0; return s end
    load(at(ui.g18({ [966] = { complete = true } })))
    local p = A.routePlan()
    local steps = p.steps
    assert.same({ "966:turnin", "967:pickup", "967:objective", "967:turnin" }, acts(steps[1]))
    local second = acts(steps[2])
    assert.same({ 966, "turnin" }, target())
    watch()
    -- 966 abandoned: out of the log, never completed
    local gone = at(ui.g18())
    gone.log[966] = nil
    -- the first result may be a turn-in the completed list has not caught up with: kept
    assert.equal(p, result(gone))
    assert.equal(steps[1], current(p))
    assert.same({ 966, "turnin" }, target())
    -- the second: the step goes, the guide moves on, no re-plan
    assert.equal(p, result(gone))
    assert.is_false(holds(p, 966))
    assert.is_false(holds(p, 967))
    assert.same(second, acts(current(p)))
    assert.same({ p.steps[1].actions[1][1], p.steps[1].actions[1][2] }, target())
    assert.equal(1000, target()[1])
    assert.equal(p, result(gone))
    assert.equal(0, routes)
    assert.same({}, env.errors)
  end)

  it("a talk-to quest abandoned: its step goes on the second result", function()
    -- the client the snapshot reads: S18's druid beside the talk-to quest's NPC, with it and 966
    -- in the log; the client lists no objective for the talk-to quest (Adapter: complete)
    local log = { [966] = false, [TALK] = false }
    local api = {
      faction = function() return "Alliance" end,
      race = function() return 4 end,
      class = function() return "DRUID", 11 end,
      level = function() return 18 end,
      xp = function() return 0 end,
      xpMax = function() return 7300 end,
      mapID = function() return DARKSHORE end,
      position = function(mapID) if mapID == DARKSHORE then return 0.45, 0.301 end end,
      completed = function() return { 4762, 965, 4730, 5061 } end,
      logEntries = function()
        local out = {}
        for id, complete in pairs(log) do out[id] = { complete = complete } end
        return out
      end,
      objectives = function(id) if id == TALK then return {} end end,
      greyAtOrBelow = function() return nil end,
    }
    load(false, api)
    local function compute()
      A.compute()
      fake.flush()
      return A.routePlan()
    end
    local p = compute()
    assert.is_true(A.last.state.log[TALK].complete)
    local steps = p.steps
    assert.same({ TALK .. ":turnin" }, acts(steps[1]))
    assert.same({ TALK, "turnin" }, target())
    watch()
    log[TALK] = nil
    assert.equal(p, compute())
    assert.same({ TALK, "turnin" }, target())
    assert.equal(p, compute())
    assert.is_false(holds(p, TALK))
    assert.equal(steps[2], current(p))
    assert.same({ steps[2].actions[1][1], steps[2].actions[1][2] }, target())
    assert.equal(0, routes)
    assert.same({}, env.errors)
  end)

  it("a repeatable quest turned in (never listed as completed): its step goes on the second result", function()
    local function at(s) s.x, s.y = 30.0, 30.1; return s end
    load(at(ui.g18({ [REPEAT] = { complete = true } })))
    local p = A.routePlan()
    local steps = p.steps
    assert.same({ REPEAT .. ":turnin" }, acts(steps[1]))
    assert.same({ REPEAT, "turnin" }, target())
    watch()
    local handed = at(ui.g18())
    assert.equal(p, result(handed))
    assert.same({ REPEAT, "turnin" }, target())
    assert.equal(p, result(handed))
    assert.is_false(holds(p, REPEAT))
    assert.equal(steps[2], current(p))
    assert.same({ steps[2].actions[1][1], steps[2].actions[1][2] }, target())
    assert.equal(0, routes)
    assert.same({}, env.errors)
  end)

  it("the optimizer's order arriving after the drop leaves the dropped actions out", function()
    local function at(s) s.x, s.y = 55.0, 26.0; return s end
    -- the plan made, its optimizer's job waiting out a fight
    ns, env, fake = ui.load({ state = at(ui.g18({ [966] = { complete = true } })), patch = patch,
      chardb = { settings = { guide = true } } })
    A = ns.Advisor
    fake.combat(true)
    fake.flush()
    local p = A.routePlan()
    assert.is_true(p.improving)
    assert.is_true(holds(p, 966))
    local gone = at(ui.g18())
    gone.log[966] = nil
    result(gone)
    assert.equal(p, result(gone))
    assert.is_false(holds(p, 966))
    local trimmed = p.steps
    -- the fight over, the job's order takes the plan's place without them
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    assert.equal(p, A.routePlan())
    assert.is_nil(p.improving)
    assert.are_not.equal(trimmed, p.steps)
    assert.is_false(holds(p, 966))
    assert.is_false(holds(p, 967))
    assert.same({}, env.errors)
  end)

  it("a turn-in whose completed flag arrives one result late is counted done, not dropped", function()
    local function at(s) s.x, s.y = 55.0, 26.0; return s end
    load(at(ui.g18({ [966] = { complete = true } })))
    local p = A.routePlan()
    local steps = p.steps
    watch()
    -- turned in: out of the log, the completed list one result behind
    local late = at(ui.g18())
    late.log[966] = nil
    assert.equal(p, result(late))
    assert.equal(p, result(at(ui.g18(nil, { [966] = true }))))
    -- the same steps, 966's turn-in done in place: the step goes on with 967 (no longer waiting)
    assert.equal(steps, p.steps)
    assert.is_true(holds(p, 966))
    assert.equal(steps[1], current(p))
    assert.same({ 967, "pickup" }, target())
    local line = ns.UI.Model.route(p, A.last.state, A.db).steps[1].quests[1]
    assert.same({ 966, true }, { line.questID, line.done })
    assert.equal(p, result(at(ui.g18(nil, { [966] = true }))))
    assert.equal(steps, p.steps)
    assert.equal(0, routes)
    assert.same({}, env.errors)
  end)
end)
