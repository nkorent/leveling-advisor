local _, ns = ...

local Export = {}
ns.Export = Export

-- The window's own text is translated; the export string stays raw.
local L, Locale = ns.L, ns.Locale

local FRAME_NAME = "LevelingAdvisorExportFrame"
local TITLE = L["Leveling Advisor: Export"]

local function hint()
  local mac = ns.Util.call(IsMacClient)
  return Locale.format("Press %s to copy, then Escape to close.", mac and "Cmd+C" or "Ctrl+C")
end

------------------------------------------------------------------------
-- JSON (deterministic, pure Lua 5.1)
------------------------------------------------------------------------

local ESCAPES = {
  ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r",
  ["\t"] = "\\t", ["\b"] = "\\b", ["\f"] = "\\f",
}

local function escapeString(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    return ESCAPES[c] or string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function encodeNumber(n)
  if n ~= n or n == math.huge or n == -math.huge then return "null" end
  if n == math.floor(n) and math.abs(n) < 1e15 then return string.format("%d", n) end
  -- Shortest %g form that round-trips (no trailing zeros, e.g. 37.4).
  for digits = 15, 17 do
    local s = string.format("%." .. digits .. "g", n)
    if tonumber(s) == n or digits == 17 then return s end
  end
end

local function isArray(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  if n == 0 then return false end
  for i = 1, n do
    if t[i] == nil then return false end
  end
  return true
end

local encodeValue

local function encodeTable(t, out)
  if isArray(t) then
    out[#out + 1] = "["
    for i = 1, #t do
      if i > 1 then out[#out + 1] = "," end
      encodeValue(t[i], out)
    end
    out[#out + 1] = "]"
    return
  end
  local keys = {}
  for k, v in pairs(t) do
    local tk = type(k)
    if (tk == "string" or tk == "number") and type(v) ~= "nil" and type(v) ~= "function"
       and type(v) ~= "userdata" and type(v) ~= "thread" then
      keys[#keys + 1] = tostring(k)
    end
  end
  table.sort(keys)
  -- map string key back to value (numeric keys stringify uniquely enough here)
  local byStr = {}
  for k, v in pairs(t) do byStr[tostring(k)] = v end
  out[#out + 1] = "{"
  for i, k in ipairs(keys) do
    if i > 1 then out[#out + 1] = "," end
    out[#out + 1] = escapeString(k)
    out[#out + 1] = ":"
    encodeValue(byStr[k], out)
  end
  out[#out + 1] = "}"
end

function encodeValue(v, out)
  local tv = type(v)
  if tv == "table" then encodeTable(v, out)
  elseif tv == "string" then out[#out + 1] = escapeString(v)
  elseif tv == "number" then out[#out + 1] = encodeNumber(v)
  elseif tv == "boolean" then out[#out + 1] = v and "true" or "false"
  else out[#out + 1] = "null" end
end

function Export.toJSON(value)
  local out = {}
  encodeValue(value, out)
  return table.concat(out)
end

------------------------------------------------------------------------
-- Base64 (standard alphabet, arithmetic only)
------------------------------------------------------------------------

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

function Export.base64(s)
  local out = {}
  local len = #s
  for i = 1, len, 3 do
    local a, b, c = s:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = ALPHABET:sub(c1 + 1, c1 + 1) .. ALPHABET:sub(c2 + 1, c2 + 1)
      .. (b and ALPHABET:sub(c3 + 1, c3 + 1) or "=")
      .. (c and ALPHABET:sub(c4 + 1, c4 + 1) or "=")
  end
  return table.concat(out)
end

------------------------------------------------------------------------
-- Payload and encoding
------------------------------------------------------------------------

function Export.payload(store, meta)
  meta = meta or {}
  return {
    v = 1,
    addon = ns.VERSION,
    gameData = meta.gameData,
    built = meta.built,
    recorder = store,
  }
end

function Export.encode(payload, enc)
  local json = Export.toJSON(payload)
  enc = enc or {}
  if enc.compress and enc.base64 then
    local ok, res = pcall(function() return enc.base64(enc.compress(json)) end)
    if ok and type(res) == "string" then return "LA1Z:" .. res end
  end
  return "LA1J:" .. Export.base64(json)
end

function Export.realEnc()
  local enc = {}
  local api = C_EncodingUtil
  if type(api) == "table" then
    if type(api.CompressString) == "function" then
      enc.compress = function(s)
        local method = Enum and Enum.CompressionMethod and Enum.CompressionMethod.Deflate
        return api.CompressString(s, method)
      end
    end
    if type(api.EncodeBase64) == "function" then
      enc.base64 = function(s) return api.EncodeBase64(s) end
    end
  end
  return enc
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------

local call, method = ns.Util.call, ns.Util.method
local frame, editBox

local function build()
  if type(CreateFrame) ~= "function" then return nil end
  local f = call(CreateFrame, "Frame", FRAME_NAME, UIParent, "BasicFrameTemplateWithInset")
    or call(CreateFrame, "Frame", FRAME_NAME, UIParent)
  if not f then return nil end
  method(f, "SetSize", 560, 220)
  method(f, "SetPoint", "CENTER")
  method(f, "SetFrameStrata", "DIALOG")
  method(f, "SetMovable", true)
  method(f, "EnableMouse", true)
  method(f, "RegisterForDrag", "LeftButton")
  method(f, "SetScript", "OnDragStart", function(self) method(self, "StartMoving") end)
  method(f, "SetScript", "OnDragStop", function(self) method(self, "StopMovingOrSizing") end)
  -- the template's close button says what it does (UI/Style.lua has loaded by the time it opens)
  local Style = ns.UI and ns.UI.Style
  call(Style and Style.tooltip, f.CloseButton, L["Close"], L["Closes this window."])

  local title = method(f, "CreateFontString", nil, "OVERLAY", "GameFontNormal")
  if title then
    method(title, "SetPoint", "TOP", 0, -6)
    method(title, "SetText", TITLE)
  end
  local hintText = method(f, "CreateFontString", nil, "OVERLAY", "GameFontHighlightSmall")
  if hintText then
    method(hintText, "SetPoint", "BOTTOM", 0, 12)
    method(hintText, "SetText", hint())
  end

  local scroll = call(CreateFrame, "ScrollFrame", FRAME_NAME .. "Scroll", f, "UIPanelScrollFrameTemplate")
  local box = call(CreateFrame, "EditBox", FRAME_NAME .. "EditBox", scroll or f)
  if not box then return f, nil end
  method(box, "SetMultiLine", true)
  method(box, "SetAutoFocus", false)
  method(box, "SetMaxLetters", 0)
  method(box, "SetFontObject", ChatFontNormal)
  method(box, "SetWidth", 500)
  method(box, "SetScript", "OnEscapePressed", function(self)
    method(self, "ClearFocus")
    method(f, "Hide")
  end)
  if scroll then
    method(scroll, "SetPoint", "TOPLEFT", 12, -32)
    method(scroll, "SetPoint", "BOTTOMRIGHT", -32, 36)
    method(scroll, "SetScrollChild", box)
  else
    method(box, "SetPoint", "TOPLEFT", 12, -32)
    method(box, "SetPoint", "BOTTOMRIGHT", -12, 36)
  end

  if type(UISpecialFrames) == "table" then
    UISpecialFrames[#UISpecialFrames + 1] = FRAME_NAME
  end
  return f, box
end

local inCombat = ns.Util.inCombat

-- /advisor dump (1.9.2): what the advisor decides from, for a bug report: the character's faction,
-- race and class masks, level, place, quest log, finished quests and settings, and where the
-- optimised route stands. No name, realm or account is in it (the snapshot holds none). The
-- string is read back by tools/dump-decode.py and replayed by tools/dump-replay.lua.
-- travel (1.14.2, optional): what the Turn-in route is planned from and what it says now, so a
-- report of a bad route can be planned again: Export.travel's table.
function Export.dumpPayload(state, guided, meta, travel)
  local s = {}
  for k, v in pairs(state) do
    if k ~= "completed" and k ~= "recordedXP" then s[k] = v end
  end
  local done = {}
  for id in pairs(state.completed or {}) do done[#done + 1] = id end
  table.sort(done)
  s.completed = done
  return { v = 1, kind = "dump", addon = ns.VERSION, gameData = meta and meta.gameData, state = s, guided = guided,
    travel = travel }
end

-- What the character knows of travel now, for a dump: { speed, swim, flights = { { nodeID, name,
-- mapID, x, y }, ... } (the known flight points), saved (how many flight points are saved for
-- the character: more than #flights means the client did not place them all), hearth = { name,
-- mapID, x, y } (only while the Hearthstone is ready), bind = the recorded bind spot whether the
-- stone is ready or not, journey = the Turn-in route's steps left ({ kind, mapID, x, y, to,
-- label, quests, seconds }) }. Place names only: no character, realm or account. Every read is
-- fail-soft; nil when nothing could be read.
function Export.travel(db)
  local call = ns.Util.call
  local TM = ns.TravelMemory
  if type(TM) ~= "table" then return nil end
  local out = { speed = call(TM.speed), swim = call(TM.swimSpeed) or nil, flights = {} }
  local flights = call(TM.flights, db)
  for _, f in ipairs(type(flights) == "table" and flights or {}) do
    out.flights[#out.flights + 1] = { nodeID = f.nodeID, name = f.name, mapID = f.mapID, x = f.x, y = f.y }
  end
  local c = ns.chardb
  local saved = 0
  for _, known in pairs(type(c) == "table" and type(c.flights) == "table" and c.flights or {}) do
    if known == true then saved = saved + 1 end
  end
  out.saved = saved
  local h = call(TM.hearth)
  if type(h) == "table" and type(h.point) == "table" then
    out.hearth = { name = h.name, mapID = h.point.mapID, x = h.point.x, y = h.point.y }
  end
  local b = type(c) == "table" and c.bind
  if type(b) == "table" then out.bind = { name = b.name, mapID = b.mapID, x = b.x, y = b.y } end
  local J = ns.UI and ns.UI.Journey
  local left = type(J) == "table" and call(J.steps) or nil
  if type(left) == "table" and left[1] then
    out.journey = {}
    for i, st in ipairs(left) do
      out.journey[i] = { kind = st.kind, mapID = st.mapID, x = st.x, y = st.y, to = st.to, label = st.label,
        quests = st.quests, seconds = st.seconds and math.floor(st.seconds) or nil }
    end
  end
  return out
end

local function show(str)
  if not frame then frame, editBox = build() end
  if not frame then
    ns.Util.say(L["Could not open the export window."])
    return
  end
  if editBox then
    method(editBox, "SetText", str)
  end
  method(frame, "Show")
  if editBox then
    method(editBox, "SetFocus")
    method(editBox, "HighlightText")
  end
end

function Export.dump()
  if inCombat() then
    ns.Util.say(ns.Util.COMBAT_MSG)
    return
  end
  local last = ns.Advisor and ns.Advisor.last
  if not (last and type(last.state) == "table") then
    ns.Util.say(L["Nothing to dump yet."])
    return
  end
  local ok, str = pcall(function()
    return Export.encode(Export.dumpPayload(last.state, ns.chardb and ns.chardb.guided, ns.Data and ns.Data.meta,
      ns.Util.call(Export.travel, ns.Advisor.db)), Export.realEnc())
  end)
  if not ok then
    ns.Util.say(L["Nothing to dump yet."])
    return
  end
  show(str)
end

function Export.run()
  if inCombat() then
    ns.Util.say(ns.Util.COMBAT_MSG)
    return
  end
  local store = ns.db and ns.db.recorder or {}
  local meta = ns.Data and ns.Data.meta or {}
  local str = Export.encode(Export.payload(store, meta), Export.realEnc())
  show(str)
end
