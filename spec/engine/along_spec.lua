-- Engine/Along.lua (1.1.0 Task 7; the owner, 2026-12-03 16:11): the unfinished objectives of the
-- log's quests gathered from objects on the ground whose points lie within Tuning.ALONG_YD of the
-- way ahead, for the section's "Collect … along the way" lines. A synthetic world: map 1 on
-- continent 7 and map 2 on continent 8, each 1,000 yd a side, map point (x, y) (0-100) at world
-- (10x, 10y) yards.
local H = require("spec.helpers.engine")

local ns = H.load()
local Along, T = ns.Along, ns.Tuning

-- The converter the section passes (opts.world): a data point { mapID, x, y } -> continent, world
-- x and y in yards; nil for a map the client does not place.
local CONTINENT = { [1] = 7, [2] = 8 }
local function world(p)
  local c = CONTINENT[p.mapID]
  if not c then return nil end
  return c, p.x * 10, p.y * 10
end

-- A point of map 1 at world (wx, wy) naming objective `index` (data field 13).
local function P(wx, wy, index) return { 1, wx / 10, wy / 10, index } end

-- A positional quest record (Core/DB.lua) of map 1 with objectives (field 26: kind, id, name,
-- count, from, fromKind) and points (field 13).
local function Q(name, objectives, points)
  local r = {}
  r[1] = name; r[2] = 3; r[5] = 1; r[6] = 10; r[7] = 1; r[8] = 1; r[9] = 0
  r[11] = { 1, 500, 1, 90, 90 }; r[12] = { 1, 500, 1, 90, 90 }
  r[13] = points; r[26] = objectives
  return r
end

local function gather(id, name, count) return { 3, id, name, count, { name .. " Pile" }, 2 } end

local db = ns.DB.new({
  zones = { [1] = { name = "Map One", live = true, yards = { 1000, 1000 }, links = {} } },
  continents = {}, npcs = {}, meta = {}, dungeons = {},
  quests = {
    -- an item from objects: three points by the way (the earliest along it is the one found)
    -- and one far off it
    [101] = Q("Glowcaps", { gather(5001, "Glowcap", 6) },
      { P(500, 540, 1), P(700, 530, 1), P(400, 545, 1), P(400, 800, 1) }),
    [102] = Q("Far Blooms", { gather(5002, "Far Bloom", 4) }, { P(500, 570, 1) }), -- 70 yd off
    -- a mob drop and a kill far off the way (1.11.0: one by the way is listed, below)
    [103] = Q("Wolf Pelts", { { 3, 5003, "Wolf Pelt", 5, { "Gray Wolf" }, 1 } }, { P(500, 900, 1) }),
    [104] = Q("Wolves", { { 1, 6001, "Gray Wolf", 8 } }, { P(500, 900, 1) }),
    -- 50 yd behind the player, within reach of where they stand
    [105] = Q("Old Roots", { gather(5005, "Old Root", 3) }, { P(50, 500, 1) }),
    -- an object objective (kind 2): no count
    [106] = Q("The Tablet", { { 2, 7001, "Read the Tablet" } }, { P(300, 520, 1) }),
    -- on the other continent
    [107] = Q("Sea Shells", { gather(5007, "Sea Shell", 5) }, { { 2, 50, 50, 1 } }),
    -- finished in the log; not in the log; the quest complete
    [108] = Q("Done Herbs", { gather(5008, "Done Herb", 2) }, { P(600, 510, 1) }),
    [109] = Q("Stray Herbs", { gather(5009, "Stray Herb", 2) }, { P(600, 505, 1) }),
    [110] = Q("Complete Herbs", { gather(5010, "Complete Herb", 2) }, { P(650, 505, 1) }),
    -- a kill and a gather of one quest: only the gather (index 2) counts
    [111] = Q("Moss and Wolves", { { 1, 6001, "Gray Wolf", 8 }, gather(5011, "Corner Moss", 4) },
      { P(500, 900, 1), P(450, 300, 2) }),
    -- on the straight line from (100, 500) to (500, 100), far from both legs of the way there
    [112] = Q("Diagonal Ferns", { gather(5012, "Diagonal Fern", 3) }, { P(300, 300, 1) }),
    -- 28 yd from where the line ends (900, 500), the active step's point
    [113] = Q("End Mint", { gather(5013, "Mint Leaf", 5) }, { P(880, 520, 1) }),
  },
})

