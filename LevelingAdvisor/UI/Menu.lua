local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Menu = ns.UI.Menu or {}
local Menu = ns.UI.Menu
local method = ns.Util.method
local say = ns.Util.say
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- The quest right-click menu, Link to Chat and Ignore; the two guide modes' items; and (0.9.1) the
-- Leveling Advisor section's step menu. What its skip and abandon entries do is UI/Abandon.lua's.
local inLog = ns.Adapter.inLog -- true, false, or nil when the client cannot tell

local function quest(db, questID)
  return db and method(db, "quest", questID)
end

-- The quest's title in the client's language, else the data's.
local function questName(questID)
  local A = ns.Advisor
  local q = A and quest(A.db, questID)
  return q and q.name and ns.Util.name("quest", questID, q.name) or Locale.format("quest %s", tostring(questID))
end
Menu.questName = questName

-- The quest menu's entries: label, action and tip (what a click does, its tooltip).
function Menu.entries(questID)
  local ignored = ns.chardb and ns.chardb.ignored and ns.chardb.ignored[questID]
  return {
    { label = L["Show on Map"], action = "show", tip = Style.TIP_MAP },
    { label = L["Link to Chat"], action = "link", tip = L["Puts a link to this quest in the chat box."] },
    ignored and { label = L["Stop Ignoring This Quest"], action = "unignore",
      tip = L["The advisor recommends this quest again."] }
      or { label = L["Ignore This Quest"], action = "ignore", tip = L["The advisor stops recommending this quest."] },
    { label = L["Cancel"], action = "cancel", tip = L["Closes this menu."] },
  }
end

function Menu.questLink(db, questID)
  local ok, link = pcall(function() return GetQuestLink and GetQuestLink(questID) end)
  if ok and type(link) == "string" and link ~= "" then return link end
  local q = quest(db, questID)
  if not q then return nil end
  return string.format("|cffffff00|Hquest:%d:%s|h[%s]|h|r", questID, tostring(q.level or 0),
    tostring(q.name and ns.Util.name("quest", questID, q.name)))
end

-- Tries each way to put the link in chat until one works and records the
-- attempts in Menu.lastLink (/advisor debug). On this client ChatEdit_InsertLink
-- returned false without inserting (checked in game), so it comes last of
-- the insert methods and a false return counts as a failure.
function Menu.linkQuest(questID)
  local A = ns.Advisor
  local link = Menu.questLink(A and A.db, questID)
  Menu.lastLink = {}
  if not link then return false end
  local function record(name, result)
    Menu.lastLink[#Menu.lastLink + 1] = { name, result }
  end
  -- A step that returns true on success.
  local function insert(name, fn)
    if type(fn) ~= "function" then return false end
    local ok, r = pcall(fn, link)
    record(name, ok and r or false)
    return ok and r == true
  end
  -- A step that counts as success when it runs without error.
  local function ran(name, fn)
    local ok = pcall(fn)
    record(name, ok and "ran" or false)
    return ok
  end

  if insert("ChatFrameUtil.InsertLink", type(ChatFrameUtil) == "table" and ChatFrameUtil.InsertLink) then return true end

  if type(ChatEdit_GetActiveWindow) == "function" then
    local ok, box = pcall(ChatEdit_GetActiveWindow)
    if ok and type(box) == "table" and type(box.Insert) == "function" then
      if ran("ChatEdit_GetActiveWindow", function() box:Insert(link) end) then return true end
    else
      record("ChatEdit_GetActiveWindow", false)
    end
  end
  if type(ChatEdit_ActivateChat) == "function" and type(ChatEdit_ChooseBoxForSend) == "function" then
    if ran("ChatEdit_ActivateChat", function()
      local box = ChatEdit_ChooseBoxForSend()
      ChatEdit_ActivateChat(box)
      box:Insert(link)
    end) then return true end
  end
  if insert("ChatEdit_InsertLink", ChatEdit_InsertLink) then return true end

  if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.OpenChat) == "function" then
    if ran("ChatFrameUtil.OpenChat", function() ChatFrameUtil.OpenChat(link) end) then return true end
  elseif type(ChatFrame_OpenChat) == "function" then
    if ran("ChatFrame_OpenChat", function() ChatFrame_OpenChat(link) end) then return true end
  end
  say(Locale.format("Quest link: %s", link))
  return false
