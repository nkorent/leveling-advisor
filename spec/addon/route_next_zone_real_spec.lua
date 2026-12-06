-- 0.9.0 Task 3 on the shipped data: a level 43 Orc Warrior who has done every Riverglades (2548)
-- quest. Riverglades has no continent: its one way out is the boat to Tanaris (80.6, 54.6). The
-- next zone is Stranglethorn Vale (1434), and the guide's route there starts with the Turn-in
-- route's legs (Journey.legs): the boat to Tanaris, then the boat from Ratchet; with the
-- Hearthstone ready and bound in Orgrimmar, the stone, then the zeppelin from Durotar. Tanaris,
-- where the first boat lands, does not take the trip over (Stranglethorn holds the pin) unless the
-- player leaves the way there. Skipped without the data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local RIVERGLADES, STV, TANARIS, ORGRIMMAR, DUROTAR = 2548, 1434, 1446, 1454, 1411
local BARRENS, DUSTWALLOW = 1413, 1445
local LAST_STEP = { 65.1, 16.2 } -- where the Riverglades plan ends (from 59.6, 46.0)

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

;(H.haveData() and describe or pending)("The route goes on past the zone, on the shipped data", function()
  local ns, env, fake, A, Guide, db
  local state -- what the next snapshot returns
  local done -- every Riverglades quest

  local function orc(mapID, x, y, log)
    return { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 43, xp = 0, xpMax = 1,
      mapID = mapID, x = x, y = y, completed = copy(done), log = copy(log or {}), ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true } }
  end

  -- hearth (optional): TravelMemory.hearth's answer
  local function load(hearth)
    ns, env, fake = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    A, Guide = ns.Advisor, ns.UI.Guide
    A.db = db
    done = {}
    for _, id in ipairs(db:questIDs()) do
      if db:quest(id).zone == RIVERGLADES then done[id] = true end
    end
    if hearth then ui.spy(ns.TravelMemory, "hearth", function() return hearth end) end
    ns.Adapter.snapshot = function() return copy(state) end
  end

  -- The player is at mapID (x, y), with `log` (none by default): a result, the frames after it run.
  local function at(mapID, x, y, log)
    state = orc(mapID, x, y, log)
    A.compute()
    fake.flush()
    return Guide.target()
  end

  local function routesOf(mapID)
    local spy = ui.spy(ns.Engine, "route")
    return function()
      local n = 0
      for _, c in ipairs(spy.calls) do
        if c[3] == mapID then n = n + 1 end
      end
      return n
    end
  end

  local function legsOf(plan)
    local out = {}
    for i, l in ipairs(plan.legs or {}) do out[i] = l.kind .. " to " .. l.label end
    return out
  end

  it("takes the boat to Tanaris, then the boat from Ratchet: the Turn-in route's legs", function()
    load()
    local t = at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
    local plan = A.routePlan()
    assert.equal(STV, plan.mapID)
    assert.same({ "boat to Tanaris", "boat to Stranglethorn Vale" }, legsOf(plan))
    assert.same(ns.Journey.legs(db, A.last.state, A.last.state, plan.steps[1], ns.TravelMemory.opts(db)), plan.legs)
    assert.same({ RIVERGLADES, 80.6, 54.6, "Take the boat to Tanaris", STV }, { t.mapID, t.x, t.y, t.label, t.zone })
    assert.equal("Take the boat to Tanaris", ns.UI.Section.frame.title:GetText())
    assert.equal("2. Take the boat to Stranglethorn Vale", ns.UI.Section.frame.next[1]:GetText())
    -- landed in Tanaris (40-50, with quests for a 43): Stranglethorn holds the pin on the trip
    -- (state.travelTo), so Tanaris does not take it over; the boat from Ratchet is next
    t = at(TANARIS, 68.6, 23.0)
    assert.equal(STV, A.last.state.travelTo)
    assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
    assert.equal(plan, A.routePlan())
    assert.same({ BARRENS, 63.8, 38.8, "Take the boat to Stranglethorn Vale" }, { t.mapID, t.x, t.y, t.label })
    -- walking on through Dustwallow Marsh (35-45) on the way: the same
    t = at(DUSTWALLOW, 65.2, 55.4)
    t = at(DUSTWALLOW, 62.5, 34.2)
    assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
    assert.same({ BARRENS, "Take the boat to Stranglethorn Vale" }, { t.mapID, t.label })
    assert.same({}, env.errors)
  end)

  -- The owner (on fix round 1): "the boat ride must not make a mess: those are known routes".
  it("rides the boat from Riverglades to Tanaris: no leg made again, the trip kept, the waypoint ahead", function()
    load()
    at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    local legs = ui.spy(ns.Journey, "legs")
    -- at the dock, then out to sea on Riverglades' map, then a map the data does not know
    local t = at(RIVERGLADES, 80.6, 54.6)
    assert.equal("Take the boat to Tanaris", t.label)
    assert.equal(1, A.routePlan().boarded)
    -- boarded: the guide points ahead, at the Tanaris dock where it lands
    assert.same({ TANARIS, 68.6, 23.0 }, { t.mapID, t.x, t.y })
    local waypoints = #fake.waypoints
    for _, p in ipairs({ { RIVERGLADES, 84, 54.5 }, { RIVERGLADES, 90, 55 }, { RIVERGLADES, 97, 55.5 },
        { 1414, 60, 40 }, { 1414, 62, 38 } }) do
      t = at(p[1], p[2], p[3])
      assert.equal(STV, A.last.state.travelTo, p[1] .. " " .. p[2])
      assert.same({ "Take the boat to Tanaris", TANARIS }, { t.label, t.mapID })
    end
    assert.equal(0, legs.n)
    assert.equal(waypoints, #fake.waypoints)
    -- it lands at Steamwheedle Port: the boat from Ratchet is next
    t = at(TANARIS, 68.6, 23.0)
    assert.same({ BARRENS, "Take the boat to Stranglethorn Vale" }, { t.mapID, t.label })
    assert.equal(0, legs.n)
    assert.same({}, env.errors)
  end)

  -- The reviewer's probe (I1): a pause at the Tanaris dock, two results there, continue.
  it("a pause on the trip, results meanwhile, then continue: Stranglethorn is still the route", function()
    load()
    at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    at(TANARIS, 68.6, 23.0)
    Guide.pause()
    -- results read by nothing (a paused guide reads none)
    state = orc(TANARIS, 68.5, 23.5)
    A.compute()
    fake.flush()
    state = orc(TANARIS, 68.4, 24.0)
    A.compute()
    fake.flush()
    assert.equal(STV, A.last.state.travelTo)
    assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
    Guide.continue()
    fake.flush()
    local t = Guide.target()
    assert.same({ STV, "Take the boat to Stranglethorn Vale" }, { A.routePlan().mapID, t.label })
    t = at(TANARIS, 68.4, 24.2)
    assert.same({ STV, "Take the boat to Stranglethorn Vale" }, { A.routePlan().mapID, t.label })
    assert.same({}, env.errors)
  end)

  -- 1.2.0 (the owner's rule: the route's zone never changes on its own): leaving the way in
  -- Tanaris, entered on the way (the boat landed there), keeps the trip, its legs made again from
  -- there; no prompt asks. Recalculate route makes Tanaris the route, from where the player stands.
  it("leaving the way in Tanaris keeps the trip; Recalculate route makes Tanaris the route", function()
    load()
    at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    at(TANARIS, 68.6, 23.0)
    local legs = ui.spy(ns.Journey, "legs")
    -- questing in Tanaris's south, far off the way to Ratchet: 2 results, the legs from there
    at(TANARIS, 50, 70)
    at(TANARIS, 51, 70)
    assert.equal(1, legs.n)
    for _, y in ipairs({ 71, 72 }) do
      local t = at(TANARIS, 51, y)
      assert.equal(STV, A.last.state.travelTo)
      assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
      assert.same({ STV, "Take the boat to Stranglethorn Vale" }, { A.routePlan().mapID, t.label })
    end
    assert.is_true(A.last.rec.here.quests >= ns.Tuning.HERE_MIN_QUESTS)
    assert.is_nil(ns.Plan.question())
    -- Recalculate route: Tanaris, the player's zone with its quests, planned from here
    local tanaris = routesOf(TANARIS)
    Guide.bestRoute()
    local plan = A.routePlan()
    assert.equal(TANARIS, plan.mapID)
    assert.same({ TANARIS, 51, 72 }, { plan.origin.mapID, plan.origin.x, plan.origin.y })
    local t = Guide.target()
    assert.same({ TANARIS, "pickup" }, { t.mapID, t.kind })
    local made = tanaris()
    at(TANARIS, 52, 71)
    at(TANARIS, 52, 72)
    assert.equal(TANARIS, A.routePlan().mapID)
    assert.is_nil(A.last.state.travelTo)
    assert.equal(made, tanaris())
    assert.same({}, env.errors)
  end)

  -- The coordinator's amended rule: the route was in Riverglades (two quests of it left in the
  -- log), the player hands one in and Stranglethorn ranks first: the guide hands in the other
  -- (95063) before "Take the boat to …".
  it("hands in Riverglades' last quest in the log before the boat", function()
    load()
    -- 95183 (its objective done) and 95063 (complete) in the log: Riverglades first, pinned
    done[95183], done[95063] = nil, nil
    local log = { [95183] = { complete = true }, [95063] = { complete = true } }
    local t = at(RIVERGLADES, 65.8, 21.7, log)
    assert.equal(RIVERGLADES, ns.UI.Model.topZone(A.last.rec).mapID)
    assert.equal(RIVERGLADES, t.mapID)
    -- 95183 handed in: one quest left, Stranglethorn first; 95063 is still in the log
    done[95183] = true
    t = at(RIVERGLADES, 65.8, 21.7, { [95063] = { complete = true } })
    assert.equal(STV, ns.UI.Model.topZone(A.last.rec).mapID)
    local plan = A.routePlan()
    assert.same({ RIVERGLADES, true }, { plan.mapID, plan.finishing })
    assert.same({ RIVERGLADES, 95063, "turnin" }, { t.mapID, t.questID, t.kind })
    assert.equal("Riverglades", ns.UI.Section.frame.place:GetText())
    -- handed in: the boat
    done[95063] = true
    t = at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    assert.equal(STV, A.routePlan().mapID)
    assert.same({ "travel", "Take the boat to Tanaris" }, { t.kind, t.label })
    assert.same({}, env.errors)
  end)

  it("uses the Hearthstone (Orgrimmar) when it wins, then the zeppelin from Durotar, then the zone's route", function()
    load({ point = { mapID = ORGRIMMAR, x = 54.1, y = 68.4 }, name = "Orgrimmar" })
    local stv = routesOf(STV)
    local t = at(RIVERGLADES, LAST_STEP[1], LAST_STEP[2])
    local plan = A.routePlan()
    assert.equal(STV, plan.mapID)
    assert.same({ "hearth to Orgrimmar", "zeppelin to Stranglethorn Vale" }, legsOf(plan))
    assert.same({ RIVERGLADES, LAST_STEP[1], LAST_STEP[2], "Use your Hearthstone (Orgrimmar)" }, { t.mapID, t.x, t.y, t.label })
    assert.equal("2. Take the zeppelin to Stranglethorn Vale", ns.UI.Section.frame.next[1]:GetText())
    assert.equal(1, stv())
    -- the stone lands at the inn: the zeppelin's dock in Durotar is next, in the same plan
    t = at(ORGRIMMAR, 54.1, 68.4)
    assert.equal(plan, A.routePlan())
    assert.same({ DUROTAR, 50.5, 12.7, "Take the zeppelin to Stranglethorn Vale" }, { t.mapID, t.x, t.y, t.label })
    assert.equal(1, stv())
    -- the zeppelin lands at Grom'gol: Stranglethorn's route from there, made once
    t = at(STV, 31.2, 30.4)
    assert.equal(2, stv())
    assert.same({ STV, "pickup" }, { t.mapID, t.kind })
    assert.is_nil(A.leg(A.routePlan()))
    at(STV, 31.5, 30.4)
    assert.equal(2, stv())
    assert.same({}, env.errors)
  end)
end)
