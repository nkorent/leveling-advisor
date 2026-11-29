-- UI/Mark.lua: the secure raid-marker button, the macro covers and the chat verdict
-- (design 2026-11-28, "1. Mark core" and Amendment A).
local ui = require("spec.helpers.ui")

local BUTTON = "LevelingAdvisorMarkButton"
local SECURE = "SecureActionButtonTemplate"
local INSECURE = "InsecureActionButtonTemplate"

local function load(opts)
  opts = opts or {}
  opts.state = opts.state or "S18"
  local ns, env, fake, out = ui.load(opts)
  return ns, env, fake, out, ns.UI.Mark
end

-- A region to cover: a pin-like frame on UIParent at frame level 10.
local function region(fake)
  local r = fake.newFrame("Frame", nil, fake.globals.UIParent)
  r:SetFrameLevel(10)
  return r
end

local function macroFor(name, marker)
  return "/cleartarget\n/targetexact " .. name .. "\n/click [exists,nodead] LevelingAdvisorMarkButton\n/tm [exists,nodead] !"
    .. marker .. "\n/targetlasttarget [noexists][dead]"
end

local function endsWith(s, tail)
  return type(s) == "string" and s:sub(-#tail) == tail
end

-- The first printed line that is a mark verdict, or nil.
local function quietCheck(out)
  for _, line in ipairs(out) do
    if line:find("Marked", 1, true) or line:find("not in sight", 1, true) or line:find("In a raid", 1, true) then
      return line
    end
  end
end

local function covers(fake)
  return fake.findAll(function(w) return w.template == INSECURE end)
end

describe("Mark", function()
  it("macro targets by exact name and marks only a live target", function()
    local _, _, _, _, Mark = load()
    assert.equal(BUTTON, Mark.BUTTON_NAME)
    assert.equal("/cleartarget\n/targetexact Gath'Ilzogg\n/click [exists,nodead] LevelingAdvisorMarkButton\n/tm [exists,nodead] !7\n/targetlasttarget [noexists][dead]",
      Mark.macro("Gath'Ilzogg"))
  end)

  it("macro's /tm line carries the chosen marker", function()
    local ns, _, _, _, Mark = load()
    ns.Settings.set("markerIcon", 2)
    assert.equal(macroFor("Gath'Ilzogg", 2), Mark.macro("Gath'Ilzogg"))
  end)

  it("macro refuses unsafe names", function()
    local _, _, _, _, Mark = load()
    for _, bad in ipairs({ "", "a;b", "a[b", "a]b", "a\nb", "a\rb", "a\tb", "a\0b", "a\31b", "a\127b",
        string.rep("a", 300) }) do
      assert.is_nil(Mark.macro(bad), bad)
    end
    assert.is_nil(Mark.macro(nil))
    assert.is_nil(Mark.macro(42))
    assert.is_string(Mark.macro("Mazen Mac'Nadir"))
    -- UTF-8 accented names pass whatever the locale (bytes 128-255 are not refused)
    assert.equal(macroFor("Kalú'ak Fisherman", 7), Mark.macro("Kalú'ak Fisherman"))
    assert.is_string(Mark.macro("Éonar \128\255"))
    -- the longest name that still fits the 255-character macro
    local fixed = #macroFor("", 7)
    assert.is_string(Mark.macro(string.rep("a", 255 - fixed)))
    assert.is_nil(Mark.macro(string.rep("a", 256 - fixed)))
  end)

  it("icon and iconText follow the raid target icon files", function()
    local _, _, _, _, Mark = load()
    assert.equal("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8", Mark.icon(8))
    assert.equal("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:0|t", Mark.iconText(1))
    assert.equal(Mark.icon(7), Mark.icon(nil))
    assert.equal(Mark.icon(7), Mark.icon(9))
  end)

  it("marker reads the setting, 7 by default and for a value out of range", function()
    local ns, _, _, _, Mark = load()
    assert.equal(7, Mark.marker())
    ns.Settings.set("markerIcon", 2)
    assert.equal(2, Mark.marker())
    for _, bad in ipairs({ 0, 9, 2.5, "x", true }) do
      ns.Settings.set("markerIcon", bad)
      assert.equal(7, Mark.marker(), tostring(bad))
    end
  end)

  it("the marker button carries the raidtarget attributes", function()
    local _, env, fake, _, Mark = load()
    local b = fake.named(BUTTON)
    assert.is_truthy(b)
    assert.equal("Button", b:GetObjectType())
    assert.equal(SECURE, b.template)
    assert.is_true(b:IsProtected())
    assert.equal(env.UIParent, b:GetParent())
    assert.equal(b, env[BUTTON]) -- /click finds it by its global name
    assert.equal("raidtarget", b:GetAttribute("type"))
    assert.equal("target", b:GetAttribute("unit"))
    assert.equal("set", b:GetAttribute("action"))
    assert.equal(7, b:GetAttribute("marker"))
    -- /click sends an up click: act on it even when ActionButtonUseKeyDown is on
    assert.is_false(b:GetAttribute("useOnKeyDown"))
    assert.is_false(b:IsShown())
    assert.is_true(Mark.available())
    assert.same({}, env.errors)
  end)

  it("the saved marker is applied at login", function()
    local _, _, fake = load({ db = { settings = { markerIcon = 3 } } })
    assert.equal(3, fake.named(BUTTON):GetAttribute("marker"))
  end)

  it("a marker change out of combat applies at once", function()
    local ns, env, fake = load()
    ns.Settings.set("markerIcon", 2)
    assert.equal(2, fake.named(BUTTON):GetAttribute("marker"))
    ns.Settings.set("guide", false) -- another key leaves the button alone
    assert.equal(2, fake.named(BUTTON):GetAttribute("marker"))
    assert.same({}, env.errors)
  end)

  it("a marker change in combat waits for the fight to end", function()
    local ns, env, fake = load()
    local b = fake.named(BUTTON)
    fake.combat(true)
    ns.Settings.set("markerIcon", 8)
    assert.equal(7, b:GetAttribute("marker"))
    assert.same({}, fake.blocked)
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal(8, b:GetAttribute("marker"))
    assert.same({}, env.errors)
  end)

  it("cover sits over the region with the macro", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    local c = Mark.cover(r, "Grull Hawkwind", {})
    assert.is_truthy(c)
    assert.equal("Button", c:GetObjectType())
    assert.equal(INSECURE, c.template)
    assert.same({ false, false }, { c:IsProtected() }) -- an insecure action button
    assert.equal(r, c:GetParent())
    assert.equal(r, c.allPoints) -- SetAllPoints(region): it moves with the region
    assert.same({ { "TOPLEFT", r, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0 } }, c.points)
    assert.equal(13, c:GetFrameLevel())
    assert.is_nil(c.strata) -- the region's strata
    assert.equal("macro", c:GetAttribute("type1"))
    assert.equal(Mark.macro("Grull Hawkwind"), c:GetAttribute("macrotext1"))
    assert.equal(macroFor("Grull Hawkwind", 7), c:GetAttribute("macrotext1"))
    -- the map's cover is up while Shift is held: a Shift+left click reads *type1 / *macrotext1
    assert.equal("macro", c:GetAttribute("*type1"))
    assert.equal(Mark.macro("Grull Hawkwind"), c:GetAttribute("*macrotext1"))
    assert.is_false(c:GetAttribute("useOnKeyDown"))
    assert.is_nil(c:GetAttribute("type"))
    assert.is_nil(c:GetAttribute("type2"))
    assert.is_true(c:IsShown())
    assert.same({ "AnyUp" }, c.clicks)
    assert.is_true(c.mouse)
    for _, call in ipairs(c.calls) do assert.not_equal("EnableMouseWheel", call[1]) end
    assert.equal(c, Mark.covering(r))
    assert.is_nil(env.UIParent.allPoints)
    assert.same({}, env.errors)
  end)

  it("a texture's cover goes on the texture's frame", function()
    local _, env, fake, _, Mark = load()
    local box = fake.newFrame("Frame", nil, env.UIParent)
    box:SetFrameLevel(4)
    local icon = box:CreateTexture(nil, "ARTWORK")
    local c = Mark.cover(icon, "Grull Hawkwind", {})
    assert.equal(box, c:GetParent())
    assert.equal(icon, c.allPoints)
    assert.equal(7, c:GetFrameLevel())
    assert.equal(c, Mark.covering(icon))
    local line = box:CreateFontString(nil, "OVERLAY")
    assert.equal(box, Mark.cover(line, "Gath'Ilzogg", {}):GetParent())
  end)

  it("a region keeps one cover; a released cover moves to the next region", function()
    local _, _, fake, _, Mark = load()
    local r1, r2 = region(fake), region(fake)
    r2:SetFrameLevel(20)
    local c = Mark.cover(r1, "Grull Hawkwind", {})
    assert.equal(c, Mark.cover(r1, "Gath'Ilzogg", {}))
    assert.equal(Mark.macro("Gath'Ilzogg"), c:GetAttribute("macrotext1"))
    Mark.uncover(c)
    assert.is_false(c:IsShown())
    assert.is_nil(Mark.covering(r1))
    assert.equal(c, Mark.cover(r2, "Grull Hawkwind", {}))
    assert.equal(r2, c:GetParent())
    assert.equal(r2, c.allPoints)
    assert.equal(23, c:GetFrameLevel())
    assert.same({}, { r1:GetChildren() })
    assert.equal(1, #covers(fake))
  end)

  it("a marker change re-sets the macro of the covers that are up", function()
    local ns, env, fake, _, Mark = load()
    local c = Mark.cover(region(fake), "Grull Hawkwind", {})
    local spare = Mark.cover(region(fake), "Gath'Ilzogg", {})
    Mark.uncover(spare)
    ns.Settings.set("markerIcon", 3)
    assert.equal(macroFor("Grull Hawkwind", 3), c:GetAttribute("macrotext1"))
    assert.equal(macroFor("Grull Hawkwind", 3), c:GetAttribute("*macrotext1"))
    assert.equal(macroFor("Gath'Ilzogg", 7), spare:GetAttribute("macrotext1")) -- not in use: left alone
    -- covers are not protected, so this is fine in combat too
    fake.combat(true)
    ns.Settings.set("markerIcon", 5)
    assert.equal(macroFor("Grull Hawkwind", 5), c:GetAttribute("macrotext1"))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("cover refuses in combat and for unsafe names", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    fake.combat(true)
    assert.is_nil(Mark.cover(r, "Grull Hawkwind", {}))
    assert.equal(0, #fake.blocked)
    fake.combat(false)
    assert.is_nil(Mark.cover(r, "a;b", {}))
    assert.is_nil(Mark.covering(r))
    assert.equal(0, #covers(fake))
    assert.same({}, env.errors)
  end)

  it("cover refuses no region and a texture without a frame", function()
    local _, env, fake, _, Mark = load()
    assert.is_nil(Mark.cover(nil, "Grull Hawkwind", {}))
    local loose = { GetObjectType = function() return "Texture" end, GetParent = function() return nil end }
    assert.is_nil(Mark.cover(loose, "Grull Hawkwind", {}))
    assert.equal(0, #covers(fake))
    assert.same({}, env.errors)
  end)

  it("PLAYER_REGEN_DISABLED hides every cover", function()
    local ns, env, fake, _, Mark = load()
    local r1, r2 = region(fake), region(fake)
    local c1 = Mark.cover(r1, "Grull Hawkwind", {})
    local c2 = Mark.cover(r2, "Gath'Ilzogg", {})
    assert.are_not.equal(c1, c2)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.is_false(c1:IsShown())
    assert.is_false(c2:IsShown())
    assert.is_nil(Mark.covering(r1))
    assert.is_nil(Mark.covering(r2))
    fake.combat(true)
    Mark.uncoverAll()
    Mark.uncover(c1)
    assert.equal(0, #fake.blocked)
    assert.same({}, env.errors)
  end)

  it("a cover still up when combat starts is hidden at once: it is not protected", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    local c = Mark.cover(r, "Grull Hawkwind", {})
    fake.combat(true) -- no PLAYER_REGEN_DISABLED first
    Mark.uncover(c)
    assert.is_nil(Mark.covering(r))
    assert.is_false(c:IsShown())
    assert.equal(0, #fake.blocked)
    assert.same({}, env.errors)
  end)

  it("uncover hides the cover first, so its OnLeave reaches handlers.leave once", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    local left = {}
    local c
    c = Mark.cover(r, "Grull Hawkwind", { leave = function(cv)
      left[#left + 1] = cv
      Mark.uncover(cv) -- a leave handler that lets the cover go (Task 3's shiftLeave)
    end })
    fake.enter(c)
    Mark.uncover(c)
    assert.same({ c }, left)
    assert.is_false(c:IsShown())
    assert.is_nil(Mark.covering(r))
    Mark.uncover(c) -- already let go: nothing happens
    assert.same({ c }, left)
    -- without the mouse over it, hiding runs no OnLeave
    local c2 = Mark.cover(r, "Grull Hawkwind", { leave = function(cv) left[#left + 1] = cv end })
    Mark.uncover(c2)
    assert.same({ c }, left)
    assert.same({}, env.errors)
  end)

  it("a leave handler that covers its region again gets a fresh cover", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    local again
    local c = Mark.cover(r, "Grull Hawkwind", { leave = function()
      again = Mark.cover(r, "Grull Hawkwind", {})
    end })
    fake.enter(c)
    Mark.uncover(c)
    assert.is_truthy(again)
    assert.are_not.equal(c, again)
    assert.equal(again, Mark.covering(r))
    assert.is_true(again:IsShown())
    assert.is_false(c:IsShown())
    assert.same({}, env.errors)
  end)

  it("PostClick runs the click handler and prints the verdict after a short wait", function()
    local _, env, fake, out, Mark = load()
    local clicks = {}
    local c = Mark.cover(region(fake), "Grull Hawkwind", { click = function(b) clicks[#clicks + 1] = b end })
    local after = ui.spy(env.C_Timer, "After")
    fake.click(c, "LeftButton")
    assert.same({ "LeftButton" }, clicks)
    assert.equal(0.3, after.calls[1] and after.calls[1][1])
    fake.unit = { exists = true, dead = false, name = "Grull Hawkwind" }
    fake.flush()
    assert.is_true(endsWith(out[#out], "Marked Grull Hawkwind " .. Mark.iconText(7) .. "."), out[#out])
    assert.same({}, env.errors)
  end)

  it("the verdict reads the live target, the raid and secret names", function()
    local _, env, fake, out, Mark = load()
    local c = Mark.cover(region(fake), "Grull Hawkwind", {})
    local function verdict()
      local n = #out
      fake.click(c, "LeftButton")
      fake.flush()
      return #out > n and out[#out] or nil
    end
    fake.unit = nil
    assert.is_true(endsWith(verdict(), "Grull Hawkwind is not in sight — try again when you're closer."))
    fake.unit = { exists = true, dead = true, name = "Grull Hawkwind" }
    assert.is_true(endsWith(verdict(), "Grull Hawkwind is not in sight — try again when you're closer."))
    fake.unit = { exists = true, dead = false, name = "Someone Else" }
    assert.is_true(endsWith(verdict(), "Grull Hawkwind is not in sight — try again when you're closer."))
    fake.unit = { exists = true, dead = false, name = "Grull Hawkwind", secret = true }
    assert.is_nil(verdict())
    fake.unit = { exists = true, dead = false, name = "Grull Hawkwind" }
    fake.raid = { inRaid = true }
    assert.is_true(endsWith(verdict(), "In a raid only the leader or an assistant can mark."))
    fake.raid = { inRaid = true, assistant = true }
    assert.is_true(endsWith(verdict(), "Marked Grull Hawkwind " .. Mark.iconText(7) .. "."))
    fake.raid = { inRaid = true, leader = true }
    assert.is_true(endsWith(verdict(), "Marked Grull Hawkwind " .. Mark.iconText(7) .. "."))
    assert.same({}, env.errors)
  end)

  it("without issecretvalue nothing is secret", function()
    local _, _, fake, out, Mark = load({ without = { "issecretvalue" } })
    local c = Mark.cover(region(fake), "Grull Hawkwind", {})
    fake.unit = { exists = true, dead = false, name = "Grull Hawkwind" }
    fake.click(c, "LeftButton")
    fake.flush()
    assert.is_true(endsWith(out[#out], "Marked Grull Hawkwind " .. Mark.iconText(7) .. "."))
  end)

  it("a right click on a cover runs the click handler and prints nothing", function()
    local _, _, fake, out, Mark = load()
    local clicks = {}
    local c = Mark.cover(region(fake), "Grull Hawkwind", { click = function(b) clicks[#clicks + 1] = b end })
    local n = #out
    fake.click(c, "RightButton")
    fake.flush()
    assert.same({ "RightButton" }, clicks)
    assert.equal(n, #out)
  end)

  it("a click in combat runs the click handler and prints nothing: the template ignores it", function()
    local _, _, fake, out, Mark = load()
    local clicks = {}
    local c = Mark.cover(region(fake), "Grull Hawkwind", { click = function(b) clicks[#clicks + 1] = b end })
    fake.combat(true)
    local n = #out
    fake.click(c, "LeftButton")
    fake.flush()
    assert.same({ "LeftButton" }, clicks)
    assert.equal(n, #out)
  end)

  it("the verdict survives a click handler that lets the cover go", function()
    local _, env, fake, out, Mark = load()
    local c
    c = Mark.cover(region(fake), "Grull Hawkwind", { click = function() Mark.uncover(c) end })
    fake.unit = { exists = true, dead = false, name = "Grull Hawkwind" }
    fake.click(c, "LeftButton")
    fake.flush()
    assert.is_true(endsWith(out[#out], "Marked Grull Hawkwind " .. Mark.iconText(7) .. "."))
    assert.same({}, env.errors)
  end)

  it("enter and leave call their handlers with the cover", function()
    local _, _, fake, _, Mark = load()
    local seen = {}
    local c = Mark.cover(region(fake), "Grull Hawkwind", {
      enter = function(cv) seen[#seen + 1] = { "enter", cv } end,
      leave = function(cv) seen[#seen + 1] = { "leave", cv } end,
    })
    fake.enter(c)
    fake.leave(c)
    assert.same({ { "enter", c }, { "leave", c } }, seen)
    -- no handlers at all is fine
    local c2 = Mark.cover(region(fake), "Gath'Ilzogg")
    fake.enter(c2)
    fake.leave(c2)
    fake.click(c2, "LeftButton")
  end)

  it("valid is checked every 0.1 s, and a false uncovers", function()
    local _, env, fake, _, Mark = load()
    local r = region(fake)
    local ok = true
    local c = Mark.cover(r, "Grull Hawkwind", { valid = function() return ok end })
    local onUpdate = c:GetScript("OnUpdate")
    assert.is_function(onUpdate)
    onUpdate(c, 0.2)
    assert.equal(c, Mark.covering(r))
    ok = false
    onUpdate(c, 0.04)
    assert.equal(c, Mark.covering(r)) -- throttled: 0.04 s since the last check
    onUpdate(c, 0.07)
    assert.is_nil(Mark.covering(r))
    assert.is_false(c:IsShown())
    -- in combat too: covers are not protected
    local c3 = Mark.cover(r, "Grull Hawkwind", { valid = function() return false end })
    fake.combat(true)
    c3:GetScript("OnUpdate")(c3, 0.2)
    assert.is_nil(Mark.covering(r))
    assert.equal(0, #fake.blocked)
    fake.combat(false)
    -- a cover without valid has no OnUpdate
    local c2 = Mark.cover(region(fake), "Gath'Ilzogg", {})
    assert.is_nil(c2:GetScript("OnUpdate"))
    assert.same({}, env.errors)
  end)

  it("verdict cases", function()
    local _, _, _, _, Mark = load()
    assert.is_nil(Mark.verdict("X", { secret = true }))
    assert.equal("In a raid only the leader or an assistant can mark.", Mark.verdict("X", { inRaid = true, canMark = false, exists = true, targetName = "X" }))
    assert.equal("Marked X " .. Mark.iconText(7) .. ".", Mark.verdict("X", { exists = true, dead = false, targetName = "X" }))
    assert.equal("X is not in sight — try again when you're closer.", Mark.verdict("X", { exists = true, dead = true, targetName = "X" }))
    assert.equal("X is not in sight — try again when you're closer.", Mark.verdict("X", { exists = false }))
  end)

  it("debugLine names the button, the marker and the covers shown", function()
    local ns, _, fake, _, Mark = load()
    assert.equal("mark: button ok, marker 7, covers 0 shown", Mark.debugLine())
    ns.Settings.set("markerIcon", 8)
    Mark.cover(region(fake), "Grull Hawkwind", {})
    assert.equal("mark: button ok, marker 8, covers 1 shown", Mark.debugLine())
  end)

  it("without the secure template Mark is unavailable and quiet", function()
    local ns, env, fake, out, Mark = load({ wrap = { CreateFrame = function(create)
      return function(kind, name, parent, template, ...)
        if tostring(template):find(SECURE, 1, true) then
          error("CreateFrame: no template " .. SECURE)
        end
        return create(kind, name, parent, template, ...)
      end
    end } })
    assert.is_false(Mark.available())
    assert.is_nil(fake.named(BUTTON))
    assert.is_nil(Mark.cover(region(fake), "Grull Hawkwind", {}))
    ns.Settings.set("markerIcon", 3)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    Mark.uncoverAll()
    assert.equal("mark: button missing, marker 3, covers 0 shown", Mark.debugLine())
    assert.same({}, env.errors)
    assert.is_nil(quietCheck(out))
  end)

  ---------------------------------------------------------------------------
  -- Shift+hover (Task 3): the hovered region is covered while Shift is held.
  ---------------------------------------------------------------------------
  local function shift(ns, key, down)
    ns.Events.dispatch("MODIFIER_STATE_CHANGED", key, down)
  end

  it("Shift held while hovering covers; release uncovers", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    local h = {}
    fake.shift = true
    local c = Mark.shiftEnter(r, "Grull Hawkwind", h)
    assert.is_truthy(Mark.covering(r))
    assert.equal(c, Mark.covering(r))
    assert.equal(Mark.macro("Grull Hawkwind"), c:GetAttribute("macrotext1"))
    fake.shift = false
    shift(ns, "LSHIFT", 0)
    assert.is_nil(Mark.covering(r))
    assert.is_false(c:IsShown())
    -- pressing Shift again covers again, with the same handlers
    fake.shift = true
    shift(ns, "LSHIFT", 1)
    c = Mark.covering(r)
    assert.is_truthy(c)
    assert.equal(h, c.laHandlers)
    -- the right Shift key too; other modifiers are ignored
    fake.shift = false
    shift(ns, "LCTRL", 0)
    shift(ns, "LALT", 1)
    assert.equal(c, Mark.covering(r))
    shift(ns, "RSHIFT", 0)
    assert.is_nil(Mark.covering(r))
    fake.shift = true
    shift(ns, "RSHIFT", 1)
    assert.is_truthy(Mark.covering(r))
    -- combat: the covers go, and a Shift press makes none
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    assert.is_nil(Mark.covering(r))
    shift(ns, "LSHIFT", 0)
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r))
    assert.same({}, fake.blocked)
    -- after the fight (PLAYER_REGEN_ENABLED) a press covers again
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    shift(ns, "LSHIFT", 1)
    assert.is_truthy(Mark.covering(r))
    assert.same({}, env.errors)
  end)

  -- Fix round 1: PLAYER_REGEN_DISABLED comes just before the lockdown (InCombatLockdown()
  -- is still false); from then on no cover comes up, whoever asks, until the fight ends.
  it("no cover comes up from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    assert.is_nil(Mark.cover(r, "Grull Hawkwind", {}))
    fake.shift = true
    assert.is_nil(Mark.shiftEnter(r, "Grull Hawkwind", {}))
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r))
    assert.equal(0, #covers(fake))
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    shift(ns, "LSHIFT", 1)
    assert.is_truthy(Mark.covering(r))
    assert.same({}, fake.blocked)
    assert.same({}, env.errors)
  end)

  it("releasing one Shift key while the other is held keeps the cover", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    fake.shift = true
    Mark.shiftEnter(r, "Grull Hawkwind", {})
    shift(ns, "RSHIFT", 1) -- the second Shift key goes down too
    local c = Mark.covering(r)
    assert.is_truthy(c)
    -- left Shift up, right Shift still held: IsShiftKeyDown() stays true
    shift(ns, "LSHIFT", 0)
    assert.equal(c, Mark.covering(r))
    assert.is_true(c:IsShown())
    -- both up: the cover goes
    fake.shift = false
    shift(ns, "RSHIFT", 0)
    assert.is_nil(Mark.covering(r))
    assert.is_false(c:IsShown())
    assert.same({}, env.errors)
  end)

  it("hovering without Shift only remembers the region; a press then covers it", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    assert.is_nil(Mark.shiftEnter(r, "Grull Hawkwind", {}))
    assert.is_nil(Mark.covering(r))
    assert.equal(0, #covers(fake))
    shift(ns, "LSHIFT", 1)
    assert.is_truthy(Mark.covering(r))
    -- in combat, hovering with Shift held makes no cover either
    shift(ns, "LSHIFT", 0)
    fake.combat(true)
    fake.shift = true
    assert.is_nil(Mark.shiftEnter(r, "Grull Hawkwind", {}))
    assert.is_nil(Mark.covering(r))
    assert.same({}, fake.blocked)
    -- nothing hovered: a press does nothing
    fake.combat(false)
    Mark.shiftLeave(r)
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r))
    assert.is_nil(Mark.shiftEnter(nil, "Grull Hawkwind", {}))
    assert.same({}, env.errors)
  end)

  it("shiftLeave forgets the region and uncovers it, unless the cover has the mouse", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    fake.shift = true
    local c = Mark.shiftEnter(r, "Grull Hawkwind", {})
    -- the cover came up under the mouse: the region's OnLeave follows its OnEnter
    fake.enter(c)
    Mark.shiftLeave(r)
    assert.equal(c, Mark.covering(r))
    -- still the hovered region: a Shift release lets the cover go
    fake.shift = false
    shift(ns, "LSHIFT", 0)
    assert.is_nil(Mark.covering(r))
    fake.shift = true
    shift(ns, "LSHIFT", 1)
    c = Mark.covering(r)
    assert.is_truthy(c)
    -- the mouse leaves the cover: the region is forgotten and its cover goes
    fake.leave(c)
    Mark.shiftLeave(r)
    assert.is_nil(Mark.covering(r))
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r))
    assert.same({}, env.errors)
  end)

  it("shiftLeave of another region leaves the hovered one alone", function()
    local ns, env, fake, _, Mark = load()
    local r1, r2 = region(fake), region(fake)
    Mark.shiftEnter(r1, "Grull Hawkwind", {})
    Mark.shiftLeave(r2)
    fake.shift = true
    shift(ns, "LSHIFT", 1)
    assert.is_truthy(Mark.covering(r1))
    assert.is_nil(Mark.covering(r2))
    -- a new hovered region replaces the old one
    Mark.shiftEnter(r2, "Gath'Ilzogg", {})
    assert.is_truthy(Mark.covering(r2))
    fake.shift = false
    shift(ns, "LSHIFT", 0)
    assert.is_nil(Mark.covering(r2))
    assert.is_truthy(Mark.covering(r1)) -- not hovered any more: Shift no longer drives it
    assert.same({}, env.errors)
  end)

  it("a cover's leave handler that calls shiftLeave runs once on a Shift release", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    local left = 0
    local h
    h = { leave = function()
      left = left + 1
      Mark.shiftLeave(r)
    end }
    fake.shift = true
    local c = Mark.shiftEnter(r, "Grull Hawkwind", h)
    fake.enter(c)
    fake.shift = false
    shift(ns, "LSHIFT", 0)
    assert.equal(1, left)
    assert.is_nil(Mark.covering(r))
    assert.is_false(c:IsShown())
    assert.same({}, env.errors)
  end)

  it("a hovered region hidden without an OnLeave is forgotten on the next Shift press", function()
    local ns, env, fake, _, Mark = load()
    local r = region(fake)
    Mark.shiftEnter(r, "Grull Hawkwind", {})
    r:Hide() -- the mouse was not over it in the fake: no OnLeave
    fake.shift = true
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r))
    r:Show()
    shift(ns, "LSHIFT", 1)
    assert.is_nil(Mark.covering(r)) -- forgotten until the mouse enters it again
    assert.equal(0, #covers(fake))
    assert.same({}, env.errors)
  end)

  it("tooltipLine names the NPC and the chosen marker, or says marking is off in combat", function()
    local ns, _, fake, _, Mark = load()
    assert.same({ "Shift+click: mark Grull Hawkwind " .. Mark.iconText(7), 0.62, 0.62, 0.62 },
      { Mark.tooltipLine("Grull Hawkwind") })
    ns.Settings.set("markerIcon", 8)
    assert.same({ "Shift+click: mark Grull Hawkwind |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t",
      0.62, 0.62, 0.62 }, { Mark.tooltipLine("Grull Hawkwind") })
    fake.combat(true)
    assert.same({ "Shift+click marking is off in combat", 0.62, 0.62, 0.62 }, { Mark.tooltipLine("Grull Hawkwind") })
  end)

  it("markable: a name the macro carries, with the secure template", function()
    local _, _, _, _, Mark = load()
    assert.is_true(Mark.markable("Grull Hawkwind"))
    assert.is_true(Mark.markable("Mazen Mac'Nadir"))
    assert.is_false(Mark.markable("a;b"))
    assert.is_false(Mark.markable(nil))
    assert.is_false(Mark.markable(""))
    local _, _, _, _, Mark2 = load({ wrap = { CreateFrame = function(create)
      return function(kind, name, parent, template, ...)
        if tostring(template):find(SECURE, 1, true) then error("CreateFrame: no template " .. SECURE) end
        return create(kind, name, parent, template, ...)
      end
    end } })
    assert.is_false(Mark2.markable("Grull Hawkwind"))
  end)

  it("loads quietly with the rest of the addon", function()
    local _, env, fake, out = load()
    assert.same({}, env.errors)
    assert.same({}, fake.blocked)
    assert.is_nil(quietCheck(out))
  end)
end)
