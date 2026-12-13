-- UI/Section.lua: the Leveling Advisor section next to the quest tracker (0.7.0 Task 1; design
-- docs/superpowers/specs/2026-11-29-tracker-section-design.md). It replaces the 0.5.0–0.6.x task
-- box: the box's frame tests moved here, and the section shows the same model lines
-- (TaskBox.model, spec/addon/taskbox_spec.lua).
local ui = require("spec.helpers.ui")

local GAP = 35 -- Section.GAP: clear of the tracker's background, 30 px left of its frame
local GREY = { 0.62, 0.62, 0.62 } -- the box's colours: the fallback without OBJECTIVE_TRACKER_COLOR
local LIGHT = { 0.8, 0.8, 0.8 }
local GOLD = { 1.0, 0.82, 0.0 }
local DONE = { 0.1, 1, 0.1 }

describe("Section.defaultSpot", function()
  local Section
  before_each(function()
    Section = ui.load({ noData = true }).UI.Section
  end)

  it("puts the section's top right corner GAP left of the tracker's top left, top edges level", function()
    assert.equal(GAP, Section.GAP)
    local r = { left = 1650, top = 800, right = 1900, bottom = 300 }
    assert.same({ "TOPRIGHT", "BOTTOMLEFT", 1650 - GAP, 800 }, { Section.defaultSpot(r, 1920, 260) })
    -- just enough room
    r = { left = 260 + GAP, top = 800, right = 520, bottom = 300 }
    assert.same({ "TOPRIGHT", "BOTTOMLEFT", 260, 800 }, { Section.defaultSpot(r, 1920, 260) })
  end)

  it("goes under the tracker (its top at the tracker's bottom) when the left side has no room", function()
    local r = { left = 200, top = 800, right = 450, bottom = 300 }
    assert.same({ "TOP", "BOTTOMLEFT", 325, 300 }, { Section.defaultSpot(r, 1920, 260) })
    -- kept on the screen
    r = { left = 0, top = 800, right = 100, bottom = 300 }
    assert.same({ "TOP", "BOTTOMLEFT", 130, 300 }, { Section.defaultSpot(r, 1920, 260) })
    -- no screen width: not clamped
    assert.same({ "TOP", "BOTTOMLEFT", 50, 300 }, { Section.defaultSpot(r, nil, 260) })
  end)

  it("without the tracker (or its corners) it goes under the minimap", function()
    local FALLBACK = { "TOPRIGHT", "TOPRIGHT", -80, -260 }
    assert.same(FALLBACK, { Section.defaultSpot(nil, 1920, 260) })
    assert.same(FALLBACK, { Section.defaultSpot({ top = 800 }, 1920, 260) })
    -- no room on the left and no bottom edge
    assert.same(FALLBACK, { Section.defaultSpot({ left = 100, top = 800 }, 1920, 260) })
  end)
end)

