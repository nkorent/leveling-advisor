-- The guide on the shipped data (0.6.1 Task 13, the owner's report): a level 30 Human Paladin
-- in Stranglethorn Vale (1434) at Nesingwary's camp (35.6, 10.6). Panther Mastery 190 (Young
-- Panthers at 35.0, 14.2), 191 (Panthers at 28.2, 16.6) and Tiger Mastery 185 (tigers at
-- 31.6, 8.2) start and end at the camp. The guide follows the player from point to point: each
-- progress event re-plans the zone from where the player stands. Skipped without the data.
local ui = require("spec.helpers.ui")

local DATA = { "Meta", "Zones", "NPCs", "Dungeons", "Quests" }

local function exists(p)
  local f = io.open(p, "r")
  if f then f:close() end
  return f ~= nil
end

local have = true
for _, f in ipairs(DATA) do
  if not exists("LevelingAdvisor/Data/" .. f .. ".lua") then have = false end
end

local STV, CAMP, BOOTY_BAY = 1434, { 35.6, 10.6 }, { 27.5, 77.4 }

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

;(have and describe or pending)("Guide on the shipped data: Nesingwary's camp", function()
  local ns, env, fake, Guide, db
  local state -- what the next snapshot returns

  -- A live quest log that matches `state` (for the guide's light snapshot of the log).
  local function syncLog()
    local ids = {}
    for id in pairs(state.log) do ids[#ids + 1] = id end
    table.sort(ids)
    env.C_QuestLog = {
      GetNumQuestLogEntries = function() return #ids end,
      GetInfo = function(i) return ids[i] and { questID = ids[i] } or nil end,
      GetLogIndexForQuestID = function(id) return state.log[id] and 1 or nil end,
      IsComplete = function(id) return state.log[id] ~= nil and state.log[id].complete == true end,
      IsQuestFlaggedCompleted = function(id) return state.completed[id] == true end,
      GetQuestObjectives = function(id)
        local e = state.log[id]
        if not e then return nil end
        local n = e.complete and 10 or 0
        return { { text = "Beast slain: " .. n .. "/10", type = "monster", numFulfilled = n, numRequired = 10,
          finished = n >= 10 } }
      end,
    }
  end

  local function player(level, at, completed, log, ignored)
    return {
      faction = "Alliance", raceMask = 1, classFile = "PALADIN", classMask = 2, level = level, xp = 0, xpMax = 1,
      mapID = STV, x = at[1], y = at[2], completed = completed, log = log, ignored = ignored or {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
  end

  -- The player is now in `s`: the client reports it with `events` and, as it always does,
  -- a QUEST_LOG_UPDATE (2.5 s later, past the guide's progress window); the advisor's result
  -- follows.
  local function happen(s, ...)
    state = s
    syncLog()
    fake.advance(2.5)
    for _, event in ipairs({ ... }) do ns.Events.dispatch(event, 0) end
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
  end

  local function yardsTo(t, at)
    return ns.Geo.distance(db, { mapID = STV, x = at[1], y = at[2] }, t)
  end

  local function load(level, ignored)
    ns, env, fake = ui.load({ noData = true, state = false })
    for _, f in ipairs(DATA) do
      assert(loadfile("LevelingAdvisor/Data/" .. f .. ".lua"))("LevelingAdvisor", ns)
    end
    db = ns.DB.new(ns.Data)
    ns.Advisor.db = db
    Guide = ns.UI.Guide
    fake.useClock()
    ns.Adapter.snapshot = function() return copy(state) end
    -- the old plan: made at Booty Bay, before the camp's quests were taken
    state = player(level, BOOTY_BAY, { [583] = true }, {}, ignored)
    syncLog()
    ns.Advisor.compute()
    ns.Events.dispatch("QUEST_LOG_UPDATE") -- the client's, at login
    fake.flush()
  end

  -- The guide's target and the book's route agree: the target is step 1 of the plan.
  local function routeStep1()
    local r = ns.UI.Model.route(ns.Advisor.plan(STV), ns.Advisor.last.state, db)
    return r.current, r.steps[r.current].place
  end

  it("goes from point to point as the player gets things done", function()
    load(30)
    local t = Guide.target()
    assert.equal(STV, t.mapID)
    assert.is_true(yardsTo(t, CAMP) > 2000, "the old plan starts far from the camp")

    -- at the camp the player takes Panther Mastery: the plan is made again from here
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false } }), "QUEST_ACCEPTED")
    t = Guide.target()
    assert.same({ 185, "pickup" }, { t.questID, t.kind }) -- Tiger Mastery, given at the camp
    assert.is_true(yardsTo(t, CAMP) < 10)
    local i, place = routeStep1()
    assert.same({ 1, t.x, t.y }, { i, place.x, place.y })

    -- ... and Tiger Mastery: the next stop is 190's Young Panthers
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false }, [185] = { complete = false } }),
      "QUEST_ACCEPTED")
    t = Guide.target()
    assert.same({ 190, "objective", 1, 35.0, 14.2 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })

    -- the panthers are dead (the log's counts change): back to the camp to turn in
    happen(player(30, { 35.0, 14.2 }, { [583] = true }, { [190] = { complete = true }, [185] = { complete = false } }))
    t = Guide.target()
    assert.same({ 190, "turnin" }, { t.questID, t.kind })
    assert.is_true(yardsTo(t, CAMP) < 10)

    -- 190 turned in and 191 taken: at level 30 Panther Mastery 191 (level 33) is orange and
    -- waits in Later, so the nearest stop left is 185's tigers
    happen(player(30, CAMP, { [583] = true, [190] = true }, { [191] = { complete = false }, [185] = { complete = false } }),
      "QUEST_TURNED_IN", "QUEST_ACCEPTED")
    t = Guide.target()
    assert.same({ 185, "objective", 1 }, { t.questID, t.kind, t.objectiveIndex })
    assert.is_true(yardsTo(t, { 31.6, 8.2 }) < 100)
    assert.same({}, env.errors)
  end)

  -- 0.6.1 Task 14: the book's "Your route" shows the plan's first 8 steps, so they keep the
  -- weighed greedy order. A backtrack detour: leaving for a stop over 1000 yd away while an
  -- objective or turn-in that could already be done lies within 500 yd of where the route leaves.
  it("the plan's first 8 steps make no backtrack detour", function()
    load(30)
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false } }), "QUEST_ACCEPTED")
    local steps = ns.Advisor.plan(STV).steps
    local N = ns.Tuning.ROUTE_SHOWN_STEPS
    local pickedUp, objectivesLeft = { [190] = true }, {}
    for _, s in ipairs(steps) do
      for _, a in ipairs(s.actions) do
        if a[2] == "objective" then objectivesLeft[a[1]] = (objectivesLeft[a[1]] or 0) + 1 end
      end
    end
    local function ready(a)
      if a[2] == "objective" then return pickedUp[a[1]] == true end
      if a[2] == "turnin" then return pickedUp[a[1]] == true and (objectivesLeft[a[1]] or 0) == 0 end
      return false
    end
    local firstBootyBay
    for i = 1, math.min(N, #steps) do
      local s = steps[i]
      if i > 1 then
        local from = steps[i - 1]
        if ns.Geo.distance(db, from, s) > 1000 then
          for j = i + 1, #steps do
            for _, a in ipairs(steps[j].actions) do
              assert.is_false(ready(a) and ns.Geo.distance(db, from, steps[j]) <= 500,
                string.format("step %d leaves %s:%s at %.1f, %.1f undone", i, a[1], a[2], steps[j].x, steps[j].y))
            end
          end
        end
      end
      if not firstBootyBay and yardsTo(s, BOOTY_BAY) < 300 then firstBootyBay = i end
      for _, a in ipairs(s.actions) do
        if a[2] == "pickup" then pickedUp[a[1]] = true end
        if a[2] == "objective" then objectivesLeft[a[1]] = objectivesLeft[a[1]] - 1 end
      end
    end
    -- the camp's own quests are done before the trip to Booty Bay
    local function stepOf(id, kind)
      for i, s in ipairs(steps) do
        for _, a in ipairs(s.actions) do if a[1] == id and a[2] == kind then return i end end
      end
    end
    assert.is_number(firstBootyBay)
    assert.is_true(stepOf(190, "turnin") < firstBootyBay)
    assert.is_true(stepOf(185, "turnin") < firstBootyBay)
    assert.same({}, env.errors)
  end)

  -- 0.6.1 Task 14: the book's "Your route" follows the same plan; its first row is the guide's
  -- target at every point, the panther area once both camp quests are taken.
  it("the book's Your route starts with the guide's target at every point", function()
    load(30)
    ns.UI.open()
    local box = fake.scrollBoxes[1]
    local function firstStep()
      for _, r in ipairs(box.rows) do
        if r.element.kind == "step" then return r.element.step end
      end
    end
    local function agrees()
      local t, s = Guide.target(), firstStep()
      assert.same({ t.mapID, t.x, t.y }, { s.place.mapID, s.place.x, s.place.y })
      assert.equal(t.questID, s.quests[1].questID)
      return t, s
    end
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false } }), "QUEST_ACCEPTED")
    local t = agrees()
    assert.same({ 185, "pickup" }, { t.questID, t.kind }) -- the nearest stop: Tiger Mastery, at the camp
    happen(player(30, CAMP, { [583] = true }, { [190] = { complete = false }, [185] = { complete = false } }),
      "QUEST_ACCEPTED")
    local s
    t, s = agrees()
    assert.same({ 190, "objective", 35.0, 14.2 }, { t.questID, t.kind, s.place.x, s.place.y }) -- the panthers
    assert.equal("Panther Mastery — objectives", box.rows[2].frame.laStep.lines[1].text:GetText())
    -- the camp's quests come before the trip to Booty Bay in the shown steps
    local seen = {}
    for _, r in ipairs(box.rows) do
      if r.element.kind == "step" then
        local step = r.element.step
        if yardsTo(step.place, BOOTY_BAY) < 300 then
          assert.is_true(seen["190turnin"] and seen["185turnin"], "Booty Bay before the camp's turn-ins")
        end
        for _, a in ipairs(step.actions) do seen[a[1] .. a[2]] = true end
      end
    end
    happen(player(30, { 35.0, 14.2 }, { [583] = true }, { [190] = { complete = true }, [185] = { complete = false } }))
    t = agrees()
    assert.same({ 190, "turnin" }, { t.questID, t.kind })
    assert.same({}, env.errors)
  end)

  it("at level 31 without Tiger Mastery, 191 taken: the next stop is 191's Panthers", function()
    load(31, { [185] = true })
    happen(player(31, CAMP, { [583] = true }, { [190] = { complete = false } }, { [185] = true }), "QUEST_ACCEPTED")
    local t = Guide.target()
    assert.same({ 190, "objective", 35.0, 14.2 }, { t.questID, t.kind, t.x, t.y })
    happen(player(31, { 35.0, 14.2 }, { [583] = true }, { [190] = { complete = true } }, { [185] = true }))
    t = Guide.target()
    assert.same({ 190, "turnin" }, { t.questID, t.kind })
    happen(player(31, CAMP, { [583] = true, [190] = true }, { [191] = { complete = false } }, { [185] = true }),
      "QUEST_TURNED_IN", "QUEST_ACCEPTED")
    t = Guide.target()
    assert.same({ 191, "objective", 1, 28.2, 16.6 }, { t.questID, t.kind, t.objectiveIndex, t.x, t.y })
    assert.same({}, env.errors)
  end)
end)
