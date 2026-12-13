local _, ns = ...
local Style = ns.UI.Style
local call, method = ns.Util.call, ns.Util.method
local number, inCombat = ns.Util.readableNumber, ns.Util.inCombat
local L, Locale = ns.L, ns.Locale

-- The first-run welcome window and the guided tour (1.2.0; docs/superpowers/specs/2026-12-03-120-
-- tour-and-prompts-design.md, goal 1). The texts and the look are the owner's approved mockup's.
--   * Step 0 is the welcome window, steps 1-8 the tour's cards, step DONE the closing window
--     ("You're ready"). Next, Back and Skip tour move between them; Finish, Not now and Escape end
--     the tour. Every way it ends marks it seen.
--   * A card shows a gold ring round the real element it is about (STEPS[n].target). The ring is
--     anchored to our own frames; a Blizzard frame (the world map's) is ringed by its rect instead.
--     While a card shows, its OnUpdate reads the target again at most every FOLLOW s: the ring
--     follows a rect that moved, and a target that hides or comes back moves the ring. With no target
--     shown, the card sits in the screen's centre and there is no ring.
--   * The tour opens what its steps are about: the book on its main page (steps 2 and 3), the world
--     map (step 6, out of combat only: OpenWorldMap, else ShowUIPanel, as UI/Nav.lua opens it; it
--     closes with HideUIPanel, the forever branch's own way: QuestLogOwnerMixin:SetDisplayState) and
--     the zone prompt's demo (step 8, UI/ZonePrompt.lua, Contract P). Leaving the step closes each
--     again; a book or a map the player had open stays open.
--   * The welcome window shows once per account (LevelingAdvisorDB.tourSeen), WELCOME_DELAY s after
--     the player first enters the world with the saved variables loaded.
--   * Never in combat: the tour hides at PLAYER_REGEN_DISABLED (just before the lockdown: the map it
--     opened still closes) and shows the same step again at PLAYER_REGEN_ENABLED. A start in combat
--     waits for the end of the fight.
--   * Our own plain frames on UIParent at FULLSCREEN_DIALOG, made on first use; never StaticPopup,
--     Blizzard's tutorial frames or anything secure. Escape (UISpecialFrames) ends the tour.
ns.Tour = ns.Tour or {}
local Tour = ns.Tour

-- "Show the tour" in the menus (UI/Menu.lua) and the settings (Core/Settings.lua), with its tooltip.
Tour.LABEL = L["Show the tour"]
Tour.TIP = L["A short tour of the advisor's windows, step by step."]

local STEP_COUNT = 8
local DONE = STEP_COUNT + 1
local WELCOME_DELAY = 4 -- s after the player first enters the world
local FOLLOW = 0.5 -- s: a card reads its target again at most this often
local CARD_W, WELCOME_W, DONE_W = 300, 520, 480
local PAD = 6 -- px between the ring and its target
local GAP = 12 -- px between the ring and the card
local BUTTON_H, BUTTON_GAP = 22, 12 -- the buttons' row and the room above it
local GOLD_CODE = "|cffffd100" -- Style.GOLD
local EDGE = { 0.78, 0.64, 0.29 } -- the panels' gold border
local DARK = { 0.08, 0.07, 0.05, 0.96 } -- the panels' background
local DIM = { 0.65, 0.62, 0.56 } -- the step counter, the welcome's note, Skip tour
local EMPTY = {}

local step -- nil: no tour; 0 the welcome window, 1-8 a card, DONE the closing window
local waiting = false -- hidden for a fight: the same step shows again after it
local bookOpened, mapOpened = false, false -- the tour opened the book, the world map
local demoFrame -- the zone prompt's demo window while step 8 shows it

---------------------------------------------------------------------------
-- The targets. Each gives the frame to ring (or the first and the last of a row of frames), and
-- true for a Blizzard frame: its rect is read rather than anchored to. Nil: none.
---------------------------------------------------------------------------
local function visible(f)
  return method(f, "IsVisible") == true
end

local function minimapButton()
  local MB = ns.UI.MinimapButton
  return type(MB) == "table" and call(MB.button) or nil
end

local function section()
  local S = ns.UI.Section
  return type(S) == "table" and S.frame or nil
end

local function mainView(accessor)
  local M = ns.UI.MainView
  if type(M) == "table" then return call(M[accessor]) end
end

local STEPS = {
  { title = L["Your Leveling Advisor button"],
    text = L["The book on the minimap opens the advisor. Right-click it for the menu."],
    hint = L["Click the glowing button, or press Next."],
    target = minimapButton },
  { title = L["Where to level next"],
    text = L["The best zones for your level, best first. Each card shows the XP, about how long the zone takes and your level at the end. The dungeon card does the same for the dungeon that fits you now."],
    book = true, target = function() return mainView("cardFrames") end },
  { title = L["Your route through the zone"],
    text = L["The quests in the order the guide does them. Click a quest to see it on the map. With Guide: On, the advisor leads you step by step."],
    book = true, target = function() return mainView("routePage") end },
  { title = L["Your current step"],
    text = L["Always beside your quest tracker. The button on the left uses the quest's item. Things you can pick up on the way show under the step. Click a quest to open it on the map and in the quest log."],
    target = function()
      local f = section()
      return f and f.block
    end },
  { title = L["The menus"],
    text = L["Right-click the section or the minimap button. Recalculate route plans the best route from where you stand. Ctrl+Right-click a step to skip it or abandon its quest."],
    target = function()
      local f = section()
      if visible(f) then return f end
      return minimapButton()
    end },
  { title = L["The way on the map"],
    text = L["Dots lead to your next step on the world map and the minimap, around water and cliffs. While you are dead they turn brown and lead back to your corpse."],
    map = true, target = function()
      local map = WorldMapFrame
      return type(map) == "table" and map.ScrollContainer or nil, nil, true
    end },
  { title = L["The compass"],
    text = L["Points to your next step and says what to do there. Drag it wherever you like; the settings change its size."],
    target = function()
      local C = ns.UI.Compass
      return type(C) == "table" and C.frame or nil
    end },
  { title = L["Changing zones"],
    text = L["When you enter another zone, the advisor asks before it changes your route. Your route never changes on its own."],
    demo = true, target = function() return demoFrame end },
}

-- Step n's target while it shows: the frame(s) and whether it is Blizzard's; else nil.
local function target(n)
  local s = STEPS[n]
  if not s then return nil end
  local a, b, blizzard = call(s.target)
  if not visible(a) or (b ~= nil and not visible(b)) then return nil end
  return a, b, blizzard
end

---------------------------------------------------------------------------
-- What the steps open: the book, the world map, the zone prompt's demo.
---------------------------------------------------------------------------
local function openBook()
  local U = ns.UI
  local open = U.isShown()
  if not open then bookOpened = true end
  if not (open and U.current().kind == "main") then ns.Util.safe(U.show, { kind = "main" }) end
end

local function closeBook()
  if not bookOpened then return end
  bookOpened = false
  ns.Util.safe(ns.UI.close)
end

local function openMap()
  local map = WorldMapFrame
  if type(map) ~= "table" or inCombat() or method(map, "IsShown") then return end
  if type(OpenWorldMap) == "function" then
    call(OpenWorldMap)
  else
    call(ShowUIPanel, map)
  end
  mapOpened = method(map, "IsShown") == true
end

-- Out of combat only: in combat the map stays open, and it closes when the step is left again.
local function closeMap()
  if not mapOpened or inCombat() then return end
  mapOpened = false
  local map = WorldMapFrame
  if not method(map, "IsShown") then return end
  if type(HideUIPanel) == "function" then
    call(HideUIPanel, map)
  else
    method(map, "Hide")
  end
end

local function startDemo()
  local P = ns.ZonePrompt
  demoFrame = type(P) == "table" and call(P.demo, true) or nil
end

local function endDemo()
  demoFrame = nil
  local P = ns.ZonePrompt
  if type(P) == "table" then call(P.demo, false) end
end

---------------------------------------------------------------------------
-- The frames: made on first use, on UIParent at FULLSCREEN_DIALOG.
---------------------------------------------------------------------------
local welcomeFrame, cardFrame, doneFrame, ringFrame, dimFrame
local quiet = false -- the tour hides its own frames: not the player's Escape
local ringA, ringB -- the frames the ring is on now (nil: the card is centred)
local lastL, lastB, lastW, lastH -- the rect the ring was last fitted to (a Blizzard target)
local elapsed = 0

-- Escape hides the frame itself (CloseSpecialWindows); a hidden parent (Alt+Z) leaves it shown.
local function onHide(f)
  if quiet or step == nil or f:IsShown() then return end
  Tour.stop()
end

-- Four strips round frame f, `size` px thick, their outer edges `out` px outside f's edges (0: just
-- inside them), on `layer`. The top and the bottom strips span the corners.
local function strips(f, layer, size, out)
  local top, bottom = f:CreateTexture(nil, layer), f:CreateTexture(nil, layer)
  local left, right = f:CreateTexture(nil, layer), f:CreateTexture(nil, layer)
  top:SetPoint("TOPLEFT", f, "TOPLEFT", -out, out)
  top:SetPoint("TOPRIGHT", f, "TOPRIGHT", out, out)
  top:SetHeight(size)
  bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -out, -out)
  bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", out, -out)
  bottom:SetHeight(size)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", -out, out - size)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -out, size - out)
  left:SetWidth(size)
  right:SetPoint("TOPRIGHT", f, "TOPRIGHT", out, out - size)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", out, size - out)
  right:SetWidth(size)
  return top, bottom, left, right
