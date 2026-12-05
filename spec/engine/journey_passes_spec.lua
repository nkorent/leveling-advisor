-- Journey through the passes (1.3.0 Task 2, Contract J) on a fake Contract P.
-- Engine/Passes.lua (Contract P) is Task 1's: here a plain stand-in over a small Data/Passes.lua
-- table (loadPasses below). The world, the owner's case in miniature (spec 2026-12-05): on
-- Westland (A), one landmass,
--   The Hills 501 (Hillsbrad: Mill, the Tarren Mill flight point, at 75, 15),
--   The Highlands 502 (Arathi: Hammer, the Hammerfall flight point, at 50, 25),
--   The Hinter 503 (The Hinterlands: Gil at 50, 80, Ada at 50, 90), north of the Highlands with
--     a mountain ridge between them that no pass crosses,
--   The Lowlands 504 (far south, no pass at all: Start, a flight point, at 50, 50);
-- and The Isle 601 on Eastland (B), a boat away from the Hills' west shore (10, 50).
-- The passes: the Hills <-> the Hinter (the road, crossings 1 and 2) and the Hills <-> the
-- Highlands (3 and 4), with a walk of 7500 yd inside the Hills between them. `ledge` adds a
-- one-way drop from the Hinter down into the Highlands (5).
-- Zone yards are their rects times the continent's yards (36000 x 24000), as journey_spec's.
local H = require("spec.helpers.engine")

local A, B = 1414, 1415
local CW, CH = 36000, 24000
local INF = math.huge

local function zone(name, continent, rect, extra)
  local z = {
    name = name, continent = continent, faction = 3, minLevel = 1, maxLevel = 60, live = true, complete = true,
    yards = { (rect[2] - rect[1]) * CW, (rect[4] - rect[3]) * CH }, rect = rect, links = {}, landmass = 1,
  }
  for k, v in pairs(extra or {}) do z[k] = v end
  return z
end

local function link(to, kind, x, y)
  return { to = to, kind = kind, x = x, y = y, label = kind .. " to " .. to }
end

local function quest(name, t)
  return { name, 3, nil, nil, 1, 10, 1, t[3], 0, nil, { 1, 1, t[3], 50, 50, "Giver" }, t }
end

local function world(edit)
  local data = {
    npcs = {}, dungeons = {}, meta = {},
    continents = {
      [A] = { name = "Westland", yards = { CW, CH } },
      [B] = { name = "Eastland", yards = { CW, CH } },
    },
    zones = {
      [501] = zone("The Hills", A, { 0.10, 0.30, 0.20, 0.60 }),
      [502] = zone("The Highlands", A, { 0.30, 0.50, 0.40, 0.60 }),
      [503] = zone("The Hinter", A, { 0.30, 0.50, 0.20, 0.40 }),
      [504] = zone("The Lowlands", A, { 0.10, 0.50, 0.80, 1.00 }),
      [601] = zone("The Isle", B, { 0.40, 0.60, 0.40, 0.60 }, { landmass = 601 }),
    },
    quests = {
      [77] = quest("A Sticky Situation", { 1, 7001, 503, 50, 80, "Gil" }),
      [1] = quest("Over the ridge", { 1, 7002, 503, 50, 90, "Ada" }),
      [2] = quest("Down the vale", { 1, 7003, 502, 50, 90, "Bo" }),
      [3] = quest("Below the ledge", { 1, 7004, 502, 50, 50, "Cy" }),
      [4] = quest("On the isle", { 1, 7005, 601, 50, 50, "Dee" }),
      [5] = quest("In the hills", { 1, 7006, 501, 50, 50, "Eve" }),
    },
  }
  data.zones[501].links = { link(601, "boat", 10, 50) }
  data.zones[601].links = { link(501, "boat", 50, 50) }
  if edit then edit(data) end
  return data
end

-- A crossing { from, to, x, y, inst, wx, wy } at continent point (cx, cy) (wx, wy: Journey
-- does not read them).
local function crossing(from, to, x, y, cx, cy)
  return { from, to, x, y, 0, math.floor(cx * CW), math.floor(cy * CH) }
end

-- The fake Contract P: P.n and the per-crossing arrays, has, search (Dijkstra by an array scan),
-- finish and chain. P.searches counts the searches.
local Fake = {}
Fake.__index = Fake

