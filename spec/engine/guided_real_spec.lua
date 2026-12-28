-- Engine/Guided.lua (1.9.0, the owner 2026-12-11: an optimised leveling guide per race and class
-- that "fakat tocno zna svaki korak", dungeon quests and their chains included) on the shipped
-- data: the chain per race and class, the place worked out from the character, the stops, the
-- dungeon run, and the zone and route the engine gives while it leads.
local H = require("spec.helpers.engine")

if not H.haveData() then
  describe("Guided (real data)", function() pending("the generated data is not built", function() end) end)
  return
end

describe("Guided (real data)", function()
  local ns, db
  local RACES = { { "Alliance", 1 }, { "Alliance", 4 }, { "Alliance", 8 }, { "Alliance", 64 }, { "Alliance", 2 ^ 32 },
    { "Horde", 2 }, { "Horde", 16 }, { "Horde", 32 }, { "Horde", 128 }, { "Horde", 2 ^ 33 } }

  local function state(over)
    local s = { faction = "Horde", raceMask = 16, classFile = "MAGE", classMask = 128, level = 1, mapID = 1420,
      x = 30.2, y = 71.7, completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = false, dungeons = false, fixedGuide = true }, guided = { done = {} } }
    for k, v in pairs(over or {}) do s[k] = v end
    return s
  end

  -- plays the guide forward as tools/guided-sim.lua does until stop(res) is true -> res, state
  local function playUntil(s, stop, rounds)
    for _ = 1, rounds or 400 do
      local now = {}
      for k, v in pairs(s) do now[k] = v end
      s = now
      local res = ns.Guided.scan(db, s)
      if not res or stop(res, s) then return res, s end
      s.guided.part = res.part.name
      for k in pairs(res.passed) do s.guided.done[k] = true end
      local sp = res.special
      if sp and sp.kind == "l" then
        s.level = sp.level
      elseif sp then
        s.guided.done[sp.key] = true
      end
      for _, a in ipairs(res.actions) do
        if a[2] == "pickup" then s.log[a[1]] = {}
        elseif a[2] == "objective" then s.log[a[1]] = { complete = true }
        else s.log[a[1]] = nil; s.completed[a[1]] = true end
        s.mapID, s.x, s.y = a.mapID, a.x, a.y
      end
    end
    return nil, s
  end

  setup(function()
    ns = H.load()
    db = ns.DB.new(H.loadData({}).Data)
  end)

  it("has a chain from level 1 to the last levels for every race", function()
    for _, r in ipairs(RACES) do
      local chain = ns.Guided.chain(db, state({ faction = r[1], raceMask = r[2] }))
      assert.is_true(#chain > 20, r[1] .. " " .. r[2])
      assert.equals(1, chain[1].lo)
      assert.is_true(chain[#chain].hi >= 58, chain[#chain].name)
      for _, g in ipairs(chain) do assert.equals(r[1], g.faction) end
    end
  end)

  it("puts a class's quest guides into the chain, and no other class's", function()
    local function sides(class)
      local names = {}
      for _, g in ipairs(ns.Guided.chain(db, state({ classFile = class }))) do
        if g.side then names[#names + 1] = g.class end
      end
      return names
    end
    local warlock = sides("WARLOCK")
    assert.is_true(#warlock >= 2)
    for _, class in ipairs(warlock) do assert.equals("WARLOCK", class) end
    assert.same({}, sides("MAGE"))
  end)

  it("starts a new Undead with the first quest of Deathknell, as route steps", function()
    local s = state()
    local res = ns.Guided.scan(db, s)
    assert.equals("Undead 1-6 Deathknell", res.part.name)
    assert.equals(1420, res.mapID)
    assert.same({ 363, "pickup" }, { res.actions[1][1], res.actions[1][2] })
    local step = res.steps[1]
    assert.equals(1420, step.mapID)
    assert.same({ 363, "pickup" }, { step.actions[1][1], step.actions[1][2] })
    assert.is_number(step.x)
    assert.is_number(step.counts.pickup)
  end)

  it("works its place out from the character: a quest in the log is done and handed in next", function()
    local res = ns.Guided.scan(db, state({ log = { [363] = { complete = true } } }))
    local kinds = {}
    for _, a in ipairs(res.actions) do
      if a[1] == 363 then kinds[#kinds + 1] = a[2] end
    end
    assert.same({ "turnin" }, kinds)
  end)

  it("starts a character who turns it on later at the part for their level", function()
    local res = ns.Guided.scan(db, state({ level = 30, mapID = 1413, x = 50, y = 50 }))
    assert.is_true(res.part.hi >= 30)
    assert.is_true(res.part.lo <= 30)
  end)

  it("goes on from the kept part, never back", function()
    local res = ns.Guided.scan(db, state({ level = 30, guided = { done = {}, part = "Horde 14-21 The Barrens" } }))
    assert.equals("Horde 14-21 The Barrens", res.part.name)
  end)

  it("names the level the next steps need", function()
    local res, s = playUntil(state(), function(r) return r.special and r.special.kind == "l" end)
    assert.is_table(res)
    assert.is_true(res.special.level > s.level)
    assert.equals(0, #res.actions)
  end)

  it("leaves out a quest that asks for a level above its own part's top (1.15.0)", function()
    -- "Hol'anyee's Big Book of Big Lizards" (92020) is given at 55; the route takes it in the
    -- Un'Goro part for 50-52: no level is waited for there because of it
    local q = db:quest(92020)
    if not (q and q.requiredLevel == 55) then pending("92020 is no longer given at 55"); return end
    for _, side in ipairs({ { "Alliance", 1 }, { "Horde", 2 } }) do
      for _, g in ipairs(db.data.guides.list) do
        if g.faction == side[1] and not g.side and (g.hi or 0) < 55 and (g.steps or ""):find("a\t92020\t", 1, true) then
          local res = ns.Guided.scan(db, state({ faction = side[1], raceMask = side[2], level = g.hi, guided = { done = {}, part = g.name } }))
          assert.is_truthy(res, g.name)
          assert.is_true(not (res.special and res.special.kind == "l" and res.special.level > g.hi), g.name)
          for _, a in ipairs(res.actions or {}) do assert.are_not.equal(92020, a[1]) end
        end
      end
    end
  end)

  it("stops at a flight master or an inn on the character's map, and passes one over elsewhere", function()
    local res, s = playUntil(state(), function(r) return r.special and r.special.kind ~= "l" end)
    assert.is_table(res)
    assert.is_true(res.special.kind == "f" or res.special.kind == "h")
    assert.is_number(res.special.x)
    assert.is_string(res.special.text)
    -- visited: the guide goes on
    s.guided.done[res.special.key] = true
    local after = ns.Guided.scan(db, state({ level = s.level, completed = s.completed, log = s.log, mapID = s.mapID,
      x = s.x, y = s.y, guided = s.guided }))
    assert.is_true(after.special == nil or after.special.key ~= res.special.key)
  end)

  it("leads every race and class to level 58 or more without a dead end", function()
    for _, r in ipairs(RACES) do
      local s = state({ faction = r[1], raceMask = r[2], classFile = "WARRIOR", classMask = 1 })
      local res, last = playUntil(s, function(x) return x.finished or (#x.actions == 0 and not x.special) end, 3000)
      assert.is_table(res, r[1] .. " " .. r[2])
      assert.is_true(res.finished, (res.part and res.part.name or "?") .. " for " .. r[1] .. " " .. r[2])
      assert.is_true(last.guided.part ~= nil)
    end
  end)

  -- plays the guide with its dungeon runs, as tools/guided-sim.lua -d does: the quests an entrance
  -- names are finished there. -> the runs in order, { key, entered, pickups = {id}, handed = {id} }
  local function playDungeons(s, rounds)
    local runs, cur = {}, nil
    for _ = 1, rounds do
      local now = {}
      for k, v in pairs(s) do now[k] = v end
      s = now
      local res = ns.Guided.scan(db, s)
      if not res or res.finished then break end
      s.guided.dungeons = s.guided.dungeons or {}
      for _, k in ipairs(res.dungeonsEnded or {}) do s.guided.dungeons[k] = true end
      s.guided.dungeon, s.guided.part = res.dungeon, res.part.name
      for k in pairs(res.passed) do s.guided.done[k] = true end
      if cur and cur.key ~= res.dungeon then cur = nil end
      if res.dungeon and not cur then
        cur = { key = res.dungeon, pickups = {}, handed = {} }
        runs[#runs + 1] = cur
      end
      local sp = res.special
      if sp and sp.kind == "l" then
        s.level = sp.level
      elseif sp and sp.kind == "d" then
        cur.entered = true
        for _, id in ipairs(sp.quests) do
          local q = db:quest(id)
          local t = q.turnIn or q.giver
          if t and t.mapID then s.log[id] = { complete = true } else s.log[id] = nil; s.completed[id] = true end
        end
        s.mapID, s.x, s.y = sp.mapID, sp.x, sp.y
      elseif sp then
        s.guided.done[sp.key] = true
      end
      for _, a in ipairs(res.actions) do
        if a[2] == "pickup" then
          s.log[a[1]] = {}
          if cur then cur.pickups[#cur.pickups + 1] = a[1] end
        elseif a[2] == "objective" then
          s.log[a[1]] = { complete = true }
        else
          s.log[a[1]] = nil
          s.completed[a[1]] = true
          if cur then cur.handed[#cur.handed + 1] = a[1] end
        end
        s.mapID, s.x, s.y = a.mapID, a.x, a.y
      end
    end
    return runs, s
  end

  local function has(list, v)
    for _, x in ipairs(list) do
      if x == v then return true end
    end
    return false
  end

  it("turns to a dungeon: its quests, the entrance with what to do inside, the hand-ins", function()
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 20, mapID = 1413,
      x = 52, y = 30, settings = { elite = true, dungeons = true, fixedGuide = true } })
    local res = ns.Guided.scan(db, s)
    assert.equals("WC", res.dungeon)
    assert.equals("pickup", res.actions[1][2])
    -- run or skipped: another dungeon or the chain goes on
    local on = ns.Guided.scan(db, state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 20,
      mapID = 1413, x = 52, y = 30, settings = s.settings, guided = { done = {}, dungeons = { WC = true } } }))
    assert.is_true(on.dungeon ~= "WC")
  end)

  it("runs every dungeon it turns to up to the entrance and hands its quests in, for both sides", function()
    for _, who in ipairs({ { "Horde", 2, 1411, 43.3, 68.5 }, { "Alliance", 1, 1429, 48.2, 42.9 } }) do
      local runs = playDungeons(state({ faction = who[1], raceMask = who[2], classFile = "WARRIOR", classMask = 1,
        mapID = who[3], x = who[4], y = who[5], settings = { elite = true, dungeons = true, fixedGuide = true } }), 6000)
      assert.is_true(#runs >= 12, who[1] .. ": " .. #runs .. " runs")
      local keys = {}
      for _, r in ipairs(runs) do
        keys[r.key] = true
        assert.is_true(r.entered, who[1] .. " never reached the entrance of " .. r.key)
        assert.is_true(#r.handed > 0, who[1] .. " handed nothing in for " .. r.key)
      end
      for _, key in ipairs({ "BFD", "U", "Z", "M", "BD" }) do
        assert.is_true(keys[key], who[1] .. " never ran " .. key)
      end
      -- 1.10.0: a dungeon whose quests pay too little is not worth leaving the route for, and
      -- nothing comes after Blackrock Depths
      for _, key in ipairs({ "SML", "KS", "DME", "LBS", "S", "S2", "UBS" }) do
        assert.is_nil(keys[key], who[1] .. " left the route for " .. key)
      end
    end
  end)

  it("lists the dungeons with the ones the route runs, and follows the character's own choice (1.10.0)", function()
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 20, mapID = 1413,
      x = 52, y = 30, settings = { elite = true, dungeons = true, fixedGuide = true } })
    local function byKey(pick, settings)
      s.settings = settings or s.settings
      local out = {}
      for _, d in ipairs(ns.Guided.dungeonList(db, s, pick)) do out[d.key] = d end
      return out
    end
    local list = byKey()
    assert.is_true(list.WC.on)   -- eight quests, about a level
    assert.is_true(list.BD.on)
    assert.is_false(list.S.on)   -- Scholomance: a sixth of a level
    assert.is_false(list.SML.on)
    assert.is_nil(list.THOT)     -- the Alliance's
    local picked = byKey({ WC = false, S = true })
    assert.is_false(picked.WC.on)
    assert.is_true(picked.S.on)
    assert.is_false(picked.WC.pick)
    assert.is_true(byKey(nil, { elite = true, dungeons = true, fixedGuide = true, routeAllDungeons = true }).S.on)
    -- the route leaves a dungeon switched off alone
    local off = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 20, mapID = 1413,
      x = 52, y = 30, settings = { elite = true, dungeons = true, fixedGuide = true },
      guided = { done = {}, dungeons = {}, pick = { WC = false } } })
    assert.is_true(ns.Guided.scan(db, off).dungeon ~= "WC")
  end)

  it("a character ahead of the route does what is left of the parts behind it zone by zone (1.10.0)", function()
    local function hyjal(level)
      local res = ns.Guided.scan(db, state({ faction = "Horde", raceMask = 32, classFile = "WARRIOR", classMask = 1,
        level = level, mapID = 2482, x = 50, y = 50, settings = { elite = false, dungeons = false, fixedGuide = true },
        guided = { done = {}, dungeons = {}, part = "Horde 55-56 Mount Hyjal" } }))
      for _, a in ipairs(res.actions) do assert.equals(2482, a.mapID) end
      return #res.actions
    end
    -- at 55 the part's own steps; at 58 the Hyjal steps of the later parts behind the character too
    assert.is_true(hyjal(58) > hyjal(55), hyjal(58) .. " <= " .. hyjal(55))
  end)

  it("walks the chain that opens a dungeon quest: The Defias Brotherhood before the Deadmines", function()
    local runs = playDungeons(state({ faction = "Alliance", raceMask = 1, classFile = "WARRIOR", classMask = 1,
      mapID = 1429, x = 48.2, y = 42.9, settings = { elite = true, dungeons = true, fixedGuide = true } }), 2500)
    local d
    for _, r in ipairs(runs) do
      if r.key == "D" then d = r end
    end
    assert.is_table(d)
    -- the chain's first step (a talk quest, handed in straight away) and the dungeon quest at its end
    assert.is_true(has(d.handed, 65) or has(d.pickups, 166))
    assert.is_true(has(d.handed, 166))
  end)

  it("finishes a run the character outgrows: the dungeon quests in the log are still handed in", function()
    local res = ns.Guided.scan(db, state({ faction = "Horde", raceMask = 16, classFile = "WARRIOR", classMask = 1, level = 30,
      mapID = 1421, x = 44, y = 43, log = { [92401] = { complete = true } },
      settings = { elite = true, dungeons = true, fixedGuide = true }, guided = { done = {}, dungeon = "ROL" } }))
    assert.equals("ROL", res.dungeon)
    assert.equals(92401, res.actions[1][1])
    assert.equals("turnin", res.actions[1][2])
  end)

  it("steps aside at a level the next steps need: the live recommendation fills the gap", function()
    local res, s = playUntil(state(), function(r) return r.fill ~= nil end)
    assert.is_table(res)
    assert.is_true(res.fill > s.level)
    assert.is_nil(res.mapID)
    assert.is_false(ns.Guided.leads(db, s))
    local fill = ns.Guided.filling(db, s)
    assert.is_false(fill.closed)
    -- the candidates: none of the route's own quests is taken meanwhile
    for _, c in ipairs(ns.Candidates.build(db, s)) do
      if c.baseStatus == "eligible" then assert.is_nil(fill.skip[c.quest.id], c.quest.name) end
    end
    -- the zone's route is the live one, not the guide's
    local rec = ns.Engine.compute(db, s)
    assert.is_nil(rec.zones[1] and rec.zones[1].guided)
  end)

  it("finishes the other quests carried before it goes on, and takes no new one meanwhile", function()
    -- an Undead at level 12 with a quest of another zone's hub in the log, after a gap was filled
    local other
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      if not other and q.zone == 1421 and q.faction ~= 1 and not q.raceMask and not q.classMask and (q.requiredLevel or 0) <= 12
          and q.points and q.points[1] and not q.dungeonQuest then
        local own = false
        for _, g in ipairs(ns.Guided.chain(db, state())) do
          if (g.steps or ""):find("\t" .. id .. "\t", 1, true) or (g.steps or ""):find("+" .. id, 1, true) then own = true end
        end
        if not own then other = id end
      end
    end
    assert.is_number(other)
    local s = state({ level = 12, mapID = 1421, x = 43, y = 41, log = { [other] = { complete = false } },
      guided = { done = {}, filling = true } })
    local res = ns.Guided.scan(db, s)
    if not (res.special and res.special.kind == "l") and not res.dungeon then
      assert.is_true(res.closing)
      assert.is_true(ns.Guided.filling(db, s).closed)
      for _, c in ipairs(ns.Candidates.build(db, s)) do assert.is_true(c.baseStatus ~= "eligible", c.quest.name) end
    end
    -- without the kept mark the guide leads as ever
    local plain = ns.Guided.scan(db, state({ level = 12, mapID = 1421, x = 43, y = 41, log = { [other] = { complete = false } } }))
    assert.is_nil(plain.closing)
  end)

  -- a quest that is none of the chain's, no dungeon quest, handed in at a known place on mapID
  local function otherOn(chain, mapID)
    local own = {}
    for _, g in ipairs(chain) do
      for _, st in ipairs(ns.Guided.steps(g)) do
        for _, id in ipairs(st.ids or {}) do own[id] = true end
      end
    end
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local t = q.turnIn or q.giver
      if not own[id] and not q.dungeonQuest and type(t) == "table" and t.mapID == mapID and t.x and t.y then return id, own end
    end
  end

  it("hands a carried quest in with the zone's own steps, and finishes the zone before it leaves (1.11.0)", function()
    local chain = ns.Guided.chain(db, state())
    -- in the segment's zone: the hand-in goes with the segment
    local here = otherOn(chain, 1420)
    local res = ns.Guided.scan(db, state({ log = { [here] = { complete = true } } }))
    assert.is_nil(res.hold)
    local found = false
    for _, a in ipairs(res.actions) do
      assert.equals(1420, a.mapID)
      if a[1] == here then found = a[2] == "turnin" end
    end
    assert.is_true(found)
    -- standing elsewhere with something to hand in there: that first, then the route
    local away = otherOn(chain, 1413)
    local held = ns.Guided.scan(db, state({ mapID = 1413, x = 50, y = 50, log = { [away] = { complete = true } } }))
    assert.is_true(held.hold)
    assert.equals(1, #held.actions)
    assert.same({ away, "turnin" }, { held.actions[1][1], held.actions[1][2] })
    assert.equals("Undead 1-6 Deathknell", held.part.name)
    -- a carried quest whose place is in a third zone changes nothing
    local plain = ns.Guided.scan(db, state({ log = { [away] = { complete = true } } }))
    assert.is_nil(plain.hold)
    for _, a in ipairs(plain.actions) do assert.is_true(a[1] ~= away) end
  end)

  it("takes more of the zone with the route's steps: its own quests only, the log never full (1.11.0)", function()
    local extras = 0
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 1, mapID = 1411, x = 43, y = 68 })
    local _, own = otherOn(ns.Guided.chain(db, s), 1411)
    playUntil(s, function(res, now)
      local map = res.actions[1] and res.actions[1].mapID
      local carried = 0
      for _ in pairs(now.log) do carried = carried + 1 end
      assert.is_true(carried <= 35)
      for _, a in ipairs(res.actions) do
        if not own[a[1]] and a[2] == "pickup" and not res.dungeon then
          extras = extras + 1
          local q = db:quest(a[1])
          assert.equals(map, a.mapID)
          assert.is_true(ns.Candidates.oneMap(q), q.name)
          assert.is_false(ns.Candidates.skipped(db, q))
        end
      end
      return now.level >= 40
    end, 600)
    assert.is_true(extras > 0)
  end)

  it("shows the dungeons it will run among the parts ahead (1.11.0)", function()
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 20, mapID = 1413,
      settings = { elite = false, dungeons = true, fixedGuide = true } })
    local seen, parts = {}, 0
    for _, z in ipairs(ns.Guided.ahead(db, s, 200)) do
      if z.dungeon then
        assert.is_nil(seen[z.dungeon])
        seen[z.dungeon] = true
        assert.is_string(z.name)
        assert.is_number(z.level)
      else
        parts = parts + 1
      end
    end
    assert.is_true(seen.BFD and seen.Z and seen.BD)
    assert.is_nil(seen.KS)
    assert.is_true(parts > 20)
    -- none with the dungeons off, and at most n lines
    s.settings = { elite = false, dungeons = false, fixedGuide = true }
    for _, z in ipairs(ns.Guided.ahead(db, s, 200)) do assert.is_nil(z.dungeon) end
    assert.equals(5, #ns.Guided.ahead(db, s, 5))
  end)

  it("fills a gap where the character stands, then where the route goes on, then where there is enough (1.11.0)", function()
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 22, mapID = 1424, x = 60, y = 20,
      guided = { done = {}, part = "Horde 23-24 Stonetalon Mountains" } })
    local res = ns.Guided.scan(db, s)
    if res.fill then
      s.guided.filling = true
      local fill = ns.Guided.filling(db, s)
      assert.equals(1424, fill.here)
      local rec = ns.Engine.compute(db, s)
      for i, z in ipairs(rec.zones) do
        if z.mapID == 1424 then assert.equals(1, i) end
        if z.mapID ~= fill.here and z.mapID ~= fill.next then
          assert.is_true((z.questCount or 0) >= ns.Tuning.FILL_MIN_QUESTS, tostring(z.mapID))
        end
      end
    end
  end)

  it("knows the quests that start from an item: the item, where it drops and what drops it", function()
    local q = db:quest(2)
    assert.equals(3, q.giver.kind)
    assert.equals(16305, q.giver.id)
    assert.equals("Sharptalon's Claw", q.giver.name)
    assert.same({ "Sharptalon" }, q.giver.from)
    assert.equals(1440, q.giver.mapID)
    assert.is_false(ns.Candidates.skipped(db, q))
    -- a rare drop of a whole area is never recommended by the live guide
    assert.is_true(ns.Candidates.skipped(db, db:quest(351)))
  end)

  it("makes the engine rank its zone first and route its steps, only while the setting is on", function()
    local s = state()
    local rec = ns.Engine.compute(db, s)
    assert.equals(1420, rec.zones[1].mapID)
    assert.is_true(rec.zones[1].guided)
    local steps = ns.Engine.route(db, s, 1420, rec)
    assert.is_true(steps[1].guided)
    assert.same({}, ns.Engine.route(db, s, 1411, rec))
    local off = state({ settings = { elite = false, dungeons = false, fixedGuide = false } })
    local rec2 = ns.Engine.compute(db, off)
    assert.is_nil(rec2.zones[1].guided)
    assert.is_nil(ns.Guided.scan(db, off))
  end)

  -- 1.12.0 (the owner, 2026-12-13: no needless returns to a place): the optimizer orders the
  -- zone visit's steps; what is done there stays the route's.
  it("orders a zone visit's steps for the least travel, keeping its actions and the quest rules", function()
    local function key(a) return a[1] .. ":" .. a[2] .. ":" .. tostring(a[3]) end
    local checked, shorter, longer, totalBefore, totalAfter = 0, 0, 0, 0, 0
    local s = state({ faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, mapID = 1411, x = 43, y = 68 })
    playUntil(s, function(res, now)
      if res.mapID and #res.steps >= 4 and checked < 25 then
        checked = checked + 1
        local start = { mapID = now.mapID, x = now.x, y = now.y }
        local out = ns.Engine.route(db, now, res.mapID)
        -- the same actions
        local want, got = {}, {}
        for _, st in ipairs(res.steps) do for _, a in ipairs(st.actions) do want[#want + 1] = key(a) end end
        local seen = {}
        for _, st in ipairs(out) do
          for _, a in ipairs(st.actions) do
            got[#got + 1] = key(a)
            -- a pickup before the quest's objectives, those before its turn-in
            local id = a[1]
            seen[id] = seen[id] or {}
            if a[2] == "objective" then assert.is_nil(seen[id].turnin, "objective after turn-in " .. id) end
            if a[2] == "pickup" then
              assert.is_nil(seen[id].objective, "pickup after objective " .. id)
              assert.is_nil(seen[id].turnin, "pickup after turn-in " .. id)
            end
            seen[id][a[2]] = true
          end
        end
        table.sort(want); table.sort(got)
        assert.same(want, got)
        -- never longer than the written order (the route starts on the zone's map here or not)
        local from = now.mapID == res.mapID and start or nil
        local before = ns.RouteImprove.length(db, res.steps, from)
        local after = ns.RouteImprove.length(db, out, from)
        -- (the optimizer measures between quest hubs, so a few yards either way are not a change)
        totalBefore, totalAfter = totalBefore + before, totalAfter + after
        if after < before * 0.97 then shorter = shorter + 1 elseif after > before * 1.03 then longer = longer + 1 end
      end
      return checked >= 25
    end, 600)
    assert.equal(25, checked)
    assert.is_true(shorter >= 5, "shorter in " .. shorter .. " of 25")
    assert.equal(0, longer)
    assert.is_true(totalAfter < totalBefore * 0.95, totalAfter .. " of " .. totalBefore)
  end)
end)
