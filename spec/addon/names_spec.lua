-- UI/Names.lua: game names in the client's language.
local ui = require("spec.helpers.ui")

local function load(code)
  -- no guide waypoint: nothing the client shows at login asks for names
  local opts = { state = "S18", chardb = { settings = { guide = false } } }
  if code then opts.globals = { GetLocale = function() return code end } end
  local ns, env, fake = ui.load(opts)
  fake.useQuestTitles()
  fake.useClock()
  return ns.UI.Names, ns, fake, env
end

describe("UI.Names", function()
  describe("on an English client", function()
    it("returns every fallback, knows every name and calls no API", function()
      local Names, ns, fake, env = load()
      fake.npcNames[5] = "Wache"; fake.questTitles[7] = "Titel"; fake.zoneNames[9] = "Zone"
      local hyper = ui.spy(env.C_TooltipInfo, "GetHyperlink")
      local zone = ui.spy(env.C_Map, "GetMapInfo")
      local quest = ui.spy(env.C_QuestLog, "GetTitleForQuestID")
      local req = ui.spy(env.C_QuestLog, "RequestLoadQuestByID")
      assert.equal("Guard", Names.npc(5, "Guard"))
      assert.equal("Title", Names.quest(7, "Title"))
      assert.equal("Area", Names.zone(9, "Area"))
      assert.equal("Wand", Names.item(1, "Wand"))
      fake.factionNames[69] = "Darnassus (de)"
      local rep = ui.spy(env.C_Reputation, "GetFactionDataByID")
      assert.equal("Darnassus", Names.faction(69, "Darnassus"))
      assert.equal(0, rep.n)
      for _, k in ipairs({ "npc", "quest", "zone", "item", "faction" }) do
        assert.is_true(Names.known(k, 5))
        Names.prefetch(k, 5)
      end
      assert.equal(0, hyper.n + zone.n + quest.n + req.n)
      assert.equal(0, #fake.itemRequests)
    end)
  end)

  describe("on a German client", function()
    it("falls back until the game caches the NPC, then shows the name and fires onChange once", function()
      local Names, ns, fake = load("deDE")
      local changed = 0
      Names.onChange(function() changed = changed + 1 end)
      assert.equal("Guard Thomas", Names.npc(1, "Guard Thomas"))
      assert.is_false(Names.known("npc", 1))
      fake.npcNames[1] = "Wache Thomas"
      -- inside the retry window nothing is asked again
      local asks = fake.npcAsks
      assert.equal("Guard Thomas", Names.npc(1, "Guard Thomas"))
      assert.equal(asks, fake.npcAsks)
      fake.advance(1)
      assert.is_true(Names.known("npc", 1))
      assert.equal("Wache Thomas", Names.npc(1, "Guard Thomas"))
      assert.equal("Wache Thomas", Names.npc(1, "Guard Thomas"))
      fake.flush()
      assert.equal(1, changed)
    end)

    it("asks for an uncached NPC at most once a second", function()
      local Names, ns, fake = load("deDE")
      for _ = 1, 5 do Names.npc(2, "x") end
      assert.equal(1, fake.npcAsks)
      fake.advance(0.5); Names.npc(2, "x")
      assert.equal(1, fake.npcAsks)
      fake.advance(0.5); Names.npc(2, "x")
      assert.equal(2, fake.npcAsks)
    end)

    it("never compares a secret value: it stays on the fallback, is asked again, and resolves once the name is readable", function()
      local Names, ns, fake = load("deDE")
      fake.npcNames[3] = fake.SECRET
      assert.equal("Fallback", Names.npc(3, "Fallback"))
      assert.is_false(Names.known("npc", 3))
      local asks = fake.npcAsks
      fake.advance(0.5)
      assert.equal("Fallback", Names.npc(3, "Fallback"))
      assert.equal(asks, fake.npcAsks) -- still throttled
      fake.advance(1)
      assert.equal("Fallback", Names.npc(3, "Fallback"))
      assert.equal(asks + 1, fake.npcAsks)
      assert.is_false(Names.known("npc", 3))
      fake.npcNames[3] = "Wache"
      fake.advance(1)
      assert.equal("Wache", Names.npc(3, "Fallback"))
      assert.is_true(Names.known("npc", 3))
    end)

    it("treats a secret tooltip answer (the info itself) like an empty one", function()
      local Names, ns, fake, env = load("deDE")
      local real = env.C_TooltipInfo.GetHyperlink
      local secretNow = true
      env.C_TooltipInfo.GetHyperlink = function(link)
        if secretNow then fake.npcAsks = fake.npcAsks + 1; return fake.SECRET end
        return real(link)
      end
      fake.npcNames[4] = "Wache"
      assert.equal("F", Names.npc(4, "F"))
      assert.is_false(Names.known("npc", 4))
      secretNow = false
      fake.advance(1)
      assert.equal("Wache", Names.npc(4, "F"))
      assert.same({}, env.errors)
    end)

    it("rejects the client's unknown-object placeholder as a name", function()
      local ns, env, fake = ui.load({ state = "S18", chardb = { settings = { guide = false } },
        globals = { GetLocale = function() return "deDE" end, UNKNOWNOBJECT = "Unbekannt", UNKNOWN = "Unbekannt!" } })
      fake.useQuestTitles(); fake.useClock()
      local Names = ns.UI.Names
      fake.npcNames[6] = "Unbekannt"
      assert.equal("F", Names.npc(6, "F"))
      assert.is_false(Names.known("npc", 6))
      fake.npcNames[6] = "Unbekannt!"
      fake.advance(1)
      assert.equal("F", Names.npc(6, "F"))
      fake.npcNames[6] = "Wache"
      fake.advance(1)
      assert.equal("Wache", Names.npc(6, "F"))
    end)

    it("checks issecretvalue before touching the value, and a secret raises on any other use", function()
      local Names, ns, fake, env = load("deDE")
      fake.npcNames[3] = fake.SECRET
      assert.has_error(function() return fake.SECRET .. "" end)
      assert.has_error(function() return fake.SECRET < "a" end)
      local before = fake.secretChecks
      assert.equal("F", Names.npc(3, "F"))
      assert.is_true(fake.secretChecks > before)
      assert.same({}, env.errors)
    end)

    it("stops asking when C_TooltipInfo is absent", function()
      local ns, env, fake = ui.load({ state = "S18", globals = { GetLocale = function() return "deDE" end },
        without = { "C_TooltipInfo" } })
      fake.useClock()
      for _ = 1, 3 do ns.UI.Names.npc(1, "x"); fake.advance(2) end
      assert.equal(0, fake.npcAsks)
    end)

    it("requests an unresolvable quest or item exactly once across onChange cycles", function()
      local Names, ns, fake = load("deDE")
      local changed = 0
      Names.onChange(function() changed = changed + 1; Names.quest(7, "q"); Names.item(5, "i") end)
      Names.quest(7, "q"); Names.item(5, "i")
      for _ = 1, 3 do
        ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, false)
        ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 5)
        fake.flush()
      end
      assert.same({ 7 }, fake.questRequests)
      assert.same({ 5 }, fake.itemRequests)
      assert.equal(0, changed)
    end)

    it("a title that arrives for a quest it showed, without its request, fires onChange", function()
      local Names, ns, fake = load("deDE")
      local changed = 0
      Names.onChange(function() changed = changed + 1 end)
      assert.equal("Fallback", Names.quest(7, "Fallback"))
      -- the answer to our request: not loaded
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, false)
      fake.flush()
      assert.equal(0, changed)
      -- later the game loads it for someone else (the quest log, another addon)
      fake.questTitles[7] = "Der Titel"
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, true)
      fake.flush()
      assert.equal(1, changed)
      assert.equal("Der Titel", Names.quest(7, "Fallback"))
      assert.same({ 7 }, fake.questRequests) -- still asked for once
      -- the same for an item it showed
      assert.equal("Wand", Names.item(15204, "Wand"))
      ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 15204, false)
      fake.flush()
      fake.itemNames[15204] = "Mondsteinstab"
      ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 15204, true)
      fake.flush()
      assert.equal(2, changed)
      assert.equal("Mondsteinstab", Names.item(15204, "Wand"))
      assert.same({ 15204 }, fake.itemRequests)
    end)

    -- Fix round 1: on the client, GetItemInfo of an item it has not cached asks the server
    -- again, and the answer fires GET_ITEM_INFO_RECEIVED again. Reading on a failed load
    -- would loop for an item that never loads.
    it("load events never loop: a failed load is not read, a success is read once", function()
      local Names, ns, fake, env = load("deDE")
      -- the client as the review describes it: a lookup of an uncached item or quest asks
      -- the server, whose answer fires the load event at once
      local answer = false
      local function asking(get, event)
        local calls = 0
        return function(id, ...)
          calls = calls + 1
          if calls > 50 then error("load loop") end
          local v = get(id, ...)
          if v == nil then ns.Events.dispatch(event, id, answer) end
          return v
        end, function() return calls end
      end
      local itemCalls, questCalls
      env.C_Item.GetItemInfo, itemCalls = asking(env.C_Item.GetItemInfo, "GET_ITEM_INFO_RECEIVED")
      env.C_QuestLog.GetTitleForQuestID, questCalls = asking(env.C_QuestLog.GetTitleForQuestID, "QUEST_DATA_LOAD_RESULT")
      assert.equal("Wand", Names.item(5, "Wand"))
      assert.equal("Q", Names.quest(7, "Q"))
      -- the answers to our requests: not loaded; and some more failed loads later
      for _ = 1, 3 do
        ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 5, false)
        ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, false)
      end
      fake.flush()
      assert.equal(1, itemCalls()) -- only the first lookup
      assert.equal(1, questCalls())
      -- a success that still reads nothing (the server answers "loaded" each time): one read
      answer = true
      for _ = 1, 3 do
        ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 5, true)
        ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, true)
      end
      assert.is_true(itemCalls() <= 3)
      assert.is_true(questCalls() <= 3)
      assert.same({ 5 }, fake.itemRequests)
      assert.same({ 7 }, fake.questRequests)
      assert.same({}, env.errors)
    end)

    -- Fix round 1: the book's page asks ahead for at most 20 NPC names per render.
    it("fetchAhead watches the first 20 unknown NPC names a render asks for", function()
      local Names, ns, fake = load("deDE")
      local w = Names.watcher
      local function tick() fake.advance(1); w:GetScript("OnUpdate")(w, 1) end
      local function render()
        return Names.fetchAhead(function(a, b)
          for id = 1, 30 do Names.npc(id, "n" .. id) end
          Names.npc(1, "n1") -- asked twice: counts once
          return a + b
        end, 2, 3)
      end
      assert.same({ true, 5 }, { render() })
      assert.equal(30, fake.npcAsks) -- each asked once by the render
      tick()
      assert.equal(50, fake.npcAsks) -- the watcher asks again for the first 20 only
      -- 1..20 arrive: the next render watches the next unknown ones, 21..30
      for id = 1, 20 do fake.npcNames[id] = "Name " .. id end
      tick()
      render()
      local asks = fake.npcAsks
      tick()
      assert.equal(asks + 10, fake.npcAsks)
      -- an error in the render is returned, and the next render still counts from 0
      local ok, err = Names.fetchAhead(function() error("boom") end)
      assert.is_false(ok)
      assert.truthy(tostring(err):find("boom", 1, true))
    end)

    it("ignores load events for ids it did not request", function()
      local Names, ns, fake = load("deDE")
      local changed = 0
      Names.onChange(function() changed = changed + 1 end)
      fake.questTitles[99] = "Fremd"; fake.itemNames[98] = "Fremd"
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 99, true)
      ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 98)
      fake.flush()
      assert.equal(0, changed)
    end)

    it("requests a quest title once and shows it after QUEST_DATA_LOAD_RESULT", function()
      local Names, ns, fake = load("deDE")
      local changed = 0
      Names.onChange(function() changed = changed + 1 end)
      assert.equal("Fallback", Names.quest(7, "Fallback"))
      Names.quest(7, "Fallback")
      assert.same({ 7 }, fake.questRequests)
      assert.is_false(Names.known("quest", 7))
      fake.questTitles[7] = "Der Titel"
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 7, true)
      ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", 8, true)
      fake.flush()
      assert.equal(1, changed) -- throttled
      assert.equal("Der Titel", Names.quest(7, "Fallback"))
      assert.is_true(Names.known("quest", 7))
    end)

    it("reads zone names from GetMapInfo", function()
      local Names, ns, fake = load("deDE")
      assert.equal("Elwynn", Names.zone(37, "Elwynn"))
      assert.is_false(Names.known("zone", 37))
      fake.zoneNames[37] = "Elwynnwald"
      assert.equal("Elwynnwald", Names.zone(37, "Elwynn"))
      assert.is_true(Names.known("zone", 37))
    end)

    it("reads reputation faction names by faction ID (C_Reputation, else GetFactionInfoByID)", function()
      local Names, ns, fake, env = load("deDE")
      assert.equal("Gnomeregan Exiles", Names.faction(54, "Gnomeregan Exiles"))
      assert.is_false(Names.known("faction", 54))
      fake.factionNames[54] = "Gnomeregangnome"
      assert.equal("Gnomeregangnome", Names.faction(54, "Gnomeregan Exiles"))
      assert.is_true(Names.known("faction", 54))
      -- no faction ID in the data: the English name, no lookup
      local rep = ui.spy(env.C_Reputation, "GetFactionDataByID")
      assert.equal("The Watchers", Names.faction(nil, "The Watchers"))
      assert.equal(0, rep.n)
      -- a secret name is never read
      fake.factionNames[69] = fake.SECRET
      assert.equal("Darnassus", Names.faction(69, "Darnassus"))
      -- the older global, when C_Reputation is absent
      env.C_Reputation = nil
      env.GetFactionInfoByID = function(id) if id == 72 then return "Sturmwind", "desc" end end
      assert.equal("Sturmwind", Names.faction(72, "Stormwind"))
      assert.equal("Orgrimmar", Names.faction(76, "Orgrimmar"))
      assert.same({}, env.errors)
    end)

    it("loads item names through the item request path", function()
      local Names, ns, fake = load("deDE")
      assert.equal("Wand", Names.item(15204, "Wand"))
      assert.same({ 15204 }, fake.itemRequests)
      fake.itemNames[15204] = "Mondsteinstab"
      ns.Events.dispatch("GET_ITEM_INFO_RECEIVED", 15204)
      assert.equal("Mondsteinstab", Names.item(15204, "Wand"))
    end)

    it("a prefetched NPC the game has not cached is asked for again every second, for up to 10 s", function()
      local Names, ns, fake = load("deDE")
      local w = Names.watcher
      local function tick() fake.advance(1); w:GetScript("OnUpdate")(w, 1) end
      Names.prefetch("npc", 4)
      assert.equal(1, fake.npcAsks)
      assert.is_true(w:IsShown())
      w:GetScript("OnUpdate")(w, 0.4) -- under a second: nothing yet
      assert.equal(1, fake.npcAsks)
      for _ = 1, 9 do tick() end
      assert.equal(10, fake.npcAsks)
      tick()
      assert.is_false(w:IsShown()) -- given up
      assert.equal(11, fake.npcAsks)
      -- a name that arrives ends the watch and fires onChange
      local changed = 0
      Names.onChange(function() changed = changed + 1 end)
      Names.prefetch("npc", 5)
      fake.npcNames[5] = "Wache"
      tick()
      assert.is_false(w:IsShown())
      fake.flush()
      assert.equal(1, changed)
      -- known or English: nothing to watch
      Names.prefetch("npc", 5)
      assert.is_false(w:IsShown())
      -- a secret answer is no answer: the NPC is watched like an uncached one
      fake.npcNames[6] = fake.SECRET
      Names.prefetch("npc", 6)
      assert.is_true(w:IsShown())
    end)

    it("cached gives only what the game has now and never requests a load", function()
      local Names, ns, fake = load("deDE")
      assert.is_nil(Names.cached("quest", 7))
      fake.questTitles[7] = "Der Titel"
      assert.equal("Der Titel", Names.cached("quest", 7))
      assert.is_nil(Names.cached("npc", 1)) -- NPCs: only a name already resolved
      fake.npcNames[1] = "Wache"
      Names.npc(1, "Guard")
      assert.equal("Wache", Names.cached("npc", 1))
      assert.same({}, fake.questRequests)
      local En, _, enFake = load() -- English: no lookup at all
      enFake.questTitles[7] = "Der Titel"
      assert.is_nil(En.cached("quest", 7))
    end)

    it("is fail-soft without the APIs", function()
      local ns, env, fake
      ns, env, fake = ui.load({ state = "S18", globals = { GetLocale = function() return "deDE" end },
        without = { "C_TooltipInfo", "C_QuestLog", "C_Map", "C_Item", "GetTime", "C_Reputation" } })
      local Names = ns.UI.Names
      assert.equal("a", Names.npc(1, "a"))
      assert.equal("b", Names.quest(1, "b"))
      assert.equal("c", Names.zone(1, "c"))
      assert.equal("d", Names.item(1, "d"))
      assert.equal("e", Names.faction(1, "e"))
      assert.is_false(Names.known("faction", 1))
      assert.is_false(Names.known("npc", 1))
      assert.same({}, env.errors)
    end)
  end)
