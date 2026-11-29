-- UI/TaskBox.lua: the pure task box model (design 2026-11-28, section 4).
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
    assert.same({ title = "Fresh Start", lines = { { text = "Talk to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
      model(task({ 1, "pickup" }), db))
  end)

  it("2. object pickup has no mark", function()
    local db = mkdb({ [1] = q(1, "Wanted", { giver = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Wanted Poster" } }) }, NPCS)
    assert.same({ title = "Wanted", lines = { { text = "Look for Wanted Poster", done = false } } },
      model(task({ 1, "pickup" }), db))
  end)

  it("3. several pickups at one NPC", function()
    local qs = {}
    for i = 1, 5 do qs[i] = q(i, "Q" .. i) end
    local db = mkdb(qs, NPCS)
    assert.same({ title = "3 quests", lines = {
      { text = "Talk to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false },
      { text = "Q1", done = false }, { text = "Q2", done = false }, { text = "Q3", done = false } } },
      model(task({ 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }), db))
    assert.same({ title = "5 quests", lines = {
      { text = "Talk to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false },
      { text = "Q1", done = false }, { text = "Q2", done = false }, { text = "Q3", done = false },
      { text = "+2 more", done = false } } },
      model(task({ 1, "pickup" }, { 2, "pickup" }, { 3, "pickup" }, { 4, "pickup" }, { 5, "pickup" }), db))
  end)

  it("3b. several pickups at one object: no mark; another object's quest is not in the group", function()
    local poster = { kind = 2, id = 5, mapID = 1, x = 1, y = 2, name = "Wanted Poster" }
    local db = mkdb({ [1] = q(1, "Bounty A", { giver = poster }), [2] = q(2, "Bounty B", { giver = poster }),
      [3] = q(3, "Bounty C", { giver = { kind = 2, id = 6, mapID = 1, x = 1, y = 2, name = "Old Crate" } }),
      [4] = q(4, "Fresh Start") }, NPCS)
    assert.same({ title = "2 quests", lines = { { text = "Look for Wanted Poster", done = false },
      { text = "Bounty A", done = false }, { text = "Bounty B", done = false } } },
      model(task({ 1, "pickup" }, { 3, "pickup" }, { 2, "pickup" }, { 4, "pickup" }), db))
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
      { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false },
      { text = "Collect Snuff", progress = "0/15", sub = "Drops from: Gnoll Boss", mark = "Gnoll Boss", done = false },
      { text = "Look for Old Crate", done = false },
      { text = "Explore the cave", done = false } } },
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
      { text = "Kill Bloodtusk Raider", progress = "3/10", mark = "Bloodtusk Raider", markID = 200, done = false },
      { text = "Look for Old Crate", done = false } } },
      model(task({ 1, "objective" }), db, nil, live))
    local fin = function() return { { text = "Bloodtusk Raider slain: 10/10", numFulfilled = 10, numRequired = 10, finished = true } } end
    assert.same({ title = "Hunt", lines = { { text = "Look for Old Crate", done = false } } },
      model(task({ 1, "objective" }), db, nil, fin))
  end)

  it("6b. a live count read from the objective text alone, count last or first", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 3, id = 9, name = "Snuff", count = 15 },
    }) }, NPCS)
    local live = function() return { { text = "Bloodtusk Raider slain: 4/10" }, { text = "7/15 Snuff" } } end
    assert.same({ title = "Hunt", lines = {
      { text = "Kill Bloodtusk Raider", progress = "4/10", mark = "Bloodtusk Raider", markID = 200, done = false },
      { text = "Collect Snuff", progress = "7/15", done = false } } },
      model(task({ 1, "objective" }), db, nil, live))
  end)

  it("7. objectiveIndex puts that objective first", function()
    local db = mkdb({ [1] = objq({
      { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 10 },
      { index = 2, kind = 2, id = 7, name = "Old Crate" },
    }) }, NPCS)
    local kill = { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false }
    local crate = { text = "Look for Old Crate", done = false }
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
    local kill = { text = "Kill Bloodtusk Raider", progress = "0/10", mark = "Bloodtusk Raider", markID = 200, done = false }
    local crate = { text = "Look for Old Crate", done = false }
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
    assert.same({ title = "Hunt", lines = { { text = "Talk to Marshal Dughan", mark = "Marshal Dughan", markID = 100, done = false } } },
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
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken", done = false } } },
      model(task({ 1, "objective" }), db))
    local live = function()
      return { { text = "Peons Awoken: 3/5", type = "event", numFulfilled = 3, numRequired = 5, finished = false } }
    end
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken: 3/5", done = false } } },
      model(task({ 1, "objective" }), db, nil, live))
    -- a live list without it, or a live entry without text: the name
    local other = function() return { { text = "Something else: 1/4", numFulfilled = 1, numRequired = 4 } } end
    assert.same({ title = "Hunt", lines = { { text = "Peons Awoken", done = false } } },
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
end)

