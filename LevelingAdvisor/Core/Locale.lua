local _, ns = ...

-- Locale core. English strings are the keys: ns.L["Talk to %s"] returns the
-- translation for the active client locale, or the key itself.
--
--   ns.Locale.code            active table code: enUS, deDE, frFR, es, ptBR, ruRU,
--                             koKR, zhTW, zhCN (GetLocale, read once at load;
--                             absent GetLocale, as in the test runner, is enUS)
--   ns.L[key]                 translation or key
--   Locale.format(key, ...)   translated string.format; translations may use
--                             positional placeholders (%1$s, %2$d, %1$.1f), which
--                             WoW's string.format supports and LuaJIT's does not
--   Locale.plural(n, key)     key is the English "other" form ("%d quests");
--                             picks the form by the active code's plural rule and
--                             fills %d with Locale.number(n)
--   Locale.plural(n, key, ...)  a key with more than the count
--                             ('%d quests for "%s"'): picks the form for n and
--                             formats it with the arguments as Locale.format does
--                             (positional %N$ too). The caller passes the count in
--                             its place: Locale.number(n) to group it ("1,234";
--                             a %d prints a string as it is), or n as it is
--
-- Context: a key may end in "@@<note>" ("Level %s@@a level range") so that two
-- texts that read the same in English are two keys. The note is for translators;
-- it is never shown (an untranslated key shows the text before "@@").
--   Locale.register(code, t)  merge t when code is the active code, else ignore
--   Locale.number(n)          n rounded, through BreakUpLargeNumbers when it exists,
--                             else "7,030"
--   Locale._resolve(locale)   client locale -> table code
--   Locale._use(code)         TEST ONLY: switch the active code and clear all
--                             registered translations (ui.load can instead pass
--                             globals = { GetLocale = fn })
local Locale = {}
ns.Locale = Locale

local CODES = {
  deDE = "deDE", frFR = "frFR", esES = "es", esMX = "es", ptBR = "ptBR",
  ruRU = "ruRU", koKR = "koKR", zhTW = "zhTW", zhCN = "zhCN",
}

function Locale._resolve(locale)
  return CODES[locale] or "enUS"
end

-- The English forms of every plural key (the key is the "other" form).
Locale.ENGLISH_PLURALS = {
  ["%d quests"] = { one = "%d quest", other = "%d quests" },
  ["%d chains"] = { one = "%d chain", other = "%d chains" },
  ["%d players"] = { one = "%d player", other = "%d players" },
  ["+%d points in %s"] = { one = "+%d point in %s", other = "+%d points in %s" },
  ['%d quests for "%s"'] = { one = '%d quest for "%s"', other = '%d quests for "%s"' },
  ['Showing %d of %d quests for "%s"'] = {
    one = 'Showing %d of %d quest for "%s"', other = 'Showing %d of %d quests for "%s"',
  },
  ["%d done"] = { one = "%d done", other = "%d done" },
  ["%d quests for you"] = { one = "%d quest for you", other = "%d quests for you" },
  ["%d quests left"] = { one = "%d quest left", other = "%d quests left" },
  ["%d quests before this one"] = { one = "%d quest before this one", other = "%d quests before this one" },
  ["%d earlier quests to do first"] = { one = "%d earlier quest to do first", other = "%d earlier quests to do first" },
  ["%d earlier steps done"] = { one = "%d earlier step done", other = "%d earlier steps done" },
  ["%d of its quests start on your way"] = {
    one = "%d of its quests starts on your way", other = "%d of its quests start on your way",
  },
  ["+%d more"] = { one = "+%d more", other = "+%d more" },
  ["Catch up — %d quests you skipped at your level"] = {
    one = "Catch up — %d quest you skipped at your level", other = "Catch up — %d quests you skipped at your level",
  },
  ["Done together with %d other quests there."] = {
    one = "Done together with %d other quest there.", other = "Done together with %d other quests there.",
  },
  ["Needs %d earlier quests"] = { one = "Needs %d earlier quest", other = "Needs %d earlier quests" },
  ["Needs %d earlier quests first."] = { one = "Needs %d earlier quest first.", other = "Needs %d earlier quests first." },
}

local translations = {}

-- The shown text of an untranslated key: without its "@@" context.
local function bare(key)
  local at = type(key) == "string" and key:find("@@", 1, true)
  return at and key:sub(1, at - 1) or key
