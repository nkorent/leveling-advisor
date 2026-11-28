-- Lists every locale key the addon's code uses (run with luajit from the repo root):
--   luajit tools/locale-keys.lua
-- prints the keys, one per line, sorted and unique; a plural key ends in " [plural]".
--
-- A key is the string-literal argument of
--   L["…"]                    a plain key
--   Locale.format("…", …)     a format key
--   Locale.plural(n, "…")     a plural key (its English forms: Locale.ENGLISH_PLURALS)
-- (or ns.L[…], ns.Locale.…) in LevelingAdvisor/Core, Engine and UI (Core/Locale.lua
-- itself excepted). Dotted L.x access is not part of the convention. A newline in a
-- key prints as \n.
--
-- As a library (spec/addon/locale_keys_spec.lua):
--   local K = loadfile("tools/locale-keys.lua")("--lib")
--   K.FILES(root)        the scanned files, relative to root (e.g. "UI/Model.lua")
--   K.tokenize(src)      Lua 5.1 tokens: { t = "name"|"string"|"number"|"op", v, raw, line }
--   K.scan(src)          { keys = { {key, plural, line, via = "L"|"format"|"plural"} },
--                          dynamic = { {line, what} },
--                          strings = { {value, raw, line, wrapped, call, argi, field,
--                                       prev, after} } }
--     wrapped  the literal is the key of L / Locale.format / Locale.plural
--     call     the innermost enclosing call's function name (string.format, tostring,
--              table.concat and gsub are looked through); for method(obj, "Name", …)
--              and call(obj.Name, …) it is "Name"; nil outside calls
--     argi     the literal's argument position in that call
--     field    the table field or assignment target the literal's expression sets
--              (`label = "…"`, `x.title = "…"`); nil inside a call (see call) and
--              otherwise
--     prev, after  the tokens around the literal
--     dynamic  an L / Locale.format / Locale.plural key that is not a string literal
--   K.keys(root)         unique { key = …, plural = bool } over FILES(root), in the
--                        order of their printed lines (K.line)
local mode = ...

local K = {}

local DIRS = { "Core", "Engine", "UI" }
local SKIP = { ["Core/Locale.lua"] = true }

---------------------------------------------------------------------------
-- Tokenizer (Lua 5.1).
---------------------------------------------------------------------------
local function longBracket(src, i)
  -- at src[i] == "[": returns the level and the index after the opening, or nil
  local eq = src:match("^%[(=*)%[", i)
  if not eq then return nil end
  return #eq, i + #eq + 2
end