end

local function band(f, layer, size, out, c, alpha)
  for _, t in ipairs({ strips(f, layer, size, out) }) do t:SetColorTexture(c[1], c[2], c[3], alpha) end
end

-- The ring's soft glow outside it: gold fading outwards. Without gradients a faint band.
local function glow(f, size, out)
  local top, bottom, left, right = strips(f, "BACKGROUND", size, out)
  local g = Style.GOLD
  local lit, clear = call(CreateColor, g[1], g[2], g[3], 0.45), call(CreateColor, g[1], g[2], g[3], 0)
  -- VERTICAL: the first colour at the bottom; HORIZONTAL: at the left
  for _, s in ipairs({ { top, "VERTICAL", lit, clear }, { bottom, "VERTICAL", clear, lit },
      { left, "HORIZONTAL", clear, lit }, { right, "HORIZONTAL", lit, clear } }) do
    local t = s[1]
    t:SetColorTexture(1, 1, 1, 1)
    if not (lit and clear and pcall(t.SetGradient, t, s[2], s[3], s[4])) then
      t:SetColorTexture(g[1], g[2], g[3], 0.15)
    end
  end
end

local function newFrame(name, level)
  local f = CreateFrame("Frame", name, UIParent)
  f:Hide()
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(level)
  return f
end

