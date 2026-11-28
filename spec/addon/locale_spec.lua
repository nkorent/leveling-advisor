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
