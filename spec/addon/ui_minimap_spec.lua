local ui = require("spec.helpers.ui")

describe("quest mini map", function()
  local ns, env, fake, db, state

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    ns, env, fake = ui.load(opts)
    db, state = ns.Advisor.db, ns.Advisor.last.state
  end

  local function model(id, patch)
    local q = db:quest(id)
    if patch then
      local copy = {}
      for k, v in pairs(q) do copy[k] = v end
      patch(copy)
      q = copy
    end
    return ns.UI.QuestInfo.miniMap(db, q, state), q
  end

  it("model: giver and turn-in merged, objective; no player position (0.3.0)", function()
    load()
    local m = model(4763)
    assert.same({ 1439, "Darkshore" }, { m.mapID, m.mapName })
    assert.same({ "giver", 37.4, 40.1, "Quest giver and turn-in: Sentinel Shaya" },
      { m.points[1].kind, m.points[1].x, m.points[1].y, m.points[1].label })
    assert.same({ "objective", 52.5, 33.4, "Objective" },
      { m.points[2].kind, m.points[2].x, m.points[2].y, m.points[2].label })
    assert.is_nil(m.player)
    assert.same({}, m.others)
  end)

  it("model: separate turn-in NPC, unknown giver NPC drops the name", function()
    load()
    local m = model(965)
    assert.same({ "giver", 39.1, 43.6, "Quest giver" }, { m.points[1].kind, m.points[1].x, m.points[1].y, m.points[1].label })
    assert.same({ "turnin", 55.0, 24.9, "Turn in: Gelkak Gyromast" },
      { m.points[2].kind, m.points[2].x, m.points[2].y, m.points[2].label })
  end)

  it("model: objectives on another map", function()
    load()
    local m = model(4763, function(q)
      q.giver = { kind = 1, id = 3649, mapID = 1439, x = 40, y = 40 }
      q.turnIn = q.giver
      q.points = { { mapID = 1440, x = 10, y = 10 }, { mapID = 1440, x = 12, y = 12 } }
    end)
    assert.equal(1439, m.mapID)
    assert.same({ { mapID = 1440, name = "Ashenvale", count = 2 } }, m.others)
    assert.equal(1, #m.points)
  end)

  it("model: the map with most points wins", function()
    load()
    local m = model(4763, function(q)
      q.points = { { mapID = 1440, x = 10, y = 10 }, { mapID = 1440, x = 12, y = 12 }, { mapID = 1440, x = 14, y = 14 } }
    end)
    assert.equal(1440, m.mapID)
    assert.same({ { mapID = 1439, name = "Darkshore", count = 2 } }, m.others)
    assert.is_nil(m.player)
  end)

  it("model: no coordinates gives no mini map; the detail page hides the section", function()
    load()
    assert.is_nil(model(4763, function(q) q.giver, q.turnIn, q.points = nil, nil, {} end))
    ns.UI.open()
    ns.Data.quests[4763] = ns.Data.quests[4763]
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local d = ns.UI.RouteView.detail
    assert.is_true(d.byName.map.height > 0)
    local orig = ns.UI.QuestInfo.miniMap
    ns.UI.QuestInfo.miniMap = function() return nil end
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4730 })
    ns.UI.QuestInfo.miniMap = orig
    assert.equal(0, d.byName.map.height)
    assert.is_false(d.byName.map.frame:IsShown())
    assert.same({}, env.errors)
  end)

  local function mapMarkers()
    local mm = ns.UI.RouteView.detail.parts.map
    return mm, mm.markers
  end

  it("renders the art and markers; hover and click", function()
    load({ art = "tiles" })
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local mm, markers = mapMarkers()
    local tiles = fake.findAll(function(w)
      return w.kind == "Texture" and w.texture and w.parent == mm.box.canvas and fake.visible(w)
    end)
    assert.equal(12, #tiles)
    local g = markers[1]
    assert.same({ "CENTER", mm.box, "TOPLEFT", 0.374 * 300, -0.401 * 200 },
      { g.points[1][1], g.points[1][2], g.points[1][3], g.points[1][4], g.points[1][5] })
    assert.is_true(fake.visible(g))
    -- the objective keeps its red dot; there is no blue player dot (0.3.0)
    local o = markers[2]
    assert.equal("objective", o.point.kind)
    assert.is_true(fake.visible(o))
    assert.is_true(o.dot:IsShown())
    assert.same({ 0.9, 0.25, 0.15 }, { o.dot.vertex[1], o.dot.vertex[2], o.dot.vertex[3] })
    assert.is_nil(mm.player)
    assert.is_nil(mm.playerDot)
    assert.same({}, fake.findAll(function(w)
      return w.kind == "Texture" and w.vertex and w.vertex[1] == 0.35 and w.vertex[2] == 0.7 and w.vertex[3] == 1.0
    end))
    fake.enter(g)
    assert.equal("Quest giver and turn-in: Sentinel Shaya (37.4, 40.1)", fake.tooltip.lines[1][1])
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    fake.click(g)
    assert.same({ { mapID = 1439, x = 37.4, y = 40.1 }, "Quest giver and turn-in: Sentinel Shaya", "giver" },
      { spy.calls[1][1], spy.calls[1][2], spy.calls[1][3] })
    assert.is_truthy(fake.visible(fake.text("Darkshore — click a marker for a waypoint")))
    assert.same({}, env.errors)
  end)

  it("a marker click passes its task", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local mm = ns.UI.RouteView.detail.parts.map
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    fake.click(mm.markers[1])
    assert.same({ actions = { { 4763, "pickup" } } }, spy.calls[1][4])
    local done = model(4763)
    done.complete = true
    mm:show(done)
    fake.click(mm.markers[1])
    assert.same({ actions = { { 4763, "turnin" } } }, spy.calls[2][4])
  end)

  -- Review M4: only a marker that is both giver and turn-in follows the quest's state.
  it("a giver marker's task is a pickup, a turn-in marker's a turn-in; a merged one follows the quest", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 965 })
    local mm = ns.UI.RouteView.detail.parts.map
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    -- each shield's kind and the action its click passes
    local function tasks(m)
      mm:show(m)
      local out = {}
      for _, b in ipairs(mm.markers) do
        if b:IsShown() and b.point.kind ~= "objective" then
          fake.click(b)
          local task = spy.calls[spy.n][4]
          out[#out + 1] = { b.point.kind, task.actions[1][1], task.actions[1][2] }
        end
      end
      return out
    end
    local separate = model(965) -- giver at 39.1, 43.6; turn-in at 55.0, 24.9
    assert.same({ { "giver", 965, "pickup" }, { "turnin", 965, "turnin" } }, tasks(separate))
    separate.complete = true
    assert.same({ { "giver", 965, "pickup" }, { "turnin", 965, "turnin" } }, tasks(separate))
    local merged = model(4763) -- giver and turn-in at 37.4, 40.1
    assert.same({ { "giver", 4763, "pickup" } }, tasks(merged))
    merged.complete = true
    assert.same({ { "giver", 4763, "turnin" } }, tasks(merged))
    assert.same({}, env.errors)
  end)

  -- The whole way, with no spy on Nav: the marker's task reaches the waypoint, and the box
  -- reads it (0.5.0 follow-up: the turn-in branch).
  it("a turn-in marker's click sets a waypoint whose task the box shows: whom to turn in to", function()
    load({ chardb = { settings = { guide = false } },
      state = ui.with("S18", { completed = { [4762] = true }, log = { [965] = { complete = true } } }) })
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 965 }) -- giver 39.1, 43.6; turn-in 55.0, 24.9
    local turnin
    for _, b in ipairs(ns.UI.RouteView.detail.parts.map.markers) do
      if b:IsShown() and b.point.kind == "turnin" then turnin = b end
    end
    fake.click(turnin)
    assert.same({ uiMapID = 1439, x = 0.55, y = 0.249 }, fake.waypoints[#fake.waypoints])
    assert.same({ actions = { { 965, "turnin" } } }, ns.MapPins.task())
    assert.same({ title = "The Tower of Althalaxx", lines = { { text = "Turn in to Gelkak Gyromast",
      mark = "Gelkak Gyromast", markID = 3965, done = false } } },
      ui.boxModel(ns))
    assert.same({}, env.errors)
  end)

  -- 0.6.1 Task 8 fix: a complete quest whose data has no turn-in place (19 shipped quests):
  -- its giver marker is the turn-in at the one spot known, and the box says "Go to the waypoint".
  it("no turn-in place: a complete quest's giver marker gives the turn-in task; the box: Go to the waypoint", function()
    load({ chardb = { settings = { guide = false } }, patch = function(d) d.quests[4730][12] = nil end })
    assert.is_true(model(4730).turninUnknown)
    assert.is_nil(model(4763).turninUnknown) -- has a turn-in place
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4730 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.same({ "giver", 36.0, 45.0 }, { g.point.kind, g.point.x, g.point.y })
    fake.click(g)
    assert.same({ uiMapID = 1439, x = 0.36, y = 0.45 }, fake.waypoints[#fake.waypoints])
    assert.same({ actions = { { 4730, "turnin" } } }, ns.MapPins.task())
    assert.same({ title = "Beached Sea Creature", lines = { { text = "Go to the waypoint", done = false } },
      fallback = true }, ui.boxModel(ns))
    assert.same({}, env.errors)
  end)

  -- 0.6.1 final review: a turn-in place without coordinates (21 shipped quests) is unknown too.
  it("a turn-in place without coordinates: a complete quest's giver marker gives the turn-in task", function()
    load({ chardb = { settings = { guide = false } }, patch = function(d) d.quests[4730][12] = { 1, 3371 } end })
    assert.is_true(model(4730).turninUnknown)
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4730 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.same({ "giver", 36.0, 45.0 }, { g.point.kind, g.point.x, g.point.y })
    fake.click(g)
    assert.same({ uiMapID = 1439, x = 0.36, y = 0.45 }, fake.waypoints[#fake.waypoints])
    assert.same({ actions = { { 4730, "turnin" } } }, ns.MapPins.task())
    assert.same({ title = "Beached Sea Creature", lines = { { text = "Turn in to Marine Tidehunter",
      mark = "Marine Tidehunter", markID = 3371, done = false } } }, ui.boxModel(ns))
    assert.same({}, env.errors)
  end)

  -- Deferred from Task 8: an in-progress quest with no objective point and an unknown turn-in
  -- place gave a pickup at its giver marker (done for a quest in the log): an empty box.
  it("in progress, no objective point, turn-in place unknown: the giver marker gives the turn-in task", function()
    load({ chardb = { settings = { guide = false } },
      state = ui.with("S18", { completed = { [4762] = true }, log = { [965] = { complete = false } } }),
      patch = function(d) d.quests[965][12] = nil end })
    assert.same({ false, true }, { model(965).complete, model(965).turninUnknown })
    assert.is_nil(model(966).turninUnknown) -- in progress, with objective points
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 965 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.same({ "giver", 39.1, 43.6 }, { g.point.kind, g.point.x, g.point.y })
    fake.click(g)
    assert.same({ actions = { { 965, "turnin" } } }, ns.MapPins.task())
    assert.same({ title = "The Tower of Althalaxx", lines = { { text = "Go to the waypoint", done = false } },
      fallback = true }, ui.boxModel(ns))
    assert.same({}, env.errors)
  end)

  it("a complete quest without a turn-in place: its giver marker still gives a pin without waypoints", function()
    load({ without = { "UiMapPoint" }, patch = function(d) d.quests[4730][12] = nil end })
    ns.Settings.set("pinsAll", false)
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4730 })
    fake.click(ns.UI.RouteView.detail.parts.map.markers[1])
    local pins = ns.MapPins.model(1439)
    assert.equal(1, #pins)
    assert.same({ 36.0, 45.0 }, { pins[1].x, pins[1].y })
    assert.same({}, env.errors)
  end)

  it("caption lists the points on other maps", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local mm = ns.UI.RouteView.detail.parts.map
    local m = model(4763, function(q)
      q.points = { { mapID = 1439, x = 5, y = 5 }, { mapID = 1440, x = 10, y = 10 } }
    end)
    mm:show(m)
    assert.equal("Darkshore — click a marker for a waypoint\n+1 point in Ashenvale", mm.caption.text)
  end)

  it("the caption groups a count of points of 1,000 and more", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local mm = ns.UI.RouteView.detail.parts.map
    local m = model(4763, function(q)
      -- more points on Darkshore, so it stays the shown map
      q.points = {}
      for i = 1, 1300 do q.points[#q.points + 1] = { mapID = 1439, x = 5, y = 5 + i / 1000 } end
      for i = 1, 1234 do q.points[#q.points + 1] = { mapID = 1440, x = 10, y = 10 + i / 1000 } end
    end)
    mm:show(m)
    assert.equal("Darkshore — click a marker for a waypoint\n+1,234 points in Ashenvale", mm.caption.text)
  end)

  it("the giver glyph is the turn-in ? for a complete quest", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4730 })
    local _, markers = mapMarkers()
    assert.is_truthy(markers[1].point.kind == "giver")
    local m = model(4730)
    assert.is_true(m.complete)
    assert.is_true(markers[1].glyph.atlas == "QuestTurnin" or markers[1].glyph.texture == "Interface\\GossipFrame\\ActiveQuestIcon")
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    assert.is_false(model(4763).complete)
    assert.is_true(markers[1].glyph.atlas == "QuestNormal" or markers[1].glyph.texture == "Interface\\GossipFrame\\AvailableQuestIcon")
  end)

  ---------------------------------------------------------------------------
  -- Task 8: what each objective dot is (Contract A field 26, field 13 index).
  ---------------------------------------------------------------------------
  local WOLF = { 3, 750, "Tough Wolf Meat", 8, { "Young Wolf", "Timber Wolf", "Ragged Wolf" }, 1, true }
  local LIGHT, GREY = 0.8, 0.62

  -- Quest 4763's objectives and points replaced (its giver and turn-in stay at 37.4, 40.1).
  local function objectives(points, list, text)
    return function(d)
      local r = d.quests[4763]
      r[13], r[26] = points, list
      if text then r[14] = text end
    end
  end

  local function objectiveMarkers()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local out = {}
    for _, m in ipairs(ns.UI.RouteView.detail.parts.map.markers) do
      if m:IsShown() and m.point.kind == "objective" then out[#out + 1] = m end
    end
    return out
  end

  local function tip(marker)
    fake.enter(marker)
    local out = {}
    for i, l in ipairs(fake.tooltip.lines) do out[i] = { l[1], l[2], l[3], l[4] } end
    return out
  end

  it("model: an objective point carries its objective; dots of one objective sort together", function()
    load({ patch = objectives({ { 1439, 50, 30, 2 }, { 1439, 51, 31 }, { 1439, 52, 32, 1 }, { 1439, 53, 33, 2 } },
      { { 1, 6, "Kobold Vermin", 10 }, WOLF }) })
    local m = model(4763)
    local objs = {}
    for _, p in ipairs(m.points) do
      if p.kind == "objective" then objs[#objs + 1] = { p.x, p.objective and p.objective.index or false, p.label } end
    end
    assert.same({ { 52, 1, "Kobold Vermin" }, { 50, 2, "Tough Wolf Meat" }, { 53, 2, "Tough Wolf Meat" },
      { 51, false, "Objective" } }, objs)
    assert.same({ 4763, "Objective of The Blackwood Corrupted" }, { m.questID, m.objectiveText })
  end)

  it("a marker click on an objective dot passes the quest and the objective index", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 2 } }, { { 1, 6, "Kobold Vermin", 10 }, WOLF }) })
    local markers = objectiveMarkers()
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    fake.click(markers[1])
    assert.same({ actions = { { 4763, "objective" } }, objectiveIndex = 2 }, spy.calls[1][4])
  end)

  it("tooltip: an item with its count and where it drops", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local markers = objectiveMarkers()
    assert.equal(1, #markers)
    assert.is_true(markers[1].dot:IsShown())          -- still the red disc
    assert.same({
      { "Tough Wolf Meat", 1, 1, 1 },
      { "Item · 8 needed", LIGHT, LIGHT, LIGHT },
      { "Drops from: Young Wolf, Timber Wolf, Ragged Wolf, …", LIGHT, LIGHT, LIGHT },
      { "45.2, 35.2 · Click: set waypoint", GREY, GREY, GREY },
    }, tip(markers[1]))
    assert.is_true(fake.tooltip.shown)
    assert.same({}, env.errors)
  end)

  it("tooltip: a kill, a talk-to, an object, an item found in objects, an event", function()
    load({ patch = objectives({ { 1439, 10, 10, 1 }, { 1439, 20, 20, 2 }, { 1439, 30, 30, 3 }, { 1439, 40, 40, 4 },
      { 1439, 50, 50, 5 } }, {
        { 1, 6, "Kobold Vermin", 10 }, { 1, 9, "Captain Placeholder" }, { 2, 52, "Old Crate" },
        { 3, 3910, "Snuff", nil, { "Battered Chest" }, 2 }, { 4, nil, "Peons Awoken", 12 },
      }, "Kill 10 Kobold Vermin, then speak with Captain Placeholder.") })
    local m = objectiveMarkers()
    local function line2(i) return tip(m[i])[2][1] end
    assert.equal("Kill · 10 needed", line2(1))
    assert.equal("Talk to", line2(2))
    assert.equal("Object · use or collect", line2(3))
    assert.equal("Item", line2(4))
    assert.equal("Found in: Battered Chest", tip(m[4])[3][1])
    assert.equal("Objective · 12 needed", line2(5))
    local kill = tip(m[1])
    assert.equal(4, #kill)                              -- name, kind, coordinates, Shift+click: no source line
    assert.equal("10.0, 10.0 · Click: set waypoint", kill[3][1])
  end)

  it("tooltip: an npc objective is Kill (not Talk to) when the text does not say speak or talk", function()
    load({ patch = objectives({ { 1439, 10, 10, 1 } }, { { 1, 9, "Captain Placeholder" } }, "Defeat the captain.") })
    assert.equal("Kill", tip(objectiveMarkers()[1])[2][1])
  end)

  it("tooltip: a point of an unknown objective", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2 } }, { WOLF }) })
    assert.same({ { "Objective", 1, 1, 1 }, { "45.2, 35.2 · Click: set waypoint", GREY, GREY, GREY } },
      tip(objectiveMarkers()[1]))
    -- the old data shape (no field 26) reads the same
    load({ patch = objectives({ { 1439, 45.2, 35.2 } }, nil) })
    assert.same({ { "Objective", 1, 1, 1 }, { "45.2, 35.2 · Click: set waypoint", GREY, GREY, GREY } },
      tip(objectiveMarkers()[1]))
  end)

  it("tooltip: several dots of one objective say the same thing", function()
    load({ patch = objectives({ { 1439, 10, 10, 1 }, { 1439, 20, 20, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    local a, b = tip(m[1]), tip(m[2])
    a[#a], b[#b] = nil, nil                             -- only the coordinates differ
    assert.same(a, b)
  end)

  -- Locale wiring: on a non-English client the live text carries the client's names, which
  -- the English data names never match; only the position fallback (the objective and the
  -- data's objective list, model.objectives) finds the count.
  it("tooltip: on a German client the live count is found by position", function()
    load({ globals = { GetLocale = function() return "deDE" end },
      patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.setLog(4763, { objectives = {
      { text = "Zäher Wolfsfleischbrocken: 3/10", type = "item", finished = false, numFulfilled = 3, numRequired = 10 },
    } })
    local want = ns.Locale.format("Progress: %d/%d", 3, 10)
    local found
    for _, l in ipairs(tip(m[1])) do if l[1] == want then found = true end end
    assert.is_true(found)
  end)

  it("tooltip: live progress from the quest log wins over the static count", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.setLog(4763, { objectives = {
      { text = "Peacebloom: 0/1", type = "item", finished = false, numFulfilled = 0, numRequired = 1 },
      { text = "Tough Wolf Meat: 3/10", type = "item", finished = false, numFulfilled = 3, numRequired = 10 },
    } })
    local lines = tip(m[1])
    assert.equal("Item · 10 needed", lines[2][1])
    assert.same({ "Progress: 3/10", 1, 1, 1 }, lines[4])
    fake.setLog(4763, { objectives = {
      { text = "Tough Wolf Meat: 10/10", type = "item", finished = true, numFulfilled = 10, numRequired = 10 },
    } })
    assert.same({ "Progress: 10/10", 0.1, 1, 0.1 }, tip(m[1])[4])
    -- no counts in the entry: read from its text, in either format the client uses
    fake.setLog(4763, { objectives = { { text = "Tough Wolf Meat: 4/8", type = "item", finished = false } } })
    assert.same({ "Progress: 4/8", 1, 1, 1 }, tip(m[1])[4])
    fake.setLog(4763, { objectives = { { text = "5/8 Tough Wolf Meat", type = "item", finished = false } } })
    assert.same({ "Progress: 5/8", 1, 1, 1 }, tip(m[1])[4])
    assert.same({}, env.errors)
  end)

  it("tooltip: a live count at its goal is done even without the finished flag", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.setLog(4763, { objectives = { { text = "Tough Wolf Meat: 8/8", type = "item" } } })
    assert.same({ "Progress: 8/8", 0.1, 1, 0.1 }, tip(m[1])[4])
    fake.setLog(4763, { objectives = { { text = "Tough Wolf Meat: 7/8", type = "item" } } })
    assert.same({ "Progress: 7/8", 1, 1, 1 }, tip(m[1])[4])
  end)

  it("tooltip: one live entry holding the name is its progress; two are ambiguous and show none", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.setLog(4763, { objectives = { { text = "Big Tough Wolf Meat: 1/8", type = "item" } } })
    assert.same({ "Progress: 1/8", 1, 1, 1 }, tip(m[1])[4])
    fake.setLog(4763, { objectives = {
      { text = "Big Tough Wolf Meat: 1/8", type = "item" },
      { text = "Small Tough Wolf Meat: 2/8", type = "item" },
    } })
    local lines = tip(m[1])
    assert.equal(4, #lines) -- name, kind, sources, coordinates
    assert.equal("Item · 8 needed", lines[2][1])
    assert.equal("45.2, 35.2 · Click: set waypoint", lines[4][1])
  end)

  it("tooltip: at most three sources, then an ellipsis", function()
    local function sources(names)
      load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { { 3, 750, "Tough Wolf Meat", 8, names, 1 } }) })
      return tip(objectiveMarkers()[1])[3][1]
    end
    assert.equal("Drops from: A, B, C", sources({ "A", "B", "C" }))
    assert.equal("Drops from: A, B, C, …", sources({ "A", "B", "C", "D" }))
  end)

  it("tooltip: no progress line when the quest is not in the log or the API fails", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.setLog(1, { objectives = {} })                  -- the log has another quest only
    env.C_QuestLog.GetQuestObjectives = function()
      return { { text = "Tough Wolf Meat: 3/8", type = "item", numFulfilled = 3, numRequired = 8 } }
    end
    assert.equal(4, #tip(m[1]))
    fake.setLog(4763, {})
    env.C_QuestLog.GetQuestObjectives = function() error("boom") end
    local lines = tip(m[1])
    assert.equal(4, #lines)
    assert.equal("Item · 8 needed", lines[2][1])
    assert.same({}, env.errors)
  end)

  it("the giver shield tooltip: its label, what a click does (0.8.0), then the Shift+click line (0.5.0)", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.equal("giver", g.point.kind)
    fake.enter(g)
    assert.same({ "Quest giver and turn-in: Sentinel Shaya (37.4, 40.1)" }, { fake.tooltip.lines[1][1] })
    assert.equal(3, #fake.tooltip.lines)
    assert.same({ "Click: set waypoint", 0.62, 0.62, 0.62 },
      { fake.tooltip.lines[2][1], fake.tooltip.lines[2][2], fake.tooltip.lines[2][3], fake.tooltip.lines[2][4] })
    assert.equal("Shift+click: mark Sentinel Shaya " .. ns.UI.Mark.iconText(7), fake.tooltip.lines[3][1])
  end)

  ---------------------------------------------------------------------------
  -- Task 3 (0.5.0): Shift+click on a marker marks the NPC it names.
  ---------------------------------------------------------------------------
  local GREY_LINE = { 0.62, 0.62, 0.62 }

  local function lastLine()
    local l = fake.tooltip.lines[#fake.tooltip.lines]
    return { l[1], l[2], l[3], l[4] }
  end

  local function shiftLine(name)
    return { "Shift+click: mark " .. name .. " " .. ns.UI.Mark.iconText(7), GREY_LINE[1], GREY_LINE[2], GREY_LINE[3] }
  end

  it("markers name what can be marked", function()
    load({ patch = objectives({ { 1439, 10, 10, 1 }, { 1439, 20, 20, 2 }, { 1439, 30, 30, 3 }, { 1439, 40, 40, 4 },
      { 1439, 50, 50, 5 }, { 1439, 60, 60, 6 }, { 1439, 70, 70, 7 }, { 1439, 80, 80 } }, {
        { 1, 6, "Kobold Vermin", 10 },
        { 3, 751, "Gnoll Paw", 8, { "Riverpaw Gnoll" }, 1 },
        WOLF,
        { 3, 752, "Rare Fang", 1, { "Old Fang" }, 1, true },
        { 3, 3910, "Snuff", nil, { "Battered Chest" }, 2 },
        { 2, 52, "Old Crate" },
        { 4, nil, "Peons Awoken", 12 },
      }) })
    local QI = ns.UI.QuestInfo
    local m = model(4763)
    local names = {}
    for i, p in ipairs(m.points) do names[i] = QI.markName(db, p) or false end
    assert.same({ "Sentinel Shaya", "Kobold Vermin", "Riverpaw Gnoll", false, false, false, false, false, false },
      names)
    assert.same({ "giver", "objective" }, { m.points[1].kind, m.points[9].kind })
    -- a separate turn-in NPC; a giver NPC without a known name
    local m2 = model(965)
    assert.same({ "giver", "turnin" }, { m2.points[1].kind, m2.points[2].kind })
    assert.is_nil(QI.markName(db, m2.points[1]))
    assert.equal("Gelkak Gyromast", QI.markName(db, m2.points[2]))
    -- an object giver or turn-in
    local m3 = model(4763, function(q)
      q.giver = { kind = 2, id = 52, mapID = 1439, x = 37.4, y = 40.1, name = "Wanted Poster" }
      q.turnIn = q.giver
    end)
    assert.equal("Quest giver and turn-in: Wanted Poster", m3.points[1].label)
    assert.is_nil(QI.markName(db, m3.points[1]))
    assert.is_nil(QI.markName(db, nil))
    assert.is_nil(QI.markName(db, { kind = "objective" }))
    assert.is_nil(QI.markName(db, { kind = "objective", objective = { kind = 1 } }))
    assert.is_nil(QI.markName(db, { kind = "objective", objective = { kind = 3, fromKind = 1, from = { "" } } }))
  end)

  it("a markable marker's tooltip ends with the Shift+click line; an unmarkable one has none", function()
    load({ patch = objectives({ { 1439, 10, 10, 1 }, { 1439, 20, 20, 2 } }, {
      { 1, 6, "Kobold Vermin", 10 }, WOLF }) })
    local m = objectiveMarkers()
    tip(m[1])
    assert.same(shiftLine("Kobold Vermin"), lastLine())
    assert.equal("Kill · 10 needed", fake.tooltip.lines[2][1])
    local wolf = tip(m[2])
    assert.equal("20.0, 20.0 · Click: set waypoint", wolf[#wolf][1])
    -- in combat the line says marking is off
    fake.combat(true)
    tip(m[1])
    assert.same({ "Shift+click marking is off in combat", GREY_LINE[1], GREY_LINE[2], GREY_LINE[3] }, lastLine())
    assert.same({}, env.errors)
  end)

  it("Shift over a marker covers it; the cover's click is the marker's click", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local Mark = ns.UI.Mark
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.enter(g)
    assert.is_nil(Mark.covering(g))
    fake.shift = true
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    local cover = Mark.covering(g)
    assert.is_truthy(cover)
    assert.equal(g, cover:GetParent())
    assert.equal(Mark.macro("Sentinel Shaya"), cover:GetAttribute("*macrotext1"))
    -- the mouse moves onto the cover: it takes the tooltip; the marker's OnLeave keeps it
    fake.enter(cover)
    assert.equal(cover, fake.tooltip.owner)
    assert.same(shiftLine("Sentinel Shaya"), lastLine())
    fake.leave(g)
    assert.is_true(fake.tooltip:IsShown())
    assert.equal(cover, Mark.covering(g))
    local spy = ui.spy(ns.UI.Nav, "showPlace", function() return true end)
    fake.click(cover, "RightButton")
    assert.equal(0, spy.n)
    fake.click(cover, "LeftButton")
    assert.equal(1, spy.n)
    assert.same({ { mapID = 1439, x = 37.4, y = 40.1 }, "Quest giver and turn-in: Sentinel Shaya", "giver" },
      { spy.calls[1][1], spy.calls[1][2], spy.calls[1][3] })
    -- the mouse leaves the cover: cover and tooltip go
    fake.leave(cover)
    assert.is_nil(Mark.covering(g))
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("a marker shown for another point lets its cover go", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local Mark = ns.UI.Mark
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.shift = true
    fake.enter(g)
    local cover = Mark.covering(g)
    assert.is_truthy(cover)
    -- another quest re-points the markers (each is hidden, then shown again)
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 965 })
    assert.is_nil(Mark.covering(g))
    assert.is_false(cover:IsShown())
    -- the OnUpdate check catches a point swapped under a shown marker too
    local markers = ns.UI.RouteView.detail.parts.map.markers
    local turnin = markers[2] -- quest 965's turn-in, Gelkak Gyromast
    fake.enter(turnin)
    cover = Mark.covering(turnin)
    assert.is_truthy(cover)
    assert.equal(Mark.macro("Gelkak Gyromast"), cover:GetAttribute("*macrotext1"))
    cover:GetScript("OnUpdate")(cover, 0.2)
    assert.equal(cover, Mark.covering(turnin))
    turnin.point = markers[1].point
    cover:GetScript("OnUpdate")(cover, 0.2)
    assert.is_nil(Mark.covering(turnin))
    assert.same({}, env.errors)
  end)

  -- Review M1: one shield for a giver and a turn-in that are not the same NPC (the
  -- world map's rule: a pin that merges two NPCs names no one).
  it("a merged giver and turn-in of two different NPCs or objects marks no one", function()
    load()
    local QI = ns.UI.QuestInfo
    local two = model(4763, function(q)
      q.turnIn = { kind = 1, id = 3371, mapID = 1439, x = 37.6, y = 40.3 } -- Marine Tidehunter
    end)
    assert.equal("giver", two.points[1].kind)
    assert.equal(37.4, two.points[1].x)
    assert.equal("objective", two.points[2].kind) -- one shield for both
    assert.is_nil(QI.markName(db, two.points[1]))
    -- an object giver and an NPC turn-in with the same id are not the same either
    local mixed = model(4763, function(q)
      q.giver = { kind = 2, id = 3649, mapID = 1439, x = 37.4, y = 40.1, name = "Old Crate" }
    end)
    assert.equal("objective", mixed.points[2].kind)
    assert.is_nil(QI.markName(db, mixed.points[1]))
    -- the same NPC still marks
    assert.equal("Sentinel Shaya", QI.markName(db, model(4763).points[1]))
  end)

  it("a merged shield of two different NPCs has no Shift+click line and gets no cover", function()
    load({ patch = function(d) d.quests[4763][12] = { 1, 3371, 1439, 37.6, 40.3 } end })
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    assert.equal("giver", g.point.kind)
    fake.shift = true
    fake.enter(g)
    assert.equal(2, #fake.tooltip.lines) -- the label and what a click does
    assert.equal("Click: set waypoint", fake.tooltip.lines[2][1])
    assert.is_nil(ns.UI.Mark.covering(g))
    assert.same({}, env.errors)
  end)

  -- 0.6.1 (spec ruling 7): the merged shield of two different NPCs names both.
  it("a merged shield of two different NPCs or objects names both in its label and tooltip", function()
    load({ patch = function(d) d.quests[4763][12] = { 1, 3371, 1439, 37.6, 40.3 } end })
    local two = model(4763)
    assert.equal("Quest giver: Sentinel Shaya · Turn in: Marine Tidehunter", two.points[1].label)
    local mixed = model(4763, function(q)
      q.giver = { kind = 2, id = 3649, mapID = 1439, x = 37.4, y = 40.1, name = "Old Crate" }
    end)
    assert.equal("Quest giver: Old Crate · Turn in: Marine Tidehunter", mixed.points[1].label)
    -- a name the data does not know keeps the bare word
    local unnamed = model(4763, function(q)
      q.turnIn = { kind = 1, id = 999999, mapID = 1439, x = 37.6, y = 40.3 }
    end)
    assert.equal("Quest giver: Sentinel Shaya · Turn in", unnamed.points[1].label)
    -- one NPC for both keeps the one label
    local same = model(4763, function(q) q.turnIn = q.giver end)
    assert.equal("Quest giver and turn-in: Sentinel Shaya", same.points[1].label)
    -- the shield's tooltip is its label and what a click does (no Shift+click line: it marks no one)
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.enter(g)
    assert.same({ "Quest giver: Sentinel Shaya · Turn in: Marine Tidehunter " .. ns.UI.Style.coords(37.4, 40.1),
      "Click: set waypoint" }, { fake.tooltip.lines[1][1], fake.tooltip.lines[2][1] })
    assert.equal(2, #fake.tooltip.lines)
    assert.same({}, env.errors)
  end)

  it("combat starting or ending under the mouse redraws the marker's mark line", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local Mark = ns.UI.Mark
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.enter(g)
    assert.same(shiftLine("Sentinel Shaya"), lastLine())
    -- PLAYER_REGEN_DISABLED comes just before the lockdown: InCombatLockdown() is still false
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(g, fake.tooltip.owner)
    assert.is_true(fake.tooltip:IsShown())
    assert.same({ "Shift+click marking is off in combat", GREY_LINE[1], GREY_LINE[2], GREY_LINE[3] }, lastLine())
    assert.is_nil(Mark.covering(g))
    fake.combat(true)
    fake.shift = true
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    assert.is_nil(Mark.covering(g))
    -- the fight ends with the mouse still on the marker and Shift held: line and cover come back
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal(g, fake.tooltip.owner)
    assert.same(shiftLine("Sentinel Shaya"), lastLine())
    assert.is_truthy(Mark.covering(g))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("the redraw when combat starts makes no new cover over a marker, even with Shift held", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local Mark = ns.UI.Mark
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.shift = true
    fake.enter(g) -- the cover is up, the mouse not yet on it: the marker keeps the tooltip
    assert.is_truthy(Mark.covering(g))
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.equal(g, fake.tooltip.owner)
    assert.same({ "Shift+click marking is off in combat", GREY_LINE[1], GREY_LINE[2], GREY_LINE[3] }, lastLine())
    assert.is_nil(Mark.covering(g))
    assert.same({}, env.errors)
  end)

  it("a hover works out the marker's mark name once", function()
    load()
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    local markName = ui.spy(ns.UI.QuestInfo, "markName")
    fake.shift = true
    fake.enter(g)
    assert.equal(1, markName.n)
    assert.same(shiftLine("Sentinel Shaya"), lastLine())
    assert.is_truthy(ns.UI.Mark.covering(g))
    assert.same({}, env.errors)
  end)

  it("an unmarkable marker gets no cover", function()
    load({ patch = objectives({ { 1439, 45.2, 35.2, 1 } }, { WOLF }) })
    local m = objectiveMarkers()
    fake.shift = true
    fake.enter(m[1])
    assert.is_nil(ns.UI.Mark.covering(m[1]))
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    assert.is_nil(ns.UI.Mark.covering(m[1]))
    assert.same({}, env.errors)
  end)

  it("README lists the book, the bookmark and the new commands", function()
    local f = assert(io.open("README.md")); local s = f:read("*a"); f:close()
    assert.truthy(s:find("bookmark", 1, true))
    assert.truthy(s:find("/advisor summary", 1, true))
    assert.truthy(s:find("/advisor map", 1, true))
    assert.is_nil(s:find("dev/LevelingAdvisorDiag", 1, true))
    assert.is_nil(s:find("docs/superpowers", 1, true))
  end)
end)