end

function Menu.ignore(questID)
  ns.Slash.setIgnored(questID, true)
  say(Locale.format("Ignoring %s. Type %s to undo.", questName(questID), "/advisor unignore " .. questID))
end

function Menu.unignore(questID)
  ns.Slash.setIgnored(questID, false)
  say(Locale.format("No longer ignoring %s.", questName(questID)))
end

local ACTIONS = {
  show = function(id) ns.UI.Nav.showQuest(id) end,
  link = function(id) Menu.linkQuest(id) end,
  ignore = function(id) Menu.ignore(id) end,
  unignore = function(id) Menu.unignore(id) end,
  cancel = function() end,
}

function Menu.open(owner, questID)
  local entries = Menu.entries(questID)
  Style.contextMenu(owner, questName(questID), function(root)
    for _, e in ipairs(entries) do
      if e.action == "cancel" then method(root, "CreateDivider") end
      Style.menuButton(root, e.label, function() ACTIONS[e.action](questID) end, e.tip)
    end
  end)
end

-- The shared click handling of quest rows, route lines and the detail title.
-- Returns true when the click was a menu or link click (the caller stops).
function Menu.handleClick(owner, questID, button)
  if not questID then return false end
  if button == "RightButton" then
    Menu.open(owner, questID)
    return true
  end
  if (button == nil or button == "LeftButton") and type(IsModifiedClick) == "function"
    and select(2, pcall(IsModifiedClick, "CHATLINK")) == true then
    Menu.linkQuest(questID)
    return true
  end
  return false
end

-- The two modes' clicks, shared by the menus' items and the book's buttons (UI/MainView.lua).
-- The modules are looked up when clicked (Journey is a 0.7.0 file: missing after an update
-- followed by a /reload only), and nothing is returned: a menu reads a callback's return as its
-- response. The turn-in entry starts a Turn-in journey, or with the guide paused in the middle of
-- one ("Continue turn-in route") resumes the guide on it; with nothing to turn in either goes
-- back to the leveling guide (Journey.click). Greyed out while one runs (Journey.entry), it does
-- nothing: the client sends a disabled button no click, and a click that comes anyway starts no
-- second route.
function Menu.turnIn()
  local J = ns.UI.Journey
  if type(J) == "table" then J.click() end
end

function Menu.resumeLeveling()
  local G = ns.UI.Guide
  if type(G) == "table" then G.resumeLeveling() end
end

-- "Recommended guide": the guide chooses the zones again (Guide.chooseZone).
function Menu.recommended()
  local G = ns.UI.Guide
  if type(G) == "table" then G.chooseZone(nil) end
end

function Menu.bestRoute()
  local G = ns.UI.Guide
  if type(G) == "table" then G.bestRoute() end
end

-- The two guide modes (0.8.0), as the book shows them, each with its tooltip: the turn-in entry
-- whenever the journey module is there (Journey.entry gives its label, state and tooltip; greyed
-- out with "You have no quests to turn in." when there is nothing to hand in), and "Resume
-- leveling guide" while a journey runs or the guide is paused or off (Guide.resumable). Then
-- "Recalculate route" (1.0.0) unless a Turn-in route runs: greyed out while the guide is paused
-- or off (Guide.bestRouteEntry), and last "Show the tour" (1.2.0: Menu.addTour). The minimap
-- button's menu and the Leveling Advisor section's menu share them. Every item goes through
-- Style.menuButton.
function Menu.addModes(root)
  local G, J = ns.UI.Guide, ns.UI.Journey
  if type(J) == "table" then
    local label, enabled, title, text = J.entry()
    local item = Style.menuButton(root, label, Menu.turnIn, text, title)
    if not enabled then method(item, "SetEnabled", false) end
  end
  if type(G) ~= "table" then return end
  if G.resumable() then
    local label, text = G.resumeTip()
    Style.menuButton(root, label, Menu.resumeLeveling, text)
  end
  -- "Recommended guide" while the player quests in a zone of their own choice (1.14.0)
  local own, ownTitle, ownText = G.ownEntry()
  if own then Style.menuButton(root, own, Menu.recommended, ownText, ownTitle) end
  local label, enabled, text = G.bestRouteEntry()
  if label then
    local item = Style.menuButton(root, label, Menu.bestRoute, text)
    if not enabled then method(item, "SetEnabled", false) end
  end
  Menu.addTour(root)
