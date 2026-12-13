-- 1.14.0 (the owner, 2026-12-13: "zelim bas ici sad questati u silithus recimo ili winterspring.
-- kako pokrenem guide za winterspring onda ... i naravno moralo bi biti onda i negdje button
-- continue recommended leveling guide"): the page of all zones and dungeons, "Guide me here" and
-- "Recommended guide".
local ui = require("spec.helpers.ui")

describe("the player's own way", function()
  local ns, env, fake

  local function load(state)
    ns, env, fake = ui.load({ state = state or "S18" })
    fake.flush()
  end

  -- The shown row of the page of all zones and dungeons for zone mapID or dungeon key.
  local function row(kind, id)
    for _, box in ipairs(fake.scrollBoxes) do
      for _, r in ipairs(box.rows or {}) do
        local e = r.element
        if e.kind == kind and e.row and (e.row.mapID == id or e.row.key == id) and fake.visible(r.frame) then
          return r.frame
        end
      end
    end
  end

  -- A zone of the browse model with quests for the character that the route is not in.
  local function otherZone()
    local last = ns.Advisor.last
    local m = ns.UI.BrowseView.model(ns.Advisor.db, last.state, last.rec)
    local routeZone = ns.Plan.route.zone
    for _, z in ipairs(m.zones) do
      if z.quests >= 3 and z.mapID ~= routeZone and z.mapID ~= last.state.mapID then return z end
    end
  end

  it("All zones and dungeons lists every zone and dungeon of the character's side, lowest first", function()
    load()
    local last = ns.Advisor.last
    local m = ns.UI.BrowseView.model(ns.Advisor.db, last.state, last.rec)
    -- the spec data: three zones and two dungeons of the Alliance
    assert.same({ "Darkshore", "Loch Modan", "Ashenvale" }, { m.zones[1].name, m.zones[2].name, m.zones[3].name })
    assert.same({ "10–20", 6, "6 quests for you now" }, { m.zones[1].levels, m.zones[1].quests, m.zones[1].sub })
    assert.same({ "WC", "BFD" }, { m.dungeons[1].key, m.dungeons[2].key })
    assert.same({ "1 quest to do", "No quests for you now" }, { m.dungeons[1].sub, m.dungeons[2].sub })
    for i = 2, #m.zones do assert.is_true(m.zones[i - 1].min <= m.zones[i].min) end
    local withQuests = 0
    for _, z in ipairs(m.zones) do
      assert.is_string(z.name)
      assert.matches("^%d+–%d+$", z.levels)
      if z.quests > 0 then withQuests = withQuests + 1 end
    end
    assert.is_true(withQuests >= 2)
    -- the main page's button opens the page; a row opens the zone's or the dungeon's page
    ns.UI.open()
    fake.flush()
    assert.truthy(fake.visible(fake.text("All zones and dungeons")))
    assert.is_nil(fake.text("Leveling Guide")) -- now a cog
    fake.click(fake.text("All zones and dungeons"))
    assert.equal("browse", ns.UI.current().kind)
    local zoneRow = row("zone", m.zones[1].mapID)
    assert.is_table(zoneRow)
    assert.equal("Darkshore", zoneRow.laBrowse.name:GetText())
    assert.equal("10–20", zoneRow.laBrowse.levels:GetText())
    assert.equal("6 quests for you now", zoneRow.laBrowse.sub:GetText())
    fake.click(zoneRow)
    assert.same({ "zone", m.zones[1].mapID }, { ns.UI.current().kind, ns.UI.current().mapID })
    ns.UI.back()
    fake.click(row("dungeon", m.dungeons[1].key))
    assert.same({ "dungeon", m.dungeons[1].key }, { ns.UI.current().kind, ns.UI.current().key })
    assert.same({}, env.errors)
  end)

  it("Guide me here leads to the chosen zone; Recommended guide gives the choice back", function()
    load()
    local z = otherZone()
    assert.is_table(z)
    local before = ns.Plan.route.zone
    ns.UI.show({ kind = "zone", mapID = z.mapID })
    assert.is_nil(fake.text("Recommended guide") and fake.visible(fake.text("Recommended guide")) or nil)
    fake.click(fake.text("Guide me here"))
    fake.flush()
    assert.equal(z.mapID, ns.Advisor.ownZone())
    assert.equal(z.mapID, ns.chardb.ownZone)
    assert.equal(z.mapID, ns.Plan.route.zone)
    assert.is_true(ns.UI.Guide.enabled())
    assert.equal(z.mapID, ns.UI.Guide.target().mapID == z.mapID and z.mapID or ns.Advisor.routePlan().mapID)
    -- the route stays there through new results, and "Recalculate route" keeps it
    ns.Advisor.compute()
    fake.flush()
    assert.equal(z.mapID, ns.Plan.route.zone)
    ns.UI.Guide.bestRoute()
    fake.flush()
    assert.equal(z.mapID, ns.Plan.route.zone)
    assert.equal(z.mapID, ns.Advisor.ownZone())
    -- the zone's page, the main page and the page of all zones offer the way back
    local label, title = ns.UI.Guide.ownEntry()
    assert.same({ "Recommended guide", "Continue the recommended leveling guide" }, { label, title })
    assert.truthy(fake.visible(fake.text("Recommended guide")))
    ns.UI.show({ kind = "main" })
    assert.truthy(fake.visible(fake.text("Recommended guide")))
    fake.click(fake.text("Recommended guide"))
    fake.flush()
    assert.is_nil(ns.Advisor.ownZone())
    assert.equal(before, ns.Plan.route.zone)
    assert.is_nil(ns.UI.Guide.ownEntry())
    assert.same({}, env.errors)
  end)

  it("the optimised route waits while a zone is chosen", function()
    load()
    ns.Settings.set("fixedGuide", true)
    ns.Advisor.compute()
    fake.flush()
    local z = otherZone()
    assert.is_table(z)
    ns.UI.Guide.chooseZone(z.mapID)
    fake.flush()
    assert.is_nil(ns.Advisor.last.state.guided)
    assert.equal(z.mapID, ns.Plan.route.zone)
    ns.UI.Guide.chooseZone(nil)
    fake.flush()
    ns.Advisor.compute()
    assert.same({}, env.errors)
  end)

  it("a chosen zone with nothing to do is given up at once, and chat says so", function()
    load("S22")
    local last = ns.Advisor.last
    local m = ns.UI.BrowseView.model(ns.Advisor.db, last.state, last.rec)
    local empty
    for _, z in ipairs(m.zones) do
      if z.quests == 0 and z.mapID ~= last.state.mapID then empty = z end
    end
    assert.is_table(empty)
    local said = {}
    local say = ns.Util.say
    ns.Util.say = function(text) said[#said + 1] = text end
    ns.Advisor.chooseZone(empty.mapID)
    fake.flush()
    ns.Util.say = say
    assert.is_nil(ns.Advisor.ownZone())
    assert.equal(empty.name .. " has nothing for you to do right now. The guide chooses your zone.", said[1])
    assert.same({}, env.errors)
  end)
end)

-- On the shipped data: the owner's case. A level 52 Orc Warrior in Gadgetzan who has done every
-- Horde quest up to level 48 chooses Winterspring. Skipped without the data.
local H = require("spec.helpers.engine")

;(H.haveData() and describe or pending)("the player's own way, on the shipped data", function()
  local TANARIS, WINTERSPRING = 1446, 1452

  local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
  end

  it("a level 52 in Tanaris chooses Winterspring: the guide leads there and stays, until Recommended guide", function()
    local ns, env, fake = ui.load({ noData = true, state = false })
    H.loadData(ns)
    local db = ns.DB.new(ns.Data)
    local A, Guide = ns.Advisor, ns.UI.Guide
    A.db = db
    local done = {}
    local function complete(id, depth)
      if done[id] or depth > 30 then return end
      done[id] = true
      local q = db:quest(id)
      if not q then return end
      for _, p in ipairs(q.prereq.all) do complete(p, depth + 1) end
      if q.prereq.any[1] then complete(q.prereq.any[1], depth + 1) end
    end
    local allows = ns.Eligibility.maskAllows
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      if (q.faction == 2 or q.faction == 3) and allows(q.raceMask, 2) and allows(q.classMask, 1)
          and not q.repeatable and q.level and q.level <= 48 then
        complete(id, 0)
      end
    end
    local state = { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 52, xp = 0,
      xpMax = 1, mapID = TANARIS, x = 51, y = 28, completed = done, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true } }
    ns.Adapter.snapshot = function() return copy(state) end
    A.compute()
    fake.flush()
    local before = A.routePlan().mapID
    assert.is_not.equal(WINTERSPRING, before)
    -- the page of all zones counts Winterspring's quests for a 52
    local m = ns.UI.BrowseView.model(db, A.last.state, A.last.rec)
    local row
    for _, z in ipairs(m.zones) do
      if z.mapID == WINTERSPRING then row = z end
    end
    assert.is_true(row.quests >= 3)
    assert.is_true(#m.zones >= 30)
    assert.is_true(#m.dungeons >= 15)

    Guide.chooseZone(WINTERSPRING)
    fake.flush()
    assert.equal(WINTERSPRING, A.ownZone())
    local plan = A.routePlan()
    assert.equal(WINTERSPRING, plan.mapID)
    -- no flight point known and the same continent: no ride, the waypoint is the zone's first step
    assert.is_true(#plan.steps > 0)
    assert.equal(WINTERSPRING, Guide.target().mapID)
    for _ = 1, 3 do
      A.compute()
      fake.flush()
      assert.equal(WINTERSPRING, A.routePlan().mapID)
    end
    assert.equal(WINTERSPRING, A.ownZone())

    Guide.chooseZone(nil)
    fake.flush()
    assert.is_nil(A.ownZone())
    assert.equal(before, A.routePlan().mapID)
    assert.same({}, env.errors)
  end)
end)
