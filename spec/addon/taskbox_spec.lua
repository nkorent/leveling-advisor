-- UI/TaskBox.lua: the pure task box model (design 2026-11-28, section 4). The frame that shows
-- it is the Leveling Advisor section since 0.7.0: spec/addon/section_spec.lua.
local ui = require("spec.helpers.ui")

describe("task box model", function()
  local ns, TaskBox

  before_each(function()
    ns = ui.load({ state = "S18" })
    TaskBox = ns.UI.TaskBox
  end)

  -- A stub db: quests by id, NPC names by id.
  local function mkdb(quests, npcs)
    return {
      quest = function(_, id) return quests[id] end,
      npc = function(_, id) return npcs[id] and { npcs[id] } or nil end,
    }
  end
  local NPCS = { [100] = "Marshal Dughan", [200] = "Bloodtusk Raider", [300] = "Gnoll Boss" }
  local function npcPlace(id) return { kind = 1, id = id, mapID = 1, x = 10, y = 20 } end
  local function q(id, name, extra)
    local t = { id = id, name = name, giver = npcPlace(100), turnIn = npcPlace(100) }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  local function task(...) return { actions = { ... } } end
  local function model(t, db, state, live) return TaskBox.model(t, db, state or {}, live or function() end) end

  it("1. NPC pickup", function()
    local db = mkdb({ [1] = q(1, "Fresh Start") }, NPCS)
    assert.same({ title = "Fresh Start", lines = { { text = "Pick up Fresh Start from Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }), db))
  end)

  it("2. object pickup has no mark", function()
    local db = mkdb({ [1] = q(1, "Wanted", { giver = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Wanted Poster" } }) }, NPCS)
    assert.same({ title = "Wanted", lines = { { text = "Pick up Wanted from Wanted Poster", done = false } } },
      model(task({ 1, "pickup" }), db))
  end)

  it("3. several pickups at one NPC: every name, no +N more", function()
    local qs = {}
    for i = 1, 5 do qs[i] = q(i, "Q" .. i) end
    local db = mkdb(qs, NPCS)
    assert.same({ title = "3 quests", words = "Pick up 3 quests from Marshal Dughan", lines = {
      { text = "Pick up Q1, Q2, Q3 from Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }), db))
    assert.same({ title = "5 quests", words = "Pick up 5 quests from Marshal Dughan", lines = {
      { text = "Pick up Q1, Q2, Q3, Q4, Q5 from Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }, { 4, "pickup" }, { 5, "pickup" }), db))
  end)

  -- one-line places (the compass, "Next:") read `words`: several quests are a count
  it("3a. several pickups: the line names them, `words` counts them (one-line places)", function()
    local qs = {}
    for i = 1, 5 do qs[i] = q(i, "Q" .. i) end
    local db = mkdb(qs, NPCS)
    local m = model(task({ 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }, { 4, "pickup" }), db)
    assert.equal("Pick up Q1, Q2, Q3, Q4 from Marshal Dughan", m.lines[1].text)
    assert.equal("Pick up 4 quests from Marshal Dughan", m.words)
    assert.is_nil(model(task({ 1, "pickup" }), db).words) -- one quest: the line is short already
    assert.equal("Pick up Q1 from Marshal Dughan", ns.UI.Model.boxWords({ { 1, "pickup" } }, {}, db))
    assert.equal("Pick up 4 quests from Marshal Dughan",
      ns.UI.Model.boxWords({ { 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }, { 4, "pickup" } }, {}, db))
  end)

  it("3b. pickups at two givers: one line each, own mark, words say \"here\"", function()
    local poster = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Wanted Poster" }
    local db = mkdb({ [1] = q(1, "Bounty A", { giver = poster }), [2] = q(2, "Bounty B", { giver = poster }),
      [3] = q(3, "Hats", { giver = npcPlace(200) }), [4] = q(4, "Fresh Start") }, NPCS)
    assert.same({ title = "4 quests", words = "Pick up 4 quests here", lines = {
      { text = "Pick up Bounty A, Bounty B from Wanted Poster", done = false },
      { text = "Pick up Hats from Bloodtusk Raider", mark = "Bloodtusk Raider", markID = 200, done = false },
      { text = "Pick up Fresh Start from Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }, { 3, "pickup" }, { 2, "pickup" }, { 4, "pickup" }), db))
    assert.equal("Pick up 4 quests here",
      ns.UI.Model.boxWords({ { 1, "pickup" }, { 3, "pickup" }, { 2, "pickup" }, { 4, "pickup" } }, {}, db))
  end)

  it("3c. turn-ins to two NPCs: a header per place, names under a place with several", function()
    local db = mkdb({ [1] = q(1, "A"), [2] = q(2, "B"), [3] = q(3, "C", { turnIn = npcPlace(200) }) }, NPCS)
    assert.same({ title = "3 quests", words = "Turn in 3 quests here", lines = {
      { text = "Turn in to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false },
      { text = "A", done = false }, { text = "B", done = false },
      { text = "Turn in C to Bloodtusk Raider", mark = "Bloodtusk Raider", markID = 200, done = false } } },
      model(task({ 1, "turnin" }, { 3, "turnin" }, { 2, "turnin" }), db))
    assert.equal("Turn in 3 quests here", ns.UI.Model.boxWords({ { 1, "turnin" }, { 3, "turnin" }, { 2, "turnin" } }, {}, db))
    assert.is_nil(model(task({ 1, "turnin" }, { 2, "turnin" }), db).words) -- one place: the header is the words
  end)

  it("3d. turn-ins to several places, one quest each: every line names its quest", function()
    local poster = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Old Crate" }
    local db = mkdb({ [1] = q(1, "A"), [2] = q(2, "B", { turnIn = npcPlace(200) }), [3] = q(3, "C", { turnIn = poster }) }, NPCS)
    assert.same({ title = "3 quests", words = "Turn in 3 quests here", lines = {
      { text = "Turn in A to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false },
      { text = "Turn in B to Bloodtusk Raider", mark = "Bloodtusk Raider", markID = 200, done = false },
      { text = "Turn in C at Old Crate", done = false } } },
      model(task({ 1, "turnin" }, { 2, "turnin" }, { 3, "turnin" }), db))
  end)

  it("4. turn-ins", function()
    local db = mkdb({ [1] = q(1, "Done Deal"),
      [2] = q(2, "Poster Deal", { turnIn = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Old Crate" } }) }, NPCS)
    assert.same({ title = "Done Deal", lines = { { text = "Turn in to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "turnin" }), db))
    assert.same({ title = "Poster Deal", lines = { { text = "Turn in at Old Crate", done = false } } },
      model(task({ 2, "turnin" }), db))
  end)

  local function objq(objs, extra)
    return q(1, "Hunt", { objectives = objs, objectiveText = (extra or {}).text })
  end

  it("5. objectives from data", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 3, id = 9, name = "Snuff", count = 15, from = { "Gnoll Boss" }, fromKind = 1 },
      { index = 3, kind = 2, id = 7, name = "Old Crate" },
      { index = 4, kind = 4, name = "Explore the cave" },
    }) }, NPCS)
    assert.same({ title = "Hunt", lines = {
      { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false,
        questID = 1, objectiveIndex = 1 },
      { text = "Collect Snuff", progress = "0/15", sub = "Drops from: Gnoll Boss", mark = "Gnoll Boss", done = false,
        questID = 1, objectiveIndex = 2, droppers = { "Gnoll Boss" }, dropperIds = {}, droppersMore = false },
      { text = "Look for Old Crate", done = false, questID = 1, objectiveIndex = 3 },
      { text = "Explore the cave", done = false, questID = 1, objectiveIndex = 4 } } },
      model(task({ 1, "objective" }), db))
  end)

  it("6. live progress; finished objectives are left out", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 2, id = 7, name = "Old Crate", count = 1 },
    }) }, NPCS)
    local live = function() return { { text = "Bloodtusk Raider slain: 3/10", numFulfilled = 3, numRequired = 10, finished = false } } end
    -- Old Crate is not in the live list: no count (the data's 0/1 would be a guess)
    assert.same({ title = "Hunt", lines = {
      { text = "Kill Bloodtusk Raider", progress = "3/10", mark = "Bloodtusk Raider", markID = 200, done = false,
        questID = 1, objectiveIndex = 1 },
      { text = "Look for Old Crate", done = false, questID = 1, objectiveIndex = 2 } } },
      model(task({ 1, "objective" }), db, nil, live))
    local fin = function() return { { text = "Bloodtusk Raider slain: 10/10", numFulfilled = 10, numRequired = 10, finished = true } } end
    assert.same({ title = "Hunt", lines = { { text = "Look for Old Crate", done = false, questID = 1, objectiveIndex = 2 } } },
      model(task({ 1, "objective" }), db, nil, fin))
  end)

  it("6b. a live count read from the objective text alone, count last or first", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 3, id = 9, name = "Snuff", count = 15 },
    }) }, NPCS)
    local live = function() return { { text = "Bloodtusk Raider slain: 4/10" }, { text = "7/15 Snuff" } } end
    assert.same({ title = "Hunt", lines = {
      { text = "Kill Bloodtusk Raider", progress = "4/10", mark = "Bloodtusk Raider", markID = 200, done = false,
        questID = 1, objectiveIndex = 1 },
      { text = "Collect Snuff", progress = "7/15", done = false, questID = 1, objectiveIndex = 2 } } },
      model(task({ 1, "objective" }), db, nil, live))
  end)

  it("7. objectiveIndex puts that objective first", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 2, id = 7, name = "Old Crate" },
    }) }, NPCS)
    local kill = { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false,
      questID = 1, objectiveIndex = 1 }
    local crate = { text = "Look for Old Crate", done = false, questID = 1, objectiveIndex = 2 }
    assert.same({ title = "Hunt", lines = { crate, kill } },
      model({ actions = { { 1, "objective" } }, objectiveIndex = 2 }, db))
    -- an index no objective has keeps the data's order
    assert.same({ title = "Hunt", lines = { kill, crate } },
      model({ actions = { { 1, "objective" } }, objectiveIndex = 9 }, db))
  end)

  it("8. the first open action decides", function()
    local db = mkdb({ [1] = q(1, "A"), [2] = q(2, "B") }, NPCS)
    local state = { log = { [1] = { complete = false } } }
    assert.same({ title = "B", lines = { { text = "Turn in to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }, { 2, "turnin" }), db, state))
  end)

  -- 0.6.1 Task 13: an objective action with its own index (a route step's third element) is
  -- done once that objective is finished, as the route counts it. The task's objectiveIndex
  -- only orders the lines (a mini map point's task keeps the whole-quest rule).
  it("8b. an objective action with its index is done once its objective is finished", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 2, id = 7, name = "Old Crate" },
    }) }, NPCS)
    local state = { log = { [1] = { complete = false, objectives = { [2] = { have = 1, need = 1, finished = true } } } } }
    -- the lines come from the live list (none here), so both objectives show while the box stays
    local kill = { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false,
      questID = 1, objectiveIndex = 1 }
    local crate = { text = "Look for Old Crate", done = false, questID = 1, objectiveIndex = 2 }
    assert.is_nil(model({ actions = { { 1, "objective", 2 } } }, db, state))
    assert.same({ title = "Hunt", lines = { kill, crate } }, model({ actions = { { 1, "objective", 1 } } }, db, state))
    assert.same({ title = "Hunt", lines = { crate, kill } },
      model({ actions = { { 1, "objective" } }, objectiveIndex = 2 }, db, state))
    assert.same({ title = "Hunt", lines = { kill, crate } }, model(task({ 1, "objective" }), db, state))
    -- a step with two objectives there: one finished, the box stays for the other
    assert.same({ title = "Hunt", lines = { crate, kill } },
      model({ actions = { { 1, "objective", 2 }, { 1, "objective", 1 } }, objectiveIndex = 2 }, db, state))
  end)

  it("9. everything done gives nil", function()
    local db = mkdb({ [1] = q(1, "A") }, NPCS)
    assert.is_nil(model(task({ 1, "pickup" }), db, { completed = { [1] = true } }))
    assert.is_nil(TaskBox.model(nil, db, {}, function() end))
  end)

  it("10. no data gives the waypoint line, flagged as the fallback", function()
    local db = mkdb({ [1] = q(1, "A", { giver = npcPlace(999) }), [2] = q(2, "B") }, NPCS)
    assert.same({ title = "A", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 1, "pickup" }), db))
    assert.same({ title = "B", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 2, "objective" }), db))
  end)

  it("10b. an unknown turn-in NPC, or no turn-in place, gives the waypoint line", function()
    -- false stands for no place (q() cannot set a field to nil)
    local db = mkdb({ [1] = q(1, "A", { turnIn = npcPlace(999) }), [2] = q(2, "B", { turnIn = false }) }, NPCS)
    assert.same({ title = "A", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 1, "turnin" }), db))
    assert.same({ title = "B", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 2, "turnin" }), db))
  end)

  it("10c. a quest the data has no row for gives the waypoint line under \"Quest\"", function()
    assert.same({ title = "Quest", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 42, "pickup" }), mkdb({}, NPCS)))
  end)

  it("11. a talk-to objective", function()
    local db = mkdb({ [1] = objq({ { index = 1, kind = 1, id = 100, name = "Marshal Dughan" } },
      { text = "Speak with Marshal Dughan." }) }, NPCS)
    assert.same({ title = "Hunt", lines = { { text = "Talk to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false,
      questID = 1, objectiveIndex = 1 } } },
      model(task({ 1, "objective" }), db))
  end)

  -- Review T5: the data's count only while the quest has no live list (not in the log).
  it("12. data counts only without a live list, and never 0/0", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 1, id = 300, name = "Gnoll Boss", count = 0 },
      { index = 3, kind = 3, id = 9, name = "Snuff" },
    }) }, NPCS)
    local function progress(live)
      local out = {}
      for i, l in ipairs(model(task({ 1, "objective" }), db, nil, live).lines) do out[i] = l.progress or false end
      return out
    end
    assert.same({ "0/10", false, false }, progress(function() return nil end))
    assert.same({ false, false, false }, progress(function() return {} end))
    assert.same({ false, false, false }, progress(function()
      return { { text = "Something else: 1/4", numFulfilled = 1, numRequired = 4 } }
    end))
    assert.same({ "2/10", false, false }, progress(function()
      return { { text = "Bloodtusk Raider slain: 2/10", numFulfilled = 2, numRequired = 10 } }
    end))
  end)

  -- Design section 4: "Kind 4 gives the live objective text, or else the objective name."
  it("13. a kind-4 objective shows the live objective text, else its name", function()
    local db = mkdb({ [1] = objq({ { index = 1, kind = 4, id = 5, name = "Peons Awoken" } }) }, NPCS)
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken", done = false, questID = 1, objectiveIndex = 1 } } },
      model(task({ 1, "objective" }), db))
    local live = function()
      return { { text = "Peons Awoken: 3/5", type = "event", numFulfilled = 3, numRequired = 5, finished = false } }
    end
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken: 3/5", done = false, questID = 1, objectiveIndex = 1 } } },
      model(task({ 1, "objective" }), db, nil, live))
    -- a live list without it, or a live entry without text: the name
    local other = function() return { { text = "Something else: 1/4", numFulfilled = 1, numRequired = 4 } } end
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken", done = false, questID = 1, objectiveIndex = 1 } } },
      model(task({ 1, "objective" }), db, nil, other))
    -- done: left out, as every objective
    local done = function()
      return { { text = "Peons Awoken: 5/5", type = "event", numFulfilled = 5, numRequired = 5, finished = true } }
    end
    assert.same({ title = "Hunt", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
      model(task({ 1, "objective" }), db, nil, done))
  end)

  it("14. a line has one shape with or without a name resolver: markID comes with mark", function()
    local db = mkdb({ [1] = q(1, "Fresh Start"), [2] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 3, id = 9, name = "Snuff", count = 15, from = { "Gnoll Boss" }, fromKind = 1 },
    }) }, NPCS)
    local same = function(_, _, fallback) return fallback end
    for _, t in ipairs({ task({ 1, "pickup" }), task({ 1, "turnin" }), task({ 2, "objective" }) }) do
      local plain = model(t, db)
      assert.same(TaskBox.model(t, db, {}, function() end, same), plain)
      assert.is_number(plain.lines[1].markID)
    end
    -- a drop source without an NPC ID: the mark, and no markID
    local m = model(task({ 2, "objective" }), db)
    assert.equal("Gnoll Boss", m.lines[2].mark)
    assert.is_nil(m.lines[2].markID)
  end)

  -- 0.7.0 Task 5: a Turn-in journey's travel step (task.travel = { kind, to, label }). The title
  -- says the ride; the section's place line (where it starts) follows it.
  describe("15. a journey's travel step", function()
    local ZONES = { [1432] = { name = "Loch Modan" } }
    local db = mkdb({}, NPCS)
    db.zone = function(_, id) return ZONES[id] end
    local function travel(kind, label, names, to, departure)
      return TaskBox.model({ travel = { kind = kind, to = to or 1432, label = label, departure = departure } }, db, {},
        nil, names)
    end

    it("is titled from its kind and the zone it leads to", function()
      for kind, title in pairs({
        boat = "Take the boat to Loch Modan", zeppelin = "Take the zeppelin to Loch Modan",
        tram = "Take the tram to Loch Modan", portal = "Take the portal to Loch Modan", swim = "Swim to Loch Modan",
      }) do
        assert.same({ title = title, lines = {} }, travel(kind, "Loch Modan"))
      end
    end)

    -- 0.9.0 Task 2e: first to the flight master the flight leaves from (the waypoint), then the
    -- flight; one step, done when it lands.
    it("a flight: to the flight master it leaves from, then the flight (the client's names)", function()
      assert.same({ title = "Go to the flight master in Ironforge, Dun Morogh",
        lines = { { text = "Fly to Thelsamar, Loch Modan", done = false } },
        words = "Go to the flight master in Ironforge, fly to Thelsamar" },
        travel("flight", "Thelsamar, Loch Modan", nil, nil, "Ironforge, Dun Morogh"))
      assert.same({ title = "Go to the flight master in Ironforge, Dun Morogh",
        lines = { { text = "Fly to Loch Modan", done = false } },
        words = "Go to the flight master in Ironforge, fly to Loch Modan" }, travel("flight", nil, nil, nil, "Ironforge, Dun Morogh"))
      -- without the flight master's place (a ride planned before 0.9.0's words): the flight alone
      assert.same({ title = "Fly to Thelsamar, Loch Modan", lines = {} }, travel("flight", "Thelsamar, Loch Modan", nil, nil, ""))
    end)

    it("a flight names its end point, the Hearthstone the bind (the client's names)", function()
      assert.same({ title = "Fly to Thelsamar, Loch Modan", lines = {} }, travel("flight", "Thelsamar, Loch Modan"))
      assert.same({ title = "Use your Hearthstone (Thelsamar)", lines = {} }, travel("hearth", "Thelsamar"))
      -- without one, the zone's name
      assert.same({ title = "Fly to Loch Modan", lines = {} }, travel("flight", nil))
      assert.same({ title = "Use your Hearthstone (Loch Modan)", lines = {} }, travel("hearth", ""))
    end)

    it("takes the zone's name from the resolver (the client's language), else the label", function()
      local names = function(kind, id, fallback)
        if kind == "zone" and id == 1432 then return "Loch Modan (client)" end
        return fallback
      end
      assert.same({ title = "Take the boat to Loch Modan (client)", lines = {} }, travel("boat", "Loch Modan", names))
      -- a zone the data does not have: the plan's label, else the map ID
      assert.same({ title = "Swim to Zephras Isle", lines = {} }, travel("swim", "Zephras Isle", nil, 2521))
      assert.same({ title = "Swim to map 2521", lines = {} }, travel("swim", nil, nil, 2521))
    end)

    it("an unknown kind goes to the waypoint, named", function()
      assert.same({ title = "Loch Modan", lines = { { text = "Go to the waypoint", done = false } }, fallback = true },
        travel("balloon", "Loch Modan"))
    end)
  end)
end)