-- A dark panel with a gold border, `width` px wide; Escape closes it (and ends the tour).
local function panel(name, width, padX, padY)
  local f = newFrame(name, 20)
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:SetWidth(width)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  bg:SetColorTexture(DARK[1], DARK[2], DARK[3], DARK[4])
  band(f, "BORDER", 2, 0, EDGE, 1)
  f.laPadX, f.laPadY, f.laStack = padX, padY, {}
  f:SetScript("OnHide", onHide)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, name) end
  return f
end

-- A wrapped text of panel f in `font` and `color`, `gap` px under the text above it (fit).
local function text(f, font, color, gap)
  local fs = Style.text(f, font, color)
  fs:SetWidth(f:GetWidth() - 2 * f.laPadX)
  fs:SetWordWrap(true)
  f.laStack[#f.laStack + 1] = { fs, gap or 0 }
  return fs
end

-- A red button of panel f, at least `min` px wide (its label's width), with its tooltip.
local function button(f, label, tip, onClick, min)
  local b = Style.button(f, label, min)
  local w = number(method(method(b, "GetFontString"), "GetStringWidth"))
  if w then b:SetWidth(math.max(min, math.ceil(w) + 24)) end
  b:SetScript("OnClick", onClick)
  Style.tooltip(b, label, tip)
  return b
end

-- Lays panel f's shown texts out under each other from its top and gives it the height that holds
-- them and the button row under them (the text size may have changed since the last time).
local function fit(f)
  local y, first = f.laPadY, true
  for _, e in ipairs(f.laStack) do
    local fs, gap = e[1], e[2]
    if fs:IsShown() then
      if not first then y = y + gap end
      first = false
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", f, "TOPLEFT", f.laPadX, -y)
      y = y + math.ceil(number(method(fs, "GetStringHeight")) or 0)
    end
  end
  f:SetHeight(y + BUTTON_GAP + BUTTON_H + f.laPadY)
end

-- The panel's parts, for the "What's new" window (UI/WhatsNew.lua, 1.12.0): the same look.
Tour.kit = { panel = panel, text = text, button = button, fit = fit, DIM = DIM }

local go -- below

-- A welcome line: its lead in gold, then its text.
local function lead(head, rest)
  return GOLD_CODE .. head .. "|r " .. rest
end

local function buildWelcome()
  local f = panel("LevelingAdvisorTourWelcome", WELCOME_W, 28, 24)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f.title = text(f, "GameFontNormalHuge", Style.GOLD)
  f.title:SetText(L["Welcome to Leveling Advisor"])
  f.lines = {
    text(f, "GameFontHighlightMedium", nil, 14),
    text(f, "GameFontHighlightMedium", nil, 8),
    text(f, "GameFontHighlightMedium", nil, 8),
  }
  f.lines[1]:SetText(lead(L["Where to level next."],
    L["The best zones and dungeons for your level, with the time they take."]))
  f.lines[2]:SetText(lead(L["Step by step."],
    L["Your quests in the fastest order, with the way on the map and the minimap."]))
  f.lines[3]:SetText(lead(L["Always in view."], L["Your current step sits beside the quest tracker."]))
  f.note = text(f, "GameFontHighlight", DIM, 14)
  f.note:SetText(L["A short tour shows you where everything is. It takes about a minute."])
  f.start = button(f, L["Start the tour"], Tour.TIP, function()
    if type(ns.db) == "table" then ns.db.tourSeen = true end
    go(1)
  end, 140)
  f.start:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", f.laPadX, f.laPadY)
  f.notNow = button(f, L["Not now"],
    L["Closes this window. Start the tour any time from the minimap button's menu or the settings."],
    Tour.stop, 100)
  f.notNow:SetPoint("LEFT", f.start, "RIGHT", 10, 0)
  return f
end

local function buildDone()
  local f = panel("LevelingAdvisorTourDone", DONE_W, 28, 24)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f.title = text(f, "GameFontNormalHuge", Style.GOLD)
  f.title:SetText(L["You're ready"])
  f.text = text(f, "GameFontHighlightMedium", nil, 14)
  f.text:SetText(L["Start the tour again any time: right-click the book on the minimap and choose Show the tour, or open the settings."])
  f.finish = button(f, L["Finish"], L["Closes the tour."], Tour.stop, 100)
  f.finish:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", f.laPadX, f.laPadY)
  return f
end

local place -- below

local function onUpdate(_, dt)
  elapsed = elapsed + (tonumber(dt) or 0)
  if elapsed < FOLLOW then return end
  elapsed = 0
  place(false)
end

-- Skip tour: a quiet text button at the card's right, brighter under the mouse.
local function skipButton(f)
  local b = CreateFrame("Button", nil, f)
  local fs = Style.text(b, "GameFontNormalSmall", DIM, "RIGHT")
  fs:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  b:SetFontString(fs)
  b:SetText(L["Skip tour"])
  b:SetSize(math.max(60, math.ceil(number(fs:GetStringWidth()) or 0) + 8), BUTTON_H)
  b:SetScript("OnEnter", function() fs:SetTextColor(1, 1, 1) end)
  b:SetScript("OnLeave", function() fs:SetTextColor(DIM[1], DIM[2], DIM[3]) end)
  b:SetScript("OnClick", function() go(DONE) end)
  Style.tooltip(b, L["Skip tour"], L["Skips the rest of the tour."])
  return b
end

local function buildCard()
  local f = panel("LevelingAdvisorTourCard", CARD_W, 16, 14)
  f.counter = text(f, "GameFontHighlightSmall", DIM)
  f.title = text(f, "GameFontNormalLarge", Style.GOLD, 4)
  f.body = text(f, "GameFontHighlightMedium", nil, 8)
  f.hint = text(f, "GameFontHighlight", Style.REASON, 6)
  f.back = button(f, L["Back"], L["Shows the step before."], function() go(step - 1) end, 70)
  f.back:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", f.laPadX, f.laPadY)
  f.next = button(f, L["Next"], L["Shows the next step."], function() go(step + 1) end, 80)
  f.next:SetPoint("LEFT", f.back, "RIGHT", 8, 0)
  f.skip = skipButton(f)
  f.skip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, f.laPadY)
  f:SetScript("OnUpdate", onUpdate)
  return f
end

local function buildRing()
  local f = newFrame("LevelingAdvisorTourRing", 10)
  glow(f, 14, 18)
  band(f, "ARTWORK", 4, 4, Style.GOLD, 0.22) -- a faint halo just outside the line
  band(f, "OVERLAY", 2, 0, Style.GOLD, 1)
  return f
end

-- The dim behind the welcome and the closing window; the mouse goes through it.
local function buildDim()
  local f = newFrame(nil, 1)
  f:SetAllPoints(UIParent)
  local t = f:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints(f)
  t:SetColorTexture(0, 0, 0, 0.55)
  return f
end

local function hide(f)
  if f then f:Hide() end
end

local function hideAll()
  quiet = true
  hide(welcomeFrame)
  hide(cardFrame)
  hide(doneFrame)
  hide(ringFrame)
  hide(dimFrame)
  quiet = false
end

---------------------------------------------------------------------------
-- The ring and the card's place.
---------------------------------------------------------------------------
-- region's rect in UIParent's units (left, bottom, width, height), or nil when unreadable.
local function rectOf(region)
  local l, b, w, h = method(region, "GetRect")
  l, b, w, h = number(l), number(b), number(w), number(h)
  if not (l and b and w and h) then return nil end
  local own, parent = number(method(region, "GetEffectiveScale")), number(method(UIParent, "GetEffectiveScale"))
  local k = own and parent and own > 0 and parent > 0 and own / parent or 1
  return l * k, b * k, w * k, h * k
end

-- Whether region's centre is in the right half of the screen; true when unknown (most are).
local function onRight(region)
  local l, _, w = rectOf(region)
  local screen = number(method(UIParent, "GetWidth"))
  if not (l and screen and screen > 0) then return true end
  return l + w / 2 > screen / 2
end

-- The ring round a Blizzard frame's rect; it moves only when the rect did (or `fresh`). False when
-- the rect is unreadable.
local function fitRect(region, fresh)
  local l, b, w, h = rectOf(region)
  if not l then return false end
  if fresh or l ~= lastL or b ~= lastB or w ~= lastW or h ~= lastH then
    lastL, lastB, lastW, lastH = l, b, w, h
    ringFrame:ClearAllPoints()
    ringFrame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l - PAD, b - PAD)
    ringFrame:SetSize(w + 2 * PAD, h + 2 * PAD)
  end
  return true
