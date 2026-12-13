-- 1.12.0 (the owner, 2026-12-13): the guide page's "Your next steps" (each step's number in a
-- round badge, 3 to 10 of them), why the current step comes now, and the help page.
local ui = require("spec.helpers.ui")

describe("The guide page (1.12.0)", function()
  local ns, env, fake, view

  local function open(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    ns, env, fake = ui.load(opts)
    fake.flush()
    ns.UI.open()
    ns.UI.GuideView.open()
    for _ = 1, 20 do fake.flush() end
    view = ns.UI.GuideView.view
  end

  local function shownRows()
    local n = 0
    for _, r in ipairs(view.rows) do
      if r:IsShown() then n = n + 1 end
    end
    return n
  end

  it("lists the guide's steps from the current one, numbered in badges, as many as the setting asks", function()
    open()
    local target = ns.UI.Guide.target()
    assert.is_table(target)
    assert.equal("Your next steps", view.stepsHeading:GetText())
    local n = shownRows()
    assert.is_true(n >= 1 and n <= ns.Settings.number("sectionSteps"))
    local first = view.rows[1]
    assert.equal(tostring(target.label), first.title:GetText())
    assert.equal("1", first.number:GetText())
    assert.equal("Interface\\AddOns\\LevelingAdvisor\\Media\\StepBadge", first.badge:GetTexture())
    -- the first row says why, and the page's "Now" too
    assert.equal(ns.UI.Guide.why(), first.sub:GetText())
    assert.equal(ns.UI.Guide.why(), view.why:GetText())
    for i = 2, n do
      assert.equal(tostring(i), view.rows[i].number:GetText())
      assert.is_true(#view.rows[i].title:GetText() > 0)
      assert.is_true(#view.rows[i].sub:GetText() > 0)
    end
    -- GuideView.steps never gives more than it is asked for
    assert.is_true(#ns.UI.GuideView.steps(3) <= 3)
    assert.same({}, env.errors)
  end)

  it("a click on a step shows its place on the map", function()
    open()
    local shows = ui.spy(ns.UI.MapPulse, "show")
    local r = view.rows[1]
    r:GetScript("OnClick")(r)
    assert.equal(1, shows.n)
    assert.equal(ns.UI.Guide.target().mapID, shows.calls[1][1])
  end)

  it("says why in a plain sentence for the live route; nothing while the guide is off", function()
    open()
    assert.matches("^Part of your route through .+, in the order with the least walking%.$", ns.UI.Guide.why())
    ns.UI.Guide.setEnabled(false)
    fake.flush()
    assert.equal(0, #ns.UI.GuideView.steps(5))
    assert.equal(0, shownRows())
    assert.equal("No steps to show while the guide is off or paused, or has nothing to do.", view.stepsNote:GetText())
    assert.equal("", view.why:GetText())
  end)

  it("the section's block says why under its place", function()
    open()
    local f = ns.UI.Section.frame
    assert.is_true(fake.visible(f.why))
    assert.equal("Why: " .. ns.UI.Guide.why(), f.why:GetText())
  end)

  it("the switches explain themselves, and the help page opens and goes back", function()
    open()
    assert.equal("How the guide works", view.help:GetText())
    assert.equal("Find my place on the route", view.restart:GetText())
    local title, text = ns.UI.Guide.toggleTip()
    assert.equal("Guide: On", title)
    assert.equal(ns.UI.Guide.SWITCH_TIP, text)
    assert.is_true(#ns.UI.Guide.BEST_TIP > 100)
    view.help:GetScript("OnClick")(view.help)
    assert.equal("guideHelp", ns.UI.current().kind)
    ns.UI.back()
    assert.equal("guide", ns.UI.current().kind)
    assert.same({}, env.errors)
  end)

  it("aheadWhat words a zone ahead", function()
    open()
    local what = ns.UI.Guide.aheadWhat
    assert.equal("to level 17", what({ level = 17 }))
    assert.equal("hand in 3 quests", what({ errand = true, level = 21, turnins = 3, pickups = 1 }))
    assert.equal("dungeon run, around level 27", what({ dungeon = "BFD", level = 27 }))
  end)
end)
