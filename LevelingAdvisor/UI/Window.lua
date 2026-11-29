local _, ns = ...

-- The advisor book: one ButtonFrameTemplate window with two
-- parchment pages, a footer (settings toggles and the game data version), a
-- settings gear, a view registry and a back stack.
--
-- Views (UI/MainView.lua, UI/RouteView.lua, UI/Search.lua) call
-- UI.registerView at load time. A view builds its left and right page roots
-- once, the first time its kind is shown, and updates them on every render.
-- The window is a plain (non-secure) frame: it may open in combat and then
-- shows the advisor's last result; it never computes anything itself.
ns.UI = ns.UI or {}
local UI = ns.UI

local call, method = ns.Util.call, ns.Util.method
local Style = UI.Style
local L, Locale = ns.L, ns.Locale

local TITLE = "Leveling Advisor"
local FRAME_NAME = "LevelingAdvisorFrame"

-- The book sits between the title strip and the footer. The strip from the
-- title bar down to y -62 stays free for the search box.
local BOOK = { left = 8, top = -62, right = -8, bottom = 34 }
local PAGE_W, PAGE_H = 418, Style.HEIGHT + BOOK.top - BOOK.bottom -- 2 x 418 + 8 px spine = book width
local SPINE_W, SPINE_ALPHA, FLAT_SPINE_ALPHA = 24, 0.35, 0.25
local PARCHMENT_ATLAS, PARCHMENT_FILE = "QuestBG-Parchment", "Interface\\QuestFrame\\QuestBG"
local GEAR_ATLAS, GEAR_FILE = "QuestLog-icon-setting", "Interface\\Buttons\\UI-OptionsButton"
local HIGHLIGHT_FILE = "Interface\\Buttons\\UI-Common-MouseHilight"

local FOOTER_TOGGLES = {
  { key = "elite", label = L["Elite quests"] },
  { key = "dungeons", label = L["Dungeons"] },
}
local TOGGLE_X, TOGGLE_SPACING, TOGGLE_Y, TOGGLE_SIZE = 14, 140, 6, 24

local MESSAGES = {
  noData = L["No quest data loaded. Run the data pipeline and /reload."],
  loading = L["Working out your recommendations…"],
  unregistered = L["Not available yet."],
}

local views = {} -- kind -> def
local roots = {} -- kind -> { left = frame, right = frame }
local broken = {} -- kind -> true after its build failed
local stack = {} -- back stack of views
local view = { kind = "main" }
local buildHooks = {}
local frame, pages, toggles
local restored = false   -- the last view is restored on the first open after login
local skipRender = false -- UI.show opens a closed book without rendering the old view

local report = ns.Util.report

---------------------------------------------------------------------------
-- Tooltips.
---------------------------------------------------------------------------
-- lines: { {text, r, g, b}, ... }; the first line is the tooltip's title.
local function showTooltip(owner, anchor, lines)
  local tip = GameTooltip
  if type(tip) ~= "table" then return end
  method(tip, "SetOwner", owner, anchor)
  for i, l in ipairs(lines) do
    if i == 1 then
      method(tip, "SetText", l[1], l[2], l[3], l[4])
    else
      method(tip, "AddLine", l[1], l[2], l[3], l[4], true)
    end
  end
  method(tip, "Show")
end

local function hideTooltip()
  if type(GameTooltip) == "table" then method(GameTooltip, "Hide") end
end

---------------------------------------------------------------------------
-- Frame chrome.
---------------------------------------------------------------------------
local function setTitle(f, text)
  if type(f.SetTitle) == "function" then
    f:SetTitle(text)
  elseif type(f.TitleText) == "table" then
    method(f.TitleText, "SetText", text)
  end
end

local function setPortrait(f)
  if type(f.SetPortraitToUnit) == "function" and pcall(f.SetPortraitToUnit, f, "player") then
    return
  end
  local holder = f.PortraitContainer
  local tex = type(holder) == "table" and holder.portrait or f.portrait
  if type(tex) == "table" then call(SetPortraitTexture, tex, "player") end
end

