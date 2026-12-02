-- Journey.plan on the shipped data (0.7.0 Task 4): four characters (the Task 14 dump's
-- A18 Night Elf Druid, H14 Orc Warrior, A30 Human Paladin and H24 Undead Rogue), each with 8
-- completed quests picked across the world, plus one quest whose turn-in is in the other
-- faction's capital. Skipped when the generated data is absent.
local H = require("spec.helpers.engine")

local function character(faction, raceMask, classFile, classMask, level, mapID, x, y)
  return {
    faction = faction, raceMask = raceMask, classFile = classFile, classMask = classMask,
    level = level, xp = 0, xpMax = 7300, mapID = mapID, x = x, y = y,
    completed = {}, log = {}, ignored = {}, recordedXP = {},
    settings = { elite = true, dungeons = true },
  }
end

local FACTION = { Alliance = 1, Horde = 2 }

;(H.haveData() and describe or pending)("Journey.plan on the shipped data", function()
  local ns, db, cases

  local function enemyCapital(mapID, faction)
    local z = db:zone(mapID)
    return z ~= nil and z.kind == "city" and (z.faction == 1 or z.faction == 2) and z.faction ~= FACTION[faction]
  end

  -- The log: 8 quests this character could take near its level (spread evenly over the
  -- ascending quest IDs, so over many zones), each with a turn-in point, all complete; and
  -- the lowest-ID quest whose turn-in is in the other faction's capital, complete too.
  local function withLog(s)
    local picks = {}
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local t = q.turnIn
      if q.level and q.level >= s.level - 5 and q.level <= s.level + 1 and t and t.mapID and t.x and t.y
          and ns.Eligibility.check(db, q, s) == "eligible" then
        picks[#picks + 1] = id
      end
    end
    assert(#picks >= 8, "too few quests for the log")
    for k = 1, 8 do
      s.log[picks[math.floor((k - 0.5) * #picks / 8) + 1]] = { complete = true }
    end
    for _, id in ipairs(db:questIDs()) do
      local t = db:quest(id).turnIn
      if t and t.mapID and t.x and t.y and enemyCapital(t.mapID, s.faction) then
        s.log[id] = { complete = true }
        s.enemyQuest = id
        break
      end
    end
    assert(s.enemyQuest, "no turn-in in the other faction's capital")
    return s
  end

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    cases = {
      { name = "A18 Night Elf Druid, Darkshore", state = withLog(character("Alliance", 8, "DRUID", 1024, 18, 1439, 45, 50)),
        hearth = { point = { mapID = 1439, x = 37.0, y = 44.0 }, name = "Auberdine" } },
      { name = "H14 Orc Warrior, The Barrens", state = withLog(character("Horde", 2, "WARRIOR", 1, 14, 1413, 52, 30)),
        hearth = { point = { mapID = 1411, x = 52.0, y = 41.0 }, name = "Razor Hill" } },
      { name = "A30 Human Paladin, Stranglethorn", state = withLog(character("Alliance", 1, "PALADIN", 2, 30, 1434, 35.6, 10.6)),
        hearth = { point = { mapID = 1453, x = 52.6, y = 65.6 }, name = "Stormwind City" } },
      { name = "H24 Undead Rogue, Hillsbrad", state = withLog(character("Horde", 16, "ROGUE", 8, 24, 1424, 50, 50)),
        hearth = { point = { mapID = 1420, x = 61.7, y = 52.1 }, name = "Brill" } },
    }
  end)

  local function check(c, plan)
    local label = c.name
    assert.is_table(plan, label)
    assert.is_true(plan.seconds > 0, label)
    assert.is_true(#plan.steps >= 1, label)
    local total, turnedIn = 0, 0
    for i, s in ipairs(plan.steps) do
      local where = label .. " step " .. i .. " (" .. tostring(s.kind) .. ")"
      -- every step's point exists
      assert.is_truthy(db:zone(s.mapID), where)
      assert.is_true(type(s.x) == "number" and s.x >= 0 and s.x <= 100, where)
      assert.is_true(type(s.y) == "number" and s.y >= 0 and s.y <= 100, where)
      -- never in the other faction's capital
      assert.is_false(enemyCapital(s.mapID, c.state.faction), where)
      if s.to then assert.is_false(enemyCapital(s.to, c.state.faction), where) end
      assert.is_true(s.seconds >= 0 and s.seconds < 1e5, where)
      total = total + s.seconds
      if s.kind == "turnin" then turnedIn = turnedIn + #s.quests end
    end
    assert.near(plan.seconds, total, 1e-6)
    -- every completed quest is planned or skipped, and the enemy capital's is skipped
    assert.equals(9, turnedIn + #plan.skipped, label)
    local skipped = {}
    for _, id in ipairs(plan.skipped) do skipped[id] = true end
    assert.is_true(skipped[c.state.enemyQuest], label)
  end

  it("plans for 4 characters with 8 completed quests, never in the other faction's capital", function()
    for _, c in ipairs(cases) do
      check(c, ns.Journey.plan(db, c.state, { speed = 7 }))
      check(c, ns.Journey.plan(db, c.state, { speed = 14, hearth = c.hearth }))
    end
  end)

  -- One known flight point in the middle of every zone the character may enter on a continent
  -- (the most a character could know), so the transit graph is as large as it gets.
  local function allFlights(faction)
    local out = {}
    for _, id in ipairs(db:zoneIDs()) do
      local z = db:zone(id)
      if z.rect and z.continent and z.kind ~= "battleground" and ns.Travel.enterable(z, FACTION[faction]) then
        local continent, cx, cy = ns.Geo.continentPoint(db, id, 50, 50)
        out[#out + 1] = { nodeID = id, name = z.name, mapID = id, x = 50, y = 50, continent = continent, cx = cx, cy = cy }
      end
    end
    return out
  end

  it("plans each within a fixed number of moves, with every flight point known and the Hearthstone", function()
    for _, c in ipairs(cases) do
      local opts = { speed = 7, hearth = c.hearth, flights = allFlights(c.state.faction), sliceMoves = 1000 }
      assert.is_true(#opts.flights >= 25, c.name)
      local plan = ns.Journey.plan(db, c.state, opts, true)
      check(c, plan)
      local job = plan.job
      while not job.run() do end
      -- The work, not the clock: the order search evaluates about 2,000 moves here (a few
      -- milliseconds), and no slice runs past its moves, so no frame is held up for long.
      assert.is_true(job.stats.evaluated <= 20000, ("%s: %d moves"):format(c.name, job.stats.evaluated))
      assert.is_true(job.stats.largestSlice <= opts.sliceMoves, c.name)
    end
  end)

  it("plans an NPC who moved at each of its turn-in points (Anthion: Ironforge, then Dun Morogh)", function()
    local s = character("Alliance", 1, "PALADIN", 2, 60, 1455, 40, 50)
    s.log = { [84147] = { complete = true }, [84179] = { complete = true } }
    local plan = ns.Journey.plan(db, s, {})
    assert.equals(2, #plan.steps)
    local at = {}
    for _, step in ipairs(plan.steps) do
      assert.equals(230319, step.npcID)
      at[step.quests[1]] = { step.mapID, step.x, step.y }
    end
    assert.same({ 1455, 43.6, 52.7 }, at[84147])
    assert.same({ 1426, 58.1, 29.5 }, at[84179])
  end)

  it("leaves Zephras Isle (no boat) with the Hearthstone, and only with it", function()
    local s = character("Horde", 16, "ROGUE", 8, 20, 2521, 47, 30)
    s.log = { [8] = { complete = true }, [105] = { complete = true }, [92464] = { complete = true },
      [92465] = { complete = true } }
    local brill = { point = { mapID = 1420, x = 61.7, y = 52.1 }, name = "Brill" }
    local plan = ns.Journey.plan(db, s, { hearth = brill })
    local kinds = {}
    for i, step in ipairs(plan.steps) do kinds[i] = step.kind end
    assert.same({ "turnin", "hearth", "turnin", "turnin" }, kinds)
    assert.same({ 92464, 92465 }, plan.steps[1].quests)
    assert.same({}, plan.skipped)
    -- the stone not ready: the island's turn-ins only
    assert.same({ 8, 105 }, ns.Journey.plan(db, s, {}).skipped)
    s.log[92464], s.log[92465] = nil, nil
    assert.same({ nil, "nothing", { 8, 105 } }, { ns.Journey.plan(db, s, {}) })
    plan = ns.Journey.plan(db, s, { hearth = brill })
    assert.equals("hearth", plan.steps[1].kind)
  end)

  -- Landmasses (0.7.0 Task 4b). Riverglades' census rect lies over Badlands and its neighbours,
  -- but only the Tanaris boat reaches it: the data gives it no continent. Teldrassil is an
  -- island across a strait from Darkshore.
  it("reaches Riverglades by the Tanaris boat only, never on foot or swimming from the mainland", function()
    assert.equals(2548, db:zone(2548).landmass)
    assert.is_nil(db:zone(2548).continent)
    assert.is_nil(db:zone(2548).rect)
    local s = character("Alliance", 1, "MAGE", 128, 20, 1453, 60, 70)
    s.log = { [95991] = { complete = true } }
    local plan = ns.Journey.plan(db, s, { speed = 14 })
    local into
    for _, step in ipairs(plan.steps) do
      assert.are_not.equal("swim", step.kind)
      if step.to == 2548 then into = step end
    end
    assert.same({ "boat", 1446 }, { into.kind, into.mapID })
    assert.equals(2548, plan.steps[#plan.steps].mapID)
  end)

  -- Known flight points as TravelMemory.flights places them: by their continent point (Geo.zoneAt).
  local function known(nodeID, name, mapID, x, y)
    local continent, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
    local at = ns.Geo.zoneAt(db, continent, cx, cy)
    local zx, zy = ns.Geo.fromContinent(db, at, cx, cy)
    return { nodeID = nodeID, name = name, mapID = at, x = zx, y = zy, continent = continent, cx = cx, cy = cy }
  end

  it("flies to Morgan's Vigil for Burning Steppes, and never flies into Riverglades", function()
    local flights = { known(2, "Stormwind", 1453, 71.3, 72.2), known(71, "Morgan's Vigil", 1428, 84.3, 68.3) }
    -- Morgan's Vigil lies inside Riverglades' census rect; without Riverglades on the continent
    -- it is Burning Steppes' again
    assert.equals(1428, flights[2].mapID)
    local s = character("Alliance", 1, "MAGE", 128, 52, 1453, 60, 70)
    -- Oralius (3823), next to the flight master
    s.log = { [3823] = { complete = true } }
    local plan = ns.Journey.plan(db, s, { speed = 14, flights = flights })
    assert.same({ "flight", "turnin" }, { plan.steps[1].kind, plan.steps[2].kind })
    assert.same({ 1428, "Morgan's Vigil" }, { plan.steps[1].to, plan.steps[1].label })
    assert.is_true(plan.steps[2].seconds < 10)
    -- Wheatley (95991) in Riverglades: the boats, not a flight to Morgan's Vigil and a walk
    s.log = { [95991] = { complete = true } }
    plan = ns.Journey.plan(db, s, { speed = 14, flights = flights })
    local into
    for _, step in ipairs(plan.steps) do
      assert.are_not.equal("swim", step.kind)
      if step.kind == "flight" then assert.are_not.equal(2548, step.to) end
      if step.to == 2548 then into = step end
    end
    assert.same({ "boat", 1446 }, { into.kind, into.mapID })
    assert.equals(2548, plan.steps[#plan.steps].mapID)
  end)

  it("crosses from Darkshore to Teldrassil by boat, and swims only when it is clearly faster", function()
    assert.equals(db:zone(1438).landmass, db:zone(1457).landmass)
    assert.are_not.equal(db:zone(1438).landmass, db:zone(1439).landmass)
    -- Darkshore's north tip, a Rut'theran Village turn-in across the strait (about 1980 yd)
    local s = character("Alliance", 8, "DRUID", 1024, 12, 1439, 56, 14)
    s.log = { [2939] = { complete = true } }
    local function kinds(opts)
      local out = {}
      for i, step in ipairs(ns.Journey.plan(db, s, opts).steps) do out[i] = step.kind end
      return out
    end
    assert.same({ "boat", "turnin" }, kinds({}))
    assert.same({ "boat", "turnin" }, kinds({ speed = 14 }))
    -- a faster swimmer (a druid's travel in the water) swims it
    local plan = ns.Journey.plan(db, s, { speed = 14, swim = 9 })
    assert.same({ "swim", 1439, 1438 }, { plan.steps[1].kind, plan.steps[1].mapID, plan.steps[1].to })
  end)

  -- Teldrassil's tree top (Dolanaar, Darnassus) is reached only by the portal from Rut'theran
  -- Village, on the shore below it, and the Hearthstone (zones.toml: Teldrassil `swim = false`
  -- and its Rut'theran Village area).
  describe("Teldrassil's tree top and the Rut'theran shore", function()
    local AUBERDINE, DOLANAAR, TIP = { 1439, 36.8, 44.3 }, { 1438, 55.9, 57.5 }, { 1439, 56, 14 }

    local function at(p, quests)
      local s = character("Alliance", 8, "DRUID", 1024, 12, p[1], p[2], p[3])
      for _, id in ipairs(quests) do s.log[id] = { complete = true } end
      return s
    end
    local function kinds(plan)
      local out = {}
      for i, step in ipairs(plan.steps) do out[i] = step.kind .. "@" .. step.mapID end
      return out
    end
    local function onShore(mapID, x, y)
      local r = db:zone(1438).areas[1].rect
      return mapID == 1438 and x >= r[1] and x <= r[2] and y >= r[3] and y <= r[4]
    end

    it("the data: the tree top takes no swim; the shore holds the dock, the portal, the flight master and its NPCs", function()
      assert.is_false(db:zone(1438).swim)
      assert.is_false(db:zone(1457).swim)
      assert.is_nil(db:zone(1439).swim)
      local shore = db:zone(1438).areas[1].landmass
      for _, id in ipairs(db:zoneIDs()) do assert.are_not.equal(shore, db:zone(id).landmass) end
      for _, l in ipairs(db:zone(1438).links) do assert.is_true(onShore(1438, l.x, l.y), l.label) end
      assert.is_true(onShore(1438, 58.4, 94.0)) -- Vesprystus
      -- Erelas Ambersky (978), Daryn Lightwind (2939), Nessa Shadowsong (6344), Vesprystus (6341)
      for _, id in ipairs({ 978, 2939, 6344, 6341 }) do
        local t = db:quest(id).turnIn
        assert.is_true(onShore(t.mapID, t.x, t.y), tostring(id))
      end
      -- Dolanaar Delivery (2159) is on the tree top
      local t = db:quest(2159).turnIn
      assert.is_false(onShore(t.mapID, t.x, t.y))
    end)

    it("Auberdine to Dolanaar: the boat and the portal, no walk up the tree", function()
      local plan = ns.Journey.plan(db, at(AUBERDINE, { 2159 }), {})
      assert.same({ "boat@1439", "portal@1438", "turnin@1438" }, kinds(plan))
      assert.same({ 1457, 29.1, 41.2 }, { plan.steps[2].arrive.mapID, plan.steps[2].arrive.x, plan.steps[2].arrive.y })
    end)

    it("Dolanaar to Auberdine: the portal down from Darnassus, then the boat", function()
      local plan = ns.Journey.plan(db, at(DOLANAAR, { 6342 }), {})
      assert.same({ "portal@1457", "boat@1438", "turnin@1439" }, kinds(plan))
    end)

    it("a fast swimmer swims to the shore at most, then takes the portal", function()
      for _, swim in ipairs({ 9, 10.6, 40 }) do
        local plan = ns.Journey.plan(db, at(TIP, { 2159 }), { speed = 14, swim = swim })
        local portal
        for _, step in ipairs(plan.steps) do
          if step.kind == "swim" then
            assert.is_true(onShore(step.arrive.mapID, step.arrive.x, step.arrive.y), tostring(swim))
          end
          portal = portal or step.kind == "portal"
        end
        assert.is_true(portal, tostring(swim))
        assert.equals("turnin@1438", kinds(plan)[#plan.steps])
      end
      -- and from the tree top it never swims off
      local plan = ns.Journey.plan(db, at(DOLANAAR, { 6342 }), { speed = 14, swim = 40 })
      assert.equals("portal@1457", kinds(plan)[1])
    end)

    it("a Rut'theran turn-in from the tree top takes the portal (quest 978)", function()
      local plan = ns.Journey.plan(db, at({ 1438, 56, 60 }, { 978 }), {})
      assert.same({ "portal@1457", "turnin@1438" }, kinds(plan))
    end)

    it("a journey on the tree top alone still walks", function()
      local plan = ns.Journey.plan(db, at({ 1438, 58, 40 }, { 2159 }), {})
      assert.same({ "turnin@1438" }, kinds(plan))
      assert.is_true(plan.seconds < 120)
    end)
  end)
end)