describe("the Leveling Advisor section", function()
  local PREFIX = "|cffffd100Leveling Advisor:|r "
  local INSECURE = "InsecureActionButtonTemplate"
  local NO_GUIDE = { settings = { guide = false } } -- no guide waypoint of its own
  local KILL = "Marine Tidehunter"
  local GIVER = "Sentinel Shaya" -- quest 4763's giver
  local PICKUP = "Pick up The Blackwood Corrupted from " .. GIVER -- its pickup
  local EVENTS = { "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED" }
  -- a line's tooltip (0.8.0): what a click does, with or without Shift+click
  local STEP_TIP = "Click: show on the map."
  local MARK_TIP = "Click: show on the map. Shift+click: mark the NPC."
  local COMBAT_TIP = "Click: show on the map. Shift+click marking is off in combat."
  -- 1.1.0: a part whose click opens a quest of the log there says so
  local LOG_TIP = "Click: show on the map and the quest log."
  local LOG_MARK_TIP = "Click: show on the map and the quest log. Shift+click: mark the NPC."
  local LOG_COMBAT_TIP = "Click: show on the map and the quest log. Shift+click marking is off in combat."
  -- under it (0.9.1): the step menu
  local CTRL_TIP = "Ctrl+Right-click: skip this step or abandon its quest."
  -- a part under the mouse brightens (0.8.0): halfway to white, or the tracker's highlight colour
  local function lit(c) return { c[1] + (1 - c[1]) / 2, c[2] + (1 - c[2]) / 2, c[3] + (1 - c[3]) / 2 } end

  -- the tooltip's lines as { text, r, g, b }
  local function tipLines(fake)
    local out = {}
    for i, l in ipairs(fake.tooltip.lines) do out[i] = { l[1], l[2], l[3], l[4] } end
    return out
  end

  -- Quest 966 (in the S18 log) gets one kill objective: 10 Marine Tidehunters.
  local function withKill(data)
    data.quests[966][26] = { { 1, 3371, KILL, 10 } }
  end

  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or "S18"
    opts.chardb = opts.chardb or NO_GUIDE
    opts.patch = opts.patch or withKill
    local ns, env, fake, out = ui.load(opts)
    fake.flush()
    return ns, env, fake, out, ns.UI.Section
  end

  -- S18 with Beached Sea Creature (4730) turned in and Aquatic Form (5061) done: the guide's
  -- first step is 4763's pickup at the player's feet.
  local G18 = ui.g18()

  -- The quest log's live count for the kill objective.
  local function kills(fake, have)
    fake.setLog(966, { complete = have >= 10, objectives = { { text = KILL .. " slain: " .. have .. "/10",
      type = "monster", finished = have >= 10, numFulfilled = have, numRequired = 10 } } })
  end

  local function waypoint(ns, actions, x, y)
    assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = x or 56.0, y = y or 26.0, quests = {},
      task = { actions = actions } }, { quiet = true }))
  end

  -- Our waypoint for 966's objectives, with `have` kills in the log.
  local function killWaypoint(ns, fake, have)
    kills(fake, have)
    waypoint(ns, { { 966, "objective" } })
    fake.flush()
  end

  local function shownCovers(fake)
    return fake.findAll(function(w) return w.template == INSECURE and w:IsShown() end)
  end

  -- A frame at a screen rectangle (left, right, top, bottom), effective scale `scale`.
  local function at(l, r, t, b, scale)
    return { name = "ObjectiveTrackerFrame", GetLeft = function() return l end, GetRight = function() return r end,
      GetTop = function() return t end, GetBottom = function() return b end,
      GetEffectiveScale = function() return scale or 1 end }
  end
  -- A tracker whose rectangle a spec can move.
  local function movable(rect)
    return { name = "ObjectiveTrackerFrame", GetLeft = function() return rect.l end,
      GetRight = function() return rect.r end, GetTop = function() return rect.t end,
      GetBottom = function() return rect.b end }
  end

  local function rightClick(w) w:GetScript("OnMouseUp")(w, "RightButton") end
  local function leftClick(w) w:GetScript("OnMouseUp")(w, "LeftButton") end

  -----------------------------------------------------------------------------
  -- The frame.
  -----------------------------------------------------------------------------
  it("is a plain named frame on UIParent, hidden without our waypoint", function()
    local _, env, _, _, Section = load()
    local f = Section.frame
    assert.equal("LevelingAdvisorSection", f:GetName())
    assert.equal(f, env.LevelingAdvisorSection)
    assert.equal(env.UIParent, f:GetParent())
    assert.is_false((f:IsProtected()))
    assert.is_false(f:IsShown())
    assert.equal(260, f:GetWidth())
    assert.is_true(f.clamped)
    assert.is_true(f.movable)
    assert.same({}, env.errors)
  end)

  it("shows the task of our waypoint under the header \"Leveling Advisor\"", function()
    local ns, env, fake, _, Section = load({ worldMap = true })
    local wm = env.WorldMapFrame
    wm:SetMapID(1439)
    wm:Show()
    local pin
    for _, p in ipairs(wm.pins) do
      for _, q in ipairs(p.entry and p.entry.quests or {}) do
        if q.id == 4763 and q.kind == "pickup" then pin = p end
      end
    end
    assert.is_truthy(pin)
    pin:GetScript("OnMouseUp")(pin, "LeftButton", true)
    fake.flush()
    local f = Section.frame
    assert.is_true(f:IsShown())
    assert.equal("Leveling Advisor", f.header.Text:GetText())
    assert.is_true(fake.visible(f.header.Text))
    assert.is_true(fake.visible(fake.text(PICKUP)))
    assert.equal("The Blackwood Corrupted", f.title:GetText())
    assert.is_true(fake.visible(f.title))
    -- the client has no tracker fonts or templates here: the box's fonts and colours
    assert.equal("GameFontNormal", f.header.Text:GetFontObject())
    assert.equal("GameFontNormal", f.title:GetFontObject())
    assert.same(GOLD, { f.title:GetTextColor() })
    local line = f.lines[1]
    assert.equal("-", line.dash:GetText())
    assert.is_true(line.dash:IsVisible())
    assert.equal("GameFontHighlightSmall", line.text:GetFontObject())
    assert.same(LIGHT, { line.text:GetTextColor() })
    -- the NPC's [✖]: the chosen marker's icon, 20 px (0.8.0), with a cover over it
    assert.is_true(line.icon:IsVisible())
    assert.equal(ns.UI.Mark.icon(7), line.icon:GetTexture())
    assert.same({ 20, 20 }, { line.iconFrame:GetSize() })
    local cover = ns.UI.Mark.covering(line.icon)
    assert.is_truthy(cover)
    assert.equal(ns.UI.Mark.macro(GIVER), cover:GetAttribute("macrotext1"))
    assert.same({}, env.errors)
  end)

  it("the current step: the title, the lines with counts, done lines green, and the place line", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    assert.equal("The Tower of Althalaxx", f.title:GetText())
    local line = f.lines[1]
    assert.equal("Kill " .. KILL, line.text:GetText())
    assert.equal("3/10", line.progress:GetText())
    assert.same(LIGHT, { line.progress:GetTextColor() })
    -- the place: the waypoint's zone, dimmed, under the lines
    assert.equal("Darkshore", f.place:GetText())
    assert.is_true(fake.visible(f.place))
    assert.same(GREY, { f.place:GetTextColor() })
    assert.is_true(select(5, f.place:GetPoint(1)) < select(5, line:GetPoint(1)))
    -- a done line is green
    ns.UI.TaskBox.model = function()
      return { title = "Hunt", lines = { { text = "Kill " .. KILL, progress = "10/10", done = true } } }
    end
    Section.refresh()
    fake.flush()
    assert.same(DONE, { line.text:GetTextColor() })
    assert.same(DONE, { line.progress:GetTextColor() })
    assert.same(DONE, { line.dash:GetTextColor() })
    assert.same({}, env.errors)
  end)

  it("with no task it hides", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    assert.is_true(Section.frame:IsShown())
    ns.MapPins.releaseOurs()
    fake.flush()
    assert.is_false(Section.frame:IsShown())
    -- the header and Next lines alone never show it
    Section.setHeader("Turn-in route · 5 of 12")
    Section.setNext({ "Turn in Panther Mastery" })
    fake.flush()
    assert.is_false(Section.frame:IsShown())
    assert.same({}, env.errors)
  end)

  it("hides when the waypoint is replaced or the setting is off", function()
    local ns, env, fake, _, Section = load()
    local f = Section.frame
    killWaypoint(ns, fake, 3)
    assert.is_true(f:IsShown())
    fake.setUserWaypoint(1439, 0.50, 0.50) -- the player's own
    ns.Events.dispatch("USER_WAYPOINT_UPDATED")
    fake.flush()
    assert.is_false(f:IsShown())
    assert.equal(0, #shownCovers(fake))
    killWaypoint(ns, fake, 3)
    assert.is_true(f:IsShown())
    ns.Settings.set("taskBox", false)
    fake.flush()
    assert.is_false(f:IsShown())
    assert.equal(0, #shownCovers(fake))
    ns.Settings.set("taskBox", true)
    fake.flush()
    assert.is_true(f:IsShown())
    assert.same({}, env.errors)
  end)

  -- 1.5.0 (the owner: "drops from bi trebala biti lista targeta sa ikonama da mogu kliknut na svaku
  -- da ju targetam i markam")
  it("a Collect line lists the creatures it drops from as targets: a click marks; in combat they dim", function()
    local ns, env, fake, _, Section = load({ patch = function(data)
      data.quests[966][26] = { { 3, 5101, "Tidehunter Scale", 5, { KILL, "Old Murloc" }, 1, nil, { 3371 } } }
    end })
    waypoint(ns, { { 966, "objective" } })
    fake.flush()
    local r = Section.frame.lines[1]
    assert.equal("Collect Tidehunter Scale", r.text:GetText())
    assert.is_false(fake.visible(r.sub))
    assert.equal("Drops from:", r.dropLabel:GetText())
    assert.same({ KILL, "Old Murloc" }, { r.chips[1].name:GetText(), r.chips[2].name:GetText() })
    assert.is_true(fake.visible(r.chips[1]))
    -- each is a target the client knows (an English client knows the data's names): Mark's cover
    -- takes its click
    assert.is_table(ns.UI.Mark.covering(r.chips[1]))
    assert.is_table(ns.UI.Mark.covering(r.chips[2]))
    -- its tooltip says what a click does
    fake.enter(r.chips[1])
    assert.is_true(fake.tooltip:IsShown())
    -- in combat the covers go
    fake.combat(true)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.flush()
    assert.is_nil(ns.UI.Mark.covering(r.chips[1]))
    assert.same({}, env.errors)
  end)

  it("a hide under the mouse takes the cover and its tooltip with it", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local cover = ns.UI.Mark.covering(Section.frame.lines[1].icon)
    fake.enter(cover)
    assert.is_true(fake.tooltip:IsShown())
    ns.MapPins.releaseOurs()
    fake.flush()
    assert.is_false(Section.frame:IsShown())
    assert.is_false(cover:IsShown())
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, env.errors)
  end)

  it("swaps content without hiding when the guide moves on", function()
    local ns, env, fake, _, Section = load()
    local f = Section.frame
    local hide = ui.spy(f, "Hide")
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1) -- A
    waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0) -- B, before A's refresh ran
    fake.flush()
    assert.equal(0, hide.n)
    assert.is_true(f:IsShown())
    assert.is_true(fake.visible(fake.text("Turn in to " .. KILL)))
    assert.is_nil(fake.text(PICKUP))
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1) -- and on to A
    fake.flush()
    assert.equal(0, hide.n)
    assert.is_true(fake.visible(fake.text(PICKUP)))
    assert.is_nil(fake.text("Turn in to " .. KILL))
    assert.equal(GIVER, ns.UI.Mark.covering(f.lines[1].icon).laName)
    assert.same({}, env.errors)
  end)

  it("refreshes are throttled", function()
    local _, env, fake, _, Section = load()
    local after = ui.spy(env.C_Timer, "After")
    Section.refresh()
    Section.refresh()
    Section.refresh()
    assert.equal(1, after.n)
    assert.equal(0.25, after.calls[1][1])
    fake.flush()
    Section.refresh()
    assert.equal(2, after.n)
    assert.same({}, env.errors)
  end)

  it("[✖] gets a cover out of combat and none in combat", function()
    local ns, env, fake, _, Section = load()
    local Mark = ns.UI.Mark
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    assert.equal("Kill " .. KILL, line.text:GetText())
    assert.equal("3/10", line.progress:GetText())
    assert.equal(1, line.icon:GetAlpha())
    local cover = Mark.covering(line.icon)
    assert.is_truthy(cover)
    assert.equal(line.iconFrame, cover:GetParent())
    assert.equal(line.icon, cover.allPoints)
    assert.equal(Mark.macro(KILL), cover:GetAttribute("macrotext1"))
    fake.enter(cover)
    assert.equal("Click: mark " .. KILL .. " " .. Mark.iconText(), fake.tooltip.lines[1][1])
    assert.equal(cover, fake.tooltip:GetOwner())
    fake.leave(cover)
    assert.is_false(fake.tooltip:IsShown())

    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    assert.equal(0.4, line.icon:GetAlpha()) -- dimmed at once
    kills(fake, 4)
    ns.Events.dispatch("QUEST_LOG_UPDATE")
    fake.flush()
    assert.equal("4/10", line.progress:GetText())
    assert.is_true(line.icon:IsVisible())
    assert.equal(0.4, line.icon:GetAlpha())
    assert.is_nil(Mark.covering(line.icon))
    assert.equal(0, #shownCovers(fake))
    fake.enter(line.iconFrame) -- no cover in combat: the icon itself
    assert.equal("Marking is off in combat", fake.tooltip.lines[1][1])
    fake.leave(line.iconFrame)
    assert.is_false(fake.tooltip:IsShown())
    assert.equal(0, #fake.blocked)

    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    assert.is_truthy(Mark.covering(line.icon))
    assert.equal(1, line.icon:GetAlpha())
    assert.equal(0, #fake.blocked)
    assert.same({}, env.errors)
  end)

  it("[✖] only for a name Mark can carry; the icon follows the marker setting", function()
    local ns, env, fake, _, Section = load({ patch = function(data)
      withKill(data)
      data.npcs[3371][1] = "Tidehunter [Elite]" -- 4730's turn-in NPC: the macro refuses it
    end })
    local Mark = ns.UI.Mark
    waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
    fake.flush()
    local line = Section.frame.lines[1]
    assert.is_true(fake.visible(fake.text("Turn in to Tidehunter [Elite]")))
    assert.is_false(line.iconFrame:IsShown())
    assert.is_nil(Mark.covering(line.icon))
    waypoint(ns, { { 1081, "objective" } }, 35.0, 47.0) -- no objective data
    fake.flush()
    assert.is_true(fake.visible(fake.text("Go to the waypoint")))
    assert.is_false(line.iconFrame:IsShown())
    assert.equal(0, #shownCovers(fake))
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
    fake.flush()
    ns.Settings.set("markerIcon", 8)
    fake.flush()
    assert.equal(Mark.icon(8), line.icon:GetTexture())
    assert.equal(Mark.macro(GIVER), Mark.covering(line.icon):GetAttribute("macrotext1"))
    assert.same({}, env.errors)
  end)

  it("lays out progress on the right, done lines green and the sub line grey", function()
    local ns, env, fake, _, Section = load()
    ns.UI.TaskBox.model = function() -- one of each look
      return { title = "Hunt", lines = {
        { text = "Collect Snuff", progress = "2/15", sub = "Drops from: Gnoll Boss", done = false },
        { text = "Kill " .. KILL, progress = "10/10", done = true },
      } }
    end
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    local a, b = f.lines[1], f.lines[2]
    assert.equal("Collect Snuff", a.text:GetText())
    assert.equal("RIGHT", a.progress.justifyH)
    assert.equal("TOPRIGHT", (a.progress:GetPoint(1)))
    assert.is_true(fake.visible(fake.text("Drops from: Gnoll Boss")))
    assert.same(GREY, { a.sub:GetTextColor() })
    assert.same(DONE, { b.text:GetTextColor() })
    assert.same(DONE, { b.progress:GetTextColor() })
    assert.is_false(b.sub:IsShown())
    assert.is_true(f:GetHeight() > 0)
    -- one line again: the second row is hidden
    ns.UI.TaskBox.model = function() return { title = "Hunt", lines = { { text = "Look around", done = false } } } end
    Section.refresh()
    fake.flush()
    assert.is_false(b:IsShown())
    assert.is_false(fake.visible(b.text))
    assert.is_false(a.progress:IsShown())
    assert.is_false(a.sub:IsShown())
    assert.same({}, env.errors)
  end)

  it("refreshes on quest log changes", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    assert.equal("3/10", line.progress:GetText())
    for i, event in ipairs(EVENTS) do
      kills(fake, 3 + i)
      ns.Events.dispatch(event)
      fake.flush()
      assert.equal((3 + i) .. "/10", line.progress:GetText(), event)
    end
    assert.same({}, env.errors)
  end)

  it("a new advisor result refreshes the section", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local refresh = ui.spy(Section, "refresh")
    -- the compute's state has 966 complete; no quest event
    fake.setState(ui.with("S18", { log = { [966] = { complete = true }, [4730] = { complete = true } } }))
    assert.equal(1, refresh.n)
    fake.flush()
    assert.is_false(Section.frame:IsShown())
    assert.same({}, env.errors)
  end)

  -----------------------------------------------------------------------------
  -- The tracker's look.
  -----------------------------------------------------------------------------
  describe("Blizzard's tracker templates", function()
    it("the header and lines come from them, in the tracker's fonts and colours", function()
      local ns, env, fake, _, Section = load({ trackerTemplates = true, fonts = true })
      killWaypoint(ns, fake, 3)
      local f = Section.frame
      local h = f.header
      assert.equal("ObjectiveTrackerModuleHeaderTemplate", h.template)
      assert.equal(f, h:GetParent())
      assert.equal("Leveling Advisor", h.Text:GetText())
      -- the text size applies: our font object over the tracker's
      assert.equal(env.LevelingAdvisorFontObjectiveTrackerHeaderFont, h.Text:GetFontObject())
      local line = f.lines[1]
      assert.equal("ObjectiveTrackerLineTemplate", line.template)
      assert.equal(line.Dash, line.dash)
      assert.equal(line.Text, line.text)
      assert.equal("- ", line.dash:GetText())
      assert.equal(env.LevelingAdvisorFontObjectiveTrackerLineFont, line.text:GetFontObject())
      assert.equal(env.LevelingAdvisorFontObjectiveTrackerLineFont, f.title:GetFontObject())
      -- OBJECTIVE_TRACKER_COLOR: the block header, the lines, the dimmed place
      assert.same({ 0.75, 0.61, 0 }, { f.title:GetTextColor() })
      assert.same({ 0.8, 0.8, 0.8 }, { line.text:GetTextColor() })
      assert.same({ 0.6, 0.6, 0.6 }, { f.place:GetTextColor() })
      -- under the mouse: the tracker's own highlight colours (HeaderHighlight, NormalHighlight)
      fake.enter(f.block)
      assert.same({ 1, 0.82, 0 }, { f.title:GetTextColor() })
      fake.leave(f.block)
      fake.enter(line)
      assert.same({ 1, 1, 1 }, { line.text:GetTextColor() })
      fake.leave(line)
      assert.same({ 0.8, 0.8, 0.8 }, { line.text:GetTextColor() })
      ns.Settings.set("fontScale", 1.25)
      fake.flush()
      assert.equal(12 * 1.25, line.text:GetFontObject():GetFontHeight())
      assert.same({}, env.errors)
    end)

    it("our collapse click replaces the module's GetParent():ToggleCollapsed()", function()
      local ns, env, fake, _, Section = load({ trackerTemplates = true })
      killWaypoint(ns, fake, 3)
      local f = Section.frame
      assert.is_nil(f.ToggleCollapsed)
      fake.click(f.header.MinimizeButton) -- the template's own click would raise here
      assert.is_true(ns.Settings.get("sectionCollapsed"))
      assert.is_true(f.header.collapsed)
      fake.click(f.header.MinimizeButton)
      assert.is_false(ns.Settings.get("sectionCollapsed"))
      assert.is_false(f.header.collapsed)
      assert.same({}, env.errors)
    end)

    it("falls back to our own header and lines when a template is unknown or fails", function()
      -- C_XMLUtil knows neither template
      local ns, env, fake, _, Section = load({ globals = { C_XMLUtil = { GetTemplateInfo = function() return nil end } } })
      killWaypoint(ns, fake, 3)
      local f = Section.frame
      assert.is_nil(f.header.template)
      assert.equal("Leveling Advisor", f.header.Text:GetText())
      assert.is_nil(f.lines[1].template)
      assert.equal("Kill " .. KILL, f.lines[1].text:GetText())
      -- the client knows them, but making one fails
      local ns2, env2, fake2, _, Section2 = load({ trackerTemplates = true, wrap = { CreateFrame = function(orig)
        return function(kind, name, parent, template)
          if template == "ObjectiveTrackerLineTemplate" then error("boom") end
          return orig(kind, name, parent, template)
        end
      end } })
      killWaypoint(ns2, fake2, 3)
      local f2 = Section2.frame
      assert.equal("ObjectiveTrackerModuleHeaderTemplate", f2.header.template)
      assert.is_nil(f2.lines[1].template)
      assert.equal("3/10", f2.lines[1].progress:GetText())
      assert.same({}, env.errors)
      assert.same({}, env2.errors)
    end)
  end)

  -----------------------------------------------------------------------------
  -- Collapse, the second header and "Next:".
  -----------------------------------------------------------------------------
  it("collapse folds the lines to the header and is saved per account", function()
    local ns, env, fake, _, Section = load()
    local Mark = ns.UI.Mark
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    local line = f.lines[1]
    local open = f:GetHeight()
    assert.is_true(fake.visible(line.text))
    assert.equal("Interface\\Buttons\\UI-MinusButton-Up", f.header.MinimizeButton.icon:GetTexture())
    fake.click(f.header.MinimizeButton)
    fake.flush()
    assert.is_true(ns.Settings.get("sectionCollapsed"))
    assert.is_true(ns.db.settings.sectionCollapsed) -- per account
    assert.is_true(f:IsShown())
    assert.is_true(fake.visible(f.header.Text))
    assert.is_false(fake.visible(line.text))
    assert.is_false(fake.visible(f.title))
    assert.equal(26, f:GetHeight())
    assert.is_nil(Mark.covering(line.icon)) -- no cover on a folded line
    assert.equal(0, #shownCovers(fake))
    assert.equal("Interface\\Buttons\\UI-PlusButton-Up", f.header.MinimizeButton.icon:GetTexture())
    -- folded after a reload too
    local ns2, env2, fake2, _, Section2 = load({ db = { settings = { sectionCollapsed = true } } })
    killWaypoint(ns2, fake2, 3)
    assert.is_true(Section2.frame:IsShown())
    assert.is_false(fake2.visible(Section2.frame.block))
    assert.equal(26, Section2.frame:GetHeight())
    assert.is_true(Section2.frame.header.MinimizeButton.icon:GetTexture():find("PlusButton", 1, true) ~= nil)
    -- open again
    fake.click(f.header.MinimizeButton)
    fake.flush()
    assert.is_false(ns.Settings.get("sectionCollapsed"))
    assert.is_true(fake.visible(line.text))
    assert.equal(open, f:GetHeight())
    assert.is_truthy(Mark.covering(line.icon))
    assert.same({}, env.errors)
    assert.same({}, env2.errors)
  end)

  it("setHeader replaces the header bar's text, folded too; nil gives \"Leveling Advisor\" back", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    local h0 = f:GetHeight()
    Section.setHeader("Turn-in route · 5 of 12")
    fake.flush()
    assert.equal("Turn-in route · 5 of 12", f.header.Text:GetText())
    assert.is_nil(fake.text("Leveling Advisor"))
    assert.equal(h0, f:GetHeight()) -- on the bar: no line more
    -- in sight with the section folded
    fake.click(f.header.MinimizeButton)
    fake.flush()
    assert.is_true(fake.visible(f.header.Text))
    assert.equal("Turn-in route · 5 of 12", f.header.Text:GetText())
    Section.setHeader(nil)
    assert.equal("Leveling Advisor", f.header.Text:GetText())
    -- set before the section is built (a reload during a journey): the bar starts with it
    local ns2, env2, fake2, _, Section2 = load({ trackerTemplates = true })
    Section2.setHeader("Turn-in route · 1 of 3")
    killWaypoint(ns2, fake2, 3)
    assert.equal("Turn-in route · 1 of 3", Section2.frame.header.Text:GetText())
    assert.same({}, env.errors)
    assert.same({}, env2.errors)
  end)

  it("setNext shows \"Next:\" and the dimmed lines up to Steps shown (0.9.0 Task 4b); nil gives the guide's own back", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    assert.is_false(fake.visible(f.nextLabel)) -- the guide is off: no route to follow
    local h0 = f:GetHeight()
    Section.setNext({ "Turn in Panther Mastery", "Kill Young Panther", "A third step" })
    fake.flush()
    assert.equal("Next:", f.nextLabel:GetText())
    assert.is_true(fake.visible(f.nextLabel))
    assert.equal("Turn in Panther Mastery", f.next[1]:GetText())
    assert.equal("Kill Young Panther", f.next[2]:GetText())
    assert.equal("A third step", f.next[3]:GetText()) -- no longer cut to 2
    Section.setNext({ "Turn in Panther Mastery", "Kill Young Panther", "A third step", "A fourth step" })
    ns.Settings.set("sectionSteps", 3) -- 1.12.0: the least
    fake.flush()
    assert.is_true(fake.visible(f.next[3]))
    assert.is_false(fake.visible(f.next[4]))
    ns.Settings.set("sectionSteps", 10)
    fake.flush()
    for _, fs in ipairs({ f.nextLabel, f.next[1], f.next[2] }) do assert.same(GREY, { fs:GetTextColor() }) end
    assert.is_true(f.next[1].wordWrap) -- 1.13.0: a long line wraps, it is not cut
    assert.is_true(f:GetHeight() > h0)
    -- one line
    Section.setNext({ "Turn in Panther Mastery" })
    fake.flush()
    assert.is_true(fake.visible(f.next[1]))
    assert.is_false(fake.visible(f.next[2]))
    -- none
    Section.setNext({})
    fake.flush()
    assert.is_false(fake.visible(f.nextLabel))
    Section.setNext(nil)
    fake.flush()
    assert.is_false(fake.visible(f.nextLabel))
    assert.equal(h0, f:GetHeight())
    assert.same({}, env.errors)
  end)

  it("while the guide runs, \"Next:\" shows the route's next 2 steps; paused, none", function()
    -- the guide is on: 4763's pickup first (the optimizer's step 1, 0.9.0 Task 2f), then Either
    -- Way at 40, 40 and 4763's objectives
    local ns, env, fake, _, Section = load({ chardb = {} })
    local f = Section.frame
    assert.is_true(f:IsShown())
    assert.equal(PICKUP, f.lines[1].text:GetText())
    assert.is_true(fake.visible(f.nextLabel))
    -- in the task box's words (Model.yourRoute's `words`), else the route's own title, numbered by
    -- step from the current one, 1 (1.4.0)
    assert.equal("Darkshore (40.0, 40.0)", f.next[1]:GetText())
    assert.equal("Objectives near (52.5, 33.4)", f.next[2]:GetText())
    -- 1.12.0: each step's number stands in its round badge
    assert.same({ "2", "3" }, { f.nextBadges[1].number:GetText(), f.nextBadges[2].number:GetText() })
    ns.UI.Guide.pause()
    fake.flush()
    assert.is_true(ns.UI.Guide.paused())
    assert.is_false(fake.visible(f.nextLabel))
    -- a journey's lines win over the guide's
    ns.UI.Guide.continue()
    Section.setNext({ "Turn in Panther Mastery" })
    fake.flush()
    assert.equal("Turn in Panther Mastery", f.next[1]:GetText())
    assert.is_false(fake.visible(f.next[2]))
    assert.same({}, env.errors)
  end)

  -- 0.9.0 Task 2b: the optimizer's full order replaces the plan's steps in place a few frames
  -- after the greedy route (Advisor.onPlan). Lines the section drew before the swap must not stay.
  it("\"Next:\" follows the plan's full order when it replaces the steps the section drew", function()
    local ns, env, fake, _, Section = load({ chardb = {} }) -- the guide is on
    local A, Model = ns.Advisor, ns.UI.Model
    -- the job's order: the greedy route with steps 2 and 3 swapped, an order the lines can tell
    local route = ns.Engine.route
    ns.Engine.route = function(...)
      local steps, job = route(...)
      if job then
        local out = {}
        for i, s in ipairs(steps) do out[i] = s end
        out[2], out[3] = out[3], out[2]
        job = { run = function() return true end, result = out }
      end
      return steps, job
    end
    -- the job's frames (after(0)) wait until the section has drawn the greedy route
    local held, after = {}, env.C_Timer.After
    env.C_Timer.After = function(d, fn)
      if d == 0 then held[#held + 1] = fn else after(d, fn) end
    end
    -- re-plans (a new key): the greedy route now, the job queued. It keeps the step the plan was
    -- on, 4763's pickup (0.9.0 Task 2f), then the Marine Tidehunter's turn-in and Either Way.
    fake.setState(ui.with("S18", { ignored = { [7007] = true } }))
    local plan = A.cachedPlan(Model.topZone(A.last.rec).mapID)
    assert.is_true(plan.improving)
    fake.flush() -- the section draws
    assert.equal(PICKUP, Section.frame.lines[1].text:GetText())
    -- a card: the NPC in white, then the quest in gold and "Turn in" with its XP as a dashed line
    assert.is_truthy(Section.frame.next[1]:GetText():find("^|cffffffff" .. KILL .. "|r\n|cff%x+[^|]+|r\n%- Turn in"))
    env.C_Timer.After = after
    assert.is_true(#held > 0)
    for _, fn in ipairs(held) do fn() end -- the job's slice: the steps replaced, onPlan heard
    fake.flush()
    assert.is_nil(plan.improving)
    local want = Model.yourRoute(plan, A.last.state, A.db).steps[2]
    assert.equal("Darkshore (40.0, 40.0)", want.words or want.title)
    assert.equal("Darkshore (40.0, 40.0)", Section.frame.next[1]:GetText())
    assert.same({}, env.errors)
  end)

  it("Your route keeps each step's words: the book models them once, the section reads them", function()
    local ns, env, fake = load({ chardb = {} })
    local A, Model = ns.Advisor, ns.UI.Model
    local route = Model.yourRoute(A.cachedPlan(Model.topZone(A.last.rec).mapID), A.last.state, A.db)
    local words, titles = {}, {}
    -- the optimized route (0.9.0 Task 2b) goes to 60.3, 20.3 before 966's objective, and (its step
    -- 1 too, Task 2f) takes 4763's pickup first and the Marine Tidehunter's turn-in last
    for i = 1, 7 do words[i], titles[i] = route.steps[i].words or false, route.steps[i].title end
    assert.same({ PICKUP, false, false, false, "Kill " .. KILL, "Turn in to " .. GIVER, "Turn in to " .. KILL }, words)
    -- a pickup or turn-in step keeps its NPC title; an objective step is titled in its words
    assert.same({ GIVER, "Darkshore (40.0, 40.0)", "Objectives near (52.5, 33.4)", "Darkshore (60.3, 20.3)",
      "Kill " .. KILL, GIVER, KILL }, titles)
    -- the section asks the box model for its own step only, not for the route's
    local model = ui.spy(ns.UI.TaskBox, "model")
    ns.UI.Section.refresh()
    fake.flush()
    assert.equal(1, model.n)
    assert.same({}, env.errors)
  end)

  it("hands the task itself to the model while nothing in it is done", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local model = ui.spy(ns.UI.TaskBox, "model")
    Section.refresh()
    fake.flush()
    assert.equal(ns.MapPins.task(), model.calls[1][1])
    assert.same({}, env.errors)
  end)

  it("the [✖] icon is 20 px and grows with the text size; the line's text makes room for it", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    assert.same({ 20, 20 }, { line.iconFrame:GetSize() })
    -- centred on the line's first row of text (12 px): raised by half of the difference
    assert.same({ "TOPRIGHT", line, "TOPRIGHT", 0, 4 }, { line.iconFrame:GetPoint(1) })
    assert.is_true(line:GetHeight() >= 16)
    local width = line.text:GetWidth()
    ns.Settings.set("fontScale", 1.25)
    fake.flush()
    assert.same({ 25, 25 }, { line.iconFrame:GetSize() })
    assert.same({ "TOPRIGHT", line, "TOPRIGHT", 0, 5 }, { line.iconFrame:GetPoint(1) })
    assert.equal(width - 5, line.text:GetWidth())
    -- the count sits left of the icon, PAD apart
    assert.same({ "TOPRIGHT", line, "TOPRIGHT", -(25 + 4), 0 }, { line.progress:GetPoint(1) })
    assert.same({}, env.errors)
  end)

  it("a line's mouse area reaches down to the next line: moving down the lines never passes over the block", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    ns.UI.TaskBox.model = function()
      return { title = "Hunt", lines = { { text = "Kill " .. KILL, progress = "3/10", done = false },
        { text = "Explore the cave", done = false } } }
    end
    Section.refresh()
    fake.flush()
    local a, b = Section.frame.lines[1], Section.frame.lines[2]
    assert.is_true(fake.visible(b))
    for _, r in ipairs({ a, b }) do assert.same({ 0, 0, 0, -4 }, { r:GetHitRectInsets() }) end -- LINE_GAP
    -- the gap below the first line ends where the second begins
    local top1, top2 = select(5, a:GetPoint(1)), select(5, b:GetPoint(1))
    assert.equal(top2, top1 - a:GetHeight() - 4)
    assert.same({}, env.errors)
  end)

  it("the part under the mouse brightens like a tracker line: the title and place, a line, a \"Next:\" line", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    Section.setNext({ "Turn in Panther Mastery" }, { { mapID = 1439, x = 40, y = 40 } })
    fake.flush()
    local f = Section.frame
    local line = f.lines[1]
    -- the block: its title and its place
    fake.enter(f.block)
    assert.same(lit(GOLD), { f.title:GetTextColor() })
    assert.same(lit(GREY), { f.place:GetTextColor() })
    assert.same(LIGHT, { line.text:GetTextColor() }) -- a line is a part of its own
    fake.leave(f.block)
    assert.same(GOLD, { f.title:GetTextColor() })
    assert.same(GREY, { f.place:GetTextColor() })
    -- a line: its dash, text and count
    fake.enter(line)
    for _, fs in ipairs({ line.dash, line.text, line.progress }) do assert.same(lit(LIGHT), { fs:GetTextColor() }) end
    assert.same(GOLD, { f.title:GetTextColor() })
    -- a refresh under the mouse keeps it bright
    Section.refresh()
    fake.flush()
    assert.same(lit(LIGHT), { line.text:GetTextColor() })
    fake.leave(line)
    for _, fs in ipairs({ line.dash, line.text, line.progress }) do assert.same(LIGHT, { fs:GetTextColor() }) end
    -- its [✖] (and the cover over it) is part of the line
    local cover = ns.UI.Mark.covering(line.icon)
    for _, w in ipairs({ line.iconFrame, cover }) do
      fake.enter(w)
      assert.same(lit(LIGHT), { line.text:GetTextColor() })
      fake.leave(w)
      assert.same(LIGHT, { line.text:GetTextColor() })
    end
    -- a done line brightens from its green, and back
    ns.UI.TaskBox.model = function()
      return { title = "Hunt", lines = { { text = "Kill " .. KILL, progress = "10/10", done = true } } }
    end
    Section.refresh()
    fake.flush()
    fake.enter(line)
    assert.same(lit(DONE), { line.text:GetTextColor() })
    fake.leave(line)
    assert.same(DONE, { line.text:GetTextColor() })
    -- a "Next:" line
    local hit = f.nextHits[1]
    fake.enter(hit)
    assert.same(lit(GREY), { f.next[1]:GetTextColor() })
    assert.same(GREY, { f.nextLabel:GetTextColor() })
    fake.leave(hit)
    assert.same(GREY, { f.next[1]:GetTextColor() })
    -- each part says what a click does: the block and its line open 966 (in the log) there too;
    -- the "Next:" line has no step, so no quest
    for w, tip in pairs({ [f.block] = LOG_TIP, [line] = LOG_TIP, [hit] = STEP_TIP }) do
      fake.enter(w)
      assert.equal(tip, fake.tooltip.lines[1][1])
      assert.equal("ANCHOR_LEFT", fake.tooltip.anchor)
      fake.leave(w)
    end
    assert.same({}, env.errors)
  end)

  -----------------------------------------------------------------------------
  -- Using it.
  -----------------------------------------------------------------------------
  -- 0.8.0: a click shows a place on the map with the pulsing ring (MapPulse.show; the ring itself:
  -- spec/addon/mappulse_spec.lua). Quest 966 with three objectives and points that name them:
  -- the kill at 70, 30 and 57, 27 on Darkshore and at 56, 26 in Ashenvale (1440: the step's very
  -- numbers, on another map), the crate only in Ashenvale, the tower with no point; one more point
  -- names no objective.
  local function withPoints(data)
    local q = data.quests[966]
    q[26] = { { 1, 3371, KILL, 10 }, { 2, 777, "Old Crate", 1 }, { 4, 0, "Explore the tower" } }
    q[13] = { { 1440, 56.0, 26.0, 1 }, { 1439, 70.0, 30.0, 1 }, { 1439, 57.0, 27.0, 1 }, { 1440, 20.0, 20.0, 2 },
      { 1439, 30.0, 30.0 } }
  end

  -- The places MapPulse.show was asked for: { mapID, x, y } each.
  local function shown(spy)
    local out = {}
    for i, c in ipairs(spy.calls) do out[i] = { c[1], c[2], c[3] } end
    return out
  end

  it("a left click shows the place on the map: the title the step's, an objective line its own, else the step's", function()
    local ns, env, fake, _, Section = load({ patch = withPoints })
    killWaypoint(ns, fake, 3) -- 966's objectives at 56, 26
    local f = Section.frame
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    assert.same({ "Kill " .. KILL, "Look for Old Crate", "Explore the tower" },
      { f.lines[1].text:GetText(), f.lines[2].text:GetText(), f.lines[3].text:GetText() })
    leftClick(f.block)
    leftClick(f.lines[1]) -- the kill's point nearest the step on the step's own map, not its first
    leftClick(f.lines[2]) -- the crate's own point, on another map
    leftClick(f.lines[3]) -- no point of its own: the step's place
    rightClick(f.block)
    rightClick(f.lines[1])
    assert.same({ { 1439, 56.0, 26.0 }, { 1439, 57.0, 27.0 }, { 1440, 20.0, 20.0 }, { 1439, 56.0, 26.0 } }, shown(show))
    -- a pickup's line: the step's place
    waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
    fake.flush()
    assert.equal(PICKUP, f.lines[1].text:GetText())
    leftClick(f.lines[1])
    assert.same({ 1439, 37.4, 40.1 }, shown(show)[5])
    -- a quest tracked on the map (no waypoint of ours): its place
    fake.superTrackedQuest = 4763
    ns.MapPins.setTrackedTask(4763, { actions = { { 4763, "pickup" } } })
    fake.flush()
    leftClick(f.block)
    assert.same({ 1439, 37.4, 40.1 }, shown(show)[6])
    assert.same({}, env.errors)
  end)

  -- 1.1.0: after the map, a click opens the quest in the Map & Quest Log
  -- (QuestMapFrame_OpenToQuestDetails, Blizzard_UIPanels_Game/Mainline/QuestMapFrame.lua) when it is in the log.
  describe("a click also opens the quest in the quest log", function()
    local function details(env)
      local d = { calls = {} }
      env.QuestMapFrame_OpenToQuestDetails = function(id) d.calls[#d.calls + 1] = id end
      return d
    end

    it("a line of a quest in the log: the quest's details, then the map (it ends on the ringed place)", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3) -- 966 is in the log
      local order = {}
      ui.spy(ns.UI.MapPulse, "show", function() order[#order + 1] = "map" end)
      env.QuestMapFrame_OpenToQuestDetails = function(id) order[#order + 1] = id end
      leftClick(Section.frame.lines[1])
      assert.same({ 966, "map" }, order)
      leftClick(Section.frame.block) -- the title: the step's quest
      assert.same({ 966, "map", 966, "map" }, order)
      assert.same({}, env.errors)
    end)

    it("a pickup (not in the log) opens only the map", function()
      local ns, env, fake, _, Section = load()
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      local d = details(env)
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      leftClick(Section.frame.lines[1])
      leftClick(Section.frame.block)
      assert.equal(2, show.n)
      assert.same({}, d.calls)
      assert.same({}, env.errors)
    end)

    it("a step-level click opens the first quest of the step that is in the log", function()
      local ns, env, fake, _, Section = load({ chardb = {} })
      fake.setLog(966, { complete = false })
      local d = details(env)
      Section.setNext({ "Two quests" }, { { mapID = 1440, x = 10, y = 20 } },
        { { kind = "step", quests = { 4763, 966, 5061 } } })
      fake.flush()
      leftClick(Section.frame.nextHits[1])
      assert.same({ 966 }, d.calls)
      assert.same({}, env.errors)
    end)

    it("without the function, or when it errors, the map alone opens", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3)
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      env.QuestMapFrame_OpenToQuestDetails = nil
      leftClick(Section.frame.lines[1])
      env.QuestMapFrame_OpenToQuestDetails = function() error("boom") end
      leftClick(Section.frame.lines[1])
      assert.equal(2, show.n)
      assert.same({}, env.errors)
    end)

    it("a \"Next:\" line without a step opens no quest", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3) -- the block's 966 is in the log
      local d = details(env)
      Section.setNext({ "Turn in Panther Mastery" }, { { mapID = 1440, x = 10, y = 20 } })
      fake.flush()
      leftClick(Section.frame.nextHits[1])
      assert.same({}, d.calls)
      assert.same({}, env.errors)
    end)

    it("the tooltip says so where a click opens the log, and the map alone where it does not", function()
      local ns, env, fake, _, Section = load()
      local function tip(w)
        fake.enter(w)
        local t = fake.tooltip.lines[1][1]
        fake.leave(w)
        return t
      end
      killWaypoint(ns, fake, 3) -- 966 is in the log; its line names a creature to mark
      assert.equal(LOG_TIP, tip(Section.frame.block))
      assert.equal(LOG_MARK_TIP, tip(Section.frame.lines[1]))
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1) -- a pickup: the map alone
      fake.flush()
      assert.equal(STEP_TIP, tip(Section.frame.block))
      assert.equal(MARK_TIP, tip(Section.frame.lines[1]))
      assert.same({}, env.errors)
    end)

    it("in combat only the map waits; the details are not opened", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3)
      local d = details(env)
      ns.Events.dispatch("PLAYER_REGEN_DISABLED")
      fake.combat(true)
      leftClick(Section.frame.lines[1])
      assert.same({}, d.calls)
    end)
  end)

  it("a click on a \"Next:\" line shows its step's place; one without a place does nothing", function()
    local ns, env, fake, _, Section = load({ chardb = {} }) -- the guide's route (see above)
    local f = Section.frame
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    assert.equal("Darkshore (40.0, 40.0)", f.next[1]:GetText())
    leftClick(f.nextHits[1])
    leftClick(f.nextHits[2])
    assert.same({ { 1439, 40.0, 40.0 }, { 1439, 52.5, 33.4 } }, shown(show))
    -- setNext's places: a line without one gets no click area (no click, highlight or tooltip)
    Section.setNext({ "Turn in Panther Mastery", "Kill Young Panther" }, { { mapID = 1440, x = 10, y = 20 } })
    fake.flush()
    leftClick(f.nextHits[1])
    assert.same({ 1440, 10, 20 }, shown(show)[3])
    assert.is_true(fake.visible(f.next[2]))
    assert.is_false(fake.visible(f.nextHits[2]))
    -- the hit areas follow their lines: hidden with them
    Section.setNext({ "Turn in Panther Mastery" }, { { mapID = 1440, x = 10, y = 20 }, { mapID = 1440, x = 5, y = 5 } })
    fake.flush()
    assert.is_true(fake.visible(f.nextHits[1]))
    assert.is_false(fake.visible(f.nextHits[2]))
    assert.same({}, env.errors)
  end)

  it("with no place to show, the block and its lines neither brighten nor offer a click on the map", function()
    local ns, env, fake, _, Section = load()
    killWaypoint(ns, fake, 3)
    local f = Section.frame
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    -- a task the data has no place for (quest 42), and no waypoint spot of ours
    ns.MapPins.task = function() return { actions = { { 42, "pickup" } } } end
    ns.MapPins.taskPlace = function() return nil end
    ns.UI.TaskBox.model = function()
      return { title = "Quest", lines = { { text = "Go to the waypoint", done = false },
        { text = "Kill " .. KILL, mark = KILL, markID = 3371, done = false } } }
    end
    Section.refresh()
    fake.flush()
    assert.is_true(f:IsShown())
    assert.is_false(fake.visible(f.place))
    local plain, npc = f.lines[1], f.lines[2]
    -- their tooltips say nothing about the map, only what Ctrl+Right-click does (0.9.1)
    fake.enter(f.block)
    assert.same(GOLD, { f.title:GetTextColor() })
    assert.same({ { CTRL_TIP, GOLD[1], GOLD[2], GOLD[3] } }, tipLines(fake))
    fake.leave(f.block)
    fake.enter(plain)
    assert.same(LIGHT, { plain.text:GetTextColor() })
    assert.same({ { CTRL_TIP, GOLD[1], GOLD[2], GOLD[3] } }, tipLines(fake))
    fake.leave(plain)
    -- a line naming an NPC still says what Shift+click does, and nothing about the map
    fake.enter(npc)
    assert.same(LIGHT, { npc.text:GetTextColor() })
    assert.equal(ns.UI.Mark.tooltipLine(KILL), fake.tooltip.lines[1][1])
    assert.equal(CTRL_TIP, fake.tooltip.lines[2][1])
    fake.leave(npc)
    leftClick(f.block)
    leftClick(plain)
    leftClick(npc)
    assert.equal(0, show.n)
    -- a place again: the click, the highlight and the tooltip come back
    ns.MapPins.taskPlace = function() return { mapID = 1439, x = 56.0, y = 26.0 } end
    Section.refresh()
    fake.flush()
    fake.enter(f.block)
    assert.same(lit(GOLD), { f.title:GetTextColor() })
    assert.equal(STEP_TIP, fake.tooltip.lines[1][1])
    fake.leave(f.block)
    leftClick(plain)
    assert.same({ { 1439, 56.0, 26.0 } }, shown(show))
    assert.same({}, env.errors)
  end)

  it("in combat a Shift+click on an NPC line does nothing; a plain click opens the map after the fight", function()
    local ns, env, fake, out, Section = load()
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    assert.is_truthy(line.markName)
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    fake.shift = true
    leftClick(line) -- no cover in combat: the click reaches the line
    assert.is_false(ui.said(out, "The map opens after the fight."))
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same({}, fake.openedMaps)
    -- a plain click in combat follows Nav.openMap: the map waits for the end of the fight
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    fake.shift = false
    leftClick(line)
    assert.is_true(ui.said(out, "The map opens after the fight."))
    assert.same({}, fake.openedMaps)
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.same({ 1439 }, fake.openedMaps)
    -- Shift held on a line without an NPC is a plain click
    fake.shift = true
    leftClick(Section.frame.block)
    assert.same({ 1439, 1439 }, fake.openedMaps)
    assert.same({}, env.errors)
  end)

  it("a click changes neither the waypoint nor the guide: a paused guide stays paused", function()
    local ns, env, fake, _, Section = load({ chardb = {}, state = G18 })
    local Guide = ns.UI.Guide
    Guide.pause()
    fake.flush()
    assert.is_true(Section.frame:IsShown()) -- a pause keeps the waypoint
    local continue = ui.spy(Guide, "continue")
    local set = ui.spy(ns.MapPins, "setWaypoint")
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    local wp, task = fake.userWaypoint, ns.MapPins.task()
    leftClick(Section.frame.block)
    leftClick(Section.frame.lines[1])
    assert.equal(2, show.n)
    assert.equal(0, continue.n)
    assert.equal(0, set.n)
    assert.is_true(Guide.paused())
    assert.equal(wp, fake.userWaypoint)
    assert.equal(task, ns.MapPins.task())
    assert.same({}, env.errors)
  end)

  it("Shift+click on an NPC line marks it through Mark's cover, out of combat only", function()
    local ns, env, fake, _, Section = load()
    local Mark = ns.UI.Mark
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    -- without Shift the line keeps the mouse; its tooltip (0.8.0) says what a click and
    -- Shift+click do, left of the section
    fake.enter(line)
    assert.is_nil(Mark.covering(line))
    assert.same({ { LOG_MARK_TIP, GOLD[1], GOLD[2], GOLD[3] }, { CTRL_TIP, GOLD[1], GOLD[2], GOLD[3] } }, tipLines(fake))
    assert.equal(line, fake.tooltip:GetOwner())
    assert.equal("ANCHOR_LEFT", fake.tooltip.anchor)
    fake.leave(line)
    assert.is_false(fake.tooltip:IsShown())
    -- with Shift: Mark's cover, which names the line and the NPC it marks
    fake.shift = true
    fake.enter(line)
    local cover = Mark.covering(line)
    assert.is_truthy(cover)
    assert.equal(Mark.macro(KILL), cover:GetAttribute("*macrotext1"))
    fake.enter(cover)
    assert.equal(cover, fake.tooltip:GetOwner())
    assert.equal("Kill " .. KILL, fake.tooltip.lines[1][1])
    assert.equal(Mark.tooltipLine(KILL), fake.tooltip.lines[2][1])
    -- its click marks (the macro above) and does nothing else: no map, no waypoint (0.8.0)
    local set = ui.spy(ns.MapPins, "setWaypoint")
    local show = ui.spy(ns.UI.MapPulse, "show", function() end)
    fake.click(cover)
    assert.equal(0, set.n)
    assert.equal(0, show.n)
    assert.same({}, fake.openedMaps)
    -- the line stays bright under its cover
    assert.same(lit(LIGHT), { line.text:GetTextColor() })
    fake.leave(cover)
    fake.leave(line)
    assert.is_nil(Mark.covering(line))
    -- a line without an NPC gets no cover; its tooltip says what a click does (the step's 966)
    ns.UI.TaskBox.model = function() return { title = "Hunt", lines = { { text = "Explore the cave", done = false } } } end
    Section.refresh()
    fake.flush()
    fake.enter(line)
    assert.is_nil(Mark.covering(line))
    assert.same({ { LOG_TIP, GOLD[1], GOLD[2], GOLD[3] }, { CTRL_TIP, GOLD[1], GOLD[2], GOLD[3] } }, tipLines(fake))
    fake.leave(line)
    assert.is_false(fake.tooltip:IsShown())
    assert.same({}, env.errors)
  end)

  it("Shift+click marking is off in combat", function()
    local ns, env, fake, _, Section = load()
    local Mark = ns.UI.Mark
    killWaypoint(ns, fake, 3)
    local line = Section.frame.lines[1]
    ns.Events.dispatch("PLAYER_REGEN_DISABLED")
    fake.combat(true)
    fake.shift = true
    fake.enter(line)
    assert.is_nil(Mark.covering(line))
    assert.equal(LOG_COMBAT_TIP, fake.tooltip.lines[1][1])
    fake.leave(line)
    assert.equal(0, #fake.blocked)
    -- the fight is over: Shift+click marks again
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    fake.flush()
    fake.shift = false
    fake.enter(line)
    assert.equal(LOG_MARK_TIP, fake.tooltip.lines[1][1])
    fake.leave(line)
    assert.same({}, env.errors)
  end)

  describe("the header menu (right-click)", function()
    it("Pause guide, Open the book, Reset position, Hide this section", function()
      local ns, env, fake, out, Section = load({ chardb = {}, state = G18,
        db = { settings = { sectionPos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 } } } })
      local f = Section.frame
      local Guide = ns.UI.Guide
      rightClick(f.header)
      assert.equal(f.header, fake.menu.owner)
      assert.equal("Leveling Advisor", fake.menu.title)
      -- nothing to hand in: the turn-in entry greyed out (0.8.1)
      assert.same({ "Pause guide", "Turn in finished quests", "Recalculate route", "Show the tour", "Open the book",
        "Reset position", "Hide this section" }, ui.labels(fake))
      assert.is_false(ui.button(fake, "Turn in finished quests").enabled)
      ui.button(fake, "Pause guide").fn()
      assert.is_true(Guide.paused())
      assert.equal(PREFIX .. "guide paused — click Resume leveling guide to continue.", out[#out])
      assert.equal("Guide: paused. Type /advisor guide resume to continue.", Guide.describe())
      rightClick(f.header)
      assert.same({ "Turn in finished quests", "Resume leveling guide", "Recalculate route", "Show the tour",
        "Open the book", "Reset position", "Hide this section" }, ui.labels(fake))
      assert.is_true(ui.button(fake, "Resume leveling guide").enabled)
      ui.button(fake, "Resume leveling guide").fn()
      assert.is_false(Guide.paused())
      rightClick(f.header)
      ui.button(fake, "Open the book").fn()
      assert.is_true(ns.UI.isShown())
      rightClick(f.header)
      ui.button(fake, "Reset position").fn()
      assert.is_nil(ns.Settings.get("sectionPos"))
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { f:GetPoint(1) })
      rightClick(f.header)
      ui.button(fake, "Hide this section").fn()
      assert.is_false(ns.Settings.get("taskBox"))
      fake.flush()
      assert.is_false(f:IsShown())
      assert.equal(PREFIX .. "The Leveling Advisor section is hidden. Turn it back on in /advisor settings.", out[#out])
      assert.same({}, env.errors)
    end)

    it("with the guide off Resume leveling guide turns it on; a left click opens no menu", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3)
      local h = Section.frame.header
      leftClick(h)
      assert.is_nil(fake.menu)
      rightClick(h)
      assert.same({ "Turn in finished quests", "Resume leveling guide", "Recalculate route", "Show the tour",
        "Open the book", "Reset position", "Hide this section" }, ui.labels(fake))
      assert.is_true(ui.button(fake, "Resume leveling guide").enabled)
      ui.button(fake, "Resume leveling guide").fn()
      assert.is_true(ns.UI.Guide.enabled())
      assert.same({}, env.errors)
    end)

    it("Reset position in combat says the move waits for the end of the fight", function()
      local tracker = at(1650, 1900, 800, 300)
      local ns, env, fake, out, Section = load({ globals = { ObjectiveTrackerFrame = tracker },
        db = { settings = { sectionPos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 } } } })
      local f = Section.frame
      fake.combat(true)
      rightClick(f.header)
      ui.button(fake, "Reset position").fn()
      assert.equal(PREFIX .. "The Leveling Advisor section goes back to its default spot after the fight.", out[#out])
      assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { f:GetPoint(1) })
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("without MenuUtil a right-click does nothing", function()
      local _, env, _, _, Section = load({ without = { "MenuUtil" } })
      rightClick(Section.frame.header)
      assert.same({}, env.errors)
    end)
  end)

  -----------------------------------------------------------------------------
  -- Its place.
  -----------------------------------------------------------------------------
  describe("its place", function()
    it("left of the quest tracker, top edges level; under it without room; without it, under the minimap", function()
      local tracker = at(1650, 1900, 800, 300)
      local _, env, _, _, Section = load({ globals = { ObjectiveTrackerFrame = tracker } })
      local f = Section.frame
      assert.equal(1, f:GetNumPoints())
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      -- a scaled tracker: placed on the screen (left 825 * 2 = 1650)
      local _, env2, _, _, Section2 = load({ globals = { ObjectiveTrackerFrame = at(825, 950, 400, 150, 2) } })
      assert.same({ "TOPRIGHT", env2.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { Section2.frame:GetPoint(1) })
      -- no room on the left: under it
      local _, env3, _, _, Section3 = load({ globals = { ObjectiveTrackerFrame = at(100, 350, 800, 300) } })
      assert.same({ "TOP", env3.UIParent, "BOTTOMLEFT", 225, 300 }, { Section3.frame:GetPoint(1) })
      -- no tracker, or one without a position
      local _, env4, _, _, Section4 = load()
      assert.same({ "TOPRIGHT", env4.UIParent, "TOPRIGHT", -80, -260 }, { Section4.frame:GetPoint(1) })
      local _, env5, _, _, Section5 = load({ globals = { ObjectiveTrackerFrame = { name = "ObjectiveTrackerFrame" } } })
      assert.same({ "TOPRIGHT", env5.UIParent, "TOPRIGHT", -80, -260 }, { Section5.frame:GetPoint(1) })
      for _, e in ipairs({ env, env2, env3, env4, env5 }) do assert.same({}, e.errors) end
    end)

    it("a secret or unreadable corner counts as no tracker", function()
      local secret
      local tracker = { name = "ObjectiveTrackerFrame", GetLeft = function() return secret end,
        GetTop = function() return 800 end, GetRight = function() error("boom") end, GetBottom = function() return 0 / 0 end }
      local ns, env, fake, _, Section = load({ globals = { ObjectiveTrackerFrame = tracker } })
      secret = fake.SECRET
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { Section.frame:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("PLAYER_ENTERING_WORLD, EDIT_MODE_LAYOUTS_UPDATED, EditMode.Exit, UI_SCALE_CHANGED and the tracker's ADDON_LOADED re-place it", function()
      local rect = { l = 1650, r = 1900, t = 800, b = 300 }
      local callbacks = {}
      local registry = { RegisterCallback = function(_, event, fn, owner)
        callbacks[event] = function(...) fn(owner, ...) end
      end }
      local ns, env, _, _, Section = load({ globals = { ObjectiveTrackerFrame = movable(rect), EventRegistry = registry } })
      local f = Section.frame
      local function x() return select(4, f:GetPoint(1)) end
      assert.equal(1650 - GAP, x())
      local triggers = {
        function() ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, true) end,
        function() ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED") end,
        function() callbacks["EditMode.Exit"]() end,
        function() ns.Events.dispatch("UI_SCALE_CHANGED") end,
        function() ns.Events.dispatch("ADDON_LOADED", "Blizzard_ObjectiveTracker") end,
      }
      for i, trigger in ipairs(triggers) do
        rect.l = 1650 - 10 * i
        trigger()
        assert.equal(rect.l - GAP, x(), "trigger " .. i)
      end
      -- another addon's load moves nothing
      rect.l = 1500
      ns.Events.dispatch("ADDON_LOADED", "SomeOtherAddon")
      assert.equal(1600 - GAP, x())
      assert.same({}, env.errors)
    end)

    it("while the tracker is hidden its last shown corner holds; shown again, the live one", function()
      local rect = { l = 1650, r = 1900, t = 800, b = 300 }
      local tracker = movable(rect)
      local shown = true
      tracker.IsShown = function() return shown end
      local ns, env, _, _, Section = load({ globals = { ObjectiveTrackerFrame = tracker } })
      local f = Section.frame
      local LEFT = { "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }
      assert.same(LEFT, { f:GetPoint(1) })
      -- nothing tracked: the tracker hides and its rectangle drifts
      shown = false
      rect.l, rect.t = 900, 400
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      assert.same(LEFT, { f:GetPoint(1) })
      shown = true
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 900 - GAP, 400 }, { f:GetPoint(1) })
      -- hidden from the start: its rectangle is all there is
      shown = false
      local tracker2 = movable({ l = 1650, r = 1900, t = 800, b = 300 })
      tracker2.IsShown = function() return false end
      local _, env2, _, _, Section2 = load({ globals = { ObjectiveTrackerFrame = tracker2 } })
      assert.same({ "TOPRIGHT", env2.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { Section2.frame:GetPoint(1) })
      assert.same({}, env.errors)
      assert.same({}, env2.errors)
    end)

    it("in combat the move waits for PLAYER_REGEN_ENABLED, with no error", function()
      local rect = { l = 1650, r = 1900, t = 800, b = 300 }
      local ns, env, fake, _, Section = load({ globals = { ObjectiveTrackerFrame = movable(rect) } })
      local f = Section.frame
      local LEFT = { "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }
      assert.same(LEFT, { f:GetPoint(1) })
      fake.combat(true)
      rect.l = 1500
      local set = ui.spy(f, "SetPoint")
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      ns.Events.dispatch("UI_SCALE_CHANGED")
      killWaypoint(ns, fake, 3) -- shows and lays out in combat, but stays where it is
      assert.is_true(f:IsShown())
      assert.equal(0, set.n)
      assert.same(LEFT, { f:GetPoint(1) })
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1500 - GAP, 800 }, { f:GetPoint(1) })
      assert.equal(0, #fake.blocked)
      -- the tracker gone in combat: the fallback spot after the fight
      fake.combat(true)
      env.ObjectiveTrackerFrame = nil
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("stays put on a refresh once a shown tracker gave its spot: the tracker growing never moves its top", function()
      -- the owner, 2026-12-05: the top stays where it is, the lines fill downwards
      local rect = { l = 100, r = 350, t = 800, b = 300 }
      local ns, env, fake, _, Section = load({ globals = { ObjectiveTrackerFrame = movable(rect) } })
      local f = Section.frame
      assert.same({ "TOP", env.UIParent, "BOTTOMLEFT", 225, 300 }, { f:GetPoint(1) })
      rect.b = 200 -- a quest more in the tracker
      killWaypoint(ns, fake, 3)
      assert.same({ "TOP", env.UIParent, "BOTTOMLEFT", 225, 300 }, { f:GetPoint(1) })
      -- the tracker moved (Edit Mode): the default spot is worked out again
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      assert.same({ "TOP", env.UIParent, "BOTTOMLEFT", 225, 200 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("without the tracker at login, a refresh places it next to the tracker once it is there", function()
      local ns, env, fake, _, Section = load({})
      local f = Section.frame
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { f:GetPoint(1) }) -- the fallback
      local rect = { l = 1650, r = 1900, t = 800, b = 300 }
      env.ObjectiveTrackerFrame = movable(rect)
      killWaypoint(ns, fake, 3)
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      rect.t = 700 -- then the tracker's changes leave it
      killWaypoint(ns, fake, 2)
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("a drop where the client anchors the middle is saved by the section's top edge", function()
      -- a drop in the screen's middle band: StopMovingOrSizing anchors it LEFT, CENTER or RIGHT,
      -- so it would grow up and down; its top is kept instead (the owner, 2026-12-05)
      local ns, env, _, _, Section = load({ globals = { ObjectiveTrackerFrame = at(1650, 1900, 800, 300) } })
      local f, h = Section.frame, Section.frame.header
      env.UIParent.GetTop = function() return 1080 end
      h:GetScript("OnDragStart")(h, "LeftButton")
      f:ClearAllPoints()
      f:SetPoint("RIGHT", env.UIParent, "RIGHT", -300, 40)
      f.GetTop = function() return 700 end
      h:GetScript("OnDragStop")(h)
      assert.same({ point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -300, y = -380 }, ns.Settings.get("sectionPos"))
      assert.equal(1, f:GetNumPoints())
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -300, -380 }, { f:GetPoint(1) })
      -- CENTER keeps the middle: TOP
      h:GetScript("OnDragStart")(h, "LeftButton")
      f:ClearAllPoints()
      f:SetPoint("CENTER", env.UIParent, "CENTER", 12, 0)
      f.GetTop = function() return 640 end
      h:GetScript("OnDragStop")(h)
      assert.same({ point = "TOP", relPoint = "TOP", x = 12, y = -440 }, ns.Settings.get("sectionPos"))
      assert.same({}, env.errors)
    end)

    it("a spot saved by its middle (before 1.3.0) is kept by its top from the next refresh", function()
      local ns, env, fake, _, Section = load({ db = { settings = { sectionPos =
        { point = "LEFT", relPoint = "LEFT", x = 40, y = 25 } } },
        globals = { ObjectiveTrackerFrame = at(1650, 1900, 800, 300) } })
      local f = Section.frame
      assert.same({ "LEFT", env.UIParent, "LEFT", 40, 25 }, { f:GetPoint(1) })
      env.UIParent.GetTop = function() return 1080 end
      f.GetTop = function() return 900 end
      killWaypoint(ns, fake, 3)
      assert.same({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 40, y = -180 }, ns.Settings.get("sectionPos"))
      assert.same({ "TOPLEFT", env.UIParent, "TOPLEFT", 40, -180 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)

    it("a drag on the header saves a free spot per account; it wins; reset clears it", function()
      local tracker = at(1650, 1900, 800, 300)
      local ns, env, fake, out, Section = load({ globals = { ObjectiveTrackerFrame = tracker } })
      local f = Section.frame
      local h = f.header
      assert.same({ "LeftButton" }, h.drag)
      assert.is_true(h.mouse)
      h:GetScript("OnDragStart")(h, "LeftButton")
      assert.is_true(f.moving)
      -- a re-place while dragging leaves it alone
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      f:ClearAllPoints() -- where the client leaves it
      f:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500)
      h:GetScript("OnDragStop")(h)
      assert.is_false(f.moving)
      local saved = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 }
      assert.same(saved, ns.Settings.get("sectionPos"))
      assert.same(saved, ns.db.settings.sectionPos) -- per account
      -- the saved spot wins over every re-place
      ns.Events.dispatch("EDIT_MODE_LAYOUTS_UPDATED")
      ns.Events.dispatch("PLAYER_ENTERING_WORLD", false, false)
      killWaypoint(ns, fake, 3)
      assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { f:GetPoint(1) })
      -- and at login
      local _, env2, _, _, Section2 = load({ db = { settings = { sectionPos = saved } },
        globals = { ObjectiveTrackerFrame = tracker } })
      assert.equal(1, Section2.frame:GetNumPoints())
      assert.same({ "TOPLEFT", env2.UIParent, "BOTTOMLEFT", 100, 500 }, { Section2.frame:GetPoint(1) })
      -- reset: back next to the tracker
      assert.is_true(Section.resetPosition())
      assert.is_nil(ns.Settings.get("sectionPos"))
      assert.equal(1, f:GetNumPoints())
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      -- no drag in combat
      fake.combat(true)
      h:GetScript("OnDragStart")(h, "LeftButton")
      assert.is_false(f.moving)
      assert.same({}, env.errors)
      assert.same({}, env2.errors)
    end)

    it("a quest tracker that loads later becomes the anchor; in combat after the fight", function()
      local ns, env, fake, _, Section = load()
      local f = Section.frame
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { f:GetPoint(1) })
      env.ObjectiveTrackerFrame = at(1650, 1900, 800, 300)
      fake.combat(true)
      ns.Events.dispatch("ADDON_LOADED", "Blizzard_ObjectiveTracker")
      assert.same({ "TOPRIGHT", env.UIParent, "TOPRIGHT", -80, -260 }, { f:GetPoint(1) })
      fake.combat(false)
      ns.Events.dispatch("PLAYER_REGEN_ENABLED")
      assert.same({ "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }, { f:GetPoint(1) })
      assert.same({}, env.errors)
    end)
  end)

  -----------------------------------------------------------------------------
  -- Follows Show on Map, arrivals, and the live quest log (moved from the task box).
  -----------------------------------------------------------------------------
  describe("follows Show on Map for a quest in the log", function()
    it("shows the objectives, hides when another quest is tracked, and the latest choice wins", function()
      local ns, env, fake, _, Section = load()
      kills(fake, 3)
      assert.is_true(ns.UI.Nav.showQuest(966))
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      assert.is_true(fake.visible(fake.text("Kill " .. KILL)))
      assert.equal("3/10", Section.frame.lines[1].progress:GetText())
      -- a waypoint of ours: the client super-tracks it, and tracks no quest any more
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.equal(0, env.C_SuperTrack.GetSuperTrackedQuestID())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text(PICKUP)))
      -- the player tracks 966 again (the quest tracker): it wins while the waypoint stays
      fake.superTrackedQuest = 966
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text("Kill " .. KILL)))
      ns.MapPins.releaseOurs()
      fake.flush()
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      fake.superTrackedQuest = 4730
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      fake.flush()
      assert.is_nil(ns.MapPins.task())
      assert.is_false(Section.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("Show on Map over the guide's waypoint shows the tracked quest; the guide's next waypoint wins", function()
      local ns, env, fake, _, Section = load({ chardb = {}, state = G18 }) -- the guide is on
      kills(fake, 3)
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.is_true(fake.visible(fake.text(PICKUP)))
      assert.is_true(ns.UI.Nav.showQuest(966))
      fake.flush()
      assert.is_true(ns.MapPins.isOurWaypoint()) -- the guide's waypoint is still there
      assert.equal(966, fake.superTrackedQuest)
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.is_true(Section.frame:IsShown())
      assert.equal("Kill " .. KILL, Section.frame.lines[1].text:GetText())
      assert.equal("3/10", Section.frame.lines[1].progress:GetText())
      assert.is_nil(fake.text(PICKUP))
      -- resuming sets its waypoint again: the client tracks it instead of the quest
      assert.equal("set", ns.UI.Guide.continue())
      fake.flush()
      assert.equal(0, env.C_SuperTrack.GetSuperTrackedQuestID())
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.equal(PICKUP, Section.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)
  end)

  -- Review I1 (0.5.0): the game clears the user waypoint when the player arrives at it.
  describe("stays when the game clears our waypoint on arrival", function()

    -- the player stands at x, y (0-1) on Darkshore
    local function standAt(env, x, y)
      env.C_Map.GetPlayerMapPosition = function(mapID, unit)
        if mapID == 1439 and unit == "player" then return ui.vector(x, y) end
      end
    end

    local function cleared(ns, fake)
      fake.setUserWaypoint(nil)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
    end

    it("keeps the task with live counts until the task is done; a click shows its place on the map", function()
      local ns, env, fake, _, Section = load()
      local computes = ns.Advisor.computes
      killWaypoint(ns, fake, 3) -- at 56.0, 26.0
      standAt(env, 0.561, 0.262)
      cleared(ns, fake)
      assert.is_true(Section.frame:IsShown())
      assert.same({ actions = { { 966, "objective" } } }, ns.MapPins.task())
      assert.equal("3/10", Section.frame.lines[1].progress:GetText())
      -- the reached spot, on the map; no waypoint comes back (0.8.0)
      local show = ui.spy(ns.UI.MapPulse, "show", function() end)
      leftClick(Section.frame.block)
      assert.same({ 1439, 56.0, 26.0 }, { show.calls[1][1], show.calls[1][2], show.calls[1][3] })
      assert.is_nil(fake.userWaypoint)
      kills(fake, 4)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      assert.equal("4/10", Section.frame.lines[1].progress:GetText())
      -- the player walks off; another update without a waypoint changes nothing
      standAt(env, 0.9, 0.9)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      kills(fake, 10)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.equal(computes, ns.Advisor.computes)
      assert.same({}, env.errors)
    end)

    it("arrival means within 40 yards (the guide's rule): a clear 42 yards away hides the section", function()
      local function clearedFrom(yards)
        local ns, env, fake, _, Section = load()
        killWaypoint(ns, fake, 3)
        local perPercent = ns.Geo.distance(ns.Advisor.db, { 1439, 56.0, 26.0 }, { 1439, 57.0, 26.0 })
        standAt(env, (56.0 + yards / perPercent) / 100, 0.26)
        cleared(ns, fake)
        assert.same({}, env.errors)
        return Section.frame:IsShown(), ns.MapPins.task()
      end
      local shown, task = clearedFrom(38)
      assert.is_true(shown)
      assert.same({ actions = { { 966, "objective" } } }, task)
      shown, task = clearedFrom(42)
      assert.is_false(shown)
      assert.is_nil(task)
    end)

    it("ends with a waypoint that is not ours, a new waypoint of ours, or releaseOurs", function()
      local ns, env, fake, _, Section = load()
      standAt(env, 0.561, 0.262)
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(Section.frame:IsShown())
      -- the player's own waypoint; removing it again does not bring the task back
      fake.setUserWaypoint(1439, 0.50, 0.50)
      ns.Events.dispatch("USER_WAYPOINT_UPDATED")
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      cleared(ns, fake)
      assert.is_false(Section.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      -- reached again, then released (the guide turned off)
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(Section.frame:IsShown())
      ns.MapPins.releaseOurs()
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.is_nil(ns.MapPins.task())
      -- reached again, then a new waypoint of ours
      killWaypoint(ns, fake, 3)
      cleared(ns, fake)
      assert.is_true(Section.frame:IsShown())
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      assert.equal(PICKUP, Section.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)

    it("an objective task hides once the live log finishes that objective (0.6.1 Task 13)", function()
      local ns, env, fake, _, Section = load({ patch = function(data)
        withKill(data)
        data.quests[966][13] = { { 1439, 56.0, 26.0, 1 }, { 1439, 58.0, 28.0, 2 } }
        data.quests[966][26][2] = { 1, 602, "Grell", 6 }
      end })
      local function log(boars, grell)
        fake.setLog(966, { complete = false, objectives = {
          { text = KILL .. " slain: " .. boars .. "/10", type = "monster", finished = boars >= 10, numFulfilled = boars, numRequired = 10 },
          { text = "Grell slain: " .. grell .. "/6", type = "monster", finished = grell >= 6, numFulfilled = grell, numRequired = 6 } } })
      end
      log(3, 0)
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective", 1 } }, objectiveIndex = 1 } }, { quiet = true }))
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      log(10, 0)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      -- a mini map point's task (the index only orders the lines) stays while the quest is open
      assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
        task = { actions = { { 966, "objective" } }, objectiveIndex = 1 } }, { quiet = true }))
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("the guide's waypoint reached: the section stays and the guide does not pause", function()
      local ns, env, fake, _, Section = load({ chardb = {}, state = G18 }) -- the guide is on
      assert.same({ actions = { { 4763, "pickup" } } }, ns.MapPins.task())
      standAt(env, 0.375, 0.402)
      cleared(ns, fake)
      assert.is_false(ns.UI.Guide.paused())
      assert.is_true(Section.frame:IsShown())
      assert.equal(PICKUP, Section.frame.lines[1].text:GetText())
      assert.same({}, env.errors)
    end)
  end)

  -- The advisor's state only changes on a compute (book or map open, or a guide ask):
  -- the live quest log decides that an action is done.
  describe("hides when the live quest log shows the task done, with no compute", function()
    it("a pickup accepted: the next open action shows, then nothing", function()
      local ns, env, fake, _, Section = load()
      local computes = ns.Advisor.computes
      fake.setLog(4730, { complete = true, objectives = {} }) -- in the log, as in S18
      waypoint(ns, { { 4763, "pickup" }, { 4730, "turnin" } }, 37.4, 40.1)
      fake.flush()
      assert.is_true(fake.visible(fake.text(PICKUP)))
      fake.setLog(4763, { objectives = {} }) -- accepted: in the log now
      ns.Events.dispatch("QUEST_ACCEPTED", 4763)
      fake.flush()
      assert.is_true(fake.visible(fake.text("Turn in to " .. KILL)))
      assert.is_nil(fake.text(PICKUP))
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.equal(0, #shownCovers(fake))
      assert.equal(computes, ns.Advisor.computes) -- the book and the map are closed
      assert.same({}, env.errors)
    end)

    it("the last kill: hidden, not 'Go to the waypoint'", function()
      local ns, env, fake, _, Section = load()
      local computes = ns.Advisor.computes
      killWaypoint(ns, fake, 9)
      assert.equal("9/10", Section.frame.lines[1].progress:GetText())
      kills(fake, 10)
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.is_false(fake.visible(fake.text("Go to the waypoint")))
      assert.equal(0, #shownCovers(fake))
      assert.equal(computes, ns.Advisor.computes)
      assert.same({}, env.errors)
    end)

    it("a turn-in flagged completed", function()
      local ns, env, fake, _, Section = load()
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      env.C_QuestLog = { IsQuestFlaggedCompleted = function(id) return id == 4730 end }
      ns.Events.dispatch("QUEST_TURNED_IN", 4730)
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.same({}, env.errors)
    end)

    -- Review M2 (0.5.0): an abandoned quest is neither in the log nor flagged completed.
    it("an abandoned quest: its objective and turn-in tasks hide; a pickup stays", function()
      local ns, env, fake, _, Section = load()
      killWaypoint(ns, fake, 3)
      assert.is_true(Section.frame:IsShown())
      fake.setLog(966, nil) -- abandoned
      ns.Events.dispatch("QUEST_REMOVED", 966)
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      assert.equal(0, #shownCovers(fake))
      fake.setLog(4730, { complete = true, objectives = {} })
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0)
      fake.flush()
      assert.equal("Turn in to " .. KILL, Section.frame.lines[1].text:GetText())
      assert.is_true(Section.frame:IsShown())
      fake.setLog(4730, nil)
      ns.Events.dispatch("QUEST_REMOVED", 4730)
      fake.flush()
      assert.is_false(Section.frame:IsShown())
      -- a pickup is for a quest not in the log yet
      waypoint(ns, { { 4763, "pickup" } }, 37.4, 40.1)
      fake.flush()
      assert.equal(PICKUP, Section.frame.lines[1].text:GetText())
      assert.is_true(Section.frame:IsShown())
      assert.same({}, env.errors)
    end)

    it("an abandoned quest: without a working quest log API the task stays", function()
      local ns, env, fake, _, Section = load()
      waypoint(ns, { { 4730, "turnin" } }, 37.0, 44.0) -- no C_QuestLog at all
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      env.C_QuestLog = { GetLogIndexForQuestID = function() error("boom") end }
      ns.Events.dispatch("QUEST_LOG_UPDATE")
      fake.flush()
      assert.is_true(Section.frame:IsShown())
      assert.same({}, env.errors)
    end)
  end)

  -----------------------------------------------------------------------------
  -- Settings and slash commands.
  -----------------------------------------------------------------------------
  it("its settings ask the advisor for no compute", function()
    local ns, env = load()
    local n = 0
    local orig = ns.Advisor.scheduler.request
    ns.Advisor.scheduler.request = function(...) n = n + 1; return orig(...) end
    ns.Settings.set("sectionPos", { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 1, y = 2 })
    ns.Settings.set("sectionCollapsed", true)
    ns.Settings.set("taskBox", false)
    ns.Settings.set("markerIcon", 3)
    assert.equal(0, n)
    ns.Settings.set("elite", false) -- the engine reads this one
    assert.equal(1, n)
    assert.same({}, env.errors)
  end)

  it("/advisor tracker reset (and the old /advisor box reset) put it back; in combat after the fight", function()
    local tracker = at(1650, 1900, 800, 300)
    local pos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 100, y = 500 }
    local ns, env, fake, out, Section = load({ db = { settings = { sectionPos = pos } },
      globals = { ObjectiveTrackerFrame = tracker } })
    local f = Section.frame
    local LEFT = { "TOPRIGHT", env.UIParent, "BOTTOMLEFT", 1650 - GAP, 800 }
    ns.Slash.handle("tracker reset")
    assert.is_nil(ns.Settings.get("sectionPos"))
    assert.same(LEFT, { f:GetPoint(1) })
    assert.equal(PREFIX .. "The Leveling Advisor section is back in its default spot.", out[#out])
    ns.Settings.set("sectionPos", pos)
    ns.Slash.handle("box reset")
    assert.is_nil(ns.Settings.get("sectionPos"))
    assert.equal(PREFIX .. "The Leveling Advisor section is back in its default spot.", out[#out])
    -- in combat the move waits for the end of the fight
    ns.Settings.set("sectionPos", pos)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500)
    fake.combat(true)
    ns.Slash.handle("tracker reset")
    assert.is_nil(ns.Settings.get("sectionPos"))
    assert.equal(PREFIX .. "The Leveling Advisor section goes back to its default spot after the fight.", out[#out])
    assert.same({ "TOPLEFT", env.UIParent, "BOTTOMLEFT", 100, 500 }, { f:GetPoint(1) })
    fake.combat(false)
    ns.Events.dispatch("PLAYER_REGEN_ENABLED")
    assert.equal(1, f:GetNumPoints())
    assert.same(LEFT, { f:GetPoint(1) })
    -- usage
    ns.Slash.handle("tracker")
    assert.equal(PREFIX .. "Usage: /advisor tracker reset", out[#out])
    ns.Slash.handle("box")
    assert.equal(PREFIX .. "Usage: /advisor tracker reset", out[#out])
    assert.same({}, env.errors)
  end)

  it("the reset lines are translated", function()
    local ns, env, fake, out = load({ globals = { GetLocale = function() return "deDE" end } })
    for _, english in ipairs({ "The Leveling Advisor section goes back to its default spot after the fight.",
        "The Leveling Advisor section is back in its default spot." }) do
      fake.combat(english:find("fight", 1, true) ~= nil)
      ns.Slash.handle("tracker reset")
      assert.equal(PREFIX .. ns.L[english], out[#out])
      assert.are_not.equal(english, ns.L[english])
    end
    assert.same({}, env.errors)
  end)

  it("without the section /advisor tracker reset says so", function()
    local ns, env, _, out = load()
    ns.UI.Section = nil
    ns.Slash.handle("tracker reset")
    assert.equal(PREFIX .. "The Leveling Advisor section is not available.", out[#out])
    assert.same({}, env.errors)
  end)

  it("help lists tracker reset; debug prints the mark and section lines, with or without the guide", function()
    local ns, env, fake, out, Section = load({ globals = { ObjectiveTrackerFrame = at(1650, 1900, 800, 300) } })
    killWaypoint(ns, fake, 3)
    ns.Slash.handle("help")
    assert.is_true(ui.saidExactly(out, "  /advisor tracker reset — put the Leveling Advisor section back in its default spot"))
    assert.is_false(ui.saidExactly(out, "  /advisor box reset — put the waypoint box back in its default spot"))
    ns.Slash.handle("debug")
    assert.is_true(ui.saidExactly(out, PREFIX .. ns.UI.Mark.debugLine()))
    assert.is_true(ui.saidExactly(out, PREFIX .. Section.debugLine()))
    assert.equal("section: shown, lines 1, covers 1, spot left, look own", Section.debugLine())
    ns.UI.Guide = nil
    ns.Slash.handle("debug")
    assert.is_true(ui.saidExactly(out, PREFIX .. Section.debugLine()))
    assert.same({}, env.errors)
  end)
end)
