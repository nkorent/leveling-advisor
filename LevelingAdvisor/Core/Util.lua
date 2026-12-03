local _, ns = ...

local Util = {}
ns.Util = Util

-- Core/Locale.lua is first in the TOC. A load without it (an update from 0.5 without a
-- client restart, some specs, tools/make-export-fixture.lua) gets this English fallback,
-- the only one: the engine, which loads before this file, reads ns.L and ns.Locale when
-- it makes text. Keys without their "@@" context, string.format, and a plural key's own
-- ("other") form for every count: the English singulars (Locale.ENGLISH_PLURALS) are in
-- the file that is missing.
if type(ns.Locale) ~= "table" then
  local function bare(k) return (type(k) == "string" and k:match("^(.-)@@")) or k end
  ns.L = ns.L or setmetatable({}, { __index = function(_, k) return bare(k) end })
  ns.Locale = {
    code = "enUS",
    bare = bare,
    format = function(key, ...) return string.format(bare(key), ...) end,
    plural = function(n, key, ...)
      if select("#", ...) > 0 then return string.format(key, ...) end
      return (key:gsub("%%d", tostring(tonumber(n) or 0), 1))
    end,
    number = function(n) return tostring(math.floor((tonumber(n) or 0) + 0.5)) end,
  }
end
local L = ns.L

local PREFIX = "|cffffd100Leveling Advisor:|r "

