local addonName, ns = ...

-- Shared look of the book: colours, sizes, text formatters (pure) and small
-- widget helpers. A missing atlas falls back to a texture file.
ns.UI = ns.UI or {}
local Style = ns.UI.Style or {}
ns.UI.Style = Style

local call = ns.Util.call
local L, Locale = ns.L, ns.Locale

---------------------------------------------------------------------------
-- Colours and sizes.
---------------------------------------------------------------------------
Style.INK = { 0.20, 0.13, 0.05 }
Style.INK_SOFT = { 0.40, 0.29, 0.14 }
Style.GOLD = { 1.0, 0.82, 0.0 }
Style.REASON = { 0.56, 0.89, 0.56 }
Style.LEATHER = { 0.23, 0.15, 0.07 }

-- Difficulty colour names (Engine/Difficulty.lua) -> RGB, like the quest log: the book's
-- levels and the map pins' tooltip lines.
Style.DIFFICULTY = {
  grey = { 0.5, 0.5, 0.5 },
  green = { 0.25, 0.75, 0.25 },
  yellow = { 1.0, 0.82, 0.0 },
  orange = { 1.0, 0.5, 0.25 },
  red = { 1.0, 0.1, 0.1 },
}

-- The RGB of a difficulty colour name; yellow for an unknown one.
function Style.difficulty(name)
  return Style.DIFFICULTY[name] or Style.DIFFICULTY.yellow
end

-- The separator between the parts of a line built in code ("Level 18 · 62%"). Text that
-- is one translated string keeps its own.
Style.SEP = " \194\183 "

Style.WIDTH = 860
Style.HEIGHT = 620
Style.PAGE_PAD = 18
Style.CONTENT_W = 382

