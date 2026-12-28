-- 1.7.0 route quality, on the shipped data (the owner's report of 2026-12-09: Un'Goro, Stranglethorn
-- and Riverglades felt wrong; "crystal restore i crystal pylon su repeatable questovi", "escort
-- questovi se preskacu osim ako nemaju znacajnu nagradu", flights and the mount "should be accounted
-- for in the routes you suggest").
-- Skipped without the generated data.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("Route quality on the shipped data (1.7.0)", function()
  local UNGORO, STV = 1449, 1434
  local ns, db

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  local function state(mapID, level, x, y, more)
    local s = {
      faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1,
      level = level, xp = 0, xpMax = 1, mapID = mapID, x = x, y = y,
      completed = {}, log = {}, ignored = {}, recordedXP = {}, settings = { elite = true, dungeons = true },
    }
    for k, v in pairs(more or {}) do s[k] = v end
    return s
  end

  local function route(s, mapID)
    local cands = ns.Candidates.build(db, s)
    local rec = ns.Engine.compute(db, s)
    return ns.Route.forZone(db, s, mapID, cands, { dungeonKey = rec.dungeon and rec.dungeon.key }), cands
  end

  local function stepOf(steps, id, kind)
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id and (kind == nil or a[2] == kind) then return i end
      end
    end
    return nil
  end

  local function lastOf(steps, id, kind)
    local last
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id and a[2] == kind then last = i end
      end
    end
    return last
  end

  describe("Candidates.skipped", function()
    it("a repeatable quest without XP is skipped, one with XP is not", function()
      for id = 4381, 4386 do -- Un'Goro's crystal quests
        local q = db:quest(id)
        assert.is_true(q.repeatable, tostring(id))
        assert.is_true(ns.Candidates.skipped(db, q), tostring(id))
      end
      assert.is_true(ns.Candidates.skipped(db, db:quest(5150))) -- Dadanga is Hungry!
      local chen = db:quest(822) -- Chen's Empty Keg: repeatable, 975 XP
      assert.is_true(chen.repeatable)
      assert.is_false(ns.Candidates.skipped(db, chen))
    end)

    it("an escort without a rare reward is skipped, and the quest that only leads to it", function()
      local help, lost, chase = db:quest(4491), db:quest(4492), db:quest(4245)
      assert.same({ true, false }, { help.escort, help.rareReward })
      assert.is_true(ns.Candidates.skipped(db, help))
      assert.is_true(ns.Candidates.skipped(db, lost)) -- Lost!: find Ringo, who gives the escort
      assert.is_true(ns.Candidates.skipped(db, chase))
      -- the quests before the last escort of Chasing A-Me 01 have work of their own
      assert.is_false(ns.Candidates.skipped(db, db:quest(4243)))
    end)

    it("an escort with a rare reward is recommended like any quest (the shipped data has none)", function()
      assert.is_false(ns.Candidates.skipped(db, { id = 1, escort = true, rareReward = true }))
      assert.is_true(ns.Candidates.skipped(db, { id = 1, escort = true, rareReward = false }))
      for _, id in ipairs(db:questIDs()) do
        local q = db:quest(id)
        assert.is_false(q.escort and q.rareReward, tostring(id))
      end
    end)

    it("the pylons of Un'Goro are no escorts", function()
      for _, id in ipairs({ 4285, 4287, 4288 }) do assert.is_false(db:quest(id).escort) end
    end)

    it("a skipped quest already in the log keeps its handling", function()
      local s = state(UNGORO, 55, 50, 50, { log = { [4491] = { complete = true } } })
      local c = H.candidateFor(ns.Candidates.build(db, s), 4491)
      assert.equal("complete", c.status)
    end)
  end)

  describe("Un'Goro, Horde 53 by Torwa Pathfinder", function()
    local steps, cands
    setup(function() steps, cands = route(state(UNGORO, 53, 72.5, 76.5), UNGORO) end)

    it("has no repeatable crystal quest and no plain escort, in the route or the candidates", function()
      for _, id in ipairs({ 4381, 4382, 4383, 4384, 4385, 4386, 5150, 4491, 4492, 4245 }) do
        assert.is_nil(stepOf(steps, id), tostring(id))
        assert.is_nil(H.candidateFor(cands, id), tostring(id))
      end
    end)

    it("Crystals of Power has no stop of its own: taken before the tour, handed in after it", function()
      local CRYSTALS = 4284
      assert.is_nil(stepOf(steps, CRYSTALS, "objective"))
      local pick, turn = stepOf(steps, CRYSTALS, "pickup"), stepOf(steps, CRYSTALS, "turnin")
      assert.is_number(pick)
      assert.is_number(turn)
      -- the objective stops of the quests that do not wait for it lie between the two
      for _, id in ipairs({ 3881, 3882, 3883, 4145, 4503 }) do
        local first, last = stepOf(steps, id, "objective"), lastOf(steps, id, "objective")
        assert.is_true(pick < first, id .. " first objective before the pickup of 4284")
        assert.is_true(last < turn, id .. " last objective after the turn-in of 4284")
      end
      -- the pylons it unlocks come after (the value check may leave some out)
      assert.is_number(stepOf(steps, 4285, "pickup"))
      for _, id in ipairs({ 4285, 4287, 4288 }) do
        local at = stepOf(steps, id, "pickup")
        assert.is_true(at == nil or at >= turn, tostring(id))
      end
      -- no step is left without an action, and none lists a ride action
      for i, st in ipairs(steps) do
        assert.is_true(#st.actions > 0, "step " .. i)
        assert.equal(#st.actions, st.counts.pickup + st.counts.objective + st.counts.turnin)
        for _, a in ipairs(st.actions) do assert.is_nil(a.ride) end
      end
    end)
  end)

  describe("Route.legs", function()
    local GROMGOL = { mapID = STV, x = 32.5, y = 29.3 }
    local BOOTY = { mapID = STV, x = 26.9, y = 77.1 }
    local a, b = { mapID = STV, x = 32.2, y = 28.4 }, { mapID = STV, x = 27.6, y = 77.3 }

    it("is the straight line at the speed given, at run speed without one", function()
      local yd = ns.Geo.distance(db, a, b)
      assert.near(yd / 7, ns.Route.legs(db, {})(a, b), 1e-6)
      assert.near(yd / 11.2, ns.Route.legs(db, { speed = 11.2 })(a, b), 1e-6)
    end)

    it("flies between two known flight points when that is faster, both ways", function()
      local walk = ns.Route.legs(db, { speed = 11.2 })
      local fly = ns.Route.legs(db, { speed = 11.2, flights = { GROMGOL, BOOTY } })
      assert.is_true(fly(a, b) < 0.75 * walk(a, b))
      assert.is_true(fly(b, a) < 0.75 * walk(b, a))
      -- a short leg stays a walk
      local near = { mapID = STV, x = 30.0, y = 22.8 }
      assert.equal(walk(a, near), fly(a, near))
      -- one known flight point is no flight
      assert.equal(walk(a, b), ns.Route.legs(db, { speed = 11.2, flights = { GROMGOL } })(a, b))
    end)

    it("the route in Stranglethorn is faster with the Grom'gol and Booty Bay flight points known", function()
      local function seconds(travel)
        local s = state(STV, 37, 32.2, 28.0, { travel = travel })
        local steps = route(s, STV)
        local leg, total, prev = ns.Route.legs(db, travel), 0, s
        for _, st in ipairs(steps) do
          total, prev = total + leg(prev, st), st
        end
        return total
      end
      local walked = seconds({ speed = 11.2 })
      local flown = seconds({ speed = 11.2, flights = { GROMGOL, BOOTY } })
      assert.is_true(flown < walked, flown .. " < " .. walked)
    end)
  end)

  describe("the value check", function()
    it("leaves out only quests the route would pick up, and never makes the route pay less per second", function()
      local s = state(STV, 37, 32.2, 28.0)
      local T = ns.Tuning
      local share = T.ROUTE_VALUE_MIN_SHARE
      local function measure()
        local steps = ns.Route.forZone(db, s, STV, ns.Candidates.build(db, s), { improve = false })
        local leg, total, xp, prev = ns.Route.legs(db, {}), 0, 0, s
        for _, st in ipairs(steps) do
          total, xp, prev = total + leg(prev, st) + #st.actions * T.ROUTE_ACTION_S, xp + st.xp, st
        end
        return xp / total, steps
      end
      T.ROUTE_VALUE_MIN_SHARE = 0
      local all = measure()
      T.ROUTE_VALUE_MIN_SHARE = share
      local checked, steps = measure()
      assert.is_true(checked >= all, checked .. " >= " .. all)
      -- Investigate the Camp (201): from Booty Bay to Nesingwary's camp and back, a walk across the
      -- zone for one quest (until 1.15.0's data it was Excelsior, 628, whose crocolisks then stood
      -- at the far end of the zone)
      assert.is_nil(stepOf(steps, 201))
    end)

    it("keeps a quest of the log", function()
      local s = state(STV, 37, 32.2, 28.0, { log = { [628] = { complete = false } }, completed = { [577] = true } })
      local steps = ns.Route.forZone(db, s, STV, ns.Candidates.build(db, s), {})
      assert.is_number(stepOf(steps, 628))
    end)
  end)
end)
