local H = require("spec.helpers.engine")
local ns = H.load()
local db = ns.DB.new(H.data())
local S18, S20, S22, with, pickupIDs = H.states.S18, H.states.S20, H.states.S22, H.with, H.pickupIDs
local Engine = ns.Engine
-- The owner's rule (0.6.1, design "Owner override"; fix round 1 ruling): the dungeon follows
-- the level fit and the dungeon quests the player can do now, never travel.
-- "Best at" is the middle of the dungeon's level range, rounded down. A quest to do: one the
-- player can take now (any colour the engine lets them take) or has in the log, a listed
-- quest or a step of a chain leading to one; level-locked (soon) quests are not.
-- The fixture: BFD 22-28 (Best at 25), quests 1199 (r20 L24), 1275 (r18 L24), 6563 (r18 L24),
-- 6922 (r19 L23). WC 15-24 (Best at 19), one quest 1486 (r17 L21).

local function completedWith(ids)
  local out = { [4762] = true, [965] = true }
  for _, id in ipairs(ids) do out[id] = true end
  return out
end

-- every BFD and WC quest done
local ALL_DONE = completedWith({ 1199, 1275, 6563, 6922, 1486 })

local function entry(d2, s, key)
  for _, e in ipairs(ns.Dungeons.rank(d2, s)) do
    if e.key == key then return e end
  end
end

-- The reason names the level fit and the quests to do; never travel.
local function assertReason(d)
  assert.is_nil(d.reason:find("way", 1, true), d.reason)
  assert.is_truthy(d.reason:match("^Best at %d+ — %d+ quests? to do$") or d.reason:match("^Best at %d+ — All quests done$")
    or d.reason:match("^Best at %d+$"), d.reason)
end

describe("Dungeons.recommend: level fit", function()
  it("no dungeon when no dungeon's level range holds the player's level", function()
    assert.is_nil(Engine.compute(db, with(S18, { level = 14 })).dungeon) -- WC starts at 15
    assert.is_nil(Engine.compute(db, with(S20, { level = 29, log = {}, completed = {} })).dungeon) -- BFD ends at 28
  end)

  it("never a dungeon below its minimum level: WC at 18, not BFD (22-28)", function()
    local d = Engine.compute(db, S18).dungeon
    assert.equals("WC", d.key)
    assert.is_true(d.minLevel <= 18 and 18 <= d.maxLevel)
  end)

  it("Best at is the middle of the level range, rounded down", function()
    local d = Engine.compute(db, S22).dungeon
    assert.equals("BFD", d.key)
    assert.equals(25, d.bestLevel) -- (22 + 28) / 2
    assert.equals("Best at 25 — 4 quests to do", d.reason)
    assertReason(d)
    assert.equals(19, Engine.compute(db, S18).dungeon.bestLevel) -- floor((15 + 24) / 2)
  end)

  it("Best at does not depend on the quests", function()
    local d2 = H.dbWith(ns, function(data)
      for _, id in ipairs({ 1199, 1275, 6563, 6922 }) do data.quests[id][6] = 26; data.quests[id][5] = 22 end
    end)
    assert.equals(25, Engine.compute(d2, S22).dungeon.bestLevel)
    assert.equals(25, Engine.compute(d2, with(S22, { completed = ALL_DONE })).dungeon.bestLevel)
  end)

  it("dungeons listing the same quests share a Best at only when their ranges match", function()
    -- AAA (20-26) and ZZZ (22-28) list BFD's quests, like the Scarlet Monastery wings
    local d2 = H.dbWith(ns, function(data)
      for key, range in pairs({ AAA = { 20, 26 }, ZZZ = { 22, 28 } }) do
        local d = H.copyRec(data.dungeons.BFD)
        d.minLevel, d.maxLevel = range[1], range[2]
        data.dungeons[key] = d
      end
    end)
    assert.equals(23, entry(d2, S22, "AAA").bestLevel)
    assert.equals(25, entry(d2, S22, "ZZZ").bestLevel)
    assert.equals(25, entry(d2, S22, "BFD").bestLevel)
  end)

  it("the nearer Best at wins among dungeons with quests to do", function()
    assert.equals("BFD", Engine.compute(db, with(S22, { level = 24 })).dungeon.key) -- gap 1; WC 5
    assert.equals("WC", Engine.compute(db, S20).dungeon.key)                       -- gap 1; BFD out of range
  end)

  it("still recommends at the maximum level, never above it", function()
    assert.equals("BFD", Engine.compute(db, with(S20, { level = 28 })).dungeon.key)
  end)
end)

