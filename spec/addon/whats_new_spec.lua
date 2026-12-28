-- 1.12.0 (the owner, 2026-12-13): the "What's new" window (UI/WhatsNew.lua), once after an update,
-- and /advisor news.
local ui = require("spec.helpers.ui")

local PEW = "PLAYER_ENTERING_WORLD"

local function load(db, opts)
  opts = opts or {}
  opts.state = "S18"
  opts.db = db
  local ns, env, fake, out = ui.load(opts)
  fake.flush()
  return ns, env, fake, out
end

local function window(fake) return fake.named("LevelingAdvisorWhatsNew") end
local function shown(fake)
  local w = window(fake)
  return w ~= nil and w:IsShown() == true
end

-- The shown items' titles.
local function titles(fake)
  local out = {}
  for _, pair in ipairs(window(fake).items) do
    if pair[1]:IsShown() then out[#out + 1] = pair[1]:GetText() end
  end
  return out
end

describe("What's new", function()
  it("since: the items of the releases newer than the one seen, newest first, six at most", function()
    local ns = load({ tourSeen = true, newsSeen = "0.0.0" })
    local W = ns.WhatsNew
    local all, version = W.since(nil)
    assert.equal("1.15.0", version)
    assert.equal(6, #all)
    assert.equal("More quests, and better places for them", all[1][1])
    assert.equal("The optimised route was updated", all[2][1])
    assert.equal("Quest places from the game's map", all[3][1])
    assert.equal("The needed item comes first", all[4][1])
    assert.equal("Quest where you want", all[5][1])
    assert.equal("A better-looking news window", all[6][1])
    assert.equal(6, #W.since("1.13.0"))
    assert.equal(5, #W.since("1.13.1"))
    assert.equal(4, #W.since("1.14.0"))
    assert.equal(3, #W.since("1.14.1"))
    assert.equal(2, #W.since("1.14.2"))
    local some = W.since("1.11.1")
    assert.equal(6, #some)
    assert.equal(6, #W.since("1.12.0"))
    assert.same({}, (W.since(ns.VERSION)))
    assert.same({}, (W.since("9.0.0")))
    for _, item in ipairs(all) do
      assert.is_true(#item[1] > 0 and #item[2] > 40, item[1])
    end
  end)

  it("shows once after an update with what is new since the version last seen", function()
    local db = { tourSeen = true, newsSeen = "1.11.1" }
    local ns, env, fake = load(db)
    ns.Events.dispatch(PEW)
    assert.is_false(shown(fake)) -- a few seconds after the player enters the world
    fake.flush()
    assert.is_true(shown(fake))
    -- six at most: the oldest of 1.12.0's are left out
    assert.same({ "More quests, and better places for them", "The optimised route was updated",
      "Quest places from the game's map", "The needed item comes first", "Quest where you want",
      "A better-looking news window" }, titles(fake))
    assert.equal("Version " .. ns.VERSION, window(fake).version:GetText())
    assert.equal(ns.VERSION, ns.db.newsSeen)
    window(fake).close:GetScript("OnClick")(window(fake).close)
    assert.is_false(shown(fake))
    assert.same({}, env.errors)
  end)

  it("a player from before the window sees the latest items; one up to date sees nothing", function()
    local db = { tourSeen = true }
    local ns, _, fake = load(db)
    ns.Events.dispatch(PEW)
    fake.flush()
    assert.is_true(shown(fake))
    assert.equal(6, #titles(fake))

    db = { tourSeen = true }
    ns, _, fake = load(db)
    ns.db.newsSeen = ns.VERSION
    ns.Events.dispatch(PEW)
    fake.flush()
    assert.is_false(shown(fake))
  end)

  it("a new install gets the welcome window, not the news", function()
    local db = {}
    local ns, _, fake = load(db)
    ns.Events.dispatch(PEW)
    fake.flush()
    assert.is_false(shown(fake))
    assert.equal(ns.VERSION, ns.db.newsSeen)
    assert.is_true(fake.named("LevelingAdvisorTourWelcome"):IsShown())
  end)

  it("waits for the end of a fight", function()
    local db = { tourSeen = true, newsSeen = "1.11.1" }
    local combat = true
    local ns, _, fake = load(db, { globals = { InCombatLockdown = function() return combat end } })
    ns.Events.dispatch(PEW)
    fake.flush()
    assert.is_false(shown(fake))
    assert.equal("1.11.1", ns.db.newsSeen)
    combat = false
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.is_true(shown(fake))
    assert.equal(ns.VERSION, ns.db.newsSeen)
  end)

  it("/advisor news shows the latest items again", function()
    local db = { tourSeen = true }
    local ns, env, fake = load(db)
    ns.db.newsSeen = ns.VERSION
    env.SlashCmdList.LEVELINGADVISOR("news")
    assert.is_true(shown(fake))
    assert.equal(6, #titles(fake))
    assert.same({}, env.errors)
  end)

  -- 1.13.1 (the owner, 2026-12-13: the look of Player Codex's windows): the game's own frame.
  describe("as a stock frame of the game", function()
    -- CreateFrame as the client: a PortraitFrameTemplate frame has SetTitle, SetPortraitToAsset and
    -- a close button of its own
    local function stock(made)
      return { CreateFrame = function(orig)
        return function(kind, name, parent, template)
          local f = orig(kind, name, parent, template)
          if template == "PortraitFrameTemplate" then
            made.frame = f
            rawset(f, "SetTitle", function(_, text) made.title = text end)
            rawset(f, "SetPortraitToAsset", function(_, asset) made.portrait = asset end)
            rawset(f, "CloseButton", orig("Button", nil, f))
          elseif template == "InsetFrameTemplate" then
            made.well = f
          end
          return f
        end
      end }
    end

    it("is a PortraitFrameTemplate with our title and logo, the news in an inset well, and closes by its own buttons", function()
      local made = {}
      local ns, env, fake = load({ tourSeen = true, newsSeen = "1.12.0" }, { wrap = stock(made),
        globals = { PortraitFrameMixin = {} } })
      ns.Events.dispatch(PEW)
      fake.flush()
      local w = window(fake)
      assert.equal(made.frame, w)
      assert.is_true(shown(fake))
      assert.equal("What's new in Leveling Advisor", made.title)
      assert.equal("Interface\\AddOns\\LevelingAdvisor\\Media\\Logo", made.portrait)
      assert.equal("Version " .. ns.VERSION, w.version:GetText())
      assert.equal(made.well, w.Well)
      assert.same({ "More quests, and better places for them", "The optimised route was updated",
        "Quest places from the game's map", "The needed item comes first", "Quest where you want",
        "A better-looking news window" }, titles(fake))
      -- the texts are the well's, under each other, and the window holds them and the button
      local _, rel, _, _, y1 = w.items[1][1]:GetPoint(1)
      local _, _, _, _, y2 = w.items[2][1]:GetPoint(1)
      assert.equal(made.well, rel)
      assert.equal(made.well, w.items[1][1]:GetParent())
      assert.is_true(y2 < y1)
      assert.is_true(w:GetHeight() > made.well:GetHeight() + 64)
      -- the frame's own close button and "Got it" both close it
      w.CloseButton:GetScript("OnClick")(w.CloseButton)
      assert.is_false(shown(fake))
      assert.is_true(ns.WhatsNew.show(nil))
      w.close:GetScript("OnClick")(w.close)
      assert.is_false(shown(fake))
      assert.same({}, env.errors)
    end)
  end)
end)