local function loadPasses(data)
  local P = setmetatable({ n = #data.crossings, from = {}, to = {}, x = {}, y = {}, inst = {}, wx = {}, wy = {},
    zones = {}, after = {}, d = {}, pred = {}, done = {}, searches = 0 }, Fake)
  for c, r in ipairs(data.crossings) do
    P.from[c], P.to[c], P.x[c], P.y[c], P.inst[c], P.wx[c], P.wy[c] = unpack(r)
    P.zones[r[1]], P.zones[r[2]] = true, true
    P.after[c] = {}
  end
  for _, w in pairs(data.walks) do
    for k = 1, #w, 3 do
      local list = P.after[w[k]]
      list[#list + 1], list[#list + 2] = w[k + 1], w[k + 2]
    end
  end
  return P
end

function Fake:has(zone) return self.zones[zone] == true end

function Fake:search(zone, seed)
  self.searches = self.searches + 1
  local d, pred, done = self.d, self.pred, self.done
  for c = 1, self.n do
    d[c], pred[c], done[c] = INF, 0, false
    if self.from[c] == zone then d[c] = seed(c) or INF end
  end
  while true do
    local u, du = 0, INF
    for c = 1, self.n do
      if not done[c] and d[c] < du then u, du = c, d[c] end
    end
    if u == 0 then break end
    done[u] = true
    local list = self.after[u]
    for k = 1, #list, 2 do
      local b, yd = list[k], list[k + 1]
      if du + yd < d[b] then d[b], pred[b] = du + yd, u end
    end
  end
  return d
end

function Fake:finish(d, zone, tail)
  local best, at = INF, nil
  for c = 1, self.n do
    if self.to[c] == zone and d[c] < INF then
      local v = d[c] + tail(c)
      if v < best then best, at = v, c end
    end
  end
  if not at then return nil end
  return best, at
end

function Fake:chain(c, out)
  local n = 0
  while c ~= 0 do
    n = n + 1
    out[n] = c
    c = self.pred[c]
  end
  for i = 1, math.floor(n / 2) do out[i], out[n + 1 - i] = out[n + 1 - i], out[i] end
  out.n = n
  return out
end

local function passData()
  return {
    format = 1,
    crossings = {
      crossing(501, 503, 100, 10, 0.30, 0.24), -- 1: the Hills into the Hinter (the road)
      crossing(503, 501, 0, 20, 0.30, 0.24), -- 2: and back
      crossing(501, 502, 100, 87.5, 0.30, 0.55), -- 3: the Hills into the Highlands
      crossing(502, 501, 0, 75, 0.30, 0.55), -- 4: and back
    },
    walks = { [501] = { 4, 1, 7500, 2, 3, 7500 } },
  }
end

local function ledge(data)
  data.crossings[5] = crossing(503, 502, 50, 100, 0.40, 0.40) -- 5: the drop, one way only
end

local function passes(edit)
  local data = passData()
  if edit then edit(data) end
  return loadPasses(data)
end

local function player(faction, mapID, x, y, done)
  local log = {}
  for _, id in ipairs(done or {}) do log[id] = { complete = true } end
  return {
    faction = faction, raceMask = 2, classMask = 1, level = 40, mapID = mapID, x = x, y = y,
    completed = {}, log = log, ignored = {},
  }
end

local function kinds(steps)
  local out = {}
  for i, s in ipairs(steps) do out[i] = s.kind end
  return out
end

local function sumSeconds(plan)
  local t = 0
  for _, s in ipairs(plan.steps) do t = t + s.seconds end
  return t
end

local function fp(id, name, mapID, x, y)
  return { nodeID = id, name = name, mapID = mapID, x = x, y = y }
end

describe("Journey through the passes", function()
  local ns, db, T

  local function load(edit)
    db = ns.DB.new(world(edit))
  end

  -- ns.Passes as Contract P's module: get() gives P (nil: no data)
  local function use(P)
    ns.Passes = { get = function() return P end }
  end

  local function yards(a, b) return ns.Geo.distance(db, a, b) end

  before_each(function()
    ns = H.load()
    T = ns.Tuning.JOURNEY
    load()
  end)

  -- the owner's flight points: Start where the player stands, Hammer (straight-near Gil), Mill
  local flights = { fp(1, "Start", 504, 50, 50), fp(2, "Hammer", 502, 50, 25), fp(3, "Mill", 501, 75, 15) }

  it("walks from one zone to another through a third, at the chain's yards", function()
    local s = player("Horde", 502, 50, 20, { 1 })
    use(nil)
    local today = ns.Journey.plan(db, s, {})
    assert.near(yards({ 502, 50, 20 }, { 503, 50, 90 }) / T.WALK_YDS, today.seconds, 1e-6)
    assert.is_nil(today.steps[1].via)

    use(passes())
    local plan = ns.Journey.plan(db, s, {})
    assert.same({ "turnin" }, kinds(plan.steps))
    -- to the Hills' pass out of the Highlands, the walk inside the Hills, then from the road's
    -- crossing into the Hinter to Ada
    local chain = yards({ 502, 50, 20 }, { 502, 0, 75 }) + 7500 + yards({ 501, 100, 10 }, { 503, 50, 90 })
    assert.near(chain / T.WALK_YDS, plan.seconds, 1e-6)
    assert.same({ 4, 1 }, plan.steps[1].via)
  end)

  it("orders the stops by the chain: a stop near in a straight line but over the ridge comes last", function()
    local s = player("Horde", 502, 50, 10, { 1, 2 })
    use(nil)
    local today = ns.Journey.plan(db, s, {})
    assert.same({ { 1 }, { 2 } }, { today.steps[1].quests, today.steps[2].quests })

    use(passes())
    local plan = ns.Journey.plan(db, s, {})
    assert.same({ { 2 }, { 1 } }, { plan.steps[1].quests, plan.steps[2].quests })
    -- the walk to Bo stays in the Highlands: no crossing; then over the passes to Ada
    assert.is_nil(plan.steps[1].via)
    assert.same({ 4, 1 }, plan.steps[2].via)
    assert.near(plan.seconds, sumSeconds(plan), 1e-6)
  end)

  -- The owner's case (2026-12-05): Hammerfall is nearer Gilveradin in a straight line, but no
  -- walk crosses the mountains; the road leads in from Tarren Mill.
  it("flies to the pass's side rather than to the flight point nearest in a straight line", function()
    local s = player("Horde", 504, 50, 50, { 77 })
    use(nil)
    local today = ns.Journey.plan(db, s, { flights = flights })
    assert.same({ "flight", "turnin" }, kinds(today.steps))
    assert.equal("Hammer", today.steps[1].label)

    use(passes())
    local plan = ns.Journey.plan(db, s, { flights = flights })
    assert.same({ "flight", "turnin" }, kinds(plan.steps))
    local f, t = plan.steps[1], plan.steps[2]
    assert.same({ "Start", "Mill", 501 }, { f.departure, f.label, f.to })
    assert.is_nil(f.via)
    -- from where the flight lands, over the road into the Hinter
    assert.same({ 1 }, t.via)
    local walk = yards({ 501, 75, 15 }, { 501, 100, 10 }) + yards({ 501, 100, 10 }, { 503, 50, 80 })
    assert.near(walk / T.WALK_YDS, t.seconds, 1e-6)
    assert.near(plan.seconds, sumSeconds(plan), 1e-6)
  end)

  -- 1.3.0 reach flags (the real Engine/Passes.lua): a crossing without the tail flag (its landing
  -- never leads to the zone's ground) ends no walk, in the transit rows too: the same plan as with
  -- that crossing leading elsewhere.
  it("ends no walk through a crossing without the tail flag, in the transit rows too", function()
    local Real = ns.Passes
    local s = player("Horde", 504, 50, 50, { 77 })
    local flagged = passData()
    flagged.crossings[1][8] = 1 -- the road into the Hinter: a start, but no end
    use(Real.load(flagged))
    local plan = assert(ns.Journey.plan(db, s, { flights = flights }))
    local elsewhere = passData()
    elsewhere.crossings[1][2] = 504 -- the road leads to the Lowlands instead
    use(Real.load(elsewhere))
    local other = assert(ns.Journey.plan(db, s, { flights = flights }))
    assert.same(kinds(other.steps), kinds(plan.steps))
    assert.near(other.seconds, plan.seconds, 1e-6)
    assert.equal("Hammer", plan.steps[1].label) -- no chain into the Hinter: straight, as today
    assert.is_nil(plan.steps[2].via)
  end)

  it("keeps one-way crossings one way", function()
    use(passes(ledge))
    -- down the ledge from the Hinter into the Highlands
    local down = ns.Journey.plan(db, player("Horde", 503, 50, 90, { 3 }), {})
    assert.same({ 5 }, down.steps[1].via)
    local drop = yards({ 503, 50, 90 }, { 503, 50, 100 }) + yards({ 503, 50, 100 }, { 502, 50, 50 })
    assert.near(drop / T.WALK_YDS, down.seconds, 1e-6)
    -- never up it: round by the Hills
    local up = ns.Journey.plan(db, player("Horde", 502, 50, 50, { 1 }), {})
    assert.same({ 4, 1 }, up.steps[1].via)
    local round = yards({ 502, 50, 50 }, { 502, 0, 75 }) + 7500 + yards({ 501, 100, 10 }, { 503, 50, 90 })
    assert.near(round / T.WALK_YDS, up.seconds, 1e-6)
  end)

  it("walks straight, as today, without the passes, without their data, or with no chain between the zones", function()
    local s = player("Horde", 502, 50, 10, { 1, 2 })
    use(nil)
    local today = ns.Journey.plan(db, s, {})
    ns.Passes = nil
    assert.same(today, ns.Journey.plan(db, s, {}))
    -- both zones have passes, but no chain joins them: nothing leads into the Hinter, and out of
    -- it no walk goes on through the Hills
    use(loadPasses({ format = 1, walks = {}, crossings = {
      crossing(503, 501, 0, 20, 0.30, 0.24), crossing(502, 501, 0, 75, 0.30, 0.55),
      crossing(501, 502, 100, 87.5, 0.30, 0.55),
    } }))
    assert.same(today, ns.Journey.plan(db, s, {}))
    -- a zone with no crossing at all (the Lowlands): straight from it
    use(nil)
    local fromLow = ns.Journey.plan(db, player("Horde", 504, 50, 10, { 1 }), {})
    use(passes())
    assert.same(fromLow, ns.Journey.plan(db, player("Horde", 504, 50, 10, { 1 }), {}))
  end)

  it("swims between landmasses as today", function()
    load(function(data) data.zones[503].landmass = 2 end)
    local s = player("Horde", 502, 50, 20, { 1 })
    use(nil)
    local today = ns.Journey.plan(db, s, {})
    assert.same({ "swim", "turnin" }, kinds(today.steps))
    use(passes())
    assert.same(today, ns.Journey.plan(db, s, {}))
  end)

  it("gives a ride step the walk before it: Journey.legs' steps too", function()
    use(passes())
    local s = player("Horde", 502, 50, 50, { 4 })
    local plan = ns.Journey.plan(db, s, {})
    assert.same({ "boat", "turnin" }, kinds(plan.steps))
    local boat = plan.steps[1]
    assert.same({ 4 }, boat.via)
    local walk = yards({ 502, 50, 50 }, { 502, 0, 75 }) + yards({ 502, 0, 75 }, { 501, 10, 50 })
    assert.near(walk / T.WALK_YDS + T.LINK_S.boat, boat.seconds, 1e-6)
    assert.is_nil(plan.steps[2].via)
    local legs, seconds = ns.Journey.legs(db, s, s, { 601, 50, 50 })
    assert.same({ boat }, legs)
    assert.near(plan.seconds, seconds, 1e-6)
  end)

  it("Journey.walkVia: the walk Journey prices between two points, and its crossings", function()
    use(passes())
    local s = player("Horde", 502, 50, 20)
    local from, to = { 502, 50, 20 }, { mapID = 503, x = 50, y = 90 }
    local yd, via = ns.Journey.walkVia(db, from, to)
    assert.same({ 4, 1 }, via)
    -- Journey.legs walks it: no ride, the same yards
    local legs, seconds = ns.Journey.legs(db, s, from, to)
    assert.same({}, legs)
    assert.near(yd / T.WALK_YDS, seconds, 1e-6)
    -- after the last ride: the owner's flight to Mill, then the walk Journey.legs counts
    local start = player("Horde", 504, 50, 50)
    legs, seconds = ns.Journey.legs(db, start, start, { 503, 50, 80 }, { flights = flights })
    assert.same({ "flight" }, kinds(legs))
    yd, via = ns.Journey.walkVia(db, legs[1].arrive, { 503, 50, 80 })
    assert.same({ 1 }, via)
    assert.near(seconds - legs[1].seconds, yd / T.WALK_YDS, 1e-6)
    -- within one zone: straight, no crossing
    yd, via = ns.Journey.walkVia(db, { 502, 50, 20 }, { 502, 50, 90 })
    assert.near(yards({ 502, 50, 20 }, { 502, 50, 90 }), yd, 1e-6)
    assert.is_nil(via)
    -- no leg on foot across continents, nor from a point the data does not know
    assert.is_nil(ns.Journey.walkVia(db, { 502, 50, 20 }, { 601, 50, 50 }))
    assert.is_nil(ns.Journey.walkVia(db, { 999999, 50, 20 }, { 502, 50, 50 }))
    -- without the passes: straight
    ns.Passes = nil
    yd, via = ns.Journey.walkVia(db, from, to)
    assert.near(yards(from, to), yd, 1e-6)
    assert.is_nil(via)
  end)

  it("builds the transit part again when the passes change", function()
    local s = player("Horde", 504, 50, 50, { 77 })
    local P = passes()
    use(P)
    assert.equal("Mill", ns.Journey.plan(db, s, { flights = flights }).steps[1].label)
    use(nil)
    assert.equal("Hammer", ns.Journey.plan(db, s, { flights = flights }).steps[1].label)
    use(P)
    assert.equal("Mill", ns.Journey.plan(db, s, { flights = flights }).steps[1].label)
  end)

  it("searches the passes once per node it walks from", function()
    local P = passes()
    use(P)
    local s = player("Horde", 502, 50, 10, { 1, 2, 5, 77 })
    ns.Journey.plan(db, s, { flights = flights })
    -- the second plan reuses the transit part: at most a search from each point (4 stops and the
    -- player) and each transit node (2 boat ends, 3 flight points), and one per walk across
    -- zones in the plan's steps
    P.searches = 0
    local plan = ns.Journey.plan(db, s, { flights = flights })
    local across = 0
    for _, step in ipairs(plan.steps) do
      if step.via then across = across + 1 end
    end
    assert.is_true(P.searches <= 5 + 5 + across, tostring(P.searches))
  end)

  -- The oracle: every node (the player, the stops, the boat's ends, the flight points) with
  -- every edge between them (a walk from any node to any other on one continent, through the
  -- passes as Contract J prices it; the boat; a flight between any two flight points), solved by
  -- Floyd-Warshall through the transit nodes only (the planner walks through no stop). Each leg
  -- of the plan costs that leg's shortest path; with the one-way ledge, walks are not symmetric.
  it("costs each leg its shortest path in the full graph (Floyd-Warshall oracle)", function()
    local P = passes(ledge)
    use(P)
    local s = player("Horde", 503, 50, 90, { 77, 2, 3, 4, 5 })
    local pts, transit, edges = { { 503, 50, 90 } }, {}, {}
    local function add(p) pts[#pts + 1] = p; return #pts end
    for _, id in ipairs({ 77, 2, 3, 4, 5 }) do
      local t = db:quest(id).turnIn
      add({ t.mapID, t.x, t.y })
    end
    local dock, arrive = add({ 501, 10, 50 }), add({ 601, 50, 50 })
    transit[dock], transit[arrive] = true, true
    edges[#edges + 1] = { dock, arrive, T.LINK_S.boat }
    edges[#edges + 1] = { arrive, dock, T.LINK_S.boat }
    local fps = {}
    for _, f in ipairs(flights) do
      local i = add({ f.mapID, f.x, f.y })
      fps[#fps + 1], transit[i] = i, true
    end
    local function walk(a, b)
      local yd = yards(a, b)
      if not yd then return INF end
      if a[1] ~= b[1] and P:has(a[1]) and P:has(b[1]) then
        local d = P:search(a[1], function(c) return yards(a, { P.from[c], P.x[c], P.y[c] }) end)
        local chain = P:finish(d, b[1], function(c) return yards({ P.from[c], P.x[c], P.y[c] }, b) end)
        if chain then yd = chain end
      end
      return yd / T.WALK_YDS
    end
    local n, D = #pts, {}
    for i = 1, n do
      D[i] = {}
      for j = 1, n do D[i][j] = i == j and 0 or walk(pts[i], pts[j]) end
    end
    for _, e in ipairs(edges) do D[e[1]][e[2]] = math.min(D[e[1]][e[2]], e[3]) end
    for _, i in ipairs(fps) do
      for _, j in ipairs(fps) do
        local yd, same = yards(pts[i], pts[j])
        if i ~= j and same then
          D[i][j] = math.min(D[i][j], yd * T.FLIGHT_DETOUR / T.FLIGHT_YDS + T.FLIGHT_OVERHEAD_S)
        end
      end
    end
    for k = 1, n do
      if transit[k] then
        for i = 1, n do
          for j = 1, n do
            if D[i][k] + D[k][j] < D[i][j] then D[i][j] = D[i][k] + D[k][j] end
          end
        end
      end
    end
    local function index(mapID, x, y)
      for i, p in ipairs(pts) do
        if p[1] == mapID and p[2] == x and p[3] == y and not transit[i] then return i end
      end
    end
    local plan = ns.Journey.plan(db, s, { flights = flights })
    local from, leg, legs = 1, 0, 0
    for _, step in ipairs(plan.steps) do
      leg = leg + step.seconds
      if step.kind == "turnin" then
        local to = index(step.mapID, step.x, step.y)
        assert.near(D[from][to], leg, 1e-6)
        from, leg, legs = to, 0, legs + 1
      end
    end
    assert.equals(5, legs)
  end)
end)
