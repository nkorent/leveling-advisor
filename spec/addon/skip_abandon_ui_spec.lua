-- 0.9.1 Task 2 (spec docs/superpowers/specs/2026-12-02-091-skip-abandon-design.md): Ctrl+Right-click
-- on a step of the Leveling Advisor section opens the step menu (Skip this step / Skip this
-- turn-in, Abandon <quest>, Cancel); the abandon confirm and the destroy prompts are small frames
-- of our own, never StaticPopup.
local ui = require("spec.helpers.ui")

local PREFIX = "|cffffd100Leveling Advisor:|r "
local TOWER = "The Tower of Althalaxx" -- 965, 966 and 967
local CTRL_TIP = "Ctrl+Right-click: skip this step or abandon its quest."
local GOLD = { 1.0, 0.82, 0.0 }
local BOWL, TALISMAN, WAND = 12346, 12355, 15204 -- quest items (class 12) and a weapon (class 2)
local LEGGINGS = 15202 -- what 965 provides in these specs

local function ctrlRight(fake, w)
  fake.ctrl = true
  w:GetScript("OnMouseUp")(w, "RightButton")
  fake.ctrl = false
end
local function rightClick(w) w:GetScript("OnMouseUp")(w, "RightButton") end
local function leftClick(w) w:GetScript("OnMouseUp")(w, "LeftButton") end

