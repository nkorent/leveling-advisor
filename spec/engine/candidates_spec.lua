local H = require("spec.helpers.engine")

-- Level fit (0.3.0): every candidate carries its difficulty colour (`fit`), and the quests that
-- are too high for now get the status `later`: an eligible orange quest, every `soon` quest and
-- an in-progress quest that is orange or red. A complete quest is never later.
describe("Candidates level fit", function()
  local ns, db
  local S18, with = H.states.S18, H.with

  before_each(function()
    ns = H.load()
    db = ns.DB.new(H.data())
  end)

  local function cand(d, s, id)
    return H.candidateFor(ns.Candidates.build(d, s), id)
  end

  it("an eligible orange quest is later (991 is level 21 at 18)", function()
    local c = cand(db, S18, 991)
    assert.same({ "later", "orange", "eligible" }, { c.status, c.fit, c.baseStatus })
  end)

  it("a soon quest is later, class quests too", function()
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[4763][5] = 19 -- requiredLevel 19 at level 18
      q[5061][5] = 19 -- the druid class quest
    end)
    for _, id in ipairs({ 4763, 5061 }) do
      local c = cand(d, S18, id)
      assert.same({ "later", "soon" }, { c.status, c.baseStatus }, "quest " .. id)
    end
    -- a soon quest of a fitting colour is later all the same
    assert.equals("yellow", cand(d, S18, 4763).fit)
  end)

  -- 0.6.1 #45: the XP a candidate carries
  it("takes the XP the player recorded for a quest at this level over the estimate", function()
    assert.equals(1700, cand(db, S18, 4763).xp)
    assert.equals(1875, cand(db, with(S18, { recordedXP = { [4763] = { [18] = 1875 } } }), 4763).xp)
  end)

  -- Dungeon quests have their own setting (dungeons); the elite setting leaves them alone.
  it("elite off keeps a dungeon quest for a group of five, and drops an elite quest", function()
    local s = with(H.states.S20, { settings = { elite = false, dungeons = true } })
    local wc = cand(db, s, 1486)
    assert.is_not_nil(wc, "the dungeon quest was dropped")
    assert.same({ "eligible", 5 }, { wc.status, wc.quest.groupSize })
    assert.is_nil(cand(db, s, 1000))
  end)

  it("yellow and green quests stay eligible", function()
    local yellow, green = cand(db, S18, 4763), cand(db, S18, 1081)
    assert.same({ "eligible", "yellow" }, { yellow.status, yellow.fit })
    assert.same({ "eligible", "green" }, { green.status, green.fit })
  end)

  it("an in-progress quest is later when it is orange or red", function()
    -- 991 is level 21 (orange at 18), 1275 level 24 (red at 18)
    local s = with(S18, { log = { [966] = { complete = false }, [991] = { complete = false },
      [1275] = { complete = false } } })
    local c = ns.Candidates.build(db, s)
    assert.same({ "later", "orange", "progress" },
      { H.candidateFor(c, 991).status, H.candidateFor(c, 991).fit, H.candidateFor(c, 991).baseStatus })
    assert.same({ "later", "red" }, { H.candidateFor(c, 1275).status, H.candidateFor(c, 1275).fit })
    -- a yellow quest in the log stays in progress
    assert.same({ "progress", "yellow" }, { H.candidateFor(c, 966).status, H.candidateFor(c, 966).fit })
  end)

  it("a complete quest is never later, whatever its colour", function()
    local s = with(S18, { log = { [991] = { complete = true }, [1275] = { complete = true } } })
    local c = ns.Candidates.build(db, s)
    assert.same({ "complete", "orange" }, { H.candidateFor(c, 991).status, H.candidateFor(c, 991).fit })
    assert.same({ "complete", "red" }, { H.candidateFor(c, 1275).status, H.candidateFor(c, 1275).fit })
  end)

  it("the colour uses the player's real grey level", function()
    -- 1081 is level 15: green with the formula's grey level (12), grey when the game says 15
    assert.equals("green", cand(db, S18, 1081).fit)
    local s = with(S18, { greyAtOrBelow = 15, log = { [1081] = { complete = false } } })
    assert.equals("grey", cand(db, s, 1081).fit)
  end)

  -- Memory and time: a compute decodes only the quests it can offer.
  it("decodes only the quests in reach and the ones in the log", function()
    local d = H.dbWith(ns, function(data)
      data.quests[991][6] = 40  -- far above the player
      data.quests[1081][6] = 9  -- grey
    end)
    local seen = {}
    local quest = d.quest
    d.quest = function(self, id) seen[id] = true; return quest(self, id) end
    ns.Candidates.build(d, S18)
    assert.is_true(seen[966])
    assert.is_nil(seen[991]); assert.is_nil(seen[1081])
    seen = {}
    local c = ns.Candidates.build(d, with(S18, { log = { [991] = { complete = true } } }))
    assert.is_true(seen[991])
    assert.equals("complete", H.candidateFor(c, 991).status)
  end)

  -- Memory and time: a quest the raw record already rules out (completed, ignored, the other
  -- faction, a race or class mask, a prerequisite not done) is not decoded at all.
  it("does not decode a quest the raw record rules out", function()
    local base = 4763 -- level 18, an alliance quest (its prerequisite is cleared in the copies)
    local d = H.dbWith(ns, function(data)
      local function copy(id, edit)
        local r = H.copyRec(data.quests[base]); r[19] = nil; edit(r); data.quests[id] = r
      end
      copy(9001, function() end)                       -- open: the control
      copy(9002, function(r) r[2] = 2 end)             -- horde only
      copy(9003, function(r) r[3] = 2 end)             -- race mask without the player's race
      copy(9004, function(r) r[4] = 2 end)             -- class mask without the player's class
      copy(9005, function(r) r[19] = { all = { 777777 } } end) -- a prerequisite not done
      copy(9006, function(r) r[19] = { any = { 777777, 777778 } } end)
      copy(9007, function() end)                       -- completed
      copy(9008, function() end)                       -- ignored
    end)
    local seen = {}
    local quest = d.quest
    d.quest = function(self, id) seen[id] = true; return quest(self, id) end
    local s = with(S18, { completed = { [9007] = true }, ignored = { [9008] = true } })
    local c = ns.Candidates.build(d, s)
    assert.is_true(seen[9001])
    assert.is_not_nil(H.candidateFor(c, 9001))
    for id = 9002, 9008 do
      assert.is_nil(seen[id], "decoded " .. id)
      assert.is_nil(H.candidateFor(c, id), "offered " .. id)
    end
  end)

  it("does not decode anything for a player of unknown faction", function()
    local seen = 0
    local quest = db.quest
    local d = setmetatable({ quest = function(self, id) seen = seen + 1; return quest(self, id) end }, { __index = db })
    assert.same({}, ns.Candidates.build(d, with(S18, { faction = "Neutral", log = {} })))
    assert.equals(0, seen)
  end)

  -- 1.3.1 (the owner, 2026-12-06: an orange quest that only needs something picked up off the
  -- ground is worth taking; one that needs higher-level mobs killed is not). 991 is level 21 at 18.
  describe("an orange quest with nothing to fight", function()
    local OBJECT = { 2, 7001, "Old Chest", 1 }
    local FOUND = { 3, 5001, "Blue Crystal", 1, { "Blue Crystal" }, 2, nil, { 7002 } }
    local DROP = { 3, 5002, "Wolf Fang", 5, { "Wolf" }, 1, nil, { 100 } }
    local UNKNOWN = { 3, 5003, "Odd Stone", 1 }
    local KILL = { 1, 100, "Wolf", 5 }
    local OTHER = { 4, nil, "Explore the cave" }
    local function with26(objectives, level)
      return H.dbWith(ns, function(data)
        data.quests[991][26] = objectives
        if level then data.quests[991][6] = level end
      end)
    end

    it("is recommended like a yellow one: objects to use, items found in objects", function()
      for i, objs in ipairs({ { OBJECT }, { FOUND }, { OBJECT, FOUND } }) do
        local c = cand(with26(objs), S18, 991)
        assert.same({ "eligible", "orange", "eligible" }, { c.status, c.fit, c.baseStatus }, i)
        assert.is_true(ns.Candidates.recommendable(c), i)
        assert.is_true(ns.Candidates.noFight(c.quest), i)
      end
      -- in the log too
      local c = cand(with26({ FOUND }), with(S18, { log = { [991] = { complete = false } } }), 991)
      assert.same({ "progress", "orange" }, { c.status, c.fit })
      assert.is_true(ns.Candidates.recommendable(c))
    end)

    it("stays later with a fight, a drop, an unknown source, an event, or no objective data", function()
      for i, objs in ipairs({ { KILL }, { DROP }, { UNKNOWN }, { OTHER }, { OBJECT, KILL }, { FOUND, DROP }, {} }) do
        local c = cand(with26(objs), S18, 991)
        assert.same({ "later", "orange" }, { c.status, c.fit }, i)
        assert.is_false(ns.Candidates.recommendable(c), i)
      end
      local c = cand(db, S18, 991) -- no objective data at all
      assert.equals("later", c.status)
      assert.is_false(ns.Candidates.noFight(c.quest))
    end)

    it("a red one is never recommended, nothing to fight or not", function()
      local c = cand(with26({ FOUND }, 23), S18, 991)
      -- past the level window it is no candidate at all; in it, it would be later
      assert.is_true(c == nil or (c.status == "later" and not ns.Candidates.recommendable(c)))
    end)

    it("an orange follow-up with nothing to fight is a chain candidate of the zone's route too", function()
      assert.is_true(ns.Candidates.fitsQuest("orange", { objectives = { { kind = 2 } } }))
      assert.is_false(ns.Candidates.fitsQuest("orange", { objectives = { { kind = 1 } } }))
      assert.is_true(ns.Candidates.fitsQuest("yellow", { objectives = { { kind = 1 } } }))
      assert.is_false(ns.Candidates.fitsQuest("red", { objectives = { { kind = 2 } } }))
    end)
  end)

  describe("recommendable", function()
    local R
    before_each(function() R = ns.Candidates.recommendable end)

    it("eligible and in-progress quests only when yellow or green", function()
      assert.is_true(R({ status = "eligible", fit = "yellow" }))
      assert.is_true(R({ status = "eligible", fit = "green" }))
      assert.is_true(R({ status = "progress", fit = "yellow" }))
      assert.is_true(R({ status = "progress", fit = "green" }))
      assert.is_false(R({ status = "progress", fit = "grey" }))
      assert.is_false(R({ status = "eligible", fit = "orange" }))
      assert.is_false(R({ status = "eligible", fit = "orange", quest = { objectives = { { kind = 1 } } } }))
      assert.is_true(R({ status = "eligible", fit = "orange", quest = { objectives = { { kind = 2 } } } }))
      assert.is_false(R({ status = "eligible" })) -- no colour, no recommendation
    end)

    it("a complete quest at any colour (it stays a turn-in)", function()
      for _, fit in ipairs({ "yellow", "green", "orange", "red", "grey" }) do
        assert.is_true(R({ status = "complete", fit = fit }), fit)
      end
    end)

    it("never a later or soon quest", function()
      assert.is_false(R({ status = "later", fit = "yellow" }))
      assert.is_false(R({ status = "soon", fit = "yellow" }))
    end)

    it("a grey quest in the log is not recommended, and not later either", function()
      local s = with(S18, { greyAtOrBelow = 15, log = { [1081] = { complete = false } } })
      local c = cand(db, s, 1081)
      assert.equals("progress", c.status)
      assert.is_false(R(c))
    end)
  end)
