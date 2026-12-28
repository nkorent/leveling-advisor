-- 0.9.0 Task 2f, the owner's case on the shipped data (2026-12-02, on 0.8.1 in Stranglethorn: "I'm
-- doing a quest and suddenly it switches me to The Offense of Grom'gol, and I hadn't even finished
-- the quest I was doing, the one right next to me").
-- A Horde orc warrior at 42 in Stranglethorn Vale (1434) at 46.5, 31.6, with Speaking with
-- Nezzliok (585, level 40) in progress: objectives 2 and 3 done, objective 1 at 46.1, 32.3 left,
-- 39 yd away. The Offense of Grom'gol (97386, level 44, elite: yellow from 42) is in the log, its 4
-- objectives at the Mosh'Ogg Ogre Mount: 1, 3 and 4 in one hub at 50.2, 28.6 (269 yd), 2 at 47.9,
-- 29.7 (46.4, 25.3 until 1.15.0's data). The weighed choice scores that hub 3 / (269 + 150) = 0.00716 over 585's 1 / (39 + 150) =
-- 0.00528: 1.36 times more, past the 1.25 switch gain 0.8.1 kept a target by. Skipped without
-- the generated data.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("Never leave the quest you are doing, on the shipped data (0.9.0 Task 2f)", function()
  local STV, NEZZLIOK, OFFENSE = 1434, 585, 97386
  local KEEP = { questID = NEZZLIOK, kind = "objective", objectiveIndex = 1 }
  local ns, db

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  local function state()
    return {
      faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 42, xp = 0, xpMax = 1,
      mapID = STV, x = 46.5, y = 31.6,
      completed = { [581] = true, [582] = true, [584] = true, [568] = true, [569] = true },
      log = {
        [NEZZLIOK] = { complete = false, objectives = { { finished = false }, { finished = true }, { finished = true } } },
        [OFFENSE] = { complete = false, objectives = { { finished = false }, { finished = false },
          { finished = false }, { finished = false } } },
      },
      ignored = {}, recordedXP = {}, settings = { elite = true, dungeons = true },
    }
  end

  local function route(s, keep, improve)
    local rec = ns.Engine.compute(db, s)
    return ns.Route.forZone(db, s, STV, ns.Candidates.build(db, s),
      { dungeonKey = rec.dungeon and rec.dungeon.key, keep = keep, improve = improve })
  end

  -- The index of the first step with quest id's action of `kind` (and objective index), or nil.
  local function stepOf(steps, id, kind, index)
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id and a[2] == kind and (index == nil or a[3] == index) then return i end
      end
    end
    return nil
  end

  local function firstOffense(steps)
    local first
    for i = 1, 4 do
      local at = stepOf(steps, OFFENSE, "objective", i)
      if at and (first == nil or at < first) then first = at end
    end
    return first
  end

  it("a re-plan keeping 585's last objective has it as step 1, before the Mosh'Ogg area", function()
    for _, improve in ipairs({ false, true }) do
      local steps = route(state(), KEEP, improve)
      assert.equals(1, stepOf(steps, NEZZLIOK, "objective", 1))
      assert.is_true(firstOffense(steps) > 1)
    end
  end)

  it("a fresh plan's step 1 is chosen for time: 585's objective first, though the weighed choice is Mosh'Ogg", function()
    local s = state()
    local greedy = route(s, nil, false)
    assert.equals(1, firstOffense(greedy))
    local fresh = route(s, nil, true)
    assert.equals(1, stepOf(fresh, NEZZLIOK, "objective", 1))
    -- and no slower than the route that holds the weighed step 1 (since 1.15.0's data, where
    -- objective 2 stands at 47.9, 29.7 between the two, the two orders take the same time to a second)
    local held = route(s, { questID = OFFENSE, kind = "objective", objectiveIndex = 1 }, true)
    assert.equals(1, firstOffense(held))
    local start = { STV, s.x, s.y }
    assert.is_true(H.seconds(ns, db, fresh, start) < H.seconds(ns, db, held, start) + 1)
  end)
end)