-- The snapshot reads the character's ignore list, as the client's does (fake.setState's is fixed).
local function liveIgnore(ns)
  local snap = ns.Adapter.snapshot
  ns.Adapter.snapshot = function(...)
    local s = snap(...)
    s.ignored = {}
    for id, on in pairs(ns.chardb.ignored) do s.ignored[id] = on end
    return s
  end
end

-- Holds the timers of `min` seconds or more (C_Timer.After) instead of queueing them for
-- fake.flush; the returned fire(upTo) runs the held ones of up to `upTo` seconds, in order.
local function holdTimers(env, min)
  local held, after = {}, env.C_Timer.After
  env.C_Timer.After = function(d, fn)
    if d >= min then held[#held + 1] = { d, fn } else after(d, fn) end
  end
  return function(upTo)
    local due = {}
    for i = #held, 1, -1 do
      if held[i][1] <= upTo then table.insert(due, 1, table.remove(held, i)) end
    end
    for _, t in ipairs(due) do t[2]() end
  end
end

-- The "Next:" click area whose line reads text (a plain find), or nil.
local function nextHit(f, text)
  for i = 1, #f.next do
    local t = f.next[i]:GetText()
    if f.next[i]:IsShown() and type(t) == "string" and t:find(text, 1, true) then return f.nextHits[i] end
  end
  return nil
end

-- The client's quest log and bags for an abandon. opts.log: the quests in the log (fake.setLog;
-- opts.complete marks them complete); opts.removed: what GetAbandonQuestItems gives; opts.refuse:
-- AbandonQuest errors; opts.stuck: DeleteCursorItem leaves the item on the cursor (opts.stuckAt:
-- only the stacks at these "bag slot" places, { ["1 1"] = true }). bags[bag][slot]
-- = { itemID, count }. Every client call lands in c.calls, in order.
local function client(env, fake, opts)
  local c = { calls = {}, bags = opts.bags or {} }
  local function rec(s) c.calls[#c.calls + 1] = s end
  for _, id in ipairs(opts.log or {}) do fake.setLog(id, { complete = opts.complete == true }) end
  local Q = env.C_QuestLog
  -- the log's entries: fake.log's quests, by ID
  local function entries()
    local ids = {}
    for id in pairs(fake.log or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
  end
  Q.GetNumQuestLogEntries = function() return #entries() end
  Q.GetInfo = function(i) local id = entries()[i]; return id and { questID = id } or nil end
  local selected = 3
  Q.GetSelectedQuest = function() return selected end
  Q.SetSelectedQuest = function(id) selected = id; rec("select " .. id) end
  Q.SetAbandonQuest = function() rec("setAbandon") end
  Q.GetAbandonQuestItems = function() return opts.removed end
  Q.AbandonQuest = function()
    rec("abandon")
    if opts.refuse then error("refused") end
  end
  local held
  local function slot(bag, i) return c.bags[bag] and c.bags[bag][i] end
  env.C_Container = {
    GetContainerNumSlots = function(bag) return c.bags[bag] and 4 or 0 end,
    GetContainerItemID = function(bag, i) local s = slot(bag, i); return s and s[1] end,
    GetContainerItemInfo = function(bag, i) local s = slot(bag, i); return s and { stackCount = s[2] } end,
    PickupContainerItem = function(bag, i) rec("pickup " .. bag .. " " .. i); held = { bag, i } end,
  }
  env.GetCursorInfo = function() return (held or c.busy) and "item" or nil end
  env.DeleteCursorItem = function()
    rec("delete")
    if opts.stuck or not held or (opts.stuckAt and opts.stuckAt[held[1] .. " " .. held[2]]) then return end
    c.bags[held[1]][held[2]] = nil
    held = nil
  end
  env.ClearCursor = function() rec("clear"); held = nil end
  env.StaticPopup_Show = function() rec("StaticPopup_Show") end
  return c
end

describe("the step menu (Ctrl+Right-click on the Leveling Advisor section)", function()
  local ns, env, fake, out, Section, f

  -- opts.state (default: G18, the guide's first step 4763's pickup at Sentinel Shaya, then Either
  -- Way at 40, 40), the guide on unless opts.chardb says otherwise.
  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or ui.g18()
    opts.chardb = opts.chardb or {}
    ns, env, fake, out = ui.load(opts)
    fake.flush()
    liveIgnore(ns)
    Section = ns.UI.Section
    f = Section.frame
  end

  describe("opens", function()
    it("on the block, its lines and a \"Next:\" line, for that step; a plain right-click opens none", function()
      load()
      assert.equal("Pick up The Blackwood Corrupted from Sentinel Shaya", f.lines[1].text:GetText())
      ctrlRight(fake, f.block)
      assert.equal(f.block, fake.menu.owner)
      assert.equal(f.title:GetText(), fake.menu.title)
      assert.same({ "Skip this step", "Cancel" }, ui.labels(fake)) -- 4763 is not in the log: no Abandon
      ctrlRight(fake, f.lines[1])
      assert.equal(f.lines[1], fake.menu.owner)
      assert.same({ "Skip this step", "Cancel" }, ui.labels(fake))
      local hit = assert(nextHit(f, "Darkshore (40.0, 40.0)"))
      ctrlRight(fake, hit)
      assert.equal(hit, fake.menu.owner)
      assert.equal("Darkshore (40.0, 40.0)", fake.menu.title)
      assert.same({ "Skip this step", "Cancel" }, ui.labels(fake))
      -- a plain right-click on a step: no menu; the header's right-click is the section's menu
      fake.menu = nil
      for _, w in ipairs({ f.block, f.lines[1], hit }) do rightClick(w) end
      assert.is_nil(fake.menu)
      rightClick(f.header)
      assert.equal("Leveling Advisor", fake.menu.title)
      assert.is_truthy(ui.button(fake, "Open the book"))
      -- a left click still shows the place on the map
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      leftClick(f.block)
      leftClick(hit)
      assert.equal(2, show.n)
      assert.same({}, env.errors)
    end)

    it("offers Abandon for each quest of the step that is in the log", function()
      load()
      fake.setLog(966, { complete = false })
      local hit = assert(nextHit(f, "Turn in to Gelkak Gyromast"))
      ctrlRight(fake, hit)
      -- 966 is in the log, its follow-up 967 is not
      assert.same({ "Skip this step", "Abandon " .. TOWER, "Cancel" }, ui.labels(fake))
      assert.same({}, env.errors)
    end)

    it("on a Turn-in route's stop: Skip this turn-in and Abandon; on a ride only Cancel", function()
      load({ state = ui.withDone(ui.FOUR) })
      for _, id in ipairs(ui.FOUR) do fake.setLog(id, { complete = true }) end
      ns.UI.Journey.start()
      fake.flush()
      ctrlRight(fake, f.block) -- Gelkak Gyromast: 965 and 966
      assert.same({ "Skip this turn-in", "Abandon " .. TOWER, "Abandon " .. TOWER, "Cancel" }, ui.labels(fake))
      ctrlRight(fake, assert(nextHit(f, "Turn in to Marine Tidehunter")))
      assert.same({ "Skip this turn-in", "Abandon Beached Sea Creature", "Cancel" }, ui.labels(fake))
      ctrlRight(fake, assert(nextHit(f, "Take the boat to Loch Modan")))
      assert.same({ "Cancel" }, ui.labels(fake))
      assert.same({}, env.errors)
    end)

    it("without UI/Abandon.lua (an update applied with a /reload only): no skip or abandon entry, no error", function()
      ui.withoutFiles({ "UI/Abandon.lua" }, load)
      assert.is_nil(ns.UI.Abandon)
      fake.setLog(966, { complete = false })
      ctrlRight(fake, assert(nextHit(f, "Turn in to Gelkak Gyromast")))
      assert.same({ "Cancel" }, ui.labels(fake))
      assert.same({}, env.errors)
    end)

    it("not in combat: no menu, and chat says so", function()
      load()
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      fake.combat(true)
      fake.menu = nil
      ctrlRight(fake, f.block)
      ctrlRight(fake, assert(nextHit(f, "Darkshore (40.0, 40.0)")))
      assert.is_nil(fake.menu)
      assert.equal(PREFIX .. "Not in combat.", out[#out])
      assert.same({}, env.errors)
    end)

    it("every entry says what it does, in every language", function()
      load()
      fake.setLog(966, { complete = false })
      ctrlRight(fake, assert(nextHit(f, "Turn in to Gelkak Gyromast")))
      for _, b in ipairs(fake.menu.buttons) do
        assert.is_truthy(b.tooltip, b.label)
        assert.equal(b.label, b.tooltip.title)
        assert.is_string(b.tooltip.text)
      end
      assert.equal("Asks before abandoning this quest. Once it is gone, the advisor stops recommending it.",
        ui.button(fake, "Abandon " .. TOWER).tooltip.text)
      assert.same({}, env.errors)
    end)
  end)

  describe("Skip this step", function()
    it("on the current step: ignores its quests with the chat line, and the guide moves on", function()
      load()
      local G = ns.UI.Guide
      assert.same({ 4763, "pickup" }, { G.target().questID, G.target().kind })
      ctrlRight(fake, f.block)
      ui.button(fake, "Skip this step").fn()
      assert.is_true(ns.chardb.ignored[4763])
      assert.is_true(ui.said(out, "Ignoring The Blackwood Corrupted. Type /advisor unignore 4763 to undo."))
      fake.flush() -- the book is closed: the result comes all the same
      local t = G.target()
      assert.is_not_nil(t)
      assert.are_not.equal(4763, t.questID)
      assert.same({ 1439, 40, 40 }, { t.mapID, t.x, t.y }) -- the step that was next
      assert.is_nil(nextHit(f, "Objectives near (52.5, 33.4)")) -- 4763's objectives went with it
      assert.same({}, env.errors)
    end)

    it("on a later step: the current target stays, and the step leaves \"Next:\"", function()
      load()
      local G = ns.UI.Guide
      ctrlRight(fake, assert(nextHit(f, "Darkshore (40.0, 40.0)")))
      ui.button(fake, "Skip this step").fn()
      assert.is_true(ns.chardb.ignored[7003])
      assert.is_true(ui.said(out, "Ignoring Either Way. Type /advisor unignore 7003 to undo."))
      fake.flush()
      assert.same({ 4763, "pickup" }, { G.target().questID, G.target().kind })
      assert.is_nil(nextHit(f, "Darkshore (40.0, 40.0)"))
      assert.same({}, env.errors)
    end)

    it("on a step of a quest in the log: its objectives and turn-in leave the route (0.9.1 engine rule)", function()
      load()
      fake.setLog(966, { complete = false })
      ctrlRight(fake, assert(nextHit(f, "Turn in to Gelkak Gyromast")))
      ui.button(fake, "Skip this step").fn()
      assert.is_true(ns.chardb.ignored[966])
      assert.is_true(ns.chardb.ignored[967])
      fake.flush()
      assert.is_nil(nextHit(f, "Gelkak Gyromast"))
      assert.same({ 4763, "pickup" }, { ns.UI.Guide.target().questID, ns.UI.Guide.target().kind })
      assert.same({}, env.errors)
    end)
  end)

  describe("Skip this turn-in", function()
    it("takes only that stop out of the running route; its quests are not ignored", function()
      load({ state = ui.withDone(ui.FOUR) })
      local J = ns.UI.Journey
      J.start()
      fake.flush()
      assert.equal("Turn-in route · 1 of 4", f.header.Text:GetText())
      ctrlRight(fake, assert(nextHit(f, "Turn in to Marine Tidehunter")))
      ui.button(fake, "Skip this turn-in").fn()
      fake.flush()
      local left = {}
      for i, s in ipairs(J.steps(1)) do left[i] = s.kind == "turnin" and table.concat(s.quests, ",") or s.kind end
      assert.same({ "965,966", "boat", "1081" }, left)
      assert.is_nil(ns.chardb.ignored[4730])
      assert.equal("Turn-in route · 1 of 3", f.header.Text:GetText())
      assert.is_nil(nextHit(f, "Marine Tidehunter"))
      -- the current stop: the route moves on to the ride
      ctrlRight(fake, f.block)
      ui.button(fake, "Skip this turn-in").fn()
      fake.flush()
      assert.equal("boat", J.steps(1, 1)[1].kind)
      assert.equal("Turn-in route · 2 of 3", f.header.Text:GetText())
      assert.is_nil(ns.chardb.ignored[965])
      assert.equal("Take the boat to Loch Modan", f.title:GetText())
      assert.same({}, env.errors)
    end)

    it("still drops the right stop when the route was planned again while the menu was open", function()
      load({ state = ui.withDone(ui.FOUR) })
      local J = ns.UI.Journey
      J.start()
      fake.flush()
      ctrlRight(fake, assert(nextHit(f, "Turn in to Marine Tidehunter")))
      local skip = ui.button(fake, "Skip this turn-in")
      -- the last stop handed in meanwhile: the route is planned again, with new stops
      ns.Events.dispatch("QUEST_TURNED_IN", 1081, 100, 0)
      fake.flush()
      skip.fn()
      fake.flush()
      local left = {}
      for i, s in ipairs(J.steps(1)) do left[i] = s.kind == "turnin" and table.concat(s.quests, ",") or s.kind end
      assert.same({ "965,966" }, left)
      assert.is_nil(ns.chardb.ignored[4730])
      assert.same({}, env.errors)
    end)
  end)

  describe("the abandon confirm", function()
    local fire -- load966's: runs the held long timers (the 5 s and 60 s ones) up to a delay
    -- the guide off and our waypoint on 966's objectives (in the log): the block's step; timers of
    -- 3 s or more wait for fire(), as the fake's flush runs timers in the order set, not by delay
    local function load966(opts)
      opts = opts or {}
      load({ chardb = { settings = { guide = false } }, patch = function(data)
        data.quests[966][15] = { provided = { BOWL }, required = { { TALISMAN, 1 }, { WAND, 1 } } }
        data.quests[965][15] = { provided = { LEGGINGS } }
      end })
      local c = client(env, fake, { log = opts.log or { 966 }, removed = opts.removed, refuse = opts.refuse,
        bags = opts.bags, stuck = opts.stuck, stuckAt = opts.stuckAt })
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective" } } } }, { quiet = true }))
      fake.flush()
      fake.itemNames[BOWL], fake.itemNames[TALISMAN], fake.itemNames[WAND], fake.itemNames[LEGGINGS] =
        "Empty Cleansing Bowl", "Talisman of Corruption", "Moonstone Wand", "Wildkeeper Leggings"
      fire = holdTimers(env, 3)
      return c
    end

    local function confirm()
      ctrlRight(fake, f.block)
      assert.same({ "Skip this step", "Abandon " .. TOWER, "Cancel" }, ui.labels(fake))
      ui.button(fake, "Abandon " .. TOWER).fn()
      local d = assert(fake.named("LevelingAdvisorAbandonFrame"))
      assert.is_true(d:IsShown())
      return d
    end

    -- the quest leaves the log, as the client tells it (the abandon is decided a moment later, on
    -- the next flush: a turn-in may still show)
    local function leave(id)
      fake.log[id] = nil
      ns.Events.dispatch("QUEST_REMOVED", id)
    end

    it("is our own frame: \"Abandon <quest>?\", [Abandon] and [Cancel]; Cancel does nothing", function()
      local c = load966()
      local d = confirm()
      assert.equal("Abandon " .. TOWER .. "?", d.text:GetText())
      assert.same({ "Abandon", "Cancel" }, { d.yes:GetText(), d.no:GetText() })
      assert.equal("FULLSCREEN_DIALOG", d:GetFrameStrata())
      assert.equal(env.UIParent, d:GetParent())
      assert.is_true(fake.visible(d.text))
      local listed = false
      for _, name in ipairs(env.UISpecialFrames) do listed = listed or name == "LevelingAdvisorAbandonFrame" end
      assert.is_true(listed) -- ESC closes it
      fake.click(d.no)
      assert.is_false(d:IsShown())
      assert.same({}, c.calls)
      assert.is_nil(ns.chardb.ignored[966])
      -- ESC (a hide) is a Cancel too
      d = confirm()
      d:Hide()
      fake.flush()
      assert.same({}, c.calls)
      assert.same({}, env.errors)
    end)

    it("[Abandon] notes the leftover items first, abandons, and ignores the quest once it left the log", function()
      local c = load966()
      local leftover = ns.Advisor.db.leftoverItems
      local seen
      ui.spy(ns.Advisor.db, "leftoverItems", function(self, id, classOf)
        c.calls[#c.calls + 1] = "leftover " .. id
        seen = leftover(self, id, classOf)
        return seen
      end)
      local d = confirm()
      fake.click(d.yes)
      assert.is_false(d:IsShown())
      assert.same({ "leftover 966", "select 966", "setAbandon", "abandon", "select 3" }, c.calls)
      assert.same({ BOWL, TALISMAN }, seen) -- the weapon is the player's own
      -- not yet: the quest is still in the log
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      assert.is_nil(ns.chardb.ignored[966])
      leave(966)
      assert.is_nil(ns.chardb.ignored[966]) -- decided a moment later: a turn-in may still show
      fake.flush()
      assert.is_true(ns.chardb.ignored[966])
      assert.is_true(ui.said(out, "Ignoring " .. TOWER .. ". Type /advisor unignore 966 to undo."))
      fire(math.huge)
      assert.is_false(ui.said(out, "Abandon it from the quest log."))
      assert.same({}, env.errors)
    end)

    it("an abandon the client refuses says so and ignores nothing", function()
      load966({ refuse = true })
      fake.click(confirm().yes)
      assert.equal(PREFIX .. "Abandon it from the quest log.", out[#out])
      assert.is_nil(ns.chardb.ignored[966])
      fake.flush()
      assert.is_nil(ns.chardb.ignored[966])
      assert.same({}, env.errors)
    end)

    it("one still in the log a few seconds later says so; a late removal still ignores it and offers its items", function()
      load966({ bags = { [0] = { { BOWL, 1 } } } })
      fake.click(confirm().yes)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(ui.said(out, "Abandon it from the quest log."))
      fire(10) -- a few seconds later
      assert.equal(PREFIX .. "Abandon it from the quest log.", out[#out])
      assert.is_nil(ns.chardb.ignored[966])
      -- the server's answer comes late: the quest is ignored all the same, and its item offered
      leave(966)
      fake.flush()
      assert.is_true(ns.chardb.ignored[966])
      ns.Events.dispatch("BAG_UPDATE_DELAYED")
      fake.flush()
      local p = assert(fake.named("LevelingAdvisorDestroyFrame"))
      assert.is_true(p:IsShown())
      assert.equal("Destroy Empty Cleansing Bowl ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
        p.text:GetText())
      assert.same({}, env.errors)
    end)

    it("the watch ends a minute later: a removal after that changes nothing", function()
      load966()
      fake.click(confirm().yes)
      fire(math.huge)
      leave(966)
      fake.flush()
      assert.is_nil(ns.chardb.ignored[966])
      assert.same({}, env.errors)
    end)

    it("two abandons in a row: both are ignored once they leave, and both quests' items are offered", function()
      load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 }, { LEGGINGS, 1 } } } })
      ns.UI.Abandon.confirm(966)
      fake.click(fake.named("LevelingAdvisorAbandonFrame").yes)
      ns.UI.Abandon.confirm(965)
      fake.click(fake.named("LevelingAdvisorAbandonFrame").yes)
      leave(966)
      leave(965)
      fake.flush()
      assert.is_true(ns.chardb.ignored[966])
      assert.is_true(ns.chardb.ignored[965])
      ns.Events.dispatch("BAG_UPDATE_DELAYED")
      fake.flush()
      local p = assert(fake.named("LevelingAdvisorDestroyFrame"))
      assert.equal("Destroy Empty Cleansing Bowl ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
        p.text:GetText())
      fake.click(p.no)
      fake.flush()
      assert.is_true(p:IsShown())
      assert.equal("Destroy Wildkeeper Leggings ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
        p.text:GetText())
      fire(math.huge)
      assert.is_false(ui.said(out, "Abandon it from the quest log."))
      assert.same({}, env.errors)
    end)

    -- 0.9.1 fix round 2 (re-review probe P9)
    it("a quest turned in while its abandon waits is not abandoned: no ignore, no prompts", function()
      local c = load966({ bags = { [0] = { { BOWL, 1 } } } })
      fake.click(confirm().yes)
      fire(10)
      assert.equal(PREFIX .. "Abandon it from the quest log.", out[#out])
      -- the client flags it completed: handed in
      env.C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 966 end
      leave(966)
      ns.Events.dispatch("BAG_UPDATE_DELAYED")
      fake.flush()
      assert.is_nil(ns.chardb.ignored[966])
      assert.is_true(fake.named("LevelingAdvisorDestroyFrame") == nil
        or not fake.named("LevelingAdvisorDestroyFrame"):IsShown())
      -- QUEST_TURNED_IN after the removal, the flag not yet set: handed in all the same
      c = load966({ bags = { [0] = { { BOWL, 1 } } } })
      fake.click(confirm().yes)
      leave(966)
      ns.Events.dispatch("QUEST_TURNED_IN", 966, 100, 0)
      ns.Events.dispatch("BAG_UPDATE_DELAYED")
      fake.flush()
      assert.is_nil(ns.chardb.ignored[966])
      assert.is_true(fake.named("LevelingAdvisorDestroyFrame") == nil
        or not fake.named("LevelingAdvisorDestroyFrame"):IsShown())
      assert.same({ BOWL, 1 }, c.bags[0][1])
      assert.same({}, env.errors)
    end)

    it("reads the log with IsOnQuest when the client has it (a quest under a collapsed header)", function()
      load966()
      env.C_QuestLog.GetLogIndexForQuestID = function() return nil end
      env.C_QuestLog.IsOnQuest = function(id) return fake.log[id] ~= nil end
      fake.flush()
      assert.is_true(f:IsShown()) -- the section keeps the task too
      local d = confirm()
      fake.click(d.yes)
      assert.is_nil(ns.chardb.ignored[966])
      leave(966)
      fake.flush()
      assert.is_true(ns.chardb.ignored[966])
      assert.same({}, env.errors)
    end)

    it("a quest no longer in the log at the click: nothing happens, and the frame closes", function()
      local c = load966()
      local d = confirm()
      fake.log[966] = nil -- turned in or abandoned meanwhile
      fake.click(d.yes)
      assert.is_false(d:IsShown())
      assert.same({}, c.calls)
      assert.is_nil(ns.chardb.ignored[966])
      assert.same({}, env.errors)
    end)

    describe("then the leftover items", function()
      -- bag 0: the bowl, the talisman, the weapon; bag 1: one more talisman
      local function bags()
        return { [0] = { { BOWL, 1 }, { TALISMAN, 2 }, { WAND, 1 } }, [1] = { { TALISMAN, 1 } } }
      end

      local function abandoned(opts)
        opts = opts or {}
        opts.bags = opts.bags or bags()
        local c = load966(opts)
        fake.click(confirm().yes)
        leave(966)
        return c
      end

      local function prompt() return fake.named("LevelingAdvisorDestroyFrame") end

      it("after the bags update, one prompt per item still there; [Keep] drops it, [Destroy] each stack", function()
        local c = abandoned()
        assert.is_nil(prompt())
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = assert(prompt())
        assert.is_true(p:IsShown())
        assert.equal("FULLSCREEN_DIALOG", p:GetFrameStrata())
        assert.equal("Destroy Empty Cleansing Bowl ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
          p.text:GetText())
        assert.same({ "Destroy", "Keep" }, { p.yes:GetText(), p.no:GetText() })
        local before = #c.calls
        fake.click(p.no) -- Keep
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        fake.flush()
        assert.is_true(p:IsShown())
        assert.equal("Destroy Talisman of Corruption ×3? " .. TOWER .. " gave it, and you abandoned the quest.",
          p.text:GetText())
        fake.click(p.yes) -- Destroy: both stacks, from this click
        assert.same({ "pickup 0 2", "delete", "pickup 1 1", "delete" }, { unpack(c.calls, before + 1) })
        assert.is_nil(c.bags[0][2])
        assert.is_nil(c.bags[1][1])
        fake.flush()
        assert.is_false(p:IsShown()) -- the weapon is never offered
        assert.same({ WAND, 1 }, c.bags[0][3])
        assert.is_false(ui.said(out, "yourself"))
        for _, call in ipairs(c.calls) do assert.are_not.equal("StaticPopup_Show", call) end
        assert.same({}, env.errors)
      end)

      it("a delete that does not take says \"Destroy <item> yourself.\"", function()
        local c = abandoned({ stuck = true })
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        fake.click(prompt().yes)
        assert.equal(PREFIX .. "Destroy Empty Cleansing Bowl yourself.", out[#out])
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.equal("clear", c.calls[#c.calls])
        assert.same({}, env.errors)
      end)

      -- one click destroys every stack of an item; a stack the client does not delete is left in the
      -- bag and said once, the others are destroyed all the same
      for _, case in ipairs({
        { stuck = "0 2", gone = { 1, 1 }, kept = { 0, 2 }, calls = { "pickup 0 2", "delete", "clear", "pickup 1 1", "delete" } },
        { stuck = "1 1", gone = { 0, 2 }, kept = { 1, 1 }, calls = { "pickup 0 2", "delete", "pickup 1 1", "delete", "clear" } },
      }) do
        it("when the stack at " .. case.stuck .. " does not delete: it stays, the other is destroyed, one \"yourself\" line",
          function()
            local c = abandoned({ stuckAt = { [case.stuck] = true } })
            ns.Events.dispatch("BAG_UPDATE_DELAYED")
            fake.flush()
            fake.click(prompt().no) -- the bowl
            fake.flush()
            local before = #c.calls
            fake.click(prompt().yes) -- the talisman: two stacks
            fake.flush()
            assert.same(case.calls, { unpack(c.calls, before + 1) })
            assert.same({ TALISMAN, case.kept[1] == 0 and 2 or 1 }, c.bags[case.kept[1]][case.kept[2]])
            assert.is_nil(c.bags[case.gone[1]][case.gone[2]])
            local lines = 0
            for _, line in ipairs(out) do
              if line == PREFIX .. "Destroy Talisman of Corruption yourself." then lines = lines + 1 end
            end
            assert.equal(1, lines)
            assert.is_false(prompt():IsShown())
            assert.same({}, env.errors)
          end)
      end

      it("a stack whose slot holds another item at the click is left alone; the stacks still there are destroyed", function()
        local c = abandoned()
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        fake.click(prompt().no) -- the bowl
        fake.flush()
        c.bags[0][2] = { WAND, 1 } -- the talisman's slot changed after the prompt showed
        local before = #c.calls
        fake.click(prompt().yes)
        fake.flush()
        assert.same({ "pickup 1 1", "delete" }, { unpack(c.calls, before + 1) }) -- the other stack still goes
        assert.same({ WAND, 1 }, c.bags[0][2])
        assert.is_false(ui.said(out, "yourself"))
        assert.same({}, env.errors)
      end)

      it("a fight starting at the click: the prompt is away, a late [Destroy] destroys nothing, it comes back after", function()
        local c = abandoned()
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        local text = p.text:GetText()
        local before = #c.calls
        ns.Events.dispatch("PLAYER_REGEN_DISABLED")
        fake.combat(true)
        assert.is_false(p:IsShown())
        fake.click(p.yes) -- the click that was on its way
        fake.flush()
        assert.equal(before, #c.calls) -- no pickup, no delete
        assert.is_false(p:IsShown())
        fake.combat(false)
        ns.Events.dispatch("PLAYER_REGEN_ENABLED")
        fake.flush()
        assert.is_true(p:IsShown())
        assert.equal(text, p.text:GetText())
        assert.same({}, env.errors)
      end)

      it("[Destroy] while the client is in combat already (no event yet): nothing is picked up, chat says to do it by hand", function()
        local c = abandoned()
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local before = #c.calls
        fake.combat(true)
        fake.click(prompt().yes)
        fake.combat(false)
        fake.flush()
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.equal(PREFIX .. "Destroy Empty Cleansing Bowl yourself.", out[#out])
        assert.same({}, env.errors)
      end)

      it("never offers an item the game removed itself", function()
        -- the game lists the bowl and takes it; the bag still shows it for a moment
        abandoned({ removed = { BOWL } })
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.equal("Destroy Talisman of Corruption ×3? " .. TOWER .. " gave it, and you abandoned the quest.",
          prompt().text:GetText())
        fake.click(prompt().no)
        fake.flush()
        assert.is_false(prompt():IsShown())
        -- items gone from the bags are not offered either
        abandoned({ bags = { [0] = { { WAND, 1 } } } })
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        assert.same({}, env.errors)
      end)

      it("without a bag update, a moment later", function()
        abandoned()
        fake.flush()
        assert.is_true(prompt():IsShown())
        assert.same({}, env.errors)
      end)

      it("in combat the prompts wait for the end of the fight; one on show hides and comes back after", function()
        abandoned()
        ns.Events.dispatch("PLAYER_REGEN_DISABLED")
        fake.combat(true)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        fake.combat(false)
        ns.Events.dispatch("PLAYER_REGEN_ENABLED")
        fake.flush()
        local p = prompt()
        assert.is_true(p:IsShown())
        local text = p.text:GetText()
        -- a fight starts with the prompt up: it hides, and nothing is kept or destroyed
        ns.Events.dispatch("PLAYER_REGEN_DISABLED")
        fake.combat(true)
        assert.is_false(p:IsShown())
        fake.flush()
        assert.is_false(p:IsShown())
        fake.combat(false)
        ns.Events.dispatch("PLAYER_REGEN_ENABLED")
        fake.flush()
        assert.is_true(p:IsShown())
        assert.equal(text, p.text:GetText())
        assert.same({}, env.errors)
      end)

      it("never offers or destroys an item of a quest taken again: its prompts go, quietly", function()
        abandoned()
        ns.Events.dispatch("PLAYER_REGEN_DISABLED")
        fake.combat(true)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        fake.setLog(966, { complete = false }) -- taken again during the fight
        fake.combat(false)
        ns.Events.dispatch("PLAYER_REGEN_ENABLED")
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        -- the prompt on show, then the quest taken again: [Destroy] destroys nothing, nor do the
        -- quest's other prompts come
        local c = abandoned()
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        assert.is_true(p:IsShown())
        fake.setLog(966, { complete = false })
        local before = #c.calls
        fake.click(p.yes)
        fake.flush()
        assert.is_false(p:IsShown())
        assert.equal(before, #c.calls) -- no pickup, no delete
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.is_false(ui.said(out, "yourself"))
        assert.same({}, env.errors)
      end)

      -- 0.9.1 fix round 2 (re-review probes P6, P10)
      it("an item two abandoned quests share: never offered nor destroyed once either is back in the log", function()
        local c = load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { provided = { BOWL } }
        ns.UI.Abandon.confirm(966)
        local d = fake.named("LevelingAdvisorAbandonFrame")
        fake.click(d.yes)
        ns.UI.Abandon.confirm(965)
        fake.click(d.yes)
        leave(966)
        leave(965)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.setLog(965, { complete = false }) -- 965 taken again: it gives another bowl
        c.bags[0][2] = { BOWL, 1 }
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        -- the prompt on show (both out), then 965 taken again before [Destroy]: nothing goes
        c = load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { provided = { BOWL } }
        ns.UI.Abandon.confirm(966)
        d = fake.named("LevelingAdvisorAbandonFrame")
        fake.click(d.yes)
        ns.UI.Abandon.confirm(965)
        fake.click(d.yes)
        leave(966)
        leave(965)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        assert.is_true(p:IsShown())
        fake.setLog(965, { complete = false })
        local before = #c.calls
        fake.click(p.yes)
        fake.flush()
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.same({}, env.errors)
      end)

      it("while the client cannot tell whether the quest is in the log: no prompt, and [Destroy] destroys nothing", function()
        local c = abandoned()
        local secret = true
        env.issecretvalue = function(v) return v == "S" end
        env.C_QuestLog.IsOnQuest = function(id)
          if secret then return "S" end
          return fake.log[id] ~= nil
        end
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.is_true(ns.chardb.ignored[966]) -- QUEST_REMOVED named it: the abandon took
        assert.is_true(prompt() == nil or not prompt():IsShown())
        -- the log readable again: the next bag update shows it
        secret = false
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        assert.is_true(p:IsShown())
        -- unreadable again at the click: nothing is destroyed
        secret = true
        local before = #c.calls
        fake.click(p.yes)
        fake.flush()
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.same({}, env.errors)
      end)

      -- 0.9.1 fix round 3: an item a quest of the log lists is never offered nor destroyed
      it("never offers or destroys an item another quest in the log lists", function()
        -- 965, in the log, needs the bowl: only the talisman is offered
        local c = load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 }, { TALISMAN, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { required = { { BOWL, 1 } } }
        fake.click(confirm().yes)
        leave(966)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        assert.equal("Destroy Talisman of Corruption ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
          p.text:GetText())
        fake.click(p.no)
        fake.flush()
        assert.is_false(p:IsShown())
        assert.same({ BOWL, 1 }, c.bags[0][1])
        -- the bowl on show, then 965 (which needs it) taken: [Destroy] destroys nothing
        c = load966({ log = { 966 }, bags = { [0] = { { BOWL, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { required = { { BOWL, 1 } } }
        fake.click(confirm().yes)
        leave(966)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        p = prompt()
        assert.is_true(p:IsShown())
        fake.setLog(965, { complete = false })
        local before = #c.calls
        fake.click(p.yes)
        fake.flush()
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.same({}, env.errors)
      end)

      it("never offers or destroys an item of a quest the log walk misses (under a collapsed header)", function()
        -- 965 is on the quest (IsOnQuest) but the log's entries do not list it: it needs the bowl
        local c = load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 }, { TALISMAN, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { required = { { BOWL, 1 } } }
        env.C_QuestLog.GetNumQuestLogEntries = function() return 0 end
        env.C_QuestLog.IsOnQuest = function(id) return fake.log[id] ~= nil end
        fake.click(confirm().yes)
        leave(966)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        local p = prompt()
        assert.equal("Destroy Talisman of Corruption ×1? " .. TOWER .. " gave it, and you abandoned the quest.",
          p.text:GetText())
        fake.click(p.no)
        fake.flush()
        assert.same({ BOWL, 1 }, c.bags[0][1])
        -- the bowl on show before 965 is taken (hidden from the walk): [Destroy] destroys nothing
        c = load966({ log = { 966 }, bags = { [0] = { { BOWL, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { required = { { BOWL, 1 } } }
        env.C_QuestLog.GetNumQuestLogEntries = function() return 0 end
        env.C_QuestLog.IsOnQuest = function(id) return fake.log[id] ~= nil end
        fake.click(confirm().yes)
        leave(966)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        p = prompt()
        assert.is_true(p:IsShown())
        fake.setLog(965, { complete = false })
        local before = #c.calls
        fake.click(p.yes)
        fake.flush()
        assert.equal(before, #c.calls)
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.same({}, env.errors)
      end)

      it("while the client cannot tell whether a quest listing the item is on the log: no prompt", function()
        local c = load966({ log = { 965, 966 }, bags = { [0] = { { BOWL, 1 } } } })
        ns.Advisor.db.data.quests[965][15] = { required = { { BOWL, 1 } } }
        env.issecretvalue = function(v) return v == "S" end
        env.C_QuestLog.GetNumQuestLogEntries = function() return 0 end
        env.C_QuestLog.IsOnQuest = function(id)
          if id == 965 then return "S" end
          return fake.log[id] ~= nil
        end
        fake.click(confirm().yes)
        leave(966)
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        assert.same({ BOWL, 1 }, c.bags[0][1])
        assert.same({}, env.errors)
      end)

      it("waits while the cursor holds an item, and shows once it is put down", function()
        local c = abandoned()
        c.busy = true
        ns.Events.dispatch("BAG_UPDATE_DELAYED")
        fake.flush()
        assert.is_true(prompt() == nil or not prompt():IsShown())
        c.busy = false
        ns.Events.dispatch("CURSOR_CHANGED")
        fake.flush()
        assert.is_true(prompt():IsShown())
        assert.same({}, env.errors)
      end)

      it("every button says what it does", function()
        abandoned()
        fake.flush()
        for _, b in ipairs({ prompt().yes, prompt().no, fake.named("LevelingAdvisorAbandonFrame").yes,
            fake.named("LevelingAdvisorAbandonFrame").no }) do
          fake.enter(b)
          assert.equal(b, fake.tooltip:GetOwner())
          assert.equal(b:GetText(), fake.tooltip.lines[1][1])
          assert.is_string(fake.tooltip.lines[2] and fake.tooltip.lines[2][1])
          fake.leave(b)
        end
        assert.same({}, env.errors)
      end)
    end)
  end)

  describe("a \"Next:\" line without a place", function()
    it("still opens the step menu on Ctrl+Right-click; a left click does nothing", function()
      load({ chardb = { settings = { guide = false } } })
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {},
        task = { actions = { { 4763, "pickup" } } } }, { quiet = true }))
      Section.setNext({ "Somewhere unknown" }, nil, { { kind = "step", quests = { 7003 } } })
      fake.flush()
      local hit = f.nextHits[1]
      assert.is_true(fake.visible(hit))
      ctrlRight(fake, hit)
      assert.equal("Somewhere unknown", fake.menu.title)
      assert.same({ "Skip this step", "Cancel" }, ui.labels(fake))
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      leftClick(hit)
      assert.equal(0, show.n)
      -- its tooltip names only the gesture; no step and no place: no click area at all
      fake.enter(hit)
      assert.same({ CTRL_TIP }, { fake.tooltip.lines[1][1], fake.tooltip.lines[2] })
      fake.leave(hit)
      Section.setNext({ "Somewhere unknown" })
      fake.flush()
      assert.is_false(fake.visible(hit))
      assert.same({}, env.errors)
    end)
  end)

  describe("the tooltips", function()
    it("the block, a line and a \"Next:\" line say what Ctrl+Right-click does", function()
      load()
      for _, w in ipairs({ f.block, f.lines[1], assert(nextHit(f, "Darkshore (40.0, 40.0)")) }) do
        fake.enter(w)
        local l = fake.tooltip.lines
        assert.equal(CTRL_TIP, l[#l][1])
        assert.same(GOLD, { l[#l][2], l[#l][3], l[#l][4] })
        fake.leave(w)
      end
      assert.same({}, env.errors)
    end)
  end)
end)
