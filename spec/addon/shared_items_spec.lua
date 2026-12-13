-- Quests that need the same item (1.1.0 Task 8, the owner's report of 2026-12-03 17:09): two
-- quests need 5 Water Pouches each, and the bags hold 7. The client counts the bags for each quest
-- on its own, so both showed complete and the guide sent the player to hand in both.
-- 1.2.0 Task 1 (the owner, 2026-12-03 18:49: the item keeps dropping while every quest shows 5/5;
-- "nek skupim za sve questove dovoljno i predam ih odjednom"): the snapshot (Adapter.shareItems)
-- counts the quests sharing an item complete only together. While the bags hold fewer than their
-- need together, none of them is complete and each one's item objective is open with the shared
-- progress ("Water Pouch 7/10 (2 quests)"): the route collects for all of them first, then hands
-- them all in. Nothing waits for another quest's turn-in (the 1.1.0 order is gone). The route, the
-- Turn-in route and every view read that one pass; the section says to keep the items.
local addon = require("spec.helpers.addon")
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local POUCH = 9900
local A, B, C = 9501, 9502, 9503

-- A Darkshore (1439) quest whose giver and turn-in is NPC `npc` at 40, 42, its last objective the
-- item `item` x `count` (count nil: the data does not say), after the `extra` ones; objective i's
-- point is at 60 + i, 60.
local function row(name, npc, item, count, extra)
  local objectives, points = {}, {}
  for _, o in ipairs(extra or {}) do objectives[#objectives + 1] = o end
  objectives[#objectives + 1] = { 3, item, "Water Pouch", count }
  for i = 1, #objectives do points[i] = { 1439, 60.0 + i, 60.0, i } end
  return { name, 1, nil, nil, 13, 18, 1, 1439, 0, nil, { 1, npc, 1439, 40.0, 42.0 }, { 1, npc, 1439, 40.0, 42.0 },
    points, "Bring them.", { required = { { item, count } } }, nil, 1000, 1, nil, nil, nil, nil, nil, nil, nil,
    objectives }
end

local function patch(data)
  data.quests[A] = row("Water Pouch Bounty", 3601, POUCH, 5)
  data.quests[B] = row("Slake That Thirst", 3602, POUCH, 5)
  -- a kill first, then the pouches
  data.quests[C] = row("Thirsty Kobolds", 3603, POUCH, 4, { { 1, 601, "Kobold Vermin", 6 } })
  data.npcs[3601] = { "Spigot Operator Luglunket", 1, 18, { { 1439, 40.0, 42.0 } } }
  data.npcs[3602] = { "Chief Engineer Bilgewhizzle", 1, 18, { { 1439, 40.0, 42.0 } } }
  data.npcs[3603] = { "Foreman Grills", 1, 18, { { 1439, 40.0, 42.0 } } }
end

-- The client as the snapshot reads it: S18's druid in Darkshore at 37.4, 40.1, `log` its quest log
-- (entries as api.logEntries gives them), `count` the bags' count of each item (nil: unreadable).
local function fakeApi(log, count, over)
  local api = {
    faction = function() return "Alliance" end,
    race = function() return 4 end,
    class = function() return "DRUID", 11 end,
    level = function() return 18 end,
    xp = function() return 0 end,
    xpMax = function() return 7300 end,
    mapID = function() return 1439 end,
    position = function() return 0.374, 0.401 end,
    completed = function() return { 965, 4762, 4730, 5061 } end,
    logEntries = function() return log end,
    greyAtOrBelow = function() return nil end,
    itemCount = function(id) return count and count[id] end,
  }
  for k, v in pairs(over or {}) do api[k] = v end
  return api
end

local function bothDone() return { [A] = { complete = true }, [B] = { complete = true } } end
local function bothOpen() return { [A] = { complete = false }, [B] = { complete = false } } end

-- Whether every objective in `seq` ("A:objective B:objective A:turnin ...") comes before every
-- turn-in, with an objective and a turn-in of each of A and B.
local function collectsFirst(seq)
  local lastObjective, firstTurnin = 0, math.huge
  local i = 0
  for part in seq:gmatch("%S+") do
    i = i + 1
    if part:find(":objective", 1, true) then lastObjective = i end
    if part:find(":turnin", 1, true) then firstTurnin = math.min(firstTurnin, i) end
  end
  for _, want in ipairs({ "A:objective", "B:objective", "A:turnin", "B:turnin" }) do
    if not seq:find(want, 1, true) then return false end
  end
  return lastObjective < firstTurnin
end

---------------------------------------------------------------------------
-- The pass itself: Adapter.snapshot with the quest data (pure but for the api).
---------------------------------------------------------------------------
describe("Shared items: the snapshot (Adapter.shareItems)", function()
  local FILES = { "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua", "Core/DB.lua" }
  local SECRET = {}
  local ns, db

  before_each(function()
    ns = addon.load(FILES, { issecretvalue = function(v) return rawequal(v, SECRET) end })
    ns.db = { settings = {}, recorder = { xp = {} } }
    local data = { quests = {}, npcs = {}, zones = {} }
    patch(data)
    db = ns.DB.new(data)
  end)

  local function snapshot(log, count, over)
    return ns.Adapter.snapshot(fakeApi(log, count, over), ns.db, { ignored = {} }, db)
  end

  it("two quests needing 5 each, 7 in the bags: neither is complete, both open at 7/10", function()
    local s = snapshot(bothDone(), { [POUCH] = 7 })
    for _, id in ipairs({ A, B }) do
      assert.is_false(s.log[id].complete, id)
      assert.same({ have = 7, need = 10, finished = false }, s.log[id].objectives[1], id)
      -- what the views show: the bags' count against both quests' need; no order, no wait
      assert.same({ itemID = POUCH, index = 1, have = 7, need = 10, quests = 2 }, ns.Adapter.sharedOf(s, id, 1))
    end
    assert.is_nil(ns.Adapter.sharedOf(s, B, 2))
    assert.same({ POUCH }, ns.Adapter.sharedItems(s))
  end)

  it("10 in the bags: both complete, as the client has them", function()
    local s = snapshot(bothDone(), { [POUCH] = 10 })
    assert.is_true(s.log[A].complete)
    assert.is_true(s.log[B].complete)
    assert.is_nil(s.log[A].objectives)
    assert.same({ itemID = POUCH, index = 1, have = 10, need = 10, quests = 2 }, ns.Adapter.sharedOf(s, B, 1))
  end)

  it("3 in the bags: both open at 3/10", function()
    local s = snapshot(bothOpen(), { [POUCH] = 3 })
    assert.same({ have = 3, need = 10, finished = false }, s.log[A].objectives[1])
    assert.same({ have = 3, need = 10, finished = false }, s.log[B].objectives[1])
  end)

  it("one quest needing the item: as the client has it", function()
    local s = snapshot({ [A] = { complete = true } }, { [POUCH] = 2 })
    assert.same({ complete = true }, s.log[A])
    assert.is_nil(ns.Adapter.sharedOf(s, A, 1))
    assert.is_nil(ns.Adapter.sharedItems(s))
  end)

  it("an unreadable count: as the client has it", function()
    local function unchanged(s)
      assert.same({ complete = true }, s.log[A])
      assert.same({ complete = true }, s.log[B])
    end
    unchanged(snapshot(bothDone(), nil))                                          -- no count
    unchanged(snapshot(bothDone(), nil, { itemCount = function() error("boom") end }))
    unchanged(snapshot(bothDone(), nil, { itemCount = function() return SECRET end }))
    unchanged(snapshot(bothDone(), nil, { itemCount = false }))                  -- no API
  end)

  it("a quest the client shows complete keeps its other objectives done while it collects", function()
    -- C (a kill, then 4 pouches) and A (5): 7 of 9
    local s = snapshot({ [A] = { complete = true }, [C] = { complete = true } }, { [POUCH] = 7 })
    assert.is_false(s.log[C].complete)
    assert.same({ finished = true }, s.log[C].objectives[1])
    assert.same({ have = 7, need = 9, finished = false }, s.log[C].objectives[2])
    assert.same({ have = 7, need = 9, finished = false }, s.log[A].objectives[1])
    s = snapshot({ [A] = { complete = true }, [C] = { complete = true } }, { [POUCH] = 9 })
    assert.is_true(s.log[A].complete)
    assert.is_true(s.log[C].complete)
  end)

  it("three quests: complete only once the bags hold all three needs", function()
    local all = { [A] = { complete = true }, [B] = { complete = true }, [C] = { complete = true } }
    local s = snapshot(all, { [POUCH] = 13 })
    for _, id in ipairs({ A, B, C }) do assert.is_false(s.log[id].complete, id) end
    assert.same({ itemID = POUCH, index = 2, have = 13, need = 14, quests = 3 }, ns.Adapter.sharedOf(s, C, 2))
    s = snapshot({ [A] = { complete = true }, [B] = { complete = true }, [C] = { complete = true } },
      { [POUCH] = 14 })
    for _, id in ipairs({ A, B, C }) do assert.is_true(s.log[id].complete, id) end
  end)

  it("the client's count when the data has none; neither: as the client has it", function()
    local data = { quests = {}, npcs = {}, zones = {} }
    patch(data)
    data.quests[B] = row("Slake That Thirst", 3602, POUCH, nil)
    db = ns.DB.new(data)
    local log = bothDone()
    log[B].objectives = { [1] = { have = 6, need = 6, finished = true } }
    local s = snapshot(log, { [POUCH] = 8 })
    assert.is_false(s.log[A].complete)
    assert.same({ have = 8, need = 11, finished = false }, s.log[B].objectives[1])
    assert.equal(11, ns.Adapter.sharedOf(s, B, 1).need)
    s = snapshot(bothDone(), { [POUCH] = 8 })
    assert.same({ complete = true }, s.log[B])
  end)

  it("leaves the client's entries as they were (a copy is changed)", function()
    local log = bothDone()
    local entryA, entryB = log[A], log[B]
    snapshot(log, { [POUCH] = 7 })
    assert.same({ complete = true }, entryA)
    assert.same({ complete = true }, entryB)
  end)

  it("covered now: the bags' count now against all the quests' need, the snapshot's when unreadable", function()
    local s = snapshot(bothDone(), { [POUCH] = 7 })
    local info = ns.Adapter.sharedOf(s, A, 1)
    local count
    ns.Adapter.itemCount = function() return count end
    assert.is_false(ns.Adapter.coveredNow(info)) -- unreadable: the snapshot's 7
    count = 9
    assert.is_false(ns.Adapter.coveredNow(info))
    assert.is_true(ns.Adapter.shortNow(s, A))
    assert.is_true(ns.Adapter.shortNow(s, B))
    count = 10
    assert.is_true(ns.Adapter.coveredNow(info))
    assert.is_false(ns.Adapter.shortNow(s, A))
    assert.is_false(ns.Adapter.shortNow(s, B))
  end)

  it("realApi.itemCount reads C_Item.GetItemCount, else GetItemCount; nil when it cannot", function()
    local function count(globals)
      return addon.load(FILES, globals).Adapter.realApi().itemCount(POUCH)
    end
    assert.equal(7, count({ C_Item = { GetItemCount = function(id) return id == POUCH and 7 or 0 end } }))
    assert.equal(4, count({ C_Item = {}, GetItemCount = function() return 4 end }))
    assert.is_nil(count({ C_Item = { GetItemCount = function() error("boom") end } }))
    assert.is_nil(count({ issecretvalue = function(v) return rawequal(v, SECRET) end,
      C_Item = { GetItemCount = function() return SECRET end } }))
    assert.is_nil(count({}))
  end)
end)

---------------------------------------------------------------------------
-- The route, the plan, the Turn-in route and the views (the whole addon).
---------------------------------------------------------------------------
describe("Shared items: what the player is sent to do", function()
  local ns, env, fake

  -- the whole addon on the fixture with A and B in the log, the bags holding `n` pouches
  local function load(n, log, opts)
    opts = opts or {}
    opts.state, opts.patch = false, patch
    opts.chardb = opts.chardb or { settings = { guide = false } }
    ns, env, fake = ui.load(opts)
    fake.itemCounts[POUCH] = n
    ns.Advisor.api = fakeApi(log or bothDone(), nil,
      { itemCount = opts.itemCount or ns.Adapter.itemCount, position = opts.position })
    ns.Advisor.compute()
    return ns.Advisor.last.state
  end

  -- The actions of A and B in `steps`, in order: "A:objective B:objective ...".
  local function seq(steps)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == A or a[1] == B then out[#out + 1] = (a[1] == A and "A:" or "B:") .. a[2] end
      end
    end
    return table.concat(out, " ")
  end

  local function routeOf(state, improve)
    local db = ns.Advisor.db
    return ns.Route.forZone(db, state, 1439, ns.Candidates.build(db, state), { improve = improve })
  end

  local function atPouches() return 0.61, 0.60 end

  it("7 in the bags: the route collects for both before either turn-in, and so does the plan", function()
    local state = load(7)
    for _, improve in ipairs({ false, true }) do
      local s = seq(routeOf(state, improve))
      assert.is_true(collectsFirst(s), s)
    end
    -- the plan the guide and the book follow
    local s = seq(ns.Advisor.plan(1439).steps)
    assert.is_true(collectsFirst(s), s)
    assert.same({}, env.errors)
  end)

  it("7 in the bags, standing at the pouches: both collect there, then both turn in", function()
    local state = load(7, nil, { position = atPouches, chardb = { settings = { guide = true } } })
    for _, improve in ipairs({ false, true }) do
      local s = seq(routeOf(state, improve))
      assert.is_true(collectsFirst(s), s)
    end
    local s = seq(ns.Advisor.plan(1439).steps)
    assert.is_true(collectsFirst(s), s)
    assert.same({}, env.errors)
  end)

  it("3 in the bags: the route collects", function()
    local state = load(3, bothOpen(), { position = atPouches })
    for _, improve in ipairs({ false, true }) do
      local s = seq(routeOf(state, improve))
      assert.is_true(collectsFirst(s), s)
    end
  end)

  it("10 in the bags: both turn in, one after the other", function()
    local state = load(10)
    for _, improve in ipairs({ false, true }) do
      assert.equal("A:turnin B:turnin", seq(routeOf(state, improve)))
    end
  end)

  it("an unreadable count: both turn in, as the client has them (today's behaviour)", function()
    local state = load(7, nil, { itemCount = function() return nil end })
    assert.is_true(state.log[A].complete)
    assert.is_true(state.log[B].complete)
    assert.equal("A:turnin B:turnin", seq(routeOf(state, true)))
  end)

  it("one quest only: as the client has it", function()
    local state = load(3, { [A] = { complete = true } })
    assert.is_true(state.log[A].complete)
    local s = seq(routeOf(state, true))
    assert.is_truthy(s:find("A:turnin", 1, true), s)
    assert.is_nil(s:find("A:objective", 1, true), s)
  end)

  it("the plan holds while the bags fill, and turns both in once they hold 10", function()
    local log = bothOpen()
    load(3, nil, { position = atPouches, chardb = { settings = { guide = true } } })
    ns.Advisor.api.logEntries = function() return log end
    ns.Advisor.compute()
    local plan = ns.Advisor.plan(1439)
    local before = seq(plan.steps)
    assert.is_true(collectsFirst(before), before)
    -- the pouches drop at the camp: 7, both 5/5 for the client; nothing changes for the guide
    fake.itemCounts[POUCH], log = 7, bothDone()
    ns.Advisor.compute()
    assert.equal(plan, ns.Advisor.plan(1439))
    assert.equal(before, seq(plan.steps))
    local current = ns.UI.Model.route(plan, ns.Advisor.last.state, ns.Advisor.db).current
    assert.equal("objective", plan.steps[current].actions[1][2])
    -- 10: the collecting is done, the turn-ins come
    fake.itemCounts[POUCH] = 10
    ns.Advisor.compute()
    plan = ns.Advisor.plan(1439)
    current = ns.UI.Model.route(plan, ns.Advisor.last.state, ns.Advisor.db).current
    local kinds = {}
    for i = current, #plan.steps do
      for _, a in ipairs(plan.steps[i].actions) do
        if a[1] == A or a[1] == B then kinds[#kinds + 1] = a[2] end
      end
    end
    assert.same({ "turnin", "turnin" }, kinds)
    assert.same({}, env.errors)
  end)

  it("the Turn-in route lists neither quest until the bags hold both quests' need", function()
    local function stops(state)
      local plan = ns.Journey.plan(ns.Advisor.db, state)
      local ids = {}
      for _, step in ipairs(plan and plan.steps or {}) do
        for _, id in ipairs(step.quests or {}) do ids[#ids + 1] = id end
      end
      table.sort(ids)
      return ids
    end
    assert.same({}, stops(load(7)))
    assert.is_false(ns.UI.Journey.available(ns.Advisor.last.state, ns.Advisor.db))
    assert.same({ A, B }, stops(load(10)))
    assert.is_true(ns.UI.Journey.available(ns.Advisor.last.state, ns.Advisor.db))
  end)

  it("the objective line, the compass's words and the book's step show the shared count, for both", function()
    local state = load(7)
    for _, id in ipairs({ A, B }) do
      local task = { actions = { { id, "objective", 1 } }, objectiveIndex = 1 }
      local m = ns.UI.TaskBox.model(task, ns.Advisor.db, state, ns.UI.QuestInfo.liveObjectives, ns.Util.name)
      assert.equal("Collect Water Pouch 7/10 (2 quests)", m.lines[1].text)
      assert.is_nil(m.lines[1].progress) -- the count is in the line
      -- the compass reads the box's words (Model.boxWords)
      assert.equal("Collect Water Pouch 7/10 (2 quests)", (ns.UI.Model.boxWords(task.actions, state, ns.Advisor.db)))
    end
    -- and so does the book's "Your route"
    local route = ns.UI.Model.yourRoute(ns.Advisor.plan(1439), state, ns.Advisor.db, 10)
    local titles = {}
    for _, step in ipairs(route.steps) do titles[#titles + 1] = step.title end
    assert.is_truthy(table.concat(titles, "|"):find("Collect Water Pouch 7/10 (2 quests)", 1, true))
    -- 10: nothing left to collect
    state = load(10)
    local m = ns.UI.TaskBox.model({ actions = { { A, "objective", 1 } } }, ns.Advisor.db, state, nil, ns.Util.name)
    assert.is_nil(m)
  end)

  it("collect along the way and the quest page's map tooltip show it too", function()
    local state = load(7)
    local db = ns.Advisor.db
    local q = db:quest(B)
    local model = { lines = {} }
    ns.UI.TaskBox.addAlong(model, { { questID = B, objectiveIndex = 1, objective = q.objectives[1],
      point = q.points[1] } }, 1, db, function() return nil end, ns.Util.dataName, state)
    assert.equal("Collect Water Pouch 7/10 (2 quests) along the way", model.lines[1].text)
    assert.is_nil(model.lines[1].progress)
    local mm = ns.UI.QuestInfo.miniMap(db, q, state)
    local dot
    for _, p in ipairs(mm.points) do if p.kind == "objective" then dot = p end end
    local lines = ns.UI.QuestInfo.objectiveTooltip(dot, mm, nil)
    assert.equal("Water Pouch 7/10 (2 quests)", lines[1][1])
  end)

  it("in other languages: the plural form of the quest count", function()
    load(7, nil, { globals = { GetLocale = function() return "ruRU" end } })
    local info = ns.Adapter.sharedOf(ns.Advisor.last.state, B, 1)
    assert.equal("Фляга 7/10 (2 задания)", ns.UI.QuestInfo.sharedName("Фляга", info))
    load(7, nil, { globals = { GetLocale = function() return "deDE" end } })
    info = ns.Adapter.sharedOf(ns.Advisor.last.state, B, 1)
    assert.equal("Wasserbeutel 7/10 (2 Quests)", ns.UI.QuestInfo.sharedName("Wasserbeutel", info))
  end)

  it("the live check: the client's complete flag ends neither quest's objective; 10 pouches end both", function()
    load(7)
    env.C_QuestLog = {
      IsComplete = function() return true end,
      IsQuestFlaggedCompleted = function() return false end,
      GetLogIndexForQuestID = function() return 1 end,
      GetQuestObjectives = function()
        return { { text = "Water Pouch: 5/5", type = "item", numFulfilled = 5, numRequired = 5, finished = true } }
      end,
    }
    for _, id in ipairs({ A, B }) do
      assert.is_false(ns.Advisor.liveActionDone(id, "objective", 1), id)
      assert.is_false(ns.Advisor.liveActionDone(id, "objective"), id)
    end
    fake.itemCounts[POUCH] = 10
    for _, id in ipairs({ A, B }) do
      assert.is_true(ns.Advisor.liveActionDone(id, "objective", 1), id)
      assert.is_true(ns.Advisor.liveActionDone(id, "objective"), id)
    end
  end)

  it("one more pouch is progress for the guide, though the quests' own counts stay full", function()
    load(7, nil, { chardb = { settings = { guide = true } } })
    fake.useClock()
    env.C_QuestLog = {
      GetNumQuestLogEntries = function() return 2 end,
      GetInfo = function(i) return ({ { questID = A }, { questID = B } })[i] end,
      GetLogIndexForQuestID = function(id) return (id == A or id == B) and 1 or nil end,
      IsComplete = function() return true end,
      IsQuestFlaggedCompleted = function() return false end,
      GetQuestObjectives = function()
        return { { text = "Water Pouch: 5/5", type = "item", numFulfilled = 5, numRequired = 5, finished = true } }
      end,
    }
    ns.Events.dispatch("QUEST_LOG_UPDATE") -- the baseline
    fake.flush()
    fake.advance(3)
    local n = ns.Advisor.computes
    ns.Events.dispatch("BAG_UPDATE_DELAYED") -- nothing moved
    fake.flush()
    assert.equal(n, ns.Advisor.computes)
    fake.itemCounts[POUCH] = 8
    ns.Events.dispatch("BAG_UPDATE_DELAYED")
    fake.flush()
    assert.equal(n + 1, ns.Advisor.computes)
    assert.equal(8, ns.Adapter.sharedOf(ns.Advisor.last.state, B, 1).have)
    assert.same({}, env.errors)
  end)
end)

---------------------------------------------------------------------------
-- The keep note (1.2.0): while the step's quest shares an item, one dimmed line under the step,
-- "Keep them: 2 quests need 10.", with a tooltip.
---------------------------------------------------------------------------
describe("Shared items: the keep note under the section's step", function()
  local TIP = "Other quests in your log need these too. Don't sell or destroy them."
  local ns, env, fake

  local function atPouches() return 0.61, 0.60 end
  local function atGivers() return 0.405, 0.42 end

  -- The whole addon with the guide on, A and B in the log (or `log`), the bags holding `n`, the
  -- player at the pouches (or opts.position).
  local function load(n, log, opts)
    opts = opts or {}
    ns, env, fake = ui.load({ state = false, patch = patch, chardb = {}, globals = opts.globals })
    fake.useClock()
    fake.itemCounts[POUCH] = n
    ns.Advisor.api = fakeApi(log or bothDone(), nil,
      { itemCount = opts.itemCount or ns.Adapter.itemCount, position = opts.position or atPouches })
    ns.Advisor.compute()
    ns.UI.Section.refresh()
    fake.flush()
    return ns.UI.Section.frame
  end

  local function keep(f)
    return fake.visible(f.keep) and f.keep:GetText() or nil
  end

  -- The step's shown lines, joined with "|".
  local function lineTexts(f)
    local out = {}
    for _, r in ipairs(f.lines) do
      if r:IsShown() then out[#out + 1] = r.text:GetText() end
    end
    return table.concat(out, "|")
  end

  it("7 in the bags: \"Keep them: 2 quests need 10.\" under the step, dimmed, with its tooltip", function()
    local f = load(7)
    assert.is_truthy(lineTexts(f):find("Collect Water Pouch 7/10 (2 quests)", 1, true), lineTexts(f))
    assert.equal("Keep them: 2 quests need 10.", keep(f))
    -- under the place line, inside the block, dimmed as the place is
    assert.is_true(fake.visible(f.place))
    assert.is_true(select(5, f.keep:GetPoint(1)) < select(5, f.place:GetPoint(1)))
    assert.same({ f.place:GetTextColor() }, { f.keep:GetTextColor() })
    fake.enter(f.keepHit)
    assert.equal(TIP, fake.tooltip.lines[1][1])
    fake.leave(f.keepHit)
    -- its clicks go on to the block, as the why line's do (1.1.1 review M9)
    assert.is_true(f.keepHit.propagateClicks)
    assert.is_true(f.whyHit.propagateClicks)
    assert.same({}, env.errors)
  end)

  it("10 in the bags: the turn-in step keeps the note until one quest is handed in", function()
    local f = load(10, nil, { position = atGivers })
    local kinds = {}
    for _, a in ipairs(ns.MapPins.task().actions) do kinds[#kinds + 1] = a[1] .. ":" .. a[2] end
    kinds = table.concat(kinds, " ")
    assert.is_truthy(kinds:find(A .. ":turnin", 1, true), kinds)
    assert.equal("Keep them: 2 quests need 10.", keep(f))
    -- A handed in: B alone needs the pouches
    ns.Advisor.api.logEntries = function() return { [B] = { complete = true } } end
    ns.Advisor.api.completed = function() return { 965, 4762, 4730, 5061, A } end
    ns.Advisor.compute()
    ns.UI.Section.refresh()
    fake.flush()
    assert.is_nil(keep(f))
    assert.is_false(f.keepHit:IsShown())
    assert.same({}, env.errors)
  end)

  it("no note for a quest that shares nothing, or with an unreadable count", function()
    local f = load(3, { [A] = { complete = false } })
    assert.is_nil(keep(f))
    assert.is_false(f.keepHit:IsShown())
    f = load(7, nil, { itemCount = function() return nil end })
    assert.is_nil(keep(f))
  end)

  it("the time left of a timed quest and the note show together", function()
    local log = bothOpen()
    log[B].timeLeft = 1781
    local timer = function(id)
      if id == B then return 7200, 5419 end
      return nil
    end
    local f = load(3, log, { globals = { C_QuestLog = { GetTimeAllowed = timer } } })
    assert.equal("29:41 left", f.timeLeft:GetText())
    assert.is_true(fake.visible(f.timeLeft))
    assert.equal("Keep them: 2 quests need 10.", keep(f))
    assert.is_true(select(5, f.timeLeft:GetPoint(1)) < select(5, f.title:GetPoint(1)))
    assert.is_true(select(5, f.keep:GetPoint(1)) < select(5, f.timeLeft:GetPoint(1)))
    assert.same({}, env.errors)
  end)

  it("in other languages: the plural form of the quest count", function()
    local f = load(7, nil, { globals = { GetLocale = function() return "ruRU" end } })
    assert.equal("Сохраните их: 2 заданиям нужно 10.", keep(f))
    f = load(7, nil, { globals = { GetLocale = function() return "deDE" end } })
    assert.equal("Behaltet sie: 2 Quests brauchen 10.", keep(f))
  end)
end)

---------------------------------------------------------------------------
-- The owner's case on the shipped data: Slake That Thirst (379, level 46) and Water Pouch Bounty
-- (1707, level 44), 5 Wastewander Water Pouches (8483) each, both turned in at Gadgetzan (Tanaris,
-- 1446) at 52.5, 28.5; the pouches drop at the Wastewander camp (58.6, 36.7).
---------------------------------------------------------------------------
;(H.haveData() and describe or pending)("Shared items on the shipped data: Tanaris's Water Pouches", function()
  local TANARIS, SLAKE, BOUNTY, WATER = 1446, 379, 1707, 8483
  local ns, db

  setup(function()
    ns = addon.load({ "Core/Locale.lua", "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua",
      "Engine/XP.lua", "Engine/Geo.lua", "Engine/Detours.lua", "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua",
      "Engine/Travel.lua", "Engine/Candidates.lua", "Engine/ZoneScore.lua", "Engine/Sections.lua",
      "Engine/Dungeons.lua", "Engine/Route.lua", "Engine/RouteImprove.lua", "Engine/Engine.lua",
      "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua" })
    ns.db = { settings = {}, recorder = { xp = {} } }
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  -- The player at level 44 (both quests yellow or green) at Gadgetzan unless at = { x, y } (0-1);
  -- `log`: the quest log (default: both, complete for the client from 5 pouches on); pouches nil:
  -- an unreadable count.
  local function state(pouches, at, log)
    local complete = (pouches or 10) >= 5
    log = log or { [SLAKE] = { complete = complete }, [BOUNTY] = { complete = complete } }
    local api = fakeApi(log, { [WATER] = pouches }, {
      faction = function() return "Horde" end, race = function() return 2 end,
      class = function() return "WARRIOR", 1 end, level = function() return 44 end,
      mapID = function() return TANARIS end,
      position = function() return (at or {})[1] or 0.525, (at or {})[2] or 0.285 end,
      completed = function() return { 243 } end,
    })
    return ns.Adapter.snapshot(api, ns.db, { ignored = {} }, db)
  end

  -- The two quests' actions in `steps`, in order: "379:objective 1707:objective ...".
  local function seq(steps)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == SLAKE or a[1] == BOUNTY then out[#out + 1] = a[1] .. ":" .. a[2] end
      end
    end
    return table.concat(out, " ")
  end

  -- Every action of `steps` where it is: the whole route, to compare two.
  local function signature(steps)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        out[#out + 1] = string.format("%d:%s:%s@%.1f,%.1f", a[1], a[2], tostring(a[3]), step.x, step.y)
      end
    end
    return table.concat(out, " ")
  end

  local function route(s, opts)
    return ns.Route.forZone(db, s, TANARIS, ns.Candidates.build(db, s), opts)
  end

  -- 379 and 1707 as A and B for collectsFirst
  local function named(s)
    return (s:gsub(tostring(BOUNTY), "B"):gsub(tostring(SLAKE), "A"))
  end

  local CAMP = { 0.586, 0.367 }

  it("7 pouches: both objectives open at 7/10 (2 quests), neither complete", function()
    local s = state(7)
    for _, id in ipairs({ SLAKE, BOUNTY }) do
      assert.is_false(s.log[id].complete, id)
      assert.same({ have = 7, need = 10, finished = false }, s.log[id].objectives[1], id)
      assert.same({ itemID = WATER, index = 1, have = 7, need = 10, quests = 2 }, ns.Adapter.sharedOf(s, id, 1))
    end
  end)

  it("7 pouches, at Gadgetzan or at the camp: the route collects before either turn-in", function()
    for _, at in ipairs({ false, CAMP }) do
      local s = state(7, at or nil)
      for _, opts in ipairs({ { improve = false }, {} }) do
        local order = named(seq(route(s, opts)))
        assert.is_true(collectsFirst(order), order)
      end
    end
  end)

  it("7 pouches at the camp: the optimizer in slices (in game) makes the same route as at once", function()
    local s = state(7, CAMP)
    local optimized = route(s, {})
    local _, job = route(s, { sliced = true })
    while not job.run() do end
    assert.equal(signature(optimized), signature(job.result))
  end)

  it("10 pouches: both turn in, one after the other", function()
    for _, at in ipairs({ false, CAMP }) do
      local s = state(10, at or nil)
      assert.is_true(s.log[SLAKE].complete)
      assert.is_true(s.log[BOUNTY].complete)
      local order = seq(route(s, { improve = true }))
      assert.is_truthy(order == "379:turnin 1707:turnin" or order == "1707:turnin 379:turnin", order)
    end
  end)

  it("3 pouches at the camp: the route collects", function()
    local s = state(3, CAMP)
    for _, opts in ipairs({ { improve = false }, {} }) do
      local order = named(seq(route(s, opts)))
      assert.is_true(collectsFirst(order), order)
    end
  end)

  it("one quest only: as the client has it", function()
    local s = state(7, CAMP, { [BOUNTY] = { complete = true } })
    assert.same({ complete = true }, s.log[BOUNTY])
    assert.is_nil(ns.Adapter.sharedOf(s, BOUNTY, 1))
    local order = seq(route(s, {}))
    assert.is_truthy(order:find("1707:turnin", 1, true), order)
    assert.is_nil(order:find("1707:objective", 1, true), order)
  end)

  it("an unreadable count: both turn in, as the client has them", function()
    local s = state(nil)
    assert.same({ complete = true }, s.log[SLAKE])
    assert.same({ complete = true }, s.log[BOUNTY])
  end)
end)
