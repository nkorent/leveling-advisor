local _, ns = ...

local Util = {}
ns.Util = Util

-- Core/Locale.lua is first in the TOC. A partial load without it (some specs,
-- tools/make-export-fixture.lua) gets English: keys without their "@@" context,
-- string.format, and a plural key's own ("other") form for every count.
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

-- pcall wrapper: returns fn's results, or nil when fn is not a function or throws.
local function unwrap(ok, ...)
  if ok then return ... end
  return nil
end

function Util.call(fn, ...)
  if type(fn) ~= "function" then return nil end
  return unwrap(pcall(fn, ...))
end

-- Game names in the client's language (UI/Names.lua), looked up when used and fail-soft:
-- a file added in an update is not loaded until the client restarts, and some specs load
-- only a few files. Without it every name is the data name, and the data name counts as
-- the client's own only on an English client.
local function names()
  local N = ns.UI and ns.UI.Names
  return type(N) == "table" and N or nil
end

-- kind "npc" | "quest" | "zone" | "item": the client's name, else fallback (the data name).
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

-- True while the client's combat lockdown is on; false without the API.
function Util.inCombat()
  return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

Util.COMBAT_MSG = L["Not in combat: try again after the fight."]

-- Calls obj:name(...) fail-soft.
function Util.method(obj, name, ...)
  if type(obj) ~= "table" then return nil end
  local ok, fn = pcall(function() return obj[name] end)
  if not ok or type(fn) ~= "function" then return nil end
  return unwrap(pcall(fn, obj, ...))
end

-- NPC id is the 6th "-" separated field of Creature-/Vehicle- GUIDs.
function Util.npcIDFromGUID(guid)
  if type(guid) ~= "string" then return nil end
  local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

function Util.say(msg)
  print(PREFIX .. tostring(msg))
end

function Util.round1(n)
  return math.floor(n * 10 + 0.5) / 10
end