local function log(...)
  local out = {}
  for _, id in ipairs({ ... }) do out[id] = { complete = false } end
  return out
end

local function state(entries) return { level = 10, log = entries, completed = {} } end

-- Every quest in the log; 108's objective finished, 110 complete.
local function full()
  local l = log(101, 102, 103, 104, 105, 106, 107, 108, 110, 111, 112)
  l[108] = { complete = false, objectives = { [1] = { have = 2, need = 2, finished = true } } }
  l[110] = { complete = true }
  return state(l)
end

-- The found entries as { questID, objectiveIndex } pairs, in order.
local function ids(out, n)
  local t = {}
  for i = 1, n do t[i] = { out[i].questID, out[i].objectiveIndex } end
  return t
end

-- The straight line from (100, 500) east to (900, 500): no way, the line to the step's point.
local function line(st, steps, opts)
  opts = opts or {}
  opts.world = opts.world or world
  opts.continent = opts.continent or 7
  return Along.near(db, st or full(), steps, 100, 500, 900, 500, nil, opts)
end

-- The way (Contract W) from (100, 500) east to (500, 500), then north to (500, 100).
local function way(first)
  return { version = 1, mapID = 7, n = 3, first = first or 1, x = { 100, 500, 500 }, y = { 500, 500, 100 },
    tx = 500, ty = 100 }
end

