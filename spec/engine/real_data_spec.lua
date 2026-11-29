-- Invariants of the engine on the shipped data (LevelingAdvisor/Data/*.lua), for a grid of
-- characters: both factions, races 1/8/2^32 (Alliance) and 2/16/2^33 (Horde), levels 1-58,
-- four maps per faction. Skipped when the generated data is absent.
local H = require("spec.helpers.engine")

local DATA = { "Meta", "Zones", "NPCs", "Dungeons", "Quests" }

local function exists(p)
  local f = io.open(p, "r")
  if f then f:close() end
  return f ~= nil
end

local function haveData()
  for _, f in ipairs(DATA) do
    if not exists("LevelingAdvisor/Data/" .. f .. ".lua") then return false end
  end
  return true
end

local ALLIANCE = {
  races = { { 1, "WARRIOR", 1 }, { 8, "DRUID", 1024 }, { 2 ^ 32, "MAGE", 128 } },
  maps = { 1429, 1439, 1440, 1434 }, -- Elwynn, Darkshore, Ashenvale, Stranglethorn
}
local HORDE = {
  races = { { 2, "WARRIOR", 1 }, { 16, "ROGUE", 8 }, { 2 ^ 33, "PRIEST", 16 } },
  maps = { 1411, 1413, 1420, 1424 }, -- Durotar, The Barrens, Tirisfal, Hillsbrad
}
local LEVELS = { 1, 6, 12, 17, 22, 27, 33, 39, 45, 51, 55, 58 }

local function characters()
  local out = {}
  for _, side in ipairs({ { "Alliance", ALLIANCE }, { "Horde", HORDE } }) do
    local faction, t = side[1], side[2]
    for ri, race in ipairs(t.races) do
      for li, level in ipairs(LEVELS) do
        out[#out + 1] = {
          faction = faction, raceMask = race[1], classFile = race[2], classMask = race[3],
          level = level, mapID = t.maps[(ri + li) % #t.maps + 1], x = 50, y = 50,
          completed = {}, log = {}, ignored = {}, recordedXP = {},
          settings = { elite = true, dungeons = true },
        }
      end
    end
  end
  return out
end

local function label(s)
  return string.format("%s race %.0f level %d on %d", s.faction, s.raceMask, s.level, s.mapID)
end

;(haveData() and describe or pending)("Engine invariants on the shipped data", function()
  local ns, db, T, chars, runs
  local FACTION = { Alliance = 1, Horde = 2 }

  setup(function()
    ns = H.load()
    for _, f in ipairs(DATA) do
      assert(loadfile("LevelingAdvisor/Data/" .. f .. ".lua"))("LevelingAdvisor", ns)
    end
    db = ns.DB.new(ns.Data)
    T = ns.Tuning
    chars = characters()
    runs = {}
    for i, s in ipairs(chars) do
      local rec = ns.Engine.compute(db, s)
      runs[i] = { state = s, rec = rec, steps = ns.Engine.route(db, s, s.mapID, rec) }
    end
  end)

  -- the build counts them too (report counts.object_places_unnamed); the shipped data has none
  it("every object giver and turn-in has a name", function()
    local ids = {}
    for _, q in pairs(ns.Data.quests) do
      for _, f in ipairs({ 11, 12 }) do
        local p = q[f]
        if p and p[1] == 2 and not (type(p[6]) == "string" and p[6] ~= "") then ids[#ids + 1] = p[2] end
      end
    end
    table.sort(ids)
    assert.same({}, ids)
  end)

  it("stubs cover excluded prerequisites", function()
    local stub = db:stub(6564)
    assert.is_truthy(stub)
    assert.is_truthy(stub.name and stub.name ~= "")
    local total, missing = 0, 0
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      for _, list in ipairs({ q.prereq.all, q.prereq.any }) do
        for _, pid in ipairs(list) do
          total = total + 1
          if not db:quest(pid) and not db:stub(pid) then missing = missing + 1 end
        end
      end
    end
    assert.is_true(total > 0)
    assert.is_true(missing < total * 0.05, "unresolved prerequisites: " .. missing .. " of " .. total)
  end)

  -- Task 8: what each objective dot is, and required item counts from the objective text
  it("quest 33 (Wolves Across the Border): Tough Wolf Meat x8, its points carry that objective", function()
    local q = db:quest(33)
    assert.equals(1, #q.objectives)
    local o = q.objectives[1]
    assert.same({ 3, 750, "Tough Wolf Meat", 8 }, { o.kind, o.id, o.name, o.count })
    assert.same({ "Timber Wolf", "Young Wolf", "Ragged Timber Wolf" }, o.from)
    assert.same({ 1, true }, { o.fromKind, o.fromMore })
    assert.equals(2, #q.points)
    for _, p in ipairs(q.points) do assert.equals(o, p.objective) end
    assert.same({ { 750, 8 } }, q.items.required)
  end)

  it("quest 587 (Up to Snuff) needs 15 Snuff, quest 1275 eight brain stems", function()
    local q = db:quest(587)
    assert.same({ { 3910, 15 } }, q.items.required)
    assert.same({ 3, 3910, "Snuff", 15 }, { q.objectives[1].kind, q.objectives[1].id, q.objectives[1].name,
      q.objectives[1].count })
    assert.equals(q.objectives[1], q.points[1].objective)
    local b = db:quest(1275)
    assert.same({ "Corrupted Brain Stem", 8 }, { b.objectives[1].name, b.objectives[1].count })
    assert.same({ { 5952, 8 } }, b.items.required)
  end)

  -- the pipeline's spelled-out numbers (pipeline/objectives.py NUMBER_WORDS)
  local NUMBER_WORDS = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
    "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty" }

  it("objective data is consistent: indices in range, every count written in the objective text", function()
    local quests, withObjectives, points, indexed, counts = 0, 0, 0, 0, 0
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local r = ns.Data.quests[id]
      quests = quests + 1
      if #q.objectives > 0 then withObjectives = withObjectives + 1 end
      for i, p in ipairs(q.points) do
        points = points + 1
        local raw = r[13][i][4]
        if raw then
          indexed = indexed + 1
          assert.is_truthy(q.objectives[raw], "quest " .. id .. " point " .. i)
        end
      end
      for _, o in ipairs(q.objectives) do
        assert.is_truthy(o.kind >= 1 and o.kind <= 4, "quest " .. id)
        assert.is_true(o.count == nil or (o.count >= 1 and o.count % 1 == 0), "quest " .. id)
        assert.is_true(o.from == nil or (#o.from >= 1 and #o.from <= 3), "quest " .. id)
        if o.count then
          -- never made up (a default of 1, say): the number stands in the text, in digits or a word
          counts = counts + 1
          local text = (q.objectiveText or ""):lower()
          local word = NUMBER_WORDS[o.count]
          assert.is_truthy(text:find("%f[%w]" .. o.count .. "%f[%W]")
            or (word and text:find("%f[%a]" .. word .. "%f[%A]")),
            "quest " .. id .. ": count " .. o.count .. " is not in its text")
        end
      end
    end
    assert.is_true(withObjectives > 2000, ("objectives on %d of %d quests"):format(withObjectives, quests))
    assert.is_true(indexed > points * 0.95, ("%d of %d points indexed"):format(indexed, points))
    assert.is_true(counts > 1000, "counts: " .. counts)
  end)

  it("gives every character of the grid (both factions, every grid race, levels 1 to 58) zones and rows", function()
    assert.equals(72, #runs)
    local factions = {}
    for _, r in ipairs(runs) do
      local rows = 0
      for _, sec in ipairs(r.rec.sections) do rows = rows + #sec.rows end
      assert.is_true(#r.rec.zones > 0, label(r.state) .. ": no zone")
      assert.is_true(rows > 0, label(r.state) .. ": no row")
      factions[r.state.faction] = true
    end
    assert.same({ Alliance = true, Horde = true }, factions)
  end)

  local function quest(id) return db:quest(id) end

  it("never recommends an enemy-faction zone", function()
    for _, r in ipairs(runs) do
      for _, z in ipairs(r.rec.zones) do
        local f = db:zone(z.mapID).faction
        assert.is_true(f ~= 1 and f ~= 2 or f == FACTION[r.state.faction],
          label(r.state) .. ": zone " .. z.mapID .. " belongs to faction " .. tostring(f))
      end
    end
  end)

  it("offers available rows that pass Eligibility as eligible, and soon rows as soon", function()
    local checked = 0
    for _, r in ipairs(runs) do
      for _, sec in ipairs(r.rec.sections) do
        for _, row in ipairs(sec.rows) do
          if row.state == "available" then
            local want = row.soon and "soon" or "eligible"
            local got, why = ns.Eligibility.check(db, quest(row.questID), r.state)
            assert.equals(want, got, label(r.state) .. ": " .. sec.key .. " row " .. row.questID
              .. " is " .. tostring(got or why))
            checked = checked + 1
          end
        end
      end
    end
    assert.is_true(checked > 100, "rows checked: " .. checked)
  end)

  it("keeps dungeon quests out of the here, chains and next sections", function()
    local KEYS = { here = true, chains = true, next = true }
    for _, r in ipairs(runs) do
      for _, sec in ipairs(r.rec.sections) do
        if KEYS[sec.key] then
          for _, row in ipairs(sec.rows) do
            assert.is_false(quest(row.questID).dungeonQuest,
              label(r.state) .. ": dungeon quest " .. row.questID .. " in " .. sec.key)
          end
        end
      end
    end
  end)

  it("recommends a dungeon only inside its level range", function()
    local seen = 0
    for _, r in ipairs(runs) do
      local d = r.rec.dungeon
      if d then
        seen = seen + 1
        local lvl = r.state.level
        assert.is_true(lvl >= d.minLevel and lvl <= d.maxLevel,
          label(r.state) .. ": " .. d.key .. " is " .. d.minLevel .. "-" .. d.maxLevel)
      end
    end
    assert.is_true(seen >= 10, "dungeons recommended: " .. seen)
  end)

  it("recommends the same dungeon with elite quests turned off", function()
    for _, r in ipairs(runs) do
      local s = H.with(r.state, { settings = { elite = false, dungeons = true } })
      local d = ns.Engine.compute(db, s).dungeon
      assert.equals(r.rec.dungeon and r.rec.dungeon.key, d and d.key, label(r.state))
    end
  end)

  it("routes pickups on the zone map, and dungeon pickups only of the recommended dungeon", function()
    local pickups, dungeonPickups = 0, 0
    for _, r in ipairs(runs) do
      local key = r.rec.dungeon and r.rec.dungeon.key
      for _, step in ipairs(r.steps) do
        assert.equals(r.state.mapID, step.mapID, label(r.state))
        for _, a in ipairs(step.actions) do
          if a[2] == "pickup" then
            local q = quest(a[1])
            pickups = pickups + 1
            assert.equals(r.state.mapID, q.giver.mapID, label(r.state) .. ": pickup " .. a[1])
            if q.dungeonQuest then
              dungeonPickups = dungeonPickups + 1
              assert.equals(key, q.dungeonKey, label(r.state) .. ": dungeon pickup " .. a[1])
            end
          end
        end
      end
    end
    assert.is_true(pickups > 100, "pickups: " .. pickups)
    assert.is_true(dungeonPickups > 0, "dungeon pickups: " .. dungeonPickups)
  end)

  -- Level fit (0.3.0): only yellow and green quests are recommended. The characters here have
  -- empty logs, so no row is a turn-in (a complete quest stays in Turn In at any colour).
  local RECOMMENDED = { turnin = true, here = true, class = true, chains = true, next = true }
  local FITS = { yellow = true, green = true }

  local function fitOf(s, id)
    local q = quest(id)
    return ns.Difficulty.color(q.level, s.level, s.greyAtOrBelow)
  end

  -- Counts and checks the recommended rows, the route steps and the dungeon pickups of one run.
  local function checkFit(s, rec, steps, what)
    local n = { rows = 0, actions = 0, pickups = 0, later = 0 }
    for _, sec in ipairs(rec.sections) do
      for _, row in ipairs(sec.rows) do
        local fit = fitOf(s, row.questID)
        if RECOMMENDED[sec.key] then
          n.rows = n.rows + 1
          assert.is_true(FITS[fit], what .. ": " .. sec.key .. " row " .. row.questID .. " is " .. fit)
          assert.is_nil(row.later, what .. ": " .. sec.key .. " row " .. row.questID)
        else
          assert.equals("later", sec.key, what)
          n.later = n.later + 1
          assert.is_true(row.later, what .. ": later row " .. row.questID)
          assert.is_true(row.soon or fit == "orange", what .. ": later row " .. row.questID .. " is " .. fit)
          assert.equals(math.max(quest(row.questID).level - 2, quest(row.questID).requiredLevel), row.goodAt, what)
        end
      end
    end
    for i, step in ipairs(steps) do
      for _, a in ipairs(step.actions) do
        n.actions = n.actions + 1
        local fit = fitOf(s, a[1])
        assert.is_true(FITS[fit], what .. ": route step " .. i .. " " .. a[2] .. " " .. a[1] .. " is " .. fit)
      end
    end
    -- dungeon pickups (0.6.1 fix round 1): any colour the player can take now (group content),
    -- so yellow, green or orange; never red or grey
    for _, p in ipairs(rec.dungeon and rec.dungeon.pickups or {}) do
      n.pickups = n.pickups + 1
      local fit = fitOf(s, p.questID)
      assert.is_true(FITS[fit] or fit == "orange", what .. ": dungeon pickup " .. p.questID .. " is " .. fit)
      assert.equals("eligible", (ns.Eligibility.check(db, quest(p.questID), s)), what .. ": dungeon pickup " .. p.questID)
    end
    return n
  end

  it("Booty Bay: a level-38 Horde warrior is recommended no orange, red or grey quest", function()
    local s = {
      faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1,
      level = 38, mapID = 1434, x = 27, y = 77,
      completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
    local rec = ns.Engine.compute(db, s)
    local steps = ns.Engine.route(db, s, 1434, rec)
    local n = checkFit(s, rec, steps, "Booty Bay")
    assert.is_true(n.rows > 0 and n.actions > 0, "rows " .. n.rows .. ", route actions " .. n.actions)
    -- the first step is not a level-41+ quest (the owner was sent to level-43 quests here)
    for _, a in ipairs(steps[1].actions) do
      assert.is_true(quest(a[1]).level <= 40, "first step: " .. a[1] .. " is level " .. quest(a[1]).level)
    end
    -- the orange quests of Booty Bay wait in Later (606 Scaring Shaky, level 41)
    assert.is_true(n.later > 0)
    local laterIDs = {}
    for _, sec in ipairs(rec.sections) do
      if sec.key == "later" then
        for _, row in ipairs(sec.rows) do laterIDs[row.questID] = row end
      end
    end
    assert.equals("Later — too high for now", rec.sections[#rec.sections].title)
    assert.equals(39, laterIDs[606] and laterIDs[606].goodAt)
  end)

  it("level fit on the grid: no recommended row or top-zone route step is orange, red or grey (dungeon pickups: no red or grey)",
    function()
      local total = { rows = 0, actions = 0, pickups = 0, later = 0 }
      for _, r in ipairs(runs) do
        local top = r.rec.zones[1]
        local steps = top and ns.Engine.route(db, r.state, top.mapID, r.rec) or {}
        local n = checkFit(r.state, r.rec, steps, label(r.state))
        for k, v in pairs(n) do total[k] = total[k] + v end
        -- the steps of the player's own map too (computed in setup)
        checkFit(r.state, r.rec, r.steps, label(r.state) .. " (own map)")
      end
      assert.is_true(total.rows > 100, "rows: " .. total.rows)
      assert.is_true(total.actions > 1000, "route actions: " .. total.actions)
      assert.is_true(total.pickups > 0, "dungeon pickups: " .. total.pickups)
      assert.is_true(total.later > 100, "later rows: " .. total.later)
    end)

  -- Unlock paths (Engine/Unlock.lua) on the shipped data.
  local function player(faction, raceMask, classFile, classMask, level, completed)
    return {
      faction = faction, raceMask = raceMask, classFile = classFile, classMask = classMask,
      level = level, mapID = 1413, x = 50, y = 50,
      completed = completed or {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
  end

  local function stepField(p, key)
    local out = {}
    for i, s in ipairs(p.steps) do out[i] = s[key] end
    return out
  end

  -- Each required step's position; fails on a required id listed twice. (An option may sit in
  -- two any-groups whose lists differ.)
  local function positions(p, what)
    local pos = {}
    for i, s in ipairs(p.steps) do
      if not (s.group and s.group.kind == "any") then
        assert.is_nil(pos[s.questID], what .. ": step " .. s.questID .. " listed twice")
        pos[s.questID] = i
      end
    end
    return pos
  end

  -- Every all-list prerequisite of a required step that is in the path comes before it
  -- (any-group options are exempt: their own prerequisites are not walked).
  local function assertOrdered(p, pos, what)
    for i, s in ipairs(p.steps) do
      local r = db:quest(s.questID) or db:stub(s.questID)
      if r and not (s.group and s.group.kind == "any") then
        for _, pid in ipairs(r.prereq.all) do
          if pos[pid] then
            assert.is_true(pos[pid] < i, what .. ": " .. pid .. " is not before " .. s.questID)
          end
        end
      end
    end
  end

  it("unlock path of 914 (Leaders of the Fang) for a level-17 Tauren druid", function()
    local p = ns.Unlock.path(db, 914, player("Horde", 32, "DRUID", 1024, 17, { [886] = true, [870] = true }))
    assert.same({ 886, 870, 877, 880, 1489, 1490 }, stepField(p, "questID"))
    assert.same({ "done", "done", "start", "locked", "locked", "locked" }, stepField(p, "status"))
    assert.equals(3, p.first)
    assert.equals(4, p.remaining)
  end)

  it("unlock path of 94972 (Tome of Twilight) holds every ancestor once, after its prerequisites", function()
    local p = ns.Unlock.path(db, 94972, player("Horde", 2, "WARRIOR", 1, 41))
    local want, n = {}, 0
    local function walk(id)
      local r = db:quest(id) or db:stub(id)
      for _, pid in ipairs(r and r.prereq.all or {}) do
        if not want[pid] then want[pid] = true; n = n + 1; walk(pid) end
      end
    end
    walk(94972)
    local pos = positions(p, "94972")
    for id in pairs(want) do assert.is_truthy(pos[id], "94972: ancestor " .. id .. " missing") end
    assert.equals(n, #p.steps)
    assertOrdered(p, pos, "94972")
    assert.equals(20, p.total)
  end)

  -- R7: "Chain n/m" counts the quests the Unlock Path counts ("20 quests before this one").
  it("chain positions of 94972 and 914 match their Unlock Paths", function()
    local s = player("Horde", 2, "WARRIOR", 1, 41)
    local pos = ns.Unlock.position(db, 94972, s)
    assert.equals(21, pos.index)
    assert.equals(ns.Unlock.path(db, 94972, s).total, pos.index - 1)
    assert.is_true(pos.length >= pos.index)
    pos = ns.Unlock.position(db, 914, player("Horde", 32, "DRUID", 1024, 17, { [886] = true, [870] = true }))
    assert.equals(7, pos.index)
  end)

  it("every shipped quest with an unlock path is at step path.total + 1 of its chain", function()
    local n = 0
    for _, s in ipairs({ player("Alliance", 8, "DRUID", 1024, 30), player("Horde", 16, "ROGUE", 8, 30) }) do
      for _, id in ipairs(db:questIDs()) do
        local p = ns.Unlock.path(db, id, s)
        local pos = ns.Unlock.position(db, id, s)
        local what = s.faction .. " quest " .. id
        if p then
          n = n + 1
          assert.is_truthy(pos, what)
          assert.equals(p.total + 1, pos.index, what)
        elseif pos then
          assert.equals(1, pos.index, what)
        end
        if pos then assert.is_true(pos.length >= pos.index and pos.length >= 2, what) end
      end
    end
    assert.is_true(n > 1000, "paths: " .. n)
  end)

  it("unlock path of 6565 shows the excluded quest 6564 as a named stub step", function()
    local p = ns.Unlock.path(db, 6565, player("Horde", 2, "WARRIOR", 1, 24))
    local step
    for _, s in ipairs(p.steps) do
      if s.questID == 6564 then step = s end
    end
    assert.is_truthy(step)
    assert.is_truthy(step.stub)
    assert.equals("unknown", step.status)
    assert.is_truthy(step.name and step.name ~= "")
  end)

  -- 0.6.1 spec ruling 2: 1530 Call of Water lists four variants (1528, 1529, 2985, 2986) that
  -- exclude each other; the data now says one of them (prereq.any), so no "conflict" step is left.
  it("1530 Call of Water needs one of its four variants (spec ruling 2)", function()
    assert.same({}, quest(1530).prereq.all)
    assert.same({ 1528, 1529, 2985, 2986 }, quest(1530).prereq.any)
  end)

  it("unlock path of 1535 for a shaman past 1530: every step done (R2)", function()
    local s = player("Horde", 32, "SHAMAN", 64, 22, { [1528] = true, [1530] = true })
    assert.equals("eligible", (ns.Eligibility.check(db, quest(1535), s)))
    local p = ns.Unlock.path(db, 1535, s)
    assert.is_false(p.blocked)
    assert.is_nil(p.first)
    assert.equals(0, p.remaining)
    for _, step in ipairs(p.steps) do
      assert.equals("done", step.status, "step " .. step.questID)
    end
    assert.same({ 1530 }, stepField(p, "questID"))
  end)

  it("1530 with one Call of Water variant done: eligible, nothing left before it (R3 no longer needed)", function()
    local s = player("Horde", 32, "SHAMAN", 64, 22, { [1528] = true })
    assert.equals("eligible", (ns.Eligibility.check(db, quest(1530), s)))
    assert.is_nil(ns.Unlock.path(db, 1530, s))
  end)

  it("unlock path of 1530 for a fresh shaman: one 'one of' group of the four variants, no conflict", function()
    local p = ns.Unlock.path(db, 1530, player("Horde", 32, "SHAMAN", 64, 22))
    assert.is_truthy(p)
    for _, step in ipairs(p.steps) do
      assert.is_not.equal("conflict", step.reason, "step " .. step.questID)
    end
  end)

  it("no shipped prereq.all is a list of quests that all exclude each other (spec ruling 2)", function()
    local function excludes(a, b)
      local q = db:quest(a)
      for _, o in ipairs(q and q.exclusiveTo or {}) do
        if o == b then return true end
      end
      return false
    end
    local pairwise, partial = {}, {}
    for _, id in ipairs(db:questIDs()) do
      local all = quest(id).prereq.all
      local every, some = #all >= 2, false
      for i = 1, #all do
        for j = 1, #all do
          if i ~= j then
            if excludes(all[i], all[j]) then some = true else every = false end
          end
        end
      end
      if every then pairwise[#pairwise + 1] = id elseif some then partial[#partial + 1] = id end
    end
    assert.same({}, pairwise)
    -- 3791 The Mystery of Morrowgrain: 3787 and 3788 exclude each other, 3781 neither: unchanged
    assert.same({ 3791 }, partial)
    assert.same({ 3781, 3787, 3788 }, quest(3791).prereq.all)
  end)

  -- The pin (review focus 3): a real `all` whose member excludes a quest outside the list stays.
  it("Taming the Beast keeps its real prerequisites; its first step needs one Hunter's Path (spec ruling 2)", function()
    for id, pre in pairs({ [6101] = 6063, [6083] = 6062, [6084] = 6064, [6087] = 6061, [94050] = 94013 }) do
      assert.same({ pre }, quest(id).prereq.all, "quest " .. id)
      assert.same({}, quest(id).prereq.any, "quest " .. id)
    end
    assert.same({ 94013 }, quest(6063).exclusiveTo)
    assert.same({ 6065, 6066, 6067 }, quest(6061).prereq.any)
    assert.same({ 6071, 6072, 6073, 6721, 6722 }, quest(6063).prereq.any)
    assert.same({}, quest(6063).prereq.all)
  end)

  it("a single-faction quest no longer lists the other faction's quests (spec ruling 2)", function()
    assert.same({ 92844 }, quest(92847).prereq.all)
    assert.same({ 99194 }, quest(99195).prereq.all)
    assert.same({ 5226 }, quest(5237).prereq.all)
    assert.same({ 5236 }, quest(5238).prereq.all)
    -- never emptied: 92844 keeps its only (other-faction) prerequisite and stays locked
    assert.same({ 92841 }, quest(92844).prereq.all)
  end)

  it("reputation rewards carry the faction ID the game names them by (spec ruling 4)", function()
    assert.same({ { "Stormwind", 25, 72 } }, quest(5).rewards.rep)
    local lines, withID = 0, 0
    for _, id in ipairs(db:questIDs()) do
      for _, r in ipairs((quest(id).rewards or {}).rep or {}) do
        lines = lines + 1
        if r[3] then withID = withID + 1 end
      end
    end
    assert.is_true(lines > 0 and withID / lines > 0.95, withID .. " of " .. lines)
  end)

  it("unlock paths of every shipped quest start only takeable steps, each step once and in order", function()
    local paths = 0
    for _, s in ipairs({ player("Alliance", 8, "DRUID", 1024, 30), player("Horde", 16, "ROGUE", 8, 30) }) do
      for _, id in ipairs(db:questIDs()) do
        local q = quest(id)
        if #q.prereq.all + #q.prereq.any > 0 then
          local p = ns.Unlock.path(db, id, s)
          local what = s.faction .. " quest " .. id
          if p then
            paths = paths + 1
            if p.first then assert.equals("start", p.steps[p.first].status, what) end
            for _, step in ipairs(p.steps) do
              if step.status == "start" then
                local sq = quest(step.questID)
                assert.is_truthy(sq, what .. ": start on a step outside the data")
                local got, why = ns.Eligibility.check(db, sq, s)
                assert.is_true(got == "eligible" or why == "grey" or why == "ignored",
                  what .. ": step " .. step.questID .. " is start but " .. tostring(got or why))
              end
            end
            assertOrdered(p, positions(p, what), what)
          end
        end
      end
    end
    assert.is_true(paths > 1000, "paths: " .. paths)
  end)

  it("never says where to start a chain the character cannot finish (anti-goal)", function()
    local s = player("Horde", 2 ^ 33, "WARLOCK", 256, 30)
    -- 92422 needs 356 and 99156; 99156 is not for Skyborne
    local p = ns.Unlock.path(db, 92422, s)
    assert.is_true(p.blocked)
    assert.is_nil(p.first)
    -- 3101 Consecrated Letter is a paladin quest
    p = ns.Unlock.path(db, 3101, player("Alliance", 1, "WARRIOR", 1, 10))
    assert.is_true(p.blocked)
    assert.is_nil(p.first)

    local OWN_BLOCKED = { faction = true, race = true, class = true, exclusive = true, unavailable = true,
      breadcrumb = true, ["max-level"] = true }
    local states = {}
    for _, level in ipairs({ 10, 30, 55 }) do
      states[#states + 1] = player("Alliance", 1, "WARRIOR", 1, level)
      states[#states + 1] = player("Alliance", 2 ^ 32, "HUNTER", 4, level)
      states[#states + 1] = player("Horde", 2, "WARRIOR", 1, level)
      states[#states + 1] = player("Horde", 2 ^ 33, "WARLOCK", 256, level)
    end
    local paths, blocked, bad = 0, 0, {}
    for _, st in ipairs(states) do
      for _, id in ipairs(db:questIDs()) do
        local path = ns.Unlock.path(db, id, st)
        if path then
          paths = paths + 1
          if path.blocked then blocked = blocked + 1 end
          local _, why = ns.Eligibility.check(db, quest(id), st)
          if path.first and (path.blocked or OWN_BLOCKED[why]) and #bad < 10 then
            bad[#bad + 1] = ("%s race %.0f level %d: quest %d (%s, blocked %s)"):format(st.faction, st.raceMask,
              st.level, id, tostring(why), tostring(path.blocked))
          end
        end
      end
    end
    assert.same({}, bad)
    assert.is_true(paths > 10000, "paths: " .. paths)
    assert.is_true(blocked > 1000, "blocked paths: " .. blocked)
  end)

  it("never rejects a quest two levels up as level (the soon window)", function()
    local byRequired = {}
    for _, id in ipairs(db:questIDs()) do
      local q = quest(id)
      if q.requiredLevel then
        local list = byRequired[q.requiredLevel] or {}
        byRequired[q.requiredLevel] = list
        list[#list + 1] = q
      end
    end
    local checked = 0
    for _, r in ipairs(runs) do
      for _, q in ipairs(byRequired[r.state.level + T.SOON_LEVELS] or {}) do
        local _, why = ns.Eligibility.check(db, q, r.state)
        assert.are_not.equals("level", why, label(r.state) .. ": quest " .. q.id)
        checked = checked + 1
      end
    end
    assert.is_true(checked > 100, "quests checked: " .. checked)
  end)
end)

-- The dungeon by the owner's rule (0.6.1, design "Owner override"; fix round 1 ruling): the
-- level fit (Best at = the middle of the range) and the dungeon quests the player can do now,
-- never travel. Level grids on the shipped data.
;(haveData() and describe or pending)("The recommended dungeon on the shipped data", function()
  local ns, db
  local FACTION = { Alliance = 1, Horde = 2 }
  -- { faction, raceMask, classFile, classMask }: every race, a class each, Skyborne included
  local CHARS = {
    { "Alliance", 1, "WARRIOR", 1 }, { "Alliance", 4, "HUNTER", 4 }, { "Alliance", 8, "DRUID", 1024 },
    { "Alliance", 64, "MAGE", 128 }, { "Alliance", 2 ^ 32, "PALADIN", 2 },
    { "Horde", 2, "WARRIOR", 1 }, { "Horde", 16, "ROGUE", 8 }, { "Horde", 32, "DRUID", 1024 },
    { "Horde", 128, "SHAMAN", 64 }, { "Horde", 2 ^ 33, "PRIEST", 16 },
  }

  local function state(c, level, completed)
    return {
      faction = c[1], raceMask = c[2], classFile = c[3], classMask = c[4], level = level,
      mapID = c[1] == "Alliance" and 1429 or 1411, x = 50, y = 50,
      completed = completed or {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
  end

  local function label(s)
    return string.format("%s race %.0f %s level %d", s.faction, s.raceMask, s.classFile, s.level)
  end

  -- Whether some live dungeon of the player's side holds the level in its range.
  local function anyFits(s)
    for _, key in ipairs(db:dungeonKeys()) do
      local d = db:dungeon(key)
      if d.live and not ns.Eligibility.otherFaction(d.faction, FACTION[s.faction])
          and s.level >= d.minLevel and s.level <= d.maxLevel then
        return true
      end
    end
    return false
  end

  local function entryOf(s, key)
    for _, e in ipairs(ns.Dungeons.rank(db, s)) do
      if e.key == key then return e end
    end
  end

  setup(function()
    ns = H.load()
    for _, f in ipairs(DATA) do
      assert(loadfile("LevelingAdvisor/Data/" .. f .. ".lua"))("LevelingAdvisor", ns)
    end
    db = ns.DB.new(ns.Data)
  end)

  -- The rule's invariants for one player; returns the ranked list.
  local function checkRank(s)
    local ranked = ns.Dungeons.rank(db, s)
    local what = label(s)
    assert.equals(anyFits(s), #ranked > 0, what)
    local top = ranked[1]
    for _, e in ipairs(ranked) do
      local d = e.d
      assert.is_true(d.minLevel <= s.level and s.level <= d.maxLevel, what .. ": " .. e.key)
      assert.equals(math.floor((d.minLevel + d.maxLevel) / 2), e.bestLevel, what .. ": " .. e.key)
      -- a quest to do is in the addon's data (no stub) and the player can take it now or has it
      for _, id in ipairs(e.open) do
        local q = db:quest(id)
        assert.is_truthy(q, what .. ": " .. e.key .. " quest " .. id .. " is not in the data")
        assert.is_true(ns.Eligibility.logState(s, id) ~= nil or ns.Eligibility.check(db, q, s) == "eligible",
          what .. ": " .. e.key .. " quest " .. id)
      end
      -- no vacuous All quests done
      if e.allDone then
        assert.is_true(e.applicable > 0 and e.done == e.applicable and #e.open == 0, what .. ": " .. e.key)
      end
      -- quests to do first (a level-locked or red-only dungeon never beats one with quests to do);
      -- among them, or among none, the nearest Best at
      if #e.open > 0 then assert.is_true(#top.open > 0, what .. ": " .. e.key .. " has quests to do") end
      if (#e.open > 0) == (#top.open > 0) then
        assert.is_true(top.gap <= e.gap, what .. ": " .. top.key .. " gap " .. top.gap .. ", " .. e.key .. " " .. e.gap)
      end
    end
    return ranked
  end

  it("levels 10-60, every race: the recommended range holds the player's level", function()
    local shown = 0
    for _, c in ipairs(CHARS) do
      for level = 10, 60 do
        local ranked = checkRank(state(c, level))
        if ranked[1] then shown = shown + 1 end
      end
    end
    assert.is_true(shown > 300, "states with a dungeon: " .. shown)
  end)

  it("the engine shows the first ranked dungeon; the reason is the level fit and the quests to do", function()
    for _, c in ipairs(CHARS) do
      for level = 12, 60, 4 do
        local s = state(c, level)
        local rec = ns.Engine.compute(db, s)
        local top = ns.Dungeons.rank(db, s)[1]
        local d = rec.dungeon
        assert.equals(top and top.key, d and d.key, label(s))
        if d then
          assert.is_true(d.minLevel <= level and level <= d.maxLevel, label(s))
          assert.equals(#top.open, d.questCount, label(s))
          assert.equals(#top.open, #d.pickups, label(s))
          assert.equals(ns.Dungeons.reasonFor(d.bestLevel, d.questCount, d.allDone), d.reason)
          assert.is_nil(d.reason:find("way", 1, true), d.reason)
          assert.is_truthy(d.reason:match("^Best at %d+ — %d+ quests? to do$")
            or d.reason:match("^Best at %d+ — All quests done$") or d.reason:match("^Best at %d+$"), d.reason)
        end
      end
    end
  end)

  it("the Scarlet Monastery wings list the same quests; each shows the middle of its own range", function()
    local s = state(CHARS[1], 38) -- every wing's range holds 38
    assert.same({ 34, 37, 40, 42 }, { entryOf(s, "SMG").bestLevel, entryOf(s, "SML").bestLevel,
      entryOf(s, "SMA").bestLevel, entryOf(s, "SMC").bestLevel })
  end)

  it("a dungeon whose quests are all too high for now never beats one with quests to do", function()
    -- the review's cases: Alliance 35 (SM Library), 49 (Alcaz Prison), 55 (Blackmaw Hold)
    for _, case in ipairs({ { CHARS[1], 35 }, { CHARS[1], 49 }, { CHARS[1], 55 }, { CHARS[6], 55 } }) do
      local s = state(case[1], case[2])
      local ranked = checkRank(s)
      local d = ns.Engine.compute(db, s).dungeon
      assert.is_true(d.questCount > 0 and #d.pickups == d.questCount, label(s) .. ": " .. d.key)
      for _, e in ipairs(ranked) do
        if #e.open > 0 then assert.is_true(ranked[1].gap <= e.gap, label(s)) end
      end
    end
  end)

  it("moving the player changes no dungeon (no travel)", function()
    for _, c in ipairs(CHARS) do
      for level = 14, 58, 11 do
        local a = ns.Dungeons.rank(db, state(c, level))[1]
        for _, at in ipairs({ { 1434, 27, 77 }, { 1413, 52, 30 }, { 1453, 50, 50 } }) do
          local s = state(c, level)
          s.mapID, s.x, s.y = at[1], at[2], at[3]
          local b = ns.Dungeons.rank(db, s)[1]
          assert.equals(a and a.key, b and b.key, label(s))
        end
      end
    end
  end)

  it("with every quest done: the best by level; All quests done only where the character had quests", function()
    local all = {}
    for _, id in ipairs(db:questIDs()) do all[id] = true end
    local done, none = 0, 0
    for _, c in ipairs(CHARS) do
      for level = 13, 60, 3 do
        local s = state(c, level, all)
        local ranked = checkRank(s)
        local d = ns.Engine.compute(db, s).dungeon
        if ranked[1] then
          local e = ranked[1]
          assert.equals(0, d.questCount)
          for _, other in ipairs(ranked) do assert.is_true(e.gap <= other.gap, label(s)) end
          if e.applicable > 0 then
            done = done + 1
            assert.is_true(d.allDone, label(s) .. ": " .. d.key)
            assert.equals(ns.Locale.format("Best at %d — All quests done", d.bestLevel), d.reason)
          else
            none = none + 1
            assert.is_false(d.allDone, label(s) .. ": " .. d.key)
            assert.equals(ns.Locale.format("Best at %d", d.bestLevel), d.reason)
          end
        else
          assert.is_nil(d, label(s))
        end
      end
    end
    assert.is_true(done > 50, "all done: " .. done .. ", no quests for the character: " .. none)
  end)

  it("a half-done character (every quest of a level below theirs done): the range still holds", function()
    for _, c in ipairs(CHARS) do
      for level = 15, 60, 5 do
        local done = {}
        for _, id in ipairs(db:questIDs()) do
          local q = db:quest(id)
          if q.level and q.level < level then done[id] = true end
        end
        checkRank(state(c, level, done))
      end
    end
  end)

  it("no stub step counts: every quest to do anywhere is in the addon's data", function()
    -- checkRank asserts it; these are the review's cases with stub steps in their chains
    for _, case in ipairs({ { CHARS[1], 60 }, { CHARS[1], 50 }, { CHARS[1], 56 }, { CHARS[6], 26 }, { CHARS[6], 46 } }) do
      checkRank(state(case[1], case[2]))
    end
  end)

  it("Deadmines: the Defias chain is to do step by step while its last step (166) is not done", function()
    -- 166 The Defias Brotherhood (the dungeon quest) ends a chain from Westfall: 65 132 135 141
    -- 142 155. With every other Deadmines quest done, the chain's next step is the one to do.
    local s = state(CHARS[1], 18)
    local done = {}
    for _, id in ipairs(db:dungeon("D").quests) do
      if id ~= 166 then done[id] = true end
    end
    s.completed = done
    assert.same({ 65 }, entryOf(s, "D").open)
    local chain = { 65, 132, 135, 141, 142, 155, 166 }
    for i = 1, #chain - 1 do
      done[chain[i]] = true
      assert.same({ chain[i + 1] }, entryOf(s, "D").open, "after " .. chain[i])
    end
    done[166] = true
    local e = entryOf(s, "D")
    assert.same({}, e.open)
    assert.is_true(e.allDone)
  end)
end)
