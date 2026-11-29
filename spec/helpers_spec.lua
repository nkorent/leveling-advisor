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
end)
