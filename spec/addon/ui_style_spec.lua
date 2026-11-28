local ui = require("spec.helpers.ui")

describe("UI.Style", function()
  local ns, S, fake
  before_each(function()
    local _
    ns, _, fake = ui.load({ noData = true })
    S = ns.UI.Style
  end)

  it("colours and sizes", function()
    assert.same({ 0.20, 0.13, 0.05 }, S.INK)
    assert.same({ 0.40, 0.29, 0.14 }, S.INK_SOFT)
    assert.same({ 1.0, 0.82, 0.0 }, S.GOLD)
    assert.same({ 0.56, 0.89, 0.56 }, S.REASON)
    assert.same({ 0.23, 0.15, 0.07 }, S.LEATHER)
    assert.same({ 860, 620, 18, 382 }, { S.WIDTH, S.HEIGHT, S.PAGE_PAD, S.CONTENT_W })
  end)

  it("DIFFICULTY is the map pins' colour table", function()
    assert.equal(ns.MapPins.COLORS, S.DIFFICULTY)
    assert.same({
      grey = { 0.5, 0.5, 0.5 },
      green = { 0.25, 0.75, 0.25 },
      yellow = { 1.0, 0.82, 0.0 },
      orange = { 1.0, 0.5, 0.25 },
      red = { 1.0, 0.1, 0.1 },
    }, S.DIFFICULTY)
  end)

  it("number", function()
    assert.equal("7,030", S.number(7030))
    assert.equal("900", S.number(900))
    assert.equal("1,234,567", S.number(1234567))
    assert.equal("0", S.number(0))
    assert.equal("1,000", S.number(1000))
    assert.equal("100", S.number(99.6))
    assert.equal("-1,500", S.number(-1500))
  end)

  it("levels", function()
    assert.equal("10–20", S.levels(10, 20))
  end)

  it("coords", function()
    assert.equal("(37.4, 40.1)", S.coords(37.4, 40.1))
    assert.equal("(40.0, 40.0)", S.coords(40, 40))
  end)

  it("money", function()
    assert.equal("25s", S.money(2500))
    assert.equal("1g 24s 3c", S.money(12403))
    assert.equal("1g", S.money(10000))
    assert.equal("2g 5c", S.money(20005))
    assert.equal("7c", S.money(7))
    assert.equal("0c", S.money(0))
  end)

  -- Style.plural gave way to Locale.plural: its English forms, for the keys that replaced it
  it("plural (Locale.plural)", function()
    local P = ns.Locale.plural
    assert.equal("1 quest", P(1, "%d quests"))
    assert.equal("6 quests", P(6, "%d quests"))
    assert.equal("0 quests", P(0, "%d quests"))
    assert.equal("1 chain", P(1, "%d chains"))
    assert.equal("2 chains", P(2, "%d chains"))
    assert.equal("1 player", P(1, "%d players"))
    assert.equal("5 players", P(5, "%d players"))
    assert.equal("+1 point in Westfall", P(1, "+%d points in %s", 1, "Westfall"))
    assert.equal("+3 points in Westfall", P(3, "+%d points in %s", 3, "Westfall"))
    assert.equal("1 quest left", P(1, "%d quests left"))
    assert.equal("1 quest before this one", P(1, "%d quests before this one"))
    assert.is_nil(S.plural)
  end)

  it("text", function()
    local parent = fake.newFrame("Frame")
    local t = S.text(parent, "QuestFont", S.INK)
    assert.equal("FontString", t.kind)
    assert.equal(parent, t:GetParent())
    assert.equal("QuestFont", t.font)
    assert.same({ 0.20, 0.13, 0.05 }, { t.textColor[1], t.textColor[2], t.textColor[3] })
  end)

  it("heading", function()
    local parent = fake.newFrame("Frame")
    local h = S.heading(parent, "Recommended Zones")
    assert.equal("Recommended Zones", h:GetText())
    assert.equal("QuestTitleFont", h.font)
    assert.same({ 0.20, 0.13, 0.05 }, { h.textColor[1], h.textColor[2], h.textColor[3] })
    local rule = h.rule
    assert.equal(1, rule:GetHeight())
    assert.same({ 0.20, 0.13, 0.05, 0.35 }, rule.color)
    local p, rel, rp = rule:GetPoint(1)
    assert.same({ "TOPLEFT", h, "BOTTOMLEFT" }, { p, rel, rp })
  end)

  it("texture prefers the atlas", function()
    local parent = fake.newFrame("Frame")
    local t = S.texture(parent, "BACKGROUND", "QuestBG-Parchment", "Interface\\QuestFrame\\QuestBG")
    assert.equal("QuestBG-Parchment", t:GetAtlas())
    assert.equal("BACKGROUND", t.layer)
  end)

  it("texture falls back to the file without the atlas", function()
    local ns2, env2, fake2 = ui.load({ noData = true, noAtlas = true })
    local t = ns2.UI.Style.texture(fake2.newFrame("Frame"), "ARTWORK", "QuestBG-Parchment", "Interface\\QuestFrame\\QuestBG")
    assert.is_nil(t:GetAtlas())
    assert.equal("Interface\\QuestFrame\\QuestBG", t:GetTexture())
    local ns3, _, fake3 = ui.load({ noData = true, without = { "C_Texture" } })
    local t3 = ns3.UI.Style.texture(fake3.newFrame("Frame"), "ARTWORK", "QuestBG-Parchment", "file")
    assert.equal("file", t3:GetTexture())
    assert.same({}, env2.errors)
  end)

  it("button", function()
    local parent = fake.newFrame("Frame")
    local b = S.button(parent, "Back", 80)
    assert.equal("Button", b.kind)
    assert.equal("UIPanelButtonTemplate", b.template)
    assert.equal("Back", b:GetText())
    assert.same({ 80, 22 }, { b:GetWidth(), b:GetHeight() })
  end)

  describe("ink text has no drop shadow", function()
    local parent
    before_each(function() parent = fake.newFrame("Frame") end)

    it("ink on a GameFont has a 0,0 shadow and a clear shadow colour", function()
      local fs = S.text(parent, "GameFontNormalSmall", S.INK_SOFT)
      assert.same({ 0, 0 }, { fs:GetShadowOffset() })
      assert.same({ 0, 0, 0, 0 }, { fs:GetShadowColor() })
    end)

    it("a light colour keeps the font's shadow (the shadow APIs are not called)", function()
      local fs = S.text(parent, "GameFontNormal", S.GOLD)
      assert.is_nil(fs.shadowOffset)
      assert.is_nil(fs.shadowColor)
    end)

    it("QuestFont ink needs no shadow call", function()
      local fs = S.text(parent, "QuestFont", S.INK)
      assert.is_nil(fs.shadowOffset)
    end)

    it("a recoloured tag in ink loses the shadow and gets it back in a light colour", function()
      local fs = S.text(parent, "GameFontNormalSmall")
      assert.is_nil(fs.shadowOffset)
      S.setTextColor(fs, 0.45, 0.1, 0.1)
      assert.same({ 0, 0 }, { fs:GetShadowOffset() })
      assert.same({ 0.45, 0.1, 0.1 }, { fs:GetTextColor() })
      S.setTextColor(fs, 1, 0.82, 0)
      assert.same({ 1, -1 }, { fs:GetShadowOffset() })
    end)

    it("isInk uses relative luminance below 0.5", function()
      assert.is_true(S.isInk(S.INK))
      assert.is_true(S.isInk(S.INK_SOFT))
      assert.is_false(S.isInk(S.GOLD))
      assert.is_false(S.isInk(S.REASON))
    end)
  end)
end)