end

local function openSettings() ns.Settings.open() end

-- The minimap button's right-click menu: the guide switch ("Guide: On", "Guide: Paused" or
-- "Guide: Off"; on or paused, it turns the guide off), the two modes, Recalculate route and Show
-- the tour (Menu.addModes) and Settings, each with its tooltip. Fail-soft: no MenuUtil means no menu; no
-- guide module means no switch.
function Menu.openGuide(owner)
  local Guide = ns.UI.Guide
  Style.contextMenu(owner, Style.TITLE, function(root)
    if Guide then
      local on = Guide.enabled()
      local label, text = Guide.toggleTip()
      Style.menuButton(root, label, function() Guide.setEnabled(not on) end, text)
    end
    Menu.addModes(root)
    Style.menuButton(root, L["Settings"], openSettings, Style.TIP_SETTINGS)
  end)
end

-- "Skip this turn-in": the stop that hands in these quests leaves the running route (Journey.skip,
-- by its quests: a route planned again since keeps them in a new stop).
local function skipTurnIn(quests)
  local J = ns.UI.Journey
  if type(J) == "table" and type(J.skip) == "function" then J.skip(quests) end
end

-- The step menu of the Leveling Advisor section (Ctrl+Right-click on a step, UI/Section.lua) on
-- owner, titled `title`, for `step`:
--   * { kind = "step", quests } (a leveling step): "Skip this step" (Abandon.skip);
--   * { kind = "turnin", quests } (a stop of the Turn-in route): "Skip this turn-in" (that stop
--     leaves the running route: Journey.skip; its quests are not ignored);
--   * then "Abandon <quest>" for each of its quests in the log (Abandon.confirm), and "Cancel";
--   * { kind = "travel" } (a ride): only "Cancel".
-- In combat there is no menu, and chat says so. Every item has its tooltip; a click returns
-- nothing (a menu reads a callback's return as its response). UI/Abandon.lua loads after this file
-- and may be missing (an update applied with a /reload only): without it there is no "Skip this
-- step" and no "Abandon" entry.
function Menu.openStep(owner, step, title)
  if ns.Util.inCombat() then
    say(L["Not in combat."])
    return
  end
  if type(step) ~= "table" then return end
  local item = Style.menuButton
  local Abandon = ns.UI.Abandon
  local quests = type(step.quests) == "table" and step.quests or {}
  Style.contextMenu(owner, type(title) == "string" and title ~= "" and title or Style.TITLE, function(root)
    if step.kind == "step" and Abandon then
      item(root, L["Skip this step"], function() Abandon.skip(quests) end,
        L["The advisor stops recommending this step's quests, and the guide moves on."])
    elseif step.kind == "turnin" then
      item(root, L["Skip this turn-in"], function() skipTurnIn(quests) end,
        L["Leaves this stop out of the turn-in route. Its quests stay in your log to turn in later."])
    end
    if step.kind ~= "travel" and Abandon then
      for _, id in ipairs(quests) do
        if inLog(id) == true then
          item(root, Locale.format("Abandon %s", questName(id)), function() Abandon.confirm(id) end,
            L["Asks before abandoning this quest. Once it is gone, the advisor stops recommending it."])
        end
      end
    end
    method(root, "CreateDivider")
    item(root, L["Cancel"], ACTIONS.cancel, L["Closes this menu."])
  end)
end

-- "Show the tour" (1.2.0), the last of the modes (Menu.addModes): the welcome window again, then the
-- tour (UI/Tour.lua). Tour is a file new in 1.2.0, missing after an update applied with a /reload
-- only: then there is no entry.
function Menu.addTour(root)
  local T = ns.Tour
  if type(T) ~= "table" then return end
  Style.menuButton(root, T.LABEL, function() T.start(0) end, T.TIP)
end