-- The offsets of a point are in the book's own units, so they depend on its size
-- (windowScale): w.scale is the size they were saved at (nil: 1), and they are
-- converted to the book's size now, which keeps the point where it was.
local function restorePosition(f)
  f:ClearAllPoints()
  local w = type(ns.db) == "table" and ns.db.window
  -- Init.migrate always creates db.window, so only a saved point counts.
  if type(w) == "table" and type(w.point) == "string" then
    local saved, now = tonumber(w.scale) or 1, f:GetScale()
    f:SetPoint(w.point, UIParent, w.relPoint or w.point,
      (tonumber(w.x) or 0) * saved / now, (tonumber(w.y) or 0) * saved / now)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function savePosition(f)
  if type(ns.db) ~= "table" then return end
  local point, _, relPoint, x, y = f:GetPoint(1)
  if type(point) ~= "string" then return end
  if type(ns.db.window) ~= "table" then ns.db.window = {} end
  local w = ns.db.window
  local scale = f:GetScale()
  w.point, w.relPoint, w.x, w.y = point, relPoint, x, y
  w.scale = scale ~= 1 and scale or nil
end

---------------------------------------------------------------------------
-- Window size (Settings windowScale): the whole book scales in proportion, its content
-- keeps its layout (no reflow) and its top-left corner stays in place. The grip at its
-- bottom-right corner and the Options slider both set it.
---------------------------------------------------------------------------
local GRIP_SIZE = 16
local GRIP = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"

-- The sizes the book may take: the setting's range, the top no larger than the screen
-- (UIParent) holds.
local function scaleRange()
  local r = type(ns.Settings.RANGES) == "table" and ns.Settings.RANGES.windowScale
    or { min = 0.7, max = 1.5 }
  local hi = r.max
  local w, h = tonumber(method(UIParent, "GetWidth")), tonumber(method(UIParent, "GetHeight"))
  if w and h and w > 0 and h > 0 then hi = math.min(hi, w / Style.WIDTH, h / Style.HEIGHT) end
  return r.min, math.max(r.min, hi)
end

local function clampScale(s)
  local lo, hi = scaleRange()
  return math.min(math.max(s, lo), hi)
end

-- The book's top-left corner in UIParent's units, or nil before it has a layout.
local function topLeft(f)
  local l, t = tonumber(method(f, "GetLeft")), tonumber(method(f, "GetTop"))
  if not (l and t) then return nil end
  local s = f:GetScale()
  return l * s, t * s
end

-- Scales the book to s, its top-left corner at (x, y) in UIParent's units (default: where
-- it is). A book without a layout yet keeps its anchor point in place instead.
local function setScale(f, s, x, y)
  local old = f:GetScale()
  if not x then x, y = topLeft(f) end
  f:SetScale(s)
  if x then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    return
  end
  local point, rel, relPoint, px, py = f:GetPoint(1)
  if type(point) == "string" then
    f:ClearAllPoints()
    f:SetPoint(point, rel, relPoint, (tonumber(px) or 0) * old / s, (tonumber(py) or 0) * old / s)
  end
end

-- The cursor in UIParent's units, or nil without the API.
local function cursor()
  local cx, cy = call(GetCursorPosition)
  cx, cy = tonumber(cx), tonumber(cy)
  if not (cx and cy) then return nil end
  local k = tonumber(method(UIParent, "GetEffectiveScale")) or 1
  if k <= 0 then k = 1 end
  return cx / k, cy / k
end

-- The cursor (cx, cy) projected on the book's diagonal from its top-left corner (d.x, d.y),
-- as a size: the size whose bottom-right corner is nearest the cursor.
local function project(d, cx, cy)
  local w, h = Style.WIDTH, Style.HEIGHT
  return ((cx - d.x) * w + (d.y - cy) * h) / (w * w + h * h)
end

-- Whole hundredths within the range, rounded down when rounding would leave it.
local function settle(s)
  local lo, hi = scaleRange()
  s = math.floor(s * 100 + 0.5) / 100
  if s > hi then s = math.floor(hi * 100) / 100 end
  return math.max(s, lo)
end

