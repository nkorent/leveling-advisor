-- 1.1.0 Task 8 (the owner's report, 2026-12-03 17:09): two quests need the same item, 5 Water
-- Pouches each, and the bags hold 7. The client counts the bags for each quest on its own, so both
-- showed complete and the guide sent the player to hand in both; the first turn-in leaves 2.
-- The snapshot hands the bags' count out to the quests of the log that share an item
-- (Adapter.shareItems): in the order the plan hands them in, else by quest ID. A quest not fully
-- served is not complete, its item objective open with its share: one turn-in, then 3 more pouches
-- for the other. The route, the Turn-in route and every view read that one pass.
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

---------------------------------------------------------------------------
-- The pass itself: Adapter.snapshot with the quest data (pure but for the api).
---------------------------------------------------------------------------
describe("Shared items: the snapshot's allocation (Adapter.shareItems)", function()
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

  it("two quests needing 5 each, 7 in the bags: the first by quest ID is served, the other is 2 of 5 and not complete", function()
    local s = snapshot(bothDone(), { [POUCH] = 7 })
    assert.is_true(s.log[A].complete)
    assert.is_false(s.log[B].complete)
    assert.same({ have = 2, need = 5, finished = false }, s.log[B].objectives[1])
    -- what the views show: the bags' count against both quests' need
    local info = ns.Adapter.sharedOf(s, B, 1)
    assert.same({ 9900, 7, 10, 2, 5, 5, 2 },
      { info.itemID, info.have, info.need, info.quests, info.own, info.before, info.share })
    assert.equal(5, ns.Adapter.sharedOf(s, A, 1).share)
    assert.is_nil(ns.Adapter.sharedOf(s, B, 2))
  end)

  -- 1.1.0 final re-review: with the bags holding its own need the server counts the short quest
  -- complete too, so a quest-only item no longer drops for it until the quests served ahead are
  -- handed in: its objective waits for their turn-ins (`after`, Route's waits)
  it("a short quest the bags hold its own need for waits for the served quests' turn-ins", function()
    local function after(n, log)
      local s = snapshot(log or bothDone(), { [POUCH] = n })
      return ns.Adapter.sharedOf(s, A, 1).after, ns.Adapter.sharedOf(s, B, 1).after
    end
    local a, b = after(7)
    assert.is_nil(a)
    assert.same({ A }, b)
    a, b = after(5) -- B gets none, the server counts it 5/5
    assert.is_nil(a)
    assert.same({ A }, b)
    -- fewer than B's own need: the server counts B short, the item drops; enough for both: no wait
    for _, n in ipairs({ 3, 4, 10 }) do
      a, b = after(n, { [A] = { complete = n >= 5 }, [B] = { complete = n >= 5 } })
      assert.is_nil(a, n)
      assert.is_nil(b, n)
    end
    -- C (4 pouches) after A: waits; with 3 (A short too) nothing is served ahead of it
    local s = snapshot({ [A] = { complete = true }, [C] = { complete = true } }, { [POUCH] = 7 })
    assert.same({ A }, ns.Adapter.sharedOf(s, C, 2).after)
    s = snapshot({ [A] = { complete = false }, [C] = { complete = false } }, { [POUCH] = 3 })
    assert.is_nil(ns.Adapter.sharedOf(s, C, 2).after)
  end)

  it("10 in the bags: both turn in", function()
    local s = snapshot(bothDone(), { [POUCH] = 10 })
    assert.is_true(s.log[A].complete)
    assert.is_true(s.log[B].complete)
    assert.equal(10, ns.Adapter.sharedOf(s, B, 1).have)
  end)

  it("one quest needing the item: as the client has it", function()
    local s = snapshot({ [A] = { complete = true } }, { [POUCH] = 2 })
    assert.same({ complete = true }, s.log[A])
    assert.is_nil(ns.Adapter.sharedOf(s, A, 1))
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

  it("fewer than the first quest needs: each gets what is left", function()
    local s = snapshot({ [A] = { complete = false }, [B] = { complete = false } }, { [POUCH] = 3 })
    assert.same({ have = 3, need = 5, finished = false }, s.log[A].objectives[1])
    assert.same({ have = 0, need = 5, finished = false }, s.log[B].objectives[1])
  end)

  it("the plan's order: the quest it hands in first is served first", function()
    ns.Adapter.useShareOrder(function() return { [B] = { at = 1 }, [A] = { at = 2 } } end)
    local s = snapshot(bothDone(), { [POUCH] = 7 })
    assert.is_true(s.log[B].complete)
    assert.is_false(s.log[A].complete)
    assert.same({ have = 2, need = 5, finished = false }, s.log[A].objectives[1])
  end)

  it("a quest the plan collects the item for goes after one it only hands in", function()
    -- the plan made with A served and B short: B's pouches, B's turn-in, then A's turn-in
    ns.Adapter.useShareOrder(function()
      return { [B] = { at = 2, collects = { [1] = true } }, [A] = { at = 3 } }
    end)
    local s = snapshot(bothDone(), { [POUCH] = 7 })
    assert.is_true(s.log[A].complete)
    assert.is_false(s.log[B].complete)
    -- a quest the plan does not hold comes last
    ns.Adapter.useShareOrder(function() return { [B] = { at = 9 } } end)
    s = snapshot(bothDone(), { [POUCH] = 7 })
    assert.is_true(s.log[B].complete)
    assert.is_false(s.log[A].complete)
  end)

  it("reads the plan's order only when an item is shared, once", function()
    local reads = 0
    ns.Adapter.useShareOrder(function() reads = reads + 1 end)
    snapshot({ [A] = { complete = true } }, { [POUCH] = 7 })
    snapshot(bothDone(), nil)
    assert.equal(0, reads)
    snapshot({ [A] = { complete = true }, [B] = { complete = true }, [C] = { complete = true } }, { [POUCH] = 20 })
    assert.equal(1, reads)
  end)

  it("a short quest the client shows complete keeps its other objectives done", function()
    -- C (a kill, then 4 pouches) after A: 7 - 5 = 2 of 4
    local s = snapshot({ [A] = { complete = true }, [C] = { complete = true } }, { [POUCH] = 7 })
    assert.is_false(s.log[C].complete)
    assert.same({ finished = true }, s.log[C].objectives[1])
    assert.same({ have = 2, need = 4, finished = false }, s.log[C].objectives[2])
    assert.equal(9, ns.Adapter.sharedOf(s, C, 2).need)
  end)

  it("the client's count when the data has none; neither: as the client has it", function()
    local data = { quests = {}, npcs = {}, zones = {} }
    patch(data)
    data.quests[B] = row("Slake That Thirst", 3602, POUCH, nil)
    db = ns.DB.new(data)
    local log = bothDone()
    log[B].objectives = { [1] = { have = 6, need = 6, finished = true } }
    local s = snapshot(log, { [POUCH] = 8 })
    assert.is_true(s.log[A].complete)
    assert.same({ have = 3, need = 6, finished = false }, s.log[B].objectives[1])
    assert.equal(11, ns.Adapter.sharedOf(s, B, 1).need)
    s = snapshot(bothDone(), { [POUCH] = 8 })
    assert.same({ complete = true }, s.log[B])
  end)

  it("leaves the client's entries as they were (a copy is changed)", function()
    local log = bothDone()
    local entryB = log[B]
    snapshot(log, { [POUCH] = 7 })
    assert.same({ complete = true }, entryB)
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
      { itemCount = ns.Adapter.itemCount, position = opts.position })
    ns.Advisor.compute()
    return ns.Advisor.last.state
  end

  -- The actions of A and B in `steps`, in order: "A:turnin B:objective ...".
  local function seq(steps)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == A or a[1] == B then out[#out + 1] = (a[1] == A and "A:" or "B:") .. a[2] end
      end
    end
    return table.concat(out, " ")
  end

  -- The actions of quest id in `steps`, in order: { "turnin", "objective", ... }.
  local function kindsOf(steps, id)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id then out[#out + 1] = a[2] end
      end
    end
    return out
  end

  local function routeOf(state, improve)
    local db = ns.Advisor.db
    return ns.Route.forZone(db, state, 1439, ns.Candidates.build(db, state), { improve = improve })
  end

  it("7 in the bags: one turn-in, and the other quest's pouches before its turn-in", function()
    local state = load(7)
    for _, improve in ipairs({ false, true }) do
      local steps = routeOf(state, improve)
      assert.same({ "turnin" }, kindsOf(steps, A))
      assert.same({ "objective", "turnin" }, kindsOf(steps, B))
    end
    -- the plan the guide and the book follow
    local plan = ns.Advisor.plan(1439)
    assert.same({ "turnin" }, kindsOf(plan.steps, A))
    assert.same({ "objective", "turnin" }, kindsOf(plan.steps, B))
    assert.same({}, env.errors)
  end)

  -- 1.1.0 final re-review: standing at the pouches the route sent the player to collect B's share
  -- first, though with 7 in the bags the server counts B 5/5 and none drop for it
  it("7 in the bags, standing at the pouches: A's turn-in before B's pouches", function()
    local function at() return 0.61, 0.60 end
    local state = load(7, nil, { position = at, chardb = { settings = { guide = true } } })
    for _, improve in ipairs({ false, true }) do
      assert.equal("A:turnin B:objective B:turnin", seq(routeOf(state, improve)))
    end
    assert.equal("A:turnin B:objective B:turnin", seq(ns.Advisor.plan(1439).steps))
    -- 3 in the bags: both short, the pouches drop, no wait
    state = load(3, { [A] = { complete = false }, [B] = { complete = false } }, { position = at })
    assert.equal("A:objective B:objective A:turnin B:turnin", seq(routeOf(state, true)))
    assert.same({}, env.errors)
  end)

  it("a plan made while both collect is made again once the bags hold one quest's need", function()
    local log = { [A] = { complete = false }, [B] = { complete = false } }
    load(3, nil, { position = function() return 0.61, 0.60 end, chardb = { settings = { guide = true } } })
    ns.Advisor.api.logEntries = function() return log end
    ns.Advisor.compute()
    assert.equal("A:objective B:objective A:turnin B:turnin", seq(ns.Advisor.plan(1439).steps))
    -- the pouches drop at the camp: 7, both 5/5 on the server
    fake.itemCounts[POUCH], log = 7, bothDone()
    ns.Advisor.compute()
    local plan = ns.Advisor.plan(1439)
    assert.equal("A:turnin B:objective B:turnin", seq(plan.steps))
    -- and it holds
    ns.Advisor.compute()
    assert.equal(plan, ns.Advisor.plan(1439))
    assert.same({}, env.errors)
  end)

  it("10 in the bags: both turn in, nothing to collect", function()
    local state = load(10)
    local steps = routeOf(state, true)
    assert.same({ "turnin" }, kindsOf(steps, A))
    assert.same({ "turnin" }, kindsOf(steps, B))
  end)

  it("the plan's order holds from one result to the next", function()
    load(7, nil, { chardb = { settings = { guide = true } } })
    local plan = ns.Advisor.routePlan()
    assert.equal(1439, plan.mapID)
    local order = ns.Plan.shareOrder()
    assert.is_number(order[A].at)
    assert.is_nil(order[A].collects)
    assert.is_true(order[B].collects[1])
    for _ = 1, 2 do
      ns.Advisor.compute()
      assert.equal(plan, ns.Advisor.routePlan())
      assert.is_true(ns.Advisor.last.state.log[A].complete)
      assert.is_false(ns.Advisor.last.state.log[B].complete)
    end
    assert.same({}, env.errors)
  end)

  it("the Turn-in route lists only the quest the bags cover", function()
    local function stops(state)
      local plan = ns.Journey.plan(ns.Advisor.db, state)
      local ids = {}
      for _, step in ipairs(plan and plan.steps or {}) do
        for _, id in ipairs(step.quests or {}) do ids[#ids + 1] = id end
      end
      table.sort(ids)
      return ids
    end
    assert.same({ A }, stops(load(7)))
    assert.same({ A, B }, stops(load(10)))
    -- the turn-in entry still offers it
    assert.is_true(ns.UI.Journey.available(ns.Advisor.last.state, ns.Advisor.db))
  end)

  it("the objective line, the compass's words and the book's step show the shared count", function()
    local state = load(7)
    local task = { actions = { { B, "objective", 1 } }, objectiveIndex = 1 }
    local m = ns.UI.TaskBox.model(task, ns.Advisor.db, state, ns.UI.QuestInfo.liveObjectives, ns.Util.name)
    assert.equal("Collect Water Pouch 7/10 (2 quests)", m.lines[1].text)
    assert.is_nil(m.lines[1].progress) -- the count is in the line
    -- the compass reads the box's words (Model.boxWords), and so does the book's "Your route"
    assert.equal("Collect Water Pouch 7/10 (2 quests)", (ns.UI.Model.boxWords(task.actions, state, ns.Advisor.db)))
    local route = ns.UI.Model.yourRoute(ns.Advisor.plan(1439), state, ns.Advisor.db, 10)
    local titles = {}
    for _, step in ipairs(route.steps) do titles[#titles + 1] = step.title end
    assert.is_truthy(table.concat(titles, "|"):find("Collect Water Pouch 7/10 (2 quests)", 1, true))
    -- A, served, has no objective line left
    local mA = ns.UI.TaskBox.model({ actions = { { A, "objective", 1 } } }, ns.Advisor.db, state, nil, ns.Util.name)
    assert.is_nil(mA)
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

  it("the live check: the client's complete flag does not end the short quest's objective; 10 pouches do", function()
    load(7)
    env.C_QuestLog = {
      IsComplete = function() return true end,
      IsQuestFlaggedCompleted = function() return false end,
      GetLogIndexForQuestID = function() return 1 end,
      GetQuestObjectives = function()
        return { { text = "Water Pouch: 5/5", type = "item", numFulfilled = 5, numRequired = 5, finished = true } }
      end,
    }
    assert.is_false(ns.Advisor.liveActionDone(B, "objective", 1))
    assert.is_false(ns.Advisor.liveActionDone(B, "objective"))
    assert.is_true(ns.Advisor.liveActionDone(A, "objective", 1))
    fake.itemCounts[POUCH] = 10
    assert.is_true(ns.Advisor.liveActionDone(B, "objective", 1))
    assert.is_true(ns.Advisor.liveActionDone(B, "objective"))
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
-- The owner's case on the shipped data: Slake That Thirst (379) and Water Pouch Bounty (1707), 5
-- Wastewander Water Pouches (8483) each, both turned in at Gadgetzan (Tanaris, 1446) at 52.5, 28.5.
---------------------------------------------------------------------------
;(H.haveData() and describe or pending)("Shared items on the shipped data: Tanaris's Water Pouches", function()
  local TANARIS, SLAKE, BOUNTY, WATER = 1446, 379, 1707, 8483
  local ns, db

  setup(function()
    ns = addon.load({ "Core/Locale.lua", "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua",
      "Engine/XP.lua", "Engine/Geo.lua", "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua",
      "Engine/Travel.lua", "Engine/Candidates.lua", "Engine/ZoneScore.lua", "Engine/Sections.lua",
      "Engine/Dungeons.lua", "Engine/Route.lua", "Engine/RouteImprove.lua", "Engine/Engine.lua",
      "Core/Util.lua", "Core/Init.lua", "Core/Settings.lua", "Core/Adapter.lua" })
    ns.db = { settings = {}, recorder = { xp = {} } }
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  -- level 42 at Gadgetzan unless at = { x, y } (0-1), level
  local function state(pouches, at, level)
    local complete = pouches >= 5
    local log = { [SLAKE] = { complete = complete }, [BOUNTY] = { complete = complete } }
    local api = fakeApi(log, { [WATER] = pouches }, {
      faction = function() return "Horde" end, race = function() return 2 end,
      class = function() return "WARRIOR", 1 end, level = function() return level or 42 end,
      mapID = function() return TANARIS end,
      position = function() return (at or {})[1] or 0.525, (at or {})[2] or 0.285 end,
      completed = function() return { 243 } end,
    })
    return ns.Adapter.snapshot(api, ns.db, { ignored = {} }, db)
  end

  -- The two quests' actions in `steps`, in order: "379:turnin 1707:objective ...".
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

  -- The Wastewander camp, where 1707's pouches drop (its objective point, 58.6, 36.7)
  local CAMP = { 0.586, 0.367 }

  local function kinds(steps, id)
    local out = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id then out[#out + 1] = a[2] end
      end
    end
    return table.concat(out, ",")
  end

  it("7 pouches: one turn-in at Gadgetzan, 3 more pouches for the other first", function()
    local s = state(7)
    local steps = ns.Route.forZone(db, s, TANARIS, ns.Candidates.build(db, s), { improve = true })
    assert.equal("turnin", kinds(steps, SLAKE))
    assert.equal("objective,turnin", kinds(steps, BOUNTY))
    assert.same({ have = 2, need = 5, finished = false }, s.log[BOUNTY].objectives[1])
  end)

  it("10 pouches: both turn in", function()
    local s = state(10)
    local steps = ns.Route.forZone(db, s, TANARIS, ns.Candidates.build(db, s), { improve = true })
    assert.equal("turnin", kinds(steps, SLAKE))
    assert.equal("turnin", kinds(steps, BOUNTY))
    assert.equal("379:turnin 1707:turnin", seq(route(state(10, CAMP), { improve = true })))
  end)

  -- 1.1.0 final re-review: from the camp both routes went 1707:objective, 379:turnin, 1707:turnin;
  -- with 7 pouches the server counts both 5/5, so no pouch drops until 379 is handed in
  it("7 pouches at the Wastewander camp: 379's turn-in before 1707's pouches", function()
    local s = state(7, CAMP)
    assert.same({ SLAKE }, s.log[BOUNTY].shared[1].after)
    assert.equal("379:turnin 1707:objective 1707:turnin", seq(route(s, { improve = false })))
    local optimized = route(s, {})
    assert.equal("379:turnin 1707:objective 1707:turnin", seq(optimized))
    -- the optimizer in slices (in game) keeps the order too: the same route as at once
    local _, job = route(s, { sliced = true })
    while not job.run() do end
    assert.equal(signature(optimized), signature(job.result))
  end)

  -- at 44, where 379 (level 46) is no longer orange: both are collected for
  it("3 pouches at the camp: both quests short, the pouches drop for both, no wait", function()
    local s = state(3, CAMP, 44)
    assert.is_nil(s.log[SLAKE].shared[1].after)
    assert.is_nil(s.log[BOUNTY].shared[1].after)
    for _, improve in ipairs({ false, true }) do
      local steps = route(s, { improve = improve })
      assert.equal("objective,turnin", kinds(steps, SLAKE))
      assert.equal("objective,turnin", kinds(steps, BOUNTY))
    end
  end)
end)
