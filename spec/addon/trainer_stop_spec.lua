-- The trainer stop and the Leveling Guide page (1.8.0; the owner, 2026-12-09: the guide leads
-- "korak po korak na autopilot" and "treba uzet u obzir i training skillova i kad to pokupiti").
local ui = require("spec.helpers.ui")

-- The fixture's Darkshore druid (ui.g18: level 18 at 38, 41), last trained at 16, with a druid
-- trainer of the Alliance a few steps away and one of the Horde beside them.
local function due(over)
  local s = ui.g18()
  s.trained = 16
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function trainers(data)
  data.trainers = { format = 1,
    DRUID = "4217\t1\t1439\t38.5\t41.5\tMathrengyl Bearwalker\n3033\t2\t1439\t38.1\t41.1\tTurak Runetotem" }
end

describe("The trainer stop", function()
  local ns, env, fake, Guide

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or due()
    opts.patch = trainers
    ns, env, fake = ui.load(opts)
    Guide = ns.UI.Guide
  end

  it("goes before the route's step while training is due and the trainer is near", function()
    load()
    assert.same({ mapID = 1439, x = 38.5, y = 41.5, kind = "travel",
      label = "Learn your new skills from Mathrengyl Bearwalker",
      travel = { kind = "train", to = 1439, label = "Mathrengyl Bearwalker" } }, Guide.target())
    assert.is_true(Guide.trainStop())
    local wp = fake.waypoints[#fake.waypoints]
    assert.equal(1439, wp.uiMapID)
    assert.near(0.385, wp.x, 1e-9)
    assert.same({}, env.errors)
  end)

  it("the section shows the visit, and the route's own step is the first \"Next:\" card", function()
    load()
    fake.flush()
    local f = env.LevelingAdvisorSection
    assert.is_true(fake.visible(f))
    assert.equal("Visit your class trainer, Mathrengyl Bearwalker", f.title:GetText())
    assert.equal("2", f.nextBadges[1].number:GetText())
    assert.matches("The Blackwood Corrupted", f.next[1]:GetText(), 1, true)
    assert.same({}, env.errors)
  end)

  it("is gone once the character has trained, and the route goes on", function()
    load()
    fake.setState(due({ trained = 18 }))
    local t = Guide.target()
    assert.same({ 4763, "pickup" }, { t.questID, t.kind })
    assert.is_false(Guide.trainStop())
  end)

  it("is not made with the setting off, far from the trainer, or while a Turn-in route runs", function()
    load()
    ns.Settings.set("trainerStops", false)
    assert.equal(4763, Guide.target().questID)
    ns.Settings.set("trainerStops", true)
    assert.equal("travel", Guide.target().kind)
    fake.setState(due({ x = 60, y = 80 }))
    assert.is_false(Guide.trainStop())
    fake.setState(due({ log = { [966] = { complete = true } } }))
    assert.is_true(Guide.trainStop())
    assert.is_true((ns.UI.Journey.start()))
    assert.is_false(Guide.trainStop())
    assert.equal("turnin", Guide.target().kind)
    assert.same({}, env.errors)
  end)

  it("standing at a class trainer of theirs is training at their level; any other trainer is not", function()
    load()
    ns.Advisor.api = { faction = function() return "Alliance" end, class = function() return "DRUID", 11 end,
      level = function() return 18 end, mapID = function() return 1439 end,
      position = function() return 0.385, 0.415 end, parent = function() return nil end }
    ns.chardb.trained = 16
    assert.is_false(ns.Advisor.atTrainer(3033)) -- the Horde's
    assert.is_false(ns.Advisor.atTrainer(1234)) -- a profession trainer
    assert.equal(16, ns.chardb.trained)
    assert.is_true(ns.Advisor.atTrainer(4217))
    assert.equal(18, ns.chardb.trained)
  end)

  it("a trainer whose ID the client hides is known by standing at one", function()
    load()
    local spot = { 0.385, 0.415 }
    ns.Advisor.api = { faction = function() return "Alliance" end, class = function() return "DRUID", 11 end,
      level = function() return 18 end, mapID = function() return 1439 end,
      position = function() return spot[1], spot[2] end, parent = function() return nil end }
    ns.chardb.trained = 16
    spot[1], spot[2] = 0.6, 0.8
    ns.Events.dispatch("TRAINER_SHOW")
    assert.equal(16, ns.chardb.trained)
    spot[1], spot[2] = 0.385, 0.415
    ns.Events.dispatch("TRAINER_SHOW")
    assert.equal(18, ns.chardb.trained)
    assert.same({}, env.errors)
  end)
end)

describe("The snapshot's trained level", function()
  it("a character seen for the first time counts as trained at their level, and it is kept", function()
    local ns = ui.load({ noState = true })
    local api = ns.Adapter.realApi()
    api.level = function() return 23 end
    local chardb = {}
    assert.equal(23, ns.Adapter.snapshot(api, {}, chardb, ns.Advisor.db).trained)
    assert.equal(23, chardb.trained)
    api.level = function() return 25 end
    assert.equal(23, ns.Adapter.snapshot(api, {}, chardb, ns.Advisor.db).trained)
  end)
end)

-- 1.11.0 (the owner, 2026-12-13): the vendor on the way when the bags are full or the gear is worn
describe("The vendor stop", function()
  local ns, env, fake, Guide

  local function full(over)
    local s = ui.g18()
    s.trained, s.bagsFree, s.durability = 18, 2, 1
    for k, v in pairs(over or {}) do s[k] = v end
    return s
  end

  local function load(state)
    ns, env, fake = ui.load({ state = state or full(), patch = function(data)
      data.vendors = { format = 1, [1439] = "4200\t1\t1\t38.5\t41.5\tShaldyn\n4201\t2\t1\t38.1\t41.1\tHorde Smith" }
    end })
    Guide = ns.UI.Guide
  end

  it("goes before the route's step while the bags are nearly full and a vendor is near", function()
    load()
    assert.same({ mapID = 1439, x = 38.5, y = 41.5, kind = "travel", label = "Sell what you do not need to Shaldyn",
      travel = { kind = "vendor", to = 1439, label = "Shaldyn", need = "sell" } }, Guide.target())
    assert.is_true(Guide.trainStop())
    fake.flush()
    local f = env.LevelingAdvisorSection
    assert.equal("Visit Shaldyn", f.title:GetText())
    assert.same({}, env.errors)
  end)

  it("says what for: a repair, or both", function()
    load(full({ bagsFree = 20, durability = 0.2 }))
    assert.equal("Repair your gear at Shaldyn", Guide.target().label)
    fake.setState(full({ durability = 0.2 }))
    assert.equal("Sell and repair at Shaldyn", Guide.target().label)
  end)

  it("is gone with room in the bags, at a vendor's window, with the setting off, and far from one", function()
    load()
    fake.setState(full({ bagsFree = 12 }))
    assert.equal(4763, Guide.target().questID)
    fake.setState(full())
    assert.is_true(ns.Advisor.atVendor(false))
    assert.equal("sell", ns.chardb.vendorSeen)
    fake.setState(full({ vendorSeen = "sell" }))
    assert.equal(4763, Guide.target().questID)
    fake.setState(full())
    ns.Settings.set("vendorStops", false)
    assert.equal(4763, Guide.target().questID)
    ns.Settings.set("vendorStops", true)
    assert.equal("travel", Guide.target().kind)
    fake.setState(full({ x = 60, y = 80 }))
    assert.is_false(Guide.trainStop())
    assert.same({}, env.errors)
  end)
end)

describe("The Leveling Guide page", function()
  local ns, env, fake

  local function load(state)
    ns, env, fake = ui.load({ state = state or due(), patch = trainers })
  end

  it("an \"Ahead\" line names the zone and the level reached, or what an errand is for", function()
    load()
    local line = ns.UI.GuideView.aheadLine
    assert.equal("1. Darkshore — to level 21", line(1, { level = 21, turnins = 9, pickups = 9 }, "Darkshore"))
    assert.equal("2. Darnassus — hand in 3 quests", line(2, { errand = true, level = 21, turnins = 3, pickups = 1 }, "Darnassus"))
    assert.equal("3. Auberdine — hand in 1 quest", line(3, { errand = true, level = 21, turnins = 1, pickups = 0 }, "Auberdine"))
    assert.equal("4. Stormwind — pick up 2 quests", line(4, { errand = true, level = 21, turnins = 0, pickups = 2 }, "Stormwind"))
    -- a dungeon of the optimised route (1.11.0): its own name, not the zone of its entrance
    assert.equal("5. Blackfathom Deeps — dungeon run, around level 27",
      line(5, { dungeon = "BFD", name = "Blackfathom Deeps", level = 27 }, "Ashenvale"))
  end)

  it("\"Training\" says what waits and where, or when the next skills come", function()
    load()
    local text, trainer = ns.UI.GuideView.trainingText(ns.Advisor.db, ns.Advisor.last.state)
    assert.equal("New skills wait since level 18. Nearest trainer: Mathrengyl Bearwalker, Darkshore.", text)
    assert.equal(4217, trainer.id)
    local s = due({ trained = 18 })
    assert.equal("Nothing to learn right now. New skills come at level 20.", (ns.UI.GuideView.trainingText(ns.Advisor.db, s)))
    s.level, s.trained = 19, 18
    assert.equal("Nothing to learn right now. New skills come at level 20.", (ns.UI.GuideView.trainingText(ns.Advisor.db, s)))
    s.level, s.trained = 60, 60
    assert.equal("Nothing to learn right now.", (ns.UI.GuideView.trainingText(ns.Advisor.db, s)))
    s.classFile = "MAGE" -- no trainer in the data
    assert.is_nil(ns.UI.GuideView.trainingText(ns.Advisor.db, s))
  end)

  it("opens from the main page's button and works the zones ahead out a round at a time", function()
    load()
    ns.UI.open()
    local computes = ui.spy(ns.Forecast, "round")
    ns.UI.GuideView.open()
    assert.equal("guide", ns.UI.current().kind)
    assert.equal(0, computes.n) -- nothing in the frame the page opens in
    local zones, done = ns.Ahead.zones()
    assert.same({}, zones)
    assert.is_false(done)
    for _ = 1, 20 do fake.flush() end
    zones, done = ns.Ahead.zones()
    assert.is_true(done)
    assert.is_true(#zones >= 1 and #zones <= 5)
    assert.equal(1439, zones[1].mapID)
    local n = computes.n
    ns.UI.refresh()
    for _ = 1, 3 do fake.flush() end
    assert.equal(n, computes.n) -- kept for the same state
    ns.UI.back()
    assert.equal("main", ns.UI.current().kind)
    assert.same({}, env.errors)
  end)

  it("no round is played in a fight", function()
    load()
    ns.UI.open()
    fake.combat(true)
    local computes = ui.spy(ns.Forecast, "round")
    ns.Ahead.zones()
    for _ = 1, 3 do fake.flush() end
    assert.equal(0, computes.n)
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    for _ = 1, 20 do fake.flush() end
    assert.is_true(computes.n > 0)
    assert.is_true(select(2, ns.Ahead.zones()))
    assert.same({}, env.errors)
  end)
end)