local function buildGrip(f)
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(GRIP_SIZE, GRIP_SIZE)
  grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
  grip:SetNormalTexture(GRIP .. "Up")
  grip:SetHighlightTexture(GRIP .. "Highlight")
  grip:SetPushedTexture(GRIP .. "Down")
  -- While a drag is on: the top-left corner (x, y), the size at the press (scale), the
  -- press point (cx, cy), the grab (the size over the press point's projection: the
  -- cursor holds the grip where it took it, not at the corner) and whether it moved.
  local drag
  local function finish()
    grip:SetScript("OnUpdate", nil)
    local d = drag
    drag = nil
    if not (d and d.moved) then return end -- a click: nothing changes, nothing is saved
    local size = settle(f:GetScale())
    if math.abs(size - d.scale) < 0.001 then
      setScale(f, d.scale, d.x, d.y) -- back to the size it had: nothing to save
      return
    end
    setScale(f, size, d.x, d.y)
    savePosition(f)
    ns.Settings.set("windowScale", size) -- the listener below finds the book at that size
  end
  local function update()
    local d = drag
    if not d then return end
    -- the release went elsewhere (outside the game window, alt-tab): end here
    if type(IsMouseButtonDown) == "function" and not call(IsMouseButtonDown, "LeftButton") then
      finish()
      return
    end
    local cx, cy = cursor()
    if not cx or (not d.moved and cx == d.cx and cy == d.cy) then return end
    d.moved = true
    setScale(f, clampScale(project(d, cx, cy) * d.grab), d.x, d.y)
  end
  grip:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    local x, y = topLeft(f)
    local cx, cy = cursor()
    if not (x and cx) then return end
    local d = { x = x, y = y, scale = f:GetScale(), cx = cx, cy = cy, moved = false }
    local p = project(d, cx, cy)
    if p <= 0 then return end
    d.grab = d.scale / p
    drag = d
    grip:SetScript("OnUpdate", update)
  end)
  grip:SetScript("OnMouseUp", finish)
  f:HookScript("OnHide", finish) -- closed mid-drag: the size so far is kept
  f.laGrip = grip
end

---------------------------------------------------------------------------
-- The book: leather backdrop, two parchment pages.
---------------------------------------------------------------------------
-- A 24 px shadow along the page's inner edge, darkest at the spine.
local function spineShadow(page, side)
  local tex = page:CreateTexture(nil, "ARTWORK")
  local edge = side == "left" and "RIGHT" or "LEFT"
  tex:SetPoint("TOP" .. edge, page, "TOP" .. edge, 0, 0)
  tex:SetPoint("BOTTOM" .. edge, page, "BOTTOM" .. edge, 0, 0)
  tex:SetWidth(SPINE_W)
  -- The gradient scales this alpha from 0 (page side) to 1 (spine side); a
  -- client that ignores the gradient still shows a plain shadow, never a bar.
  tex:SetColorTexture(0, 0, 0, SPINE_ALPHA)
  local clear, dark = call(CreateColor, 0, 0, 0, 0), call(CreateColor, 0, 0, 0, 1)
  local ok = false
  if clear and dark then
    if side == "left" then
      ok = pcall(tex.SetGradient, tex, "HORIZONTAL", clear, dark)
    else
      ok = pcall(tex.SetGradient, tex, "HORIZONTAL", dark, clear)
    end
  end
  if not ok then tex:SetColorTexture(0, 0, 0, FLAT_SPINE_ALPHA) end
  return tex
end

local function newPage(book, side)
  local page = CreateFrame("Frame", nil, book)
  page:SetWidth(PAGE_W)
  local h = side == "left" and "LEFT" or "RIGHT"
  page:SetPoint("TOP" .. h, book, "TOP" .. h, 0, 0)
  page:SetPoint("BOTTOM" .. h, book, "BOTTOM" .. h, 0, 0)

  page.parchment = Style.texture(page, "BACKGROUND", PARCHMENT_ATLAS, PARCHMENT_FILE)
  page.parchment:SetAllPoints(page)
  page.spine = spineShadow(page, side)

  local content = CreateFrame("Frame", nil, page)
  content:SetPoint("TOPLEFT", page, "TOPLEFT", Style.PAGE_PAD, -Style.PAGE_PAD)
  content:SetSize(Style.CONTENT_W, PAGE_H - 2 * Style.PAGE_PAD)
  page.content = content

  local status = Style.text(page, "QuestFont", Style.INK)
  status:SetPoint("CENTER", content, "CENTER", 0, 0)
  status:SetWidth(Style.CONTENT_W - 40)
  status:SetJustifyH("CENTER")
  status:SetWordWrap(true)
  status:Hide()
  page.status = status
  return page
end