end
Locale.bare = bare

ns.L = setmetatable({}, {
  __index = function(_, key) return translations[key] or bare(key) end,
  __newindex = function() end,
})

local function getLocale()
  local fn = _G.GetLocale
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn)
  return ok and v or nil
end

Locale.code = Locale._resolve(getLocale())

function Locale.register(code, tbl)
  if code ~= Locale.code or type(tbl) ~= "table" then return end
  for k, v in pairs(tbl) do translations[k] = v end
end

function Locale._use(code)
  Locale.code = code
  translations = {}
end

---------------------------------------------------------------------------
-- Numbers
---------------------------------------------------------------------------
-- Rounded to a whole number first (BreakUpLargeNumbers keeps decimals below
-- 1,000 and leaves negative numbers ungrouped).
function Locale.number(n)
  n = math.floor((tonumber(n) or 0) + 0.5)
  local fn = _G.BreakUpLargeNumbers
  if type(fn) == "function" then
    local ok, s = pcall(fn, math.abs(n))
    if ok and s ~= nil then return (n < 0 and "-" or "") .. tostring(s) end
  end
  local digits = string.format("%d", math.abs(n))
  local out = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return (n < 0 and "-" or "") .. out
end

---------------------------------------------------------------------------
-- Format with positional placeholders
---------------------------------------------------------------------------
-- Expands a format by hand, one conversion at a time through string.format:
-- positional %N$ conversions, plain ones in order, and a %d given a string (a
-- count from Locale.number, "1,234") printed as it is.
local function expand(fmt, args)
  local out, i, len, nextArg = {}, 1, #fmt, 1
  while i <= len do
    local at = fmt:find("%", i, true)
    if not at then
      out[#out + 1] = fmt:sub(i)
      break
    end
    if at > i then out[#out + 1] = fmt:sub(i, at - 1) end
    if fmt:sub(at + 1, at + 1) == "%" then
      out[#out + 1] = "%"
      i = at + 2
    else
      local idx, spec, conv = fmt:match("^%%(%d+)%$([%-%+ #0]*%d*%.?%d*)(%a)", at)
      local skip = 0
      if idx then
        skip, idx = #idx + 1, tonumber(idx)
      else
        spec, conv = fmt:match("^%%([%-%+ #0]*%d*%.?%d*)(%a)", at)
        idx, nextArg = nextArg, nextArg + 1
      end
      if not conv then error("invalid conversion in format: " .. fmt, 3) end
      local arg = args[idx]
      if conv == "d" and type(arg) == "string" then conv = "s" end
      out[#out + 1] = string.format("%" .. spec .. conv, arg)
      i = at + 1 + skip + #spec + 1
    end
  end
  return table.concat(out)
end

-- string.format, or expand when the format has positional conversions (WoW's
-- string.format has them, LuaJIT's does not).
local function format(fmt, ...)
  if not fmt:find("%%%d+%$") then return string.format(fmt, ...) end
  return expand(fmt, { ... })
end

function Locale.format(key, ...)
  return format(ns.L[key], ...)
end

---------------------------------------------------------------------------
-- Plurals
---------------------------------------------------------------------------
local function rule(code, n)
  if code == "ru" or code == "ruRU" then
    local m10, m100 = n % 10, n % 100
    if m10 == 1 and m100 ~= 11 then return "one" end
    if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14) then return "few" end
    return "many"
  elseif code == "frFR" or code == "ptBR" then
    return (n == 0 or n == 1) and "one" or "other"
  elseif code == "koKR" or code == "zhTW" or code == "zhCN" then
    return "other"
  end
  return n == 1 and "one" or "other"
end

function Locale.plural(n, key, ...)
  n = tonumber(n) or 0
  local forms = translations[key]
  local text
  if type(forms) == "table" then
    local f = rule(Locale.code, n)
    text = forms[f] or forms.other or forms.many or forms.one
  elseif type(forms) == "string" then
    text = forms
  end
  if not text then
    local en = Locale.ENGLISH_PLURALS[key]
    text = en and en[n == 1 and "one" or "other"] or bare(key)
  end
  if select("#", ...) > 0 then return expand(text, { ... }) end
  return (text:gsub("%%d", (Locale.number(n):gsub("%%", "%%%%")), 1))
end
