-- The engine spec helpers (spec/helpers/engine.lua): what the specs build their checks on.
local E = require("spec.helpers.engine")

describe("spec helpers", function()
  it("with() shallow-copies and overrides without mutating base", function()
    local base = { a = 1, nested = { x = 1 } }
    local s = E.with(base, { a = 2, nested = { y = 2 } })
    assert.equals(2, s.a)
    assert.equals(1, base.a)
    assert.is_nil(s.nested.x)
    assert.equals(2, s.nested.y)
  end)

  it("stepOf() returns the first step containing the action", function()
    local steps = {
      { actions = { { 1, "pickup" } } },
      { actions = { { 2, "pickup" }, { 1, "turnin" } } },
      { actions = { { 1, "turnin" } } },
    }
    assert.equals(2, E.stepOf(steps, 1, "turnin"))
    assert.equals(1, E.stepOf(steps, 1, "pickup"))
    assert.is_nil(E.stepOf(steps, 9, "pickup"))
  end)

  it("ids(), keys(), find(), pickupIDs() read named fields", function()
    local sections = { { key = "here", rows = { { questID = 5 }, { questID = 7 } } }, { key = "next", rows = {} } }
    assert.same({5, 7}, E.ids(sections[1]))
    assert.same({"here", "next"}, E.keys(sections))
    assert.equals(sections[2], E.find(sections, "next"))
    assert.is_nil(E.find(sections, "nope"))
    assert.same({3, 4}, E.pickupIDs({ pickups = { { questID = 3 }, { questID = 4 } } }))
  end)

  it("candidateFor() and pickupFor() return the first match, or nil", function()
    local a, b = { quest = { id = 1 } }, { quest = { id = 1 } }
    assert.equals(a, E.candidateFor({ { quest = { id = 2 } }, a, b }, 1))
    assert.is_nil(E.candidateFor({ a }, 3))
    local p = { questID = 4 }
    assert.equals(p, E.pickupFor({ pickups = { { questID = 3 }, p, { questID = 4 } } }, 4))
    assert.is_nil(E.pickupFor({ pickups = {} }, 4))
  end)

  it("dbWith() edits a fresh copy of the whole fixture data", function()
    local ns = E.load()
    local d = E.dbWith(ns, function(data)
      data.quests[4763][6] = 30
      data.zones[1440].name = "Changed"
    end)
    assert.equals(30, d:quest(4763).level)
    assert.equals("Changed", d:zone(1440).name)
    -- the next copy starts from the fixture again
    local fresh = E.dbWith(ns, function() end)
    assert.equals(18, fresh:quest(4763).level)
    assert.equals("Ashenvale", fresh:zone(1440).name)
  end)

  it("copyRec() copies one level: a changed field leaves the original alone", function()
    local r = { 1, 2, { 3 } }
    local c = E.copyRec(r)
    c[1] = 9
    assert.same({ 1, 2, { 3 } }, r)
    assert.equals(r[3], c[3])
  end)

  it("busiestZone() is the zone with the most quests, the first on a tie", function()
    local db = {
      zoneIDs = function() return { 10, 20, 30 } end,
      questsInZone = function(_, id) return ({ [10] = { 1 }, [20] = { 1, 2 }, [30] = { 3, 4 } })[id] end,
    }
    assert.equals(20, E.busiestZone(db))
  end)

  it("rng() repeats its numbers for a seed, all in [0, 1)", function()
    local a, b, c = E.rng(777), E.rng(777), E.rng(778)
    local sa, sc = {}, {}
    for i = 1, 50 do
      sa[i] = a()
      sc[i] = c()
      assert.equals(sa[i], b())
      assert.is_true(sa[i] >= 0 and sa[i] < 1)
    end
    assert.are_not.same(sa, sc)
  end)

  it("haveData() is true only when every file of DATA_FILES exists; loadData(ns) runs them into ns", function()
    local present = true
    for _, f in ipairs(E.DATA_FILES) do
      if not E.exists("LevelingAdvisor/Data/" .. f .. ".lua") then present = false end
    end
    assert.equals(present, E.haveData())
    if present then
      local ns = E.load()
      assert.equals(ns, E.loadData(ns))
      assert.is_table(ns.Data)
      assert.is_table(ns.Data.quests)
    end
  end)
end)