local function buildBook(f)
  local book = CreateFrame("Frame", nil, f)
  book:SetPoint("TOPLEFT", f, "TOPLEFT", BOOK.left, BOOK.top)
  book:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", BOOK.right, BOOK.bottom)
  local backdrop = book:CreateTexture(nil, "BACKGROUND", nil, -8)
  backdrop:SetAllPoints(book)
  backdrop:SetColorTexture(Style.LEATHER[1], Style.LEATHER[2], Style.LEATHER[3], 1)
  book.laBackdrop = backdrop
  pages = { left = newPage(book, "left"), right = newPage(book, "right") }
  f.laBook, f.laPages = book, pages
end

-- Shows `text` centred on the page, or hides the page's status line.
local function pageStatus(page, text)
  if text then
    page.status:SetText(text)
    page.status:Show()
  else
    page.status:SetText("")
    page.status:Hide()
  end
end

---------------------------------------------------------------------------
-- Footer and gear.
---------------------------------------------------------------------------
local function syncToggles()
  for key, cb in pairs(toggles or {}) do
    cb:SetChecked(ns.Settings.get(key) and true or false)
  end
end

local function versionText()
  local meta = type(ns.Data) == "table" and ns.Data.meta
  local game = type(meta) == "table" and meta.gameData
  return game and Locale.format("Game data %s", tostring(game)) or L["Game data not built"]
end

local function buildFooter(f)
  toggles = {}
  for i, opt in ipairs(FOOTER_TOGGLES) do
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(TOGGLE_SIZE, TOGGLE_SIZE)
    cb:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", TOGGLE_X + (i - 1) * TOGGLE_SPACING, TOGGLE_Y)
    local label = cb.Text
    if type(label) ~= "table" then
      label = cb:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
      label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    end
    label:SetText(opt.label)
    cb:SetScript("OnClick", function(self)
      ns.Settings.set(opt.key, self:GetChecked() and true or false)
    end)
    toggles[opt.key] = cb
  end
  syncToggles()
  ns.Settings.onChange(function(key)
    if toggles[key] then syncToggles() end
  end)

  local ver = CreateFrame("Button", nil, f)
  method(ver, "SetNormalFontObject", "GameFontDisableSmall")
  method(ver, "SetHighlightFontObject", "GameFontHighlightSmall")
  ver:SetText(versionText())
  ver:SetSize((tonumber(method(ver, "GetTextWidth")) or 150) + 4, 18)
  ver:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 9)
  ver:SetScript("OnEnter", function(self)
    showTooltip(self, "ANCHOR_TOPRIGHT", {
      { TITLE, Style.GOLD[1], Style.GOLD[2], Style.GOLD[3] },
      { ns.Settings.aboutLine(), 1, 1, 1 },
    })
  end)
  ver:SetScript("OnLeave", hideTooltip)
end

local function buildGear(f)
  local gear = CreateFrame("Button", nil, f)
  gear:SetSize(20, 20)
  if type(f.CloseButton) == "table" then
    gear:SetPoint("RIGHT", f.CloseButton, "LEFT", -2, 0)
  else
    gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -30, -4)
  end
  gear.laIcon = Style.texture(gear, "ARTWORK", GEAR_ATLAS, GEAR_FILE)
  gear.laIcon:SetAllPoints(gear)
  gear:SetHighlightTexture(HIGHLIGHT_FILE, "ADD")
  -- Settings.open refuses in combat with its own message.
  gear:SetScript("OnClick", function() ns.Settings.open() end)
  gear:SetScript("OnEnter", function(self)
    showTooltip(self, "ANCHOR_BOTTOM", { { L["Settings"], 1, 1, 1 } })
  end)
  gear:SetScript("OnLeave", hideTooltip)
  f.laGear = gear
end

---------------------------------------------------------------------------
-- Rendering.
---------------------------------------------------------------------------
function UI.context()
  local A = ns.Advisor
  local last = A and A.last
  local status = "ok"
  if not (A and A.db) then
    status = "no-data"
  elseif not last then
    status = "loading"
  end
  return { status = status, rec = last and last.rec, state = last and last.state, db = A and A.db, last = last }
end

local function hideRoots(except)
  for kind, r in pairs(roots) do
    if kind ~= except then
      method(r.left, "Hide")
      method(r.right, "Hide")
    end
  end
end

-- The roots of view kind, built on first use; nil when the build failed.
local function rootsFor(kind, def)
  if roots[kind] then return roots[kind] end
  if broken[kind] then return nil end
  local ok, left, right = pcall(def.build, pages.left.content, pages.right.content)
  if not ok then
    broken[kind] = true
    report(left)
    return nil
  end
  roots[kind] = { left = left, right = right }
  return roots[kind]
