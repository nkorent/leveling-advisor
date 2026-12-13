local _, ns = ...

-- The zone prompt (1.2.0, the owner's ask of 2026-12-03: "you switched zone, should we adjust your
-- leveling advisor?"): the guide asks before its route changes zone. Core/PlanRoute.lua makes the
-- question (Plan.question, once per result) and keeps the route's zone until it is answered:
--   * "You're in Feralas now. Plan your route here?" with [Plan here] and [Keep my route];
--   * "Tanaris has 3 quests for your level now. Stay here?" with [Stay here] and [Keep going].
-- Yes commits the route to that zone, planned from where the player stands
-- (Advisor.planFromHere); no keeps the route and is not asked again until the player leaves the
-- zone and comes back (Plan.decline). Escape closes the window, which is a no.
-- The window is our own (Style.dialog: never StaticPopup), the addon's dialog with a gold edge,
-- near the top centre; it can be dragged and keeps its spot (zonePromptPos). A question waits
-- while the player is in combat, dead or a ghost, on a flight or riding the route's ride (a boat,
-- a zeppelin), in an instance, outside its zone, or while the guide does not run the route (off,
-- paused, a Turn-in route); the window comes back once those are over and the question still
-- stands.
-- The tour (UI/Tour.lua) shows it as a demo (ZonePrompt.demo). Fail-soft: every client API is
-- optional.
local ZonePrompt = {}
ns.ZonePrompt = ZonePrompt

local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale
local util = ns.Util

local NAME = "LevelingAdvisorZonePromptFrame"
local TOP_Y = -40 -- px under the screen's top: clear of the abandon confirm (UI/Abandon.lua, at -150)
-- The demo's zone: Feralas, named as the client names it (Util.mapName); this name only when
-- neither the client nor the data names it
local DEMO_MAP, DEMO_NAME = 1444, "Feralas"
local YES_TIP = L["Plans your route in this zone from where you stand."]
local NO_TIP = L["Keeps your route. You are not asked again until you leave this zone and come back."]
-- the buttons of each question's kind
local KINDS = {
  zone = { yes = L["Plan here"], no = L["Keep my route"] },
  level = { yes = L["Stay here"], no = L["Keep going"] },
}

local frame -- made on first use
local demo = false -- the tour shows the window (ZonePrompt.demo): its buttons do nothing

-- The window's question's text, or the demo's.
local function textOf(ask)
  local name = util.mapName(ns.Advisor.db, ask.mapID, ask.name)
  if ask.kind == "level" then
    return Locale.plural(ask.quests, "%s has %d quests for your level now. Stay here?", name, ask.quests)
  end
  return Locale.format("You're in %s now. Plan your route here?", name)
end

-- The answer to the question the window asks (f.laAsk): the window hides, then yes commits the
-- route to its zone from where the player stands, no keeps the route. Nothing in the demo, for a
-- hide with no question (answered, put away while it waits), or when the question is gone.
local function answer(yes)
  local f = frame
  local ask = f and f.laAsk
  if demo or ask == nil then return end
  f.laAsk = nil
  f:Hide()
  local P = ns.Plan
  if P.question() ~= ask then return end
  if yes then
    util.safe(ns.Advisor.planFromHere, ask.mapID)
  else
    P.decline()
  end
end

-- Labels the buttons for questions of `kind`, each with its tooltip.
local function setKind(f, kind)
  local k = KINDS[kind] or KINDS.zone
  f.yes:SetText(k.yes)
  Style.tooltip(f.yes, k.yes, YES_TIP)
  f.no:SetText(k.no)
  Style.tooltip(f.no, k.no, NO_TIP)
end

local function newFrame()
  local f = Style.dialog(NAME, TOP_Y, Style.GOLD, KINDS.zone.yes, KINDS.zone.no)
  setKind(f, "zone")
  f.yes:SetScript("OnClick", function() answer(true) end)
  f.no:SetScript("OnClick", function() answer(false) end)
  -- Escape hides the window itself; a hidden parent (Alt+Z) leaves it shown, and is no answer
  f:SetScript("OnHide", function(self)
    if not self:IsShown() then answer(false) end
  end)
  local mover = Style.mover(f, "zonePromptPos", function() return "TOP", "TOP", 0, TOP_Y end)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", mover.startDrag)
  f:SetScript("OnDragStop", mover.stopDrag)
  mover.place()
  return f
