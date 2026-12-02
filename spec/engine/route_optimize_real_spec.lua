-- The zone route optimizer on the shipped data (0.9.0 Task 2b), over tools/route-eval.lua's grid
-- (levels 10-58 by 4, an Alliance and a Horde character, the top 2 zones of the recommendation
-- where each stands, an empty and a part-done log) and its named cases (Riverglades at 43). Every
-- route keeps the quest rules and every action of the greedy route, is never longer than it from
-- where the player stands (but by the start beside the player, Tuning.ROUTE_FIRST_GAIN_S at most),
-- and comes out the same twice. Away from the zone it keeps the greedy
-- route's step 1 (the way there leads to it); in the zone step 1 is the optimizer's too (0.9.0
-- Task 2f: a route with no kept step). Skipped without the generated data.
--
-- This retires spec/engine/route_improve_budget_spec.lua and its oracle, the improver as it was at
-- 3e521f7 (0.6.1 ruling 10: "delete this spec together with the oracle fixture when the improver's
-- search is redesigned on purpose"): 0.9.0 Task 2b redesigned it to optimize the whole route for
-- the time to clear the zone. tools/route-eval.lua measures the new route against the old one.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("Zone route optimizer on the shipped data (0.9.0 Task 2b)", function()
  local ns, db, cases

  setup(function()
    local RE = assert(loadfile("tools/route-eval.lua"))("--lib")
    local v = RE.variant({ name = "B" })
    ns, db = v.ns, v.db
    cases = RE.gridCases({ v }, {})
    for _, c in ipairs(RE.namedCases({})) do cases[#cases + 1] = c end
  end)

  -- Plays the steps action by action: nil when every action is done when it may be, else what
  -- broke. A pickup waits for its prerequisites' turn-ins that the route makes (all of
  -- prereq.all, one of prereq.any unless one is completed already), an objective for its pickup,
  -- a turn-in for the pickup and every objective of its quest. A quest in the log is picked up.
  local function broken(state, steps)
    local routed, left, picked, turned = {}, {}, {}, {}
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do
        if a[2] == "turnin" then routed[a[1]] = true end
        if a[2] == "objective" then left[a[1]] = (left[a[1]] or 0) + 1 end
      end
    end
    for id in pairs(state.log or {}) do picked[id] = true end
    for i, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do
        local id, kind = a[1], a[2]
        local where = string.format("step %d, %d %s: ", i, id, kind)
        if kind == "pickup" then
          if picked[id] then return where .. "picked up twice" end
          local pre = db:quest(id).prereq
          for _, p in ipairs(pre.all) do
            if routed[p] and not turned[p] then return where .. "before the turn-in of " .. p end
          end
          if #pre.any > 0 then
            local done, any = false, false
            for _, p in ipairs(pre.any) do
              if state.completed[p] or turned[p] then done = true end
              if routed[p] then any = true end
            end
            if any and not done then return where .. "before any of its prerequisites' turn-ins" end
          end
          picked[id] = true
        elseif kind == "objective" then
          if not picked[id] then return where .. "before the pickup" end
          left[id] = left[id] - 1
        else
          if not picked[id] then return where .. "before the pickup" end
          if (left[id] or 0) > 0 then return where .. "before every objective" end
          if turned[id] then return where .. "turned in twice" end
          turned[id] = true
        end
      end
    end
    return nil
  end

  local function sorted(actions)
    local out = {}
    for _, a in ipairs(actions) do out[#out + 1] = a[1] .. ":" .. a[2] .. ":" .. tostring(a[3]) end
    table.sort(out)
    return table.concat(out, " ")
  end

  local function allActions(steps)
    local all = {}
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do all[#all + 1] = a end
    end
    return sorted(all)
  end

  local function signature(steps)
    local parts = {}
    for i, s in ipairs(steps) do
      local acts = {}
      for _, a in ipairs(s.actions) do acts[#acts + 1] = a[1] .. ":" .. a[2] .. ":" .. tostring(a[3]) end
      parts[i] = string.format("%s,%.3f,%.3f[%s]", tostring(s.mapID), s.x, s.y, table.concat(acts, " "))
    end
    return table.concat(parts, " ")
  end

  it("keeps the quest rules and every action, step 1 away from the zone, and is never longer than the greedy route", function()
    local checked, moved = 0, 0
    for _, c in ipairs(cases) do
      local state = c.state
      local rec = ns.Engine.compute(db, state)
      local greedy = ns.Route.forZone(db, state, c.mapID, ns.Candidates.build(db, state),
        { dungeonKey = rec.dungeon and rec.dungeon.key, improve = false })
      local steps = ns.Engine.route(db, state, c.mapID, rec)
      assert.equals(#greedy == 0, #steps == 0, c.key)
      if #steps > 0 then
        assert.is_nil(broken(state, steps), c.key)
        assert.equals(allActions(greedy), allActions(steps), c.key)
        local start = state.mapID == c.mapID and { c.mapID, state.x, state.y } or nil
        local first = { greedy[1].mapID, greedy[1].x, greedy[1].y, sorted(greedy[1].actions) }
        local now = { steps[1].mapID, steps[1].x, steps[1].y, sorted(steps[1].actions) }
        if start then
          if first[2] ~= now[2] or first[3] ~= now[3] then moved = moved + 1 end
        else
          assert.same(first, now, c.key)
        end
        -- in the zone it starts at the ready step nearest to the player unless the free order is
        -- Tuning.ROUTE_FIRST_GAIN_S faster: up to that much longer (0.9.0 Task 2f)
        local allowed = start and ns.Tuning.ROUTE_FIRST_GAIN_S * ns.Tuning.JOURNEY.WALK_YDS or 1e-6
        assert.is_true(ns.RouteImprove.length(db, steps, start) <= ns.RouteImprove.length(db, greedy, start) + allowed,
          c.key)
        checked = checked + 1
      end
    end
    assert.is_true(checked >= 100, "routes checked: " .. checked)
    -- step 1 is moved where that is faster
    assert.is_true(moved > 0)
  end)

  it("gives the same route twice (Riverglades at 43, and every 10th case of the grid)", function()
    for i, c in ipairs(cases) do
      if c.mark or i % 10 == 0 then
        local rec = ns.Engine.compute(db, c.state)
        local a = ns.Engine.route(db, c.state, c.mapID, rec)
        local b = ns.Engine.route(db, c.state, c.mapID, ns.Engine.compute(db, c.state))
        assert.equals(signature(a), signature(b), c.key)
      end
    end
  end)
end)