end

local function statusMessage(ctx, def)
  if ctx.status == "no-data" then
    local err = ns.Advisor and ns.Advisor.loadError
    return err and Locale.format("Quest data failed to load: %s", tostring(err)) or MESSAGES.noData
  elseif ctx.status == "loading" then
    return MESSAGES.loading
  elseif not def then
    return MESSAGES.unregistered
  end
  return nil
end

-- Renders the current view; does nothing while the book is closed.
local function render()
  if skipRender or not (frame and frame:IsShown()) then return end
  local ctx = UI.context()
  local def = views[view.kind]
  local message = statusMessage(ctx, def)
  local r = not message and rootsFor(view.kind, def) or nil
  if not r then
    hideRoots(nil)
    setTitle(frame, TITLE)
    pageStatus(pages.left, nil)
    pageStatus(pages.right, message or MESSAGES.unregistered)
    return
  end
  pageStatus(pages.left, nil)
  pageStatus(pages.right, nil)
  hideRoots(view.kind)
  method(r.left, "Show")
  method(r.right, "Show")
  local title
  if def.title then
    local ok, t = pcall(def.title, view, ctx)
    if ok then title = t else report(t) end
  end
  setTitle(frame, title and (TITLE .. " — " .. tostring(title)) or TITLE)
  -- the open page's NPC names the game has not cached yet are asked for until they
  -- arrive (Names.fetchAhead; the page then refreshes through Names.onChange)
  local N = UI.Names
  local run = type(N) == "table" and type(N.fetchAhead) == "function" and N.fetchAhead or pcall
  local ok, err = run(def.update, view, ctx)
  if not ok then report(err) end
end

---------------------------------------------------------------------------
-- Build (once, on the first open).
---------------------------------------------------------------------------
local function build()
  local f = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
  f:Hide()
  f:SetSize(Style.WIDTH, Style.HEIGHT)
  setTitle(f, TITLE)
  setPortrait(f)
  call(ButtonFrameTemplate_HideButtonBar, f)
  if type(f.Inset) == "table" then method(f.Inset, "Hide") end

  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  method(f, "SetDontSavePosition", true) -- the position lives in LevelingAdvisorDB.window
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePosition(self)
  end)
  f:SetScale(clampScale(ns.Settings.number("windowScale")))
  restorePosition(f)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, FRAME_NAME) end -- ESC closes

  buildBook(f)
  buildFooter(f)
  buildGear(f)
  buildGrip(f)

  f:HookScript("OnShow", function(self)
    self:Raise()
    ns.Advisor.setWindowShown(true)
    syncToggles()
    render()
    ns.Util.call(ns.UI.QuestLogTab.update)
  end)
  f:HookScript("OnHide", function()
    ns.Advisor.setWindowShown(false)
    hideTooltip()
    ns.Util.call(ns.UI.QuestLogTab.update)
  end)

  frame = f
  UI.frame = f
  local hooks = buildHooks
  buildHooks = {}
  for _, fn in ipairs(hooks) do ns.Util.safe(fn, f) end
end

