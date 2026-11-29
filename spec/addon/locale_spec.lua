local H = require("spec.helpers.engine")
local ui = require("spec.helpers.ui")

describe("Locale core", function()
  local ns, Locale
  before_each(function()
    ns = H.load()
    Locale = ns.Locale
  end)

  it("resolves locales", function()
    assert.equals("es", Locale._resolve("esES"))
    assert.equals("es", Locale._resolve("esMX"))
    assert.equals("enUS", Locale._resolve("enGB"))
    assert.equals("enUS", Locale._resolve("itIT"))
    assert.equals("enUS", Locale._resolve(nil))
    for _, c in ipairs({ "deDE", "frFR", "ptBR", "ruRU", "koKR", "zhTW", "zhCN" }) do
      assert.equals(c, Locale._resolve(c))
    end
  end)

  it("is enUS when GetLocale is absent, and honours a GetLocale global", function()
    assert.equals("enUS", Locale.code)
    local ns2 = ui.load({ globals = { GetLocale = function() return "ruRU" end } })
    assert.equals("ruRU", ns2.Locale.code)
  end)

  it("falls back to the key", function()
    assert.equals("Talk to %s", ns.L["Talk to %s"])
  end)

  it("format with positional placeholders", function()
    Locale._use("deDE")
    Locale.register("deDE", { ["%s of %d"] = "%2$d von %1$s", ["100%% %s"] = "%1$s zu 100%%" })
    assert.equals("3 von A", Locale.format("%s of %d", "A", 3))
    assert.equals("A zu 100%", Locale.format("100%% %s", "A"))
    assert.equals("Hi Bob 7", Locale.format("Hi %s %d", "Bob", 7))
    assert.equals("1.5", Locale.format("%.1f", 1.5))
  end)

  it("plural rules: English", function()
    assert.equals("1 quest", Locale.plural(1, "%d quests"))
    assert.equals("2 quests", Locale.plural(2, "%d quests"))
    assert.equals("0 quests", Locale.plural(0, "%d quests"))
    assert.equals("1,200 quests", Locale.plural(1200, "%d quests"))
  end)

  it("plural rules: Russian", function()
    Locale._use("ruRU")
    Locale.register("ruRU", { ["%d quests"] = { one = "%d задание", few = "%d задания", many = "%d заданий" } })
    local want = { [1] = "задание", [2] = "задания", [5] = "заданий", [11] = "заданий",
      [21] = "задание", [22] = "задания", [25] = "заданий", [111] = "заданий" }
    for n, w in pairs(want) do
      assert.equals(n .. " " .. w, Locale.plural(n, "%d quests"))
    end
  end)

  it("plural rules: French and Chinese", function()
    Locale._use("frFR")
    Locale.register("frFR", { ["%d quests"] = { one = "%d quête", other = "%d quêtes" } })
    assert.equals("0 quête", Locale.plural(0, "%d quests"))
    assert.equals("1 quête", Locale.plural(1, "%d quests"))
    assert.equals("2 quêtes", Locale.plural(2, "%d quests"))
    Locale._use("zhCN")
    Locale.register("zhCN", { ["%d quests"] = { other = "%d 个任务" } })
    for _, n in ipairs({ 0, 1, 2, 11 }) do
      assert.equals(n .. " 个任务", Locale.plural(n, "%d quests"))
    end
  end)

  it("plural with more arguments formats the chosen form", function()
    assert.equals('1 quest for "wolf"', Locale.plural(1, '%d quests for "%s"', 1, "wolf"))
    assert.equals('6 quests for "wolf"', Locale.plural(6, '%d quests for "%s"', 6, "wolf"))
    Locale._use("ruRU")
    Locale.register("ruRU", { ['%d quests for "%s"'] = {
      one = "%2$s: %1$d задание", few = "%2$s: %1$d задания", many = "%2$s: %1$d заданий" } })
    assert.equals("wolf: 21 задание", Locale.plural(21, '%d quests for "%s"', 21, "wolf"))
    assert.equals("wolf: 22 задания", Locale.plural(22, '%d quests for "%s"', 22, "wolf"))
    assert.equals("wolf: 11 заданий", Locale.plural(11, '%d quests for "%s"', 11, "wolf"))
  end)

  it("plural with more arguments groups a count given as Locale.number", function()
    assert.equals("+1,234 points in Westfall",
      Locale.plural(1234, "+%d points in %s", Locale.number(1234), "Westfall"))
    assert.equals("+1 point in Westfall", Locale.plural(1, "+%d points in %s", Locale.number(1), "Westfall"))
    -- a count passed as it is stays as it is
    assert.equals('Showing 50 of 1234 quests for "the"',
      Locale.plural(1234, 'Showing %d of %d quests for "%s"', 50, 1234, "the"))
    Locale._use("ruRU")
    Locale.register("ruRU", { ["+%d points in %s"] = {
      one = "%2$s: +%1$d точка", few = "%2$s: +%1$d точки", many = "%2$s: +%1$d точек" } })
    assert.equals("Вестфолл: +1,234 точки", Locale.plural(1234, "+%d points in %s", Locale.number(1234), "Вестфолл"))
    assert.equals("Вестфолл: +1,221 точка", Locale.plural(1221, "+%d points in %s", Locale.number(1221), "Вестфолл"))
    assert.equals("Вестфолл: +5 точек", Locale.plural(5, "+%d points in %s", Locale.number(5), "Вестфолл"))
  end)

  it("format keeps string.format's conversions on the hand path", function()
    Locale._use("deDE")
    Locale.register("deDE", { ["%s at %.1f, %.1f (%d)"] = "%4$d: %1$s bei %2$.1f, %3$.1f" })
    assert.equals("7: Bob bei 37.4, 40.1", Locale.format("%s at %.1f, %.1f (%d)", "Bob", 37.44, 40.06, 7))
    assert.equals("50%", Locale.format("%d%%", 50))
  end)

  it("a positional translation that names a missing argument gives the English key, formatted", function()
    Locale._use("deDE")
    Locale.register("deDE", {
      ["%s of %d"] = "%3$d von %1$s",
      ['%d quests for "%s"'] = { one = "%3$s: %1$d Quest", other = "%3$s: %1$d Quests" },
    })
    assert.equals("A of 3", Locale.format("%s of %d", "A", 3))
    assert.equals('1 quest for "wolf"', Locale.plural(1, '%d quests for "%s"', 1, "wolf"))
    assert.equals('6 quests for "wolf"', Locale.plural(6, '%d quests for "%s"', 6, "wolf"))
    -- every argument there: the translation itself
    Locale.register("deDE", { ["%s and %s"] = "%2$s und %1$s" })
    assert.equals("B und A", Locale.format("%s and %s", "A", "B"))
  end)

  it("format on a plural key gives its other form, not an error", function()
    assert.equals("3 quests", Locale.format("%d quests", 3))
    Locale._use("deDE")
    Locale.register("deDE", { ["%d quests"] = { one = "%d Quest", other = "%d Quests" } })
    assert.equals("1 Quests", Locale.format("%d quests", 1))
    Locale._use("ruRU")
    Locale.register("ruRU", { ["%d quests"] = { one = "%d задание", few = "%d задания", many = "%d заданий" } })
    assert.equals("5 заданий", Locale.format("%d quests", 5)) -- Russian has no other: its many
  end)

  it("plural fills the count, not a %%d, and an escaped %% shows as %", function()
    Locale._use("deDE")
    Locale.register("deDE", { ["%d done"] = { one = "%%d: %d erledigt", other = "%d erledigt (100%%)" } })
    assert.equals("%d: 1 erledigt", Locale.plural(1, "%d done"))
    assert.equals("4 erledigt (100%)", Locale.plural(4, "%d done"))
    assert.equals("1,200 erledigt (100%)", Locale.plural(1200, "%d done"))
  end)

  it("positional conversions: s, d, i, f, g and x; any other gives the English key", function()
    Locale._use("deDE")
    Locale.register("deDE", {
      ["%s %d %i %.1f %g %x"] = "%6$x %5$g %4$.1f %3$i %2$d %1$s",
      ["%s at %d"] = "%2$q bei %1$s",
    })
    assert.equals("ff 2.5 1.3 9 8 A", Locale.format("%s %d %i %.1f %g %x", "A", 8, 9, 1.26, 2.5, 255))
    assert.equals("Bob at 7", Locale.format("%s at %d", "Bob", 7))
    -- a count given as a string (Locale.number) prints as it is through %i too
    Locale.register("deDE", { ["+%i points in %s"] = { one = "%2$s: +%1$i Punkt", other = "%2$s: +%1$i Punkte" } })
    assert.equals("Westfall: +1,234 Punkte",
      Locale.plural(1234, "+%i points in %s", Locale.number(1234), "Westfall"))
  end)

  it("a key's @@ context is never shown", function()
    assert.equals("Level %s", ns.L["Level %s@@a level range"])
    assert.equals("Level 22–28", Locale.format("Level %s@@a level range", "22–28"))
    Locale._use("deDE")
    Locale.register("deDE", { ["Level %s@@a level range"] = "Stufe %s" })
    assert.equals("Stufe 1–2", Locale.format("Level %s@@a level range", "1–2"))
    assert.equals("Level 5", Locale.format("Level %s", 5))
  end)

  it("plural falls back to English when untranslated", function()
    Locale._use("ruRU")
    assert.equals("5 quests", Locale.plural(5, "%d quests"))
    assert.equals("1 quest", Locale.plural(1, "%d quests"))
  end)

  it("register keeps only the active code", function()
    Locale.register("deDE", { Hello = "Hallo" })
    assert.equals("Hello", ns.L.Hello)
    Locale._use("deDE")
    Locale.register("deDE", { Hello = "Hallo" })
    Locale.register("frFR", { Hello = "Bonjour" })
    assert.equals("Hallo", ns.L.Hello)
  end)

  it("number uses BreakUpLargeNumbers when present", function()
    assert.equals("7,030", Locale.number(7030))
    assert.equals("-1,234", Locale.number(-1234))
    assert.equals("0", Locale.number(nil))
    _G.BreakUpLargeNumbers = function(n) return "<" .. n .. ">" end
    local ok, got = pcall(Locale.number, 7030)
    _G.BreakUpLargeNumbers = nil
    assert.is_true(ok)
    assert.equals("<7030>", got)
  end)
end)

