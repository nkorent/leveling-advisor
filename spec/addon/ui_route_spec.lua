local ui = require("spec.helpers.ui")

describe("zone route page", function()
  local ns, env, fake, db

  -- The guide is off: it plans the top zone on every result, and these specs
  -- count the plans.
  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.chardb = opts.chardb or { settings = { guide = false } }
    ns, env, fake = ui.load(opts)
    db = ns.Advisor.db
  end

  local function stepRows()
    local out = {}
    for _, box in ipairs(fake.scrollBoxes) do
      for _, r in ipairs(box.rows or {}) do
        if r.element.kind == "step" then out[r.element.step.index] = r end
      end
    end
    return out
  end

  describe("advisor", function()
    it("actionDone", function()
      load()
      local D = ns.Advisor.actionDone
      local s = ui.with("S18", { log = { [4763] = { complete = false }, [966] = { complete = true } } })
      assert.is_true(D(4763, "pickup", s)); assert.is_true(D(966, "objective", s))
      assert.is_false(D(966, "turnin", s)); assert.is_false(D(4730, "turnin", ui.with("S18")))
      assert.is_false(D(1, "pickup", {})); assert.is_false(D(1, "pickup", nil))
      assert.is_true(D(965, "turnin", ui.with("S18")))
    end)

    -- 0.6.1 Task 13: an objective action with its index is done once that objective is
    -- finished; without the index only with its quest.
    it("actionDone per objective", function()
      load()
      local D = ns.Advisor.actionDone
      local s = ui.with("S18", { log = { [966] = { complete = false, objectives = {
        [1] = { have = 10, need = 10, finished = true }, [2] = { have = 0, need = 4, finished = false } } } } })
      assert.is_true(D(966, "objective", s, 1))
      assert.is_false(D(966, "objective", s, 2))
      assert.is_false(D(966, "objective", s))
      assert.is_false(D(966, "turnin", s, 1))
      assert.is_true(D(966, "objective", ui.with("S18", { log = { [966] = { complete = true } } }), 2))
    end)

    it("liveActionDone per objective, fail-soft without the objectives API", function()
      load({ patch = function(data)
        data.quests[966][13] = { { 1439, 56.0, 26.0, 1 }, { 1439, 58.0, 28.0, 2 } }
        data.quests[966][26] = { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } }
      end })
      fake.setLog(966, { complete = false, objectives = {
        { text = "Thistle Boar slain: 8/8", type = "monster", finished = true, numFulfilled = 8, numRequired = 8 },
        { text = "Grell slain: 1/6", type = "monster", finished = false, numFulfilled = 1, numRequired = 6 } } })
      local L = ns.Advisor.liveActionDone
      local strict = ui.spy(ns.UI.QuestInfo, "liveProgressStrict")
      assert.is_true(L(966, "objective", 1))
      assert.equal(1, strict.n) -- 0.6.1 final review: that objective is matched, not the whole quest
      assert.is_false(L(966, "objective", 2))
      assert.is_false(L(966, "objective"))
      env.C_QuestLog.GetQuestObjectives = nil
      assert.is_false(L(966, "objective", 1))
      env.C_QuestLog.IsComplete = function() return true end
      assert.is_true(L(966, "objective", 2))
      assert.same({}, env.errors)
    end)

    it("a step whose objective is finished is done, the quest still open", function()
      load()
      local plan = { mapID = 1439, steps = {
        { mapID = 1439, x = 56, y = 26, actions = { { 966, "objective", 1 } }, counts = { objective = 1 }, xp = 0 },
        { mapID = 1439, x = 58, y = 28, actions = { { 966, "objective", 2 } }, counts = { objective = 1 }, xp = 0 },
        { mapID = 1439, x = 55, y = 25, actions = { { 966, "turnin" } }, counts = { turnin = 1 }, xp = 0 } } }
      local s = ui.with("S18", { log = { [966] = { complete = false, objectives = {
        [1] = { have = 10, need = 10, finished = true }, [2] = { have = 2, need = 6, finished = false } } } } })
      local r = ns.UI.Model.route(plan, s, db)
      assert.is_true(r.steps[1].done); assert.is_false(r.steps[2].done)
      assert.equal(2, r.current)
      assert.equal("Your route · step 2 of 3", r.progress)
      assert.same({ 966, "objective", 2 }, r.steps[2].actions[1])
    end)

    -- Minor 3: the plan's staleness check counts an objective done per objective too.
    it("a plan whose objectives are all finished, the quest still open, is replanned", function()
      load()
      local calls = ui.spy(ns.Engine, "route", function()
        return { { mapID = 1439, x = 56, y = 26, actions = { { 966, "objective", 1 } },
          counts = { pickup = 0, objective = 1, turnin = 0 }, xp = 0 } }
      end)
      ns.Advisor.plan(1439)
      fake.setState(ui.with("S18", { log = { [966] = { complete = false, objectives = {
        [1] = { have = 10, need = 10, finished = true }, [2] = { have = 0, need = 3, finished = false } } } } }))
      ns.Advisor.plan(1439)
      assert.equal(2, calls.n)
    end)

    -- 0.9.0 Task 2c: the guide's progress asks mark the next result (last.progressed, the guide's
    -- baseline of the log) and re-plan nothing by themselves: progress marks the plan in place
    -- (spec/addon/follow_plan_spec.lua has what makes it again).
    it("a progress-driven result keeps the plan", function()
      load()
      local calls = ui.spy(ns.Engine, "route")
      local p = ns.Advisor.plan(1439)
      ns.Advisor.progressed()
      ns.Advisor.compute()
      assert.is_true(ns.Advisor.last.progressed)
      assert.equal(p, ns.Advisor.plan(1439))
      ns.Advisor.compute()
      assert.is_nil(ns.Advisor.last.progressed)
      assert.equal(p, ns.Advisor.plan(1439))
      assert.equal(1, calls.n)
    end)

    it("a re-plan wanted in combat waits for the next result after it", function()
      load()
      local p = ns.Advisor.plan(1439)
      local s = ui.with("S18")
      s.log[966] = nil -- a planned quest abandoned
      fake.combat(true)
      fake.setState(s)
      assert.equal(p, ns.Advisor.plan(1439)) -- no route in combat: the old plan stays
      fake.combat(false)
      ns.Advisor.compute()
      assert.are_not.equal(p, ns.Advisor.plan(1439))
    end)

    -- 0.9.0 Task 2b: a plan comes as the greedy route at once and takes the optimizer's full order
    -- when its job is done, one slice per frame through the scheduler (its step 1 too while nothing
    -- is done, for a plan with no kept step: Task 2f); the views that show a plan hear of it
    -- (Advisor.onPlan).
    describe("the optimizer's full order", function()
      local function signature(steps)
        local parts = {}
        for i, st in ipairs(steps) do
          local acts = {}
          for _, a in ipairs(st.actions) do acts[#acts + 1] = a[1] .. ":" .. a[2] end
          parts[i] = string.format("%.2f,%.2f[%s]", st.x, st.y, table.concat(acts, " "))
        end
        return table.concat(parts, " ")
      end
      -- the greedy route and the optimized one for the advisor's last result
      local function routes()
        local last = ns.Advisor.last
        local key = last.rec.dungeon and last.rec.dungeon.key
        local c = ns.Candidates.build(db, last.state)
        return ns.Route.forZone(db, last.state, 1439, c, { improve = false, dungeonKey = key }),
          ns.Route.forZone(db, last.state, 1439, c, { dungeonKey = key })
      end

      -- 0.9.0 Task 2f: a fresh plan keeps no step, so with nothing done meanwhile the optimizer's
      -- order replaces it whole, step 1 included (here 4763's pickup before the Marine Tidehunter)
      it("arrives a few frames after the greedy route, its own step 1 too; the plan views hear of it", function()
        load()
        local heard = {}
        ns.Advisor.onPlan(function(mapID, plan) heard[#heard + 1] = { mapID, plan } end)
        local greedy, best = routes()
        assert.are_not.equal(signature(greedy), signature(best))
        local p = ns.Advisor.plan(1439)
        assert.is_true(p.improving)
        assert.equal(signature(greedy), signature(p.steps))
        fake.flush()
        assert.is_nil(p.improving)
        assert.equal(p, ns.Advisor.plan(1439)) -- the same plan, its steps replaced
        assert.equal(signature(best), signature(p.steps))
        assert.are_not.equal(signature({ greedy[1] }), signature({ p.steps[1] }))
        assert.same({ { 1439, p } }, heard)
        assert.same({}, env.errors)
      end)

      it("is dropped for a plan replaced before it arrived", function()
        load()
        local heard = 0
        ns.Advisor.onPlan(function() heard = heard + 1 end)
        local p = ns.Advisor.plan(1439)
        fake.setState(ui.with("S18", { ignored = { [7007] = true } }))
        local q = ns.Advisor.plan(1439)
        assert.are_not.equal(p, q)
        fake.flush()
        assert.is_true(p.improving)
        assert.is_nil(q.improving)
        assert.equal(1, heard)
      end)

      it("waits out combat", function()
        load()
        local p = ns.Advisor.plan(1439)
        fake.combat(true)
        fake.flush()
        assert.is_true(p.improving)
        fake.combat(false)
        ns.Events.dispatch("PLAYER_REGEN_ENABLED")
        fake.flush()
        assert.is_nil(p.improving)
      end)

      it("an optimizer that breaks is reported once; the greedy route stays and the plan is not left improving", function()
        load()
        local heard = 0
        ns.Advisor.onPlan(function() heard = heard + 1 end)
        local greedy = routes()
        local p = ns.Advisor.plan(1439)
        assert.is_true(p.improving)
        -- the job's first frame asks for a distance, and that breaks
        local distance = ns.Geo.distance
        ns.Geo.distance = function() error("optimizer broke") end
        fake.flush()
        ns.Geo.distance = distance
        assert.equal(1, #env.errors)
        assert.matches("optimizer broke", env.errors[1])
        assert.is_nil(p.improving)
        assert.equal(signature(greedy), signature(p.steps))
        assert.equal(0, heard)
        assert.same({}, ns.Advisor.scheduler.jobs) -- dropped, nothing stuck
        assert.equal(p, ns.Advisor.plan(1439))
        fake.flush()
        assert.equal(1, #env.errors)
      end)

      it("is not waited for without a timer: the greedy route stays", function()
        load()
        local after = env.C_Timer.After
        env.C_Timer.After = function() error("no timer") end
        local p = ns.Advisor.plan(1439)
        env.C_Timer.After = after
        assert.is_nil(p.improving)
        assert.is_true(#p.steps > 0)
        assert.same({}, env.errors)
      end)
    end)

    it("plan is cached per zone and replanned on a key change", function()
      load()
      local calls = ui.spy(ns.Engine, "route")
      local p = ns.Advisor.plan(1439); assert.equal(p, ns.Advisor.plan(1439)); assert.equal(1, calls.n)
      fake.setState(ui.with("S18", { ignored = { [7007] = true } })); ns.Advisor.plan(1439); assert.equal(2, calls.n)
    end)

    -- The key depends on one result's state alone: it is worked out once per result, not on
    -- every plan, cachedPlan or guide read.
    it("works the plan key out once per advisor result", function()
      load()
      ns.Advisor.plan(1439)
      local reads = 0
      local last = ns.Advisor.last
      local state = {}
      for k, v in pairs(last.state) do state[k] = v end
      state.settings = setmetatable({}, { __index = function(_, k)
        if k == "elite" then reads = reads + 1 end
        return true
      end })
      ns.Advisor.last = { state = state, rec = last.rec }
      ns.Advisor.plan(1439); ns.Advisor.plan(1439); ns.Advisor.cachedPlan(1439)
      assert.equal(1, reads)
    end)

    it("plan in combat: the stale plan, or nil when there is none", function()
      load()
      fake.combat(true)
      assert.is_nil(ns.Advisor.plan(1439))
      fake.combat(false)
      local p = ns.Advisor.plan(1439)
      fake.setState(ui.with("S18", { ignored = { [7007] = true } }))   -- key change
      fake.combat(true)
      assert.equal(p, ns.Advisor.plan(1439))
    end)

    it("replans when every step is done", function()
      load()
      local calls = ui.spy(ns.Engine, "route")
      local p = ns.Advisor.plan(1439)
      local completed = {}
      for _, step in ipairs(p.steps) do
        for _, a in ipairs(step.actions) do completed[a[1]] = true end
      end
      fake.setState(ui.with("S18", { completed = completed, log = {} }))
      ns.Advisor.plan(1439)
      assert.equal(2, calls.n)
      ns.Advisor.plan(1439)   -- same result: not rebuilt on every call
      assert.equal(2, calls.n)
    end)

    local function planned(plan, id)
      for _, step in ipairs(plan.steps) do
        for _, a in ipairs(step.actions) do if a[1] == id then return true end end
      end
      return false
    end
    -- The Lost Mine (1000) is ruled out once Bathran's Hair (1010) is taken.
    local function exclusiveMine(data) data.quests[1000][20] = { 1010 } end
    local function took1010()
      return ui.with("S18", { log = { [966] = { complete = false }, [4730] = { complete = true },
        [1010] = { complete = false } } })
    end

    -- I2 (final review): the frozen plan is checked again on each result.
    it("replans once when a planned quest is ruled out, and drops it", function()
      load({ patch = exclusiveMine })
      local calls = ui.spy(ns.Engine, "route")
      assert.is_true(planned(ns.Advisor.plan(1439), 1000))
      fake.setState(took1010())
      local p = ns.Advisor.plan(1439)
      assert.equal(2, calls.n)
      assert.is_false(planned(p, 1000))
      ns.Advisor.plan(1439)   -- same result: not rebuilt again
      assert.equal(2, calls.n)
    end)

    it("a waiting chain step is not ruled out", function()
      load()
      local calls = ui.spy(ns.Engine, "route")
      local p = ns.Advisor.plan(1439)
      assert.is_true(planned(p, 967))   -- needs 966 (in the log) first
      fake.setState(ui.with("S18"))
      assert.equal(p, ns.Advisor.plan(1439))
      assert.equal(1, calls.n)
      assert.is_false(ns.Advisor.questDropped(db, 967, ns.Advisor.last.state))
    end)

    it("in combat the stale plan marks the ruled-out quest and does not wait for it", function()
      load({ patch = exclusiveMine })
      local p = ns.Advisor.plan(1439)
      fake.combat(true)
      fake.setState(took1010())
      assert.equal(p, ns.Advisor.plan(1439))
      local r = ns.UI.Model.route(p, ns.Advisor.last.state, db)
      local line = r.steps[6].quests[1]
      assert.equal(1000, line.questID)
      assert.same({ "unavailable", true, true, "no longer available" }, { line.state, line.dropped, line.done, line.what })
      assert.is_true(r.steps[6].done)
      assert.equal("Darkshore · 10–20 · 6 quests left", r.header)
      -- a step chain blocked only by the ruled-out quest lets the route finish
      local all = { completed = {}, log = { [1010] = { complete = false } } }
      for _, step in ipairs(p.steps) do
        for _, a in ipairs(step.actions) do if a[1] ~= 1000 then all.completed[a[1]] = true end end
      end
      assert.equal("Your route is done.", ns.UI.Model.route(p, ui.with("S18", all), db).progress)
    end)

    it("the plan key holds the ignored set, not just its size", function()
      load({ state = ui.with("S18", { ignored = { [7008] = true } }) })
      local calls = ui.spy(ns.Engine, "route")
      ns.Advisor.plan(1439)
      fake.setState(ui.with("S18", { ignored = { [7007] = true } }))
      ns.Advisor.plan(1439)
      assert.equal(2, calls.n)
    end)

    it("an empty plan is kept", function()
      load()
      local calls = ui.spy(ns.Engine, "route", function() return {} end)
      assert.same({}, ns.Advisor.plan(1439).steps)
      ns.Advisor.plan(1439)
      assert.equal(1, calls.n)
    end)
  end)

  describe("model", function()
    -- S18's plan (0.6.1 Task 13 weighs the next stop): 4730's turn-in and 5061 at Marine
    -- Tidehunter first, then 4763's pickup at the player's feet, 7003, 4763's objectives,
    -- 966 / 967, 1000 and 4763's turn-in. The first 8 steps are the greedy's weighed order
    -- (0.6.1 Task 14): 966's five actions at 365 yd before 1000's three at 702 yd.
    it("route model for S18", function()
      load()
      local st = ns.Advisor.last.state
      local r = ns.UI.Model.route(ns.Advisor.plan(1439), st, db)
      assert.equal("Darkshore · 10–20 · 7 quests left", r.header); assert.equal("Your route · step 1 of 7", r.progress)
      assert.equal(1, r.current)
      assert.same({ "Marine Tidehunter", "Sentinel Shaya", "Darkshore (40.0, 40.0)", "Objectives near (52.5, 33.4)" },
        { r.steps[1].title, r.steps[2].title, r.steps[3].title, r.steps[4].title })
      assert.equal("Pick up 1 · Objectives 2 · Turn in 2 · ~2,350 XP", r.steps[5].sub)
      assert.same({ "The Tower of Althalaxx", "pick up, objectives, turn in" },
        { r.steps[5].quests[2].name, r.steps[5].quests[2].what })
      assert.same({ mapID = 1439, x = 37.4, y = 40.1 }, r.steps[2].place)
      assert.is_true(r.steps[1].current); assert.is_false(r.steps[2].current)
      assert.equal("progress", r.steps[5].quests[1].state)
      assert.equal("complete", r.steps[1].quests[1].state)
      assert.equal("available", r.steps[2].quests[1].state)
    end)

    -- C1 (final review): The Tower of Althalaxx part 3 (967) needs part 2
    -- (966, in the log): no "!" at Gelkak until 966 is turned in.
    local function after966()
      local s = ui.with("S18")
      s.completed[966] = true; s.log[966] = nil
      return s
    end

    it("a latent chain step gets no map pin until its prerequisite is done", function()
      load()
      local plan = ns.Advisor.plan(1439)
      local function pinKind(state, id)
        for _, pin in ipairs(ns.MapPins.build(ns.Advisor.last.rec, db, 1439, plan.steps, state)) do
          for _, q in ipairs(pin.quests) do if q.id == id then return pin.kind end end
        end
      end
      local st = ns.Advisor.last.state
      assert.is_nil(pinKind(st, 967))
      assert.is_nil(pinKind(st, 966))   -- in progress: no "!" at its giver, no "?" yet
      assert.equal("pickup", pinKind(after966(), 967))
    end)

    it("a latent chain step shows the grey marker on the route page", function()
      load()
      local plan = ns.Advisor.plan(1439)
      local r = ns.UI.Model.route(plan, ns.Advisor.last.state, db)
      assert.equal(967, r.steps[5].quests[2].questID)
      assert.equal("unavailable", r.steps[5].quests[2].state)
      assert.is_false(r.steps[5].quests[2].done)
      assert.equal("available", ns.UI.Model.route(plan, after966(), db).steps[5].quests[2].state)
    end)

    it("selected flag and nil plan", function()
      load()
      local r = ns.UI.Model.route(ns.Advisor.plan(1439), ns.Advisor.last.state, db, 5061)
      assert.is_true(r.steps[1].quests[2].selected); assert.is_false(r.steps[1].quests[1].selected)
      assert.is_nil(ns.UI.Model.route(nil, {}, db))
    end)

    it("progress texts for a done and an empty route", function()
      load()
      local plan = { mapID = 1439, steps = { { mapID = 1439, x = 1, y = 2, actions = { { 4730, "turnin" } },
        counts = { pickup = 0, objective = 0, turnin = 1 }, xp = 0 } } }
      local done = ns.UI.Model.route(plan, { completed = { [4730] = true }, log = {} }, db)
      assert.equal("Your route is done.", done.progress)
      assert.is_nil(done.current)
      assert.equal("Darkshore · 10–20 · 0 quests left", done.header)
      assert.equal("Nothing to do here right now.",
        ns.UI.Model.route({ mapID = 1439, steps = {} }, {}, db).progress)
    end)

    it("a picked-up quest checks its step and advances the progress", function()
      load()
      local p = ns.Advisor.plan(1439)
      -- step 1 done (4730 turned in, 5061 done) and 4763 picked up: step 2 done too
      fake.setState(ui.with("S18", { log = { [966] = { complete = false }, [4763] = { complete = false } },
        completed = { [4762] = true, [965] = true, [4730] = true, [5061] = true } }))
      assert.equal(p, ns.Advisor.plan(1439))   -- same key: the plan is kept, not rebuilt
      local r = ns.UI.Model.route(p, ns.Advisor.last.state, db)
      assert.is_true(r.steps[1].done); assert.is_true(r.steps[2].done)
      assert.equal("Your route · step 3 of 7", r.progress)
    end)

    it("map pins and the zone page agree", function()
      load()
      local plan = ns.Advisor.plan(1439)
      local function pickupPinned(state, id, onlyPickup)
        for _, pin in ipairs(ns.MapPins.build(ns.Advisor.last.rec, db, 1439, plan.steps, state)) do
          for _, q in ipairs(pin.quests) do
            if q.id == id and (pin.kind == "pickup" or not onlyPickup) then return true end
          end
        end
        return false
      end
      local st = ns.Advisor.last.state
      for _, step in ipairs(plan.steps) do
        for _, a in ipairs(step.actions) do
          local g = db:quest(a[1]).giver
          if a[2] == "pickup" and g and g.mapID == 1439 then
            local open = not ns.Advisor.actionDone(a[1], "pickup", st) and ns.Advisor.canPickUp(db, a[1], st)
            assert.equal(open, pickupPinned(st, a[1]), "quest " .. a[1])
          end
        end
      end
      assert.is_true(pickupPinned(st, 4763))
      local after = ui.with("S18", { log = { [966] = { complete = false }, [4730] = { complete = true },
        [4763] = { complete = false } } })
      assert.is_false(pickupPinned(after, 4763, true))
    end)
  end)

  describe("page", function()
    it("renders steps; a line click selects; the step pin shows its place", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })   -- default selection 4730 (step 1)
      assert.truthy(fake.visible(fake.text("Beached Sea Creature")))
      local rows = stepRows()
      assert.equal(7, #rows)
      assert.equal(30 + 18 * 2 + 18, rows[1].element.height)
      assert.equal(30 + 18 * 1 + 18, rows[2].element.height)
      assert.is_true(rows[1].frame.laStep.step.current)
      local line = rows[1].frame.laStep.lines[2]
      assert.equal("Aquatic Form — pick up, turn in", line.text.text)
      fake.click(line)
      assert.equal(5061, ns.UI.current().questID)
      assert.same({}, env.errors)
      local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
      fake.click(stepRows()[2].frame.laStep.pin)
      assert.same({ { mapID = 1439, x = 37.4, y = 40.1 }, "Sentinel Shaya", "pickup" },
        { spy.calls[1][1], spy.calls[1][2], spy.calls[1][3] })
    end)

    it("a zone route step pin passes the step's actions", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
      local row = stepRows()[1]
      fake.click(row.frame.laStep.pin)
      assert.same({ actions = row.element.step.actions }, spy.calls[1][4])
      assert.is_true(#spy.calls[1][4].actions > 0)
      assert.same({ 4730, "turnin" }, spy.calls[1][4].actions[1])
    end)

    it("the selected line is highlighted and the detail names its step", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      assert.is_true(stepRows()[1].frame.laStep.lines[1].bg:IsShown())
      ns.UI.select(5061)
      assert.is_true(stepRows()[1].frame.laStep.lines[2].bg:IsShown())
      assert.is_false(stepRows()[1].frame.laStep.lines[1].bg:IsShown())
      assert.truthy(fake.visible(fake.text("Step 1 of your Darkshore route. Done together with 1 other quest there.")))
    end)

    it("a source that was passed in is kept for the opened quest", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763, source = { section = "here", yards = 50.9 } })
      assert.truthy(fake.visible(fake.text("Its quest giver is 51 yd from you.")))
    end)

    -- I5 (final review): the route list keeps its scroll only for the same zone.
    it("the route list keeps its scroll on a refresh and starts at the top for another zone", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      local box = stepRows()[1].frame:GetParent()
      ns.UI.refresh()
      assert.is_true(box.retained)
      ns.UI.select(4730)
      assert.is_true(box.retained)
      ns.UI.show({ kind = "zone", mapID = 1440 })
      assert.is_falsy(box.retained)
      ns.UI.back()
      assert.is_falsy(box.retained)
    end)

    it("combat without a plan shows the after-combat text, and refreshes after the fight", function()
      load()
      fake.combat(true)
      ns.UI.show({ kind = "zone", mapID = 1440 })
      assert.truthy(fake.visible(fake.text("Your route is worked out after combat.")))
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.is_false(fake.text("Your route is worked out after combat."):IsVisible())
      assert.same({}, env.errors)
    end)

    it("the selected quest turned in refreshes cleanly", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      ns.UI.select(4730)
      local s = ui.with("S18")
      s.completed[4730] = true; s.log[4730] = nil
      fake.setState(s)
      assert.truthy(fake.visible(fake.text("You have completed this quest.")))
      assert.same({}, env.errors)
    end)
  end)

  describe("last view", function()
    it("restores the last zone view on the first open after login", function()
      load({ chardb = { lastView = { kind = "zone", mapID = 1440 } } })
      ns.UI.open()
      assert.same({ kind = "zone", mapID = 1440 }, { kind = ns.UI.current().kind, mapID = ns.UI.current().mapID })
    end)

    it("restores only on the first open", function()
      load({ chardb = { lastView = { kind = "zone", mapID = 1440 } } })
      ns.UI.open(); ns.UI.close()
      ns.UI.back()
      assert.equal("main", ns.UI.current().kind)
      ns.UI.close(); ns.UI.open()
      assert.equal("main", ns.UI.current().kind)
    end)

    it("a stale dungeon lastView opens main", function()
      load({ chardb = { lastView = { kind = "dungeon", key = "nope" } } })
      ns.UI.open()
      assert.equal("main", ns.UI.current().kind)
    end)

    it("a current dungeon lastView is restored", function()
      load({ state = "S22" })
      local d = ns.Advisor.last.rec.dungeon
      assert.truthy(d)
      ns.chardb.lastView = { kind = "dungeon", key = d.key }
      ns.UI.open()
      assert.equal("dungeon", ns.UI.current().kind)
    end)

    it("show and back store the zone view; main clears it; search leaves it", function()
      load()
      ns.UI.show({ kind = "zone", mapID = 1439 })
      assert.same({ kind = "zone", mapID = 1439 }, ns.chardb.lastView)
      ns.UI.show({ kind = "search", query = "x" })
      assert.same({ kind = "zone", mapID = 1439 }, ns.chardb.lastView)
      ns.UI.back(); ns.UI.back()
      assert.is_nil(ns.chardb.lastView)
    end)

    it("show on a closed book renders only the requested view", function()
      load()
      local mainRenders = ui.spy(ns.UI.Model, "left")   -- the main page's update calls it
      ns.UI.show({ kind = "zone", mapID = 1439 })
      assert.equal(0, mainRenders.n)
      assert.equal("zone", ns.UI.current().kind)
      assert.same({}, env.errors)
    end)
  end)
end)
