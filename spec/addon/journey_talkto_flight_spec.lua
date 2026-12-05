-- 0.9.0 Task 2e: flight points and talk-to quests in the Turn-in route (owner, 2026-12-02 15:33:
-- "… ako se nesto nalazi u zoni koju jos nisam otvorio (breadcrumb quest recimo) da mi veli - odi
-- do ovog lika, leti do mjesta X (koje je najblizi FP) i onda me od tamo voditi to quest givera").
--   * A talk-to quest (a breadcrumb, a delivery) is a stop: our data has no objective and no
--     objective point, and the client's objective list is readable and empty (Adapter.snapshot).
--     Without the client's list only its complete flag counts.
--   * The flight step reads "Go to the flight master in A", then "Fly to B": one step, its waypoint
--     at A's flight master, done when it lands (reaching the flight master is not the flight).
--   * With no known flight point the route says once a session to open a flight master's map.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local said = ui.said
local HINT = "Open any flight master's map once so the route can use your flight paths."

-- How many printed lines hold text.
local function count(out, text)
  local n = 0
  for _, line in ipairs(out) do
    if line:find(text, 1, true) then n = n + 1 end
  end
  return n
end

-- A player state the snapshot reads: the client's log (`log`: [questID] = its complete flag), the
-- objective lists (`objectives`: fn(questID) -> list, or nil for no objectives API) and where the
-- player stands (`where`: mapID, x, y 0-100). The rest is a level-18 Night Elf Druid's.
local function clientApi(where, log, objectives, who)
  who = who or {}
  return {
    faction = function() return who.faction or "Alliance" end,
    race = function() return who.race or 4 end,
    class = function() return who.classFile or "DRUID", who.classID or 11 end,
    level = function() return who.level or 18 end,
    xp = function() return 0 end,
    xpMax = function() return 7300 end,
    mapID = function() return where.mapID end,
    position = function(mapID)
      if mapID == where.mapID then return where.x / 100, where.y / 100 end
    end,
    completed = function() return {} end,
    logEntries = function()
      local out = {}
      for id, complete in pairs(log) do out[id] = { complete = complete } end
      return out
    end,
    objectives = objectives,
    greyAtOrBelow = function() return nil end,
  }
end

describe("Talk-to quests and flight points in the Turn-in route (0.9.0 Task 2e)", function()
  -- Darkshore (1439) quests the fixture does not have: a breadcrumb (nothing to do), a kill
  -- quest (an objective in our data) and an exploration quest our data knows nothing of.
  local BREADCRUMB, KILL, EXPLORE = 9401, 9402, 9405
  local function row(name, turnIn, points, objectives)
    return { name, 1, nil, nil, 15, 18, 1, 1439, 0, nil, { 1, 3002, 1439, 45.0, 45.0 }, turnIn, points, name .. ".",
      nil, nil, 1000, 1, nil, nil, nil, nil, nil, nil, nil, objectives }
  end
  local function patch(data)
    data.quests[BREADCRUMB] = row("Speak with Thundris", { 1, 3649, 1439, 37.0, 40.0, "Thundris Windweaver" })
    data.quests[KILL] = row("Moonkin Trouble", { 1, 3649, 1439, 37.0, 40.0, "Thundris Windweaver" },
      { { 1439, 50.0, 30.0, 1 } }, { { 1, 2164, "Rabid Thistle Bear", 5 } })
    data.quests[EXPLORE] = row("Explore the Ruins", { 1, 3649, 1439, 37.0, 40.0, "Thundris Windweaver" })
  end

  local ns, env, fake, out, Journey
  local where -- the player's spot, read by the snapshot and by the client's map API

  local function stand(mapID, x, y, taxi)
    where.mapID, where.x, where.y = mapID, x, y
    env.C_Map.GetBestMapForUnit = function() return mapID end
    env.C_Map.GetPlayerMapPosition = function(m)
      if m == mapID then return ui.vector(x / 100, y / 100) end
    end
    env.UnitOnTaxi = function() return taxi == true end
  end

  -- A session: the fixture with the three quests, the player at Darkshore (38, 41), the known
  -- flight points `flights` (none by default). Each spec gives the snapshot its client
  -- (Advisor.api: clientApi), or leaves the client's own API (Adapter.realApi).
  local function load(flights)
    ns, env, fake, out = ui.load({ state = false, chardb = { settings = { guide = false } }, patch = patch })
    fake.flush()
    Journey = ns.UI.Journey
    where = {}
    stand(1439, 38, 41)
    ui.spy(ns.TravelMemory, "flights", function() return flights or {} end)
  end

  local function kinds()
    local t = {}
    for i, s in ipairs(Journey.steps(1)) do t[i] = s.kind end
    return t
  end

  local EMPTY = function() return {} end

  describe("a talk-to quest", function()
    it("a breadcrumb in the log becomes a stop: the client lists no objective and our data has none", function()
      load()
      ns.Advisor.api = clientApi(where, { [BREADCRUMB] = false }, EMPTY)
      assert.is_true((Journey.start()))
      assert.same({ "turnin" }, kinds())
      local stop = Journey.steps(1, 1)[1]
      assert.same({ { BREADCRUMB }, 1439, 37, 40 }, { stop.quests, stop.mapID, stop.x, stop.y })
      assert.is_true(said(out, "Turn-in route: 1 stop, about"))
      assert.same({}, env.errors)
    end)

    it("an exploration or kill quest with no client objectives yet does not", function()
      load()
      -- the kill quest's objectives not listed yet; the exploration quest's listed by the client
      ns.Advisor.api = clientApi(where, { [KILL] = false, [EXPLORE] = false }, function(id)
        if id == EXPLORE then return { { text = "Explore the Ruins", type = "event", finished = false } } end
        return {}
      end)
      assert.same({ false, "nothing" }, { Journey.start() })
      assert.is_true(said(out, "You have no quests to turn in."))
      assert.is_false(Journey.active())
      -- once the client flags them complete they are stops
      ns.Advisor.api = clientApi(where, { [KILL] = true, [EXPLORE] = true }, EMPTY)
      assert.is_true((Journey.start()))
      assert.same({ KILL, EXPLORE }, Journey.steps(1, 1)[1].quests)
      assert.same({}, env.errors)
    end)

    it("is fail-soft without C_QuestLog.GetQuestObjectives: only the client's complete flag counts", function()
      load()
      -- the client's quest log without GetQuestObjectives (Adapter.realApi reads it)
      local complete = false
      env.C_QuestLog = {
        GetNumQuestLogEntries = function() return 1 end,
        GetInfo = function(i) if i == 1 then return { questID = BREADCRUMB } end end,
        IsComplete = function() return complete end,
      }
      assert.is_nil(ns.Advisor.api)
      assert.same({ false, "nothing" }, { Journey.start() })
      -- an answer the client gives: a stop
      env.C_QuestLog.GetQuestObjectives = function() return {} end
      assert.is_true((Journey.start()))
      assert.same({ "turnin" }, kinds())
      Journey.stop("manual")
      -- one that fails, or the client's flag
      env.C_QuestLog.GetQuestObjectives = function() error("boom") end
      assert.same({ false, "nothing" }, { Journey.start() })
      complete = true
      assert.is_true((Journey.start()))
      assert.same({}, env.errors)
    end)
  end)

  describe("no known flight point", function()
    local function start()
      ns.Advisor.api = clientApi(where, { [BREADCRUMB] = false }, EMPTY)
      return Journey.start()
    end

    it("says once a session, when the route starts, to open a flight master's map", function()
      load()
      assert.is_true((start()))
      assert.is_true(ui.saidExactly(out, "|cffffd100Leveling Advisor:|r " .. HINT))
      Journey.stop("manual")
      assert.is_true((start()))
      assert.equal(1, count(out, HINT))
      -- the next session says it again
      load()
      assert.is_true((start()))
      assert.equal(1, count(out, HINT))
      assert.same({}, env.errors)
    end)

    it("says nothing with a known flight point, nor when no route starts", function()
      load({ { nodeID = 26, name = "Auberdine, Darkshore", mapID = 1439, x = 36.3, y = 45.6 } })
      assert.is_true((start()))
      assert.equal(0, count(out, HINT))
      load()
      ns.Advisor.api = clientApi(where, {}, EMPTY)
      assert.same({ false, "nothing" }, { Journey.start() })
      assert.equal(0, count(out, HINT))
      -- the flights unreadable (TravelMemory.flights broke): nothing said either
      load()
      ui.spy(ns.TravelMemory, "flights", function() error("boom") end)
      assert.is_true((start()))
      assert.equal(0, count(out, HINT))
      assert.same({}, env.errors)
    end)
  end)
end)

-- On the shipped data: a level 10 Tauren Hunter in Orgrimmar, beside Sian'dur, with The Hunter's
-- Path (6066) in the log: a breadcrumb to Yaw Sharpmane (3065) in Bloodhoof Village, Mulgore.
-- The client does not flag it complete and lists no objective. Known flight points: Orgrimmar (A)
-- and Camp Taurajo (B, The Barrens): none in Mulgore, B nearest Yaw. The route walks to A's flight
-- master, flies to B, then walks to Yaw.
;(H.haveData() and describe or pending)("A breadcrumb across a zone with no known flight point, on the shipped data", function()
  local ORGRIMMAR, BARRENS, MULGORE = 1454, 1413, 1412
  local SIANDUR = { ORGRIMMAR, 68.0, 17.8 }
  local YAW = { MULGORE, 46.9, 59.7 }
  local ns, env, fake, out, db, Journey, where

  -- A flight point as TravelMemory.flights places it: by its continent point (Geo.zoneAt).
  local function known(nodeID, name, mapID, x, y)
    local continent, cx, cy = ns.Geo.continentPoint(db, mapID, x, y)
    local at = ns.Geo.zoneAt(db, continent, cx, cy)
    local zx, zy = ns.Geo.fromContinent(db, at, cx, cy)
    return { nodeID = nodeID, name = name, mapID = at, x = zx, y = zy, continent = continent, cx = cx, cy = cy }
  end

  local function stand(mapID, x, y, taxi)
    where.mapID, where.x, where.y = mapID, x, y
    env.C_Map.GetBestMapForUnit = function() return mapID end
    env.C_Map.GetPlayerMapPosition = function(m)
      if m == mapID then return ui.vector(x / 100, y / 100) end
    end
    env.UnitOnTaxi = function() return taxi == true end
  end

  local A, B -- Orgrimmar's and Camp Taurajo's flight points
  setup(function()
    ns, env, fake, out = ui.load({ noData = true, state = false, chardb = { settings = { guide = false } } })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    ns.Advisor.db = db
    Journey = ns.UI.Journey
    where = {}
    stand(SIANDUR[1], SIANDUR[2], SIANDUR[3])
    A = known(23, "Orgrimmar, Durotar", ORGRIMMAR, 45.1, 63.9)
    B = known(77, "Camp Taurajo, The Barrens", BARRENS, 44.4, 59.1)
    ui.spy(ns.TravelMemory, "flights", function() return { A, B } end)
    ns.Advisor.api = clientApi(where, { [6066] = false }, function() return {} end,
      { faction = "Horde", race = 6, classFile = "HUNTER", classID = 3, level = 10 })
  end)

  it("the data: a breadcrumb with nothing to do; no known flight point in Mulgore; B nearest Yaw", function()
    local q = db:quest(6066)
    assert.same({ 6061, 0, 0 }, { q.breadcrumbOf, #q.objectives, #q.points })
    assert.same({ 1, 3065, MULGORE, 46.9, 59.7 }, { q.turnIn.kind, q.turnIn.id, q.turnIn.mapID, q.turnIn.x, q.turnIn.y })
    assert.same({ ORGRIMMAR, BARRENS }, { A.mapID, B.mapID })
    local giver = { mapID = YAW[1], x = YAW[2], y = YAW[3] }
    assert.is_true(ns.Geo.distance(db, B, giver) < ns.Geo.distance(db, A, giver))
  end)

  it("walks to Orgrimmar's flight master, flies to Camp Taurajo, then walks to Yaw Sharpmane", function()
    assert.is_true((Journey.start()))
    fake.flush()
    local steps = Journey.steps(1)
    assert.equal(2, #steps)
    local fly, stop = steps[1], steps[2]
    -- at A's flight master (its spot through the continent, as TravelMemory places it)
    assert.same({ "flight", ORGRIMMAR, "Orgrimmar, Durotar", BARRENS, "Camp Taurajo, The Barrens" },
      { fly.kind, fly.mapID, fly.departure, fly.to, fly.label })
    assert.same({ A.x, A.y }, { fly.x, fly.y })
    assert.near(45.1, fly.x, 1e-9)
    assert.near(63.9, fly.y, 1e-9)
    assert.same({ "turnin", MULGORE, 46.9, 59.7, { 6066 }, 3065 },
      { stop.kind, stop.mapID, stop.x, stop.y, stop.quests, stop.npcID })
    -- faster than the walk there
    local s = ns.Adapter.snapshot(ns.Advisor.api, ns.db, ns.chardb, db)
    assert.is_true(fly.seconds + stop.seconds < ns.Journey.plan(db, s, {}).seconds)
    -- the flight points are known: no word about them
    assert.is_false(said(out, "Open any flight master's map"))

    -- the waypoint at A's flight master; the section, the compass and /advisor guide in the same words
    local wp = fake.waypoints[#fake.waypoints]
    assert.equal(ORGRIMMAR, wp.uiMapID)
    assert.near(0.451, wp.x, 1e-9)
    assert.near(0.639, wp.y, 1e-9)
    local f = ns.UI.Section.frame
    assert.equal("Go to the flight master in Orgrimmar, Durotar", f.title:GetText())
    assert.equal("Fly to Camp Taurajo, The Barrens", f.lines[1].text:GetText()) -- the block keeps the full words
    assert.is_true(f.lines[2] == nil or not fake.visible(f.lines[2]))
    assert.equal("Orgrimmar", f.place:GetText())
    assert.equal("Turn in to Yaw Sharpmane", f.next[1]:GetText())
    assert.equal("Turn-in route · 1 of 2", f.header.Text:GetText())
    ns.UI.Compass.refresh()
    assert.equal("Go to the flight master in Orgrimmar, fly to Camp Taurajo", ns.UI.Compass.frame.words:GetText())
    ns.Slash.handle("guide")
    assert.equal("|cffffd100Leveling Advisor:|r Guide: on — next: Go to the flight master in Orgrimmar, fly to Camp Taurajo (Turn-in route), Orgrimmar (45.1, 63.9).", out[#out])

    -- at the flight master: not flown yet
    stand(ORGRIMMAR, 45.1, 63.9)
    ns.Events.dispatch("ZONE_CHANGED")
    ns.Events.dispatch("PLAYER_CONTROL_GAINED")
    assert.equal("flight", Journey.steps(1, 1)[1].kind)
    assert.same({ 1, 2 }, { Journey.progress() })
    -- on the taxi over The Barrens: the flight is taken (1.3.0, the owner): on to Yaw Sharpmane from the air
    stand(BARRENS, 50, 40, true)
    ns.Events.dispatch("ZONE_CHANGED_NEW_AREA")
    assert.equal("turnin", Journey.steps(1, 1)[1].kind)
    assert.same({ 2, 2 }, { Journey.progress() })
    fake.flush()
    wp = fake.waypoints[#fake.waypoints]
    assert.same({ MULGORE, 0.469, 0.597 }, { wp.uiMapID, wp.x, wp.y })
    -- landed at Camp Taurajo: still Yaw Sharpmane
    stand(BARRENS, 44.4, 59.1)
    ns.Events.dispatch("PLAYER_CONTROL_GAINED")
    assert.equal("turnin", Journey.steps(1, 1)[1].kind)
    assert.same({ 2, 2 }, { Journey.progress() })
    assert.equal("Turn in to Yaw Sharpmane", f.lines[1].text:GetText())
    assert.same({}, env.errors)
  end)
end)
