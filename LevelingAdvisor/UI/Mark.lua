local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Mark = ns.UI.Mark or {}
local Mark = ns.UI.Mark
local call, method = ns.Util.call, ns.Util.method
local inCombat = ns.Util.inCombat
local L, Locale = ns.L, ns.Locale

-- Shift+click marking.
-- SetRaidTarget is protected on this client: only a hardware click that runs a
-- secure action can put a raid marker on a unit. Two kinds of buttons:
--   * LevelingAdvisorMarkButton, hidden, SecureActionButtonTemplate on UIParent:
--     the raidtarget action (unit target, action set, marker = the setting). The
--     mouse never reaches it; the covers' macro clicks it with /click.
--   * covers: invisible pooled InsecureActionButtonTemplate buttons (secure
--     actions outside combat, not protected), each parented to the region it
--     covers (a map pin, the task box's icon) with SetAllPoints. A left click runs
--     Mark.macro(name): target the NPC by exact name, mark a live target both
--     through the marker button and with /tm, and bring the previous target back
--     otherwise. PostClick runs the region's own click and, 0.3 s later, prints
--     the verdict.
-- Combat: the marker button is protected, so nothing touches it in combat; a
-- marker change made in combat waits for PLAYER_REGEN_ENABLED. Covers are refused
-- in combat (the template ignores clicks then) and PLAYER_REGEN_DISABLED lets
-- them all go. Without the secure template Mark is unavailable and every call is
-- a quiet no-op.

Mark.BUTTON_NAME = "LevelingAdvisorMarkButton"

local SECURE = "SecureActionButtonTemplate"
local INSECURE = "InsecureActionButtonTemplate"
local DEFAULT_MARKER = 7 -- Cross (X)
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local MACRO_MAX = 255
local VERDICT_DELAY = 0.3
local VALID_EVERY = 0.1
local LEVELS_ABOVE = 3 -- a cover's frame level over its region's frame
local RAID_MSG = L["In a raid only the leader or an assistant can mark."]

---------------------------------------------------------------------------
-- Pure parts.
---------------------------------------------------------------------------
-- i when it is a marker index (an integer 1-8), else nil.
local function markerIndex(i)
  if type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > 8 then return nil end
  return i
end

-- The chosen marker (setting markerIcon), 7 when unset or out of range.
function Mark.marker()
  return markerIndex(ns.Settings and call(ns.Settings.get, "markerIcon")) or DEFAULT_MARKER
end

-- The marker's texture path; the chosen marker for an index out of range.
function Mark.icon(i)
  return ICON .. (markerIndex(i) or Mark.marker())
end

-- The marker as a chat / font string texture escape.
function Mark.iconText(i)
  return "|T" .. Mark.icon(i) .. ":0|t"
end

-- The cover's macro for the chosen marker, or nil for a name it cannot carry
-- safely: not a non-empty string, a control character (a newline would start a
-- new macro line), ";", "[" or "]" (macro syntax), or a macro over 255
-- characters. The class is explicit: %c depends on the locale. A dead or missing
-- unit is never marked, and the last target comes back. /click (the raidtarget
-- set action) and /tm with "!" (never toggles off) both set the marker: whichever
-- the client allows marks.
function Mark.macro(name)
  if type(name) ~= "string" or name == "" then return nil end
  if name:find("[%z\1-\31\127;%[%]]") then return nil end
  local text = "/cleartarget\n/targetexact " .. name
    .. "\n/click [exists,nodead] " .. Mark.BUTTON_NAME
    .. "\n/tm [exists,nodead] !" .. Mark.marker()
    .. "\n/targetlasttarget [noexists][dead]"
  if #text > MACRO_MAX then return nil end
  return text
end

-- The chat line after a mark click, or nil when the target's name is secret.
-- info = { secret, exists, dead, targetName, inRaid, canMark }.
function Mark.verdict(name, info)
  if type(info) ~= "table" then info = {} end
  if info.secret then return nil end
  name = tostring(name)
  if info.inRaid and not info.canMark then return RAID_MSG end
  if info.exists and not info.dead and info.targetName == name then
    return Locale.format("Marked %s %s.", name, Mark.iconText(Mark.marker()))
  end
  return Locale.format("%s is not in sight — try again when you're closer.", name)
end

-- Without issecretvalue nothing is secret.
local function isSecret(v)
  return type(issecretvalue) == "function" and call(issecretvalue, v) == true
end

-- The verdict's info from the live unit APIs. A secret value is never compared.
local function liveInfo()
  local exists = call(UnitExists, "target")
  local dead = call(UnitIsDead, "target")
  local targetName = call(UnitName, "target")
  if isSecret(exists) or isSecret(dead) or isSecret(targetName) then return { secret = true } end
  local inRaid = call(IsInRaid) and true or false
  local canMark = not inRaid or call(UnitIsGroupLeader, "player") or call(UnitIsGroupAssistant, "player")
  return { exists = exists and true or false, dead = dead and true or false, targetName = targetName,
    inRaid = inRaid, canMark = canMark and true or false }
end

-- Runs one of our handlers: an error goes to the error handler, never further.
local safe = ns.Util.safe

---------------------------------------------------------------------------
-- The marker button.
---------------------------------------------------------------------------
-- nil when the client cannot make a protected secure button.
local button
do
  local ok, b = pcall(CreateFrame, "Button", Mark.BUTTON_NAME, UIParent, SECURE)
  if ok and type(b) == "table" and method(b, "IsProtected") then button = b end
end

local configured, pendingSync = false, false
-- From PLAYER_REGEN_DISABLED (just before the lockdown, when InCombatLockdown() is still
-- false) to PLAYER_REGEN_ENABLED: no cover comes up, and a tooltip drawn then already
-- says marking is off.
local fighting = false

local function configure(b)
  b:SetAttribute("type", "raidtarget")
  b:SetAttribute("unit", "target")
  b:SetAttribute("action", "set")
  -- /click sends an up click; act on it even with ActionButtonUseKeyDown on
  b:SetAttribute("useOnKeyDown", false)
  b:Hide()
end

-- Applies the settings to the button; in combat it waits for PLAYER_REGEN_ENABLED.
local function sync()
  if not button then return end
  if inCombat() then
    pendingSync = true
    return
  end
  pendingSync = false
  if not configured then configured = pcall(configure, button) end
  method(button, "SetAttribute", "marker", Mark.marker())
end

sync()

function Mark.available()
  return button ~= nil
end

---------------------------------------------------------------------------
-- Covers.
---------------------------------------------------------------------------
local pool = {}     -- every cover made, in order
local isCover = {}  -- cover -> true
local byRegion = {} -- region -> the cover over it

local function onPostClick(self, mouseButton)
  -- read first: the region's click may let the cover go
  local name, h = self.laName, self.laHandlers
  if h then safe(h.click, mouseButton) end
  -- only the left button carries the macro, and the template ignores it in combat
  if mouseButton ~= "LeftButton" or not name or inCombat() then return end
  local after = type(C_Timer) == "table" and C_Timer.After
  call(after, VERDICT_DELAY, function()
    local line = Mark.verdict(name, liveInfo())
    if line then ns.Util.say(line) end
  end)
end

local function onEnter(self)
  local h = self.laHandlers
  if h then safe(h.enter, self) end
end

local function onLeave(self)
  local h = self.laHandlers
  if h then safe(h.leave, self) end
end

-- Set only on a cover with a valid handler: lets the cover go once valid() is
-- false (the region was hidden or reused, or lost the mouse).
local function onUpdate(self, elapsed)
  self.laElapsed = (self.laElapsed or 0) + (tonumber(elapsed) or 0)
  if self.laElapsed < VALID_EVERY then return end
  self.laElapsed = 0
  local h = self.laHandlers
  if not (h and h.valid) then return end
  if not safe(h.valid) then Mark.uncover(self) end
end

local function newCover(host)
  local ok, c = pcall(CreateFrame, "Button", nil, host, INSECURE)
  if not ok or type(c) ~= "table" then return nil end
  local built = pcall(function()
    c:Hide()
    c:EnableMouse(true) -- no mouse wheel: the map still zooms under a cover
    c:RegisterForClicks("AnyUp")
    c:SetAttribute("useOnKeyDown", false)
    c:SetScript("PostClick", onPostClick)
    c:SetScript("OnEnter", onEnter)
    c:SetScript("OnLeave", onLeave)
  end)
  if not built then return nil end
  pool[#pool + 1] = c
  isCover[c] = true
  return c
end

local function acquire(host)
  for _, c in ipairs(pool) do
    if c.laRegion == nil then return c end
  end
  return newCover(host)
end

-- The frame a cover goes on: the region itself, or a texture's or font
-- string's frame.
local function hostOf(region)
  local kind = method(region, "GetObjectType")
  if kind == "Texture" or kind == "FontString" then return method(region, "GetParent") end
  return region
end

-- type1 / macrotext1 serve a plain left click (the task box). The map's cover is
-- up only while Shift is held, and a modified click reads the "*"-prefixed names
-- (SecureButton_GetModifiedAttribute): "*type1" is any left click.
local function setMacro(c, text)
  c:SetAttribute("macrotext1", text)
  c:SetAttribute("*macrotext1", text)
end

-- On the region's frame, over the region: it moves and hides with it.
local function place(c, host, region, text, watch)
  c:SetParent(host)
  c:ClearAllPoints()
  c:SetAllPoints(region)
  c:SetFrameLevel((tonumber(method(host, "GetFrameLevel")) or 0) + LEVELS_ABOVE)
  c:SetAttribute("type1", "macro")
  c:SetAttribute("*type1", "macro")
  setMacro(c, text)
  c.laElapsed = 0
  c:SetScript("OnUpdate", watch and onUpdate or nil)
  c:Show()
end

-- Lays a cover over region for a mark click on name and returns it; nil in
-- combat (from PLAYER_REGEN_DISABLED on), without the secure template, for a name
-- Mark.macro refuses or for a region without a frame. handlers (all optional):
-- click(mouseButton) is the region's own click, enter(cover) and leave(cover) its
-- hover, valid() -> bool keeps the cover while true. A region keeps one cover.
function Mark.cover(region, name, handlers)
  if not button or region == nil or fighting or inCombat() then return nil end
  local text = Mark.macro(name)
  if not text then return nil end
  local host = hostOf(region)
  if type(host) ~= "table" then return nil end
  local c = byRegion[region]
  if c and c.laUncovering then c = nil end -- asked from its own leave handler
  c = c or acquire(host)
  if not c then return nil end
  handlers = type(handlers) == "table" and handlers or {}
  c.laRegion, c.laName, c.laHandlers = region, name, handlers
  byRegion[region] = c
  if not pcall(place, c, host, region, text, type(handlers.valid) == "function") then
    Mark.uncover(c)
    return nil
  end
  return c
end

-- Lets the cover go: hides it first, so its OnLeave (the mouse was over it)
-- still reaches handlers.leave, then drops the handlers. A cover already let go,
-- or being let go, is left alone.
function Mark.uncover(c)
  if not isCover[c] or c.laRegion == nil or c.laUncovering then return end
  c.laUncovering = true
  method(c, "Hide")
  local region = c.laRegion
  if byRegion[region] == c then byRegion[region] = nil end
  c.laRegion, c.laName, c.laHandlers = nil, nil, nil
  c.laUncovering = nil
end

function Mark.uncoverAll()
  for _, c in ipairs(pool) do Mark.uncover(c) end
end

function Mark.covering(region)
  if region == nil then return nil end
  return byRegion[region]
end

---------------------------------------------------------------------------
-- Shift+hover (design section 2): the region under the mouse (a map pin, a
-- mini-map marker) has its cover while Shift is held, so a Shift+click marks and
-- a plain click lands on the region itself.
---------------------------------------------------------------------------
local GREY = 0.62
local COMBAT_LINE = L["Shift+click marking is off in combat"]
local SHIFT_KEYS = { LSHIFT = true, RSHIFT = true }

-- The hovered region: { region, name, handlers }, or nil.
local hovered

local function shiftHeld()
  return call(IsShiftKeyDown) and true or false
end

-- True when a click could mark name, the name of NPC npcID: the secure template is
-- there, the macro can carry the name, and it is the name the client shows
-- (/targetexact matches only that). On an English client the data name is; on any
-- other client only the client's own name (UI/Names.lua) is, once the game has it,
-- so an NPC without an ID (an item's drop source) is never marked there.
function Mark.markable(name, npcID)
  return button ~= nil and Mark.macro(name) ~= nil and ns.Util.nameKnown("npc", npcID)
    and ns.Util.name("npc", npcID, name) == name
end

-- The grey tooltip line of a markable region: text, r, g, b. From the start of combat
-- (PLAYER_REGEN_DISABLED) it says marking is off.
function Mark.tooltipLine(name)
  if fighting or inCombat() then return COMBAT_LINE, GREY, GREY, GREY end
  return Locale.format("Shift+click: mark %s %s", tostring(name), Mark.iconText()), GREY, GREY, GREY
end

-- The mouse entered region: it is the hovered one, and with Shift down it is
-- covered now (Mark.cover: nil in combat). Returns the cover or nil.
function Mark.shiftEnter(region, name, handlers)
  if region == nil then return nil end
  hovered = { region = region, name = name, handlers = handlers }
  if shiftHeld() then return Mark.cover(region, name, handlers) end
  return nil
end

-- The cover is shown (its region too) and the mouse is over it.
local function hasMouse(c)
  return method(c, "IsVisible") and method(c, "IsMouseOver") and true or false
end

-- The mouse left region: it is forgotten and its cover goes, unless the mouse
-- moved onto that cover (a cover that comes up under the mouse takes it from its
-- region). The cover's own leave handler calls this again when the mouse leaves it.
function Mark.shiftLeave(region)
  if region == nil then return end
  local c = byRegion[region]
  if c and hasMouse(c) then return end
  if hovered and hovered.region == region then hovered = nil end
  if c then Mark.uncover(c) end
end

-- Shift down covers the hovered region, Shift up lets its cover go once no Shift
-- key is held (releasing one while the other is down keeps it). A region that was
-- hidden without its OnLeave reaching us (a book closed by the click) is forgotten
-- rather than given a cover nobody sees.
local function onModifier(key, down)
  if not SHIFT_KEYS[key] or not hovered or fighting or inCombat() then return end
  if down == 1 or down == true then
    if method(hovered.region, "IsVisible") == false then
      hovered = nil
      return
    end
    Mark.cover(hovered.region, hovered.name, hovered.handlers)
  elseif not shiftHeld() then
    local c = byRegion[hovered.region]
    if c then Mark.uncover(c) end
  end
end

function Mark.debugLine()
  local shown = 0
  for _, c in ipairs(pool) do
    if method(c, "IsShown") then shown = shown + 1 end
  end
  return string.format("mark: button %s, marker %d, covers %d shown",
    button and "ok" or "missing", Mark.marker(), shown)
end

---------------------------------------------------------------------------
-- Wiring.
---------------------------------------------------------------------------
-- The covers in use get the new marker's macro (covers are not protected).
local function remacro()
  for _, c in ipairs(pool) do
    local text = c.laRegion ~= nil and Mark.macro(c.laName)
    if text then pcall(setMacro, c, text) end
  end
end

-- Registered before MapPins and MiniMap (TOC order): their combat handlers redraw a
-- tooltip after the covers are gone and `fighting` is set or cleared.
ns.Events.on("PLAYER_REGEN_DISABLED", function()
  fighting = true
  Mark.uncoverAll()
end)
ns.Events.on("MODIFIER_STATE_CHANGED", onModifier)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  fighting = false
  if pendingSync then sync() end
end)
ns.Settings.onChange(function(key)
  if key ~= "markerIcon" then return end
  sync()
  remacro()
end)
-- the saved marker: the settings are read at login, after this file loads
ns.Init.onReady(sync)