end

local function ensure()
  frame = frame or util.safe(newFrame)
  return frame
end

-- The window put away unanswered (a wait, the question gone, the demo over).
local function putAway()
  local f = frame
  if not (f and f:IsShown()) then return end
  f.laAsk = nil
  f:Hide()
end

-- Whether question `ask` waits: in combat, dead or a ghost (the revive run), on a flight or the
-- route's ride, in an instance, outside its zone on the last result (a step over a border, a city),
-- or while the guide does not run the route (Plan.held: off, paused, a Turn-in route).
local function waits(ask)
  if util.inCombat() or util.onTaxi() then return true end
  if util.readable(util.call(UnitIsDeadOrGhost, "player")) == true then return true end
  local A = ns.Advisor
  if util.call(A.boarded, util.call(A.routePlan)) == true then return true end
  if util.readable(util.call(IsInInstance)) == true then return true end
  local state = A.last and A.last.state
  if not (type(state) == "table" and state.mapID == ask.mapID) then return true end
  return ns.Plan.held()
end

-- The demo's window: the sample question, its buttons doing nothing.
local function showDemo()
  local f = ensure()
  if not f then return nil end
  f.laAsk = nil
  setKind(f, "zone")
  Style.showDialog(f, textOf({ kind = "zone", mapID = DEMO_MAP, name = DEMO_NAME }))
  return f
end

-- Shows the route's question when it stands and nothing makes it wait, else puts the window away.
-- Shown already, only a new text is set.
local function refresh()
  if demo then return end
  local ask = ns.Plan.question()
  -- a zone the player chose themselves (Advisor.chooseZone) is not questioned
  if ask == nil or waits(ask) or ns.Advisor.ownZone() ~= nil then
    putAway()
    return
  end
  local f = ensure()
  if not f then return end
  local text = textOf(ask)
  if f:IsShown() and f.laAsk == ask and f.text:GetText() == text then return end
  setKind(f, ask.kind)
  f.laAsk = ask
  Style.showDialog(f, text)
end

local function refreshSafe() util.safe(refresh) end

-- Contract P (1.2.0): with `on`, the window as the tour's demo, "You're in Feralas now. Plan your
-- route here?" with buttons that do nothing, -> the frame; nil in combat. With `on` false, the
-- demo goes and a question waiting shows again on the next frame: an Escape that ends the tour
-- may still be closing the special windows (it would close the question as a no), and the tour
-- ends its demo at PLAYER_REGEN_DISABLED, just before the lockdown. A fight hides the demo; it
-- comes back after.
function ZonePrompt.demo(on)
  if not on then
    if demo then
      demo = false
      putAway()
      if not util.after(0, refreshSafe) then refreshSafe() end
    end
    return nil
  end
  if util.inCombat() then return nil end
  putAway()
  demo = true
  return showDemo()
end

-- Contract P: the window (nil before it was first shown).
function ZonePrompt.frame() return frame end

if not (type(ns.Plan) == "table" and type(ns.Plan.question) == "function") then return end

ns.Advisor.onUpdate(refreshSafe)
if type(ns.UI.Guide) == "table" then ns.UI.Guide.onChange(refreshSafe) end
if type(ns.UI.Journey) == "table" and type(ns.UI.Journey.onChange) == "function" then
  ns.UI.Journey.onChange(refreshSafe)
end
ns.Events.on("PLAYER_REGEN_DISABLED", putAway)
ns.Events.on("PLAYER_REGEN_ENABLED", function()
  if demo then util.safe(showDemo) else refreshSafe() end
end)
-- a flight taken or landed; a death, a resurrection
for _, event in ipairs({ "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_DEAD", "PLAYER_ALIVE",
    "PLAYER_UNGHOST" }) do
  ns.Events.on(event, refreshSafe)
end
-- another zone: the window goes at once (the next result shows it again in its zone)
ns.Events.on("ZONE_CHANGED_NEW_AREA", function()
  if not demo then putAway() end
end)
