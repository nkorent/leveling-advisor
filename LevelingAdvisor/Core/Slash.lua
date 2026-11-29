local _, ns = ...

local Slash = {}
ns.Slash = Slash

local say = ns.Util.say
local L, Locale = ns.L, ns.Locale

local inCombat = ns.Util.inCombat

local function printSummary()
  local A = ns.Advisor
  if not A.db then
    if A.loadError then
      say(Locale.format("Quest data failed to load: %s", tostring(A.loadError)))
    else
      say(L["No quest data loaded. Run the data pipeline and /reload."])
    end
    return
  end
  if inCombat() then
    say(ns.Util.COMBAT_MSG)
    return
  end
  local rec, err = A.compute()
  if not rec then
    say(Locale.format("Could not compute recommendations: %s", tostring(err)))
    return
  end
  -- the book's "Your route" (UI/Model.lua); a route that fails to build costs the section only
  local Model = ns.UI and ns.UI.Model
  local route = Model and Model.topRoute
    and ns.Util.safe(Model.topRoute, rec, A.last and A.last.state, A.db) or nil
  local lines = A.summaryLines(rec, route)
  if #lines == 0 then
    say(L["No recommendations for this character right now."])
    return
  end
  for _, line in ipairs(lines) do print(line) end
end

local function questArg(arg)
  local id = tonumber(arg:match("^(%d+)$"))
  if id and id > 0 then return id end
  return nil
end

-- The ignore list changed: recompute.
local function replanIgnored()
  if ns.Advisor.scheduler then ns.Advisor.scheduler:request("settings") end
end

-- Shared by the slash commands and the quest menu.
function Slash.setIgnored(id, on)
  ns.chardb.ignored[id] = on and true or nil
  replanIgnored()
end

local function ignore(arg)
  local id = questArg(arg)
  if not id then say(Locale.format("Usage: %s", "/advisor ignore <questID>")); return end
  Slash.setIgnored(id, true)
  say(Locale.format("Ignoring quest %d.", id))
end

local function unignore(arg)
  if arg:lower() == "all" then
    for k in pairs(ns.chardb.ignored) do ns.chardb.ignored[k] = nil end
    replanIgnored()
    say(L["Cleared all ignored quests."])
    return
  end
  local id = questArg(arg)
  if not id then say(Locale.format("Usage: %s", "/advisor unignore <questID>")); return end
  Slash.setIgnored(id, false)
  say(Locale.format("No longer ignoring quest %d.", id))
end

local function showOnMap(arg)
  local id = questArg(arg)
  if not id then say(Locale.format("Usage: %s", "/advisor map <questID>")); return end
  if ns.UI and ns.UI.Nav and ns.UI.Nav.showQuest then
    ns.UI.Nav.showQuest(id)
  else
    say(L["The map view is not available."])
  end
end

local function debugInfo()
  local A = ns.Advisor
  local n = A.db and #A.db:questIDs() or 0
  local last = A.last
  local ms = last and last.ms and ns.Util.round1(last.ms) or "n/a"
  local s = last and last.state
  local logSize = 0
  if s then for _ in pairs(s.log) do logSize = logSize + 1 end end
  say(string.format("quests=%d, last compute=%s ms, computes=%d (all calls), scheduler runs=%d (timer-driven), level=%s, mapID=%s, log=%d, grey=%s",
    n, tostring(ms), A.computes or 0, A.scheduler and A.scheduler.runs or 0,
    tostring(s and s.level), tostring(s and s.mapID), logSize,
    tostring(s and s.greyAtOrBelow)))
  local link = ns.UI and ns.UI.Menu and ns.UI.Menu.lastLink
  if link then
    local bits = {}
    for i, a in ipairs(link) do bits[i] = a[1] .. "=" .. tostring(a[2]) end
    say("last link: " .. table.concat(bits, ", "))
  end
  -- the world map's pin templates: names the game's waypoint pin if our guess is wrong
  local pins = ns.MapPins and ns.MapPins.describeMapPins
  if type(pins) == "function" then
    local ok, line = pcall(pins)
    if ok and line then say(line) end
  end
  -- the guide, the marker and the waypoint box, each when it is there
  local UI = ns.UI or {}
  for _, name in ipairs({ "Guide", "Mark", "TaskBox" }) do
    local mod = UI[name]
    local fn = type(mod) == "table" and mod.debugLine
    if type(fn) == "function" then
      local ok, line = pcall(fn)
      if ok and line then say(line) end
    end
  end
end

local function pins()
  if ns.MapPins and ns.MapPins.describe then
    say(ns.MapPins.describe())
  else
    say(L["Map pins are not available."])
  end
end

