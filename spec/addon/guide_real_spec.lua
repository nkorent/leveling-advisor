-- The guide on the shipped data (0.6.1 Task 13, the owner's report): a level 30 Human Paladin
-- in Stranglethorn Vale (1434) at Nesingwary's camp (35.6, 10.6). Panther Mastery 190 (Young
-- Panthers at 35.0, 14.2), 191 (Panthers at 30.9, 11.3) and Tiger Mastery 185 (tigers at
-- 35.6, 12.1) start and end at the camp. Since 1.15.0 a point stands where its creatures are
-- densest near the giver (pipeline/places.py), so the young tigers and panthers by the camp are
-- one stop with it. Since 0.9.0 Task 2c the guide follows the plan in order:
-- progress marks the plan's actions done in place, and the plan is made again only on its own
-- triggers (spec/addon/follow_plan_spec.lua has every one; since 1.0.0 walking about the zone is
-- none: "Recalculate route" plans from where the player stands). Skipped without the data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local STV, CAMP, BOOTY_BAY = 1434, { 35.6, 10.6 }, { 27.5, 77.4 }

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

;(H.haveData() and describe or pending)("Guide on the shipped data: Nesingwary's camp", function()
  local ns, env, fake, Guide, db
  local state -- what the next snapshot returns

  -- A live quest log that matches `state` (for the guide's light snapshot of the log).
  local function syncLog()
    local ids = {}
    for id in pairs(state.log) do ids[#ids + 1] = id end
    table.sort(ids)
    env.C_QuestLog = {
      GetNumQuestLogEntries = function() return #ids end,
      GetInfo = function(i) return ids[i] and { questID = ids[i] } or nil end,
      GetLogIndexForQuestID = function(id) return state.log[id] and 1 or nil end,
      IsComplete = function(id) return state.log[id] ~= nil and state.log[id].complete == true end,
      IsQuestFlaggedCompleted = function(id) return state.completed[id] == true end,
      GetQuestObjectives = function(id)
        local e = state.log[id]
        if not e then return nil end
        local n = e.complete and 10 or 0
        return { { text = "Beast slain: " .. n .. "/10", type = "monster", numFulfilled = n, numRequired = 10,
          finished = n >= 10 } }
      end,
    }
  end

  local function player(level, at, completed, log, ignored)
    return {
      faction = "Alliance", raceMask = 1, classFile = "PALADIN", classMask = 2, level = level, xp = 0, xpMax = 1,
      mapID = STV, x = at[1], y = at[2], completed = completed, log = log, ignored = ignored or {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
  end

  -- The player is now in `s`: the client reports it with `events` and, as it always does,
  -- a QUEST_LOG_UPDATE (2.5 s later, past the guide's progress window); the advisor's result
  -- follows.
  local function happen(s, ...)
    state = s
    syncLog()
    fake.advance(2.5)
    for _, event in ipairs({ ... }) do ns.Events.dispatch(event, 0) end
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
  end

  local function yardsTo(t, at)
    return ns.Geo.distance(db, { mapID = STV, x = at[1], y = at[2] }, t)
  end

  -- A stop holds every place within the hub radius: the guide points at the action's own place,
  -- the book shows the stop's.
  local function sameStop(t, x, y)
    return yardsTo(t, { x, y }) <= ns.Tuning.HUB_RADIUS_YD
  end

  -- s: the player when the first plan is made (default: at Booty Bay, before the camp's
  -- quests were taken, the "old plan").
  local function load(level, ignored, s)
    ns, env, fake = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    ns.Advisor.db = db
    Guide = ns.UI.Guide
    fake.useClock()
    ns.Adapter.snapshot = function() return copy(state) end
    state = s or player(level, BOOTY_BAY, { [583] = true }, {}, ignored)
    syncLog()
    ns.Advisor.compute()
    ns.Events.dispatch("QUEST_LOG_UPDATE") -- the client's, at login
    fake.flush()
  end

  -- The guide's target and the book's route agree: the target is the plan's current step.
  local function routeStep()
    local r = ns.UI.Model.route(ns.Advisor.plan(STV), ns.Advisor.last.state, db)
    return r.current, r.steps[r.current].place
  end

  -- The player goes to step's place and does every action of it (an objective finishes its
  -- quest's objective; a turn-in completes the quest), and the client reports it (happen).
  local function walk(step)
    local s = copy(state)
    s.x, s.y = step.x, step.y
    local events = {}
    for _, a in ipairs(step.actions) do
      local id, kind = a[1], a[2]
      if kind == "pickup" then
        s.log[id] = { complete = false }
        events[#events + 1] = "QUEST_ACCEPTED"
      elseif kind == "objective" then
        s.log[id].complete = true
      else
        s.log[id], s.completed[id] = nil, true
        events[#events + 1] = "QUEST_TURNED_IN"
      end
    end
    happen(s, unpack(events))
  end

  -- 1.0.0 (the owner, 2026-12-03: the route stays until another zone, or until asked): at the camp
  -- the guide keeps the old plan's step 1, result after result (until 1.0.0 the second result there
  -- made the plan again from the camp), and "Recalculate route" plans from the camp.
  it("off the old plan's route at the camp: its step stays; Recalculate route plans from the camp", function()
    load(30)
    local old = ns.Advisor.plan(STV)
    local t = Guide.target()
    assert.equal(STV, t.mapID)
    assert.is_true(yardsTo(t, CAMP) > 2000, "the old plan starts far from the camp")
    local function stays(label)
      assert.equal(old, ns.Advisor.plan(STV), label)
      assert.same({ t.x, t.y, t.questID, t.kind }, { Guide.target().x, Guide.target().y, Guide.target().questID,
        Guide.target().kind }, label)
    end

    -- at the camp the player takes Panther Mastery (the old plan's step 2), then Tiger Mastery:
    -- the guide still sends them to the old plan's step 1
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false } }), "QUEST_ACCEPTED")
    stays("Panther Mastery taken")
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false }, [185] = { complete = false } }),
      "QUEST_ACCEPTED")
    stays("Tiger Mastery taken")

    -- Recalculate route: made from the camp, keeping nothing; its first stop is the camp's own
    -- beasts, the young tigers of 185 first
    Guide.bestRoute()
    fake.flush()
    assert.are_not.equal(old, ns.Advisor.plan(STV))
    t = Guide.target()
    assert.same({ 185, "objective", 1, 35.6, 12.1 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })
    local i, place = routeStep()
    assert.equal(1, i)
    assert.is_true(sameStop(t, place.x, place.y))
    assert.same({}, env.errors)
  end)

  -- 0.9.0 Task 2c (the owner, 2026-11-30 22:28: "send them in order"): the plan made at the camp,
  -- the player walks it step by step. Each step done moves the guide to the plan's next step,
  -- through Booty Bay and back as the plan says (Task 2b's order), and nothing makes it again.
  -- After the last step the guide goes on to the next zone's route with its legs (0.9.0 Task 3).
  -- (Until 1.15.0's data the zone stopped ranking first before the last step; the plan finishing
  -- the quest in the log is spec/addon/follow_plan_spec.lua's.)
  it("walking the plan step by step, the guide visits the steps in the plan's order", function()
    load(30, nil, player(30, CAMP, { [583] = true }, {}))
    local plan = ns.Advisor.plan(STV)
    assert.is_nil(plan.improving)
    local steps = plan.steps
    assert.is_true(#steps >= 6)
    local routes = ui.spy(ns.Engine, "route")
    local visited, want = {}, {}
    for i, step in ipairs(steps) do
      assert.equal(i, (routeStep()), "before step " .. i)
      assert.equal(STV, ns.UI.Model.topZone(ns.Advisor.last.rec).mapID)
      local t = Guide.target()
      local x, y = Guide.pointOf(step)
      assert.same({ x, y, step.actions[1][1], step.actions[1][2] }, { t.x, t.y, t.questID, t.kind },
        "the target before step " .. i)
      visited[i] = string.format("%.1f,%.1f", t.x, t.y)
      want[i] = string.format("%.1f,%.1f", x, y)
      walk(step)
      if i < #steps then assert.equal(plan, ns.Advisor.plan(STV), "after step " .. i) end
      if i < #steps - 1 then assert.equal(steps, plan.steps) end
    end
    assert.same(want, visited)
    for _, c in ipairs(routes.calls) do assert.are_not.equal(STV, c[3]) end -- STV's plan never made again
    -- the route goes on in Wetlands, by the Turn-in route's legs from Booty Bay, where the last
    -- step was: the boat to Ratchet, then the boat from Theramore to Menethil
    local ahead = ns.Advisor.routePlan()
    assert.equal(1437, ahead.mapID)
    assert.same(ns.Journey.legs(db, ns.Advisor.last.state, ns.Advisor.last.state, ahead.steps[1],
      ns.TravelMemory.opts(db)), ahead.legs)
    assert.same({ "boat", 1413, "boat", 1437 }, { ahead.legs[1].kind, ahead.legs[1].to, ahead.legs[2].kind, ahead.legs[2].to })
    local t = Guide.target()
    assert.same({ STV, "travel", "boat", "Take the boat to The Barrens", 1437 },
      { t.mapID, t.kind, t.travel.kind, t.label, t.zone })
    assert.same({}, env.errors)
  end)

  -- 0.9.0 Task 2b: the whole plan is optimized for the time to clear the zone (step 1 too with no
  -- kept step, Task 2f). This supersedes 0.6.1 Task 14's rule that the 8 shown steps keep the greedy's
  -- order with no backtrack detour (Task 2c makes the guide follow the plan in order). Since 1.15.0
  -- the young tigers and the young panthers stand by the camp: the plan does both masteries in one
  -- visit there, and is never slower than the greedy order.
  it("the plan does Tiger Mastery and Panther Mastery in one visit at the camp, no slower than the greedy order", function()
    load(30, nil, player(30, CAMP, { [583] = true }, { [190] = { complete = false } }))
    local plan = ns.Advisor.plan(STV)
    assert.is_nil(plan.improving) -- the optimizer's frames have run: load flushes the timers
    local steps = plan.steps
    local function stepOf(id, kind)
      for i, s in ipairs(steps) do
        for _, a in ipairs(s.actions) do if a[1] == id and a[2] == kind then return i end end
      end
    end
    -- step 1 is the guide's target: Tiger Mastery at the camp
    assert.same({ 185, "pickup" }, { steps[1].actions[1][1], steps[1].actions[1][2] })
    assert.is_true(sameStop(steps[1], CAMP[1], CAMP[2]))
    assert.is_number(stepOf(575, "objective"))
    assert.equals(stepOf(185, "objective"), stepOf(190, "objective"))
    assert.is_true(sameStop(steps[stepOf(185, "objective")], 35.6, 12.1))
    -- 185 is taken, done and handed in at that one stop; 575 goes to Booty Bay and back
    assert.equals(stepOf(185, "pickup"), stepOf(185, "turnin"))
    assert.is_true(stepOf(575, "pickup") < stepOf(575, "objective"))
    assert.is_true(stepOf(575, "objective") < stepOf(575, "turnin"))
    assert.equals(stepOf(190, "objective"), stepOf(190, "turnin"))
    local state, rec = ns.Advisor.last.state, ns.Advisor.last.rec
    local greedy = ns.Route.forZone(db, state, STV, ns.Candidates.build(db, state),
      { improve = false, dungeonKey = rec.dungeon and rec.dungeon.key })
    assert.is_true(H.seconds(ns, db, steps) <= H.seconds(ns, db, greedy))
    assert.same({}, env.errors)
  end)

  -- 0.6.1 Task 14: the book's "Your route" follows the same plan; its first row is the guide's
  -- target at every point.
  it("the book's Your route starts with the guide's target at every point", function()
    load(30, nil, player(30, CAMP, { [583] = true }, {}))
    ns.UI.open()
    local box = fake.scrollBoxes[1]
    local function firstStep()
      for _, r in ipairs(box.rows) do
        if r.element.kind == "step" then return r.element.step end
      end
    end
    local function agrees()
      local t, s = Guide.target(), firstStep()
      assert.equal(t.mapID, s.place.mapID)
      assert.is_true(sameStop(t, s.place.x, s.place.y))
      assert.equal(t.questID, s.quests[1].questID)
      return t, s
    end
    local plan = ns.Advisor.plan(STV)
    local t = agrees()
    assert.same({ 185, "pickup" }, { t.questID, t.kind }) -- Tiger Mastery and Panther Mastery, at the camp
    walk(plan.steps[1])
    local s
    t, s = agrees()
    -- the camp's beasts were that same stop: the next one is Booty Bay
    assert.same({ plan.steps[2].actions[1][1], "pickup" }, { t.questID, t.kind })
    assert.is_true(sameStop(t, BOOTY_BAY[1], BOOTY_BAY[2]))
    -- the shown steps follow the plan, in its order, from its current step
    local k = 0
    for _, r in ipairs(box.rows) do
      if r.element.kind == "step" then
        k = k + 1
        local place = r.element.step.place
        assert.same({ plan.steps[k + 1].x, plan.steps[k + 1].y }, { place.x, place.y }, "row " .. k)
      end
    end
    assert.is_true(k >= 2)
    walk(plan.steps[2])
    t = agrees()
    assert.same({ plan.steps[3].x, plan.steps[3].y }, { t.x, t.y })
    assert.equal(plan, ns.Advisor.plan(STV))
    assert.same({}, env.errors)
  end)

  it("at level 31 without Tiger Mastery, 191 taken at the camp: the guide follows the plan to 191's Panthers", function()
    load(31, { [185] = true }, player(31, CAMP, { [583] = true }, { [190] = { complete = false } }, { [185] = true }))
    local plan = ns.Advisor.plan(STV)
    local t = Guide.target()
    assert.same({ 190, "objective", 35.0, 14.2 }, { t.questID, t.kind, t.x, t.y })
    walk(plan.steps[1])
    t = Guide.target()
    assert.same({ 190, "turnin" }, { t.questID, t.kind })
    walk(plan.steps[2])
    -- 191 taken: the plan's next stop
    t = Guide.target()
    assert.is_true(sameStop(t, plan.steps[3].x, plan.steps[3].y))
    assert.equal(plan.steps[3].actions[1][1], t.questID)
    assert.equal(plan, ns.Advisor.plan(STV))
    local at191
    for i, step in ipairs(plan.steps) do
      if step.actions[1][1] == 191 and step.actions[1][2] == "objective" then at191 = i end
    end
    assert.is_number(at191)
    assert.is_true(sameStop(plan.steps[at191], 30.9, 11.3))
    assert.same({}, env.errors)
  end)
end)
