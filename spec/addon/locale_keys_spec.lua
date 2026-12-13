-- Locale keys: the key extractor (tools/locale-keys.lua), the lint that keeps every
-- user-visible literal of Core/, Engine/ and UI/ inside L / Locale.format /
-- Locale.plural, and the completeness of each LevelingAdvisor/Locales/<code>.lua.
--
-- The extractor is used two ways: as a library (loadfile(...)("--lib"), for the scan
-- data the lint needs) and as the command a translator runs (io.popen, for its output).
local H = require("spec.helpers.engine")
local ui = require("spec.helpers.ui")

local K = assert(loadfile("tools/locale-keys.lua"))("--lib")

---------------------------------------------------------------------------
-- The lint.
---------------------------------------------------------------------------
-- What the lint can see. A literal is text when it is the argument of a text call
-- (SINKS), the value of a text field (FIELDS), a phrase (letters and a space) or a
-- capitalised word ("Settings") outside any call. It cannot see a lone lower-case word
-- ("objectives") or a capitalised word passed to a call it does not list, when that
-- word is returned, kept in a local or set into a field not in FIELDS: those are
-- found by reading the code (the sweep did) and by the specs of what they show.
--
-- Calls whose string arguments are shown to the player.
local SINKS = {
  SetText = true, SetFormattedText = true, AddLine = true, AddDoubleLine = true,
  say = true, print = true, AddMessage = true, SetTitle = true,
  CreateButton = true, CreateTitle = true, -- MenuUtil's root:CreateButton / CreateTitle
  heading = true, button = true, -- Style.heading(parent, label), Style.button(parent, label)
  tooltip = true, -- Style.tooltip(owner, title, text)
}
-- Fields (in model tables, StaticPopup dialogs and assignments) that hold shown text.
local FIELDS = {
  label = true, title = true, text = true, reason = true, sub = true, caption = true,
  header = true, progress = true, tooltip = true, button1 = true, button2 = true,
}