end

-- The ring round the shown step's target and the card beside it, on the side towards the screen's
-- centre; with no target shown, the card in the centre and no ring. Unless `force`d nothing moves
-- while the target stays the same, but for a Blizzard frame's rect.
function place(force)
  local a, b, blizzard = target(step)
  local fresh = force or a ~= ringA or b ~= ringB
  if a and blizzard and not fitRect(a, fresh) then a, b = nil, nil end
  if not force and a == ringA and b == ringB then return end
  ringA, ringB = a, b
  cardFrame:ClearAllPoints()
  if not a then
    ringFrame:Hide()
    cardFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    return
  end
  if not blizzard then
    ringFrame:ClearAllPoints()
    ringFrame:SetPoint("TOPLEFT", a, "TOPLEFT", -PAD, PAD)
    ringFrame:SetPoint("BOTTOMRIGHT", b or a, "BOTTOMRIGHT", PAD, -PAD)
  end
  ringFrame:Show()
  if onRight(a) then
    cardFrame:SetPoint("TOPRIGHT", ringFrame, "TOPLEFT", -GAP, 0)
  else
    cardFrame:SetPoint("TOPLEFT", ringFrame, "TOPRIGHT", GAP, 0)
  end
end

---------------------------------------------------------------------------
-- The steps.
---------------------------------------------------------------------------
-- Step 1: the player's own click on the minimap button moves the tour on (hooked once, after the
-- button's own click). A click that opened the book leaves it to the tour to close.
local hooked = false
local function onButtonClick(_, button)
  if step ~= 1 or waiting then return end
  if button ~= "RightButton" and ns.UI.isShown() then bookOpened = true end
  go(2)
