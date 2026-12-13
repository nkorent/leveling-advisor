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
  local rec, err = A.compute(true) -- with the route: its "Your route" lines
  if not rec then
    say(Locale.format("Could not compute recommendations: %s", tostring(err)))
    return
  end
  -- the book's "Your route" (UI/Model.lua); a route that fails to build costs the section only
  local Model = ns.UI and ns.UI.Model
  local route = Model and Model.topRoute
    and ns.Util.safe(Model.topRoute, A.last and A.last.state, A.db) or nil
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
  say(string.format("quests=%d, last compute=%s ms, computes=%d (all calls; %d with nothing changed, %d on the last recommendation), scheduler runs=%d (timer-driven), level=%s, mapID=%s, log=%d, grey=%s",
    n, tostring(ms), A.computes or 0, A.skipped or 0, A.reused or 0, A.scheduler and A.scheduler.runs or 0,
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
  -- the guide, the marker, the Leveling Advisor section, the compass, the way on the map and the
  -- revive run (MapPins), each when it is there
  local UI = ns.UI or {}
  for _, name in ipairs({ "Guide", "Mark", "Section", "Compass", "Way", "MapPins" }) do
    local mod = (name == "Way" or name == "MapPins") and ns[name] or UI[name]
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
  if not (dx and dy) then say(Locale.format("Usage: %s", "/advisor tab <dx> <dy> | reset")); return end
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

-- /advisor route [on|off]: the optimised route (1.9.0, Engine/Guided.lua), the per-character
-- setting "fixedGuide"; without a word it is switched over.
local function routeAvailable()
  return ns.Guided ~= nil and ns.Advisor ~= nil and ns.Guided.available(ns.Advisor.db) == true
end

local function routeCmd(arg)
  if not routeAvailable() then say(L["The optimised route is not available."]); return end
  local word = (arg or ""):lower()
  local on = ns.Settings.get("fixedGuide") ~= true
  if word == "on" then on = true elseif word == "off" then on = false end
  ns.Settings.set("fixedGuide", on)
  say(on and L["The optimised route is on."] or L["The optimised route is off."])
end

-- /advisor dungeon: the dungeons of the optimised route for this character, each with whether the
-- route runs it; /advisor dungeon <key> on|off|auto: the character's own choice for one (1.10.0).
local function dungeonCmd(arg)
  local A, G = ns.Advisor, ns.Guided
  local state = A and A.last and A.last.state
  if not (routeAvailable() and type(state) == "table" and G.dungeonList) then
    say(L["The optimised route is not available."]); return
  end
  local list = G.dungeonList(A.db, state, type(ns.chardb) == "table" and ns.chardb.routeDungeons or nil)
  local key, word = (arg or ""):match("^(%S+)%s*(%S*)$")
  if not key then
    say(L["Dungeons of the optimised route:"])
    for _, d in ipairs(list) do
      local how = d.on and L["on"] or L["off"]
      if d.pick ~= nil then how = how .. " (" .. L["your choice"] .. ")" end
      print(string.format("  %s — %s (%d–%d): %s", d.key, d.name, d.minLevel, d.maxLevel, how))
    end
    say(Locale.format("Usage: %s", "/advisor dungeon <key> on|off|auto"))
    return
  end
  local found
  for _, d in ipairs(list) do
    if d.key:lower() == key:lower() then found = d end
  end
  word = word:lower()
  local value
  if word == "on" then value = true elseif word == "off" then value = false elseif word ~= "auto" then found = nil end
  if not found then say(Locale.format("Usage: %s", "/advisor dungeon <key> on|off|auto")); return end
  A.guidedPick(found.key, value)
  if value == nil then
    say(Locale.format("%s: the optimised route decides again.", found.name))
  elseif value then
    say(Locale.format("%s: the optimised route runs it.", found.name))
  else
    say(Locale.format("%s: the optimised route leaves it out.", found.name))
  end
end

-- Once per character, at login: the optimised route exists and how to turn it on (the owner,
-- 2026-12-11: "ne vidim nigdje da mogu sad upalit").
if ns.Init and ns.Init.onReady then
  ns.Init.onReady(function()
    local c = ns.chardb
    if type(c) ~= "table" or c.routeHint or not routeAvailable() then return end
    c.routeHint = true
    if ns.Settings.get("fixedGuide") ~= true then
      say(Locale.format("New: an optimised route for your race and class, step by step. Type %s to turn it on.",
        "/advisor route on"))
    end
  end)
end

-- /advisor journey: "Turn in finished quests"; /advisor journey stop: "Resume leveling guide"
-- (Guide.resumeLeveling), which also says when no turn-in route was running.
local function journeyCmd(arg)
  local J = ns.UI and ns.UI.Journey
  if not J then say(L["The turn-in route is not available."]); return end
  arg = arg:lower()
  if arg == "" then
    J.start()
  elseif arg == "stop" then
    if not J.running() then say(L["No turn-in route is running."]) end
    ns.UI.Guide.resumeLeveling()
  else
    say(Locale.format("Usage: %s", "/advisor journey [stop]"))
  end
end

-- "<usage> reset" for a frame the player drags (the section, the compass): ns.UI[name]'s
-- resetPosition() puts it back in its default spot. It is true when moved now, false when the
-- move waits for the end of the fight, nil without the frame; texts = { none, later, done }.
local function resetCmd(arg, name, usage, texts)
  if arg:lower() ~= "reset" then say(Locale.format("Usage: %s", usage)); return end
  local mod = ns.UI and ns.UI[name]
  local moved
  if type(mod) == "table" and type(mod.resetPosition) == "function" then moved = mod.resetPosition() end
  if moved == nil then
    say(texts.none)
  elseif moved == false then
    say(texts.later)
  else
    say(texts.done)
  end
end

-- /advisor tracker reset, and /advisor box reset as before (0.5.0–0.6.x): the Leveling Advisor
-- section goes back to its default spot next to the quest tracker.
local TRACKER_RESET = {
  none = L["The Leveling Advisor section is not available."],
  later = L["The Leveling Advisor section goes back to its default spot after the fight."],
  done = L["The Leveling Advisor section is back in its default spot."],
}
local function trackerCmd(arg)
  resetCmd(arg, "Section", "/advisor tracker reset", TRACKER_RESET)
end

-- /advisor compass reset: the compass goes back to the top of the screen.
local COMPASS_RESET = {
  none = L["The compass is not available."],
  later = L["The compass goes back to its default spot after the fight."],
  done = L["The compass is back in its default spot."],
}
local function compassCmd(arg)
  resetCmd(arg, "Compass", "/advisor compass reset", COMPASS_RESET)
end

-- /advisor tour (1.2.0): the welcome window again, then the tour (UI/Tour.lua, a file new in 1.2.0).
local function tourCmd()
  local T = ns.Tour
  if type(T) == "table" then T.start(0) else say(L["The tour is not available."]) end
end

-- /advisor news (1.12.0): what the latest updates changed (UI/WhatsNew.lua, a file new in 1.12.0).
local function newsCmd()
  local W = ns.WhatsNew
  if type(W) ~= "table" or type(W.show) ~= "function" then
    say(L["Restart the game to finish this update."])
  elseif ns.Util.inCombat() then
    say(ns.Util.COMBAT_MSG)
  else
    W.show(nil)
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
    { "/advisor tour", L["show the tour"] },
    { "/advisor news", L["what the latest updates changed"] },
    { "/advisor export", L["export recorder data"] },
    { "/advisor dump", L["copy your character's state for a bug report"] },
    { "/advisor about", L["version and data sources"] },
    { "/advisor map <questID>", L["show a quest on the map"] },
    { "/advisor pins", L["count the map pins on the current map"] },
    { "/advisor tab [dx dy|reset]", L["nudge the quest-log bookmark tab"] },
    { "/advisor minimap", L["show or hide the minimap button"] },
    { "/advisor guide [on|off|resume]", L["a waypoint to your next step"] },
    { "/advisor route [on|off]", L["the optimised route for your race and class"] },
    { "/advisor dungeon [key on|off|auto]", L["the dungeons the optimised route runs"] },
    { "/advisor journey", L["Turn in finished quests"] },
    { "/advisor journey stop", L["Resume leveling guide"] },
    { "/advisor tracker reset", L["put the Leveling Advisor section back in its default spot"] },
    { "/advisor compass reset", L["put the compass back in its default spot"] },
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
  elseif name == "tour" then tourCmd()
  elseif name == "news" then newsCmd()
  elseif name == "export" then
    if ns.Export and ns.Export.run then ns.Export.run() else say(L["Export is not available yet."]) end
  elseif name == "dump" then
    if ns.Export and ns.Export.dump then ns.Export.dump() else say(L["Export is not available yet."]) end
  elseif name == "about" then say(ns.Settings.aboutLine())
  elseif name == "map" then showOnMap(arg)
  elseif name == "pins" then pins()
  elseif name == "tab" then tabCmd(arg)
  elseif name == "minimap" then minimapCmd()
  elseif name == "guide" then guideCmd(arg)
  elseif name == "route" then routeCmd(arg)
  elseif name == "dungeon" or name == "dungeons" then dungeonCmd(arg)
  elseif name == "journey" then journeyCmd(arg)
  elseif name == "tracker" or name == "box" then trackerCmd(arg)
  elseif name == "compass" then compassCmd(arg)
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