local function tabCmd(arg)
  local QLT = ns.UI and ns.UI.QuestLogTab
  if not QLT then say(L["The bookmark tab is not available."]); return end
  if arg == "" then say(QLT.describe()); return end
  if arg:lower() == "reset" then
    QLT.setOffset(nil); say(L["Bookmark tab offset cleared."]); return
  end
  local dx, dy = arg:match("^(%-?[%d%.]+)%s+(%-?[%d%.]+)$")
  dx, dy = tonumber(dx), tonumber(dy)
  if not dx then say(Locale.format("Usage: %s", "/advisor tab <dx> <dy> | reset")); return end
  local ox, oy = QLT.getOffset()
  local _, clamped = QLT.setOffset(ox + dx, oy + dy)
  if clamped then say(L["Tab offset limited to \194\177200."]) end
  say(QLT.describe())
end

local function minimapCmd()
  local on = not ns.Settings.get("minimap")
  ns.Settings.set("minimap", on)
  say(on and L["Minimap button shown."] or L["Minimap button hidden."])
end

local CONTINUED = {
  combat = L["Guide: the waypoint is set after the fight."],
  none = L["Guide: no next step right now."],
  off = Locale.format("The guide is off. Type %s to turn it on.", "/advisor guide on"),
  failed = L["Guide: waypoints are not available on this client."],
}

local function guideCmd(arg)
  local G = ns.UI and ns.UI.Guide
  if not G then say(L["The guide is not available."]); return end
  arg = arg:lower()
  if arg == "" then
    say(G.describe())
  elseif arg == "on" then
    G.setEnabled(true)
    say(L["Guide on: a waypoint marks your next step."])
  elseif arg == "off" then
    G.setEnabled(false)
    say(L["Guide off."])
  elseif arg == "resume" or arg == "continue" then
    local status, t = G.continue()
    if status == "set" then
      say(Locale.format("Guide: waypoint set to %s.", tostring(t and t.label)))
    else
      say(CONTINUED[status] or G.describe())
    end
  else
    say(Locale.format("Usage: %s", "/advisor guide on|off|resume"))
  end
end

local function boxCmd(arg)
  local TB = ns.UI and ns.UI.TaskBox
  if arg:lower() ~= "reset" then say(Locale.format("Usage: %s", "/advisor box reset")); return end
  if not (TB and type(TB.resetPosition) == "function") then say(L["The waypoint box is not available."]); return end
  -- false: in combat the move waits for the end of the fight
  if TB.resetPosition() == false then
    say(L["The waypoint box moves back to its default spot after the fight."])
  else
    say(L["Waypoint box moved back to its default spot."])
  end
end

-- The commands stay English; what they do is translated.
local function help()
  say(L["Commands:"])
  local lines = {
    { "/advisor", L["open the advisor book"] },
    { "/advisor summary", L["recommendations in chat"] },
    { "/advisor ignore <questID>", L["hide a quest"] },
    { "/advisor unignore <questID|all>", L["show it again"] },
    { "/advisor settings", L["open settings"] },
    { "/advisor export", L["export recorder data"] },
    { "/advisor about", L["version and data sources"] },
    { "/advisor map <questID>", L["show a quest on the map"] },
    { "/advisor pins", L["count the map pins on the current map"] },
    { "/advisor tab [dx dy|reset]", L["nudge the quest-log bookmark tab"] },
    { "/advisor minimap", L["show or hide the minimap button"] },
    { "/advisor guide [on|off|resume]", L["a waypoint to your next step"] },
    { "/advisor box reset", L["put the waypoint box back in its default spot"] },
    { "/advisor debug", L["diagnostics"] },
    { "/advisor help", L["list the commands"] },
  }
  for _, l in ipairs(lines) do print("  " .. l[1] .. " — " .. l[2]) end
end

function Slash.handle(msg)
  local name, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  name = name:lower()
  if name == "" then
    if ns.UI and ns.UI.toggle then ns.UI.toggle() else printSummary() end
  elseif name == "summary" then printSummary()
  elseif name == "ignore" then ignore(arg)
  elseif name == "unignore" then unignore(arg)
  elseif name == "settings" then ns.Settings.open()
  elseif name == "export" then
    if ns.Export and ns.Export.run then ns.Export.run() else say(L["Export is not available yet."]) end
  elseif name == "about" then say(ns.Settings.aboutLine())
  elseif name == "map" then showOnMap(arg)
  elseif name == "pins" then pins()
  elseif name == "tab" then tabCmd(arg)
  elseif name == "minimap" then minimapCmd()
  elseif name == "guide" then guideCmd(arg)
  elseif name == "box" then boxCmd(arg)
  elseif name == "debug" then debugInfo()
  elseif name == "help" then help()
  else
    say(Locale.format('Unknown command "%s".', name))
    help()
  end
end

SLASH_LEVELINGADVISOR1 = "/advisor"
SlashCmdList["LEVELINGADVISOR"] = function(msg)
  ns.Util.safe(Slash.handle, msg)
end

ns.Init.onReady(function() ns.Advisor.init() end)
ns.Init.onReady(function() ns.Settings.registerPanel() end)
