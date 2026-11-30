-- When a Turn-in journey can start (0.7.0 Task 6; spec Goal 1): a quest of the log is complete
-- with a known turn-in place. The entry points themselves, "Turn in finished quests" and
-- "Resume leveling guide" in the book, the menus and /advisor journey [stop], are 0.8.0's
-- (spec/addon/guide_modes_spec.lua).
local ui = require("spec.helpers.ui")

local withDone = ui.withDone


describe("journey entry points", function()
  local ns, env, fake, out

  local function load(state)
    ns, env, fake, out = ui.load({ state = state })
    fake.flush()
  end
  local function btn(label) return fake.find(function(w) return w.kind == "Button" and w.text == label end) end
  local function item(label)
    for _, b in ipairs(fake.menu and fake.menu.buttons or {}) do if b.label == label then return b end end
  end

  describe("Journey.available", function()
    before_each(function() load(withDone({})) end)

    it("needs a complete quest with a turn-in point", function()
      load(withDone({ 965 }))
      local A = ns.Advisor
      assert.is_true(ns.UI.Journey.available(A.last.state, A.db))
      load(ui.with("S18", { log = {} }))
      assert.is_false(ns.UI.Journey.available(ns.Advisor.last.state, ns.Advisor.db))
      assert.is_false(ns.UI.Journey.available(nil, nil))
    end)

    -- a data stub: quest(id) -> the table given
    local function data(q) return { quest = function() return q end } end
    local WITH = { turnIn = { mapID = 1439, x = 50, y = 50 } }
    it("an incomplete quest with a turn-in point is not enough", function()
      assert.is_false(ns.UI.Journey.available({ log = { [1] = { complete = false } } }, data(WITH)))
      assert.is_true(ns.UI.Journey.available({ log = { [1] = { complete = true } } }, data(WITH)))
    end)
    it("a complete quest without a turn-in point is not enough", function()
      assert.is_false(ns.UI.Journey.available({ log = { [1] = { complete = true } } }, data({})))
    end)
    it("a complete quest whose turn-in has no coordinates is not enough", function()
      assert.is_false(ns.UI.Journey.available({ log = { [1] = { complete = true } } },
        data({ turnIn = { mapID = 1439 } })))
    end)
  end)

  -- Final review A2 I1: an update applied with a /reload only leaves the files new in 0.7.0
  -- unloaded; the files that were there before guard every use of them.
  describe("an update loaded without the files new in 0.7.0", function()
    local NEW_FILES = { "Engine/Journey.lua", "Core/TravelMemory.lua", "UI/Journey.lua", "UI/JourneyMap.lua",
      "UI/Section.lua", "UI/Compass.lua" }

    it("opens the book with no journey button, and the guide, menu and commands work", function()
      ns, env, fake, out = ui.withoutFiles(NEW_FILES, ui.load, { state = withDone({ 965 }), minimap = true })
      fake.flush()
      assert.is_nil(ns.UI.Journey)
      ns.UI.open()
      local b = btn("Turn in finished quests")
      assert.is_true(b == nil or not b:IsShown())
      assert.is_truthy(btn("Guide: On"))
      -- the guide's changes refresh the book's row
      ns.UI.Guide.setEnabled(false)
      assert.is_truthy(btn("Guide: Off"))
      -- Resume leveling guide turns it back on, with no journey to stop
      assert.is_true(btn("Resume leveling guide"):IsShown())
      fake.click(btn("Resume leveling guide"), "LeftButton")
      assert.is_true(ns.UI.Guide.enabled())
      assert.is_false(btn("Resume leveling guide"):IsShown())
      fake.flush()
      ns.UI.Menu.openGuide(nil)
      assert.is_nil(item("Turn in finished quests"))
      assert.is_truthy(item("Settings"))
      ns.Slash.handle("journey")
      assert.is_true(ui.said(out, "The turn-in route is not available."))
      ns.Slash.handle("tracker reset")
      assert.is_true(ui.said(out, "The Leveling Advisor section is not available."))
      ns.Slash.handle("compass reset")
      assert.is_true(ui.said(out, "The compass is not available."))
      ns.Slash.handle("debug")
      assert.same({}, env.errors)
    end)
  end)
end)
