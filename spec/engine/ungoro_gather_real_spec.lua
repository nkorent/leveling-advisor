-- The owner's case on the shipped data (2026-12-06, 1.3.1): "doso sam u ungoro, kao lvl 51. zsto mi
-- odma na ulazu nije reko da pokupim uncanny crystal koji je lvl 55, al je doslovno odma ispred".
-- Uncanny Crystal (87492, level 55: orange at 51) from Torwa Pathfinder (Un'Goro Crater 71.6, 76.0)
-- asks only for a Damaged Blue Crystal found in an object at 66.2, 75.1: nothing to fight, so the
-- route takes it like a yellow quest. The Apes of Un'Goro (4289, level 55, Torwa's too) asks for
-- apes killed: it stays in Later. The crystal lies 200 yd from Torwa, who takes it back: the route
-- grabs it and hands it in right after the pickup ("vratim ga se predat"), not at the zone's end.
-- Skipped without the generated data.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("An orange quest with nothing to fight, on the shipped data (1.3.1)", function()
  local UNGORO, CRYSTAL, APES = 1449, 87492, 4289
  local ns, db

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  local function state(faction)
    return {
      faction = faction, raceMask = faction == "Horde" and 2 or 1, classFile = "WARRIOR", classMask = 1,
      level = 51, xp = 0, xpMax = 1, mapID = UNGORO, x = 72.5, y = 76.5,
      completed = {}, log = {}, ignored = {}, recordedXP = {}, settings = { elite = true, dungeons = true },
    }
  end

  local function stepOf(steps, id, kind)
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        if a[1] == id and a[2] == kind then return i end
      end
    end
    return nil
  end

  for _, faction in ipairs({ "Horde", "Alliance" }) do
    it(faction .. " at 51 by Torwa Pathfinder: Uncanny Crystal is picked up first, and the apes wait", function()
      local s = state(faction)
      local cands = ns.Candidates.build(db, s)
      local crystal, apes = H.candidateFor(cands, CRYSTAL), H.candidateFor(cands, APES)
      assert.same({ "eligible", "orange" }, { crystal.status, crystal.fit })
      assert.same({ "later", "orange" }, { apes.status, apes.fit })
      local rec = ns.Engine.compute(db, s)
      local steps = ns.Route.forZone(db, s, UNGORO, cands, { dungeonKey = rec.dungeon and rec.dungeon.key })
      local pick, done = stepOf(steps, CRYSTAL, "pickup"), stepOf(steps, CRYSTAL, "turnin")
      local grab = stepOf(steps, CRYSTAL, "objective")
      assert.is_number(pick)
      assert.is_true(pick <= 2, tostring(pick))
      -- a quick quest (its crystal and its turn-in by the giver): done and handed in at once
      assert.equal(pick + 1, grab)
      assert.equal(pick + 2, done)
      assert.is_nil(stepOf(steps, APES, "pickup"))
    end)
  end

  -- 1.4.0: Crystals of Power (4284) in the log: its four Power Crystals stand all over Un'Goro
  -- (Data/Spawns.lua), so the section's "All the time" line names them there, and nowhere else
  it("All the time: the four Power Crystals of Crystals of Power, in Un'Goro only", function()
    local s = state("Horde")
    s.log = { [4284] = { complete = false } }
    local list, n = ns.Along.anywhere(db, s, UNGORO)
    assert.equal(4, n)
    local items = {}
    for k = 1, n do items[k] = list[k].itemID end
    table.sort(items)
    assert.same({ 11184, 11185, 11186, 11188 }, items)
    assert.equal(0, select(2, ns.Along.anywhere(db, s, 1446)))
  end)
end)