describe("Along.near", function()
  it("lists the objectives gathered from objects within ALONG_YD of the line ahead, nearest first", function()
    assert.equal(60, T.ALONG_YD)
    local out, n = line()
    -- the tablet 200 yd along, the glowcaps 300 yd along (their earliest point by the way)
    assert.same({ { 106, 1 }, { 101, 1 } }, ids(out, n))
    local tablet, glowcaps = out[1], out[2]
    assert.equal("Read the Tablet", tablet.name)
    assert.is_nil(tablet.need)
    assert.equal("Glowcap", glowcaps.name)
    assert.equal(6, glowcaps.need)
    -- the point a click shows: the first by the way, not the first of the data
    assert.same({ 1, 40, 54.5 }, { glowcaps.point.mapID, glowcaps.point.x, glowcaps.point.y })
    assert.equal(300, glowcaps.along)
    assert.equal(1, glowcaps.objectiveIndex)
    assert.equal(n, #out)
  end)

  it("leaves out a point off the line, one behind the player, and one on another continent", function()
    local out, n = line()
    for i = 1, n do
      assert.is_true(out[i].questID ~= 102, "70 yd off the line")
      assert.is_true(out[i].questID ~= 105, "behind the player")
      assert.is_true(out[i].questID ~= 107, "another continent")
    end
    -- with the tablet's quest gone from the log, the glowcaps alone
    local l = full()
    l.log[106] = nil
    out, n = line(l)
    assert.same({ { 101, 1 } }, ids(out, n))
  end)

  it("leaves out mob drops and kills, finished objectives, complete quests and quests not in the log", function()
    local out, n = line()
    for i = 1, n do
      local id = out[i].questID
      assert.is_true(id ~= 103 and id ~= 104, "a mob drop or a kill")
      assert.is_true(id ~= 108 and id ~= 109 and id ~= 110, "finished, not in the log or complete")
    end
    -- 108's objective not finished yet: listed
    local l = full()
    l.log[108] = { complete = false }
    out, n = line(l)
    assert.same({ { 106, 1 }, { 101, 1 }, { 108, 1 } }, ids(out, n))
  end)

  it("follows the way's points, not the straight line, from the player's place on it (w.first)", function()
    local l = state(log(106, 111, 112))
    local out, n = Along.near(db, l, nil, 100, 500, 500, 100, way(1), { world = world, continent = 7 })
    -- the tablet by the first leg, the moss by the second (only the gather: the kill is no gather);
    -- the fern on the straight line to the target is 200 yd from either leg
    assert.same({ { 106, 1 }, { 111, 2 } }, ids(out, n))
    assert.equal(200, out[1].along)
    assert.equal(600, out[2].along) -- 400 yd of the first leg, then 200 up the second
    -- walked on to the corner: the first leg is behind
    local w = way(2)
    out, n = Along.near(db, l, nil, 500, 500, 500, 100, w, { world = world, continent = 7 })
    assert.same({ { 111, 2 } }, ids(out, n))
    -- the way ended (its start at its last point): nothing ahead
    out, n = Along.near(db, l, nil, 500, 100, 500, 100, way(3), { world = world, continent = 7 })
    assert.equal(0, n)
  end)

  it("updates when the step changes: the active step's quests are left out (the block lists their objectives)", function()
    local out, n = line(nil, nil, { own = { { 106, "objective" } } })
    assert.same({ { 101, 1 } }, ids(out, n))
    out, n = line(nil, nil, { own = { { 101, "objective", 1 } } })
    assert.same({ { 106, 1 } }, ids(out, n))
    -- another quest's pickup or turn-in at the step: both listed
    out, n = line(nil, nil, { own = { { 109, "pickup" }, { 110, "turnin" } } })
    assert.same({ { 106, 1 }, { 101, 1 } }, ids(out, n))
  end)

  it("leaves out a later step's main work found within ALONG_YD of the active step's point (the way's end)", function()
    local st = state(log(101, 113))
    assert.same({ { 101, 1 }, { 113, 1 } }, ids(line(st)))
    -- later steps gather the glowcaps where the way passes them, and the mint at the step's point:
    -- the glowcaps are taken in passing, the mint is the route's next work there anyway
    local steps = {
      { mapID = 1, x = 40, y = 54.5, actions = { { 101, "objective", 1 } } },
      { mapID = 1, x = 88, y = 52, actions = { { 113, "objective", 1 } } },
    }
    assert.same({ { 101, 1 } }, ids(line(st, steps)))
    -- an objective action that names no index: all of the quest's objectives
    assert.same({ { 101, 1 } }, ids(line(st, { { mapID = 1, x = 88, y = 52, actions = { { 113, "objective" } } } })))
    -- a step there for its turn-in or another quest's objective: the mint is no step's work
    assert.same({ { 101, 1 }, { 113, 1 } }, ids(line(st, { { mapID = 1, x = 88, y = 52,
      actions = { { 113, "turnin" }, { 104, "objective", 1 }, { 113, "objective", 2 } } } })))
    -- with a way, its end is the step's point
    local w = { version = 1, mapID = 7, n = 2, first = 1, x = { 100, 900 }, y = { 500, 500 }, tx = 900, ty = 500 }
    assert.same({ { 101, 1 } }, ids(Along.near(db, st, steps, nil, nil, nil, nil, w, { world = world, continent = 7 })))
  end)

  it("reuses its result and entries, and makes no table per call", function()
    local opts = { world = world, continent = 7 }
    local st = full()
    local a, n = Along.near(db, st, nil, 100, 500, 900, 500, nil, opts)
    local first = a[1]
    local b, m = Along.near(db, st, nil, 100, 500, 900, 500, nil, opts)
    assert.equal(a, b)
    assert.equal(n, m)
    assert.equal(first, b[1])
    -- a shorter result clears the rest of the list
    st.log[106] = nil
    b, m = Along.near(db, st, nil, 100, 500, 900, 500, nil, opts)
    assert.equal(1, m)
    assert.equal(1, #b)
    st.log[106] = { complete = false }
    local w = way(1)
    -- the decoded quests held: the DB's cache is weak, a collection would decode them again
    local held = {}
    for id = 101, 112 do held[id] = db:quest(id) end
    -- interpreted, as WoW runs it (LuaJIT's compiled traces are garbage-collected objects too)
    local J = rawget(_G, "jit")
    if J then J.off() end
    for _ = 1, 20 do
      Along.near(db, st, nil, 100, 500, 900, 500, nil, opts)
      Along.near(db, st, nil, 100, 500, 500, 100, w, opts)
    end
    collectgarbage("collect")
    collectgarbage("stop")
    local before = collectgarbage("count")
    for _ = 1, 200 do
      Along.near(db, st, nil, 100, 500, 900, 500, nil, opts)
      Along.near(db, st, nil, 100, 500, 500, 100, w, opts)
    end
    local grown = collectgarbage("count") - before
    collectgarbage("restart")
    if J then J.on() end
    assert.is_true(grown < 1, string.format("%.2f KB", grown))
    assert.is_table(held[101])
  end)

  it("is fail-soft: no state, log, converter or line gives nothing", function()
    local opts = { world = world, continent = 7 }
    assert.equal(0, select(2, Along.near(db, nil, nil, 100, 500, 900, 500, nil, opts)))
    assert.equal(0, select(2, Along.near(db, state(nil), nil, 100, 500, 900, 500, nil, opts)))
    assert.equal(0, select(2, Along.near(db, full(), nil, 100, 500, 900, 500, nil, { continent = 7 })))
    assert.equal(0, select(2, Along.near(db, full(), nil, nil, nil, nil, nil, nil, opts)))
    assert.equal(0, select(2, Along.near(nil, full(), nil, 100, 500, 900, 500, nil, opts)))
  end)

  -- 1.11.0 (the owner, 2026-12-13: "dodaj ubijanje mobova na putu, pogotovo ako prolazis ili su
  -- rijetki spawn")
  describe("the creatures fought", function()
    local kdb = ns.DB.new({
      zones = { [1] = { name = "Map One", live = true, yards = { 1000, 1000 }, links = {} } },
      continents = {}, npcs = {}, meta = {}, dungeons = {},
      rares = { format = 1, [6002] = { 1, 60, 62 }, [6003] = { 1, 70, 61, 1, 20, 90 }, [6004] = { 1, 30, 75 } },
      quests = {
        [201] = Q("Wolves", { { 1, 6001, "Gray Wolf", 8 } }, { P(300, 520, 1) }),                         -- by the way
        [202] = Q("Wolf Pelts", { { 3, 5003, "Wolf Pelt", 5, { "Gray Wolf" }, 1 } }, { P(400, 530, 1) }), -- a drop, by the way
        [203] = Q("Bears", { { 1, 6005, "Old Bear", 4 } }, { P(500, 700, 1) }),                           -- 200 yd off
        -- hard to come by: 120 yd off the way where it stands, its data point far off
        [204] = Q("The Pack Leader", { { 1, 6002, "Fangtooth", 1 } }, { P(600, 900, 1) }),
        -- an item a creature hard to come by drops (its spawn 110 yd off)
        [205] = Q("The Lost Ring", { { 3, 5004, "Lost Ring", 1, { "Ring Thief" }, 1, nil, { 6003 } } }, { P(700, 900, 1) }),
        [206] = Q("Too Far", { { 1, 6004, "Far Rare", 1 } }, { P(300, 750, 1) }),                         -- 250 yd off
      },
    })
    local function near(st)
      return Along.near(kdb, st, nil, 100, 500, 900, 500, nil, { world = world, continent = 7 })
    end

    it("lists a kill and a mob drop whose point is by the way, and none far off it", function()
      local out, n = near(state(log(201, 202, 203)))
      assert.same({ { 201, 1 }, { 202, 1 } }, ids(out, n))
      assert.is_true(out[1].kill)
      assert.is_true(out[2].kill)
      assert.is_nil(out[1].rare)
    end)

    it("names a creature hard to come by from farther off, where it stands", function()
      assert.equal(150, T.ALONG_RARE_YD)
      local out, n = near(state(log(204, 205, 206)))
      assert.same({ { 204, 1 }, { 205, 1 } }, ids(out, n))
      assert.is_true(out[1].rare)
      assert.is_nil(out[1].rareName)
      assert.same({ 1, 60, 62 }, { out[1].point.mapID, out[1].point.x, out[1].point.y })
      assert.is_true(out[2].rare)
      assert.equal("Ring Thief", out[2].rareName)
      -- killed already: gone
      local l = log(204)
      l[204] = { complete = false, objectives = { [1] = { have = 1, need = 1, finished = true } } }
      out, n = near(state(l))
      assert.equal(0, n)
    end)
  end)
end)

-- 1.11.1 (the owner, 2026-12-13): a finished quest the route does not know of is handed in when
-- its place is near the player or the way.
describe("Along.near: the hand-ins of finished quests", function()
  local function T2(name, wx, wy)
    local r = Q(name, { gather(5900, "Thing", 1) }, { P(500, 900, 1) })
    r[12] = { 1, 500, 1, wx / 10, wy / 10 }
    return r
  end
  local tdb = ns.DB.new({
    zones = { [1] = { name = "Map One", live = true, yards = { 1000, 1000 }, links = {} } },
    continents = {}, npcs = {}, meta = {}, dungeons = {},
    quests = {
      [201] = T2("By the Way", 400, 600),  -- 100 yd off the line, 300 along it
      [202] = T2("Behind", 20, 560),       -- 100 yd from the player, behind them
      [203] = T2("Far Off", 500, 800),     -- 300 yd off
      [204] = T2("At the End", 900, 520),  -- where the way ends
    },
  })
  local function near(l, steps, opts)
    opts = opts or {}
    opts.world, opts.continent = world, 7
    return Along.near(tdb, state(l), steps, 100, 500, 900, 500, nil, opts)
  end
  local function done(...)
    local l = {}
    for _, id in ipairs({ ... }) do l[id] = { complete = true } end
    return l
  end

  it("lists one within ALONG_TURNIN_YD of the way or of the player, nearest first", function()
    assert.equal(150, T.ALONG_TURNIN_YD)
    local out, n = near(done(201, 202, 203))
    assert.same({ { 202, 0 }, { 201, 0 } }, ids(out, n))
    assert.is_true(out[1].turnIn)
    assert.equal(0, out[1].along)
    assert.equal(300, out[2].along)
    assert.same({ 1, 40, 60 }, { out[2].point.mapID, out[2].point.x, out[2].point.y })
  end)

  it("lists one anywhere on the character's map after those by the way, as the zone's (1.12.0)", function()
    local st = state(done(201, 203))
    st.mapID = 1
    local out, n = Along.near(tdb, st, nil, 100, 500, 900, 500, nil, { world = world, continent = 7 })
    assert.same({ { 201, 0 }, { 203, 0 } }, ids(out, n))
    assert.is_nil(out[1].zone)
    assert.is_true(out[2].zone)
    st.mapID = 2 -- the character is on another map: only the one by the way
    out, n = Along.near(tdb, st, nil, 100, 500, 900, 500, nil, { world = world, continent = 7 })
    assert.same({ { 201, 0 } }, ids(out, n))
  end)

  it("leaves out an unfinished one, an ignored one, a hand-in quest and the step's own", function()
    local l = done(201)
    l[201].complete = false
    assert.equal(0, select(2, near(l)))
    local st = state(done(201))
    st.ignored = { [201] = true }
    assert.equal(0, select(2, Along.near(tdb, st, nil, 100, 500, 900, 500, nil, { world = world, continent = 7 })))
    l = done(201)
    l[201].handIn = true
    assert.equal(0, select(2, near(l)))
    assert.equal(0, select(2, near(done(201), nil, { own = { { 201, "turnin" } } })))
  end)

  it("leaves out one at the way's end that a step of the route hands in there", function()
    local _, n = near(done(204), { { actions = { { 204, "turnin" } } } })
    assert.equal(0, n)
    _, n = near(done(204))
    assert.equal(1, n)
  end)
end)