---------------------------------------------------------------------------
-- Formatters (pure).
---------------------------------------------------------------------------
-- 7030 -> "7,030" (rounded to a whole number; the client's grouping: Locale.number).
function Style.number(n)
  return Locale.number(n)
end

-- (10, 20) -> "10–20" (en dash).
function Style.levels(min, max)
  return tostring(min) .. "–" .. tostring(max)
end

-- (37.4, 40.1) -> "(37.4, 40.1)"; one decimal.
function Style.coords(x, y)
  return string.format("(%.1f, %.1f)", tonumber(x) or 0, tonumber(y) or 0)
end

-- The client's own coin symbol (GOLD_AMOUNT_SYMBOL, ...: "g", "s", "c" in English),
-- or nil without it.
local function coinSymbol(symbol)
  return type(symbol) == "string" and symbol ~= "" and symbol or nil
end

local function goldText(amount)
  local sym = coinSymbol(GOLD_AMOUNT_SYMBOL)
  return sym and (amount .. sym) or Locale.format("%sg@@gold coins, abbreviated: 12g", amount)
end

local function silverText(amount)
  local sym = coinSymbol(SILVER_AMOUNT_SYMBOL)
  return sym and (amount .. sym) or Locale.format("%ds@@silver coins, abbreviated: 24s", amount)
end

local function copperText(amount)
  local sym = coinSymbol(COPPER_AMOUNT_SYMBOL)
  return sym and (amount .. sym) or Locale.format("%dc@@copper coins, abbreviated: 3c", amount)
end

-- 12403 -> "1g 24s 3c"; zero parts are left out (0 -> "0c"). The gold amount is
-- a grouped number.
function Style.money(copper)
  copper = math.floor(tonumber(copper) or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = goldText(Style.number(g)) end
  if s > 0 then parts[#parts + 1] = silverText(s) end
  if c > 0 then parts[#parts + 1] = copperText(c) end
  if #parts == 0 then return copperText(0) end
  return table.concat(parts, " ")
end

---------------------------------------------------------------------------
-- Text size (Settings fontScale). Our text draws with the addon's own font objects, one
-- per Blizzard font, made on first use. Each inherits from its Blizzard font by reference
-- (SetFontObject), so it follows the font, its colour and shadow (and a font addon's
-- changes); only its height is its own, and only at a size other than 1. A new size sets
-- that height, which re-sizes every font string drawn with the font and leaves each
-- string's own colour and shadow alone; then the book and the task box lay their text out
-- again (Style.onFontScale). The Blizzard fonts never change.
---------------------------------------------------------------------------
local fonts = {} -- Blizzard font name -> { font = ours, base = the Blizzard font }, or false
local fontListeners = {}

-- The text size: 1 without the setting.
function Style.fontScale()
  local S = ns.Settings
  return tonumber(type(S) == "table" and call(S.number, "fontScale")) or 1
end

-- A fixed height or offset that holds text (n px at size 1) at the text size, rounded:
-- n itself at 1.
function Style.fit(n)
  return math.floor(n * Style.fontScale() + 0.5)
end

-- The height of Blizzard font `base`, or nil.
local function baseHeight(base)
  local h = tonumber(call(base.GetFontHeight, base))
  if h then return h end
  return tonumber((select(2, call(base.GetFont, base))))
end

-- Gives f.font its height for the text size: at 1 it inherits the Blizzard font afresh,
-- so it is that font exactly; otherwise its height is the Blizzard height times the size.
local function sizeFont(f)
  local font, base = f.font, f.base
  local scale = Style.fontScale()
  local height = baseHeight(base)
  if scale == 1 then
    font:SetFontObject(base)
    -- a client that keeps the height set before: the Blizzard height, explicitly
    local own = tonumber(call(font.GetFontHeight, font))
    if height and own and math.abs(own - height) > 0.001 then
      call(font.SetFontHeight, font, height)
    end
    return
  end
  if height and type(font.SetFontHeight) == "function" then
    font:SetFontHeight(height * scale)
  else
    local file, size, flags = base:GetFont()
    font:SetFont(file, size * scale, flags or "")
  end
end

-- Our font object for Blizzard font `name` (made once, inheriting from it), or the name
-- itself when the client has no such font or cannot make one: then the text keeps the
-- Blizzard font and its size.
function Style.font(name)
  local f = fonts[name]
  if f == nil then
    f = false
    local base = type(name) == "string" and _G[name] or nil
    if type(base) == "table" and type(CreateFont) == "function" then
      local ok, font = pcall(CreateFont, "LevelingAdvisorFont" .. name)
      if ok and type(font) == "table" and pcall(font.SetFontObject, font, base) then
        local entry = { font = font, base = base }
        if pcall(sizeFont, entry) and call(font.GetFont, font) ~= nil then f = entry end
      end
    end
    fonts[name] = f
  end
  return f and f.font or name
end

-- fs draws with our font object for Blizzard font `name` (Style.font), when there is one.
function Style.useFont(fs, name)
  local own = Style.font(name)
  if own ~= name then fs:SetFontObject(own) end
end

-- fn() runs after a new text size re-sized the fonts.
function Style.onFontScale(fn)
  fontListeners[#fontListeners + 1] = fn
end

-- Sizes every font object of ours for the text size, then runs the onFontScale listeners.
local function applyFontScale()
  for _, f in pairs(fonts) do
    if f then ns.Util.safe(sizeFont, f) end
  end
  for _, fn in ipairs(fontListeners) do ns.Util.safe(fn) end
end

if type(ns.Settings) == "table" and type(ns.Settings.onChange) == "function" then
  ns.Settings.onChange(function(key)
    if key == "fontScale" then applyFontScale() end
  end)
end
-- Fonts made at load (the task box's) were sized before the saved size was read.
if type(ns.Init) == "table" and type(ns.Init.onReady) == "function" then
  ns.Init.onReady(applyFontScale)
end

---------------------------------------------------------------------------
-- Widget helpers.
---------------------------------------------------------------------------
-- Dark text (relative luminance under 0.5) is ink for the parchment.
local function luminance(r, g, b)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
end

-- GameFont* objects carry a black drop shadow meant for dark backgrounds; on
-- the parchment it smears dark ink. QuestFont and friends have none.
local function hasFontShadow(fs)
  return type(fs.laFont) == "string" and fs.laFont:find("^GameFont") ~= nil
end

-- Removes the drop shadow of ink text (no-op on shadowless fonts).
function Style.ink(fs)
  if hasFontShadow(fs) and not fs.laInked then
    fs:SetShadowOffset(0, 0)
    fs:SetShadowColor(0, 0, 0, 0)
    fs.laInked = true
  end
end

-- SetTextColor that also drops the shadow for ink colours, and gives the
-- font's usual shadow back when a recoloured FontString turns light again.
function Style.setTextColor(fs, r, g, b)
  fs:SetTextColor(r, g, b)
  if luminance(r, g, b) < 0.5 then
    Style.ink(fs)
  elseif fs.laInked then
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs.laInked = nil
  end
end

-- A FontString (default QuestFont) at the text size, justified `justify` (default LEFT), in
-- `color` when given. fs.laFont is the Blizzard font's name.
function Style.text(parent, font, color, justify)
  font = font or "QuestFont"
  local fs = parent:CreateFontString(nil, "ARTWORK", font)
  fs.laFont = font
  Style.useFont(fs, font)
  fs:SetJustifyH(justify or "LEFT")
  if color then Style.setTextColor(fs, color[1], color[2], color[3]) end
  return fs
end

-- A QuestTitleFont heading in ink with a 1 px rule below it (fs.rule).
function Style.heading(parent, label)
  local fs = Style.text(parent, "QuestTitleFont", Style.INK)
  fs:SetText(label)
  local rule = parent:CreateTexture(nil, "ARTWORK")
  rule:SetColorTexture(Style.INK[1], Style.INK[2], Style.INK[3], 0.35)
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
  rule:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
  fs.rule = rule
  return fs
end

local function hasAtlas(atlas)
  if not atlas or type(C_Texture) ~= "table" then return false end
  return call(C_Texture.GetAtlasInfo, atlas) ~= nil
end

-- Shows `atlas` on tex when the client has it, else the file; clears the
-- desaturation unless `desaturated`.
function Style.setTexture(tex, atlas, file, desaturated)
  if hasAtlas(atlas) then
    tex:SetAtlas(atlas)
  elseif file then
    tex:SetTexture(file)
  end
  tex:SetDesaturated(desaturated and true or false)
end

-- A texture showing `atlas` when the client has it, else the file.
function Style.texture(parent, layer, atlas, file)
  local tex = parent:CreateTexture(nil, layer or "ARTWORK")
  Style.setTexture(tex, atlas, file, false)
  return tex
end

-- A native red button (UIPanelButtonTemplate), 22 px high.
function Style.button(parent, label, width)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width or 120, 22)
  b:SetText(label)
  return b
end

local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local SHIELD = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\PinShield"

-- The round "Show on Map" button: gold ring, dark disc, the pin's shield.
function Style.pinButton(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(26, 26)
  local ring = Style.texture(b, "BACKGROUND", nil, DISC)
  ring:SetSize(26, 26)
  ring:SetPoint("CENTER", b, "CENTER", 0, 0)
  ring:SetVertexColor(0.54, 0.42, 0.20)
  local disc = Style.texture(b, "BORDER", nil, DISC)
  disc:SetSize(23, 23)
  disc:SetPoint("CENTER", b, "CENTER", 0, 0)
  disc:SetVertexColor(0.16, 0.11, 0.05)
  local icon = Style.texture(b, "ARTWORK", nil, SHIELD)
  icon:SetSize(12, 14)
  icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  b:SetHighlightTexture(DISC, "ADD")
  local hl = call(b.GetHighlightTexture, b)
  if type(hl) == "table" then ns.Util.method(hl, "SetAlpha", 0.25) end
  b.ring, b.disc, b.icon = ring, disc, icon
  b:SetScript("OnClick", function() if onClick then onClick() end end)
  b:SetScript("OnEnter", function(self)
    if type(GameTooltip) ~= "table" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L["Show on Map"], 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
  return b
end

---------------------------------------------------------------------------
-- A frame the player drags to a spot of their own: the Leveling Advisor section and the compass.
-- The dragged spot is a setting ({ point, relPoint, x, y } on UIParent, per account); without
-- one the frame sits at its default spot. Frames move out of combat only: in combat a move
-- waits for PLAYER_REGEN_ENABLED, a drag does not start, and a drag under way ends (and is
-- saved) when the fight starts. (A scaled mover's rescale() is the exception: a new scale
-- re-anchors at once, in combat too.)
---------------------------------------------------------------------------
-- frame: a movable frame on UIParent; key: the setting that keeps the dragged spot;
-- defaultSpot(): point, relPoint, x, y on UIParent. Made at login (it listens to the combat
-- events). Returns the mover:
--   mover.place()   places the frame now: true; in combat false, and it moves after the fight
--   mover.follow()  the default spot again (it may have moved), unless a spot is saved or a
--                   drag is on
--   mover.reset()   forgets the dragged spot and places the frame (place's result)
--   mover.startDrag(), mover.stopDrag()  the OnDragStart and OnDragStop handlers
--   mover.where     "saved" or "default": where it was placed last (nil before that)
--   mover.rescale() (scaled movers) places the frame now, in combat too: its scale changed
-- A mover made `scaled` keeps its spot in on-screen px, whatever the frame's scale: the client
-- reads a point's offsets in the frame's own scale, so they are saved times the scale and set
-- divided by it, and a new scale moves nothing on the screen.
function Style.mover(frame, key, defaultSpot, scaled)
  local S, U = ns.Settings, ns.Util
  local mover = {}
  local waiting, dragging = false, false

  -- The dragged spot, or nil.
  local function saved()
    local p = S.get(key)
    if type(p) == "table" and type(p.point) == "string" then return p end
    return nil
  end

  -- Anchors the frame on UIParent; nothing when it is there already.
  local function anchor(point, relPoint, x, y)
    local p, rel, rp, px, py = frame:GetPoint(1)
    if frame:GetNumPoints() == 1 and p == point and rel == UIParent and rp == relPoint and px == x and py == y then
      return true
    end
    frame:ClearAllPoints()
    return pcall(frame.SetPoint, frame, point, UIParent, relPoint, x, y)
  end

  -- the frame's scale, when the mover is scaled
  local function scale()
    local k = scaled and tonumber(frame:GetScale()) or 1
    return k > 0 and k or 1
  end

  local function apply()
    local p, k = saved(), scale()
    if p and anchor(p.point, type(p.relPoint) == "string" and p.relPoint or p.point,
        (tonumber(p.x) or 0) / k, (tonumber(p.y) or 0) / k) then
      mover.where = "saved"
      return
    end
    local point, relPoint, x, y = defaultSpot()
    anchor(point, relPoint, x / k, y / k)
    mover.where = "default"
  end

  function mover.place()
    if U.inCombat() then
      waiting = true
      return false
    end
    waiting = false
    U.safe(apply)
    return true
  end

  function mover.rescale()
    waiting = false
    U.safe(apply)
  end

  function mover.follow()
    if not dragging and not saved() then mover.place() end
  end

  function mover.reset()
    S.set(key, nil)
    return mover.place()
  end

  function mover.startDrag()
    if U.inCombat() then return end
    dragging = true
    frame:StartMoving()
  end

  function mover.stopDrag()
    if not dragging then return end
    dragging = false
    frame:StopMovingOrSizing()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if type(point) == "string" then
      local k = scale()
      S.set(key, { point = point, relPoint = relPoint,
        x = (tonumber(x) or 0) * k, y = (tonumber(y) or 0) * k })
    end
  end

  -- PLAYER_REGEN_DISABLED comes just before the lockdown: a drag can still end then.
  ns.Events.on("PLAYER_REGEN_DISABLED", function() mover.stopDrag() end)
  ns.Events.on("PLAYER_REGEN_ENABLED", function()
    if waiting then mover.place() end
  end)
  return mover
end

-- The addon's name, never translated (the section's headline, a context menu's title).
Style.TITLE = "Leveling Advisor"

-- A right-click menu on `owner` titled `title`; fill(root) adds its entries. Nothing without
-- the client's MenuUtil.
function Style.contextMenu(owner, title, fill)
  if type(MenuUtil) ~= "table" or type(MenuUtil.CreateContextMenu) ~= "function" then return end
  ns.Util.safe(MenuUtil.CreateContextMenu, owner, function(_, root)
    ns.Util.method(root, "CreateTitle", title)
    fill(root)
  end)
end

-- "Reset position" of a frame whose mover (Style.mover) may not exist yet: forgets the dragged
-- spot kept under `key`. True when the frame moved now, false when the move waits for the end of
-- the fight, nil without the frame.
function Style.resetSpot(mover, key)
  if not mover then
    ns.Settings.set(key, nil)
    return nil
  end
  return mover.reset()
end

---------------------------------------------------------------------------
-- Hover glue of the map pins (UI/MapPins.lua, which loads before this file and looks
-- these up when used), the mini map markers and the task box.
---------------------------------------------------------------------------
-- Hides GameTooltip when `owner` (not nil) owns it: a tooltip another frame has taken stays.
function Style.hideTooltipOf(owner)
  local method = ns.Util.method
  if owner ~= nil and method(GameTooltip, "GetOwner") == owner then method(GameTooltip, "Hide") end
end

-- Shift+click marking (UI/Mark.lua), looked up when used: some specs load the map files
-- without it. nil without it.
function Style.markApi()
  local M = ns.UI.Mark
  if type(M) == "table" and type(M.shiftEnter) == "function" then return M end
  return nil
end

-- The mouse left a markable region (a map pin, a mini map marker, or the cover over one):
-- the tooltip `owner` holds goes, and Mark forgets the region, whose cover goes unless the
-- mouse moved onto it (Mark.shiftLeave).
function Style.leaveMarkable(region, owner)
  Style.hideTooltipOf(owner)
  local M = Style.markApi()
  if M then M.shiftLeave(region) end
end
