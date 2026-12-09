local addon = require("spec.helpers.addon")

local function readToc()
  local f = assert(io.open("LevelingAdvisor/LevelingAdvisor.toc", "r"))
  local text = f:read("*a")
  f:close()
  local files, meta = {}, {}
  for line in text:gmatch("[^\r\n]+") do
    local k, v = line:match("^##%s*([%w]+):%s*(.-)%s*$")
    if k then meta[k] = v elseif not line:match("^%s*#") and line:match("%S") then
      files[#files + 1] = line:match("^%s*(.-)%s*$")
    end
  end
  return files, meta
end

local function engineFiles()
  local f = assert(io.open("spec/helpers/engine.lua", "r"))
  local text = f:read("*a")
  f:close()
  local block = text:match("local FILES = (%b{})")
  local out = {}
  for p in block:gmatch('"([^"]+)"') do out[#out + 1] = p end
  return out
end

describe("TOC", function()
  it("lists the engine in loader order", function()
    local files = readToc()
    local got = {}
    for _, f in ipairs(files) do
      local p = f:gsub("\\", "/")
      if p:match("^Engine/") or p == "Core/DB.lua" or p == "Core/Locale.lua" then got[#got + 1] = p end
    end
    assert.same(engineFiles(), got)
  end)

  it("lists data files before the engine", function()
    local files = readToc()
    local pos = {}
    for i, f in ipairs(files) do pos[f] = i end
    assert.is_true(pos["Data\\Meta.lua"] < pos["Data\\Quests.lua"])
    assert.is_true(pos["Data\\Quests.lua"] < pos["Core\\DB.lua"])
  end)

  it("lists the Core files in load order", function()
    local got = {}
    for _, f in ipairs((readToc())) do
      local n = f:match("^Core\\(.+)%.lua$")
      if n and n ~= "DB" then got[#got + 1] = n end
    end
    assert.same({ "Locale", "Util", "Init", "Settings", "Adapter", "TravelMemory", "Recorder", "Scheduler", "Export", "Advisor", "Ahead", "PlanRules", "PlanLegs", "Plan", "PlanRoute", "Slash", "Way", "JourneyWalks" }, got)
  end)

  it("files exist", function()
    for _, f in ipairs((readToc())) do
      if not f:match("^Data\\") then
        local h = io.open("LevelingAdvisor/" .. f:gsub("\\", "/"), "r")
        assert.is_truthy(h, f)
        if h then h:close() end
      end
    end
  end)
end)

describe("Init", function()
  local FILES = { "Core/Util.lua", "Core/Init.lua" }

  it("version matches the TOC", function()
    local ns = addon.load(FILES)
    local _, meta = readToc()
    assert.equals(meta.Version, ns.VERSION)
    assert.equals("16001", meta.Interface)
  end)

  it("migrate fills an empty db", function()
    local ns = addon.load(FILES)
    local db, chardb = ns.Init.migrate({}, {})
    assert.same({
      version = 1, settings = {}, window = {},
      recorder = { xp = {}, levels = {}, details = {}, accepted = {} },
    }, db)
    assert.same({ ignored = {}, collapsed = {} }, chardb)
  end)

  it("migrate keeps existing values", function()
    local ns = addon.load(FILES)
    local db, chardb = ns.Init.migrate(
      { settings = { elite = false }, recorder = { xp = { [1] = { [10] = 5 } } } },
      { ignored = { [7] = true } })
    assert.is_false(db.settings.elite)
    assert.equals(5, db.recorder.xp[1][10])
    assert.is_true(chardb.ignored[7])
    assert.same({}, db.recorder.levels)
  end)

  it("ready runs once after both events", function()
    local ns, env = addon.load(FILES)
    local calls = 0
    ns.Init.onReady(function() calls = calls + 1 end)
    ns.Events.dispatch("ADDON_LOADED", "Other")
    assert.is_nil(ns.db)
    ns.Events.dispatch("ADDON_LOADED", "LevelingAdvisor")
    assert.equals(0, calls)
    ns.Events.dispatch("PLAYER_LOGIN")
    ns.Events.dispatch("PLAYER_LOGIN")
    assert.equals(1, calls)
    assert.equals(1, ns.db.version)
    assert.equals(ns.db, env.LevelingAdvisorDB)
    assert.equals(ns.chardb, env.LevelingAdvisorCharDB)
  end)

  it("late onReady reports errors", function()
    local ns, env = addon.load(FILES)
    ns.Events.dispatch("ADDON_LOADED", "LevelingAdvisor")
    ns.Events.dispatch("PLAYER_LOGIN")
    ns.Init.onReady(function() error("late boom") end)
    assert.equals(1, #env.errors)
    assert.matches("late boom", env.errors[1])
  end)

  it("PLAYER_LOGIN without ADDON_LOADED still sets up", function()
    local ns = addon.load(FILES)
    local calls = 0
    ns.Init.onReady(function() calls = calls + 1 end)
    ns.Events.dispatch("PLAYER_LOGIN")
    ns.Events.dispatch("PLAYER_LOGIN")
    assert.equals(1, calls)
    assert.equals(1, ns.db.version)
  end)

  it("ADDON_LOADED after login becomes ready without PLAYER_LOGIN", function()
    local ns = addon.load(FILES, { IsLoggedIn = function() return true end })
    local calls = 0
    ns.Init.onReady(function() calls = calls + 1 end)
    ns.Events.dispatch("ADDON_LOADED", "LevelingAdvisor")
    assert.equals(1, calls)
    assert.equals(1, ns.db.version)
  end)

  it("migrate replaces non-table fields", function()
    local ns = addon.load(FILES)
    local db = ns.Init.migrate({ recorder = 5, settings = "x" }, { ignored = true })
    assert.same({ xp = {}, levels = {}, details = {}, accepted = {} }, db.recorder)
    assert.same({}, db.settings)
  end)

  it("skips an event the client does not know instead of failing", function()
    local ns, env = addon.load(FILES, {
      CreateFrame = function()
        local f = { events = {} }
        function f:RegisterEvent(e)
          if e == "NOT_AN_EVENT" then error("unknown event") end
          self.events[e] = true
        end
        function f:SetScript() end
        return f
      end,
    })
    local seen = 0
    assert.has_no.errors(function()
      ns.Events.on("NOT_AN_EVENT", function() seen = seen + 1 end)
      ns.Events.on("FOO", function() end)
    end)
    ns.Events.dispatch("NOT_AN_EVENT")
    assert.equals(1, seen)
  end)

  -- A unit event the client sends for one unit only never reaches Lua for the others.
  it("onUnit registers the event for that unit only, and dispatches like on", function()
    local ns, env = addon.load(FILES)
    local seen = {}
    ns.Events.onUnit("UNIT_FOO", "player", function(...) seen[#seen + 1] = { ... } end)
    assert.equals("player", env.frame.unitEvents.UNIT_FOO)
    assert.is_nil(env.frame.events.UNIT_FOO)
    env.frame.onEvent(env.frame, "UNIT_FOO", "player", 7)
    assert.same({ { "player", 7 } }, seen)
  end)

  it("onUnit falls back to every unit without RegisterUnitEvent, and skips an unknown event", function()
    local frame
    local ns = addon.load(FILES, {
      CreateFrame = function()
        frame = { events = {} }
        function frame:RegisterEvent(e) self.events[e] = true end
        function frame:SetScript() end
        return frame
      end,
    })
    assert.has_no.errors(function() ns.Events.onUnit("UNIT_FOO", "player", function() end) end)
    assert.is_true(frame.events.UNIT_FOO)
    local ns2 = addon.load(FILES, {
      CreateFrame = function()
        local f = { events = {} }
        function f:RegisterEvent() error("unknown event") end
        function f:RegisterUnitEvent() error("unknown event") end
        function f:SetScript() end
        return f
      end,
    })
    assert.has_no.errors(function() ns2.Events.onUnit("NOPE", "player", function() end) end)
  end)

  it("keeps handlers isolated and routes the frame's OnEvent", function()
    local ns, env = addon.load(FILES)
    local seen = {}
    ns.Events.on("FOO", function() error("boom") end)
    ns.Events.on("FOO", function(...) seen[#seen + 1] = { ... } end)
    assert.is_true(env.frame.events.FOO)
    env.frame.onEvent(env.frame, "FOO", 1, 2)
    assert.same({ { 1, 2 } }, seen)
    assert.equals(1, #env.errors)
  end)
end)

describe("Util", function()
  local U = addon.load({ "Core/Util.lua" }).Util

  it("npcIDFromGUID", function()
    assert.equals(3649, U.npcIDFromGUID("Creature-0-3770-1-17-3649-0000ABCDEF"))
    assert.is_nil(U.npcIDFromGUID("Player-1-0ABC"))
    assert.is_nil(U.npcIDFromGUID(nil))
  end)

  it("nonEmpty gives a non-empty string back, else nil", function()
    assert.equals("x", U.nonEmpty("x"))
    for _, v in ipairs({ "", 5, true, {} }) do assert.is_nil(U.nonEmpty(v)) end
    assert.is_nil(U.nonEmpty(nil))
  end)

  it("call and method are fail-soft", function()
    assert.equals(3, U.call(function(a, b) return a + b end, 1, 2))
    assert.is_nil(U.call(nil))
    assert.is_nil(U.call(function() error("x") end))
    local obj = { get = function(self, n) return self.v + n end, v = 1 }
    assert.equals(3, U.method(obj, "get", 2))
    assert.is_nil(U.method(obj, "missing"))
    assert.is_nil(U.method(nil, "get"))
  end)

  it("hasMethod: whether obj:name is a function, read fail-soft", function()
    local obj = { get = function() end, v = 1 }
    assert.is_true(U.hasMethod(obj, "get"))
    assert.is_false(U.hasMethod(obj, "v"))
    assert.is_false(U.hasMethod(obj, "missing"))
    assert.is_false(U.hasMethod(nil, "get"))
    assert.is_false(U.hasMethod("text", "len"))
    -- a table that refuses the index
    assert.is_false(U.hasMethod(setmetatable({}, { __index = function() error("no") end }), "get"))
  end)

  it("report sends an error to the error handler, fail-soft", function()
    local ns, env = addon.load({ "Core/Util.lua" })
    ns.Util.report("broke")
    assert.same({ "broke" }, env.errors)
    env.geterrorhandler = function() return function() error("handler broke") end end
    assert.has_no.errors(function() ns.Util.report("again") end)
    env.geterrorhandler = nil
    assert.has_no.errors(function() ns.Util.report("no handler") end)
  end)

  it("safe returns fn's results, or nil after an error it reports", function()
    local ns, env = addon.load({ "Core/Util.lua" })
    local a, b = ns.Util.safe(function(x, y) return x + y, x * y end, 2, 3)
    assert.same({ 5, 6 }, { a, b })
    assert.same({}, env.errors)
    assert.is_nil(ns.Util.safe(function() error("boom", 0) end))
    assert.same({ "boom" }, env.errors)
    assert.is_nil(ns.Util.safe(nil)) -- an optional handler that is not there
    assert.equals(1, #env.errors)
    assert.is_nil(ns.Util.safe(42)) -- a wrong registration still shows up
    assert.equals(2, #env.errors)
    assert.truthy(env.errors[2]:find("attempt to call", 1, true))
  end)

  it("placeName, zoneName and mapName: the one place-name helper", function()
    local ns, env = addon.load({ "Core/Util.lua" })
    local U = ns.Util
    local db = {
      npc = function(_, id) return ({ [7] = { "Marine Tidehunter" } })[id] end,
      zone = function(_, id) return ({ [1439] = { name = "Darkshore" } })[id] end,
    }
    assert.equals("Marine Tidehunter", U.placeName(db, { kind = 1, id = 7 }))
    assert.equals("Old Crate", U.placeName(db, { kind = 2, name = "Old Crate" }))
    assert.is_nil(U.placeName(db, { kind = 3, id = 7 }))
    assert.is_nil(U.placeName(db, nil))
    assert.equals("Shaya", U.placeName(db, { kind = 1, id = 7 }, function() return "Shaya" end))
    assert.equals("Marine Tidehunter", U.placeName(db, { kind = 1, id = 7 }, U.dataName))
    assert.equals("Darkshore", U.zoneName(db, 1439))
    assert.is_nil(U.zoneName(db, 1440))
    env.C_Map = { GetMapInfo = function(id) return id == 1440 and { name = "Ashenvale" } or nil end }
    assert.equals("Darkshore", U.mapName(db, 1439, "x"))
    assert.equals("Ashenvale", U.mapName(db, 1440, "x"))
    assert.equals("Ashenvale", U.mapName(nil, 1440))
    assert.equals("x", U.mapName(db, 1, "x"))
    assert.is_nil(U.mapName(db, nil))
  end)

  it("methodNumber: a method's result when it is a number", function()
    local U = addon.load({ "Core/Util.lua" }).Util
    local f = { GetWidth = function() return 140 end, GetName = function() return "x" end }
    assert.equals(140, U.methodNumber(f, "GetWidth"))
    assert.is_nil(U.methodNumber(f, "GetName"))
    assert.is_nil(U.methodNumber(f, "GetHeight"))
    assert.is_nil(U.methodNumber(nil, "GetWidth"))
  end)

  it("round1 rounds to one decimal", function()
    assert.equals(1.3, U.round1(1.26))
    assert.equals(2, U.round1(2))
  end)

  it("say prefixes the message", function()
    local ns, _, out = addon.load({ "Core/Util.lua" })
    ns.Util.say("hi")
    assert.same({ "|cffffd100Leveling Advisor:|r hi" }, out)
  end)

  it("inCombat reads InCombatLockdown as a boolean, false without the API", function()
    local ns, env = addon.load({ "Core/Util.lua" })
    env.InCombatLockdown = function() return 1 end
    assert.is_true(ns.Util.inCombat())
    env.InCombatLockdown = function() return nil end
    assert.is_false(ns.Util.inCombat())
    env.InCombatLockdown = nil
    assert.is_false(ns.Util.inCombat())
  end)

  -- The one guard for values the client may keep secret (0.7.0 Task 2 review). A secret value
  -- keeps its type, so the fake marks secrets by value.
  describe("secret values", function()
    local function load(secrets, o)
      o = o or {}
      local ns, env = addon.load({ "Core/Util.lua" })
      local function secret(v) return v ~= nil and secrets[v] == true end
      if not o.noIssecret then env.issecretvalue = secret end
      if not o.noCanaccess then env.canaccessvalue = function(v) return not secret(v) end end
      return ns.Util, env
    end

    it("isSecret asks issecretvalue and canaccessvalue; without them nothing is secret", function()
      local U = load({ [5] = true, hidden = true })
      assert.is_true(U.isSecret(5)); assert.is_true(U.isSecret("hidden"))
      assert.is_false(U.isSecret(6)); assert.is_false(U.isSecret(nil))
      U = load({ [5] = true }, { noIssecret = true })
      assert.is_true(U.isSecret(5)); assert.is_false(U.isSecret(6))
      U = load({ [5] = true }, { noCanaccess = true })
      assert.is_true(U.isSecret(5)); assert.is_false(U.isSecret(6))
      U = load({ [5] = true }, { noIssecret = true, noCanaccess = true })
      assert.is_false(U.isSecret(5))
    end)

    it("isSecret counts a check that fails or gives no answer as secret", function()
      local U, env = load({})
      env.issecretvalue = function() error("boom") end
      assert.is_true(U.isSecret(1))
      env.issecretvalue = function() return false end
      env.canaccessvalue = function() return nil end
      assert.is_true(U.isSecret(1))
    end)

    it("readable gives the value back unless it is secret", function()
      local U = load({ [5] = true })
      assert.equals(6, U.readable(6)); assert.equals("x", U.readable("x"))
      assert.is_nil(U.readable(5)); assert.is_nil(U.readable(nil))
    end)

    it("readableNumber gives a readable finite number, else nil", function()
      local U = load({ [5] = true })
      assert.equals(6, U.readableNumber(6)); assert.equals(-1.5, U.readableNumber(-1.5))
      assert.is_nil(U.readableNumber(5)); assert.is_nil(U.readableNumber("6"))
      assert.is_nil(U.readableNumber(0 / 0)); assert.is_nil(U.readableNumber(math.huge))
      assert.is_nil(U.readableNumber(-math.huge)); assert.is_nil(U.readableNumber(nil))
    end)
  end)
end)
