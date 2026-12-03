local addonName, ns = ...

-- World-map pins for the recommended quests. Two parts:
--   * MapPins.build: a pure model, rec -> pins for one zone map;
--   * the rendering glue: a MapCanvasDataProviderMixin provider and a pin
--     template (MapPins.xml), modelled on the test pins that were visible on
--     WoW: Forever 1.60.1.
-- Every WoW global is fail-soft: a missing API skips the feature, never errors.
local MapPins = {}
ns.MapPins = MapPins

local call, method = ns.Util.call, ns.Util.method
local readable, readableNumber = ns.Util.readable, ns.Util.readableNumber
local gameName = ns.Util.name -- the client's names (UI/Names.lua), else the data's
local L, Locale = ns.L, ns.Locale

local TEMPLATE = "LevelingAdvisorMapPinTemplate"
-- The pins' frame-level type: the first of these the map's pin frame-level manager has. The
-- world map stacks its types in the order it adds them (Blizzard_WorldMap.lua:259-303); the
-- first is the top of its pins (quests, quest offers, POIs, world quests, the super-tracked
-- quest) and the last type under its own marks (battlefield flags, the waypoint, the player
-- arrow), and only PvP vehicles use it. The others are fallbacks, down to the type of 0.7.0.
local LEVEL_TYPES = {
  "PIN_FRAME_LEVEL_VEHICLE_BELOW_GROUP_MEMBER",
  "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST",
  "PIN_FRAME_LEVEL_ACTIVE_QUEST",
  "PIN_FRAME_LEVEL_AREA_POI",
}
local MERGE_DISTANCE = 0.5 -- map units (0-100)

-- never "later": its quests are too high for now
local PICKUP_SECTIONS = { here = true, class = true, chains = true, next = true }
local TURNIN_SECTION = "turnin"

-- The pin is a small gold-rimmed shield (own texture, Media/PinShield.tga,
-- made by tools/make-textures.py) with the quest glyph (! pick up, ? turn
-- in) on top. If the client cannot load the texture, a medallion of stacked
-- discs (shadow, gold rim, dark inner) is drawn instead.
local PIN_W, PIN_H = 16, 18
local MEDIA = "Interface\\AddOns\\" .. tostring(addonName) .. "\\Media\\"
local SHIELD_TEX, GLOW_TEX = MEDIA .. "PinShield", MEDIA .. "PinShieldGlow"
local GLOW_W, GLOW_H = 26, 29
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local HOVER_SCALE = 1.35
local REST_ALPHA, HOVER_ALPHA = 0.86, 1.0
local GLOW = { size = 22, color = { 1.0, 0.82, 0.0, 0.25 } }
local LAYERS = {
  { size = 16, color = { 0, 0, 0, 0.55 } }, -- shadow
  { size = 14, color = { 1.0, 0.82, 0.0, 1 } }, -- rim
  { size = 11, color = { 0.10, 0.07, 0.03, 0.95 } }, -- inner
}
local GLYPH_SIZE = 9
local GLYPH_DY = 1 -- the shield's point is at the bottom: glyph sits a bit high
local ATLAS = { pickup = "QuestNormal", turnin = "QuestTurnin" }
local FALLBACK = {
  pickup = "Interface\\GossipFrame\\AvailableQuestIcon",
  turnin = "Interface\\GossipFrame\\ActiveQuestIcon",
}

local GREY_TEXT = { 0.62, 0.62, 0.62 }
local LIGHT_TEXT = { 0.8, 0.8, 0.8 }

---------------------------------------------------------------------------
-- Pure model.
---------------------------------------------------------------------------
-- Who is at a place by the data's name (Util.placeName with the data's names): the pins
-- carry the data's names, the tooltip shows the client's.
local function giverName(db, place)
  return ns.Util.placeName(db, place, ns.Util.dataName)
end

-- The NPC's ID when an NPC is at the place: the tooltip shows its name in the
-- client's language.
local function giverID(place)
  return place and place.kind == 1 and place.id or nil
end

-- kind: "pickup" or "turnin", what the player does with the quest at this pin. The
-- names are the data's; the tooltip shows the client's (quest id, giverID).
local function questEntry(db, row, section, place, kind)
  return {
    id = row.questID, name = row.name, level = row.level, color = row.color,
    section = section.title, sectionKey = section.key, xp = row.xp, kind = kind,
    giverName = giverName(db, place), giverID = giverID(place),
  }
end

-- Who is at a place: { kind = 1 (NPC) | 2 (object), id, name } (the name may be nil).
-- Nav names the focus pin's place with it.
local function whoAt(db, place)
  return { kind = place.kind, id = place.id, name = giverName(db, place) }
end
MapPins.whoAt = whoAt

local function findPin(pins, place)
  for _, p in ipairs(pins) do
    if p.mapID == place.mapID and math.abs(p.x - place.x) <= MERGE_DISTANCE
        and math.abs(p.y - place.y) <= MERGE_DISTANCE then
      return p
    end
  end
  return nil
end