describe("Dungeons.recommend: no travel", function()
  -- Adds a dungeon `key` with copies of the BFD quests (IDs base+1..base+4), then applies
  -- `over` to the dungeon record and `edit(quests, ids)` to the data.
  local function withDungeon(key, base, over, edit)
    return H.dbWith(ns, function(data)
      local ids = {}
      for i, src in ipairs({ 1199, 1275, 6563, 6922 }) do
        local r = H.copyRec(data.quests[src])
        r[23] = key
        data.quests[base + i] = r
        ids[i] = base + i
      end
      local d = H.copyRec(data.dungeons.BFD)
      d.quests = ids
      for k, v in pairs(over or {}) do d[k] = v end
      data.dungeons[key] = d
      if edit then edit(data.quests, ids) end
    end)
  end

  it("where the player stands changes nothing", function()
    local here = Engine.compute(db, S22).dungeon
    for _, at in ipairs({ { 1440, 14.0, 14.0 }, { 1432, 90.0, 90.0 }, { 1411, 5.0, 95.0 } }) do
      local d = Engine.compute(db, with(S22, { mapID = at[1], x = at[2], y = at[3] })).dungeon
      assert.same({ here.key, here.reason, here.questCount, here.xp }, { d.key, d.reason, d.questCount, d.xp })
    end
  end)

  it("a far entrance and far givers do not lose: equal fit and quests go to the lower key", function()
    local d2 = withDungeon("AFAR", 9100, { entrance = { 1432, 90.0, 90.0 } }, function(q, ids)
      for _, id in ipairs(ids) do q[id][11] = { 1, 9999, 1432, 90.0, 90.0 }; q[id][12] = q[id][11] end
    end)
    assert.equals("AFAR", Engine.compute(d2, S22).dungeon.key)
  end)

  it("a near entrance does not win either", function()
    local d2 = withDungeon("ZNEAR", 9100, { entrance = { 1439, 38.0, 41.0 } })
    assert.equals("BFD", Engine.compute(d2, S22).dungeon.key)
  end)

  describe("ranking", function()
    it("all quests done ranks below quests to do at the same fit", function()
      local d2 = withDungeon("ABD", 9100)
      assert.equals("ABD", Engine.compute(d2, S22).dungeon.key) -- the tie goes to the lower key
      local d = Engine.compute(d2, with(S22, { completed = completedWith({ 9101, 9102, 9103, 9104 }) })).dungeon
      assert.equals("BFD", d.key)
      assert.is_false(d.allDone)
    end)

    it("level-locked quests never beat quests to do, even at the nearest Best at", function()
      -- LOCK (20-24, Best at 22: gap 0 at 22) has only quests needing level 24 (soon at 22)
      local d2 = withDungeon("LOCK", 9100, { minLevel = 20, maxLevel = 24 }, function(q, ids)
        for _, id in ipairs(ids) do q[id][5] = 24 end
      end)
      local s = H.with(S22, {})
      assert.equals(0, #entry(d2, s, "LOCK").open)
      assert.equals("BFD", Engine.compute(d2, s).dungeon.key)
    end)

    it("red quests (too high to take) never beat quests to do either", function()
      local d2 = withDungeon("RED", 9100, { minLevel = 20, maxLevel = 24 }, function(q, ids)
        for _, id in ipairs(ids) do q[id][6] = 27 end -- red at 22
      end)
      assert.equals(0, #entry(d2, S22, "RED").open)
      assert.equals("BFD", Engine.compute(d2, S22).dungeon.key)
    end)

    it("quests to do rank above a nearer Best at", function()
      -- at 24 BFD is nearer (gap 1) but done; WC (gap 5) has 1486
      local d = Engine.compute(db, with(S22, { level = 24, completed = completedWith({ 1199, 1275, 6563, 6922 }) })).dungeon
      assert.equals("WC", d.key)
      assert.equals("Best at 19 — 1 quest to do", d.reason)
    end)

    it("at the same fit more quests to do come first, then the lower key", function()
      local d2 = withDungeon("ABD", 9100)
      local s = with(S22, { completed = completedWith({ 9101 }) }) -- ABD: 3 to do, BFD: 4
      assert.equals("BFD", Engine.compute(d2, s).dungeon.key)
      -- BFD (4) ties WC (1) on the fit at 22 (gaps 3 and 3)
      assert.equals(3, entry(db, S22, "WC").gap)
      assert.equals("BFD", Engine.compute(db, S22).dungeon.key)
    end)
  end)
end)

describe("Dungeons.recommend: the quests to do", function()
  it("an orange quest the player can take is one, and a pickup (dungeon quests are group content)", function()
    local d2 = H.dbWith(ns, function(data) data.quests[1199][6] = 25 end) -- orange at 22
    local d = Engine.compute(d2, S22).dungeon
    assert.equals(4, d.questCount)
    assert.is_truthy(H.pickupFor(d, 1199))
  end)

  it("one in the log, at any colour, is an inLog pickup", function()
    local d2 = H.dbWith(ns, function(data) data.quests[1199][6] = 25 end)
    local s = with(S22, { log = { [966] = { complete = false }, [4730] = { complete = true },
      [1199] = { complete = false } } })
    local d = Engine.compute(d2, s).dungeon
    assert.equals(4, d.questCount)
    assert.is_true(H.pickupFor(d, 1199).inLog)
  end)

  it("not one the player takes only soon (level-locked)", function()
    local d2 = H.dbWith(ns, function(data) data.quests[1199][5] = 24; data.quests[1275][5] = 24 end)
    local d = Engine.compute(d2, S22).dungeon
    assert.equals(2, d.questCount)
    assert.same({ 6563, 6922 }, pickupIDs(d))
    assert.equals("Best at 25 — 2 quests to do", d.reason)
  end)

  it("not a red one (too high to take), a grey one or an ignored one", function()
    local red = H.dbWith(ns, function(data) data.quests[1199][6] = 27 end)
    assert.equals(3, Engine.compute(red, S22).dungeon.questCount)
    -- 6922 at level 20 is grey at 28 (grey up to 21)
    local grey = H.dbWith(ns, function(data) data.quests[6922][6] = 20 end)
    local d = Engine.compute(grey, with(S22, { level = 28 })).dungeon
    assert.equals("BFD", d.key)
    assert.equals(3, d.questCount)
    assert.equals(3, Engine.compute(db, with(S22, { ignored = { [1199] = true } })).dungeon.questCount)
  end)

  it("a listed quest without the dungeon flag counts (#40)", function()
    local d2 = H.dbWith(ns, function(data)
      local r = H.copyRec(data.quests[6922])
      r[9] = 0; r[23] = nil
      data.quests[9201] = r
      table.insert(data.dungeons.BFD.quests, 9201)
    end)
    local d = Engine.compute(d2, with(S22, { completed = ALL_DONE })).dungeon
    assert.equals("BFD", d.key)
    assert.equals(1, d.questCount)
    assert.same({ 9201 }, pickupIDs(d))
  end)

  it("a listed quest the addon's data does not have counts for nothing", function()
    local d2 = H.dbWith(ns, function(data) table.insert(data.dungeons.BFD.quests, 99999) end)
    assert.equals(4, Engine.compute(d2, S22).dungeon.questCount)
    local d = Engine.compute(d2, with(S22, { completed = ALL_DONE })).dungeon
    assert.equals("BFD", d.key)
    assert.is_true(d.allDone)
  end)

  it("BFD at 22 with pickups in route order and the Contract C shape", function()
    local d = Engine.compute(db, S22).dungeon
    assert.same({ 1199, 1275, 6563, 6922 }, pickupIDs(d))
    assert.equals("Blackfathom Deeps", d.name)
    assert.equals(22, d.minLevel); assert.equals(28, d.maxLevel); assert.equals(5, d.groupSize)
    assert.equals(4, d.questCount)
    assert.equals(2250 + 2100 + 2000 + 2050, d.xp)
    assert.is_false(d.allDone)
    assert.same({ mapID = 1440, x = 14.0, y = 14.0 }, d.entrance)
    assert.same({ false, false, false, false },
      { d.pickups[1].inLog, d.pickups[2].inLog, d.pickups[3].inLog, d.pickups[4].inLog })
  end)

  it("WC at 18: its orange quest is to do and a pickup", function()
    local d = Engine.compute(db, S18).dungeon
    assert.equals("Best at 19 — 1 quest to do", d.reason)
    assert.same({ 1486 }, pickupIDs(d))
  end)

  it("elite quests off keeps BFD and its four pickups (dungeon quests are not elite filler)", function()
    local d = Engine.compute(db, with(S22, { settings = { elite = false, dungeons = true } })).dungeon
    assert.equals("BFD", d.key)
    assert.same({ 1199, 1275, 6563, 6922 }, pickupIDs(d))
  end)

  it("respects the setting", function()
    assert.is_nil(Engine.compute(db, with(S22, { settings = { elite = true, dungeons = false } })).dungeon)
  end)

  it("skips a dungeon that is not live, or of the other faction", function()
    -- AWC: WC's record under a lower key
    local function withAWC(over)
      return H.dbWith(ns, function(data)
        local d = H.copyRec(data.dungeons.WC)
        for k, v in pairs(over) do d[k] = v end
        data.dungeons.AWC = d
      end)
    end
    assert.equals("AWC", Engine.compute(withAWC({}), S18).dungeon.key)
    assert.equals("WC", Engine.compute(withAWC({ live = false }), S18).dungeon.key)
    assert.equals("WC", Engine.compute(withAWC({ faction = 2 }), S18).dungeon.key)
    assert.equals("AWC", Engine.compute(withAWC({ faction = 1 }), S18).dungeon.key)
  end)
end)

describe("Dungeons.recommend: chains that end in a dungeon quest", function()
  -- 9300 -> 9301 -> 6922: two plain quests (Darkshore, level 21) lead to BFD's 6922. The other
  -- BFD quests are done.
  local function chainDb(edit)
    return H.dbWith(ns, function(data)
      local q = data.quests
      local a = H.copyRec(q[4763]); a[19] = nil; a[6] = 21; a[5] = 15; a[17] = 1000
      local b = H.copyRec(a); b[19] = { all = { 9300 } }
      q[9300], q[9301] = a, b
      q[6922][19] = { all = { 9301 } }
      if edit then edit(data) end
    end)
  end
  local function at(completedIDs, over)
    return with(S22, H.with({ completed = completedWith(completedIDs) }, over))
  end

  it("its step to take now is the quest to do", function()
    local d = Engine.compute(chainDb(), at({ 1199, 1275, 6563 })).dungeon
    assert.equals("BFD", d.key) -- 1 to do, like WC: the lower key
    assert.equals(1, d.questCount)
    assert.equals("Best at 25 — 1 quest to do", d.reason)
    assert.same({ 9300 }, pickupIDs(d))
  end)

  it("moves along the chain until the dungeon quest is done", function()
    local d = Engine.compute(chainDb(), at({ 1199, 1275, 6563, 9300 })).dungeon
    assert.same({ 9301 }, pickupIDs(d))
    d = Engine.compute(chainDb(), at({ 1199, 1275, 6563, 9300, 9301 })).dungeon
    assert.same({ 6922 }, pickupIDs(d))
    d = Engine.compute(chainDb(), at({ 1199, 1275, 6563, 9300, 9301, 6922, 1486 })).dungeon
    assert.equals("BFD", d.key)
    assert.is_true(d.allDone)
    assert.equals("Best at 25 — All quests done", d.reason)
  end)

  it("a step in the log is to do", function()
    local d = Engine.compute(chainDb(), at({ 1199, 1275, 6563, 9300 }, { log = { [9301] = { complete = false } } })).dungeon
    assert.equals("BFD", d.key)
    assert.equals(1, d.questCount)
    assert.is_true(H.pickupFor(d, 9301).inLog)
  end)

  it("a first step the player takes only soon, or a grey one, is not", function()
    for _, edit in ipairs({
      function(data) data.quests[9300][5] = 24 end,                            -- soon at 22
      function(data) data.quests[9300][6] = 15; data.quests[9300][5] = 10 end, -- grey at 22
    }) do
      local d2 = chainDb(edit)
      assert.equals("WC", Engine.compute(d2, at({ 1199, 1275, 6563 })).dungeon.key)
      -- WC done too: BFD has a quest for this character, none to do yet
      local d = Engine.compute(d2, at({ 1199, 1275, 6563, 1486 })).dungeon
      assert.equals("BFD", d.key)
      assert.same({ 0, false, "Best at 25" }, { d.questCount, d.allDone, d.reason })
      assert.same({}, d.pickups)
    end
  end)

  it("a blocked chain makes its dungeon quest none of this character's", function()
    local d2 = chainDb(function(data) data.quests[9300][2] = 2 end) -- Horde only
    local d = Engine.compute(d2, at({ 1199, 1275, 6563, 1486 })).dungeon
    assert.equals("BFD", d.key)
    assert.is_true(d.allDone) -- the three it can do are done
  end)

  it("a stub step (not in the addon's quest data) counts for nothing", function()
    -- 9300 -> stub 9400 -> 6922
    local d2 = chainDb(function(data)
      data.questStubs = { [9400] = { "A Stub Step", 21, 15, 1, nil, nil, { all = { 9300 } } } }
      data.quests[6922][19] = { all = { 9400 } }
    end)
    local s = at({ 1199, 1275, 6563 })
    assert.same({ 9300 }, entry(d2, s, "BFD").open)
    -- 9300 done: only the stub is next; nothing to do
    assert.same({}, entry(d2, at({ 1199, 1275, 6563, 9300 }), "BFD").open)
  end)

  it("a step two dungeon quests wait on counts once", function()
    local d2 = chainDb(function(data) data.quests[1275][19] = { all = { 9301 } } end)
    local d = Engine.compute(d2, at({ 1199, 6563 })).dungeon
    assert.equals(1, d.questCount) -- 9300
    assert.same({ 9300 }, pickupIDs(d))
  end)
end)

describe("Dungeons.recommend: All quests done", function()
  it("only when the character had quests there and has done every one", function()
    local d = Engine.compute(db, with(S22, { completed = ALL_DONE })).dungeon
    assert.equals("BFD", d.key) -- gap 3 like WC; the lower key
    assert.is_true(d.allDone)
    assert.same({ 0, 0, {} }, { d.questCount, d.xp, d.pickups })
    assert.equals("Best at 25 — All quests done", d.reason)
  end)

  it("never for a dungeon without quests for this character: its reason is the level fit", function()
    -- every fixture dungeon quest is Alliance only
    local d = Engine.compute(db, with(H.states.H20, { level = 22 })).dungeon
    assert.equals("BFD", d.key)
    assert.same({ 0, false, "Best at 25" }, { d.questCount, d.allDone, d.reason })
    -- 1486 Horde only: WC has nothing for the Alliance player at 18
    local d2 = H.dbWith(ns, function(data) data.quests[1486][2] = 2 end)
    d = Engine.compute(d2, S18).dungeon
    assert.equals("WC", d.key)
    assert.same({ false, "Best at 19" }, { d.allDone, d.reason })
  end)

  it("not while a quest waits for a higher level", function()
    -- 1486 needs level 21: not takeable at 18, nor soon
    local d2 = H.dbWith(ns, function(data) data.quests[1486][5] = 21 end)
    local d = Engine.compute(d2, S18).dungeon
    assert.equals("WC", d.key)
    assert.same({ 0, false, "Best at 19" }, { d.questCount, d.allDone, d.reason })
  end)
end)

describe("Dungeons.reasonFor", function()
  it("names the level fit and the quests to do", function()
    local r = ns.Dungeons.reasonFor
    assert.equals("Best at 25 — 1 quest to do", r(25, 1))
    assert.equals("Best at 25 — 5 quests to do", r(25, 5))
    assert.equals("Best at 25 — All quests done", r(25, 0, true))
    assert.equals("Best at 25", r(25, 0, false))
  end)
end)