end

local function hookButton()
  local b = minimapButton()
  if hooked or not ns.Util.hasMethod(b, "HookScript") then return end
  hooked = true
  b:HookScript("OnClick", onButtonClick)
end

local function enter(n)
  local s = STEPS[n]
  if not s then return end
  if n == 1 then hookButton() end
  if s.book then openBook() end
  if s.map then openMap() end
  if s.demo then startDemo() end
end

-- Undoes what entering step `from` did, unless step `to` (nil: none) needs the same.
local function leave(from, to)
  local s, t = STEPS[from], STEPS[to] or EMPTY
  if not s then return end
  if s.book and not t.book then closeBook() end
  if s.map then closeMap() end
  if s.demo then endDemo() end
end

local function showCard(n)
  cardFrame = cardFrame or buildCard()
  ringFrame = ringFrame or buildRing()
  local s, f = STEPS[n], cardFrame
  f.counter:SetText(Locale.format("Step %d of %d", n, STEP_COUNT))
  f.title:SetText(s.title)
  f.body:SetText(s.text)
  f.hint:SetText(s.hint or "")
  f.hint:SetShown(s.hint ~= nil)
  fit(f)
  place(true)
  elapsed = 0
  f:Show()
end

local function showWindow(f)
  dimFrame = dimFrame or buildDim()
  fit(f)
  dimFrame:Show()
  f:Show()