-- The literals the lint lets through, one entry each: { file ("*": any), the
-- literal's value (or a Lua pattern with pattern = true), reason }. Atlas, texture,
-- template, font, frame and event names never reach the lint (no words, no text
-- call), nor does lone punctuation such as "·", "—", "-", "+" or "?" (no letter).
local ALLOW = {
  { "*", "Leveling Advisor", "the addon's name" },
  { "Core/Util.lua", "|cffffd100Leveling Advisor:|r ", "the chat prefix: the addon's name" },
  { "*", "^/advisor[%w %[%]<>|]*$", "slash command words stay English", pattern = true },
  -- the Shift+click macro: game commands
  { "UI/Mark.lua", "/cleartarget\n/targetexact ", "macro commands" },
  { "UI/Mark.lua", "\n/click [exists,nodead] ", "macro commands" },
  { "UI/Mark.lua", "\n/tm [exists,nodead] !", "macro commands" },
  { "UI/Mark.lua", "\n/targetlasttarget [noexists][dead]", "macro commands" },
  -- /advisor debug lines stay English for bug reports
  { "Core/Slash.lua", "quests=%d, last compute=%s ms, computes=%d (all calls; %d with nothing changed, %d on the last recommendation), scheduler runs=%d (timer-driven), level=%s, mapID=%s, log=%d, grey=%s", "/advisor debug line" },
  { "Core/Slash.lua", "last link: ", "/advisor debug line" },
  { "UI/Guide.lua", "guide: %s, %s, target %s, waypoint %s%s%s", "/advisor debug line" },
  { "UI/Guide.lua", "paused (", "/advisor debug line" },
  { "UI/Guide.lua", "you are tracking a quest", "/advisor debug line (the chat line wraps its own copy)" },
  { "UI/Guide.lua", "not paused", "/advisor debug line" },
  { "UI/Guide.lua", ", waiting for the end of combat", "/advisor debug line" },
  { "UI/Guide.lua", ", the last waypoint did not take", "/advisor debug line" },
  { "UI/MapPins.lua", "map pins: no world map", "/advisor debug line" },
  { "UI/MapPins.lua", "map pins: n/a", "/advisor debug line" },
  { "UI/MapPins.lua", " (hidden ", "/advisor debug line" },
  { "UI/MapPins.lua", "not ours", "/advisor debug line" },
  { "UI/MapPins.lua", "map pins: ", "/advisor debug line" },
  { "UI/MapPins.lua", "; waypoint: ", "/advisor debug line" },
  { "UI/MapPins.lua", "revive: %s, corpse %s, tracking %s", "/advisor debug line" },
  { "UI/Mark.lua", "mark: button %s, marker %d, covers %d shown", "/advisor debug line" },
  { "UI/Section.lua", "section: unavailable", "/advisor debug line" },
  { "UI/Section.lua", "section: %s, lines %d, covers %d, spot %s, look %s", "/advisor debug line" },
  { "UI/Compass.lua", "compass: unavailable", "/advisor debug line" },
  { "UI/Compass.lua", "compass: %s, target %s, continent %s, distance %s, arrow %s, spot %s, look %s", "/advisor debug line" },
  { "Core/Way.lua", "way: %s (%s), target %s on %s, player on %s, points %d from %d, passes %d, nodes %d, expanded %d, retried %s, length %.0f yd, cost %.0f, search %.1f ms in %d slices (longest %.1f ms)", "/advisor debug line" },
  -- /advisor tab: the tab's anchor diagnostics (frame names and positions), English
  -- like /advisor debug
  { "UI/QuestLogTab.lua", "unnamed ", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "below side tab ", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "native slot", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "close button", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "copied-from ", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "R ", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", " T ", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", "anchor %s; look %s; side tabs %s; tab offset %s,%s; tab %s; close button %s;", "/advisor tab diagnostics" },
  { "UI/QuestLogTab.lua", " border %s; WorldMapFrame %s; QuestMapFrame %s", "/advisor tab diagnostics" },
  -- code, never shown
  { "Core/Slash.lua", "Guide", "a module name (ns.UI.Guide)" },
  { "Core/Slash.lua", "Mark", "a module name (ns.UI.Mark)" },
  { "Core/Slash.lua", "Section", "a module name (ns.UI.Section)" },
  { "Core/Slash.lua", "Compass", "a module name (ns.UI.Compass)" },
  { "Core/Slash.lua", "Way", "a module name (ns.Way)" },
  { "UI/QuestLogTab.lua", "Logo", "a texture file name" },
  { "Engine/Unlock.lua", "stub", "an Unlock reason code" },
  { "Engine/ZoneScore.lua", "^walk (%a+)$", "reads the pipeline's walk link label (English data)" },
  { "Engine/ZoneScore.lua", " to ", "rebuilds the pipeline's transport label to compare (English data)" },
  { "UI/QuestInfo.lua", " slain", "matched against the client's objective text" },
  -- the zone prompt's demo (1.2.0): the client's own name of map 1444, this only without one
  { "UI/ZonePrompt.lua", "Feralas", "the tour's sample zone, a game name the client gives" },
}

-- Letters left once format conversions, colour codes, textures and escapes are gone.
local function prose(s)
  s = s:gsub("%%%%", ""):gsub("%%%d*%$?[%-%+ #0]*%d*%.?%d*[%a]", "")
    :gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    :gsub("|n", " ")
  return s
end

local function hasLetter(s) return prose(s):find("%a") ~= nil end
local function hasWords(s)
  local p = prose(s)
  return p:find("%a") ~= nil and p:find("%s") ~= nil
end

-- Why a literal is user-visible text, or nil.
local function rule(s)
  if s.wrapped or not hasLetter(s.value) then return nil end
  -- comparisons and table-index keys are code, not text
  if s.prev == "==" or s.prev == "~=" or s.after == "==" or s.after == "~=" then return nil end
  if s.prev == "[" and s.after == "]" then return nil end
  if s.call and SINKS[s.call] then return "shown by " .. s.call end
  if s.field and FIELDS[s.field] then return "the " .. s.field .. " field" end
  if hasWords(s.value) then return "a phrase" end
  if not s.call and s.value:match("^%u%l+$") then return "a capitalised word" end
  return nil
end

-- The allowlist entry that lets literal s of file rel through, or nil.
local function allowed(rel, s)
  for _, a in ipairs(ALLOW) do
    if a[1] == "*" or a[1] == rel then
      if a.pattern then
        if s.value:find(a[2]) then return a end
      elseif s.value == a[2] then
        return a
      end
    end
  end
  return nil
end

-- Keys glued together with `..`. A translator cannot reorder the pieces of one sentence
-- made of two keys (L["Kill"] .. " " .. L["them all"]) or of a key and a word
-- (L["quest"] .. "s"). Two keys may join through a separator with no letter (" · ",
-- " — ", ", "): those are separate phrases. Returns { {line, why} } for src.
local function gluedKeys(src)
  local toks = K.tokenize(src)
  local function isName(t, v) return t and t.t == "name" and (v == nil or t.v == v) end
  local function isOp(t, v) return t and t.t == "op" and t.v == v end
  -- every L[…] / ns.L[…] / Locale.format(…) / Locale.plural(…) (ns.Locale too): its first
  -- and last token
  local starts, ends = {}, {}
  local function close(open)
    local depth = 0
    for j = open, #toks do
      local t = toks[j]
      if t.t == "op" and (t.v == "(" or t.v == "[" or t.v == "{") then depth = depth + 1
      elseif t.t == "op" and (t.v == ")" or t.v == "]" or t.v == "}") then
        depth = depth - 1
        if depth == 0 then return j end
      end
    end
  end
  for i, t in ipairs(toks) do
    local open
    if isName(t, "L") and isOp(toks[i + 1], "[") then open = i + 1
    elseif isName(t, "Locale") and isOp(toks[i + 1], ".") and (isName(toks[i + 2], "format") or isName(toks[i + 2], "plural"))
        and isOp(toks[i + 3], "(") then open = i + 3 end
    local qualified = isOp(toks[i - 1], ".") or isOp(toks[i - 1], ":")
    if open and (not qualified or (isOp(toks[i - 1], ".") and isName(toks[i - 2], "ns"))) then
      local first = qualified and i - 2 or i
      local last = close(open)
      if last then starts[first], ends[last] = true, true end
    end
  end
  local function word(t) return t and t.t == "string" and hasLetter(t.v) end
  local function spaces(t) return t and t.t == "string" and t.v:match("^%s*$") ~= nil end
  local out = {}
  for j, t in ipairs(toks) do
    if isOp(t, "..") then
      local leftKey, rightKey = ends[j - 1], starts[j + 1]
      local why
      if leftKey and rightKey then
        why = "two keys glued"
      elseif leftKey and spaces(toks[j + 1]) and isOp(toks[j + 2], "..") and starts[j + 3] then
        why = "two keys glued by spaces"
      elseif (leftKey and word(toks[j + 1])) or (rightKey and word(toks[j - 1])) then
        why = "a key glued to a word"
      end
      if why then out[#out + 1] = { line = t.line, why = why } end
    end
  end
  return out
end

describe("Locale keys", function()
  it("no keys glued together with ..", function()
    local hits = {}
    for _, rel in ipairs(K.FILES(".")) do
      for _, g in ipairs(gluedKeys(K.read(".", rel))) do
        hits[#hits + 1] = string.format("%s:%d  %s", rel, g.line, g.why)
      end
    end
    assert(#hits == 0, #hits .. " glued key(s) (use one key with %s):\n" .. table.concat(hits, "\n"))
  end)

  it("the glue lint sees keys joined directly, by spaces or to a word; not through a separator", function()
    local src = table.concat({
      'local a = L["Kill"] .. L["them all"]',
      'local b = L["Kill"] .. " " .. ns.L["them all"]',
      'local c = Locale.format("Talk to %s", n) .. "s"',
      'local d = "Hello " .. ns.Locale.plural(n, "%d quests")',
      'local e = L["A"] .. " · " .. L["B"]',
      'local f = x .. " " .. L["(soon)"]',
      'local g = Locale.plural(n, "%d quests") .. ", " .. Locale.format("~%s XP", x)',
      'local h = L["A"] .. (y and (" — " .. y) or "")',
      'local i = "|cff00ff00" .. L["Done"] .. "|r"',
      'local j = obj.L["x"] .. "word"',
    }, "\n")
    assert.same({
      { line = 1, why = "two keys glued" },
      { line = 2, why = "two keys glued by spaces" },
      { line = 3, why = "a key glued to a word" },
      { line = 4, why = "a key glued to a word" },
    }, gluedKeys(src))
  end)

  it("no user-visible literal outside the locale helpers", function()
    local used, hits = {}, {}
    for _, rel in ipairs(K.FILES(".")) do
      local scan = K.scan(K.read(".", rel))
      for _, s in ipairs(scan.strings) do
        local why = rule(s)
        local a = why and allowed(rel, s)
        if a then
          used[a] = true
        elseif why then
          hits[#hits + 1] = string.format("%s:%d  %s  (%s)", rel, s.line, s.raw, why)
        end
      end
      for _, d in ipairs(scan.dynamic) do
        hits[#hits + 1] = string.format("%s:%d  a %s key that is not a string literal", rel, d.line,
          d.what == "L" and "L[...]" or ("Locale." .. d.what))
      end
      -- a key fits its helper: L shows it as it is, format fills it, plural fills its %d
      for _, k in ipairs(scan.keys) do
        local conv = k.key:gsub("%%%%", ""):find("%%") ~= nil
        local problem = (k.via == "L" and conv and "an L key with a conversion (use Locale.format)")
          or (k.via == "format" and not conv and "a Locale.format key without a conversion (use L)")
          or (k.via == "plural" and not k.key:find("%%d") and "a plural key without %d")
        if problem then hits[#hits + 1] = string.format("%s:%d  %s: %q", rel, k.line, problem, k.key) end
      end
    end
    local stale = {}
    for _, a in ipairs(ALLOW) do
      if not used[a] then stale[#stale + 1] = a[1] .. "  " .. string.format("%q", a[2]) end
    end
    assert(#hits == 0, #hits .. " literal(s) to wrap in L / Locale.format / Locale.plural:\n"
      .. table.concat(hits, "\n"))
    assert(#stale == 0, "allowlist entries that match nothing:\n" .. table.concat(stale, "\n"))
  end)

  it("the lint sees the text sinks, fields, phrases and dynamic keys", function()
    local src = table.concat({
      'fs:SetText("Hello")',
      'method(tip, "AddLine", "Hi there", 1, 1, 1)',
      'local m = { label = "Elite", atlas = "UI-Frame" }',
      'local s = "pick up" .. x',
      'say(L["Fine"])',
      'say(Locale.format("Talk to %s", n))',
      'say(Locale.plural(n, "%d quests"))',
      'say(L[key])',
      'if kind == "pick up" then end',
      'fs:SetText("·")',
      'say(ns.L["Also"])',
      'method(root, "CreateButton", "Settings")',
      'root:CreateTitle("Options")',
      'DEFAULT_CHAT_FRAME:AddMessage("Done")',
      'local t = { { "Dungeon", 1, 1, 1 } }',
      'local f = CreateFrame("Frame")',
    }, "\n")
    local seen = {}
    local scan = K.scan(src)
    for _, s in ipairs(scan.strings) do
      local why = rule(s)
      if why then seen[#seen + 1] = s.value .. " / " .. why end
    end
    assert.same({
      "Hello / shown by SetText",
      "Hi there / shown by AddLine",
      "Elite / the label field",
      "pick up / a phrase",
      "Settings / shown by CreateButton",
      "Options / shown by CreateTitle",
      "Done / shown by AddMessage",
      "Dungeon / a capitalised word",
    }, seen)
    assert.same({ { line = 8, what = "L" } }, scan.dynamic)
    assert.same({
      { key = "Fine", plural = false, line = 5, via = "L" },
      { key = "Talk to %s", plural = false, line = 6, via = "format" },
      { key = "%d quests", plural = true, line = 7, via = "plural" },
      { key = "Also", plural = false, line = 11, via = "L" },
    }, scan.keys)
  end)

  it("the extractor lists the keys", function()
    local p = assert(io.popen("luajit tools/locale-keys.lua 2>&1"))
    local lines = {}
    for line in p:lines() do lines[#lines + 1] = line end
    p:close()
    local set = {}
    for _, l in ipairs(lines) do set[l] = true end
    for _, want in ipairs({ "Talk to %s", "Ready to Turn In", "%d quests [plural]" }) do
      assert(set[want], "missing key: " .. want)
    end
    -- sorted and unique, and the same as the library's list
    local lib = {}
    for i, k in ipairs(K.keys(".")) do lib[i] = K.line(k) end
    assert.same(lib, lines)
    for i = 2, #lines do assert(lines[i - 1] < lines[i], "not sorted/unique at " .. lines[i]) end
  end)

  it("every plural key has its English forms, and every English form is used", function()
    local ns = H.load()
    local EN = ns.Locale.ENGLISH_PLURALS
    local plural, plain = {}, {}
    for _, k in ipairs(K.keys(".")) do
      if k.plural then plural[k.key] = true else plain[k.key] = true end
    end
    for key in pairs(plural) do
      assert(not plain[key], "used both as a plural and a plain key: " .. key)
      local en = EN[key]
      assert(type(en) == "table", "no ENGLISH_PLURALS entry: " .. key)
      assert.equals(key, en.other)
      assert(type(en.one) == "string" and en.one ~= "", "no English singular: " .. key)
    end
    for key in pairs(EN) do assert(plural[key], "ENGLISH_PLURALS entry not used: " .. key) end
  end)
end)

---------------------------------------------------------------------------
-- Completeness of the translations.
---------------------------------------------------------------------------
-- The conversions of a format string: { {pos = n|nil, spec = "s" | "d" | ".1f" …} }.
-- A conversion is s, d, i, f, g or x (Locale.format's set) with an optional width and
-- precision; no flags ("% f", "%-5s"): a % before anything else is a stray one.
local function conversions(s)
  local out, i = {}, 1
  while true do
    local at = s:find("%", i, true)
    if not at then break end
    if s:sub(at + 1, at + 1) == "%" then
      i = at + 2
    else
      local pos, spec = s:match("^%%(%d+)%$(%d*%.?%d*[sdifgx])", at)
      if not pos then spec = s:match("^%%(%d*%.?%d*[sdifgx])", at) end
      if not spec then return nil, "a stray % at " .. at end
      out[#out + 1] = { pos = tonumber(pos), spec = spec }
      i = at + 1 + (pos and #pos + 1 or 0) + #spec
    end
  end
  return out
end

-- Nil when text has the key's conversions: the same in order, or every one once
-- with positional %N$ (all positional, then).
local function placeholderProblem(key, text, allowPositional)
  local want = assert(conversions(key))
  local got, err = conversions(text)
  if not got then return err end
  if #got ~= #want then return #got .. " conversions, the key has " .. #want end
  local positional = 0
  for _, c in ipairs(got) do if c.pos then positional = positional + 1 end end
  if positional == 0 then
    for i, c in ipairs(got) do
      if c.spec ~= want[i].spec then return "conversion " .. i .. " is %" .. c.spec .. ", the key has %" .. want[i].spec end
    end
    return nil
  end
  if not allowPositional then return "positional conversions are not filled here" end
  if positional ~= #got then return "positional and plain conversions mixed" end
  local seen = {}
  for _, c in ipairs(got) do
    local w = want[c.pos]
    if not w then return "%" .. c.pos .. "$ is beyond the key's " .. #want .. " arguments" end
    if seen[c.pos] then return "%" .. c.pos .. "$ used twice" end
    seen[c.pos] = true
    if w.spec ~= c.spec then return "%" .. c.pos .. "$" .. c.spec .. ", the key has %" .. w.spec end
  end
  return nil
end

-- The plural forms a code uses, read off Locale.plural itself.
local function formsOf(code)
  local ns = H.load()
  ns.Locale._use(code)
  ns.Locale.register(code, { ["%d probe"] = { one = "one", few = "few", many = "many", other = "other" } })
  local forms = {}
  for n = 0, 200 do forms[ns.Locale.plural(n, "%d probe")] = true end
  return forms
end

local function localeFiles()
  local out = {}
  local p = io.popen('ls LevelingAdvisor/Locales/*.lua 2>/dev/null')
  if p then
    for f in p:lines() do out[#out + 1] = f end
    p:close()
  end
  table.sort(out)
  return out
end

-- The table a locale file registers when its code is active.
local function loadLocale(path, code)
  local ns = H.load()
  ns.Locale._use(code)
  local got
  local register = ns.Locale.register
  ns.Locale.register = function(c, t)
    if c == code then got = t end
    return register(c, t)
  end
  assert(loadfile(path))("LevelingAdvisor", ns)
  return got
end

describe("Locale files", function()
  it("plural forms per language (read off Locale.plural)", function()
    assert.same({ one = true, other = true }, formsOf("enUS"))
    assert.same({ one = true, few = true, many = true }, formsOf("ruRU"))
    assert.same({ other = true }, formsOf("zhCN"))
  end)

  it("placeholder check", function()
    assert.is_nil(placeholderProblem("%s of %d", "%s von %d"))
    assert.is_nil(placeholderProblem("%s of %d", "%2$d von %1$s", true))
    assert.is_not_nil(placeholderProblem("%s of %d", "%d von %s"))
    assert.is_not_nil(placeholderProblem("%s of %d", "%2$d von %1$s", false))
    assert.is_not_nil(placeholderProblem("%s of %d", "%1$s von %1$s", true))
    assert.is_not_nil(placeholderProblem("%s of %d", "%s von", true))
    assert.is_nil(placeholderProblem("%.1f yd", "%1$.1f m", true))
    assert.is_nil(placeholderProblem("100%% %s", "%s zu 100%%"))
  end)

  it("rejects a % that is not a valid conversion (a planted stray %)", function()
    assert.is_not_nil(placeholderProblem("%s done", "%s 100% fertig"))
    assert.is_not_nil(placeholderProblem("%s done", "%s fertig %"))
    assert.is_not_nil(placeholderProblem("%s done", "%s 50%x"))
    assert.is_not_nil(placeholderProblem("%s done", "%s %"))
    assert.is_nil(placeholderProblem("%s done", "%s 100%% fertig"))
    local _, why = conversions("a 5% b")
    assert.matches("stray", why)
    -- no flags before a conversion: "5% faster" is not a % f
    for _, s in ipairs({ "a % f b", "a %-5s b", "a %+d b", "a %#x b", "a %q b" }) do
      local _, flagged = conversions(s)
      assert.matches("stray", flagged, s)
    end
    assert.is_not_nil(placeholderProblem("%s done", "%s % fertig"))
  end)

  it("conversions: s, d, i, f, g and x, positional or not, with width and precision", function()
    assert.same({ { spec = "s" }, { spec = "i" }, { spec = ".1f" }, { spec = "g" }, { spec = "x" }, { spec = "5d" } },
      conversions("%s %i %.1f %g %x %5d"))
    assert.same({ { pos = 2, spec = "i" }, { pos = 1, spec = ".2f" } }, conversions("%2$i %1$.2f"))
    assert.is_nil(placeholderProblem("%s: %i", "%2$i: %1$s", true))
  end)

  it("every locale file has every key and only those", function()
    local keys = K.keys(".")
    for _, path in ipairs(localeFiles()) do
      local code = path:match("([^/]+)%.lua$")
      local t = loadLocale(path, code)
      assert(type(t) == "table", path .. " registers no table for " .. code)
      local forms = formsOf(code)
      local problems, want = {}, {}
      for _, k in ipairs(keys) do
        want[k.key] = k
        local v = t[k.key]
        if v == nil then
          problems[#problems + 1] = "missing: " .. K.line(k)
        elseif k.plural then
          -- a plural key with more than its count is formatted (positional allowed)
          local formatted = #assert(conversions(k.key)) > 1
          if type(v) ~= "table" then
            problems[#problems + 1] = "not a plural table: " .. k.key
          else
            for f in pairs(forms) do
              if v[f] == nil then problems[#problems + 1] = "plural form " .. f .. " missing: " .. k.key end
            end
            for f, text in pairs(v) do
              if not forms[f] then
                problems[#problems + 1] = "plural form " .. tostring(f) .. " not used by " .. code .. ": " .. k.key
              elseif type(text) ~= "string" or text == "" then
                problems[#problems + 1] = "empty plural form " .. f .. ": " .. k.key
              else
                local why = placeholderProblem(k.key, text, formatted)
                if why then problems[#problems + 1] = why .. ": " .. k.key .. " [" .. f .. "]" end
              end
            end
          end
        elseif type(v) ~= "string" or v == "" then
          problems[#problems + 1] = "empty or not a string: " .. k.key
        else
          local why = placeholderProblem(k.key, v, true)
          if why then problems[#problems + 1] = why .. ": " .. k.key end
        end
      end
      for key in pairs(t) do
        if not want[key] then problems[#problems + 1] = "not a key: " .. tostring(key) end
      end
      table.sort(problems)
      assert(#problems == 0, path .. ":\n" .. table.concat(problems, "\n"))
    end
  end)

  -- Lines a player must tell apart read differently in every language (final review A1 M3:
  -- German said "Abgabereise beendet." for both).
  it("keeps a stopped turn-in route apart from a finished one", function()
    for _, path in ipairs(localeFiles()) do
      local t = loadLocale(path, path:match("([^/]+)%.lua$"))
      assert.are_not.equal(t["Turn-in route stopped."], t["Turn-in route done."], path)
    end
  end)
end)

---------------------------------------------------------------------------
-- Counts in Russian (Review Focus 3): every call site that shows a count goes
-- through Locale.plural with the count itself.
---------------------------------------------------------------------------
describe("Counts in Russian", function()
  local ns
  local WANT = { [1] = "one", [2] = "few", [5] = "many", [11] = "many", [21] = "one", [22] = "few" }
  -- the Russian form of any count (the task box's n + 3)
  local function russian(n)
    local m10, m100 = n % 10, n % 100
    if m10 == 1 and m100 ~= 11 then return "one" end
    if m10 >= 2 and m10 <= 4 and (m100 < 12 or m100 > 14) then return "few" end
    return "many"
  end

  -- marker forms: "%d quests" reads "<n> quests:few" for a few-form count
  local function forms(key)
    local t = {}
    for _, f in ipairs({ "one", "few", "many" }) do t[f] = key .. ":" .. f end
    return t
  end

  before_each(function()
    ns = ui.load({ noData = true })
    ns.Locale._use("ruRU")
    local t = {}
    for _, key in ipairs({ "%d quests", "%d quests for you", "%d chains", "%d quests left", "+%d more",
      "Best at %d — %d quests to do", "Catch up — %d quests you skipped at your level",
      '%d quests for "%s"', "+%d points in %s" }) do
      t[key] = forms(key)
    end
    ns.Locale.register("ruRU", t)
  end)

  -- a fake DB: every quest given by NPC 7 ("Bob") in zone 1 ("Z")
  local db = {
    quest = function(_, id) return { id = id, name = "Q" .. id, giver = { kind = 1, id = 7, mapID = 1, x = 5, y = 5 } } end,
    npc = function() return { "Bob" } end,
    zone = function() return { name = "Z" } end,
  }
  local state = { completed = {}, log = {}, level = 20 }

  for n, form in pairs(WANT) do
    local function p(key) return (key:gsub("%%d", n)) .. ":" .. form end

    it("n = " .. n .. " takes the " .. form .. " form", function()
      -- the zone card's stats, and the zone reason
      local left = ns.UI.Model.left({ zones = { { mapID = 1, name = "Z", minLevel = 1, maxLevel = 2,
        questCount = n, xp = 0, chains = n, reason = "" } } }, {}, nil, {})
      assert.equals(p("%d quests for you") .. " · ~0 XP · " .. p("%d chains"), left.zones[1].stats)
      assert.equals(p("Catch up — %d quests you skipped at your level"),
        ns.ZoneScore.reasonFor(db, {}, 1, false, n, n))
      -- the dungeon reason: one plural key, the level and the quests to do in it
      assert.equals(("Best at 20 — %d quests to do:" .. form):format(n), ns.Dungeons.reasonFor(20, n))
      -- the search summary (a plural key with the query in it)
      assert.equals(n .. ' quests for "wolf":' .. form, ns.UI.Search.summary("wolf", n, n))
      -- the route header: quests left (in the log, objectives open)
      local actions, log = {}, {}
      for i = 1, n do
        actions[i] = { 100 + i, "objective" }
        log[100 + i] = { complete = false }
      end
      local route = ns.UI.Model.route({ mapID = 1, steps = { { mapID = 1, x = 5, y = 5, actions = actions } } },
        { completed = {}, log = log, level = 20 }, db)
      assert.equals("Z · " .. p("%d quests left"), route.header)
      -- the task box: n + 3 quests at one giver, all listed (fix 092)
      local task = { actions = {} }
      for i = 1, n + 3 do task.actions[i] = { 200 + i, "pickup" } end
      local m = ns.UI.TaskBox.model(task, db, state)
      local total = n + 3
      assert.equals(total .. " quests:" .. russian(total), m.title)
      local names = {}
      for i = 1, total do names[i] = "Q" .. (200 + i) end
      assert.equals("Pick up " .. table.concat(names, ", ") .. " from Bob", m.lines[1].text)
    end)
  end
end)

---------------------------------------------------------------------------
-- Zone reasons name a link with whole keys (the zone name in its slot).
---------------------------------------------------------------------------
describe("Zone reasons", function()
  it("read the pipeline's link labels as whole keys; other labels stay as they are", function()
    local ns = H.load()
    local zones = {
      [1] = { name = "Here", links = {
        { to = 2, kind = "walk", label = "walk south" },
        { to = 3, kind = "boat", label = "boat to Wetlands" },
        { to = 4, kind = "zeppelin", label = "zeppelin (Horde)" },
        { to = 5, kind = "walk", label = "walk the long way" },
      } },
      [2] = { name = "South" }, [3] = { name = "Wetlands" }, [4] = { name = "Durotar" }, [5] = { name = "Far" },
    }
    local db = { zone = function(_, id) return zones[id] end }
    local state = { mapID = 1, faction = "Alliance" }
    local R = ns.ZoneScore.reasonFor
    assert.equals("Next zone — walk south", R(db, state, 2, false, 0, 1))
    assert.equals("Alternative — boat to Wetlands", R(db, state, 3, false, 0, 1))
    assert.equals("Alternative — zeppelin (Horde)", R(db, state, 4, false, 0, 1))
    assert.equals("Next zone — walk the long way", R(db, state, 5, false, 0, 1))
    ns.Locale._use("deDE")
    ns.Locale.register("deDE", { ["Alternative — boat to %s"] = "Alternative — mit dem Schiff nach %s" })
    assert.equals("Alternative — mit dem Schiff nach Wetlands", R(db, state, 3, false, 0, 1))
  end)
end)

---------------------------------------------------------------------------
-- The language gate: every supported table code except enUS has its file.
---------------------------------------------------------------------------
describe("Supported languages", function()
  for _, code in ipairs({ "deDE", "frFR", "es", "ptBR", "ruRU", "koKR", "zhTW", "zhCN" }) do
    it(code .. " has a locale file", function()
      local f = io.open("LevelingAdvisor/Locales/" .. code .. ".lua", "r")
      assert.is_truthy(f)
      if f then f:close() end
    end)
  end
end)
