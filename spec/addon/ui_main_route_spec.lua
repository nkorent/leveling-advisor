-- The main page's "Your route" (0.6.1 Task 14, the owner: the list must follow the steps the
-- guide sends you to). The first section shows the top zone's open route steps in the
-- guide's order: step 1 is the guide's target, from the same plan (Advisor.plan of the top
-- zone) the guide and the zone page read. The first Tuning.ROUTE_SHOWN_STEPS steps show, then
-- "+M more steps", which opens the zone page. A quest the route holds is not repeated in the
-- sections below it. The section follows the progress-driven re-plans, also with the guide
-- off while the book is open; with no route it is hidden.
local ui = require("spec.helpers.ui")

-- The fixture's Darkshore (1439) plan for G18 (S18 with 4730 and 5061 done, as in
-- guide_spec): 1 Sentinel Shaya (4763 pick up), 2 Either Way (7003) at 40, 40, 3 4763's
-- objectives at 52.5, 33.4, 4 Gelkak Gyromast (966, 967), 5 The Lost Mine (1000) at
-- 60.3, 20.3, 6 Sentinel Shaya (4763 turn in). Its sections: Right Here 4763, 7003; For Your
-- Next Zone 1010, 1007, 1100; Later 991.
local g18 = ui.g18

describe("main page: Your route", function()
  local ns, env, fake, Guide

  local function open(opts)
    opts = opts or {}
    if opts.state == nil then opts.state = g18() end
    ns, env, fake = ui.load(opts)
    Guide = ns.UI.Guide
    ns.UI.open()
    return fake.scrollBoxes[1]
  end

  -- The shown list as { kind, key or quest ID or step index } pairs, in order.
  local function shape(box)
    local out = {}
    for i, r in ipairs(box.rows) do
      local e = r.element
      local id = e.kind == "header" and e.key or e.kind == "quest" and e.row.questID
        or e.kind == "step" and e.step.index or e.kind == "more" and e.text or e.text
      out[i] = { e.kind, id }
    end
    return out
  end

  local function stepRows(box)
    local out = {}
    for _, r in ipairs(box.rows) do
      if r.element.kind == "step" then out[#out + 1] = r end
    end
    return out
  end

  local function plan() return ns.Advisor.plan(1439) end

  it("is the first section: the top zone's open steps in the guide's order, step 1 the guide's target", function()
    local box = open()
    local header = box.rows[1]
    assert.same({ "header", "route" }, { header.element.kind, header.element.key })
    assert.equal("Your route · Darkshore", header.frame.laHeader.title:GetText())
    assert.equal("6", header.frame.laHeader.count:GetText())
    local steps = stepRows(box)
    assert.equal(6, #steps)
    local r = ns.UI.Model.route(plan(), ns.Advisor.last.state, ns.Advisor.db)
    for i, row in ipairs(steps) do
      assert.equal(i, row.element.step.index)
      assert.same(r.steps[i].place, row.element.step.place)
    end
    -- the first row is the guide's target: its place, its first open quest, the current step
    local t = Guide.target()
    local first = steps[1].element.step
    assert.same({ t.mapID, t.x, t.y }, { first.place.mapID, first.place.x, first.place.y })
    assert.equal(t.questID, first.quests[1].questID)
    assert.is_true(first.current)
    -- rendered like the zone page's steps
    local p = steps[1].frame.laStep
    assert.equal("1", p.number:GetText())
    assert.equal("Sentinel Shaya", p.title:GetText())
    assert.equal("The Blackwood Corrupted — pick up", p.lines[1].text:GetText())
    assert.equal("Pick up 1", p.sub:GetText())
    -- 4763's objectives have no objective data: the task box has only "Go to the waypoint",
    -- so the step keeps the zone page's title
    assert.equal("Objectives near (52.5, 33.4)", steps[3].frame.laStep.title:GetText())
    assert.same({}, env.errors)
  end)

  it("an objective step says what to do in the task box's words", function()
    -- Two Places (9201): objective 1 (Thistle Boar) at 35, 43, objective 2 (Grell) at 33, 47
    local function rec(name, points, objectives)
      return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 80.0, 80.0 },
        { 1, 3002, 1439, 80.0, 80.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
        nil, nil, nil, objectives }
    end
    local box = open({ patch = function(data)
      data.quests[9201] = rec("Two Places", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 2 } },
        { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
    end, state = g18({ [9201] = { complete = false } }) })
    local t = Guide.target()
    assert.same({ 9201, "objective", 1 }, { t.questID, t.kind, t.objectiveIndex })
    local first = stepRows(box)[1]
    assert.equal("Kill Thistle Boar", first.frame.laStep.title:GetText())
    assert.equal("Two Places — objectives", first.frame.laStep.lines[1].text:GetText())
    -- a pickup step keeps the place's name, as on the zone page
    local titles = {}
    for _, row in ipairs(stepRows(box)) do titles[#titles + 1] = row.element.step.title end
    assert.truthy(table.concat(titles, "|"):find("Sentinel Shaya", 1, true))
  end)

  it("a quest of the route is not repeated in the sections below", function()
    local box = open({ state = "S18" })
    -- S18's sections: Ready to Turn In 4730, Right Here 4763 and 7003, Class Quests 5061, For Your
    -- Next Zone 1010, 1007 and 1100, Later 991. The route holds 4730, 5061, 4763, 7003, 966,
    -- 967 and 1000.
    local seq = {}
    for _, s in ipairs(shape(box)) do
      if s[1] ~= "step" then seq[#seq + 1] = s[2] end
    end
    assert.same({ "route", "next", 1010, 1007, 1100, "later" }, seq)
    for _, id in ipairs({ 4730, 4763, 7003, 5061 }) do assert.is_nil(fake.rowFrame(id)) end
    assert.is_truthy(fake.rowFrame(1010))
    assert.equal("3", fake.text("For Your Next Zone").parent.parent.laHeader.count:GetText())
    -- the advisor's sections themselves are unchanged (the chat summary, the ribbon)
    assert.same({ "turnin", "here", "class", "next", "later" }, (function()
      local keys = {}
      for i, s in ipairs(ns.Advisor.last.rec.sections) do keys[i] = s.key end
      return keys
    end)())
    assert.same({}, env.errors)
  end)

  it("a quest the route reaches only after the shown steps stays in its section", function()
    local box = open({ state = "S18" })
    ns.Tuning.ROUTE_SHOWN_STEPS = 2
    ns.UI.refresh()
    -- shown: 1 Marine Tidehunter (4730, 5061), 2 Sentinel Shaya (4763); 7003 is step 3
    assert.equal(2, #stepRows(box))
    assert.is_nil(fake.rowFrame(4763))
    assert.is_truthy(fake.rowFrame(7003))
    assert.equal("1", fake.text("Right Here").parent.parent.laHeader.count:GetText())
  end)

  it("shows the first 8 steps, then +M more steps, which opens the zone route page", function()
    local box = open()
    -- 12 open steps: the plan's 6, twice over (the same quests, again open)
    local p = plan()
    local steps = {}
    for i = 1, 12 do steps[i] = p.steps[(i - 1) % 6 + 1] end
    ui.spy(ns.Advisor, "routePlan", function() return { mapID = 1439, steps = steps } end)
    ns.UI.refresh()
    assert.equal(8, #stepRows(box))
    assert.equal("12", box.rows[1].frame.laHeader.count:GetText())
    local more = box.rows[10]
    assert.same({ "more", "+4 more steps" }, { more.element.kind, more.frame.laMore.text:GetText() })
    fake.click(more.frame)
    assert.same({ "zone", 1439 }, { ns.UI.current().kind, ns.UI.current().mapID })
    assert.is_nil(ns.UI.current().questID)
    -- Back returns to the main page
    ns.UI.back()
    assert.equal("main", ns.UI.current().kind)
    -- one more step: "+1 more step"
    ns.Tuning.ROUTE_SHOWN_STEPS = 11
    ns.UI.refresh()
    assert.equal("+1 more step", box.rows[13].frame.laMore.text:GetText())
    assert.same({}, env.errors)
  end)

  it("a step's quest opens that quest on the zone page; its pin shows the place on the map", function()
    local box = open()
    local first = stepRows(box)[1]
    fake.click(first.frame.laStep.lines[1])
    assert.same({ "zone", 1439, 4763 }, { ns.UI.current().kind, ns.UI.current().mapID, ns.UI.current().questID })
    ns.UI.back()
    first = stepRows(box)[1]
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    fake.click(first.frame.laStep.pin)
    assert.equal(1, spy.n)
    assert.same({ mapID = 1439, x = 37.4, y = 40.1 }, spy.calls[1][1])
  end)

  it("its header collapses and remembers it; collapsed, the sections keep every row", function()
    local box = open()
    -- the route's header and 6 steps, For Your Next Zone and its 3 rows, Later (closed)
    assert.equal(12, #box.rows)
    assert.is_nil(fake.rowFrame(4763))
    fake.click(box.rows[1].frame)
    assert.is_true(ns.chardb.collapsed.route)
    -- the route's header, Right Here with 4763 and 7003 again, For Your Next Zone, Later
    assert.equal(9, #box.rows)
    assert.same({ "header", "route", true }, { box.rows[1].element.kind, box.rows[1].element.key,
      box.rows[1].element.collapsed })
    assert.is_truthy(fake.rowFrame(4763))
    assert.is_truthy(fake.rowFrame(7003))
    fake.click(box.rows[1].frame)
    assert.is_nil(ns.chardb.collapsed.route)
    assert.equal(12, #box.rows)
    -- a new session of the same character finds it collapsed
    box = open({ chardb = { ignored = {}, collapsed = { route = true } } })
    assert.is_true(box.rows[1].element.collapsed)
  end)

  describe("is hidden", function()
    local function routeHeader(box)
      for _, r in ipairs(box.rows) do
        if r.element.kind == "header" and r.element.key == "route" then return r end
      end
    end

    it("with no recommended zone", function()
      local box = open({ state = "H20" })
      assert.same({}, ns.Advisor.last.rec.zones)
      assert.is_nil(routeHeader(box))
      assert.same({}, env.errors)
    end)

    it("with an empty plan, and the sections keep their rows", function()
      local box = open({ state = "S18" })
      ui.spy(ns.Advisor, "routePlan", function() return { mapID = 1439, steps = {} } end)
      ns.UI.refresh()
      assert.is_nil(routeHeader(box))
      assert.is_truthy(fake.rowFrame(4730))
      assert.equal("Ready to Turn In", box.rows[1].frame.laHeader.title:GetText())
    end)

    it("when every step is done", function()
      local box = open()
      local done = {}
      for _, step in ipairs(plan().steps) do
        for _, a in ipairs(step.actions) do done[a[1]] = true end
      end
      ui.spy(ns.Advisor, "routePlan", (function()
        local p = plan()
        return function() return p end
      end)())
      fake.setState(g18({}, done))
      assert.is_nil(routeHeader(box))
    end)

    it("in combat before any plan was made, and shows once the fight is over", function()
      ns, env, fake = ui.load({ state = false, chardb = { settings = { guide = false } } })
      fake.combat(true)
      fake.setState(g18())
      ns.UI.open()
      local box = fake.scrollBoxes[1]
      assert.is_nil(routeHeader(box))
      assert.is_truthy(fake.rowFrame(4763))
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.is_truthy(routeHeader(box))
      assert.is_nil(fake.rowFrame(4763))
      assert.same({}, env.errors)
    end)
  end)

  describe("with the guide", function()
    -- A live quest log for the guide's light snapshot (guide_spec's reactive tests).
    local function liveLog(entries)
      local ids = {}
      for id in pairs(entries) do ids[#ids + 1] = id end
      table.sort(ids)
      env.C_QuestLog = {
        GetNumQuestLogEntries = function() return #ids end,
        GetInfo = function(i) return ids[i] and { questID = ids[i] } or nil end,
        GetLogIndexForQuestID = function(id) return entries[id] and 1 or nil end,
        IsComplete = function(id) return entries[id] ~= nil and entries[id].complete == true end,
        IsQuestFlaggedCompleted = function() return false end,
        GetQuestObjectives = function(id)
          local e = entries[id]
          if not e then return nil end
          return { { text = "Thing: " .. e.kills .. "/10", type = "monster", numFulfilled = e.kills, numRequired = 10,
            finished = e.kills >= 10 } }
        end,
      }
    end
    local function log966(kills) return { [966] = { complete = false, kills = kills } } end
    -- The player walked to 966's objectives (56, 26) and killed one there.
    local function walked()
      local s = g18()
      s.x, s.y = 56.0, 26.0
      return s
    end
    local function update() ns.Events.dispatch("QUEST_LOG_UPDATE") end
    local function firstStep(box) return stepRows(box)[1].element.step end

    it("reads the guide's plan: no route compute of its own", function()
      local routes
      ns, env, fake = ui.load({ state = false })
      routes = ui.spy(ns.Engine, "route")
      fake.setState(g18())
      ns.UI.open()
      fake.flush()
      assert.equal(1, routes.n)
      fake.click(fake.scrollBoxes[1].rows[1].frame) -- collapse: a new list, the same plan
      fake.click(fake.scrollBoxes[1].rows[1].frame)
      ns.UI.refresh()
      assert.equal(1, routes.n)
    end)

    -- 0.9.0 Task 2c: progress marks the plan in place. Since 1.0.0 walking off its route inside the
    -- zone keeps the plan (spec/addon/follow_plan_spec.lua; until then two results off it made the
    -- plan again), and "Recalculate route" makes it again from where the player stands: the
    -- book's list and the guide change together.
    it("changes together with the guide after progress and Recalculate route", function()
      local box = open()
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      assert.equal(4763, firstStep(box).quests[1].questID)
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return walked() end
      for i = 1, 2 do
        fake.advance(3)
        liveLog(log966(i))
        update()
        fake.flush()
        assert.equal(0, routes.n) -- off the route: the plan and its first step stay
        assert.equal(4763, firstStep(box).quests[1].questID)
        assert.equal(4763, Guide.target().questID)
      end
      Guide.bestRoute()
      fake.flush()
      assert.equal(1, routes.n) -- one new plan, read by both
      -- keeping nothing (0.9.0 Task 2f): the plan starts with the ready step beside the player,
      -- 966's objective (The Lost Mine first would save only 5 s)
      local t = Guide.target()
      assert.same({ 966, "objective" }, { t.questID, t.kind })
      local first = firstStep(box)
      -- the same step: the guide stands at the objective's own point, inside the step's cluster
      assert.equal(1, first.index)
      assert.same({ t.x, t.y }, { Guide.pointOf(ns.Advisor.routePlan().steps[1], { 966, "objective", t.objectiveIndex }) })
      assert.equal(966, first.quests[1].questID)
      assert.same({}, env.errors)
    end)

    it("off, with the book open: progress off the route keeps the list, as the guide would", function()
      local box = open({ chardb = { settings = { guide = false } } })
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      assert.equal(4763, firstStep(box).quests[1].questID)
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return walked() end
      local n = ns.Advisor.computes
      liveLog(log966(1))
      update()
      fake.flush()
      for i = 2, 3 do
        fake.advance(0.5)
        liveLog(log966(i))
        update()
        fake.flush()
      end
      fake.advance(2.1)
      liveLog(log966(4))
      update()
      fake.flush()
      assert.is_true(ns.Advisor.computes >= n + 3) -- progress followed while the book is open
      assert.equal(0, routes.n) -- 1.0.0: off the route inside the zone, the plan stays
      assert.same({ 1, 4763 }, { firstStep(box).index, firstStep(box).quests[1].questID })
      -- turned on, the guide's target is the section's first row
      Guide.setEnabled(true)
      fake.flush()
      assert.equal(0, routes.n)
      local t = Guide.target()
      assert.same({ t.x, t.y }, { firstStep(box).place.x, firstStep(box).place.y })
      assert.same({}, env.errors)
    end)

    it("off, with the book closed: progress re-plans nothing", function()
      open({ chardb = { settings = { guide = false } } })
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      ns.UI.close()
      local routes = ui.spy(ns.Engine, "route")
      ns.Adapter.snapshot = function() return walked() end
      liveLog(log966(1))
      update()
      ns.Events.dispatch("QUEST_ACCEPTED", 7003)
      fake.flush()
      assert.equal(0, routes.n)
    end)

    -- Fix round 1 (review I1): a guide that is not running followed nothing while the book was
    -- closed, so the book's open counts as progress: one fresh result (rate-limited like any
    -- progress ask), and the list shows what the guide will do. Since 0.9.0 Task 2c that result
    -- marks the plan in place (and since 1.0.0, walking off its route inside the zone keeps it).
    local function closedProgress(box, pausedOrOff)
      fake.useClock()
      liveLog(log966(0))
      update()
      fake.flush()
      if pausedOrOff == "paused" then
        fake.setUserWaypoint(nil)
        ns.Events.dispatch("USER_WAYPOINT_UPDATED")
        assert.is_true(Guide.paused())
      end
      assert.equal(4763, firstStep(box).quests[1].questID)
      ns.UI.close()
      -- with the book closed the player walks to 966's objectives and kills one there
      ns.Adapter.snapshot = function() return walked() end
      fake.advance(3)
      liveLog(log966(1))
      update()
      fake.flush()
    end

    for _, how in ipairs({ "paused", "off" }) do
      it(how .. ", the book closed during progress: opening it asks for a result; the list shows what the guide will do", function()
        local box = open(how == "off" and { chardb = { settings = { guide = false } } } or nil)
        closedProgress(box, how)
        local routes = ui.spy(ns.Engine, "route")
        local n = ns.Advisor.computes
        ns.UI.open()
        fake.flush()
        assert.equal(n + 1, ns.Advisor.computes)
        assert.equal(0, routes.n) -- one result off the route
        local first = firstStep(box)
        assert.same({ 1, 4763 }, { first.index, first.quests[1].questID })
        local t = Guide.target()
        assert.same({ t.x, t.y }, { first.place.x, first.place.y })
        -- followed again: Resume (or turning it on) asks for the next result, off the route too; since
        -- 1.0.0 that keeps the plan (until then it was made again from where the player is), and the
        -- waypoint stays where the list starts
        if how == "paused" then Guide.continue() else Guide.setEnabled(true) end
        fake.flush()
        assert.equal(0, routes.n)
        t = Guide.target()
        assert.same({ 4763, t.x, t.y }, { firstStep(box).quests[1].questID, firstStep(box).place.x, firstStep(box).place.y })
        assert.same({}, env.errors)
      end)
    end

    it("opened again within 2 s, the book asks for a result only once the window ends", function()
      local box = open({ chardb = { settings = { guide = false } } })
      closedProgress(box, "off")
      local n = ns.Advisor.computes
      ns.UI.open()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      ns.UI.close()
      fake.advance(0.5)
      ns.UI.open()
      fake.flush()
      assert.equal(n + 1, ns.Advisor.computes)
      fake.advance(2)
      update()
      fake.flush()
      assert.equal(n + 2, ns.Advisor.computes)
    end)

    it("with the guide running, opening the book re-plans nothing (it followed all along)", function()
      local box = open()
      closedProgress(box, "on")
      local routes = ui.spy(ns.Engine, "route")
      ns.UI.close()
      ns.UI.open()
      fake.flush()
      assert.equal(0, routes.n)
    end)

    -- Fix round 1 (review M1): turned on with the book open, the guide keeps the list's first stop:
    -- since 0.9.0 Task 2c it goes on with the plan, and the list is that plan.
    it("turned on with the book open, the guide keeps the list's first stop", function()
      local function rec(name, points, objectives)
        return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 80.0, 80.0 },
          { 1, 3002, 1439, 80.0, 80.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
          nil, nil, nil, objectives }
      end
      local box = open({ patch = function(data)
        data.quests[9201] = rec("Two Places", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 2 } },
          { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
      end, state = g18({ [9201] = { complete = false } }), chardb = { settings = { guide = false } } })
      fake.useClock()
      liveLog({ [966] = { complete = false, kills = 0 }, [9201] = { complete = false, kills = 0 } })
      update()
      fake.flush()
      -- the list's first stop: the plan's step 1 (the optimizer's for time, 0.9.0 Task 2f)
      local first = plan().steps[1].actions[1]
      local title = stepRows(box)[1].frame.laStep.title:GetText()
      -- progress at 33.8, 45.2, near 9201's objective 2: the list holds its first stop
      ns.Adapter.snapshot = function()
        local s = g18({ [9201] = { complete = false } })
        s.x, s.y = 33.8, 45.2
        return s
      end
      liveLog({ [966] = { complete = false, kills = 1 }, [9201] = { complete = false, kills = 0 } })
      update()
      fake.flush()
      assert.equal(title, stepRows(box)[1].frame.laStep.title:GetText())
      fake.advance(3)
      local routes = ui.spy(ns.Engine, "route")
      Guide.setEnabled(true)
      fake.flush()
      assert.equal(0, routes.n) -- turning it on goes on with the plan (0.9.0 Task 2c)
      local t = Guide.target()
      assert.same({ first[1], first[2], first[3] }, { t.questID, t.kind, t.objectiveIndex })
      assert.equal(title, stepRows(box)[1].frame.laStep.title:GetText())
      assert.same({}, env.errors)
    end)

    it("off, progress near another stop keeps the list's first stop", function()
      local function rec(name, points, objectives)
        return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 80.0, 80.0 },
          { 1, 3002, 1439, 80.0, 80.0 }, points, "Kill them.", nil, nil, 1000, 1, nil, nil, nil, nil,
          nil, nil, nil, objectives }
      end
      local box = open({ patch = function(data)
        data.quests[9201] = rec("Two Places", { { 1439, 35.0, 43.0, 1 }, { 1439, 33.0, 47.0, 2 } },
          { { 1, 601, "Thistle Boar", 8 }, { 1, 602, "Grell", 6 } })
      end, state = g18({ [9201] = { complete = false } }), chardb = { settings = { guide = false } } })
      fake.useClock()
      liveLog({ [966] = { complete = false, kills = 0 }, [9201] = { complete = false, kills = 0 } })
      update()
      fake.flush()
      -- the list's first stop: the plan's step 1 (the optimizer's for time, 0.9.0 Task 2f)
      local first = plan().steps[1].actions[1]
      local title = stepRows(box)[1].frame.laStep.title:GetText()
      -- the player moved to 33.8, 45.2, 86 yd from 9201's objective 2
      ns.Adapter.snapshot = function()
        local s = g18({ [9201] = { complete = false } })
        s.x, s.y = 33.8, 45.2
        return s
      end
      liveLog({ [966] = { complete = false, kills = 1 }, [9201] = { complete = false, kills = 0 } })
      update()
      fake.flush()
      assert.equal(first, plan().steps[1].actions[1])
      assert.equal(title, stepRows(box)[1].frame.laStep.title:GetText())
    end)
  end)

  describe("the /advisor chat summary", function()
    local out

    local function summary(opts)
      ns, env, fake, out = ui.load(opts)
      env.SlashCmdList.LEVELINGADVISOR("summary")
      return out
    end

    -- The chat's section headers ("Title (n):"), in order.
    local function chatHeaders(lines)
      local list = {}
      for _, l in ipairs(lines) do
        if l:match("^%S.*%(%d+%):$") and l ~= "Zones:" then list[#list + 1] = l end
      end
      return list
    end

    it("names the sections as the book does: Your route first, its quests not repeated below", function()
      local lines = summary({ state = "S18" })
      assert.same({
        "Zones:",
        "  1. Darkshore (10–20) — 6 quests, ~7030 XP — You are here — finish before you leave",
        "  2. Ashenvale (18–30) — 3 quests, ~4000 XP — Next zone — walk south",
        "  3. Loch Modan (10–20) — 1 quest, ~900 XP — Catch up — 1 quest you skipped at your level",
        "Dungeon: Wailing Caverns (15–24) — Best at 19 — 1 quest to do",
        "Your route · Darkshore (7):",
        "  1. Marine Tidehunter",
        "     Beached Sea Creature — turn in",
        "     Aquatic Form — pick up, turn in",
        "  2. Sentinel Shaya",
        "     The Blackwood Corrupted — pick up",
        "  3. Darkshore (40.0, 40.0)",
        "     Either Way — pick up, turn in",
        "  4. Objectives near (52.5, 33.4)",
        "     The Blackwood Corrupted — objectives",
        "  5. Gelkak Gyromast",
        "     The Tower of Althalaxx — objectives, turn in",
        "     The Tower of Althalaxx — pick up, objectives, turn in",
        "  6. Darkshore (60.3, 20.3)",
        "     The Lost Mine — pick up, objectives, turn in",
        "  7. Sentinel Shaya",
        "     The Blackwood Corrupted — turn in",
        "For Your Next Zone (3):",
        "  [19] Bathran's Hair — 5366 yd",
        "  [20] The Ancient Statuette — 5344 yd",
        "  [20] Riverglades Survey — 5395 yd",
        "Later — too high for now (1):",
        "  [21] Raene's Cleansing — 5366 yd",
      }, lines)
      -- the same sections, in the same order and with the same counts, as the book's list
      ns.UI.open()
      local book = {}
      for _, r in ipairs(fake.scrollBoxes[1].rows) do
        local e = r.element
        if e.kind == "header" then book[#book + 1] = e.title .. " (" .. e.count .. "):" end
      end
      assert.same(book, chatHeaders(lines))
      assert.same({}, env.errors)
    end)

    it("lists the first shown steps, then +M more steps, as the book does", function()
      summary({ state = "S18" })
      ns.Tuning.ROUTE_SHOWN_STEPS = 2
      for i = #out, 1, -1 do out[i] = nil end
      env.SlashCmdList.LEVELINGADVISOR("summary")
      local from
      for i, l in ipairs(out) do
        if l == "Your route · Darkshore (7):" then from = i end
      end
      assert.is_number(from)
      assert.same({
        "  1. Marine Tidehunter",
        "     Beached Sea Creature — turn in",
        "     Aquatic Form — pick up, turn in",
        "  2. Sentinel Shaya",
        "     The Blackwood Corrupted — pick up",
        "  +5 more steps",
        -- 7003 is step 3: not shown, so it stays in its section
        "Right Here (1):",
        "  [18] Either Way — 126 yd",
      }, { unpack(out, from + 1, from + 8) })
    end)

    it("without a route (no recommended zone, or the plan cannot be made) keeps the sections", function()
      local lines = summary({ state = "H20" })
      for _, l in ipairs(lines) do assert.is_nil(l:find("Your route", 1, true)) end
      -- the guide off: only the summary asks for the plan
      ns, env, fake, out = ui.load({ state = "S18", chardb = { settings = { guide = false } } })
      ui.spy(ns.Advisor, "plan", function() error("no route", 0) end)
      env.SlashCmdList.LEVELINGADVISOR("summary")
      assert.same({ "Ready to Turn In (1):", "Right Here (2):", "Class Quests (1):", "For Your Next Zone (3):",
        "Later — too high for now (1):" }, chatHeaders(out))
      -- the error is reported once, and the summary still prints
      assert.equal(1, #env.errors)
    end)
  end)
end)