end

-- Shows step n (out of combat).
local function show(n)
  if n == 0 then
    welcomeFrame = welcomeFrame or buildWelcome()
    showWindow(welcomeFrame)
  elseif n == DONE then
    doneFrame = doneFrame or buildDone()
    showWindow(doneFrame)
  else
    enter(n)
    showCard(n)
  end
end

function go(n)
  if step ~= nil and step ~= n then leave(step, n) end
  step = n
  hideAll()
  waiting = inCombat()
  if not waiting then show(n) end
end

---------------------------------------------------------------------------
-- Contract T.
---------------------------------------------------------------------------
-- Starts the tour at step n (0, the welcome window, by default); in combat it shows after the fight.
function Tour.start(n)
  n = math.floor(tonumber(n) or 0)
  if n < 0 or n > DONE then n = 0 end
  ns.Util.safe(go, n)
end

-- Ends the tour (and marks it seen): its frames hide, what it opened closes.
function Tour.stop()
  if type(ns.db) == "table" then ns.db.tourSeen = true end
  local from = step
  step, waiting = nil, false
  if from ~= nil then ns.Util.safe(leave, from, nil) end
  hideAll()
end

-- True from the start of the tour (the welcome window too, and while a fight hides it) to its end.
function Tour.active()
  return step ~= nil
end

---------------------------------------------------------------------------
-- Wiring.
---------------------------------------------------------------------------
local function welcomeOnce()
  if type(ns.db) ~= "table" or ns.db.tourSeen or step ~= nil then return end
  Tour.start(0)
end

local entered = false
ns.Events.on("PLAYER_ENTERING_WORLD", function()
  if entered or type(ns.db) ~= "table" then return end
  entered = true
  if not ns.Util.after(WELCOME_DELAY, welcomeOnce) then welcomeOnce() end
end)

-- PLAYER_REGEN_DISABLED comes just before the lockdown: what the step opened still closes.
ns.Events.on("PLAYER_REGEN_DISABLED", function()
  if step == nil or waiting then return end
  waiting = true
  leave(step, nil)
  hideAll()
end)

ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if step == nil or not waiting or inCombat() then return end
  waiting = false
  show(step)
end)

-- A new text size: the shown window or card is laid out again.
local function refit(f)
  if f and f:IsShown() then fit(f) end
end
Style.onFontScale(function()
  refit(welcomeFrame)
  refit(cardFrame)
  refit(doneFrame)
end)