-- who: whoAt(place), or nil when no one is named (a focus pin Nav gave no who). A pin
-- names who is at its place; one that merges the places of two givers names no one
-- (pin.who nil).
local function addQuest(pins, kind, place, quest, who)
  local pin = findPin(pins, place)
  if not pin then
    pin = { mapID = place.mapID, x = place.x, y = place.y, kind = kind, quests = {}, who = who }
    pins[#pins + 1] = pin
  elseif pin.who and who and (pin.who.kind ~= who.kind or pin.who.id ~= who.id) then
    pin.who = nil
  end
  if kind == "turnin" then pin.kind = "turnin" end
  pin.quests[#pin.quests + 1] = quest
end

local function hasPoint(place, mapID)
  return type(place) == "table" and place.mapID == mapID
    and type(place.x) == "number" and type(place.y) == "number"
end

-- A quest from a route step (no section row): the section column shows the
-- zone name, or "This zone".
local function routeEntry(db, q, mapID, place, state, kind)
  local color
  if ns.Difficulty and state then
    color = ns.Difficulty.color(q.level, state.level, state.greyAtOrBelow)
  end
  return {
    id = q.id, name = q.name, level = q.level, color = color,
    section = ns.Util.zoneName(db, mapID) or L["This zone"], sectionKey = "route",
    xp = q.xp, kind = kind, giverName = giverName(db, place), giverID = giverID(place),
  }
end

-- The first anti-goal: a "!" only for a quest the player can pick up
-- right now (Advisor.canPickUp: Eligibility "eligible"). With a player state
-- and nothing to check it with, nothing is a pickup; without a state (the pure
-- model on its own) the rows' own state decides.
local function pickable(db, id, state)
  if state == nil then return true end
  local A = ns.Advisor
  return type(A) == "table" and type(A.canPickUp) == "function" and A.canPickUp(db, id, state) == true
end

-- A "?" only once the quest is complete in the log.
local function turnInReady(id, state)
  if state == nil then return true end
  local entry = type(state.log) == "table" and state.log[id] or nil
  return type(entry) == "table" and entry.complete and true or false
end

-- Section rows that may become pins: turn-in rows (complete) at the turn-in;
-- available rows (not "soon", not in the log) at the giver. In-progress rows
-- get no pin: Blizzard's quest POI shows their objectives. A Later row (too
-- high for now; its section is not in PICKUP_SECTIONS either) is never a pin.
local function rowPinnable(db, row, kind, state)
  if row.later then return false end
  if kind == "turnin" then return row.state == "complete" and turnInReady(row.questID, state) end
  return row.state == "available" and not row.soon and pickable(db, row.questID, state)
end

-- rec: Recommendation (sections); steps: the zone route of mapID (optional,
-- Engine.route steps); state: player state (the pickup and turn-in checks and
-- the route quest colours; optional for the pure model).
function MapPins.build(rec, db, mapID, steps, state)
  local pins = {}
  if mapID == nil then return pins end
  local seen = {} -- "kind:questID" already on a pin
  for _, section in ipairs(type(rec) == "table" and rec.sections or {}) do
    local kind
    if section.key == TURNIN_SECTION then
      kind = "turnin"
    elseif PICKUP_SECTIONS[section.key] then
      kind = "pickup"
    end
    if kind then
      for _, row in ipairs(section.rows or {}) do
        local place
        if kind == "turnin" then
          local q = method(db, "quest", row.questID)
          place = type(q) == "table" and q.turnIn or nil
        else
          place = row.giver
        end
        if hasPoint(place, mapID) and rowPinnable(db, row, kind, state) then
          seen[kind .. ":" .. tostring(row.questID)] = true
          addQuest(pins, kind, place, questEntry(db, row, section, place, kind), whoAt(db, place))
        end
      end
    end
  end
  for _, step in ipairs(steps or {}) do
    for _, action in ipairs(step.actions or {}) do
      local id, akind = action[1], action[2]
      local kind = (akind == "pickup" or akind == "turnin") and akind or nil
      -- A planned turn-in of a quest the player has not accepted yet, or has
      -- not finished, is not actionable (and would turn its giver's "!" into a
      -- "?"): skip it.
      local planned = kind == "turnin" and not turnInReady(id, state)
      -- done actions (already picked up / turned in) get no pin
      local done = state and ns.Advisor and ns.Advisor.actionDone
        and ns.Advisor.actionDone(id, akind, state)
      -- a later chain step (prerequisite not done yet) is no pickup yet; its
      -- pin appears on the compute after the prerequisite's turn-in
      local latent = kind == "pickup" and not done and not pickable(db, id, state)
      if kind and not planned and not done and not latent and not seen[kind .. ":" .. tostring(id)] then
        local q = method(db, "quest", id)
        if type(q) == "table" then
          local place = (kind == "turnin") and q.turnIn or q.giver
          if hasPoint(place, mapID) then
            seen[kind .. ":" .. tostring(id)] = true
            addQuest(pins, kind, place, routeEntry(db, q, mapID, place, state, kind), whoAt(db, place))
          end
        end
      end
    end
  end
  return pins
end

---------------------------------------------------------------------------
-- Model for what the map shows right now.
---------------------------------------------------------------------------
-- The zone route of the displayed map: the advisor's frozen per-zone plan
-- (shared with the book's zone page), so refreshes never recompute it. nil in
-- combat without a plan; a throwing plan goes to the error handler.
local function zoneRoute(A, mapID)
  if type(A) ~= "table" or type(A.plan) ~= "function" then return nil end
  local plan = ns.Util.safe(A.plan, mapID)
  return type(plan) == "table" and plan.steps or nil
end

-- The "Show on map" pin (Nav): one entry { mapID, x, y, kind, quests, who }, shown
-- on its own map even when pinsAll is off, and only when the client
-- could not set a waypoint (the game's super-track pinpoint marks it otherwise).
-- Its who (nil when Nav names no one) makes it markable like any other pin.
local focus
local FOCUS_SECTION = L["Shown on map"]

-- The focus goes once its quest is done, or (for a pickup) accepted.
local function focusStale(state)
  local q = focus.quests[1]
  local id = q and q.id
  if not (id and type(state) == "table") then return false end
  if type(state.completed) == "table" and state.completed[id] then return true end
  return focus.kind == "pickup" and type(state.log) == "table" and state.log[id] ~= nil
end

local function addFocus(pins, mapID, state)
  if not focus then return end
  if focusStale(state) then focus = nil; return end
  if focus.mapID ~= mapID then return end
  local place = { mapID = focus.mapID, x = focus.x, y = focus.y }
  for _, q in ipairs(focus.quests) do
    local dup = false
    local pin = findPin(pins, place)
    for _, have in ipairs(pin and pin.quests or {}) do
      if q.id ~= nil and have.id == q.id then dup = true end
    end
    if pin and dup then
      if focus.kind == "turnin" then pin.kind = "turnin" end
    else
      addQuest(pins, focus.kind, place, q, focus.who)
    end
  end
end

-- The pins the map shows for mapID: the recommended quests (pinsAll) plus the
-- focus pin. No map (the world map before it is first opened) shows nothing.
function MapPins.model(mapID)
  local A = ns.Advisor
  local last = A and A.last
  local pins = {}
  if mapID == nil then return pins end
  if ns.Settings.get("pinsAll") and last and last.rec then
    pins = MapPins.build(last.rec, A.db, mapID, zoneRoute(A, mapID), last.state)
  end
  addFocus(pins, mapID, last and last.state)
  return pins
end

local function currentMapID()
  if method(WorldMapFrame, "IsShown") then return method(WorldMapFrame, "GetMapID") end
  local best = type(C_Map) == "table" and call(C_Map.GetBestMapForUnit, "player")
  return best or method(WorldMapFrame, "GetMapID")
end

-- Pins the map would show for the current map (for /advisor pins).
function MapPins.count()
  local id = currentMapID()
  return id and #MapPins.model(id) or 0
end

local function mapName(mapID)
  return ns.Util.mapName(ns.Advisor and ns.Advisor.db, mapID, Locale.format("map %s", tostring(mapID)))
end

-- The /advisor pins line.
function MapPins.describe()
  local last = ns.Advisor and ns.Advisor.last
  if not (last and last.rec) then return Locale.format("No recommendation yet: type %s first", "/advisor") end
  local id = currentMapID()
  if not id then return L["No map to count pins on."] end
  return Locale.format("Pins on map %s (%s): %d", mapName(id), tostring(id), #MapPins.model(id))
end

---------------------------------------------------------------------------
-- Pin frame.
---------------------------------------------------------------------------
-- A centred disc of the given size and colour. Uses the alpha-masked disc
-- texture; when the client rejects it (SetTexture false, or no texture
-- afterwards) the layer becomes a plain colour square, never invisible.
local function paintDisc(tex, size, color)
  method(tex, "SetSize", size, size)
  method(tex, "ClearAllPoints")
  method(tex, "SetPoint", "CENTER", 0, 0)
  local ok = method(tex, "SetTexture", DISC)
  local missing = false
  if ok ~= false and type(tex) == "table" and type(tex.GetTexture) == "function" then
    local good, got = pcall(tex.GetTexture, tex)
    missing = good and got == nil
  end
  if ok == false or missing then
    method(tex, "SetColorTexture", color[1], color[2], color[3], color[4])
  else
    method(tex, "SetVertexColor", color[1], color[2], color[3], color[4])
  end
end

-- True when tex shows a texture: SetTexture did not report failure and the
-- texture reads back non-nil.
local function loaded(tex, path)
  local ok = method(tex, "SetTexture", path)
  if ok == false then return false end
  if type(tex) == "table" and type(tex.GetTexture) == "function" then
    local good, got = pcall(tex.GetTexture, tex)
    if good and got == nil then return false end
  end
  return true
end

local function place(tex, w, h)
  method(tex, "SetSize", w, h)
  method(tex, "ClearAllPoints")
  method(tex, "SetPoint", "CENTER", 0, 0)
end

-- Medallion fallback: the shield texture did not load.
local function buildMedallion(pin, glow, layer)
  pin.laGlow = glow
  paintDisc(glow, GLOW.size, GLOW.color)
  method(glow, "Hide")
  for i, l in ipairs(LAYERS) do paintDisc(layer(-2 + i), l.size, l.color) end
end

-- Visual holder (a child frame, so scaling it leaves the pin's map position
-- alone) with the glow, the shield and the glyph. Built once per pin frame
-- (frames are pooled); falls back to the pin itself without CreateFrame.
local function ensureHolder(pin)
  if pin.laHolder then return pin.laHolder end
  local holder = call(CreateFrame, "Frame", nil, pin) or pin
  method(holder, "SetAllPoints", pin)
  -- The holder only draws; the pin keeps the mouse (tooltip, click).
  if holder ~= pin then method(holder, "EnableMouse", false) end
  local function layer(sublevel)
    return method(holder, "CreateTexture", nil, "ARTWORK", nil, sublevel)
  end
  local glow, shield = layer(-2), layer(-1)
  if glow and shield and loaded(shield, SHIELD_TEX) then
    place(shield, PIN_W, PIN_H)
    pin.laShield = shield
    if loaded(glow, GLOW_TEX) then
      place(glow, GLOW_W, GLOW_H)
      method(glow, "Hide")
      pin.laGlow = glow
    else
      method(glow, "Hide") -- a missing glow just means no glow
      pin.laGlow = nil
    end
  else
    method(shield, "Hide") -- unused layer (no texture)
    pin.laShield = nil
    buildMedallion(pin, glow, layer)
  end
  pin.laGlyph = layer(2)
  pin.laHolder = holder
  return holder
end

-- The kind's atlas when the client has it, else the GossipFrame file.
local function setGlyph(tex, kind)
  kind = ATLAS[kind] and kind or "pickup"
  method(tex, "SetSize", GLYPH_SIZE, GLYPH_SIZE)
  method(tex, "ClearAllPoints")
  method(tex, "SetPoint", "CENTER", 0, GLYPH_DY)
  local found = type(C_Texture) == "table" and call(C_Texture.GetAtlasInfo, ATLAS[kind]) ~= nil
  if found then
    method(tex, "SetAtlas", ATLAS[kind])
  else
    method(tex, "SetTexture", FALLBACK[kind])
  end
end

-- The map icon size (Settings pinScale): 1 without the setting. The holder's scale and
-- the pin's size (its hit box) grow by it together; the canvas still scales the pin with
-- the map's zoom from the same limits (OnLoad's SetScalingLimits), on top of this.
local function pinScale()
  local S = ns.Settings
  return tonumber(type(S) == "table" and call(S.number, "pinScale")) or 1
end

local function applyKind(pin, kind)
  ensureHolder(pin)
  local s = pinScale()
  method(pin, "SetSize", PIN_W * s, PIN_H * s)
  setGlyph(pin.laGlyph, kind)
  method(pin.laHolder, "SetScale", s)
  method(pin.laHolder, "SetAlpha", REST_ALPHA)
  method(pin.laGlow, "Hide")
end

LevelingAdvisorMapPinMixin = (CreateFromMixins and MapCanvasPinMixin)
  and CreateFromMixins(MapCanvasPinMixin) or {}
local Pin = LevelingAdvisorMapPinMixin

local inCombat = ns.Util.inCombat

-- SetPassThroughButtons is restricted for addon code in combat on modern
-- engines: a blocked action ("Interface action failed because of an AddOn"),
-- not a Lua error, so pcall does not help. Our OnLoad and MapCanvas's own
-- AcquirePin both call it on our pins (HereBeDragons-Pins stubs it for the
-- same reason). The mixin method below shadows the frame's own: out of
-- combat it calls the frame method at once (right-click through a pin still
-- zooms the map out); in combat it waits for PLAYER_REGEN_ENABLED.
local pendingPass = setmetatable({}, { __mode = "k" }) -- pin -> { n, ... }

local function framePassThrough(pin, ...)
  local mt = getmetatable(pin)
  local index = type(mt) == "table" and mt.__index or nil
  local fn = type(index) == "table" and index.SetPassThroughButtons or nil
  if type(fn) == "function" then pcall(fn, pin, ...) end
end

function Pin:SetPassThroughButtons(...)
  if inCombat() then
    pendingPass[self] = { n = select("#", ...), ... }
    return
  end
  pendingPass[self] = nil
  framePassThrough(self, ...)
end

local function flushPassThrough()
  if inCombat() then return end
  local pins = {}
  for pin, args in pairs(pendingPass) do pins[pin] = args end
  for pin, args in pairs(pins) do
    pendingPass[pin] = nil
    framePassThrough(pin, unpack(args, 1, args.n))
  end
end

if ns.Events and type(ns.Events.on) == "function" then
  ns.Events.on("PLAYER_REGEN_ENABLED", flushPassThrough)
end

function Pin:OnLoad()
  method(self, "SetScalingLimits", 1, 1.0, 1.2)
  self:SetPassThroughButtons("RightButton")
end

-- The first of LEVEL_TYPES that map's pin frame-level manager defines (its definitions,
-- MapCanvas_PinFrameLevelsManager.lua); the last one when it has none of them or cannot say.
local function levelType(map)
  local levels = method(map, "GetPinFrameLevelsManager")
  local defs = type(levels) == "table" and rawget(levels, "definitions") or nil
  if type(defs) == "table" then
    for _, t in ipairs(LEVEL_TYPES) do
      if defs[t] ~= nil then return t end
    end
  end
  return LEVEL_TYPES[#LEVEL_TYPES]
end

-- The level type goes first: SetPosition applies it (MapCanvasMixin:ApplyPinPosition).
function Pin:OnAcquired(entry)
  self.entry = entry
  applyKind(self, entry.kind)
  method(self, "UseFrameLevelType", levelType(method(self, "GetMap")))
  method(self, "SetPosition", entry.x / 100, entry.y / 100)
end

-- The pin whose tooltip is up: a pin released by a map refresh takes it along.
local hoverPin

---------------------------------------------------------------------------
-- Shift+click marking (UI/Mark.lua). While the
-- mouse is over a pin whose place is a named NPC and Shift is held, Mark lays an
-- insecure action button (the cover) over the pin: its click targets and marks
-- the NPC and runs the pin's own click. Mark is looked up when used: the model
-- specs load this file without it.
---------------------------------------------------------------------------
-- UI/Style.lua's lookup (Style loads after this file).
local function markApi() return ns.UI.Style.markApi() end

-- The NPC a Shift+click on the pin marks, or nil: no Mark, an object, an NPC
-- without a known name (on a non-English client: until the client knows it), a
-- pin that names no one, or a name the macro refuses. The name is the client's.
local function markName(entry)
  local M = markApi()
  local who = type(entry) == "table" and entry.who or nil
  if not (M and type(who) == "table" and who.kind == 1) then return nil end
  local name = gameName("npc", who.id, who.name)
  if not M.markable(name, who.id) then return nil end
  return name
end

-- The hover look: the shield grows and glows.
local function lift(pin)
  if pin.laHolder then
    method(pin.laHolder, "SetScale", HOVER_SCALE * pinScale())
    method(pin.laHolder, "SetAlpha", HOVER_ALPHA)
    method(pin.laGlow, "Show")
  end
end

local function rest(pin)
  if pin.laHolder then
    method(pin.laHolder, "SetScale", pinScale())
    method(pin.laHolder, "SetAlpha", REST_ALPHA)
    method(pin.laGlow, "Hide")
  end
end

-- The pin's tooltip, owned by owner: the pin, or the cover over it. Returns the NPC a
-- Shift+click marks (markName, worked out once per draw), or nil. Its colours and
-- separator are the book's (UI/Style.lua, loaded after this file).
function Pin:LAShowTooltip(owner)
  local tip, entry = GameTooltip, self.entry
  if not (tip and entry) then return nil end
  local Style = ns.UI.Style
  tip:SetOwner(owner or self, "ANCHOR_RIGHT")
  tip:AddLine("Leveling Advisor")
  for _, q in ipairs(entry.quests) do
    local c = Style.difficulty(q.color)
    local title = q.id ~= nil and gameName("quest", q.id, q.name) or q.name
    tip:AddDoubleLine("[" .. tostring(q.level or "?") .. "] " .. tostring(title), q.section or "",
      c[1], c[2], c[3], GREY_TEXT[1], GREY_TEXT[2], GREY_TEXT[3])
    local detail = Locale.format("~%s XP", tostring(math.floor((q.xp or 0) + 0.5)))
    local giver = q.giverID ~= nil and gameName("npc", q.giverID, q.giverName) or q.giverName
    if giver then detail = detail .. Style.SEP .. giver end
    tip:AddLine(detail, LIGHT_TEXT[1], LIGHT_TEXT[2], LIGHT_TEXT[3])
  end
  tip:AddLine(L["Click: set waypoint"], GREY_TEXT[1], GREY_TEXT[2], GREY_TEXT[3])
  local name = markName(entry)
  if name then tip:AddLine(markApi().tooltipLine(name)) end
  tip:Show()
  return name
end

-- The cover's handlers while the pin shows entry. A right click on the cover runs
-- the pin's own click, which takes the left button only: while Shift holds the
-- cover up, a right click there does not reach the map (no zoom out).
local function markHandlers(pin, entry)
  return {
    click = function(button) pin:LAOnClick(button) end,
    enter = function(cover)
      lift(pin)
      pin:LAShowTooltip(cover)
    end,
    leave = function(cover)
      rest(pin)
      ns.UI.Style.leaveMarkable(pin, cover)
    end,
    -- the pin is still shown, still shows entry, and is under the mouse
    valid = function()
      return pin.entry == entry and method(pin, "IsShown") and method(pin, "IsMouseOver") and true or false
    end,
  }
end

-- The pin's NPC, asked for while the mouse is on it: a name the game has not cached
-- yet arrives by itself (Names.prefetch), and the tooltip follows (onNames below).
local function prefetch(entry)
  local who = type(entry) == "table" and entry.who or nil
  if type(who) == "table" and who.kind == 1 then ns.Util.prefetchName("npc", who.id) end
end

function Pin:LAOnEnter()
  hoverPin = self
  lift(self)
  prefetch(self.entry)
  local name = self:LAShowTooltip(self)
  if name then markApi().shiftEnter(self, name, markHandlers(self, self.entry)) end
end

-- The tooltip of the pin under the mouse is drawn again, while the pin owns it. With
-- `mark`, a pin markable now gets its cover with Shift held, without leaving the pin.
local function redrawHover(mark)
  local pin = hoverPin
  if not (pin and pin.entry and GameTooltip) then return end
  if method(GameTooltip, "GetOwner") ~= pin or not method(GameTooltip, "IsShown") then return end
  local name = pin:LAShowTooltip(pin)
  local M = markApi()
  if mark and name and not M.covering(pin) then M.shiftEnter(pin, name, markHandlers(pin, pin.entry)) end
end

-- A name arrived in the client's language: the tooltip of the pin under the mouse shows
-- it, and a pin whose NPC the client now knows gets its Shift+click line and, with Shift
-- held, its cover, all without leaving the pin.
if type(ns.UI) == "table" and type(ns.UI.Names) == "table" then
  ns.UI.Names.onChange(function() redrawHover(true) end)
end

-- Combat starts: the line says marking is off (Mark has let the covers go; no new one
-- now, InCombatLockdown() is still false). It ends: the Shift+click line and, with
-- Shift held, the cover come back.
if ns.Events and type(ns.Events.on) == "function" then
  ns.Events.on("PLAYER_REGEN_DISABLED", function() redrawHover(false) end)
  ns.Events.on("PLAYER_REGEN_ENABLED", function() redrawHover(true) end)
end

-- The cover over pin is shown and has the mouse: it came up under it.
local function coverHasMouse(pin)
  local M = markApi()
  local c = M and M.covering(pin)
  return c ~= nil and method(c, "IsVisible") and method(c, "IsMouseOver") and true or false
end

-- A tooltip the cover owns stays, and so does the hover look: the cover came up under
-- the mouse (its leave handler rests the pin).
function Pin:LAOnLeave()
  if hoverPin == self then hoverPin = nil end
  if not coverHasMouse(self) then rest(self) end
  ns.UI.Style.leaveMarkable(self, self)
end

-- A released pin lets its cover go (whose leave handler hides a tooltip it owns)
-- and is no longer the hovered one.
local function releaseCover(pin)
  local M = markApi()
  if not M then return end
  local c = M.covering(pin)
  if c then M.uncover(c) end
  M.shiftLeave(pin)
end

-- Hides the tooltip of a pin that goes away under the mouse (map refresh),
-- only when that pin still owns it.
local function releaseHover(pin)
  if not hoverPin or (pin and pin ~= hoverPin) then return end
  local owner = hoverPin
  hoverPin = nil
  rest(owner)
  ns.UI.Style.hideTooltipOf(owner)
end

local baseOnReleased = type(MapCanvasPinMixin) == "table" and MapCanvasPinMixin.OnReleased or nil

function Pin:OnReleased()
  releaseHover(self)
  -- under pcall: an error must not break the map's release of its pins
  ns.Util.safe(releaseCover, self)
  if type(baseOnReleased) == "function" then pcall(baseOnReleased, self) end
end

-- pcall that also requires fn to be a function; true when it ran cleanly.
local function ran(fn, ...)
  return type(fn) == "function" and pcall(fn, ...) or false
end

---------------------------------------------------------------------------
-- Our waypoint and the game's square waypoint pin. The game marks a
-- super-tracked user waypoint twice: its super-track pinpoint and, on the
-- world map, the square user-waypoint pin (Blizzard's WaypointLocationPinTemplate,
-- WaypointLocationDataProviderMixin). While the user waypoint is the one we set,
-- that pin is hidden; a waypoint the player places by hand keeps it. Every API
-- here is optional: a missing one is a silent no-op.
---------------------------------------------------------------------------
local SHARING_TEMPLATE = "WaypointLocationPinTemplate"
local SAME_SPOT = 0.002 -- map units (0-1)
MapPins.ARRIVAL_YARDS = 40 -- a waypoint the game cleared this close to the player was reached
local ours -- { mapID, x, y } (0-100): the waypoint setWaypoint set last
local ourTask -- the task ours is for: { actions = { { questID, kind[, objectiveIndex] }, ... }, objectiveIndex = n|nil }
local oursUp = false -- ours was the user waypoint when we last looked
local reached = false -- the game cleared ours with the player at it: task() keeps ourTask
local trackedID, trackedTask -- the quest we super-tracked (Nav.showQuest) and its task
local listeners = {} -- MapPins.onWaypoint callbacks
local hiddenByUs = setmetatable({}, { __mode = "k" }) -- sharing pins we hid
-- The revive run (wayTarget): the last look found a ghost on a client with C_DeathInfo, and where
-- its corpse lies ({ mapID, x, y, corpse = true }, 0-100), or nil while not found.
local reviving, corpse = false, nil

local function waypointXY(wp)
  local pos = readable(wp.position)
  if type(pos) == "table" then
    if type(pos.x) == "number" and type(pos.y) == "number" then return pos.x, pos.y end
    return method(pos, "GetXY")
  end
  return wp.x, wp.y
end

-- The client's current user waypoint, or nil.
local function userWaypoint()
  local wp = type(C_Map) == "table" and readable(call(C_Map.GetUserWaypoint)) or nil
  return type(wp) == "table" and wp or nil
end

-- True when the current user waypoint is at spot ({ mapID, x, y }, 0-100): the
-- same uiMapID and a position within SAME_SPOT.
function MapPins.isWaypointAt(spot)
  if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then return false end
  local wp = userWaypoint()
  if not wp or readableNumber(wp.uiMapID) ~= spot.mapID then return false end
  local x, y = waypointXY(wp)
  x, y = readableNumber(x), readableNumber(y)
  if not (x and y) then return false end
  return math.abs(x - spot.x / 100) <= SAME_SPOT and math.abs(y - spot.y / 100) <= SAME_SPOT
end

-- True when the current user waypoint is ours (the one setWaypoint set last).
function MapPins.isOurWaypoint()
  return ours ~= nil and MapPins.isWaypointAt(ours)
end

-- Whether the player stands within ARRIVAL_YARDS of p ({ mapID, x, y }, 0-100): the
-- game clears the user waypoint when the player arrives, so a waypoint cleared
-- there was reached (the guide's rule and ours). False when it cannot tell.
function MapPins.arrivedAt(p)
  local db = ns.Advisor and ns.Advisor.db
  if not db or type(C_Map) ~= "table" or type(p) ~= "table" then return false end
  local px, py = method(readable(call(C_Map.GetPlayerMapPosition, p.mapID, "player")), "GetXY")
  px, py = readableNumber(px), readableNumber(py)
  if not (px and py) then return false end
  local yards = call(ns.Geo.distance, db, { mapID = p.mapID, x = px * 100, y = py * 100 }, p)
  return type(yards) == "number" and yards <= MapPins.ARRIVAL_YARDS
end

-- What the player is going for, computed on every read: the task of the quest
-- we super-tracked (Nav.showQuest) while the client still tracks it, else the
-- task of our waypoint (see setWaypoint) while the user waypoint is ours or the
-- game cleared it on arrival (until a new waypoint, ours or not, or releaseOurs);
-- nil otherwise. The quest goes first: tracking it leaves our waypoint on the map,
-- and super-tracking our waypoint (setWaypoint) stops tracking the quest, so the
-- latest choice wins.
function MapPins.task()
  if trackedTask ~= nil and type(C_SuperTrack) == "table"
    and type(C_SuperTrack.GetSuperTrackedQuestID) == "function" then
    local ok, id = pcall(C_SuperTrack.GetSuperTrackedQuestID)
    if ok and readableNumber(id) == trackedID then return trackedTask end
  end
  if ourTask ~= nil and (MapPins.isOurWaypoint() or (reached and userWaypoint() == nil)) then
    return ourTask
  end
  return nil
end

-- Where task() is: our waypoint's spot ({ mapID, x, y }, 0-100; read only) while task() is our
-- waypoint's task, also after the game cleared it on arrival; nil for a tracked quest's task
-- (no spot of ours) or no task.
function MapPins.taskPlace()
  local task = MapPins.task()
  if task ~= nil and task == ourTask then return ours end
  return nil
end

-- Whether the guide runs: on and not paused. UI/Guide.lua loads after this file: read when called.
local function guideRuns()
  local G = ns.UI and ns.UI.Guide
  return type(G) == "table" and G.enabled() and not G.paused()
end

-- The guide's target: taskPlace() while the guide runs, else nil. The compass (UI/Compass.lua) and
-- the way on the map (Core/Way.lua) both point at it (wayTarget below), so they never disagree.
-- It holds after the game clears our waypoint on arrival (task() keeps our task); a quest the
-- player super-tracked from the quest log has no spot of ours, so it gives nil.
function MapPins.guideTarget()
  if not guideRuns() then return nil end
  return MapPins.taskPlace()
end

-- Whether the player is a ghost (UnitIsGhost), read fail-soft: no answer or a secret one is not.
local function ghost()
  return readable(call(UnitIsGhost, "player")) == true
end

-- The target of the way on the map (Core/Way.lua, through UI/Guide.lua) and of the compass: while
-- the guide runs, the corpse for a ghost (1.1.1, the revive run below; nil while it is not found:
-- no dots), else guideTarget(). A client without C_DeathInfo keeps the guide's target.
function MapPins.wayTarget()
  if not guideRuns() then return nil end
  if reviving and ghost() then return corpse end
  return MapPins.taskPlace()
end

-- fn() is called after every successful setWaypoint and after releaseOurs.
function MapPins.onWaypoint(fn)
  if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function notifyListeners()
  for _, fn in ipairs(listeners) do ns.Util.safe(fn) end
end

-- The quest we just super-tracked and what it is for; task() returns it while
-- the client keeps that quest super-tracked, even with a waypoint of ours on the map.
function MapPins.setTrackedTask(questID, task)
  trackedID, trackedTask = questID, task
  notifyListeners()
end

-- Whether the client has a user waypoint now; nil when it cannot tell (no
-- C_Map.GetUserWaypoint).
function MapPins.hasUserWaypoint()
  if type(C_Map) ~= "table" or type(C_Map.GetUserWaypoint) ~= "function" then return nil end
  return userWaypoint() ~= nil
end

-- The world map's active pins of a template: the client's pools enumerate
-- pin -> true; a plain list (index -> pin) is read too.
local function activePins(template)
  local pins = {}
  local map = WorldMapFrame
  if type(map) ~= "table" then return pins end
  pcall(function()
    local iter, st, ctl = map:EnumeratePinsByTemplate(template)
    if type(iter) ~= "function" then return end
    for a, b in iter, st, ctl do
      local pin = type(a) == "table" and a or b
      if type(pin) == "table" then pins[#pins + 1] = pin end
    end
  end)
  return pins
end

-- Hides a sharing pin while the waypoint is ours; shows again one we hid
-- once it is not.
local function judge(pin, isOurs)
  if isOurs then
    if method(pin, "IsShown") ~= false then method(pin, "Hide") end
    hiddenByUs[pin] = true
  elseif hiddenByUs[pin] then
    hiddenByUs[pin] = nil
    method(pin, "Show")
  end
end

local function sweep()
  local isOurs = MapPins.isOurWaypoint()
  for _, pin in ipairs(activePins(SHARING_TEMPLATE)) do judge(pin, isOurs) end
end

-- Now and once more on the next frame: the game's provider may redraw its pin
-- after our handler ran.
local function sweepSoon()
  sweep()
  if type(C_Timer) == "table" then call(C_Timer.After, 0, function() pcall(sweep) end) end
end

local function onEvent(event, fn)
  if ns.Events and type(ns.Events.on) == "function" then ns.Events.on(event, fn) end
end

-- Our waypoint gone with the player at it was reached (the game clears it on
-- arrival); any user waypoint ends that. A removal far away, or one after another
-- waypoint replaced ours, is no arrival.
local function onWaypointUpdated()
  local has = MapPins.hasUserWaypoint()
  if has == nil then return end
  if has then
    reached, oursUp = false, MapPins.isOurWaypoint()
    return
  end
  if oursUp and MapPins.arrivedAt(ours) then reached = true end
  oursUp = false
end

onEvent("USER_WAYPOINT_UPDATED", onWaypointUpdated)
onEvent("USER_WAYPOINT_UPDATED", sweepSoon)
onEvent("SUPER_TRACKING_CHANGED", notifyListeners)

---------------------------------------------------------------------------
-- The revive run (1.1.1; the owner: "when I'm dead, light brown, so I know it's a revive run").
-- While the player is a ghost, wayTarget() is where the corpse lies, so the way on the maps
-- (Style.REVIVE) and the compass lead back to it; alive again, to the guide's target at once. The
-- guide's waypoint and steps stay as they are, and nothing here touches the client's own corpse
-- marker or navigation.
--   * The corpse: C_DeathInfo.GetCorpseMapPosition on the player's map (C_Map.GetBestMapForUnit),
--     else on its parents (C_Map.GetMapInfo's parentMapID) up to the continent. One spot table
--     per death: the way's target changes once.
--   * Looked for on PLAYER_DEAD, PLAYER_ALIVE (the release, or a resurrection before it),
--     PLAYER_UNGHOST (alive again), PLAYER_ENTERING_WORLD and ZONE_CHANGED_NEW_AREA (the events
--     Blizzard_Game's EventImplementation.lua shows its ghost frame on, forever branch). A ghost's
--     corpse not found is looked for again every CORPSE_RETRY_S, at most CORPSE_TRIES times an
--     event: the client asks the server where it lies after the release, and in an instance or
--     on another continent it is not found (no dots, no compass).
--   * The onWaypoint listeners (the way, the compass) are told when the ghost state or the corpse
--     changes. While the player is alive nothing runs but these events.
---------------------------------------------------------------------------
local CORPSE_RETRY_S, CORPSE_TRIES = 2, 15
local CONTINENT = 2 -- Enum.UIMapType.Continent: the last map the corpse is looked for on
local MAX_MAPS = 8 -- maps looked at, up from the player's: a guard against a looping map tree
local tries = 0 -- looks again left before the next event
local retrying = false -- a look again is on its way

-- Where the corpse lies on the player's map or its parents up to the continent: { mapID, x, y,
-- corpse = true } (0-100), or nil. getPosition: C_DeathInfo.GetCorpseMapPosition.
local function findCorpse(getPosition)
  local M = C_Map
  if type(M) ~= "table" then return nil end
  local mapID = readableNumber(call(M.GetBestMapForUnit, "player"))
  for _ = 1, MAX_MAPS do
    if not mapID then return nil end
    local pos = readable(call(getPosition, mapID))
    if type(pos) == "table" then
      local x, y = readableNumber(pos.x), readableNumber(pos.y)
      if not (x and y) then
        local gx, gy = method(pos, "GetXY")
        x, y = readableNumber(gx), readableNumber(gy)
      end
      if x and y then return { mapID = mapID, x = x * 100, y = y * 100, corpse = true } end
    end
    local info = readable(call(M.GetMapInfo, mapID))
    local kind = type(info) == "table" and readableNumber(info.mapType) or nil
    if not kind or kind <= CONTINENT then return nil end
    mapID = readableNumber(info.parentMapID)
  end
  return nil
end

local lookAgain -- below

-- The ghost state, and the corpse: none while alive (or without C_DeathInfo); a ghost's, once
-- found, kept until alive again; not found, looked for again in CORPSE_RETRY_S while tries are
-- left. The listeners are told of a change.
local function lookForCorpse()
  local wasReviving, wasCorpse = reviving, corpse
  local D = C_DeathInfo
  local get = type(D) == "table" and D.GetCorpseMapPosition or nil
  reviving = type(get) == "function" and ghost()
  if not reviving then
    corpse = nil
  elseif not corpse then
    corpse = findCorpse(get)
    if not corpse and tries > 0 and not retrying then
      tries = tries - 1
      retrying = ns.Util.after(CORPSE_RETRY_S, lookAgain) == true
    end
  end
  if reviving ~= wasReviving or corpse ~= wasCorpse then notifyListeners() end
end

function lookAgain()
  retrying = false
  lookForCorpse()
end

local function onDeathEvent()
  tries = CORPSE_TRIES
  lookForCorpse()
end
for _, event in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD",
  "ZONE_CHANGED_NEW_AREA" }) do
  onEvent(event, onDeathEvent)
end

-- The /advisor debug line of the revive run: a ghost or alive, the corpse found, and what the
-- game's navigation shows (C_SuperTrack.GetHighestPrioritySuperTrackingType, Enum.SuperTrackingType:
-- 1 the user waypoint, 2 the corpse).
function MapPins.debugLine()
  local ST = C_SuperTrack
  local tracking = type(ST) == "table" and readableNumber(call(ST.GetHighestPrioritySuperTrackingType)) or nil
  local where = corpse and string.format("%d %.1f,%.1f", corpse.mapID, corpse.x, corpse.y) or "none"
  return string.format("revive: %s, corpse %s, tracking %s", ghost() and "ghost" or "alive", where,
    tracking and tostring(tracking) or "none")
end

-- A pin acquired while the waypoint is ours is hidden at once. The hook only
-- reaches pins created after it (Mixin copies the method); the sweeps cover
-- older ones. Under pcall: an error must not break the map's AcquirePin.
local hooked = false
function MapPins.hookSharingPin()
  if hooked then return true end
  local mixin = _G.WaypointLocationPinMixin
  if type(hooksecurefunc) ~= "function" or type(mixin) ~= "table"
      or type(mixin.OnAcquired) ~= "function" then
    return false
  end
  hooked = pcall(hooksecurefunc, mixin, "OnAcquired", function(pin)
    pcall(function() judge(pin, MapPins.isOurWaypoint()) end)
  end) and true or false
  return hooked
end

onEvent("ADDON_LOADED", function(name)
  if name == "Blizzard_WorldMap" or name == "Blizzard_SharedMapDataProviders" then MapPins.hookSharingPin() end
end)

-- Sets the user waypoint at entry (0-100) and super-tracks it. Returns true
-- when the client took it, false otherwise (Nav then adds its focus pin).
-- opts.quiet: no chat line either way (the guide sets waypoints on its own).
-- entry.task (optional) is what the waypoint is for; MapPins.task() returns it
-- while the waypoint stays ours. A failed set keeps the previous task. opts.task
-- (optional) is the task in place of entry.task: a map pin's click passes its pin's.
function MapPins.setWaypoint(entry, opts)
  local quiet = type(opts) == "table" and opts.quiet
  local ok = false
  local point
  if type(UiMapPoint) == "table" and type(C_Map) == "table" and type(C_SuperTrack) == "table" then
    local made, p = pcall(UiMapPoint.CreateFromCoordinates, entry.mapID, entry.x / 100, entry.y / 100)
    if made and p then point = p end
  end
  -- ours before the call: the game may draw its pin from inside SetUserWaypoint
  local previous = ours
  if point then
    ours = { mapID = entry.mapID, x = entry.x, y = entry.y }
    ok = ran(C_Map.SetUserWaypoint, point) and ran(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
  end
  if not ok then
    ours = previous
    if not quiet then ns.Util.say(L["Waypoints are not available on this client."]) end
    return false
  end
  ourTask = (type(opts) == "table" and opts.task) or entry.task
  oursUp, reached = true, false
  sweepSoon()
  notifyListeners()
  if quiet then return true end
  local first = entry.quests[1]
  local title = first and (first.id ~= nil and gameName("quest", first.id, first.name) or first.name)
  ns.Util.say(Locale.format("Waypoint set: %s (%s %.1f, %.1f)",
    tostring(title), mapName(entry.mapID), entry.x, entry.y))
  return true
end

-- Forgets our waypoint (the guide was turned off): any current user waypoint
-- is then not ours, so the sweep shows a sharing pin we hid again and the
-- player can click that waypoint away on the map.
function MapPins.releaseOurs()
  ours = nil
  ourTask = nil
  oursUp, reached = false, false
  sweep()
  notifyListeners()
end

-- The /advisor debug line: the world map's active pins by template, how many
-- of them are hidden, and whose the user waypoint is. pinPools keys first,
-- EnumerateAllPins otherwise.
function MapPins.describeMapPins()
  local map = WorldMapFrame
  if type(map) ~= "table" then return "map pins: no world map" end
  local counts, names = {}, {}
  local function add(template, pin)
    template = tostring(template or "?")
    local c = counts[template]
    if not c then
      c = { n = 0, hidden = 0 }
      counts[template] = c
      names[#names + 1] = template
    end
    c.n = c.n + 1
    if method(pin, "IsShown") == false then c.hidden = c.hidden + 1 end
  end
  local pools = rawget(map, "pinPools")
  local read = false
  if type(pools) == "table" then
    read = pcall(function()
      for template, pool in pairs(pools) do
        local iter, st, ctl = pool:EnumerateActive()
        for a, b in iter, st, ctl do
          local pin = type(a) == "table" and a or b
          if type(pin) == "table" then add(template, pin) end
        end
      end
    end)
  end
  if not read and type(map.EnumerateAllPins) == "function" then
    counts, names = {}, {}
    read = pcall(function()
      for pin in map:EnumerateAllPins() do add(pin.pinTemplate, pin) end
    end)
  end
  if not read then return "map pins: n/a" end
  table.sort(names)
  local parts = {}
  for _, name in ipairs(names) do
    local c = counts[name]
    parts[#parts + 1] = name .. " " .. c.n .. (c.hidden > 0 and (" (hidden " .. c.hidden .. ")") or "")
  end
  local whose = MapPins.isOurWaypoint() and "ours" or (userWaypoint() and "not ours" or "none")
  return "map pins: " .. (#parts > 0 and table.concat(parts, ", ") or "none") .. "; waypoint: " .. whose
end

function Pin:LAOnClick(button)
  if button ~= nil and button ~= "LeftButton" then return end
  local entry = self.entry
  if not entry then return end
  local actions = {}
  for _, q in ipairs(entry.quests or {}) do
    if q.id ~= nil and (q.kind == "pickup" or q.kind == "turnin") then
      actions[#actions + 1] = { q.id, q.kind }
    end
  end
  -- the pin's entry as it is (a pin entry has no task of its own), with the pin's task
  MapPins.setWaypoint(entry, { task = #actions > 0 and { actions = actions } or nil })
end

-- The pin's mouse handlers come from MapCanvasMixin:AcquirePin (the template has no
-- scripts, see MapPins.xml): its OnMouseUp calls pin:OnClick(button), its OnEnter and
-- OnLeave call pin:OnMouseEnter / OnMouseLeave.
function Pin:OnClick(button) self:LAOnClick(button) end
function Pin:OnMouseEnter() self:LAOnEnter() end
function Pin:OnMouseLeave() self:LAOnLeave() end

---------------------------------------------------------------------------
-- Data provider.
---------------------------------------------------------------------------
local provider

local function newProvider()
  local p = CreateFromMixins(MapCanvasDataProviderMixin)
  function p:RemoveAllData()
    releaseHover(nil)
    local map = self:GetMap()
    if map then map:RemoveAllPinsByTemplate(TEMPLATE) end
  end
  function p:RefreshAllData()
    self:RemoveAllData()
    local map = self:GetMap()
    if not map then return end
    for _, entry in ipairs(MapPins.model(map:GetMapID())) do
      -- Under pcall: a failure must not break the map's refresh of all providers.
      ns.Util.safe(map.AcquirePin, map, TEMPLATE, entry)
    end
    -- The map refreshes every provider on show and on a map change: a sharing
    -- pin re-acquired there (or made before our OnAcquired hook) is hidden
    -- again, now and a frame later in case the game's provider runs after ours.
    pcall(sweepSoon)
  end
  return p
end

local function draw()
  if provider then provider:RefreshAllData() end
end

-- Redraws only while the world map is shown: pins for a closed map are wasted
-- work (a plan scan or route per advisor result). The map redraws on show
-- (MapCanvas refreshes its providers, and our OnShow hook calls draw).
-- `~= false`: a client or fake without IsShown still redraws.
local function refresh()
  if method(WorldMapFrame, "IsShown") ~= false then draw() end
end

-- entry: { mapID, x, y, kind = "pickup"|"turnin", quests = { { id, name, ... } }, who }
-- or nil to clear. who (optional, whoAt's shape { kind, id, name }) is who is at the
-- place: an NPC there makes the pin markable. The pin is drawn with section "Shown on map".
function MapPins.setFocus(entry)
  focus = nil
  if type(entry) == "table" and type(entry.quests) == "table" then
    local who = type(entry.who) == "table" and entry.who or nil
    focus = { mapID = entry.mapID, x = entry.x, y = entry.y,
      kind = entry.kind == "turnin" and "turnin" or "pickup", quests = {},
      who = who and { kind = who.kind, id = who.id, name = who.name } or nil }
    for i, q in ipairs(entry.quests) do
      local copy = {}
      for k, v in pairs(q) do copy[k] = v end
      copy.section, copy.sectionKey, copy.kind = FOCUS_SECTION, "focus", focus.kind
      focus.quests[i] = copy
    end
  end
  refresh()
end

-- fn wrapped for a hook: an error goes to the error handler (Util.safe).
local function safe(fn)
  return function(...) ns.Util.safe(fn, ...) end
end

-- Adds the provider to the world map, once. Skips silently when the client
-- has no world map or data provider API.
function MapPins.install()
  if provider then return end
  if not (type(WorldMapFrame) == "table" and type(WorldMapFrame.AddDataProvider) == "function"
      and CreateFromMixins and MapCanvasDataProviderMixin) then
    return
  end
  provider = newProvider()
  WorldMapFrame:AddDataProvider(provider)

  if ns.Advisor and ns.Advisor.onUpdate then ns.Advisor.onUpdate(safe(refresh)) end
  -- a plan's full order (Advisor.onPlan) moves the route pins
  if ns.Advisor and type(ns.Advisor.onPlan) == "function" then ns.Advisor.onPlan(safe(refresh)) end
  -- a new map icon size redraws the shown pins at once
  ns.Settings.onChange(function(key)
    if key == "pinsAll" or key == "pinScale" then refresh() end
  end)
  -- An open world map counts as a shown window, so the scheduler may compute
  -- (Advisor.setMapShown); a stale or missing result is requested on show.
  if type(WorldMapFrame.HookScript) == "function" then
    WorldMapFrame:HookScript("OnShow", safe(function()
      call(ns.Advisor and ns.Advisor.setMapShown, true)
      draw()
    end))
    WorldMapFrame:HookScript("OnHide", safe(function()
      call(ns.Advisor and ns.Advisor.setMapShown, false)
    end))
  end
end

ns.Init.onReady(MapPins.install)
ns.Init.onReady(MapPins.hookSharingPin)