end)

describe("Candidates.isGroupQuest", function()
  local ns = H.load()
  it("is true for elite quests and quests for a group of two or more", function()
    local g = ns.Candidates.isGroupQuest
    assert.is_true(g({ elite = true }))
    assert.is_true(g({ elite = false, groupSize = 2 }))
    assert.is_true(g({ groupSize = 5 }))
    assert.is_false(g({ elite = false, groupSize = 1 }))
    assert.is_false(g({ elite = false }))
    assert.is_false(g({}))
  end)
end)

-- The raw screen (Eligibility.mayPass) only saves decoding: the candidates are the ones the full
-- Eligibility.check alone would give, on the shipped data.
;(H.haveData() and describe or pending)("Candidates with the raw screen on the shipped data", function()
  it("are the same as without it", function()
    local ns = H.load()
    H.loadData(ns)
    local db, plain = ns.DB.new(ns.Data), ns.DB.new(ns.Data)
    -- a gate that lets every quest through: each one in the window is decoded and checked
    plain.gate = function() return 3 end
    local completed = {}
    for i = 1, 600 do completed[i * 7] = true end
    local ignored = { [4763] = true }
    local chars = {
      { "Alliance", 1, "WARRIOR", 1 }, { "Alliance", 8, "DRUID", 1024 }, { "Alliance", 2 ^ 32, "MAGE", 128 },
      { "Horde", 2, "WARRIOR", 1 }, { "Horde", 16, "ROGUE", 8 }, { "Horde", 2 ^ 33, "PRIEST", 16 },
    }
    for _, ch in ipairs(chars) do
      for _, level in ipairs({ 5, 18, 33, 47, 58 }) do
        local state = { faction = ch[1], raceMask = ch[2], classFile = ch[3], classMask = ch[4], level = level,
          completed = completed, ignored = ignored, log = {}, recordedXP = {},
          settings = { elite = true, dungeons = true } }
        local a, b = ns.Candidates.build(db, state), ns.Candidates.build(plain, state)
        assert.equals(#b, #a, ch[3] .. " " .. level)
        for i = 1, #b do
          assert.equals(b[i].quest.id, a[i].quest.id)
          assert.equals(b[i].status, a[i].status)
        end
      end
    end
  end)
end)
