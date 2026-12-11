local ui = require("spec.helpers.ui")

-- 1.8.3: a quest that is never picked up, only handed in with its item ("Locked Away": a key opens
-- a cabinet), counts as a quest of the log whose objective is the item against the bags.
describe("hand-in quests", function()
  local KEY, WOOL = 7001, 7002
  -- field 14 (objective text) nil, giver = turn-in, an item objective
  local function row(name, points, objectives, required)
    return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 2, 3900, 1439, 45.0, 45.0, "Locked Cabinet" },
      { 2, 3900, 1439, 45.0, 45.0, "Locked Cabinet" }, points, nil, { required = required }, nil,
      1000, 1, nil, nil, nil, nil, nil, nil, nil, objectives }
  end
  local function patch(data)
    data.quests[9401] = row("Locked Away", { { 1439, 70.0, 70.0, 1 } }, { { 3, KEY, "Cabinet Key" } }, { { KEY } })
    data.quests[9402] = row("A Donation of Wool", nil, { { 3, WOOL, "Wool Cloth", 60 } }, { { WOOL, 60 } })
    data.handIns = { 9401, 9402 }
  end
  local function load(edit)
    return ui.load({ state = false, chardb = { settings = { guide = false } }, patch = function(data)
      patch(data)
      if edit then edit(data) end
    end })
  end
  local function api(bags, log)
    return {
      faction = function() return "Alliance" end,
      race = function() return 4 end,
      class = function() return "DRUID", 11 end,
      level = function() return 18 end,
      xp = function() return 0 end,
      xpMax = function() return 7300 end,
      mapID = function() return 1439 end,
      position = function() return 0.374, 0.401 end,
      completed = function() return {} end,
      logEntries = function() return log or {} end,
      greyAtOrBelow = function() return nil end,
      itemCount = function(id) return bags[id] or 0 end,
    }
  end
  local function snapshot(ns, bags, log)
    return ns.Adapter.snapshot(api(bags, log), ns.db, ns.chardb, ns.Advisor.db)
  end

  it("without the item the quest is in the log, its item open", function()
    local ns = load()
    local s = snapshot(ns, {})
    assert.same({ complete = false, handIn = true, objectives = { [1] = { have = 0, need = 1, finished = false } } },
      s.log[9401])
    assert.same({ [KEY] = 0, [WOOL] = 0 }, s.handInItems)
  end)

  it("with the item it is complete: ready to hand in", function()
    local ns = load()
    local s = snapshot(ns, { [KEY] = 1 })
    assert.is_true(s.log[9401].complete)
    assert.same({ have = 1, need = 1, finished = true }, s.log[9401].objectives[1])
  end)

  it("one with nowhere to lead joins only when the bags hold its items, by the data's count", function()
    local ns = load()
    assert.is_nil(snapshot(ns, { [WOOL] = 59 }).log[9402])
    local s = snapshot(ns, { [WOOL] = 75 })
    assert.same({ complete = true, handIn = true, objectives = { [1] = { have = 60, need = 60, finished = true } } },
      s.log[9402])
  end)

  it("leaves an item a quest of the log needs to that quest", function()
    local ns = load(function(data)
      data.quests[9403] = { "Keys for Kira", 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 45.0, 45.0 },
        { 1, 3002, 1439, 45.0, 45.0 }, { { 1439, 70.0, 70.0, 1 } }, "Bring keys.", { required = { { KEY, 3 } } }, nil,
        1000, 1, nil, nil, nil, nil, nil, nil, nil, { { 3, KEY, "Cabinet Key", 3 } } }
    end)
    local s = snapshot(ns, { [KEY] = 1 }, { [9403] = { complete = false } })
    assert.is_nil(s.log[9401])
  end)

  it("is not added when done, ignored, out of level or with unreadable bags", function()
    local ns = load()
    ns.chardb.ignored = { [9401] = true }
    assert.is_nil(snapshot(ns, { [KEY] = 1 }).log[9401])
    ns.chardb.ignored = {}
    local a = api({ [KEY] = 1 })
    a.completed = function() return { 9401 } end
    assert.is_nil(ns.Adapter.snapshot(a, ns.db, ns.chardb, ns.Advisor.db).log[9401])
    a = api({ [KEY] = 1 })
    a.level = function() return 5 end
    assert.is_nil(ns.Adapter.snapshot(a, ns.db, ns.chardb, ns.Advisor.db).log[9401])
    a = api({})
    a.itemCount = function() return nil end
    assert.is_nil(ns.Adapter.snapshot(a, ns.db, ns.chardb, ns.Advisor.db).log[9401])
  end)

  it("changes nothing with data that lists none", function()
    local ns = load(function(data) data.handIns = nil end)
    local s = snapshot(ns, { [KEY] = 1 })
    assert.is_nil(s.log[9401])
    assert.is_nil(s.handInItems)
  end)

  it("the route leads to the item and the hand-in, never to a pickup", function()
    local ns = load()
    local s = snapshot(ns, {})
    local steps = ns.Route.forZone(ns.Advisor.db, s, 1439, ns.Candidates.build(ns.Advisor.db, s))
    local kinds = {}
    for _, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == 9401 then kinds[#kinds + 1] = a[2] end
      end
    end
    assert.same({ "objective", "turnin" }, kinds)
  end)

  it("handInsMoved: the bags' count of a waited item changed", function()
    local ns = load()
    local s = snapshot(ns, {})
    local bags = {}
    ns.Adapter.itemCount = function(id) return bags[id] or 0 end
    assert.is_false(ns.Adapter.handInsMoved(s))
    bags[KEY] = 1
    assert.is_true(ns.Adapter.handInsMoved(s))
    assert.is_false(ns.Adapter.handInsMoved(nil))
  end)
end)