---------------------------------------------------------------------------
-- A load without Core/Locale.lua (an update from 0.5 without a restart, some specs,
-- tools/make-export-fixture.lua): one English fallback, Core/Util.lua's, serves every
-- file, the engine too (it loads before Util and reads ns.L / ns.Locale when it makes text).
---------------------------------------------------------------------------
describe("Locale fallback without Core/Locale.lua", function()
  local addon = require("spec.helpers.addon")
  local ENGINE = {
    "Core/DB.lua", "Engine/Tuning.lua", "Engine/Difficulty.lua", "Engine/XP.lua", "Engine/Geo.lua",
    "Engine/Eligibility.lua", "Engine/Unlock.lua", "Engine/Hubs.lua", "Engine/Travel.lua",
    "Engine/Candidates.lua", "Engine/ZoneScore.lua", "Engine/Sections.lua", "Engine/Dungeons.lua",
    "Engine/Route.lua", "Engine/RouteImprove.lua", "Engine/Engine.lua",
  }

  local function read(rel)
    local f = assert(io.open("LevelingAdvisor/" .. rel, "r"))
    local s = f:read("*a")
    f:close()
    return s
  end

  it("only Core/Util.lua builds one; the engine files have no copy", function()
    for _, rel in ipairs(ENGINE) do
      local src = read(rel)
      assert.is_nil(src:find("ns%.L%s+or"), rel .. " has its own L fallback")
      assert.is_nil(src:find("ns%.Locale%s+or"), rel .. " has its own Locale fallback")
    end
    assert.truthy(read("Core/Util.lua"):find("ns.Locale = {", 1, true))
  end)

  it("the engine's text is English through Util's fallback, Util loaded after the engine", function()
    local files = {}
    for i, f in ipairs(ENGINE) do files[i] = f end
    files[#files + 1] = "Core/Util.lua"
    local ns = addon.load(files)
    assert.equals("Alternative — boat to Wetlands", ns.ZoneScore.transportReason("boat", "Wetlands"))
    assert.equals("Best at 20 — 5 quests to do", ns.Dungeons.reasonFor(20, 5))
    assert.equals("Best at 20 — All quests done", ns.Dungeons.reasonFor(20, 0, true))
    assert.equals("Best at 20", ns.Dungeons.reasonFor(20, 0, false))
    assert.equals("Level 5", ns.Locale.format("Level %s@@a level range", 5))
    assert.equals("2 quests", ns.Locale.plural(2, "%d quests"))
    assert.equals('2 quests for "wolf"', ns.Locale.plural(2, '%d quests for "%s"', 2, "wolf"))
    assert.equals("enUS", ns.Locale.code)
  end)

  it("Util loaded first: the same fallback", function()
    local files = { "Core/Util.lua" }
    for _, f in ipairs(ENGINE) do files[#files + 1] = f end
    local ns = addon.load(files)
    assert.equals("Alternative — tram to Ironforge", ns.ZoneScore.transportReason("tram", "Ironforge"))
    assert.equals("Not in combat: try again after the fight.", ns.Util.COMBAT_MSG)
  end)
end)
