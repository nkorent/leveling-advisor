local H = require("spec.helpers.engine")

describe("Candidates and ZoneScore", function()
  local ns, db, Candidates, ZoneScore
  local S18, with = H.states.S18, H.with

  before_each(function()
    ns = H.load()
    db = ns.DB.new(H.data())
    Candidates, ZoneScore = ns.Candidates, ns.ZoneScore
  end)

  local function mapIDs(zones)
    local out = {}
    for i, z in ipairs(zones) do out[i] = z.mapID end
    return out
  end

  it("S18 ranks Darkshore, Ashenvale, Loch Modan with reasons", function()
    local z = ZoneScore.rank(db, S18, Candidates.build(db, S18))
    assert.same({ 1439, 1440, 1432 }, { z[1].mapID, z[2].mapID, z[3].mapID })
    assert.equals("You are here — finish before you leave", z[1].reason)
    assert.is_true(z[1].isHere)
    assert.equals("Next zone — walk south", z[2].reason)
    -- Loch Modan's only quest (1081, level 15) is green at 18; the boat reason is in "ZoneScore
    -- level fit" below
    assert.equals("Catch up — 1 quest you skipped at your level", z[3].reason)
    assert.equals(6, z[1].questCount)
    assert.equals(7030, z[1].xp)
    assert.equals(1, z[1].chains)
    assert.equals(3, z[2].questCount) -- 991 (level 21) is orange at 18: Later, not counted
  end)

  it("never names the other faction's transport as the reason", function()
    local s = with(S18, { mapID = 1440, x = 40, y = 10 })
    -- 1081 made yellow (level 17), so Loch Modan's reason comes from the links, not "Catch up"
    local data = H.data()
    data.quests[1081][6] = 17
    local db = ns.DB.new(data)
    local z = ZoneScore.rank(db, s, Candidates.build(db, s))
    local found
    for _, r in ipairs(z) do
      if r.mapID == 1432 then found = r end
      assert.is_nil((r.reason or ""):find("zeppelin", 1, true))
    end
    assert.is_truthy(found)
    assert.equals("Most XP for your level", found.reason)
  end)

  it("S18 scores: 6825.0, 1629.3 and -1583.6 (hub bonus, fit weight, no travel at home, travel elsewhere)", function()
    local z = ZoneScore.rank(db, S18, Candidates.build(db, S18))
    local W = ns.Tuning.ZONE_TRAVEL_WEIGHT
    assert.equals(4, W)
    assert.near(6825.0, z[1].score, 0.05)
    -- Ashenvale: 991 (orange) is not counted, so 1010 and 1007 share a hub of two:
    -- (1450 + 1350) x 1.25 + 1200 - 767.7 travel x 4 (1.8.0: ZONE_TRAVEL_WEIGHT)
    assert.near(4700 - W * 767.67, z[2].score, 0.2)
    -- Loch Modan: 1081 is green, weighted 0.8: 900 x 0.8 - 575.9 travel x 4
    assert.near(720 - W * 575.9, z[3].score, 0.4)
  end)

  it("never lists the other faction's zone", function()
    local z = ZoneScore.rank(db, S18, Candidates.build(db, S18))
    assert.same({ 1439, 1440, 1432 }, mapIDs(z)) -- Durotar (1411) is Horde-only
  end)

  it("never lists the other faction's zone, even with quests the player can take there", function()
    -- A neutral (faction 3) quest in Horde Durotar, worth more than Loch Modan's whole score.
    local function patched(zoneFaction)
      local data = H.data()
      local r = {}
      for k, v in pairs(data.quests[840]) do r[k] = v end
      r[1], r[2], r[5], r[6], r[17] = "Neutral Errand", 3, 16, 18, 4000
      data.quests[8000] = r
      data.zones[1411].faction = zoneFaction
      return ns.DB.new(data)
    end
    local hordeDb = patched(2)
    local c = Candidates.build(hordeDb, S18)
    assert.equals("eligible", H.candidateFor(c, 8000).status)
    assert.same({ 1439, 1440, 1432 }, mapIDs(ZoneScore.rank(hordeDb, S18, c)))
    -- control: the same quest in a contested Durotar does rank, so only the faction rule hides it
    -- (at Travel's own cost: at 4 times it the far zone is not among the three listed)
    ns.Tuning.ZONE_TRAVEL_WEIGHT = 1
    local openDb = patched(3)
    local ranked = mapIDs(ZoneScore.rank(openDb, S18, Candidates.build(openDb, S18)))
    assert.is_truthy(table.concat(ranked, ","):find("1411", 1, true), table.concat(ranked, ","))
  end)

  -- 0.6.1 #43: the zone-level guard (ZoneScore's usableZone), apart from the candidate filter
  it("never lists a zone that is not live, even with quests the player can take there", function()
    local closed = H.dbWith(ns, function(data) data.zones[1440].live = false end)
    local c = Candidates.build(closed, S18)
    assert.equals("eligible", H.candidateFor(c, 1010).status) -- Ashenvale's quests stay candidates
    assert.same({ 1439, 1432 }, mapIDs(ZoneScore.rank(closed, S18, c)))
  end)

  it("elite setting off drops elite quests from candidates", function()
    local s = with(S18, { settings = { elite = false, dungeons = true } })
    assert.is_nil(H.candidateFor(Candidates.build(db, s), 1000))
  end)

  it("elite setting off keeps an elite quest that is in the log", function()
    local s = with(S18, {
      settings = { elite = false, dungeons = true },
      log = { [966] = { complete = false }, [4730] = { complete = true }, [1000] = { complete = false } },
    })
    local found = H.candidateFor(Candidates.build(db, s), 1000)
    assert.is_not_nil(found)
    assert.equals("progress", found.status)
  end)

  it("player's zone is not pinned when it has fewer than 2 quests", function()
    local s = with(S18, {
      completed = { [4762] = true, [965] = true, [4763] = true, [5061] = true, [1000] = true,
                    [7003] = true, [966] = true, [4730] = true },
      log = {},
    })
    local z = ZoneScore.rank(db, s, Candidates.build(db, s))
    -- Darkshore keeps one quest (1200 XP) and falls to second place
    assert.same({ 1440, 1439, 1432 }, mapIDs(z))
    assert.is_true(z[2].isHere)
  end)

  -- Hand-built candidates: one quest per entry, XP given directly, yellow (full weight).
  local function cand(id, mapID, x, y, xp, extra)
    local q = { id = id, zone = mapID, giver = { mapID = mapID, x = x, y = y } }
    for k, v in pairs(extra or {}) do q[k] = v end
    return { quest = q, status = "eligible", fit = "yellow", xp = xp }
  end
  -- The player stands in Darkshore (1439), so that zone has no travel cost; every list given
  -- here is Darkshore's alone.
  local function homeScore(list)
    return ZoneScore.rank(db, S18, list)[1].score
  end

  describe("score formula", function()
    it("adds 25% per extra giver at the same hub", function()
      -- three givers at one spot: factor 1.5 each
      assert.near(4500, homeScore({
        cand(1, 1439, 40, 40, 1000), cand(2, 1439, 40, 40, 1000), cand(3, 1439, 40, 40, 1000),
      }), 1e-6)
    end)

    it("does not give a hub bonus to givers that are far apart", function()
      assert.near(3000, homeScore({
        cand(1, 1439, 10, 10, 1000), cand(2, 1439, 50, 50, 1000), cand(3, 1439, 90, 90, 1000),
      }), 1e-6)
    end)

    it("caps the hub bonus at +100%", function()
      -- six givers at one spot: 1 + min(0.25 * 5, 1.0) = 2.0 each, not 2.25
      local list = {}
      for i = 1, 6 do list[i] = cand(i, 1439, 40, 40, 1000) end
      assert.near(12000, homeScore(list), 1e-6)
    end)

    it("halves elite and group quests", function()
      assert.near(2000, homeScore({
        cand(1, 1439, 10, 10, 1000),
        cand(2, 1439, 50, 50, 1000, { elite = true }),
        cand(3, 1439, 90, 90, 1000, { groupSize = 2 }),
      }), 1e-6) -- 1000 + 500 + 500
    end)

    -- 0.6.1 #45: a zone's chain count names each chain once
    it("counts a chain once, however many of its quests the zone has", function()
      local z = ZoneScore.rank(db, S18, {
        cand(1, 1439, 10, 10, 100, { chain = { id = 50 } }), cand(2, 1439, 50, 50, 100, { chain = { id = 50 } }),
        cand(3, 1439, 90, 90, 100, { chain = { id = 60 } }), cand(4, 1439, 30, 30, 100),
      })
      assert.same({ 1439, 2 }, { z[1].mapID, z[1].chains })
    end)

    it("subtracts travel for a zone the player is not in", function()
      local z = ZoneScore.rank(db, S18, { cand(1, 1440, 50, 50, 1000), cand(2, 1439, 10, 10, 100), cand(3, 1439, 90, 90, 100) })
      -- Ashenvale: 1000 minus the walk there (767.7 to its centre) at ZONE_TRAVEL_WEIGHT
      assert.same({ 1439, 1440 }, mapIDs(z))
      assert.near(1000 - ns.Tuning.ZONE_TRAVEL_WEIGHT * 767.67, z[2].score, 0.2)
    end)
  end)

  describe("ordering and limits", function()
    local function zoneDb(extra)
      local data = H.data()
      for _, id in ipairs(extra) do
        local z = {}
        for k, v in pairs(data.zones[1440]) do z[k] = v end
        z.name = "Zone " .. id
        z.links = {}
        data.zones[id] = z
      end
      return ns.DB.new(data)
    end

    it("pins the player's zone first when it has 2 quests, despite a lower score", function()
      local z = ZoneScore.rank(db, S18, {
        cand(1, 1439, 10, 10, 100), cand(2, 1439, 90, 90, 100), cand(3, 1440, 50, 50, 5000),
      })
      assert.same({ 1439, 1440 }, mapIDs(z))
      assert.is_true(z[1].score < z[2].score)
    end)

    it("does not pin the player's zone with one quest", function()
      local z = ZoneScore.rank(db, S18, { cand(1, 1439, 10, 10, 100), cand(3, 1440, 50, 50, 5000) })
      assert.same({ 1440, 1439 }, mapIDs(z))
    end)

    it("keeps only the best 3 zones", function()
      local d = zoneDb({ 1500, 1501, 1502, 1503 })
      local z = ZoneScore.rank(d, S18, {
        cand(1, 1500, 50, 50, 40000), cand(2, 1501, 50, 50, 30000),
        cand(3, 1502, 50, 50, 20000), cand(4, 1503, 50, 50, 10000),
      })
      assert.same({ 1500, 1501, 1502 }, mapIDs(z))
    end)

    it("sorts equal scores by ascending map ID", function()
      local d = zoneDb({ 1500, 1501 })
      -- the 1501 quest has the lower ID, so it is seen first; the sort must still put 1500 first
      local z = ZoneScore.rank(d, S18, { cand(1, 1501, 50, 50, 9000), cand(2, 1500, 50, 50, 9000) })
      assert.equals(z[1].score, z[2].score)
      assert.same({ 1500, 1501 }, mapIDs(z))
    end)

    -- 0.9.0 (green before grey): a zone's value counts what its quests would lose if left for
    -- later. expiring: the sum of each counted quest's XP x XP.loss, the share it loses at the
    -- player's next level; the score adds it at Tuning.ZONE_GREEN_URGENCY. S18 is level 18: a
    -- level-13 quest (5 below) loses 0.2 of its XP at 19, a level-11 one (7 below) 0.2 too, a
    -- level-16 one nothing.
    describe("the expiring value (green before grey)", function()
      it("is the XP the zone's quests lose at the next level", function()
        local z = ZoneScore.rank(db, S18, {
          cand(1, 1439, 10, 10, 1000, { level = 13, xp = 1000 }),
          cand(2, 1439, 50, 50, 1200, { level = 11, xp = 2000 }),
          cand(3, 1439, 90, 90, 1500, { level = 16, xp = 1500 }),
        })
        assert.near(600, z[1].expiring, 1e-6)  -- 1000 x 0.2 + 2000 x 0.2
      end)

      it("adds ZONE_GREEN_URGENCY x the expiring value to the score", function()
        local Z = ns.Tuning.ZONE_GREEN_URGENCY
        assert.is_true(Z > 0)
        assert.near(1000 + Z * 200, homeScore({ cand(1, 1439, 10, 10, 1000, { level = 13, xp = 1000 }) }), 1e-6)
        -- a yellow quest loses nothing: its score is its XP alone
        assert.near(1000, homeScore({ cand(1, 1439, 10, 10, 1000, { level = 18, xp = 1000 }) }), 1e-6)
      end)

      it("ranks a zone of expiring greens above an equal zone without them", function()
        -- equal XP and travel; without the expiring value 1500 would go first (ascending map ID)
        local d = zoneDb({ 1500, 1501 })
        local z = ZoneScore.rank(d, S18, {
          cand(1, 1500, 50, 50, 1000, { level = 18, xp = 1000 }),
          cand(2, 1501, 50, 50, 1000, { level = 13, xp = 1000 }),
        })
        assert.same({ 1501, 1500 }, mapIDs(z))
        assert.near(z[2].score + ns.Tuning.ZONE_GREEN_URGENCY * 200, z[1].score, 1e-6)
      end)

      -- While the player's zone is pinned it is done first: the others are reached levels later,
      -- when what they lose at the next level now no longer applies (the evaluation: weighing it
      -- then picked a worse next zone)
      it("does not reorder the other zones while the player's zone is pinned", function()
        local d = zoneDb({ 1500, 1501 })
        local z = ZoneScore.rank(d, S18, {
          cand(1, 1439, 10, 10, 100), cand(2, 1439, 90, 90, 100),
          cand(3, 1500, 50, 50, 1000, { level = 18, xp = 1000 }),
          cand(4, 1501, 50, 50, 1000, { level = 13, xp = 1000 }),
        })
        assert.same({ 1439, 1500, 1501 }, mapIDs(z))
        assert.equals(z[2].score, z[3].score)
        assert.near(200, z[3].expiring, 1e-6)
        -- with one quest here nothing is pinned, and the expiring zone goes before the other
        z = ZoneScore.rank(d, S18, {
          cand(1, 1439, 10, 10, 100),
          cand(3, 1500, 50, 50, 1000, { level = 18, xp = 1000 }),
          cand(4, 1501, 50, 50, 1000, { level = 13, xp = 1000 }),
        })
        local order = table.concat(mapIDs(z), ",")
        assert.is_truthy(order:find("1501,.*1500"), order)
      end)

      it("keeps the player's zone pinned first (the evaluation: leaving it does not pay)", function()
        local z = ZoneScore.rank(db, S18, {
          cand(1, 1439, 10, 10, 100, { level = 18, xp = 100 }), cand(2, 1439, 90, 90, 100, { level = 18, xp = 100 }),
          cand(3, 1440, 50, 50, 5000, { level = 13, xp = 5000 }),
        })
        assert.same({ 1439, 1440 }, mapIDs(z))
        assert.equals(0, z[1].expiring)
        assert.near(1000, z[2].expiring, 1e-6)
      end)

      it("keeps the reasons' wording", function()
        local z = ZoneScore.rank(db, S18, {
          cand(1, 1439, 10, 10, 100), cand(2, 1439, 90, 90, 100),
          cand(3, 1440, 50, 50, 5000, { level = 13, xp = 5000 }),
        })
        assert.equals("You are here — finish before you leave", z[1].reason)
        assert.equals("Next zone — walk south", z[2].reason)
      end)
    end)

    -- 0.9.0 Task 3: while the guide leads the player to a zone (state.travelTo, set by the advisor
    -- while its legs are followed), that zone holds the pin in place of the player's own: a zone
    -- the trip passes through does not take it over.
    describe("the zone the player travels to (state.travelTo)", function()
      local here = { cand(1, 1439, 10, 10, 5000), cand(2, 1439, 90, 90, 5000) }

      it("is pinned first in place of the player's zone, and the player's zone is no 'finish here'", function()
        local d = zoneDb({ 1500 })
        local list = { here[1], here[2], cand(3, 1500, 50, 50, 100), cand(4, 1440, 50, 50, 2000) }
        assert.same({ 1439, 1440, 1500 }, mapIDs(ZoneScore.rank(d, S18, list)))
        local z = ZoneScore.rank(d, with(S18, { travelTo = 1500 }), list)
        assert.same({ 1500, 1439, 1440 }, mapIDs(z))
        assert.is_true(z[2].isHere)
        assert.are_not.equal("You are here — finish before you leave", z[2].reason)
        -- the destination itself, with one quest, is pinned all the same
        assert.equals(1, z[1].questCount)
      end)

      it("weighs no expiring value while it is pinned, as for the player's zone", function()
        local d = zoneDb({ 1500, 1501 })
        local z = ZoneScore.rank(d, with(S18, { travelTo = 1440 }), {
          cand(1, 1440, 50, 50, 10),
          cand(3, 1500, 50, 50, 1000, { level = 18, xp = 1000 }),
          cand(4, 1501, 50, 50, 1000, { level = 13, xp = 1000 }),
        })
        assert.same({ 1440, 1500, 1501 }, mapIDs(z))
        assert.equals(z[2].score, z[3].score)
      end)

      it("leaves the player's pin as it is when the zone has nothing to rank, or is the player's own", function()
        local list = { here[1], here[2], cand(4, 1440, 50, 50, 9000) }
        assert.same({ 1439, 1440 }, mapIDs(ZoneScore.rank(db, with(S18, { travelTo = 1432 }), list)))
        local z = ZoneScore.rank(db, with(S18, { travelTo = 1439 }), list)
        assert.same({ 1439, 1440 }, mapIDs(z))
        assert.equals("You are here — finish before you leave", z[1].reason)
      end)
    end)
  end)
end)

describe("ZoneScore zone kind", function()
  local ns, Candidates, ZoneScore
  before_each(function()
    ns = H.load()
    Candidates, ZoneScore = ns.Candidates, ns.ZoneScore
  end)

  local function rank(kindZone, kind, state)
    local data = H.data()
    data.zones[kindZone].kind = kind
    local db = ns.DB.new(data)
    return ZoneScore.rank(db, state, Candidates.build(db, state))
  end

  -- 1.8.0: a city ranks for the quests handed in and taken there; away from it, as an errand
  local function cityOf(zones)
    for _, z in ipairs(zones) do
      if z.mapID == 1439 then return z end
    end
  end
  it("ranks a city the player stands in as their zone, never as an errand", function()
    local zones = rank(1439, "city", H.states.S18)
    assert.is_true(#zones > 1) -- the other zones still rank
    local city = cityOf(zones)
    assert.is_true(city.isHere)
    assert.is_nil(city.errand)
  end)
  it("never recommends a battleground", function()
    local zones = rank(1439, "battleground", H.states.S18)
    assert.is_true(#zones > 0)
    for _, z in ipairs(zones) do assert.not_equals(1439, z.mapID) end
  end)
  it("a city away from the player is an errand, never a zone to level in", function()
    local s = H.with(H.states.S18, { mapID = 1440, x = 40, y = 10 })
    local city = cityOf(rank(1439, "city", s))
    assert.is_true(city == nil or city.errand == true)
    assert.is_truthy(rank(1439, nil, s)[1])
  end)
  -- 1.8.0, errands: finished quests handed in elsewhere. The player stands in 1440; S18's 4730 is
  -- finished and handed in in 1439.
  describe("errands", function()
    local away = { mapID = 1440, x = 40, y = 10 }
    -- the city's quests are worth 1 XP each, so only what a case sets pays for the trip
    local function ranked(edit, state)
      local db = H.dbWith(ns, function(data)
        data.zones[1439].kind = "city"
        for _, r in pairs(data.quests) do
          if r[8] == 1439 then r[17] = 1 end
        end
        if edit then edit(data) end
      end)
      state = state or H.with(H.states.S18, away)
      return ZoneScore.rank(db, state, Candidates.build(db, state))
    end
    it("one that pays for its detour goes right after the pinned zone, with its reason", function()
      local zones = ranked(function(data) data.quests[4730][17] = 50000 end)
      assert.equals(1440, zones[1].mapID) -- the player's zone, pinned
      assert.equals(1439, zones[2].mapID)
      assert.is_true(zones[2].errand)
      assert.equals("On your way — " .. zones[2].questCount .. " quests to turn in or pick up", zones[2].reason)
    end)
    it("one that does not pay ranks by its score", function()
      local zones = ranked()
      local city = cityOf(zones)
      assert.equals(1440, zones[1].mapID)
      if city then
        assert.is_true(city.score <= 0) -- ranked by its score, like any zone
      end
    end)
    it("counts what its turn-ins unlock", function()
      local function follower(data)
        local r = H.copyRec(data.quests[1010])
        r[17], r[19] = 50000, { all = { 4730 } }
        data.quests[9500] = r
      end
      local zones = ranked(follower)
      assert.equals(1439, zones[2].mapID)
      assert.is_true(zones[2].score > 0)
      -- not a follower the player has no use for: one of the other faction
      local city = cityOf(ranked(function(data)
        follower(data)
        data.quests[9500][2] = 2
      end))
      assert.is_true(city == nil or city.score <= 0)
    end)
    it("a zone that also has quests to take is no errand", function()
      for _, z in ipairs(ranked(function(data) data.zones[1439].kind = nil end)) do assert.is_nil(z.errand) end
    end)
  end)
  it("counts a finished quest where it is handed in, a quest to take where it is given", function()
    local function counts(edit)
      local db = H.dbWith(ns, edit or function() end)
      local n = {}
      for _, z in ipairs(ZoneScore.rank(db, H.states.S18, Candidates.build(db, H.states.S18))) do n[z.mapID] = z.questCount end
      return n
    end
    local before = counts()
    local after = counts(function(data) data.quests[4730][12] = { 1, 3371, 1440, 36.0, 50.0 } end)
    assert.equals(before[1439] - 1, after[1439])
    assert.equals(before[1440] + 1, after[1440])
  end)
  it("an unknown kind is a leveling zone", function()
    assert.equals(1439, rank(1439, "dungeon", H.states.S18)[1].mapID)
  end)
  it("its quests still appear in Right Here", function()
    local data = H.data()
    data.zones[1439].kind = "city"
    local db = ns.DB.new(data)
    local c = Candidates.build(db, H.states.S18)
    local sections = ns.Sections.build(db, H.states.S18, c, ZoneScore.rank(db, H.states.S18, c))
    local here = {}
    for _, row in ipairs(H.find(sections, "here").rows) do here[#here + 1] = row.questID end
    assert.same({ 4763, 7003 }, here) -- Darkshore's, as when it is a leveling zone
  end)
end)

-- Level fit (0.3.0): a zone counts only its yellow and green quests (yellow at full weight,
-- green at Tuning.FIT_WEIGHT.green), the player's zone is pinned only with 2 of them, and a
-- zone of mostly green quests says the player skipped them.
describe("ZoneScore level fit", function()
  local ns, Candidates, ZoneScore
  local S18, with = H.states.S18, H.with

  before_each(function()
    ns = H.load()
    Candidates, ZoneScore = ns.Candidates, ns.ZoneScore
  end)

  local function rank(d, s)
    return ZoneScore.rank(d, s, Candidates.build(d, s))
  end

  local function zoneOf(zones, mapID)
    for _, z in ipairs(zones) do
      if z.mapID == mapID then return z end
    end
    return nil
  end

  it("does not score a zone whose 3 quests are all orange", function()
    -- Loch Modan: 1081 and two copies, all level 21 (orange at 18)
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[1081][6] = 21
      q[8201] = H.copyRec(q[1081]); q[8202] = H.copyRec(q[1081])
    end)
    local c = Candidates.build(d, S18)
    for _, id in ipairs({ 1081, 8201, 8202 }) do assert.equals("later", H.candidateFor(c, id).status) end
    local z = ZoneScore.rank(d, S18, c)
    assert.is_nil(zoneOf(z, 1432))
    assert.same({ 1439, 1440 }, { z[1].mapID, z[2].mapID })
    assert.equals(2, #z)
  end)

  it("does not pin the player's zone with 1 recommendable quest among orange ones", function()
    -- Darkshore keeps one fitting quest (967, 1200 XP); two orange copies stand beside it
    local s = with(S18, {
      completed = { [4762] = true, [965] = true, [4763] = true, [5061] = true, [1000] = true,
                    [7003] = true, [966] = true, [4730] = true },
      log = {},
    })
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      for i, id in ipairs({ 8301, 8302 }) do
        q[id] = H.copyRec(q[967]); q[id][19] = nil; q[id][6] = 21; q[id][17] = 5000 + i
      end
    end)
    local c = Candidates.build(d, s)
    assert.equals("later", H.candidateFor(c, 8301).status)
    local z = ZoneScore.rank(d, s, c)
    local here = zoneOf(z, 1439)
    assert.equals(1, here.questCount)
    assert.equals(1200, here.xp)
    assert.equals(1440, z[1].mapID) -- Ashenvale fits better
  end)

  it("the player's zone with only orange quests is not listed; the top zone fits", function()
    -- the player stands in Loch Modan, whose three quests are all level 21 (orange at 18)
    local s = with(S18, { mapID = 1432, x = 35, y = 47 })
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[1081][6] = 21
      q[8201] = H.copyRec(q[1081]); q[8202] = H.copyRec(q[1081])
    end)
    local z = rank(d, s)
    assert.is_nil(zoneOf(z, 1432))
    assert.is_false(z[1].isHere)
    assert.equals(1439, z[1].mapID) -- Darkshore, all yellow
  end)

  -- Darkshore keeps `n` fitting quests (the rest completed) beside two orange copies.
  local function darkshoreWith(n)
    local done = { 4762, 965, 4763, 5061, 1000, 7003, 966, 4730 }
    local s = with(S18, { completed = {}, log = {} })
    for i = 1, #done - (n - 1) do s.completed[done[i]] = true end
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      for i, id in ipairs({ 8301, 8302 }) do
        q[id] = H.copyRec(q[967]); q[id][19] = nil; q[id][6] = 21; q[id][17] = 5000 + i
      end
    end)
    return d, s
  end

  it("pins the player's zone at exactly 2 recommendable quests, not at 1", function()
    local d, s = darkshoreWith(2)
    local c = Candidates.build(d, s)
    local fitting = 0
    for _, cand in ipairs(c) do
      if cand.quest.zone == 1439 and not cand.quest.dungeonQuest and Candidates.recommendable(cand) then
        fitting = fitting + 1
      end
    end
    assert.equals(2, fitting)
    local z = ZoneScore.rank(d, s, c)
    assert.same({ 1439, true }, { z[1].mapID, z[1].isHere })
    local d1, s1 = darkshoreWith(1)
    local z1 = rank(d1, s1)
    assert.equals(1, zoneOf(z1, 1439).questCount)
    assert.is_false(z1[1].isHere)
  end)

  -- 1.1.1 (the owner: "it recommended going elsewhere for 8 quests instead of Tanaris"): why the
  -- guide leaves the player's zone, for the section's line under the trip step. ZoneScore's
  -- second result: the player's zone, the quests it counts (the pin's count) and the lowest
  -- level within Tuning.MORE_AT_LEVELS above the player's at which a later quest there turns
  -- yellow (Difficulty.goodAt).
  describe("the player's zone (its second result)", function()
    it("counts the zone's quests as the pin does, and the level its orange quests turn yellow at", function()
      local d, s = darkshoreWith(1)
      local _, here = rank(d, s)
      -- 967 fits; 8301 and 8302 (level 21) are orange at 18 and yellow at 19
      assert.same({ mapID = 1439, quests = 1, moreAt = 19 }, here)
      d, s = darkshoreWith(2)
      _, here = rank(d, s)
      assert.same({ mapID = 1439, quests = 2, moreAt = 19 }, here)
    end)

    it("no quest left; later quests further than MORE_AT_LEVELS away give no level", function()
      local d, s = darkshoreWith(1)
      s.completed[967] = true
      local _, here = rank(d, s)
      assert.same({ mapID = 1439, quests = 0, moreAt = 19 }, here)
      -- the orange copies at level 23: yellow at 21, three levels away
      d = H.dbWith(ns, function(data)
        for i, id in ipairs({ 8301, 8302 }) do
          data.quests[id] = H.copyRec(data.quests[967]); data.quests[id][19] = nil
          data.quests[id][6] = 23; data.quests[id][17] = 5000 + i
        end
      end)
      _, here = rank(d, s)
      assert.same({ mapID = 1439, quests = 0 }, here)
    end)

    it("the lowest level counts; a later quest of another zone or a dungeon's does not", function()
      local d, s = darkshoreWith(1)
      d = H.dbWith(ns, function(data)
        local q = data.quests
        for i, id in ipairs({ 8301, 8302, 8303 }) do
          q[id] = H.copyRec(q[967]); q[id][19] = nil; q[id][17] = 5000 + i
        end
        q[8301][6], q[8302][6], q[8303][6] = 22, 22, 21
        q[8302][8] = 1440 -- Ashenvale's
        q[8303][9] = (q[8303][9] or 0) + 32 -- a dungeon's
      end)
      assert.is_true(d:quest(8303).dungeonQuest)
      assert.equals("later", H.candidateFor(ns.Candidates.build(d, s), 8303).status)
      local _, here = rank(d, s)
      assert.same({ mapID = 1439, quests = 1, moreAt = 20 }, here)
    end)

    it("is nil where the player's zone is no leveling zone of theirs", function()
      local d, s = darkshoreWith(1)
      local _, here = rank(d, with(s, { mapID = 9999 }))
      assert.is_nil(here)
      local data = H.data()
      data.zones[1439].kind = "city"
      local city = ns.DB.new(data)
      _, here = rank(city, s)
      assert.is_nil(here)
    end)
  end)

  it("a logged green quest does not count towards 'Catch up'", function()
    local db = ns.DB.new(H.data())
    local function cand(id, status)
      return { quest = { id = id, zone = 1432, giver = { mapID = 1432, x = id, y = id } },
        status = status, xp = 100, fit = "green" }
    end
    local z = ZoneScore.rank(db, S18, { cand(1, "eligible"), cand(2, "progress"), cand(3, "progress") })
    assert.is_nil(z[1].reason:match("^Catch up"))
    local z2 = ZoneScore.rank(db, S18, { cand(1, "eligible"), cand(2, "eligible"), cand(3, "progress") })
    assert.equals("Catch up — 2 quests you skipped at your level", z2[1].reason)
  end)

  it("weights a turn-in at the yellow weight whatever its colour", function()
    local db = ns.DB.new(H.data())
    local function cand(id, x, status, fit)
      return { quest = { id = id, zone = 1439, giver = { mapID = 1439, x = x, y = x } },
        status = status, xp = 1000, fit = fit }
    end
    local z = ZoneScore.rank(db, S18, { cand(1, 10, "eligible", "yellow"), cand(2, 90, "complete", "green") })
    assert.near(2000, z[1].score, 1e-6)
  end)

  it("weights a green quest at Tuning.FIT_WEIGHT.green", function()
    assert.same({ yellow = 1.0, green = 0.8 }, ns.Tuning.FIT_WEIGHT)
    local db = ns.DB.new(H.data())
    local function cand(id, x, xp, fit)
      return { quest = { id = id, zone = 1439, giver = { mapID = 1439, x = x, y = x } },
        status = "eligible", xp = xp, fit = fit }
    end
    local z = ZoneScore.rank(db, S18, { cand(1, 10, 1000, "yellow"), cand(2, 90, 1000, "green") })
    assert.near(1800, z[1].score, 1e-6)
    assert.equals(2000, z[1].xp) -- the XP shown is not weighted
  end)

  it("says 'Catch up' for a zone whose quests are mostly green", function()
    -- Loch Modan: 1081 (15) and a level-14 copy are green at 18, a level-17 copy is yellow
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[8401] = H.copyRec(q[1081]); q[8401][6] = 14
      q[8402] = H.copyRec(q[1081]); q[8402][6] = 17
    end)
    local lm = zoneOf(rank(d, S18), 1432)
    assert.equals(3, lm.questCount)
    assert.equals("Catch up — 2 quests you skipped at your level", lm.reason)
  end)

  it("says 'Catch up' in the singular for one skipped quest", function()
    -- Loch Modan has only 1081 (level 15, green at 18)
    local lm = zoneOf(rank(H.dbWith(ns, function() end), S18), 1432)
    assert.equals("Catch up — 1 quest you skipped at your level", lm.reason)
  end)

  it("keeps the link reason when half or fewer of the quests are green", function()
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[8402] = H.copyRec(q[1081]); q[8402][6] = 17 -- one green, one yellow: not more than half
    end)
    assert.equals("Alternative — boat from Auberdine", zoneOf(rank(d, S18), 1432).reason)
  end)

  it("never says 'Catch up' for the player's own zone", function()
    local s = with(S18, { mapID = 1432, x = 35, y = 47 })
    local d = H.dbWith(ns, function(data)
      local q = data.quests
      q[8401] = H.copyRec(q[1081]); q[8401][6] = 14
    end)
    local lm = zoneOf(rank(d, s), 1432)
    assert.is_true(lm.isHere)
    assert.equals("You are here — finish before you leave", lm.reason)
  end)

  -- 0.6.0: the book names a transport's zone in the client's language; the engine stays English.
  it("a transport to the zone carries its kind (reasonVia); reasonNamed puts another name in", function()
    local zones = {
      [1] = { name = "Here", links = {
        { to = 3, kind = "boat", label = "boat to Wetlands" },
        { to = 4, kind = "walk", label = "walk south" },
        { to = 5, kind = "boat", label = "boat from Menethil" },
      } },
      [3] = { name = "Wetlands" }, [4] = { name = "South" }, [5] = { name = "Far" },
    }
    local stub = { zone = function(_, id) return zones[id] end }
    local state = { mapID = 1, faction = "Alliance" }
    local text, via = ZoneScore.reasonFor(stub, state, 3, false, 0, 1)
    assert.same({ "Alternative — boat to Wetlands", "boat" }, { text, via })
    -- only a transport to the zone by its name has a kind
    assert.same({ "Next zone — walk south" }, { ZoneScore.reasonFor(stub, state, 4, false, 0, 1) })
    assert.same({ "Alternative — boat from Menethil" }, { ZoneScore.reasonFor(stub, state, 5, false, 0, 1) })
    local z = { name = "Wetlands", reason = text, reasonVia = via }
    assert.equals("Alternative — boat to Feuchtgebiete", ZoneScore.reasonNamed(z, "Feuchtgebiete"))
    assert.equals(text, ZoneScore.reasonNamed(z, "Wetlands"))
    assert.equals("Next zone — walk south", ZoneScore.reasonNamed({ name = "South", reason = "Next zone — walk south" }, "Süden"))
    for _, kind in ipairs({ "zeppelin", "tram", "portal", "flight" }) do
      assert.equals("Alternative — " .. kind .. " to X", ZoneScore.transportReason(kind, "X"))
    end
    assert.is_nil(ZoneScore.transportReason("walk", "X"))
  end)
end)
