-- A tooltip on every button (0.8.0 Task 2; spec docs/superpowers/specs/2026-11-30-080-clear-guide-
-- modes-design.md, Goal 2): every clickable control the addon builds says what a click does, in one
-- or two plain sentences translated in all 8 locales.
--
-- The book (main page, zone page with a quest's detail and its Unlock Path, dungeon page, search),
-- the Leveling Advisor section, the compass, the minimap button, the quest log's side tab, the
-- Options page and the export window's close button are built, and every clickable control under
-- them is hovered: a tooltip shows, it is the control's own, its text is Style.tooltip's and a key
-- every locale file translates, and its title (if any) is a translated key or the addon's name.
-- Two kinds draw their own:
--   * an item button shows the game's item tooltip;
--   * a marker of the detail page's mini map names what is there and says "Click: set waypoint",
--     as the world map's pins do.
-- Mark's Shift+click covers are Mark's own (spec/addon/mark_spec.lua). The menus' items carry the
-- menu's own title-and-text tooltip (SetTitleAndTextTooltip), checked the same way.
local ui = require("spec.helpers.ui")

local CODES = { "deDE", "frFR", "es", "ptBR", "ruRU", "koKR", "zhTW", "zhCN" }
local TITLE = "Leveling Advisor" -- the addon's name: never translated
local CLICK_MARKER = "Click: set waypoint"

-- The table each locale file registers, read once.
local tables
local function locales()
  if tables then return tables end
  tables = {}
  for _, code in ipairs(CODES) do
    local got
    local ns = { Locale = { code = code, register = function(c, t) if c == code then got = t end end } }
    assert(loadfile("LevelingAdvisor/Locales/" .. code .. ".lua"))("LevelingAdvisor", ns)
    tables[code] = assert(got, code)
  end
  return tables
end

-- Nil when every locale file translates `text` (an English key); else why not.
local function untranslated(text)
  if type(text) ~= "string" or text == "" then return "no text" end
  for _, code in ipairs(CODES) do
    local v = locales()[code][text]
    if type(v) ~= "string" or v == "" then return "not translated in " .. code .. ": " .. text end
  end
  return nil
end

-- A control a click (or a drag of its thumb, or typing) acts on. Mark's covers are Mark's.
local CLICKS = { "OnClick", "PreClick", "PostClick", "OnMouseDown", "OnMouseUp" }
local function clickable(w)
  if tostring(w.template):find("ActionButtonTemplate", 1, true) then return false end
  if w.kind == "EditBox" then return true end
  if w.kind == "Slider" then return w.scripts.OnValueChanged ~= nil end
  for _, s in ipairs(CLICKS) do
    if w.scripts[s] then return true end
  end
  return false
end

-- root and every frame under it, depth first.
local function descendants(root, out)
  out = out or {}
  out[#out + 1] = root
  for _, c in ipairs({ root:GetChildren() }) do descendants(c, out) end
  return out
end

local function hover(fake, w)
  fake.enter(w)
  local tip = fake.tooltip
  local shown, owner, itemID, lines = tip:IsShown(), tip:GetOwner(), tip.itemID, {}
  for i, l in ipairs(tip.lines) do lines[i] = tostring(l[1]) end
  fake.leave(w)
  return shown and owner == w, lines, itemID
end

-- Why w's tooltip falls short, or nil.
local function problem(fake, w)
  if w.laMini ~= nil then -- an item button (UI/Items.lua): the game's item tooltip
    if w.laItemID == nil then return nil end -- an empty slot does nothing
    local _, _, itemID = hover(fake, w)
    return itemID ~= w.laItemID and "no item tooltip" or nil
  end
  local own, lines = hover(fake, w)
  if not own then return "no tooltip of its own on hover" end
  if w.shield ~= nil and w.dot ~= nil then -- a mini map marker (UI/MiniMap.lua)
    for _, l in ipairs(lines) do
      if l:find(CLICK_MARKER, 1, true) then return untranslated(CLICK_MARKER) end
    end
    return "no " .. CLICK_MARKER .. " line"
  end
  local why = untranslated(w.laTipText)
  if why then return "text (Style.tooltip): " .. why end
  if w.laTipMore ~= nil then -- one more line (the section's Ctrl+Right-click)
    why = untranslated(w.laTipMore)
    if why then return "more (Style.tooltip): " .. why end
  end
  local title = w.laTipTitle
  if title ~= nil and title ~= TITLE then
    why = untranslated(title)
    if why then return "title: " .. why end
  end
  return nil
end

local function name(w)
  local text = type(w.text) == "string" and w.text or w.laTipTitle or w.laTipText
  return (w:GetName() or w.kind) .. (text and (" \"" .. tostring(text) .. "\"") or "")
end

-- Hovers every clickable control under the roots. Returns the problems and the controls checked
-- (a set, added to `checked` when given).
local function sweep(fake, roots, checked)
  local problems = {}
  checked = checked or {}
  for _, root in ipairs(roots) do
    for _, w in ipairs(descendants(root)) do
      if clickable(w) then
        checked[w] = true
        local why = problem(fake, w)
        if why then problems[#problems + 1] = name(w) .. ": " .. why end
      end
    end
  end
  return problems, checked
end

local function assertSwept(fake, roots, checked)
  local problems
  problems, checked = sweep(fake, roots, checked)
  assert(#problems == 0, #problems .. " control(s) without a proper tooltip:\n" .. table.concat(problems, "\n"))
  return checked
end

-- The checked control whose text (its label) or tooltip title is s.
local function control(checked, s)
  for w in pairs(checked) do
    if w.text == s or w.laTipTitle == s then return w end
  end
  return nil
end

local function count(set)
  local n = 0
  for _ in pairs(set) do n = n + 1 end
  return n
end

-- Contract A record: an Alliance quest in Darkshore given by Sentinel Shaya (as ui_detail_spec).
local function Q(questName, all)
  local r = {}
  r[1] = questName; r[2] = 1; r[5] = 15; r[6] = 18; r[7] = 1
  r[8] = 1439; r[9] = 0; r[11] = { 1, 3649, 1439, 37.4, 40.1 }; r[12] = { 1, 3649, 1439, 37.4, 40.1 }
  r[14] = "Objective of " .. questName; r[17] = 1000; r[18] = 1
  if all then r[19] = { all = all } end
  return r
end

-- Leaders of the Fang (8105) needs 8104 <- 8103 <- 8102 <- 8101: an Unlock Path of four rows.
local function withFang(data)
  data.quests[8101] = Q("The Stagnant Oasis")
  data.quests[8102] = Q("Altered Beings", { 8101 })
  data.quests[8103] = Q("Hamuul Runetotem", { 8102 })
  data.quests[8104] = Q("Nara Wildmane", { 8103 })
  data.quests[8105] = Q("Leaders of the Fang", { 8104 })
end

local KILL = "Marine Tidehunter"

-- Quest 966 (in the S18 log) gets one kill objective: 10 Marine Tidehunters.
local function withKill(data)
  data.quests[966][26] = { { 1, 3371, KILL, 10 } }
end

-- The section shows our waypoint for 966's objectives, 3 of 10 killed: a line that names an NPC.
local function killWaypoint(ns, fake)
  fake.setLog(966, { complete = false, objectives = { { text = KILL .. " slain: 3/10",
    type = "monster", finished = false, numFulfilled = 3, numRequired = 10 } } })
  assert.is_true(ns.MapPins.setWaypoint({ mapID = 1439, x = 56.0, y = 26.0, quests = {},
    task = { actions = { { 966, "objective" } } } }, { quiet = true }))
  fake.flush()
end

describe("a tooltip on every button", function()
  it("the book: the main page, a zone page with a quest's detail and its Unlock Path, search", function()
    -- "Your route" folded: every quest keeps its row (ui_detail_spec)
    local ns, env, fake = ui.load({ state = "S18", patch = withFang, chardb = { collapsed = { route = true } } })
    fake.flush()
    local UI = ns.UI
    UI.open()
    local book = assert(UI.frame)
    local checked = assertSwept(fake, { book })
    -- the window's own controls and the main page's
    for _, s in ipairs({ "Close", "Settings", "Window size", "Elite quests", "Dungeons", "Search quests",
        "Guide: On", "Turn in finished quests", "Resume leveling guide" }) do
      assert(control(checked, s), "not checked: " .. s)
    end
    assert.is_truthy(checked[fake.rowFrame(4763)]) -- a quest row

    UI.show({ kind = "zone", mapID = 1439, questID = 4763 })
    checked = assertSwept(fake, { book }, checked)
    for _, s in ipairs({ "Back", "Show on Map" }) do assert(control(checked, s), "not checked: " .. s) end
    local detail = UI.RouteView.detail
    assert.is_truthy(checked[detail.parts.head.hit]) -- the quest's title: Shift+click, right-click
    assert.is_truthy(checked[detail.parts.giver.pin])
    local markers = fake.findAll(function(w) return checked[w] and w.shield ~= nil and w.dot ~= nil end)
    assert.is_true(#markers > 0)

    UI.show({ kind = "zone", mapID = 1439, questID = 8105 })
    checked = assertSwept(fake, { book }, checked)
    local up = detail.parts.unlock
    assert.is_truthy(checked[up.rows[1]])
    assert.is_truthy(checked[up.rows[1].pin])
    assert.is_truthy(checked[up.showAll])

    fake.type(fake.named("LevelingAdvisorSearchBox"), "the")
    assert.equal("search", UI.current().kind)
    checked = assertSwept(fake, { book }, checked)
    assert.is_true(count(checked) > 40)
    assert.same({}, env.errors)
  end)

  it("the book: the dungeon page, and a quest picked on it", function()
    local ns, env, fake = ui.load({ state = "S22" })
    fake.flush()
    local UI = ns.UI
    UI.open()
    UI.show({ kind = "dungeon", key = "BFD" })
    local dv = UI.RouteView.dungeonParts
    local checked = assertSwept(fake, { UI.frame })
    assert.is_truthy(checked[dv.mapButton])
    assert.is_truthy(checked[dv.pin])
    assert.is_truthy(checked[dv.back])
    UI.select(1199)
    checked = assertSwept(fake, { UI.frame }, checked)
    assert.is_truthy(checked[dv.backToDungeon])
    assert.same({}, env.errors)
  end)

  for _, native in ipairs({ true, false }) do
    it("the section (" .. (native and "the tracker's templates" or "its own look")
        .. "), the compass, the minimap button and the quest log's side tab", function()
      local ns, env, fake = ui.load({ state = "S18", patch = withKill, chardb = { settings = { guide = false } },
        trackerTemplates = native, minimap = true, questMap = "tabs" })
      fake.flush()
      killWaypoint(ns, fake)
      local section = ns.UI.Section.frame
      assert.is_true(section:IsShown())
      local mmButton = assert(fake.named("LevelingAdvisorMinimapButton"))
      local tab = assert(fake.named("LevelingAdvisorQuestLogTab1"))
      local compass = assert(ns.UI.Compass.frame)
      local checked = assertSwept(fake, { section, compass, mmButton, tab })
      for _, w in ipairs({ section.header, section.header.MinimizeButton, section.block, section.lines[1],
          compass, mmButton, tab }) do
        assert(checked[w], "not checked: " .. name(w))
      end
      assert.same({}, env.errors)
    end)
  end

  -- 0.9.1: the abandon confirm and the destroy prompt (UI/Abandon.lua), our own small frames
  it("the abandon confirm and the destroy prompt", function()
    local ns, env, fake = ui.load({ state = "S18", patch = withKill, chardb = { settings = { guide = false } } })
    fake.flush()
    killWaypoint(ns, fake)
    ns.UI.Abandon.confirm(966)
    local confirm = assert(fake.named("LevelingAdvisorAbandonFrame"))
    -- a destroy prompt: an abandoned quest's item left in the bags
    env.C_QuestLog.SetSelectedQuest = function() end
    env.C_QuestLog.SetAbandonQuest = function() end
    env.C_QuestLog.AbandonQuest = function() end
    env.C_QuestLog.GetNumQuestLogEntries = function() return 0 end -- the log, read for the items it needs
    env.C_QuestLog.GetInfo = function() return nil end
    env.C_Container = {
      GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
      GetContainerItemID = function() return 12346 end,
      GetContainerItemInfo = function() return { stackCount = 1 } end,
    }
    ns.Advisor.db.leftoverItems = function() return { 12346 } end
    fake.click(confirm.yes)
    fake.log[966] = nil
    ns.Events.dispatch("QUEST_REMOVED", 966)
    ns.Events.dispatch("BAG_UPDATE_DELAYED")
    fake.flush()
    local prompt = assert(fake.named("LevelingAdvisorDestroyFrame"))
    assert.is_true(prompt:IsShown())
    ns.UI.Abandon.confirm(966)
    local checked = assertSwept(fake, { confirm, prompt })
    for _, s in ipairs({ "Abandon", "Cancel", "Destroy", "Keep" }) do
      assert(control(checked, s), "not checked: " .. s)
    end
    assert.same({}, env.errors)
  end)

  it("the Options page: its checkboxes, marker icons, sliders and the tour button", function()
    local registered = {}
    local _, env, fake = ui.load({ state = "S18", globals = { Settings = {
      RegisterCanvasLayoutCategory = function(frame)
        registered.frame = frame
        return { GetID = function() return 1 end }
      end,
      RegisterAddOnCategory = function() end,
    } } })
    local panel = assert(registered.frame)
    local checked = assertSwept(fake, { panel })
    local kinds = {}
    for w in pairs(checked) do kinds[w.kind] = (kinds[w.kind] or 0) + 1 end
    -- the buttons: the 8 marker icons and Show the tour (1.2.0)
    assert.same({ CheckButton = 13, Button = 9, Slider = 5 }, kinds)
    assert.is_truthy(control(checked, "Show the tour"))
    assert.same({}, env.errors)
  end)

  -- The addon compartment's entry is a row of Blizzard's menu: the forever branch's
  -- AddonCompartment.lua passes funcOnEnter / funcOnLeave to the row's SetOnEnter / SetOnLeave
  -- (MenuUtil calls them with the row's frame and its description). Nothing is kept on the row.
  it("the addon compartment's entry", function()
    local ns, env, fake = ui.load({ state = "S18", compartment = true })
    local e = assert(fake.compartment[1])
    assert.is_function(e.funcOnEnter)
    assert.is_function(e.funcOnLeave)
    local row, description = fake.newFrame("Button"), {}
    e.funcOnEnter(row, description)
    local tip = fake.tooltip
    assert.is_true(tip:IsShown())
    assert.equal(row, tip:GetOwner())
    assert.equal("ANCHOR_LEFT", tip.anchor) -- the menu opens at the screen's right edge
    assert.same({ TITLE, "Opens or closes the leveling book." }, { tip.lines[1][1], tip.lines[2][1] })
    assert.is_nil(untranslated(tip.lines[2][1]))
    assert.is_nil(row.laTipText)
    assert.is_nil(row:GetScript("OnEnter"))
    e.funcOnLeave(row, description)
    assert.is_false(tip:IsShown())
    -- leaving keeps a tooltip another frame has taken
    e.funcOnEnter(row, description)
    local other = fake.newFrame("Frame")
    tip:SetOwner(other, "ANCHOR_RIGHT")
    tip:Show()
    e.funcOnLeave(row, description)
    assert.is_true(tip:IsShown())
    -- a click still toggles the book
    e.func()
    assert.is_true(ns.UI.isShown())
    assert.same({}, env.errors)
  end)

  -- /advisor export: the client's BasicFrameTemplateWithInset brings a close button (the fake
  -- adds it here). The copy box under it says what to do in its own hint line.
  it("the export window's close button", function()
    local ns, env, fake = ui.load({ state = "S18", wrap = { CreateFrame = function(create)
      return function(kind, frameName, parent, template)
        local f = create(kind, frameName, parent, template)
        if template == "BasicFrameTemplateWithInset" then f.CloseButton = create("Button", nil, f) end
        return f
      end
    end } })
    ns.Export.run()
    local close = assert(fake.named("LevelingAdvisorExportFrame")).CloseButton
    assert.is_nil(problem(fake, close))
    assert.same({ "Close", "Closes this window." }, { close.laTipTitle, close.laTipText })
    assert.same({}, env.errors)
  end)
end)

describe("a tooltip on every menu item", function()
  -- Menu items named by a formatted key: their title is their label, filled in ("Abandon The
  -- Tower of Althalaxx"); the key is what must be translated. So is a formatted line of a text
  -- (a greyed-out "Recalculate route" names the entry to click first, 1.0.0).
  local FORMATTED = { "Abandon %s", "Works while the guide runs. Click %s first." }
  local function keyOf(title)
    for _, key in ipairs(FORMATTED) do
      if tostring(title):find("^" .. (key:gsub("%%s", ".+")) .. "$") then return key end
    end
    return title
  end

  -- The last menu's items without a title and a translated text (SetTitleAndTextTooltip).
  local function menuProblems(fake, where)
    local out = {}
    assert(fake.menu and #fake.menu.buttons > 0, where .. ": no menu")
    for _, b in ipairs(fake.menu.buttons) do
      local t = b.tooltip
      local why
      if not t then
        why = "no tooltip"
      else
        -- each line of the text (a greyed-out item adds one on why)
        why = untranslated(type(t.text) == "string" and t.text:match("^[^\n]+") or t.text)
        for line in tostring(t.text):gmatch("\n([^\n]+)") do why = why or untranslated(keyOf(line)) end
        if not why and t.title ~= TITLE then why = untranslated(keyOf(t.title)) end
      end
      if why then out[#out + 1] = where .. " / " .. tostring(b.label) .. ": " .. why end
    end
    return out
  end

  it("the quest menu, the minimap button's, the section's and the compass's, in each state", function()
    local ns, env, fake = ui.load({ state = "S18", patch = withKill, minimap = true,
      chardb = { collapsed = { route = true } } })
    fake.flush()
    local UI, G = ns.UI, ns.UI.Guide
    local problems = {}
    local function add(where)
      for _, p in ipairs(menuProblems(fake, where)) do problems[#problems + 1] = p end
    end
    local labels = {}
    local function seen() for _, l in ipairs(ui.labels(fake)) do labels[l] = true end end
    local function rightUp(f) f:GetScript("OnMouseUp")(f, "RightButton") end
    local mmButton = assert(fake.named("LevelingAdvisorMinimapButton"))
    local function all()
      fake.click(mmButton, "RightButton"); add("minimap"); seen()
      rightUp(UI.Section.frame.header); add("section"); seen()
      rightUp(UI.Compass.frame); add("compass"); seen()
    end

    -- the section's step menu (0.9.1, Ctrl+Right-click): a leveling step with a quest in the
    -- log, a Turn-in route's stop and a ride
    local function stepMenu(step)
      UI.Menu.openStep(UI.Section.frame.block, step, "Step"); add("step"); seen()
    end
    fake.setLog(966, { complete = false })
    stepMenu({ kind = "step", quests = { 966 } })
    stepMenu({ kind = "turnin", quests = { 966 } })
    stepMenu({ kind = "travel" })

    UI.open()
    fake.click(fake.rowFrame(4763), "RightButton"); add("quest"); seen()
    ns.Slash.setIgnored(4763, true)
    UI.Menu.open(env.UIParent, 4763); add("quest (ignored)"); seen()
    all() -- the guide on
    G.pause()
    all() -- paused
    G.setEnabled(false)
    all() -- off
    for _, l in ipairs({ "Show on Map", "Link to Chat", "Ignore This Quest", "Stop Ignoring This Quest", "Cancel",
        "Guide: On", "Guide: Paused", "Guide: Off", "Turn in finished quests", "Resume leveling guide",
        "Recalculate route", "Settings",
        "Pause guide", "Open the book", "Reset position", "Hide this section", "Hide the compass",
        "Skip this step", "Skip this turn-in", "Abandon The Tower of Althalaxx" }) do
      assert(labels[l], "menu item not seen: " .. l)
    end
    assert(#problems == 0, #problems .. " menu item(s) without a proper tooltip:\n" .. table.concat(problems, "\n"))
    assert.same({}, env.errors)
  end)
end)