---------------------------------------------------------------------------
-- Public interface.
---------------------------------------------------------------------------
-- Runs fn(frame) once after the window is built, or at once when it is.
function UI.onBuild(fn)
  if frame then
    ns.Util.safe(fn, frame)
  else
    buildHooks[#buildHooks + 1] = fn
  end
end

function UI.registerView(kind, def)
  views[kind] = def
end

function UI.isShown()
  return frame ~= nil and frame:IsShown() and true or false
end

-- Remembers the zone or dungeon page for the next login; the main page
-- forgets it. Other views (search) leave it unchanged.
local function saveLastView()
  local c = ns.chardb
  if type(c) ~= "table" then return end
  if view.kind == "zone" then
    c.lastView = { kind = "zone", mapID = view.mapID }
  elseif view.kind == "dungeon" then
    c.lastView = { kind = "dungeon", key = view.key }
  elseif view.kind == "main" then
    c.lastView = nil
  end
end

-- The first open after login: a saved zone page returns; a saved dungeon page
-- only while it is still the recommended dungeon.
local function restoreLastView()
  if restored then return end
  restored = true
  local lv = type(ns.chardb) == "table" and ns.chardb.lastView
  if type(lv) ~= "table" then return end
  if lv.kind == "zone" and lv.mapID then
    view = { kind = "zone", mapID = lv.mapID }
  elseif lv.kind == "dungeon" and lv.key then
    local last = ns.Advisor and ns.Advisor.last
    local d = last and last.rec and last.rec.dungeon
    if d and d.key == lv.key then view = { kind = "dungeon", key = lv.key } end
  end
end

function UI.open()
  if not frame then build() end
  if not frame:IsShown() then
    restoreLastView()
    frame:Show()
  end
end

function UI.close()
  if frame then frame:Hide() end
end

function UI.toggle()
  if UI.isShown() then UI.close() else UI.open() end
end

function UI.current()
  return view
end

-- Re-renders the open book (a closed book renders on its next open).
function UI.refresh()
  render()
end

-- Pushes the current view and shows v; opens a closed book first. With
-- `replace` the current view is swapped without a back-stack entry (search).
function UI.show(v, replace)
  local wasClosed = not UI.isShown()
  if wasClosed then
    skipRender = true
    local ok, err = pcall(UI.open)
    skipRender = false
    if not ok then report(err) end
  end
  -- A restored last view is not a page the player came from: Back goes to main.
  if not wasClosed and not replace then stack[#stack + 1] = view end
  view = v
  saveLastView()
  render()
end

function UI.back()
  view = table.remove(stack) or { kind = "main" }
  if view.kind ~= "search" and UI.Search then call(UI.Search.clearBox) end -- no stale query text
  saveLastView()
  render()
end

-- Selects a quest in the current view; the source belonged to the old quest.
function UI.select(questID)
  view.questID = questID
  view.source = nil
  render()
end

-- Opens the zone page of a quest's place (turn-in map when it is complete in
-- the log, else its giver's map, else its zone). Unknown quests do nothing.
function UI.openQuest(questID, source)
  local A = ns.Advisor
  local q = A and A.db and method(A.db, "quest", questID)
  if type(q) ~= "table" then return end
  local state = A.last and A.last.state
  local entry = type(state) == "table" and type(state.log) == "table" and state.log[questID]
  local place = (entry and entry.complete and q.turnIn) or q.giver
  local mapID = (type(place) == "table" and place.mapID) or q.zone
  if not mapID then return end
  UI.show({ kind = "zone", mapID = mapID, questID = questID, source = source })
end

-- The player's name, race, class, rested XP and zone name; every call fail-soft.
function UI.playerInfo()
  local info = { name = call(UnitName, "player"), race = (call(UnitRace, "player")),
    className = (call(UnitClass, "player")), rested = tonumber(call(GetXPExhaustion)) or 0 }
  local state = ns.Advisor and ns.Advisor.last and ns.Advisor.last.state
  -- the client's map name (no db: Model.left puts the data's zone name first)
  info.zoneName = state and ns.Util.mapName(nil, state.mapID) or nil
  return info
end

-- Advisor results re-render the open book.
ns.Advisor.onUpdate(function() UI.refresh() end)
-- So does a new text size: the fonts are re-sized, the text is measured again.
Style.onFontScale(function() UI.refresh() end)
-- A new window size (the Options slider; the grip has already applied its own).
ns.Settings.onChange(function(key)
  if key ~= "windowScale" or not frame then return end
  local s = clampScale(ns.Settings.number("windowScale"))
  if math.abs(s - frame:GetScale()) < 0.001 then return end
  setScale(frame, s)
  savePosition(frame)
end)
-- So does a name that arrived in the client's language (UI/Names.lua; throttled there).
if type(UI.Names) == "table" then UI.Names.onChange(function() UI.refresh() end) end

-- A route page opened in combat has no plan; draw it once the fight is over. So is the main
-- page's "Your route".
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if UI.isShown() and (view.kind == "zone" or view.kind == "dungeon" or view.kind == "main") then UI.refresh() end
end)

---------------------------------------------------------------------------
-- Key binding (Bindings.xml).
---------------------------------------------------------------------------
BINDING_HEADER_LEVELINGADVISOR = "Leveling Advisor"
BINDING_NAME_LEVELINGADVISOR_TOGGLE = L["Toggle Leveling Advisor"]

function LevelingAdvisor_Toggle()
  UI.toggle()
end
