-- 1.1.0 Task 3: the estimate line on the zone cards and the dungeon card (spec
-- docs/superpowers/specs/2026-12-03-110-zone-estimates-design.md). ns.Estimate is a fake that
-- follows plan Contract E: Estimate.zone(db, state, mapID, candidates, opts) and
-- Estimate.dungeon(db, state, dungeonKey) return seconds, xp, level, frac, or nil.
local ui = require("spec.helpers.ui")

describe("the estimate line on the cards", function()
  local calls
  local function fakeEstimate(ns, zoneResult, dungeonResult)
    calls = { zone = {}, dungeon = {} }
    ns.Estimate = {
      zone = function(...)
        calls.zone[#calls.zone + 1] = { n = select("#", ...), ... }
        if type(zoneResult) == "function" then return zoneResult(...) end
        return unpack(zoneResult or {})
      end,
      dungeon = function(...)
        calls.dungeon[#calls.dungeon + 1] = { n = select("#", ...), ... }
        return unpack(dungeonResult or {})
      end,
    }
  end

  local function left(ns)
    local last = ns.Advisor.last
    return ns.UI.Model.left(last.rec, last.state, ns.Advisor.db, {})
  end

  local function cardFor(fake, name)
    return fake.find(function(w) return w.kind == "Button" and w.laCard and w.laCard.nameText.text == name end)
  end

  it("an hour or more reads ~H h M min, and the level and percent follow", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, { 4800, 9000, 44, 0.35 }, { 3000, 1800, 31, 0.6 })
    local m = left(ns)
    assert.equal("~1 h 20 min · level 44 (35%) at the end", m.zones[1].estimate)
    assert.equal("~50 min · level 31 (60%) at the end", m.dungeon.estimate)
  end)

  it("rounds to the minute and never shows ~0 min", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, { 3629, 1, 20, 0.999 }, { 10, 1, 20, 0 })
    local m = left(ns)
    assert.equal("~1 h 0 min · level 20 (99%) at the end", m.zones[1].estimate)
    assert.equal("~1 min · level 20 (0%) at the end", m.dungeon.estimate)
  end)

  it("asks Contract E's questions with the db, the state, the candidates and the speed", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, { 600, 1, 19, 0.1 }, { 600, 1, 19, 0.1 })
    local m = left(ns)
    assert.equal(#m.zones, #calls.zone)
    local c = calls.zone[1]
    assert.equal(ns.Advisor.db, c[1])
    assert.equal(ns.Advisor.last.state, c[2])
    assert.equal(m.zones[1].mapID, c[3])
    assert.is_table(c[4])
    assert.is_table(c[5])
    -- the dungeon's quest XP is the card's (1.1.0 Task 4: the player's quests there)
    local d = calls.dungeon[1]
    assert.same({ ns.Advisor.db, ns.Advisor.last.state, "WC", ns.Advisor.last.rec.dungeon.xp }, { d[1], d[2], d[3], d[4] })
    assert.equal(1800, d[4])
  end)

  it("no line when the estimate is nil", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, {}, {})
    local m = left(ns)
    assert.is_nil(m.zones[1].estimate)
    assert.is_nil(m.dungeon.estimate)
  end)

  it("no line, and no error, without ns.Estimate (a /reload-only update)", function()
    local ns = ui.load({ state = "S18" })
    ns.Estimate = nil
    local m = left(ns)
    assert.is_nil(m.zones[1].estimate)
    assert.is_nil(m.dungeon.estimate)
  end)

  it("an Estimate that errors leaves the cards without a line", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, function() error("boom") end, {})
    ns.Estimate.dungeon = function() error("boom") end
    local m = left(ns)
    assert.is_nil(m.zones[1].estimate)
    assert.is_nil(m.dungeon.estimate)
  end)

  it("is computed once per recommendation, not per call", function()
    local ns = ui.load({ state = "S18" })
    fakeEstimate(ns, { 600, 1, 19, 0.1 }, { 600, 1, 19, 0.1 })
    left(ns)
    local zones, dungeons = #calls.zone, #calls.dungeon
    assert.is_true(zones > 0 and dungeons == 1)
    left(ns); left(ns)
    assert.equal(zones, #calls.zone)
    assert.equal(dungeons, #calls.dungeon)
    -- a new recommendation is estimated again
    local last = ns.Advisor.last
    local rec2 = { zones = last.rec.zones, dungeon = last.rec.dungeon, sections = last.rec.sections }
    ns.UI.Model.left(rec2, last.state, ns.Advisor.db, {})
    assert.equal(zones * 2, #calls.zone)
    assert.equal(dungeons * 2, #calls.dungeon)
  end)

  it("the cards show the line, hide it when there is none, and explain it in the tooltip", function()
    local ns, env, fake = ui.load({ state = "S18" })
    fakeEstimate(ns, { 4800, 9000, 44, 0.35 }, { 3000, 1800, 31, 0.6 })
    ns.UI.open()
    local zone, dungeon = cardFor(fake, "Darkshore"), cardFor(fake, "Wailing Caverns")
    assert.equal("~1 h 20 min · level 44 (35%) at the end", zone.laCard.estimateText.text)
    assert.is_true(fake.visible(zone.laCard.estimateText))
    assert.equal("~50 min · level 31 (60%) at the end", dungeon.laCard.estimateText.text)
    fake.enter(zone)
    local lines = {}
    for i, l in ipairs(fake.tooltip.lines) do lines[i] = l[1] end
    fake.leave(zone)
    assert.equal("Opens this zone's page with your route and its quests.", lines[1])
    assert.is_truthy(lines[2] and lines[2]:find("30 s", 1, true))
    fake.enter(dungeon)
    local dl = fake.tooltip.lines[2][1]
    fake.leave(dungeon)
    assert.is_truthy(dl:find("group", 1, true))

    -- no estimate: the line is empty and the tooltip is the click hint alone
    fakeEstimate(ns, {}, {})
    local rec = ns.Advisor.last.rec
    ns.Advisor.last.rec = { zones = rec.zones, dungeon = rec.dungeon, sections = rec.sections }
    ns.UI.refresh()
    assert.equal("", zone.laCard.estimateText.text)
    fake.enter(zone)
    assert.equal(1, #fake.tooltip.lines)
    fake.leave(zone)
    assert.same({}, env.errors)
  end)
end)

-- 1.1.0 Task 4: the lines from the real Engine/Estimate.lua. The guide's zone (S18's Darkshore,
-- the route's plan) replays its plan's open steps; every other zone its greedy route at once, then
-- the optimizer's order once the scheduler has run its job (the 1.1.0 ruling: greedy alone
-- overstates by about a quarter), plus the trip there (Journey.legs' seconds) from elsewhere.
describe("the estimate lines from the engine (1.1.0 Task 4)", function()
  local ns, env, fake, zone

  -- The book open on its main page, then E.zone seen: each call's mapID and opts; the first call
  -- for a zone answers 2 h, any later one 30 min.
  local function load()
    ns, env, fake = ui.load({ state = "S18" })
    fake.flush()
    ns.UI.open()
    fake.flush()
    local seen = {}
    zone = ui.spy(ns.Estimate, "zone", function(_, _, mapID, _, o)
      local again = seen[mapID]
      seen[mapID] = true
      return again and 1800 or 7200, 1000, 19, 0.5
    end)
  end

  local function callsFor(mapID)
    local out = {}
    for _, c in ipairs(zone.calls) do
      if c[3] == mapID then out[#out + 1] = c end
    end
    return out
  end

  local function cardFor(name)
    return fake.find(function(w) return w.kind == "Button" and w.laCard and w.laCard.nameText.text == name end).laCard
  end

  it("the guide's zone replays its plan's open steps; the trip is 0 there", function()
    load()
    local plan = ns.Advisor.routePlan()
    assert.equal(1439, plan.mapID)
    ns.Advisor.compute()
    local c = callsFor(1439)
    assert.equal(1, #c)
    local expected = {}
    for _, step in ipairs(plan.steps) do
      local open = ns.UI.Model.openActions(step, ns.Advisor.last.state, ns.Advisor.db)
      if open[1] then expected[#expected + 1] = { mapID = step.mapID, x = step.x, y = step.y, actions = open } end
    end
    assert.is_true(#expected > 0)
    assert.same(expected, c[1][5].steps)
    assert.equal(0, c[1][5].startSeconds)
    -- the plan's zone has no job of its own here: its plan's optimizer is the guide's
    fake.flush()
    assert.equal(1, #callsFor(1439))
    assert.same({}, env.errors)
  end)

  it("another zone: its greedy route and the trip there at once, the optimizer's order after the scheduler's job", function()
    load()
    local refresh = ui.spy(ns.UI, "refresh")
    ns.Advisor.compute()
    local A = ns.Advisor
    local db, state = A.db, A.last.state
    local c = callsFor(1440) -- Ashenvale: S18 stands in Darkshore
    assert.equal(1, #c)
    local greedy = ns.Route.forZone(db, state, 1440, ns.Engine.candidates(db, state, A.last.rec),
      { dungeonKey = "WC", improve = false })
    assert.same(greedy, c[1][5].steps)
    local _, trip = ns.Journey.legs(db, state, state, greedy[1], ns.TravelMemory.opts(db))
    assert.is_true(trip > 0)
    assert.equal(trip, c[1][5].startSeconds)
    assert.equal("~2 h 0 min · level 19 (50%) at the end", cardFor("Ashenvale").estimateText.text)
    local before = refresh.n
    fake.flush()
    c = callsFor(1440)
    assert.equal(2, #c)
    assert.are_not.equal(c[1][5].steps, c[2][5].steps) -- the optimizer's order
    assert.equal(trip, c[2][5].startSeconds)
    -- drawn again once, after the last job
    assert.equal(before + 1, refresh.n)
    assert.equal("~30 min · level 19 (50%) at the end", cardFor("Ashenvale").estimateText.text)
    assert.same({}, env.errors)
  end)

  it("a newer recommendation drops the older one's jobs", function()
    load()
    ns.Advisor.compute()
    ns.Advisor.compute()
    assert.equal(2, #callsFor(1440))
    fake.flush()
    -- one refine, the newer recommendation's
    assert.equal(3, #callsFor(1440))
    assert.same({}, env.errors)
  end)

  it("in a fight the zones wait; the dungeon's line does not", function()
    load()
    local A = ns.Advisor
    local rec = A.last.rec
    local rec2 = { zones = rec.zones, dungeon = rec.dungeon, sections = rec.sections }
    fake.combat(true)
    local m = ns.UI.Model.left(rec2, A.last.state, A.db, {})
    assert.equal(0, zone.n)
    assert.is_nil(m.zones[2].estimate)
    fake.combat(false)
    m = ns.UI.Model.left(rec2, A.last.state, A.db, {})
    assert.equal("~2 h 0 min · level 19 (50%) at the end", m.zones[2].estimate)
    assert.same({}, env.errors)
  end)
end)

-- 1.1.0 adds three files (Engine/Estimate.lua, Engine/Along.lua, UI/QuestItem.lua): a client that
-- applied the update with a /reload only loads the changed files without them.
describe("1.1.0 applied with a /reload only", function()
  it("the book and the section work without an estimate line, along line or item button, and no error", function()
    local ns, env, fake = ui.withoutFiles({ "Engine/Estimate.lua", "Engine/Along.lua", "UI/QuestItem.lua" }, ui.load,
      { state = "S18" })
    fake.flush()
    assert.is_nil(ns.Estimate)
    assert.is_nil(ns.Along)
    assert.is_nil(ns.UI.QuestItem)
    ns.UI.open()
    fake.flush()
    local m = ns.UI.Model.left(ns.Advisor.last.rec, ns.Advisor.last.state, ns.Advisor.db, {})
    assert.is_true(#m.zones > 0)
    for _, z in ipairs(m.zones) do assert.is_nil(z.estimate) end
    assert.is_nil(m.dungeon.estimate)
    assert.is_true(ns.UI.Section.frame:IsShown()) -- the guide's step
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
    assert.same({}, env.errors)
  end)
end)