describe("spec helpers for the UI specs", function()
  local ui = require("spec.helpers.ui")

  it("g18() adds to the log and to the completed quests of S18 without touching the next call", function()
    local s = ui.g18({ [9201] = { complete = false } }, { [7003] = true })
    assert.same({ complete = false }, s.log[966])
    assert.same({ complete = false }, s.log[9201])
    assert.is_true(s.completed[4730] and s.completed[5061] and s.completed[7003])
    local again = ui.g18()
    assert.is_nil(again.log[9201])
    assert.is_nil(again.completed[7003])
  end)

  it("withDone() completes the ids in the log and overrides state fields", function()
    local s = ui.withDone(ui.FOUR, { mapID = 9999 })
    for _, id in ipairs(ui.FOUR) do assert.is_true(s.log[id].complete) end
    assert.is_true(s.completed[4762])
    assert.equal(9999, s.mapID)
    assert.same({}, ui.withDone({}).log)
  end)

  it("vector() reads back with GetXY()", function()
    assert.same({ 0.25, 0.5 }, { ui.vector(0.25, 0.5):GetXY() })
  end)

  it("said() looks for a substring and saidExactly() for a whole line", function()
    local out = { "Turn-in journey: 3 stops", "Usage: /advisor [x]" }
    assert.is_true(ui.said(out, "3 stops"))
    assert.is_true(ui.said(out, "[x]")) -- plain text, not a pattern
    assert.is_false(ui.said(out, "4 stops"))
    assert.is_true(ui.saidExactly(out, "Turn-in journey: 3 stops"))
    assert.is_false(ui.saidExactly(out, "3 stops"))
  end)

  it("labels() and button() read the menu the fake opened", function()
    local fake = { menu = { buttons = { { label = "A" }, { label = "B" } } } }
    assert.same({ "A", "B" }, ui.labels(fake))
    assert.equal(fake.menu.buttons[2], ui.button(fake, "B"))
    assert.is_nil(ui.button(fake, "C"))
  end)

  describe("walk_graph_fake (the stand-in for Engine/WalkGraph.lua)", function()
    local fake = require("spec.helpers.walk_graph_fake")
    local g = fake({
      [0] = {
        nodes = { { 0, 0, 0, 0, 10, true }, { 100, 0, 0, 1, 20 }, { 100, 100, 1, 2, 30 } },
        edges = {
          { 1, 2, 1.0 },
          { 2, 3, 1.6, bends = { { 150, 0 }, { 150, 100 } } },
          { 3, 1, 1.2 },
        },
      },
      [1] = { nodes = { { 5, 5, 0, 0, 0 } }, edges = {} },
    })

    -- the edges of id: { to, yards, factor, bendFirst, bendCount }, read to the end first
    local function edgesOf(id)
      local out = {}
      for to, yards, factor, first, count in g:edges(id) do out[#out + 1] = { to, yards, factor, first, count } end
      return out
    end

    it("numbers nodes by index", function()
      assert.same({ 100, 0, 0, 1, 20, false }, { g:node(2) })
      assert.same({ 0, 0, 0, 0, 10, true }, { g:node(1) })
      assert.same({ 5, 5, 0, 0, 0, false }, { g:node(4) })
    end)

    it("gives directed edges with their bends and yards", function()
      local e = edgesOf(2)
      assert.equals(1, #e)
      assert.equals(3, e[1][1])
      assert.near(200, e[1][2], 1e-9)
      assert.near(1.6, e[1][3], 1e-9)
      assert.same({ 150, 0 }, { g:bend(e[1][4]) })
      assert.same({ 150, 100 }, { g:bend(e[1][4] + 1) })
      assert.equals(2, e[1][5])
      assert.equals(0, #edgesOf(4))
      assert.equals(1, edgesOf(3)[1][1])
    end)

    it("finds nodes near a point on its map only", function()
      local out = {}
      assert.equals(2, g:nodesNear(0, 10, 0, 100, out))
      assert.same({ 1, 2 }, { out[1], out[2] })
      assert.equals(1, g:nodesNear(1, 0, 0, 10, out))
      assert.equals(4, out[1])
    end)
  end)
end)
