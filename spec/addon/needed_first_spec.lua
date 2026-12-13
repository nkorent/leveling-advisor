-- 1.14.1, the owner's report (2026-12-13): in Tirisfal Glades "Marla's Last Wish" led to the grave
-- first. Samuel Fipps' remains are no objective of the client's ("Samuel's Remains Buried" is the
-- only one), but they are needed there: the item a quest needs first (data field 26 `first`,
-- QuestieDB requiredSourceItems) is got before the quest's other objectives, and the bags say when
-- it is there. Skipped without the generated data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local TIRISFAL, MARLA, REMAINS = 1420, 6395, 16333

;(H.haveData() and describe or pending)("an item a quest needs first", function()
  local ns, db

  setup(function()
    ns = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  -- beside Novice Elreth: the grave is nearer than Samuel Fipps
  local function stateWith(log)
    return {
      faction = "Horde", raceMask = 16, classFile = "WARRIOR", classMask = 1, level = 4, xp = 0, xpMax = 1,
      mapID = TIRISFAL, x = 30.9, y = 66.1, completed = { [376] = true }, log = log or {}, ignored = {},
      recordedXP = {}, settings = { elite = true, dungeons = true },
    }
  end

  -- the positions of the quest's objective actions in the route: { [objectiveIndex] = n }
  local function order(state, improve)
    local steps = ns.Route.forZone(db, state, TIRISFAL, ns.Candidates.build(db, state), { improve = improve })
    local at, n = {}, 0
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do
        n = n + 1
        if a[1] == MARLA and a[2] == "objective" then at[a[3]] = n end
      end
    end
    return at
  end

  it("is in the data: the remains from Samuel Fipps, his place before the grave's", function()
    local q = db:quest(MARLA)
    assert.equals("Samuel's Remains Buried", q.objectives[1].name)
    assert.is_nil(q.objectives[1].first)
    assert.equals(REMAINS, q.objectives[2].id)
    assert.is_true(q.objectives[2].first)
    assert.same({ "Samuel Fipps" }, q.objectives[2].from)
    assert.equals(q.objectives[2], q.points[1].objective)
    assert.equals(q.objectives[1], q.points[2].objective)
  end)

  for _, improve in ipairs({ false, true }) do
    local name = improve and "the optimizer's route" or "the greedy route"
    it(name .. " gets the remains before the grave, for a quest to take and one in the log", function()
      for _, log in ipairs({ {}, { [MARLA] = { complete = false } } }) do
        local at = order(stateWith(log), improve)
        assert.truthy(at[2])
        assert.truthy(at[1])
        assert.is_true(at[2] < at[1])
      end
    end)
  end

  it("goes to the grave alone once the bags hold the remains", function()
    local at = order(stateWith({ [MARLA] = { complete = false, objectives = { [2] = { have = 1, need = 1, finished = true } } } }))
    assert.is_nil(at[2])
    assert.truthy(at[1])
  end)

  describe("its progress", function()
    local objectives, live
    before_each(function()
      objectives = db:quest(MARLA).objectives
      live = { { text = "Samuel's Remains Buried: 0/1", type = "object", finished = false, numFulfilled = 0, numRequired = 1 } }
    end)

    it("is the bags', never the client's objective with a longer name", function()
      local none = ns.Adapter.objectiveProgress(objectives, live, nil, function() return 0 end)
      assert.is_false(none[2].finished)
      assert.is_false(none[1].finished)
      local got = ns.Adapter.objectiveProgress(objectives, live, nil, function(id) return id == REMAINS and 1 or 0 end)
      assert.is_true(got[2].finished)
      assert.is_false(got[1].finished)
    end)

    it("is done once the grave is, the remains used up", function()
      live[1].finished, live[1].numFulfilled = true, 1
      local p = ns.Adapter.objectiveProgress(objectives, live, nil, function() return 0 end)
      assert.is_true(p[1].finished)
      assert.is_true(p[2].finished)
    end)

    it("has no entry while the bags cannot be read", function()
      local p = ns.Adapter.objectiveProgress(objectives, live, nil, function() return nil end)
      assert.is_nil(p[2])
      assert.is_false(p[1].finished)
    end)
  end)
end)