function K.tokenize(src)
  local toks, i, n, line = {}, 1, #src, 1
  local function add(t, v, raw, l) toks[#toks + 1] = { t = t, v = v, raw = raw, line = l } end
  while i <= n do
    local c = src:sub(i, i)
    if c == "\n" then
      line = line + 1; i = i + 1
    elseif c:match("%s") then
      i = i + 1
    elseif src:sub(i, i + 1) == "--" then
      local level, after = nil, nil
      if src:sub(i + 2, i + 2) == "[" then level, after = longBracket(src, i + 2) end
      if level then
        local close = "]" .. string.rep("=", level) .. "]"
        local e = src:find(close, after, true) or n
        for _ in src:sub(i, e):gmatch("\n") do line = line + 1 end
        i = e + #close
      else
        local e = src:find("\n", i, true) or n + 1
        i = e
      end
    elseif c == '"' or c == "'" then
      local j, startLine = i + 1, line
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then
          if src:sub(j + 1, j + 1) == "\n" then line = line + 1 end
          j = j + 2
        elseif d == c then
          break
        else
          if d == "\n" then line = line + 1 end
          j = j + 1
        end
      end
      local raw = src:sub(i, j)
      local ok, v = pcall(function() return assert(loadstring("return " .. raw))() end)
      add("string", ok and v or raw:sub(2, -2), raw, startLine)
      i = j + 1
    elseif c == "[" and longBracket(src, i) then
      local level, after = longBracket(src, i)
      local close = "]" .. string.rep("=", level) .. "]"
      local e = src:find(close, after, true) or n
      local body = src:sub(after, e - 1):gsub("^\r?\n", "")
      local startLine = line
      for _ in src:sub(i, e):gmatch("\n") do line = line + 1 end
      add("string", body, src:sub(i, e + #close - 1), startLine)
      i = e + #close
    elseif c:match("[%a_]") then
      local w = src:match("^[%w_]+", i)
      add("name", w, w, line)
      i = i + #w
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local num = src:match("^0[xX]%x+", i) or src:match("^%d*%.?%d*[eE][%+%-]?%d+", i)
        or src:match("^%d*%.?%d*", i)
      add("number", num, num, line)
      i = i + #num
    else
      local op = src:match("^%.%.%.", i) or src:match("^%.%.", i) or src:match("^[=~<>]=", i) or c
      add("op", op, op, line)
      i = i + #op
    end
  end
  return toks
end

---------------------------------------------------------------------------
-- Scanner.
---------------------------------------------------------------------------
-- Calls looked through when naming a literal's call: they only wrap text.
local TRANSPARENT = { format = true, tostring = true, concat = true, gsub = true }
local KEYWORDS = {}
for w in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
  KEYWORDS[w] = true
end
-- Words that continue an expression (or start a function value) rather than a statement.
local EXPR_WORDS = { ["and"] = true, ["or"] = true, ["not"] = true, ["nil"] = true,
  ["true"] = true, ["false"] = true, ["function"] = true }
local CONTINUE = { ["and"] = true, ["or"] = true, ["not"] = true }

local function isName(tok, v) return tok and tok.t == "name" and (v == nil or tok.v == v) end
local function isOp(tok, v) return tok and tok.t == "op" and tok.v == v end

function K.scan(src)
  local toks = K.tokenize(src)
  local out = { keys = {}, dynamic = {}, strings = {} }
  -- open brackets: { open = "(" | "[" | "{", start = token index, name = the called
  -- function's name, locale = "L" | "format" | "plural", args = argument number, key }
  local stack = {}
  local field -- { name, depth }: the expression after `name =` being read

  local function valueEnd(t) return t.t ~= "op" or t.v == ")" or t.v == "]" or t.v == "}" end

  for idx, tok in ipairs(toks) do
    local prev, prev2, prev3 = toks[idx - 1], toks[idx - 2], toks[idx - 3]
    local fr = stack[#stack]
    if field then
      if #stack < field.depth
          or (#stack == field.depth and tok.t == "op" and (tok.v == "," or tok.v == ";"))
          or (tok.t == "name" and KEYWORDS[tok.v] and not EXPR_WORDS[tok.v])
          or (tok.t ~= "op" and not EXPR_WORDS[tok.v] and prev and valueEnd(prev) and not CONTINUE[prev.v]) then
        field = nil
      end
    end

    if tok.t == "op" and (tok.v == "(" or tok.v == "[" or tok.v == "{") then
      local f = { open = tok.v, start = idx, args = 1 }
      if tok.v == "(" and isName(prev) and not KEYWORDS[prev.v] then
        f.name = prev.v
        if isOp(prev2, ".") and isName(prev3, "Locale") and (prev.v == "format" or prev.v == "plural") then
          f.locale = prev.v
        end
      elseif tok.v == "[" and isName(prev, "L")
          and (not (isOp(prev2, ".") or isOp(prev2, ":")) or (isOp(prev2, ".") and isName(prev3, "ns"))) then
        f.locale = "L"
      end
      stack[#stack + 1] = f
    elseif tok.t == "op" and (tok.v == ")" or tok.v == "]" or tok.v == "}") then
      local f = table.remove(stack)
      if f and f.locale and not f.key then
        out.dynamic[#out.dynamic + 1] = { line = toks[f.start].line, what = f.locale }
      end
    elseif tok.t == "op" and tok.v == "," and fr then
      fr.args = fr.args + 1
    elseif tok.t == "op" and tok.v == "=" and isName(prev) then
      -- `name = …`: a table field, or an assignment to name / x.name / local name;
      -- in `a, b = x, y` the values do not say which target they set: no field
      local j = idx - 1
      while isName(toks[j]) and (isOp(toks[j - 1], ".") or isOp(toks[j - 1], ":")) and isName(toks[j - 2]) do
        j = j - 2
      end
      local multi = (not fr or fr.open ~= "{") and isOp(toks[j - 1], ",")
      field = not multi and { name = prev.v, depth = #stack } or nil
    elseif tok.t == "string" then
      local wrapped = false
      if fr and fr.locale and not fr.key then
        -- the key: alone as the first argument (L, format) or the second (plural)
        local after = toks[idx + 1]
        local alone = after and after.t == "op" and (after.v == "," or after.v == ")" or after.v == "]")
        local at = fr.locale == "plural" and (fr.args == 2 and isOp(prev, ","))
          or (fr.locale ~= "plural" and idx - 1 == fr.start)
        if alone and at then
          wrapped = true
          fr.key = true
          out.keys[#out.keys + 1] = { key = tok.v, plural = fr.locale == "plural", line = tok.line, via = fr.locale }
        end
      end
      -- the innermost call that does more than wrap text
      local call, argi
      for s = #stack, 1, -1 do
        local f = stack[s]
        if f.open ~= "(" then break end
        if f.name == "method" or f.name == "call" then
          -- method(obj, "Name", …) / call(obj.Name, obj, …): the call is Name
          local commas, nameTok = 0, nil
          for j = f.start + 1, idx - 1 do
            local tj = toks[j]
            if tj.t == "op" and tj.v == "," then
              commas = commas + 1
              if commas >= (f.name == "method" and 2 or 1) then break end
            elseif f.name == "method" and commas == 1 and tj.t == "string" then
              nameTok = tj
            elseif f.name == "call" and commas == 0 and tj.t == "name" then
              nameTok = tj
            end
          end
          if nameTok then
            call, argi = nameTok.v, f.args - (f.name == "method" and 2 or 1)
          else
            call, argi = f.name, f.args -- the name itself, or no name to read
          end
          break
        elseif f.name and not TRANSPARENT[f.name] then
          call, argi = f.name, f.args
          break
        end
      end
      out.strings[#out.strings + 1] = {
        value = tok.v, raw = tok.raw, line = tok.line, wrapped = wrapped,
        call = call, argi = argi, field = (field and not call) and field.name or nil,
        prev = prev and prev.v, after = toks[idx + 1] and toks[idx + 1].v,
      }
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Files and keys.
---------------------------------------------------------------------------
local function listDir(dir)
  local p = io.popen('ls "' .. dir .. '" 2>/dev/null')
  local out = {}
  if p then
    for f in p:lines() do out[#out + 1] = f end
    p:close()
  end
  table.sort(out)
  return out
end

function K.FILES(root)
  root = root or "."
  local out = {}
  for _, d in ipairs(DIRS) do
    for _, f in ipairs(listDir(root .. "/LevelingAdvisor/" .. d)) do
      local rel = d .. "/" .. f
      if f:match("%.lua$") and not SKIP[rel] then out[#out + 1] = rel end
    end
  end
  return out
end

function K.read(root, rel)
  local f = assert(io.open((root or ".") .. "/LevelingAdvisor/" .. rel, "r"))
  local src = f:read("*a")
  f:close()
  return src
end

function K.keys(root)
  local seen, list = {}, {}
  for _, rel in ipairs(K.FILES(root)) do
    for _, k in ipairs(K.scan(K.read(root, rel)).keys) do
      local id = k.key .. (k.plural and "\0p" or "")
      if not seen[id] then
        seen[id] = true
        list[#list + 1] = { key = k.key, plural = k.plural }
      end
    end
  end
  table.sort(list, function(a, b) return K.line(a) < K.line(b) end)
  return list
end

function K.line(k)
  return (k.key:gsub("\n", "\\n")) .. (k.plural and " [plural]" or "")
end

if mode == "--lib" then return K end

local root = ((arg and arg[0]) or ""):match("^(.*)/tools/[^/]*$") or "."
for _, k in ipairs(K.keys(root)) do io.write(K.line(k), "\n") end