-- UI/TaskBox.lua: the frame (design 2026-11-28, section 4; "Calls settled" 9; Amendment A).
describe("task box frame", function()
  local PREFIX = "|cffffd100Leveling Advisor:|r "
  local INSECURE = "InsecureActionButtonTemplate"
  local NO_GUIDE = { settings = { guide = false } } -- no guide waypoint of its own
  local KILL = "Marine Tidehunter"
  local GIVER = "Sentinel Shaya" -- quest 4763's giver
  local EVENTS = { "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }

  -- Quest 966 (in the S18 log) gets one kill objective: 10 Marine Tidehunters.
  local function withKill(data)
    data.quests[966][26] = { { 1, 3371, KILL, 10 } }
  end

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.chardb = opts.chardb or NO_GUIDE
    opts.patch = opts.patch or withKill
    local ns, env, fake, out = ui.load(opts)
    fake.flush()
    return ns, env, fake, out, ns.UI.TaskBox
  end

  -- S18 with Beached Sea Creature (4730) turned in and Aquatic Form (5061) done: the guide's
  -- first step is 4763's pickup at the player's feet (in S18 itself the route weighs 4730's
  -- turn-in and 5061's pickup first, 0.6.1 Task 13).
  local G18 = ui.with("S18", { log = { [966] = { complete = false } },
    completed = { [4762] = true, [965] = true, [4730] = true, [5061] = true } })

  -- The quest log's live count for the kill objective.
  local function kills(fake, have)
    fake.setLog(966, { complete = have >= 10, objectives = { { text = KILL .. " slain: " .. have .. "/10",
      type = "monster", finished = have >= 10, numFulfilled = have, numRequired = 10 } } })
  end

  local function waypoint(ns, actions, x, y)
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = x or 56.0, y = y or 26.0, quests = {},
      task = { actions = actions } }, { quiet = true }))
  end

  -- Our waypoint for 966's objectives, with `have` kills in the log.
  local function killWaypoint(ns, fake, have)
    kills(fake, have)
    waypoint(ns, { { 966, "objective" } })
    fake.flush()
  end

  local function shownCovers(fake)
    return fake.findAll(function(w) return w.template == INSECURE and w:IsShown() end)
  end

  local function said(out, line)
    for _, l in ipairs(out) do if l == line then return true end end
    return false
  end

  it("is a plain named frame on UIParent, hidden without our waypoint", function()
    local ns, env, fake, _, TaskBox = load()
    local box = TaskBox.frame
    assert.equal("LevelingAdvisorTaskBox", box:GetName())
    assert.equal(box, env.LevelingAdvisorTaskBox)
    assert.equal(env.UIParent, box:GetParent())
    assert.is_false((box:IsProtected()))
    assert.is_false(box:IsShown())
    assert.equal(240, box:GetWidth())
    assert.is_true(box.clamped)
    assert.is_true(box.movable)
    assert.same({}, env.errors)
  end)

  it("shows the task of our waypoint", function()
    local ns, env, fake, _, TaskBox = load({ worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    local pin
    for _, p in ipairs(wm.pins) do
      for _, q in ipairs(p.entry and p.entry.quests or {}) do
        if q.id == 4763 and q.kind == "pickup" then pin = p end
      end
    end
    assert.is_truthy(pin)
    pin:GetScript("OnMouseUp")(pin, "LeftButton", true)
    fake.flush()
    assert.is_true(TaskBox.frame:IsShown())
    assert.is_true(fake.visible(fake.text("Talk to " .. GIVER)))
    assert.is_true(fake.visible(fake.text("The Blackwood Corrupted")))
    local caption = fake.text("Leveling Advisor")
    assert.is_true(fake.visible(caption))
    assert.equal(TaskBox.frame, caption:GetParent())
    assert.equal("GameFontNormalSmall", caption:GetFontObject())
    assert.same({ 0.62, 0.62, 0.62 }, { caption:GetTextColor() })
    local line = TaskBox.frame.lines[1]
    assert.equal("-", line.dash:GetText())
    assert.is_true(line.dash:IsVisible())
    assert.equal("GameFontHighlightSmall", line.text:GetFontObject())
    assert.equal("GameFontNormal", TaskBox.frame.title:GetFontObject())
    -- the NPC's [✖]: the chosen marker's icon, 14 px, with a cover over it
    assert.is_true(line.icon:IsVisible())
    assert.equal(ns.UI.Mark.icon(7), line.icon:GetTexture())
    assert.same({ 14, 14 }, { line.iconFrame:GetSize() })
    local cover = ns.UI.Mark.covering(line.icon)
    assert.is_truthy(cover)
    assert.equal(ns.UI.Mark.macro(GIVER), cover:GetAttribute("macrotext1"))
    assert.same({}, env.errors)
  end)

  it("hides when the waypoint is replaced or the setting is off", function()
    local ns, env, fake, _, TaskBox = load()
    local box = TaskBox.frame
    killWaypoint(ns, fake, 3)
    assert.is_true(box:IsShown())
    fake.setUserWaypoint(1439, 0.50, 0.50) -- the player's own
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_false(box:IsShown())
    assert.equal(0, #shownCovers(fake))
    killWaypoint(ns, fake, 3)
    assert.is_true(box:IsShown())
    ns.Settings.set("taskBox", false)
    fake.flush()
    assert.is_false(box:IsShown())
    assert.equal(0, #shownCovers(fake))
    ns.Settings.set("taskBox", true)
    fake.flush()
    assert.is_true(box:IsShown())
    assert.same({}, env.errors)
  end)

  it("a hide under the mouse takes the cover and its tooltip with it", function()
    local ns, env, fake, _, TaskBox = load()
    killWaypoint(ns, fake, 3)
    local cover = ns.UI.Mark.covering(TaskBox.frame.lines[1].icon)
    fake.enter(cover)
    assert.is_true(fake.tooltip:IsShown())
    ns.MapPins.releaseOurs()
    fake.flush()
    assert.is_false(TaskBox.frame:IsShown())
    assert.is_false(cover:IsShown())
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, env.errors)
  end)

  it("swaps content without hiding when the guide moves on", function()
    local ns, env, fake, _, TaskBox = load()
    local box = TaskBox.frame
    local hide = ui.spy(box, "Hide")
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1) -- A
    waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0) -- B, before A's refresh ran
    fake.flush()
    assert.equal(0, hide.n)
    assert.is_true(box:IsShown())
    assert.is_true(fake.visible(fake.text("Turn in to " .. KILL)))
    assert.is_nil(fake.text("Talk to " .. GIVER))
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1) -- and on to A
    fake.flush()
    assert.equal(0, hide.n)
    assert.is_true(fake.visible(fake.text("Talk to " .. GIVER)))
    assert.is_nil(fake.text("Turn in to " .. KILL))
    assert.equal(GIVER, ns.UI.Mark.covering(box.lines[1].icon).laName)
    assert.same({}, env.errors)
  end)

  it("refreshes are throttled", function()
    local ns, env, fake, _, TaskBox = load()
    local after = ui.spy(env.C_Timer, "After")
    TaskBox.refresh()
    TaskBox.refresh()
    TaskBox.refresh()
    assert.equal(1, after.n)
    assert.equal(0.25, after.calls[1][1])
    fake.flush()
    TaskBox.refresh()
    assert.equal(2, after.n)
    assert.same({}, env.errors)
  end)

  it("[✖] gets a cover out of combat and none in combat", function()
    local ns, env, fake, _, TaskBox = load()
    local Mark = ns.UI.Mark
    killWaypoint(ns, fake, 3)
    local line = TaskBox.frame.lines[1]
    assert.equal("Kill " .. KILL, line.text:GetText())
    assert.equal("3/10", line.progress:GetText())
    assert.equal(1, line.icon:GetAlpha())
    local cover = Mark.covering(line.icon)
    assert.is_truthy(cover)
    assert.equal(line.iconFrame, cover:GetParent())
    assert.equal(line.icon, cover.allPoints)
    assert.equal(Mark.macro(KILL), cover:GetAttribute("macrotext1"))
    fake.enter(cover)
    assert.equal("Click: mark " .. KILL .. " " .. Mark.iconText(), fake.tooltip.lines[1][1])
    assert.equal(cover, fake.tooltip:GetOwner())
    fake.leave(cover)
    assert.is_false(fake.tooltip:IsShown())

    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    assert.equal(0.4, line.icon:GetAlpha()) -- dimmed at once
    kills(fake, 4)
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
    assert.equal("4/10", line.progress:GetText())
    assert.is_true(line.icon:IsVisible())
    assert.equal(0.4, line.icon:GetAlpha())
    assert.is_nil(Mark.covering(line.icon))
    assert.equal(0, #shownCovers(fake))
    fake.enter(line.iconFrame) -- no cover in combat: the icon itself
    assert.equal("Marking is off in combat", fake.tooltip.lines[1][1])
    fake.leave(line.iconFrame)
    assert.is_false(fake.tooltip:IsShown())
    assert.equal(0, #fake.blocked)

    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    assert.is_truthy(Mark.covering(line.icon))
    assert.equal(1, line.icon:GetAlpha())
    assert.equal(0, #fake.blocked)
    assert.same({}, env.errors)
  end)

  it("[✖] only for a name Mark can carry; the icon follows the marker setting", function()
    local ns, env, fake, _, TaskBox = load({ patch = function(data)
      withKill(data)
      data.npcs[3371][1] = "Tidehunter [Elite]" -- 4730's turn-in NPC: the macro refuses it
    end })
    local Mark = ns.UI.Mark
    waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
    fake.flush()
    local line = TaskBox.frame.lines[1]
    assert.is_true(fake.visible(fake.text("Turn in to Tidehunter [Elite]")))
    assert.is_false(line.iconFrame:IsShown())
    assert.is_nil(Mark.covering(line.icon))
    waypoint(ns, { { 1081, "objective" } }, 35.0, 47.0) -- no objective data
    fake.flush()
    assert.is_true(fake.visible(fake.text("Go to the waypoint")))
    assert.is_false(line.iconFrame:IsShown())
    assert.equal(0, #shownCovers(fake))
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
    fake.flush()
    ns.Settings.set("markerIcon", 8)
    fake.flush()
    assert.equal(Mark.icon(8), line.icon:GetTexture())
    assert.equal(Mark.macro(GIVER), Mark.covering(line.icon):GetAttribute("macrotext1"))
    assert.same({}, env.errors)
  end)

  it("lays out progress on the right, done lines green and the sub line grey", function()
    local ns, env, fake, _, TaskBox = load()
    TaskBox.model = function() -- one of each look
      return { title = "Hunt", lines = {
        { text = "Collect Snuff", progress = "2/15", sub = "Drops from: Gnoll Boss", done = false },
        { text = "Kill " .. KILL, progress = "10/10", done = true },
      } }
    end
    killWaypoint(ns, fake, 3)
    local a, b = TaskBox.frame.lines[1], TaskBox.frame.lines[2]
    assert.equal("Collect Snuff", a.text:GetText())
    assert.equal("RIGHT", a.progress.justifyH)
    assert.equal("TOPRIGHT", (a.progress:GetPoint(1)))
    assert.is_true(fake.visible(fake.text("Drops from: Gnoll Boss")))
    assert.same({ 0.62, 0.62, 0.62 }, { a.sub:GetTextColor() })
    assert.same({ 0.1, 1, 0.1 }, { b.text:GetTextColor() })
    assert.same({ 0.1, 1, 0.1 }, { b.progress:GetTextColor() })
    assert.is_false(b.sub:IsShown())
    assert.is_true(TaskBox.frame:GetHeight() > 0)
    -- one line again: the second row is hidden
    TaskBox.model = function() return { title = "Hunt", lines = { { text = "Look around", done = false } } } end
    TaskBox.refresh()
    fake.flush()
    assert.is_false(b.text:IsShown())
    assert.is_false(b.dash:IsShown())
    assert.is_false(a.progress:IsShown())
    assert.is_false(a.sub:IsShown())
    assert.same({}, env.errors)
  end)

  it("default position is above the quest tracker; drag is saved; reset restores", function()
    local tracker = { name = "ObjectiveTrackerFrame" }
    local ns, env, fake, out, TaskBox = load({ globals = { ObjectiveTrackerFrame = tracker } })
    local box = TaskBox.frame
    assert.equal(1, box:GetNumPoints())
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { box:GetPoint(1) })
    -- dragged by the caption and title rows, with the left button
    local header = box.header
    assert.equal(box, header:GetParent())
    assert.same({ "LeftButton" }, header.drag)
    assert.is_true(header.mouse)
    header:GetScript("OnDragStart")(header, "LeftButton")
    assert.is_true(box.moving)
    box:ClearAllPoints() -- where the client leaves it
    box:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500)
    header:GetScript("OnDragStop")(header)
    assert.is_false(box.moving)
    local saved = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 }
    assert.same(saved, ns.Settings.get("taskBoxPos"))
    assert.same(saved, ns.db.settings.taskBoxPos) -- per account
    ns.Slash.handle("box reset")
    assert.is_nil(ns.Settings.get("taskBoxPos"))
    assert.equal(1, box:GetNumPoints())
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { box:GetPoint(1) })
    assert.equal(PREFIX .. "Waypoint box moved back to its default spot.", out[#out])
    assert.same({}, env.errors)
  end)

  -- Spec ruling 6 (0.6.1): above the quest tracker, unless that spot overlaps MinimapCluster;
  -- then left of the tracker's top. Fail-soft without either frame or their positions.
  it("default position is left of the tracker's top when the spot above it overlaps the minimap", function()
    -- a frame at a screen rectangle (left, right, top, bottom), effective scale `scale`
    local function at(name, l, r, t, b, scale)
      return { name = name, GetLeft = function() return l end, GetRight = function() return r end,
        GetTop = function() return t end, GetBottom = function() return b end,
        GetEffectiveScale = function() return scale or 1 end }
    end
    -- the default UI: the minimap right above the tracker, so the box above it would cover it
    local tracker = at("ObjectiveTrackerFrame", 1650, 1900, 800, 300)
    local cluster = at("MinimapCluster", 1700, 1920, 1080, 830)
    local _, env, fake, out, TaskBox = load({ globals = { ObjectiveTrackerFrame = tracker, MinimapCluster = cluster } })
    local box = TaskBox.frame
    assert.equal(1, box:GetNumPoints())
    assert.same({ "TOPRIGHT", tracker, "TOPLEFT", -10, 0 }, { box:GetPoint(1) })
    -- the minimap well above the box's spot: above the tracker
    local high = at("MinimapCluster", 1700, 1920, 1080, 950)
    local _, _, _, _, TaskBox2 = load({ globals = { ObjectiveTrackerFrame = tracker, MinimapCluster = high } })
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { TaskBox2.frame:GetPoint(1) })
    -- the minimap beside the spot (to its left): above the tracker
    local beside = at("MinimapCluster", 1200, 1600, 1080, 700)
    local _, _, _, _, TaskBox3 = load({ globals = { ObjectiveTrackerFrame = tracker, MinimapCluster = beside } })
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { TaskBox3.frame:GetPoint(1) })
    -- a scaled tracker: compared on the screen (top 400 * 2 = 800, under the minimap's 830)
    local scaled = at("ObjectiveTrackerFrame", 825, 950, 400, 150, 2)
    local _, _, _, _, TaskBox4 = load({ globals = { ObjectiveTrackerFrame = scaled, MinimapCluster = cluster } })
    assert.same({ "TOPRIGHT", scaled, "TOPLEFT", -10, 0 }, { TaskBox4.frame:GetPoint(1) })
    -- no minimap cluster, or one without a position: above the tracker
    local _, _, _, _, TaskBox5 = load({ globals = { ObjectiveTrackerFrame = tracker } })
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { TaskBox5.frame:GetPoint(1) })
    local _, env6, _, _, TaskBox6 = load({ globals = { ObjectiveTrackerFrame = tracker,
      MinimapCluster = { name = "MinimapCluster" } } })
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { TaskBox6.frame:GetPoint(1) })
    -- no tracker: the top right of the screen, whatever the minimap
    local _, env7, _, _, TaskBox7 = load({ globals = { MinimapCluster = cluster } })
    assert.same({ "TOPRIGHT", env7.UIParent, "TOPRIGHT", -80, -260 }, { TaskBox7.frame:GetPoint(1) })
    -- /advisor box reset goes back to the same default
    local ns8, env8, _, _, TaskBox8 = load({ db = { settings = { taskBoxPos = { point = "TOPLEFT", x = 1, y = 2 } } },
      globals = { ObjectiveTrackerFrame = tracker, MinimapCluster = cluster } })
    ns8.Slash.handle("box reset")
    assert.same({ "TOPRIGHT", tracker, "TOPLEFT", -10, 0 }, { TaskBox8.frame:GetPoint(1) })
    for _, e in ipairs({ env, env6, env7, env8 }) do assert.same({}, e.errors) end
  end)

  -- Fix round 1: Edit Mode may move the tracker or the minimap after login.
  it("the default spot is worked out again on PLAYER_ENTERING_WORLD and EDIT_MODE_LAYOUTS_UPDATED", function()
    -- frames whose screen rectangle a spec can move
    local function movable(name, rect)
      return { name = name, GetLeft = function() return rect.l end, GetRight = function() return rect.r end,
        GetTop = function() return rect.t end, GetBottom = function() return rect.b end }
    end
    local mini = { l = 1700, r = 1920, t = 1080, b = 830 }
    local tracker = movable("ObjectiveTrackerFrame", { l = 1650, r = 1900, t = 800, b = 300 })
    local ns, env, fake, _, TaskBox = load({ globals = { ObjectiveTrackerFrame = tracker,
      MinimapCluster = movable("MinimapCluster", mini) } })
    local box = TaskBox.frame
    local LEFT, ABOVE = { "TOPRIGHT", tracker, "TOPLEFT", -10, 0 }, { "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }
    assert.same(LEFT, { box:GetPoint(1) })
    mini.b = 950 -- the minimap moved up, out of the way
    ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
    assert.same(ABOVE, { box:GetPoint(1) })
    mini.b = 830
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true)
    assert.same(LEFT, { box:GetPoint(1) })
    -- in combat it waits for the end of the fight
    mini.b = 950
    fake.combat(true)
    ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
    assert.same(LEFT, { box:GetPoint(1) })
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same(ABOVE, { box:GetPoint(1) })
    -- a dragged spot stays where it is
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500)
    box.header:GetScript("OnDragStop")(box.header)
    mini.b = 830
    ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
    ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { box:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("without the quest tracker it sits at the top right; a saved spot is restored at login", function()
    local _, env, _, _, TaskBox = load()
    assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { TaskBox.frame:GetPoint(1) })
    local pos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 }
    local _, env2, _, _, TaskBox2 = load({ db = { settings = { taskBoxPos = pos } },
      globals = { ObjectiveTrackerFrame = { name = "ObjectiveTrackerFrame" } } })
    assert.equal(1, TaskBox2.frame:GetNumPoints())
    assert.same({ "TOPLEFT", env2.UIParent, "BOTTOMLEFT", 100, 500 }, { TaskBox2.frame:GetPoint(1) })
    assert.same({}, env2.errors)
  end)

  it("the box refreshes on quest log changes", function()
    local ns, env, fake, _, TaskBox = load()
    killWaypoint(ns, fake, 3)
    local line = TaskBox.frame.lines[1]
    assert.equal("3/10", line.progress:GetText())
    for i, event in ipairs(EVENTS) do
      kills(fake, 3 + i)
      ns.Events.dispatch(event)
      fake.flush()
      assert.equal((3 + i) .. "/10", line.progress:GetText(), event)
    end
    assert.same({}, env.errors)
  end)

  describe("follows Show on Map for a quest in the log", function()
    it("shows the objectives, hides when another quest is tracked, and the latest choice wins", function()
      local ns, env, fake, _, TaskBox = load()
      kills(fake, 3)
      assert.is_true(ns.UI.Nav.showQuest(966))
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      assert.is_true(fake.visible(fake.text("Kill " .. KILL)))
      assert.equal("3/10", TaskBox.frame.lines[1].progress:GetText())
      -- a waypoint of ours: the client super-tracks it, and tracks no quest any more
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.equal(0, env.C_SuperTrack.GetSuperTrackedQuestID())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text("Talk to " .. GIVER)))
      -- the player tracks 966 again (the quest tracker): it wins while the waypoint stays
      fake.superTrackedQuest = 966
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text("Kill " .. KILL)))
      ns.MapPins.releaseOurs()
      fake.flush()
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      fake.superTrackedQuest = 4730
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      fake.flush()
      assert.is_nil(ns.MapPins.task())
      assert.is_false(TaskBox.frame:IsShown())
      assert.same({}, env.errors)
    end)

    -- Review C1: the guide's waypoint stays on the map while Show on Map tracks the quest.
    it("Show on Map over the guide's waypoint shows the tracked quest; the guide's next waypoint wins", function()
      local ns, env, fake, _, TaskBox = load({ chardb = {}, state = G18 }) -- the guide is on
      kills(fake, 3)
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text("Talk to " .. GIVER)))
      assert.is_true(ns.UI.Nav.showQuest(966))
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint()) -- the guide's waypoint is still there
      assert.equal(966, fake.superTrackedQuest)
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.is_true(TaskBox.frame:IsShown())
      assert.equal("Kill " .. KILL, TaskBox.frame.lines[1].text:GetText())
      assert.equal("3/10", TaskBox.frame.lines[1].progress:GetText())
      assert.is_nil(fake.text("Talk to " .. GIVER))
      -- Resume guide sets its waypoint again: the client tracks it instead of the quest
      assert.equal("set", ns.UI.Guide.continue())
      fake.flush()
      assert.equal(0, env.C_SuperTrack.GetSuperTrackedQuestID())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.equal("Talk to " .. GIVER, TaskBox.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)
  end)

  -- Review I1: the game clears the user waypoint when the player arrives at it.
  describe("stays when the game clears our waypoint on arrival", function()
    local function vector(x, y) return { GetXY = function() return x, y end } end

    -- the player stands at x, y (0-1) on Darkshore
    local function standAt(env, x, y)
      env.C_Map.GetPlayerMapPosition = function(mapID, unit)
        if mapID == 1439 and unit == "player" then return vector(x, y) end
      end
    end

    local function cleared(ns, fake)
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
    end

    it("keeps the task with live counts until the task is done", function()
      local ns, env, fake, _, TaskBox = load()
      local computes = ns.Advisor.computes
      killWaypoint(ns, fake, 3) -- at 56.0, 26.0
      standAt(env, 0.561, 0.262)
      cleared(ns, fake)
      assert.is_true(TaskBox.frame:IsShown())
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.equal("3/10", TaskBox.frame.lines[1].progress:GetText())
      kills(fake, 4)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      assert.equal("4/10", TaskBox.frame.lines[1].progress:GetText())
      -- the player walks off; another update without a waypoint changes nothing
      standAt(env, 0.9, 0.9)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      kills(fake, 10)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.equal(computes, ns.Advisor.computes)
      assert.same({}, env.errors)
    end)

    it("arrival means within 40 yards (the guide's rule): a clear 42 yards away hides the box", function()
      local function clearedFrom(yards)
        local ns, env, fake, _, TaskBox = load()
        killWaypoint(ns, fake, 3)
        local perPercent = ns.Geo.distance(ns.Advisor.db, { 1439, 56.0, 26.0 }, { 1439, 57.0, 26.0 })
        standAt(env, (56.0 + yards / perPercent) / 100, 0.26)
        cleared(ns, fake)
        assert.same({}, env.errors)
        return TaskBox.frame:IsShown(), ns.MapPins.task()
      end
      local shown, task = clearedFrom(38)
      assert.is_true(shown)
      assert.same({ actions = { { 966, "objective" } } }, task)
      shown, task = clearedFrom(42)
      assert.is_false(shown)
      assert.is_nil(task)
    end)

    it("ends with a waypoint that is not ours, a new waypoint of ours, or releaseOurs", function()
      local ns, env, fake, _, TaskBox = load()
      standAt(env, 0.561, 0.262)
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(TaskBox.frame:IsShown())
      -- the player's own waypoint; removing it again does not bring the task back
      fake.setUserWaypoint(1439, 0.50, 0.50)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      cleared(ns, fake)
      assert.is_false(TaskBox.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      -- reached again, then released (the guide turned off)
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(TaskBox.frame:IsShown())
      ns.MapPins.releaseOurs()
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      -- reached again, then a new waypoint of ours
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(TaskBox.frame:IsShown())
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.equal("Talk to " .. GIVER, TaskBox.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)

    it("an objective task hides once the live log finishes that objective (0.6.1 Task 13)", function()
      local ns, env, fake, _, TaskBox = load({ patch = function(data)
        withKill(data)
        data.quests[966][13] = { { 1439, 56.0, 26.0, 1 }, { 1439, 58.0, 28.0, 2 } }
        data.quests[966][26][2] = { 1, 602, "Grell", 6 }
      end })
      local function log(boars, grell)
        fake.setLog(966, { complete = false, objectives = {
          { text = KILL .. " slain: " .. boars .. "/10", type = "monster", finished = boars >= 10, numFulfilled = boars, numRequired = 10 },
          { text = "Grell slain: " .. grell .. "/6", type = "monster", finished = grell >= 6, numFulfilled = grell, numRequired = 6 } } })
      end
      log(3, 0)
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective", 1 } }, objectiveIndex = 1 } }, { quiet = true }))
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      log(10, 0)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      -- a mini map point's task (the index only orders the lines) stays while the quest is open
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective" } }, objectiveIndex = 1 } }, { quiet = true }))
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("the guide's waypoint reached: the box stays and the guide does not pause", function()
      local ns, env, fake, _, TaskBox = load({ chardb = {}, state = G18 }) -- the guide is on
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      standAt(env, 0.375, 0.402)
      cleared(ns, fake)
      assert.is_false(ns.UI.Guide.paused())
      assert.is_true(TaskBox.frame:IsShown())
      assert.equal("Talk to " .. GIVER, TaskBox.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)
  end)

  -- The advisor's state only changes on a compute (book or map open, or a guide ask):
  -- the live quest log decides that an action is done (design section 4, "When it shows").
  describe("hides when the live quest log shows the task done, with no compute", function()
    it("a pickup accepted: the next open action shows, then nothing", function()
      local ns, env, fake, _, TaskBox = load()
      local computes = ns.Advisor.computes
      fake.setLog(4730, { complete = true, objectives = {} }) -- in the log, as in S18
      waypoint(ns, { { 4763, "pickup" }, { 4730, "turnin" } }, 37.4, 40.1)
      fake.flush()
      assert.is_true(fake.visible(fake.text("Talk to " .. GIVER)))
      fake.setLog(4763, { objectives = {} }) -- accepted: in the log now
      ns.Events.dispatch("QUEST_ACCEPTED", 4763)
      fake.flush()
      assert.is_true(fake.visible(fake.text("Turn in to " .. KILL)))
      assert.is_nil(fake.text("Talk to " .. GIVER))
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.equal(0, #shownCovers(fake))
      assert.equal(computes, ns.Advisor.computes) -- the book and the map are closed
      assert.same({}, env.errors)
    end)

    it("the last kill: hidden, not 'Go to the waypoint'", function()
      local ns, env, fake, _, TaskBox = load()
      local computes = ns.Advisor.computes
      killWaypoint(ns, fake, 9)
      assert.equal("9/10", TaskBox.frame.lines[1].progress:GetText())
      kills(fake, 10)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.is_false(fake.visible(fake.text("Go to the waypoint")))
      assert.equal(0, #shownCovers(fake))
      assert.equal(computes, ns.Advisor.computes)
      assert.same({}, env.errors)
    end)

    it("a turn-in flagged completed", function()
      local ns, env, fake, _, TaskBox = load()
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      env.C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 4730 end }
      ns.Events.dispatch("QUEST_TURNED_IN", 4730)
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.same({}, env.errors)
    end)

    -- Review M2: an abandoned quest is neither in the log nor flagged completed.
    it("an abandoned quest: its objective and turn-in tasks hide; a pickup stays", function()
      local ns, env, fake, _, TaskBox = load()
      killWaypoint(ns, fake, 3)
      assert.is_true(TaskBox.frame:IsShown())
      fake.setLog(966, nil) -- abandoned
      ns.Events.dispatch("QUEST_REMOVED", 966)
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      assert.equal(0, #shownCovers(fake))
      fake.setLog(4730, { complete = true, objectives = {} })
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
      fake.flush()
      assert.equal("Turn in to " .. KILL, TaskBox.frame.lines[1].text:GetText())
      assert.is_true(TaskBox.frame:IsShown())
      fake.setLog(4730, nil)
      ns.Events.dispatch("QUEST_REMOVED", 4730)
      fake.flush()
      assert.is_false(TaskBox.frame:IsShown())
      -- a pickup is for a quest not in the log yet
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.equal("Talk to " .. GIVER, TaskBox.frame.lines[1].text:GetText())
      assert.is_true(TaskBox.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("an abandoned quest: without a working quest log API the task stays", function()
      local ns, env, fake, _, TaskBox = load()
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0) -- no C_QuestLog at all
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      env.C_QuestLog = { GetLogIndexForQuestID = function() error("boom") end }
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_true(TaskBox.frame:IsShown())
      assert.same({}, env.errors)
    end)
  end)

  it("a new advisor result refreshes the box", function()
    local ns, env, fake, _, TaskBox = load()
    killWaypoint(ns, fake, 3)
    local refresh = ui.spy(TaskBox, "refresh")
    -- the compute's state has 966 complete; no quest event
    fake.setState(ui.with("S18", { log = { [966] = { complete = true }, [4730] = { complete = true } } }))
    assert.equal(1, refresh.n)
    fake.flush()
    assert.is_false(TaskBox.frame:IsShown())
    assert.same({}, env.errors)
  end)

  it("UI-only settings ask the advisor for no compute", function()
    local ns, env = load()
    local n = 0
    local orig = ns.Advisor.scheduler.request
    ns.Advisor.scheduler.request = function(...) n = n + 1; return orig(...) end
    ns.Settings.set("taskBoxPos", { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 1, y = 2 })
    ns.Settings.set("taskBox", false)
    ns.Settings.set("markerIcon", 3)
    assert.equal(0, n)
    ns.Settings.set("elite", false) -- the engine reads this one
    assert.equal(1, n)
    assert.same({}, env.errors)
  end)

  it("in combat a reset waits for the end of the fight", function()
    local tracker = { name = "ObjectiveTrackerFrame" }
    local pos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 }
    local ns, env, fake, out, TaskBox = load({ db = { settings = { taskBoxPos = pos } },
      globals = { ObjectiveTrackerFrame = tracker } })
    local box = TaskBox.frame
    fake.combat(true)
    ns.Slash.handle("box reset")
    assert.is_nil(ns.Settings.get("taskBoxPos"))
    -- 0.6.1: the line says the move waits for the end of the fight
    assert.equal(PREFIX .. "The waypoint box moves back to its default spot after the fight.", out[#out])
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { box:GetPoint(1) })
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal(1, box:GetNumPoints())
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { box:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("the combat reset line is translated", function()
    local ns, env, fake, out = load({ globals = { GetLocale = function() return "deDE" end } })
    local english = "The waypoint box moves back to its default spot after the fight."
    fake.combat(true)
    ns.Slash.handle("box reset")
    assert.equal(PREFIX .. ns.L[english], out[#out])
    assert.are_not.equal(english, ns.L[english])
    fake.combat(false)
    ns.Slash.handle("box reset")
    assert.equal(PREFIX .. ns.L["Waypoint box moved back to its default spot."], out[#out])
    assert.are_not.equal("Waypoint box moved back to its default spot.", ns.L["Waypoint box moved back to its default spot."])
    assert.same({}, env.errors)
  end)

  it("a quest tracker that loads later becomes the default anchor", function()
    local ns, env, fake, _, TaskBox = load()
    local box = TaskBox.frame
    assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { box:GetPoint(1) })
    local tracker = { name = "ObjectiveTrackerFrame" }
    env.ObjectiveTrackerFrame = tracker
    ns.Events.dispatch("ADDON_LOADED", "Blizzard_ObjectiveTracker")
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { box:GetPoint(1) })
    -- a dragged spot stays where it is
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500)
    box.header:GetScript("OnDragStop")(box.header)
    ns.Events.dispatch("ADDON_LOADED", "Blizzard_ObjectiveTracker")
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { box:GetPoint(1) })
    -- in combat it waits for the end of the fight
    ns.Settings.set("taskBoxPos", nil)
    fake.combat(true)
    ns.Events.dispatch("ADDON_LOADED", "Blizzard_ObjectiveTracker")
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { box:GetPoint(1) })
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same({ "BOTTOMRIGHT", tracker, "TOPRIGHT", 0, 0 }, { box:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("debug prints the mark and box lines without the guide", function()
    local ns, env, fake, out, TaskBox = load()
    ns.UI.Guide = nil
    ns.Slash.handle("debug")
    assert.is_true(said(out, PREFIX .. ns.UI.Mark.debugLine()))
    assert.is_true(said(out, PREFIX .. TaskBox.debugLine()))
    assert.same({}, env.errors)
  end)

  it("help lists box reset; debug prints the mark and box lines", function()
    local ns, env, fake, out, TaskBox = load()
    killWaypoint(ns, fake, 3)
    ns.Slash.handle("help")
    assert.is_true(said(out, "  /advisor box reset — put the waypoint box back in its default spot"))
    ns.Slash.handle("debug")
    assert.is_true(said(out, PREFIX .. ns.UI.Mark.debugLine()))
    assert.is_true(said(out, PREFIX .. TaskBox.debugLine()))
    assert.equal("box: shown, lines 1, covers 1", TaskBox.debugLine())
    ns.Slash.handle("box")
    assert.equal(PREFIX .. "Usage: /advisor box reset", out[#out])
    assert.same({}, env.errors)
  end)
end)