-- A list of names as one text: the first `max` joined by the list separator, then "+N more"
-- for the rest. `names` holds at least min(total, max) of them; `total` is how many there are
-- (default #names).
function Util.nameList(names, max, total)
  total = total or #names
  local shown = {}
  for i = 1, math.min(total, max) do shown[i] = names[i] end
  if total > max then shown[#shown + 1] = ns.Locale.plural(total - max, "+%d more") end
  return table.concat(shown, L[", @@the separator between the names of a list"])
end

-- pcall wrapper: returns fn's results, or nil when fn is not a function or throws.
local function unwrap(ok, ...)
  if ok then return ... end
  return nil
end

function Util.call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return unwrap(pcall(fn, ...))
end

-- Sends err to the client's error handler (BugSack and the like show it). Fail-soft:
-- nothing without a handler, and an error inside the handler goes no further.
function Util.report(err)
  local handler = Util.call(geterrorhandler)
  if handler then pcall(handler, err) end
end

local function settle(ok, ...)
  if ok then return ... end
  Util.report((...))
  return nil
end

-- Runs fn(...) under pcall: fn's results, or nil after an error, which goes to
-- Util.report. A nil fn (an optional handler that is not there) does nothing; any other
-- value that is not a function is reported like the error calling it raises.
function Util.safe(fn, ...)
  if fn == nil then return nil end
  return settle(pcall(fn, ...))
end

-- Secret values: the client hides some values from addons. One may be passed on, but never
-- compared, measured, indexed or used in arithmetic, so it is checked here first.
-- True when v is secret: issecretvalue says so, or canaccessvalue says the addon cannot read
-- it. A check that fails or gives no answer counts as secret; without the APIs nothing is.
function Util.isSecret(v)
  if type(issecretvalue) == "function" and Util.call(issecretvalue, v) ~= false then return true end
  if type(canaccessvalue) == "function" and Util.call(canaccessvalue, v) ~= true then return true end
  return false
end

-- v, or nil when it is secret.
function Util.readable(v)
  if Util.isSecret(v) then return nil end
  return v
end

-- v when it is a readable finite number, else nil.
function Util.readableNumber(v)
  if Util.isSecret(v) or type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then return nil end
  return v
end

-- Whether the player is on a flight (UnitOnTaxi), read fail-soft: false when it cannot tell.
function Util.onTaxi() return Util.readable(Util.call(UnitOnTaxi, "player")) == true end

-- Game names in the client's language (UI/Names.lua), looked up when used and fail-soft:
-- a file added in an update is not loaded until the client restarts, and some specs load
-- only a few files. Without it every name is the data name, and the data name counts as
-- the client's own only on an English client.
local function names()
  local N = ns.UI and ns.UI.Names
  return type(N) == "table" and N or nil
end

-- kind "npc" | "quest" | "zone" | "item" | "faction": the client's name, else fallback (the data name).
function Util.name(kind, id, fallback)
  local N = names()
  local v = N and Util.call(N[kind], id, fallback)
  if v == nil then return fallback end
  return v
end

-- True when the name shown for this id is the client's own (always on an English client).
function Util.nameKnown(kind, id)
  local N = names()
  if not N then return ns.Locale.code == "enUS" end
  return Util.call(N.known, kind, id) == true
end

-- Starts the lookup of a name the player is about to need (Names.prefetch).
function Util.prefetchName(kind, id)
  local N = names()
  if N then Util.call(N.prefetch, kind, id) end
end

-- A names resolver of Util.name's shape that keeps the data's names: the fallback.
function Util.dataName(_, _, fallback) return fallback end

-- A place's name, or nil: an NPC's (kind 1) through `resolve` (optional, a resolver of
-- Util.name's shape, default Util.name: the client's name once known, else the data's), or
-- an object's own name from the data (kind 2: objects have no name lookup).
function Util.placeName(db, place, resolve)
  if type(place) ~= "table" then return nil end
  if place.kind == 2 then return place.name end
  if place.kind ~= 1 then return nil end
  local npc = Util.method(db, "npc", place.id)
  return (resolve or Util.name)("npc", place.id, type(npc) == "table" and npc[1] or nil)
end

-- A zone's name (the client's, else the data's), or nil for a map that is not a zone of
-- the data.
function Util.zoneName(db, mapID)
  local z = mapID and Util.method(db, "zone", mapID)
  if type(z) ~= "table" then return nil end
  return Util.name("zone", mapID, z.name)
end

-- Any map's name: the zone's (Util.zoneName), else the client's map name
-- (C_Map.GetMapInfo), else fallback. Without db only the client's name is asked for.
function Util.mapName(db, mapID, fallback)
  local name = Util.zoneName(db, mapID)
  if name then return name end
  local info = mapID ~= nil and type(C_Map) == "table" and Util.call(C_Map.GetMapInfo, mapID)
  if type(info) == "table" and info.name then return info.name end
  return fallback
end

-- Two-byte UTF-8 capitals -> small letters: Latin-1 À–Þ (not ×) -> à–þ (C3 80–9E ->
-- C3 A0–BE), Cyrillic Ѐ–Џ (Ё) -> ѐ–џ (ё) (D0 80–8F -> D1 90–9F), А–П -> а–п (D0 90–9F ->
-- D0 B0–BF), Р–Я -> р–я (D0 A0–AF -> D1 80–8F). Anything else is kept as it is.
local function foldPair(lead, cont)
  local x, y = lead:byte(), cont:byte()
  if x == 0xC3 then
    if y >= 0x80 and y <= 0x9E and y ~= 0x97 then return string.char(0xC3, y + 0x20) end
  elseif y <= 0x8F then
    return string.char(0xD1, y + 0x10)
  elseif y <= 0x9F then
    return string.char(0xD0, y + 0x20)
  elseif y <= 0xAF then
    return string.char(0xD1, y - 0x20)
  end
  return nil
end

-- s in lower case for matching: string.lower (ASCII) plus the Latin-1 and Cyrillic
-- capitals of the client languages (string.lower leaves every byte over 127 alone).
-- Other text (CJK, other scripts) is unchanged, byte for byte.
function Util.fold(s)
  return (string.lower(s):gsub("([\195\208])([\128-\191])", foldPair))
end

-- Calls fn in `seconds` (C_Timer.After, read when called); returns whether the timer was set
-- (false without C_Timer or when it errors).
function Util.after(seconds, fn)
  local T = type(C_Timer) == "table" and C_Timer or nil
  return T ~= nil and type(T.After) == "function" and pcall(T.After, seconds, fn)
end

-- True while the client's combat lockdown is on; false without the API.
function Util.inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

Util.COMBAT_MSG = L["Not in combat: try again after the fight."]

-- obj[name]; under pcall in Util.method (an index can raise), with no closure per call.
local function field(obj, name) return obj[name] end

-- Whether obj:name is a function (read fail-soft, as Util.method reads it).
function Util.hasMethod(obj, name)
  if type(obj) ~= "table" then return false end
  local ok, fn = pcall(field, obj, name)
  return ok and type(fn) == "function"
end

-- Calls obj:name(...) fail-soft.
function Util.method(obj, name, ...)
  if type(obj) ~= "table" then return nil end
  local ok, fn = pcall(field, obj, name)
  if not ok or type(fn) ~= "function" then return nil end
  return unwrap(pcall(fn, obj, ...))
end

-- obj:name(...) (Util.method) when it gives a number, else nil: a frame's size, place or level.
function Util.methodNumber(obj, name, ...)
  local v = Util.method(obj, name, ...)
  if type(v) == "number" then return v end
  return nil
end

-- The world place of point (x, y) (0-1) of uiMap mapID (C_Map.GetWorldPosFromMapPos): its
-- continent (the instance map, UnitPosition's fourth value) and world x (north) and y (west) in
-- yards; nil without the API or a readable answer. The compass, the way and its map dots use it.
function Util.worldPos(mapID, x, y)
  local M = C_Map
  if type(M) ~= "table" or type(M.GetWorldPosFromMapPos) ~= "function" then return nil end
  local pos = type(CreateVector2D) == "function" and Util.call(CreateVector2D, x, y) or nil
  if type(pos) ~= "table" then pos = { x = x, y = y } end
  local continent, world = Util.call(M.GetWorldPosFromMapPos, mapID, pos)
  continent, world = Util.readableNumber(continent), Util.readable(world)
  if not continent or type(world) ~= "table" then return nil end
  local wx, wy = Util.readableNumber(world.x), Util.readableNumber(world.y)
  if not (wx and wy) then
    local gx, gy = Util.method(world, "GetXY")
    wx, wy = Util.readableNumber(gx), Util.readableNumber(gy)
  end
  if not (wx and wy) then return nil end
  return continent, wx, wy
end

-- The world place of a spot { mapID, x, y } (x and y 0-100 on its map; MapPins' tables, the data's
-- points): as worldPos. nil for no spot or one without numbers. A map's points are a linear map of
-- its world place, so each map's is read once (its (0, 0), (1, 0) and (0, 1)) and kept; then a
-- point costs no client call and makes no table. A map the client cannot place is not asked again
-- for MAP_RETRY_S seconds (the compass, the way and "Collect ... along the way" ask at each refresh).
local MAP_RETRY_S = 10
local mapFrames = {} -- uiMap -> { continent, x0, y0, x per map x, y per map x, x per map y, y per map y }
local mapFailed = {} -- uiMap -> the time the client could not place it
function Util.placeWorld(p)
  if type(p) ~= "table" then return nil end
  local m, x, y = p.mapID, Util.readableNumber(p.x), Util.readableNumber(p.y)
  if not (m and x and y) then return nil end
  local f = mapFrames[m]
  if not f then
    local now = type(GetTime) == "function" and Util.readableNumber(GetTime()) or 0
    local failed = mapFailed[m]
    if failed and now - failed < MAP_RETRY_S then return nil end
    local c, ox, oy = Util.worldPos(m, 0, 0)
    local c1, ax, ay = Util.worldPos(m, 1, 0)
    local c2, bx, by = Util.worldPos(m, 0, 1)
    if not (c and c1 == c and c2 == c) then
      mapFailed[m] = now
      return nil
    end
    f = { c, ox, oy, (ax - ox) / 100, (ay - oy) / 100, (bx - ox) / 100, (by - oy) / 100 }
    mapFrames[m] = f
  end
  return f[1], f[2] + x * f[4] + y * f[6], f[3] + x * f[5] + y * f[7]
end

-- The player's world place (UnitPosition): x (north), y (west) in yards and the continent (the
-- instance map); nil in an instance or without a readable answer.
function Util.playerWorld()
  local x, y, _, here = Util.call(UnitPosition, "player")
  x, y, here = Util.readableNumber(x), Util.readableNumber(y), Util.readableNumber(here)
  if not (x and y and here) then return nil end
  return x, y, here
end

-- Yards between two world places.
function Util.dist(ax, ay, bx, by)
  local dx, dy = bx - ax, by - ay
  return math.sqrt(dx * dx + dy * dy)
end

-- NPC id is the 6th "-" separated field of Creature-/Vehicle- GUIDs.
function Util.npcIDFromGUID(guid)
  guid = Util.readable(guid)
  if type(guid) ~= "string" then return nil end
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

-- The string itself when it has text, else nil.
function Util.nonEmpty(s)
  return type(s) == "string" and s ~= "" and s or nil
end

function Util.say(msg)
  print(PREFIX .. tostring(msg))
end

function Util.round1(n)
  return math.floor(n * 10 + 0.5) / 10
end