end)

-- Task 4: every display site takes its quest, NPC, zone and item names from UI/Names.lua, with
-- the data name as the fallback; marking on a non-English client waits for the client's name.
describe("game names at the display sites", function()
  local DE = { GetLocale = function() return "deDE" end }
  local NO_GUIDE = { settings = { guide = false } } -- nothing shown or asked for at login
  local SHAYA, SHAYA_DE = "Sentinel Shaya", "Schildwache Shaya" -- quest 4763's giver (NPC 3649)
  local QNAME = "The Blackwood Corrupted" -- quest 4763
  local BLACKWOOD, BLACKWOOD_DE = "The Blackwood Corrupted", "Die verderbten Schwarzholzfurbolgs"

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    if opts.globals == nil then opts.globals = DE end
    opts.chardb = opts.chardb or NO_GUIDE
    local ns, env, fake, out = ui.load(opts)
    fake.useQuestTitles()
    fake.useClock()
    return ns, env, fake, out
  end

  -- The game caches the NPC; a second later the prefetch watcher asks again and the name arrives.
  local function npcArrives(ns, fake, id, name)
    fake.npcNames[id] = name
    fake.advance(1)
    local w = ns.UI.Names.watcher
    if w:IsShown() then w:GetScript("OnUpdate")(w, 1) end
    fake.flush()
  end

  -- The game loads a quest title it was asked for.
  local function titleArrives(ns, fake, id, title)
    fake.questTitles[id] = title
    ns.Events.dispatch("QUEST_DATA_LOAD_RESULT", id, true)
    fake.flush()
  end

  local function has(list, v)
    for _, x in ipairs(list) do if x == v then return true end end
    return false
  end

  -- The tooltip's mark lines: those that start like the active language's
  -- "Shift+click: mark %s %s" (its text before the NPC's name).
  local function shiftLines(ns, fake)
    local prefix = ns.Locale.format("Shift+click: mark %s %s", "\1", "\2"):match("^(.-)[\1\2]")
    assert(prefix and prefix ~= "", "the mark line has no text before its first argument")
    local found = {}
    for _, l in ipairs(fake.tooltip.lines) do
      if tostring(l[1]):sub(1, #prefix) == prefix then found[#found + 1] = l[1] end
    end
    return found
  end

  local function tipText(fake)
    local parts = {}
    for _, l in ipairs(fake.tooltip.lines) do parts[#parts + 1] = tostring(l[1]) .. " | " .. tostring(l.right) end
    return table.concat(parts, "\n")
  end

  describe("Mark.markable(name, npcID)", function()
    it("on a German client: false until the client knows the NPC, then only for its name", function()
      local ns, env, fake = load()
      local Mark = ns.UI.Mark
      assert.is_false(Mark.markable(SHAYA, 3649))
      assert.is_false(Mark.markable(SHAYA, nil)) -- no NPC ID (an item's drop source): never
      fake.npcNames[3649] = SHAYA_DE
      fake.advance(1)
      assert.is_true(Mark.markable(SHAYA_DE, 3649))
      assert.is_false(Mark.markable(SHAYA, 3649)) -- /targetexact needs the client's name
      assert.is_false(Mark.markable("a;b", 3649))
      assert.same({}, env.errors)
    end)

    it("on an English client: as before, with no lookup", function()
      local ns, env, fake = load({ globals = false })
      local Mark = ns.UI.Mark
      assert.is_true(Mark.markable(SHAYA, 3649))
      assert.is_true(Mark.markable(SHAYA, nil))
      assert.is_false(Mark.markable("a;b", 3649))
      assert.equal(0, fake.npcAsks)
    end)
  end)

  it("the book's quest row and detail title show the German quest title once it is known", function()
    -- "Your route" collapsed: 4763 stays a row of its section (0.6.1 Task 14)
    local ns, env, fake = load({ chardb = { settings = { guide = false }, collapsed = { route = true } } })
    ns.UI.open()
    assert.equal(BLACKWOOD, fake.rowFrame(4763).laQuest.title:GetText())
    assert.is_true(has(fake.questRequests, 4763))
    titleArrives(ns, fake, 4763, BLACKWOOD_DE)
    -- the open page refreshes on its own
    assert.equal(BLACKWOOD_DE, fake.rowFrame(4763).laQuest.title:GetText())
    ns.UI.openQuest(4763)
    assert.equal(BLACKWOOD_DE, ns.UI.RouteView.detail.parts.head.title:GetText())
    assert.same({}, env.errors)
  end)

  it("the book shows German NPC and zone names", function()
    local ns, env, fake = load({ patch = function(d)
      -- Darkshore's walk south becomes a boat to Ashenvale: the zone card's reason names it
      d.zones[1439].links[1] = { to = 1440, kind = "boat", x = 45, y = 90, label = "boat to Ashenvale" }
    end })
    fake.zoneNames[1439], fake.zoneNames[1440] = "Dunkelküste", "Eschental"
    fake.npcNames[3649] = SHAYA_DE
    ns.Advisor.compute()
    ns.UI.open()
    local QI, db, state = ns.UI.QuestInfo, ns.Advisor.db, ns.Advisor.last.state
    assert.equal(ns.Locale.format("Turn in: %s", "Marine Tidehunter") .. " · " .. ns.Locale.format("%d yd", 134)
      .. " · " .. ns.Locale.format("~%s XP", "880"), QI.subLine(db, fake.row(4730), state))
    assert.truthy(QI.subLine(db, fake.row(4763), state):find(SHAYA_DE, 1, true))
    assert.truthy(QI.subLine(db, fake.row(1010), state):find("Eschental", 1, true))
    local m = ns.UI.Model.left(ns.Advisor.last.rec, state, db, ns.UI.playerInfo())
    local names, reasons = {}, {}
    for _, z in ipairs(m.zones) do names[z.mapID], reasons[z.mapID] = z.name, z.reason end
    assert.same({ [1439] = "Dunkelküste", [1440] = "Eschental", [1432] = "Loch Modan" }, names)
    assert.equal(ns.Locale.format("Alternative — boat to %s", "Eschental"), reasons[1440])
    assert.truthy(m.char.left:find("Dunkelküste", 1, true))
    -- the detail page: the giver box and the mini map's label
    ns.UI.openQuest(4763)
    local d = ns.UI.RouteView.detail
    assert.truthy(d.parts.giver.title:GetText():find(SHAYA_DE, 1, true))
    local mm = QI.miniMap(db, db:quest(4763), state)
    assert.equal(ns.Locale.format("Quest giver and turn-in: %s", SHAYA_DE), mm.points[1].label)
    assert.equal("Dunkelküste", mm.mapName)
    assert.same({}, env.errors)
  end)

  it("a zone reason that names a transport names the zone in the client's language", function()
    local function boat(d)
      d.zones[1439].links[1] = { to = 1440, kind = "boat", x = 45, y = 90, label = "boat to Ashenvale" }
    end
    for _, case in ipairs({ { false, "Ashenvale" }, { DE, "Eschental" } }) do
      local ns, env, fake = load({ globals = case[1], patch = boat })
      fake.zoneNames[1440] = "Eschental"
      ns.Advisor.compute()
      local rec, db, state = ns.Advisor.last.rec, ns.Advisor.db, ns.Advisor.last.state
      local z
      for _, x in ipairs(rec.zones) do if x.mapID == 1440 then z = x end end
      -- the engine formats the reason with the data name; the book re-names the zone
      assert.equal(ns.Locale.format("Alternative — boat to %s", "Ashenvale"), z.reason)
      assert.equal("boat", z.reasonVia)
      local want = ns.Locale.format("Alternative — boat to %s", case[2])
      local m = ns.UI.Model.left(rec, state, db, {})
      local card
      for _, c in ipairs(m.zones) do if c.mapID == 1440 then card = c end end
      assert.same({ case[2], want }, { card.name, card.reason })
      local found = false
      for _, l in ipairs(ns.Advisor.summaryLines(rec)) do
        if l:find(want, 1, true) and l:find(case[2] .. " (", 1, true) then found = true end
      end
      assert.is_true(found)
      assert.same({}, env.errors)
    end
  end)

  it("a map pin's tooltip shows the German names; the Shift+click line and cover only once known", function()
    local ns, env, fake = load({ worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    fake.flush() -- the compute the open map asked for, and its redraw
    local Mark = ns.UI.Mark
    local pin
    for _, p in ipairs(wm.pins) do
      for _, q in ipairs(p.entry.quests) do if q.id == 4763 then pin = p end end
    end
    fake.questTitles[4763] = BLACKWOOD_DE -- the client has this title already
    fake.shift = true
    fake.enter(pin)
    -- before the client has the NPC: the data name, no Shift+click line, no cover
    assert.truthy(tipText(fake):find(BLACKWOOD_DE, 1, true))
    assert.truthy(tipText(fake):find(SHAYA, 1, true))
    assert.same({}, shiftLines(ns, fake))
    assert.is_nil(Mark.covering(pin))
    -- the name arrives while the mouse is still on the pin: line and cover come without a reload
    npcArrives(ns, fake, 3649, SHAYA_DE)
    assert.equal(pin, fake.tooltip:GetOwner())
    assert.is_true(fake.tooltip:IsShown())
    assert.truthy(tipText(fake):find(SHAYA_DE, 1, true))
    assert.same({ ns.Locale.format("Shift+click: mark %s %s", SHAYA_DE, Mark.iconText(7)) }, shiftLines(ns, fake))
    local cover = Mark.covering(pin)
    assert.is_truthy(cover)
    assert.equal(Mark.macro(SHAYA_DE), cover:GetAttribute("*macrotext1"))
    assert.truthy(cover:GetAttribute("*macrotext1"):find("/targetexact " .. SHAYA_DE, 1, true))
    assert.same({}, env.errors)
  end)

  it("the section: the German name with [✖] once known; prefetched when the waypoint changes", function()
    local ns, env, fake = load()
    local Mark, box = ns.UI.Mark, ns.UI.Section.frame
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {},
      task = { actions = { { 4763, "pickup" } } } }, { quiet = true }))
    local asks = fake.npcAsks
    fake.flush()
    assert.is_true(asks > 0) -- asked for at once, before the box draws
    local line = box.lines[1]
    assert.is_true(box:IsShown())
    assert.equal(ns.Locale.format("Pick up %s from %s", QNAME, SHAYA), line.text:GetText())
    assert.is_false(line.iconFrame:IsShown())
    assert.is_nil(Mark.covering(line.icon))
    -- nothing else shows the NPC: the prefetch asks again and the box follows
    npcArrives(ns, fake, 3649, SHAYA_DE)
    assert.equal(ns.Locale.format("Pick up %s from %s", QNAME, SHAYA_DE), line.text:GetText())
    assert.is_true(line.iconFrame:IsShown())
    local cover = Mark.covering(line.icon)
    assert.is_truthy(cover)
    assert.equal(Mark.macro(SHAYA_DE), cover:GetAttribute("macrotext1"))
    fake.enter(cover)
    assert.equal(ns.Locale.format("Click: mark %s %s", SHAYA_DE, Mark.iconText()), fake.tooltip.lines[1][1])
    -- the quest's title follows when it loads
    titleArrives(ns, fake, 4763, BLACKWOOD_DE)
    assert.equal(BLACKWOOD_DE, box.title:GetText())
    assert.same({}, env.errors)
  end)

  it("the section asks for no names while its setting is off", function()
    local ns, env, fake = load()
    ns.Settings.set("taskBox", false)
    fake.flush()
    local asks = fake.npcAsks
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {},
      task = { actions = { { 4763, "pickup" } } } }, { quiet = true }))
    fake.flush()
    assert.equal(asks, fake.npcAsks)
    assert.is_false(has(fake.questRequests, 4763))
    assert.is_false(ns.UI.Names.watcher:IsShown())
    assert.is_false(ns.UI.Section.frame:IsShown())
    -- turned on: the box asks for its names and shows
    ns.Settings.set("taskBox", true)
    assert.is_true(fake.npcAsks > asks)
    assert.is_true(ns.UI.Names.watcher:IsShown())
    fake.flush()
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.same({}, env.errors)
  end)

  -- 0.6.1: the open book page asks ahead for the NPC names it shows (a hover is not needed).
  it("the open book page watches the NPC names it shows; they arrive without a hover", function()
    local ns, env, fake = load()
    local w = ns.UI.Names.watcher
    -- names read outside the book's render are not watched
    local db = ns.Advisor.db
    ns.UI.QuestInfo.placeName(db, db:quest(4763).giver)
    assert.is_false(w:IsShown())
    ns.UI.open()
    ns.UI.openQuest(4763) -- the detail page names Sentinel Shaya (NPC 3649)
    assert.is_true(w:IsShown())
    local d = ns.UI.RouteView.detail
    assert.truthy(d.parts.giver.title:GetText():find(SHAYA, 1, true))
    -- the game caches the NPC: the watcher asks again, and the open page follows
    npcArrives(ns, fake, 3649, SHAYA_DE)
    assert.truthy(d.parts.giver.title:GetText():find(SHAYA_DE, 1, true))
    assert.same({}, env.errors)
  end)

  it("on an English client the book watches nothing", function()
    local ns, env, fake = load({ globals = false })
    ns.UI.open()
    ns.UI.openQuest(4763)
    assert.is_false(ns.UI.Names.watcher:IsShown())
    assert.equal(0, fake.npcAsks)
    assert.same({}, env.errors)
  end)

  -- Fix round 1, M3: the box refreshes even when the prefetch fails.
  it("the section refreshes on a waypoint change even if the prefetch fails", function()
    local ns, env, fake = load()
    ui.spy(ns.Util, "prefetchName", function() error("boom") end)
    local refresh = ui.spy(ns.UI.Section, "refresh")
    -- a tracked quest: only the waypoint listeners hear of it (no waypoint event)
    fake.superTrackedQuest = 4763
    ns.MapPins.setTrackedTask(4763, { actions = { { 4763, "pickup" } } })
    assert.equal(1, refresh.n)
    fake.flush()
    assert.is_true(ns.UI.Section.frame:IsShown())
    assert.equal(ns.Locale.format("Pick up %s from %s", QNAME, SHAYA), ns.UI.Section.frame.lines[1].text:GetText())
    assert.same({}, env.errors)
  end)

  it("the task box model takes a name resolver and stays pure", function()
    local ns = load()
    local db = {
      quest = function(_, id) return ({ [1] = { id = 1, name = "Hunt", giver = { kind = 1, id = 100 },
        objectives = { { index = 1, kind = 1, id = 200, name = "Raider", count = 10 },
          { index = 2, kind = 3, id = 9, name = "Snuff", count = 5, from = { "Boss" }, fromKind = 1 } } } })[id] end,
      npc = function(_, id) return ({ [100] = { "Dughan" } })[id] end,
    }
    local DEUTSCH = { quest = { [1] = "Jagd" }, npc = { [100] = "Dughan (de)", [200] = "Plünderer" }, item = { [9] = "Schnupf" } }
    local function names(kind, id, fallback) return DEUTSCH[kind] and DEUTSCH[kind][id] or fallback end
    local m = ns.UI.TaskBox.model({ actions = { { 1, "objective" } } }, db, {}, function() end, names)
    assert.same({ title = "Jagd", lines = {
      { text = ns.Locale.format("Kill %s", "Plünderer"), progress = "0/10", mark = "Plünderer", markID = 200, done = false,
        questID = 1, objectiveIndex = 1 },
      { text = ns.Locale.format("Collect %s", "Schnupf"), progress = "0/5", sub = ns.Locale.format("Drops from: %s", "Boss"),
        mark = "Boss", done = false, questID = 1, objectiveIndex = 2,
        droppers = { "Boss" }, dropperIds = {}, droppersMore = false } } }, m)
    local p = ns.UI.TaskBox.model({ actions = { { 1, "pickup" } } }, db, {}, function() end, names)
    assert.same({ title = "Jagd", lines = { { text = ns.Locale.format("Pick up %s from %s", "Jagd", "Dughan (de)"), mark = "Dughan (de)",
      markID = 100, done = false } } }, p)
  end)

  it("a mini map marker gets its Shift+click line once the NPC is known", function()
    local ns, env, fake = load()
    local Mark = ns.UI.Mark
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local function giverMarker()
      return ns.UI.RouteView.detail.parts.map.markers[1]
    end
    fake.enter(giverMarker())
    assert.same({}, shiftLines(ns, fake))
    fake.shift = true
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
    assert.is_nil(Mark.covering(giverMarker()))
    -- the hover asked for the NPC; the name arrives and the page refreshes
    npcArrives(ns, fake, 3649, SHAYA_DE)
    fake.enter(giverMarker())
    assert.equal(ns.Locale.format("Quest giver and turn-in: %s", SHAYA_DE) .. " " .. ns.UI.Style.coords(37.4, 40.1),
      fake.tooltip.lines[1][1])
    assert.same({ ns.Locale.format("Shift+click: mark %s %s", SHAYA_DE, Mark.iconText(7)) }, shiftLines(ns, fake))
    local cover = Mark.covering(giverMarker())
    assert.is_truthy(cover)
    assert.equal(Mark.macro(SHAYA_DE), cover:GetAttribute("*macrotext1"))
    assert.same({}, env.errors)
  end)

  -- Fix round 1, M1: the marker under the mouse is not hovered again; the refresh that a
  -- name brings keeps it shown and updates its tooltip, line and cover in place.
  it("a mini map marker under the mouse gets its German tooltip, line and cover without a new hover", function()
    local ns, env, fake = load()
    local Mark = ns.UI.Mark
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.shift = true
    fake.enter(g)
    assert.same({}, shiftLines(ns, fake))
    assert.is_nil(Mark.covering(g))
    npcArrives(ns, fake, 3649, SHAYA_DE) -- no fake.enter after this
    assert.equal(g, fake.tooltip:GetOwner())
    assert.is_true(fake.tooltip:IsShown())
    assert.is_true(g:IsShown())
    assert.equal(ns.Locale.format("Quest giver and turn-in: %s", SHAYA_DE) .. " " .. ns.UI.Style.coords(37.4, 40.1),
      fake.tooltip.lines[1][1])
    assert.same({ ns.Locale.format("Shift+click: mark %s %s", SHAYA_DE, Mark.iconText(7)) }, shiftLines(ns, fake))
    local cover = Mark.covering(g)
    assert.is_truthy(cover)
    assert.equal(Mark.macro(SHAYA_DE), cover:GetAttribute("*macrotext1"))
    -- the cover follows the refreshed point: its validity check keeps it
    cover:GetScript("OnUpdate")(cover, 0.2)
    assert.equal(cover, Mark.covering(g))
    assert.same({}, env.errors)
  end)

  it("an English refresh of the same quest keeps the hovered marker's tooltip and cover", function()
    local ns, env, fake = load({ globals = false })
    local Mark = ns.UI.Mark
    ns.UI.open()
    ns.UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    local g = ns.UI.RouteView.detail.parts.map.markers[1]
    fake.shift = true
    fake.enter(g)
    local cover = Mark.covering(g)
    assert.is_truthy(cover)
    local before = g.point
    ns.Advisor.compute()
    assert.is_false(g.point == before) -- a new model
    assert.equal(g, fake.tooltip:GetOwner())
    assert.is_true(fake.tooltip:IsShown())
    assert.equal("Quest giver and turn-in: Sentinel Shaya " .. ns.UI.Style.coords(37.4, 40.1), fake.tooltip.lines[1][1])
    cover:GetScript("OnUpdate")(cover, 0.2)
    assert.equal(cover, Mark.covering(g))
    assert.equal(Mark.macro("Sentinel Shaya"), cover:GetAttribute("*macrotext1"))
    assert.same({}, env.errors)
  end)

  it("an item drop source has no NPC ID yet: no mark on a German client", function()
    local ns, env, fake = load()
    local QI = ns.UI.QuestInfo
    local point = { kind = "objective", objective = { kind = 3, id = 9, name = "Snuff", from = { "Gnoll Boss" }, fromKind = 1 } }
    local name, id = QI.markName(nil, point)
    assert.equal("Gnoll Boss", name)
    assert.is_nil(id)
    assert.is_false(ns.UI.Mark.markable(name, id))
    assert.same({}, env.errors)
  end)

  it("with fromIds a single NPC drop source shows its German name and is marked", function()
    local ns, env, fake = load()
    local QI, Mark = ns.UI.QuestInfo, ns.UI.Mark
    local o = { kind = 3, id = 9, name = "Snuff", from = { "Gnoll Boss" }, fromIds = { 77 }, fromKind = 1 }
    local point = { kind = "objective", objective = o }
    fake.npcNames[77] = "Gnoll-Boss"
    assert.equal(ns.Locale.format("Drops from: %s", "Gnoll-Boss"), QI.objectiveSources(o))
    local name, id = QI.markName(nil, point)
    assert.equal("Gnoll-Boss", name)
    assert.equal(77, id)
    assert.is_true(Mark.markable(name, id))
    assert.same({}, env.errors)
  end)

  it("with fromIds but the German name not yet known: English name, not markable", function()
    local ns = load()
    local o = { kind = 3, id = 9, name = "Snuff", from = { "Gnoll Boss", "Other" }, fromIds = { 77, 78 }, fromKind = 1 }
    assert.equal(ns.Locale.format("Drops from: %s", "Gnoll Boss, Other"), ns.UI.QuestInfo.objectiveSources(o))
    local name, id = ns.UI.QuestInfo.markName(nil, { kind = "objective", objective = {
      kind = 3, from = { "Gnoll Boss" }, fromIds = { 77 }, fromKind = 1 } })
    assert.equal("Gnoll Boss", name)
    assert.is_false(ns.UI.Mark.markable(name, id))
  end)

  it("the task box model gives the single-source mark its ID, and object sources stay as they are", function()
    local ns = load()
    local db = { quest = function(_, id) return ({ [1] = { id = 1, name = "Hunt", objectives = {
      { index = 1, kind = 3, id = 9, name = "Snuff", count = 5, from = { "Boss" }, fromIds = { 55 }, fromKind = 1 },
      { index = 2, kind = 3, id = 8, name = "Gem", count = 1, from = { "Crate" }, fromIds = { 6 }, fromKind = 2 } } } })[id] end }
    local names = function(kind, id, fallback) return kind == "npc" and id == 55 and "Chef" or fallback end
    local m = ns.UI.TaskBox.model({ actions = { { 1, "objective" } } }, db, {}, function() end, names)
    assert.equal(ns.Locale.format("Drops from: %s", "Chef"), m.lines[1].sub)
    assert.equal("Chef", m.lines[1].mark)
    assert.equal(55, m.lines[1].markID)
    assert.equal(ns.Locale.format("Found in: %s", "Crate"), m.lines[2].sub)
    assert.is_nil(m.lines[2].mark)
  end)

  -- Fix round 1, M2: Latin-1 and Cyrillic capitals fold for the search.
  describe("Util.fold", function()
    it("folds ASCII, Latin-1 À–Þ (not ×), Cyrillic А–Я and Ё; leaves everything else byte for byte", function()
      local ns = load({ globals = false })
      local fold = ns.Util.fold
      assert.equal("the blackwood", fold("The Blackwood"))
      assert.equal("àáâãäåæçèéêëìíîïðñòóôõö×øùúûüýþ", fold("ÀÁÂÃÄÅÆÇÈÉÊËÌÍÎÏÐÑÒÓÔÕÖ×ØÙÚÛÜÝÞ"))
      assert.equal("ß über élite", fold("ß ÜBER ÉLITE"))
      assert.equal("абвгдеёжзийклмнопрстуфхцчшщъыьэюя", fold("АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ"))
      assert.equal("кровь черного леса", fold("Кровь Черного леса"))
      assert.equal("暗夜精灵 어둠의 숲", fold("暗夜精灵 어둠의 숲"))
      assert.equal("ÿ œ", fold("ÿ œ")) -- small letters and other blocks stay
      assert.equal("Œ", fold("Œ"))
    end)
  end)

  it("search folds Cyrillic and Latin-1 capitals in titles and the query", function()
    local cases = {
      { "ruRU", "Кровь Черного леса", "кровь" },
      { "deDE", "Über die Schwarzholzfurbolgs", "über" },
      { "frFR", "Élite des Furbolgs", "élite" },
      { "frFR", "Élite des Furbolgs", "ÉLITE" },
    }
    for _, c in ipairs(cases) do
      local ns, env, fake = load({ globals = { GetLocale = function() return c[1] end } })
      fake.questTitles[4763] = c[2]
      local rows = ns.UI.Search.find(ns.Advisor.db, c[3], ns.Advisor.last.state)
      assert.equal(1, #rows, c[3])
      assert.equal(4763, rows[1].questID)
      assert.same({}, env.errors)
    end
    -- English: the same matches as before
    local ns = load({ globals = false })
    local db, state = ns.Advisor.db, ns.Advisor.last.state
    local rows, total = ns.UI.Search.find(db, "BLACKWOOD", state)
    assert.same({ 1, 4763 }, { total, rows[1].questID })
    local _, the = ns.UI.Search.find(db, "the", state)
    assert.equal(12, the) -- as string.lower found: every fixture title is ASCII
  end)

  it("search finds a quest by its German title and by its English title, without loading every quest", function()
    local ns, env, fake = load()
    fake.questTitles[4763] = BLACKWOOD_DE -- the client has this title already
    local db, state = ns.Advisor.db, ns.Advisor.last.state
    local function ids(rows)
      local out = {}
      for i, r in ipairs(rows) do out[i] = r.questID end
      return out
    end
    assert.same({ 4763 }, ids(ns.UI.Search.find(db, "schwarzholz", state)))
    assert.same({ 4763 }, ids(ns.UI.Search.find(db, "blackwood", state)))
    assert.same({}, fake.questRequests)
    assert.same({}, env.errors)
  end)

  it("chat lines name the quest and the zone in German", function()
    local ns, env, fake, out = load()
    fake.questTitles[4763] = BLACKWOOD_DE
    fake.zoneNames[1439] = "Dunkelküste"
    ns.UI.Menu.ignore(4763)
    assert.truthy(out[#out]:find(BLACKWOOD_DE, 1, true))
    ns.UI.Menu.unignore(4763)
    ns.UI.Nav.showQuest(4763)
    assert.is_true(ui.said(out, ns.Locale.format("Waypoint set: %s (%s %.1f, %.1f)", BLACKWOOD_DE, "Dunkelküste", 37.4, 40.1)))
    local summary = table.concat(ns.Advisor.summaryLines(ns.Advisor.last.rec), "\n")
    assert.truthy(summary:find("] " .. BLACKWOOD_DE, 1, true))
    assert.truthy(summary:find("Dunkelküste", 1, true))
    assert.same({}, env.errors)
  end)

  it("on an English client nothing is looked up anywhere", function()
    local ns, env, fake = load({ globals = false, worldMap = true })
    local hyper = ui.spy(env.C_TooltipInfo, "GetHyperlink")
    local titles = ui.spy(env.C_QuestLog, "GetTitleForQuestID")
    ns.UI.open()
    ns.UI.openQuest(4763)
    fake.enter(ns.UI.RouteView.detail.parts.map.markers[1])
    ns.UI.show({ kind = "search", query = "the" })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    for _, pin in ipairs(wm.pins) do fake.enter(pin); fake.leave(pin) end
    ns.MapPins.setWaypoint({ mapID = 1439, x = 37.4, y = 40.1, quests = {},
      task = { actions = { { 4763, "pickup" } } } }, { quiet = true })
    fake.flush()
    assert.equal(0, hyper.n + titles.n + fake.npcAsks)
    assert.same({}, fake.questRequests)
    assert.same({}, env.errors)
  end)
end)
