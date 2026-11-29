-- A fake of Blizzard's map canvas (MapCanvasMixin) and of the pin and data provider mixins,
-- shared by spec/helpers/ui.lua (its WorldMapFrame) and spec/addon/mappins_render_spec.lua,
-- so the two cannot drift apart. Pin templates come from the addon's own XML.
--
--   M.template(path, name)  the virtual frame template `name` in the XML file at path:
--                           { name, frameType, mixin, size = { x, y } | nil, enableMouse,
--                             scripts = { { event, method }, ... } } (nil when absent)
--   M.mixins()              { CreateFromMixins, Mixin, MapCanvasPinMixin,
--                             MapCanvasDataProviderMixin }: globals for the addon env
--   M.attach(map, opts)     makes the table `map` a map canvas (the client's WorldMapFrame is
--                           one) and returns it. opts:
--       newFrame(frameType, parent, templateName, template) -> a new frame of the template,
--                           its XML <Size> (template.size) applied the way the engine does,
--                           with at least SetScript, GetScript, Show, Hide and ClearAllPoints
--                           (the caller's widget fake)
--       env                 where the template's mixin global is looked up (at acquire time)
--       templates           list of M.template records the canvas can acquire
--       mapID               the displayed map
--
-- The canvas, like MapCanvasMixin (Blizzard_MapCanvas.lua, forever branch of
-- Gethe/wow-ui-source, 1.60.1):
--   AddDataProvider(p)      keeps p and calls p:OnAdded(map) (the mixin's OnAdded remembers the
--                           map for GetMap); map.providers lists them
--   SetMapID(id)            a new map refreshes every provider (OnMapChanged -> RefreshAllData)
--   AcquirePin(name, ...)   as MapCanvasMixin:AcquirePin (Blizzard_MapCanvas.lua:280-336) and
--                           its frame pool's Acquire (Blizzard_SharedXMLBase/Pools.lua:41-70):
--                           * the pool gives an inactive pin of the template, or creates one:
--                             CreateFrame of the template's type (newFrame), Mixin(frame,
--                             <mixin global>), the XML <Scripts> (method= calls
--                             self:<method>(...)) and the XML OnLoad; the pool's reset then runs
--                             on the new frame as on a released one (the canvas passes its
--                             OnPinReleased as the reset, line 283; see RemoveAllPinsByTemplate).
--                             From here on the pin is active (EnumeratePinsByTemplate, map.pins)
--                             whatever follows.
--                           * pinTemplate and the owning map are set.
--                           * a NEW pin with enableMouse gets the canvas's own mouse handlers
--                             (lines 291-318): OnMouseUp calls pin:OnMouseUp(button, upInside)
--                             and, when upInside, pin:OnClick(button); OnMouseDown is
--                             pin.OnMouseDown. Before OnEnter and OnLeave become pin.OnMouseEnter
--                             and pin.OnMouseLeave, the canvas asserts that the frame has no
--                             OnEnter and no OnLeave script of its own (from its template),
--                             unless pin:DisableInheritedMotionScriptsWarning() (lines 306-311).
--                             A failed assert is an error out of AcquirePin: the new pin stays
--                             active, hidden and unplaced, and gets no OnAcquired.
--                           * a NEW pin's pin:OnLoad() (lines 320-322), then pin:Show() and
--                             pin:OnAcquired(...).
--                           Left out of AcquirePin: MarkCanvasDirty, the canvas's
--                           CheckMouseButtonPassthrough("RightButton") and RegisterPin.
--   RemoveAllPinsByTemplate(name)  releases each pin of that template as the pool's reset,
--                           OnPinReleased (lines 260-271), does: hides it and clears its anchors
--                           (Pool_HideAndClearAnchors), calls pin:OnReleased(), clears its
--                           pinTemplate and owning map, and returns it to the pool
--   EnumeratePinsByTemplate(name)  the template pool's EnumerateActive(): pairs over the
--                           active set, so the KEY is the pin (value true), as on the client
--   EnumerateAllPins()      an iterator over every active pin of every pool (one value: the pin)
--   GetPinFrameLevelsManager()  the pin frame-level manager (MapCanvas_PinFrameLevelsManager.lua)
--                           as the world map fills it (Blizzard_WorldMap.lua:259-303):
--                           PIN_FRAME_LEVEL_DEFAULT at 2000, then each type of
--                           M.WORLD_MAP_FRAME_LEVELS one level above the one before, in that
--                           order (the client's ranges are left out: they keep the order).
--                           manager.definitions: type -> { startLevel, range };
--                           manager:GetValidFrameLevel(type) is the type's start level, the
--                           default's for a type it lacks (lines 146-157). A spec removes a
--                           type from definitions for a client without it. A map that already
--                           has a GetPinFrameLevelsManager (a spec's own) keeps it.
--   map.pinPools            template name -> pool: { activeObjects = { [pin] = true } } with
--                           EnumerateActive() and GetNumActive(), as the client's frame pools
--   map.pins                the active pins in the order the pool made them active (always the
--                           same table)
local M = {}

local function readFile(path)
  local f = assert(io.open(path, "r"))
  local s = f:read("*a")
  f:close()
  return s
end

local function attr(attrs, name)
  return attrs:match("%f[%w]" .. name .. '%s*=%s*"([^"]*)"')
end

function M.template(path, name)
  local xml = readFile(path):gsub("<!%-%-.-%-%->", "")
  local tag, attrs = xml:match('<(%a+)(%s[^>]-name%s*=%s*"' .. name:gsub("%p", "%%%0") .. '"[^>]*)>')
  if not tag then return nil end
  local open = xml:find('name%s*=%s*"' .. name:gsub("%p", "%%%0") .. '"')
  local close = xml:find("</" .. tag .. ">", open, true)
  local body = xml:sub(open, close or #xml)
  local t = {
    name = name, frameType = tag, mixin = attr(attrs, "mixin"),
    enableMouse = attr(attrs, "enableMouse") == "true", virtual = attr(attrs, "virtual") == "true",
    scripts = {},
  }
  local sx, sy = body:match('<Size%s+x="([%d%.]+)"%s+y="([%d%.]+)"%s*/>')
  if sx then t.size = { tonumber(sx), tonumber(sy) } end
  local scripts = body:match("<Scripts>(.-)</Scripts>") or ""
  for event, rest in scripts:gmatch("<(On%a+)([^>]*)/>") do
    t.scripts[#t.scripts + 1] = { event, attr(rest, "method") }
  end
  return t
end

local function mixin(target, ...)
  for i = 1, select("#", ...) do
    for k, v in pairs((select(i, ...))) do target[k] = v end
  end
  return target
end

-- Fresh mixin tables (each client gets its own, so a spec may patch them).
function M.mixins()
  local pin = {}
  function pin:OnLoad() end
  function pin:OnAcquired() end
  function pin:OnReleased() end
  function pin:OnClick() end
  function pin:OnMouseEnter() end
  function pin:OnMouseLeave() end
  function pin:OnMouseDown() end
  function pin:OnMouseUp() end
  function pin:SetPosition(x, y) self.pos = { x, y } end
  function pin:GetPosition() return self.pos and self.pos[1], self.pos and self.pos[2] end
  function pin:UseFrameLevelType(t, index) self.levelType, self.levelIndex = t, index end
  -- MapCanvas_DataProviderBase.lua:245-250
  function pin:DisableInheritedMotionScriptsWarning() return false end
  function pin:SetScalingLimits(...) self.scaling = { ... } end
  function pin:GetMap() return self.owningMap end

  local provider = {}
  function provider:OnAdded(map) self.owningMap = map end
  function provider:OnRemoved() self.owningMap = nil end
  function provider:GetMap() return self.owningMap end
  function provider:RemoveAllData() end
  function provider:RefreshAllData() end
  function provider:OnMapChanged() self:RefreshAllData() end

  return {
    CreateFromMixins = function(...) return mixin({}, ...) end,
    Mixin = mixin,
    MapCanvasPinMixin = pin,
    MapCanvasDataProviderMixin = provider,
  }
end

-- The pin frame-level types the world map adds above PIN_FRAME_LEVEL_DEFAULT, lowest first
-- (Blizzard_WorldMap.lua:259-303, WorldMapMixin:AddStandardDataProviders).
M.WORLD_MAP_FRAME_LEVELS = {
  "PIN_FRAME_LEVEL_WOW_LABS_AREA", "PIN_FRAME_LEVEL_MAP_EXPLORATION",
  "PIN_FRAME_LEVEL_PLUNDERSTORM_CIRCLE", "PIN_FRAME_LEVEL_EVENT_OVERLAY",
  "PIN_FRAME_LEVEL_GARRISON_PLOT", "PIN_FRAME_LEVEL_FOG_OF_WAR", "PIN_FRAME_LEVEL_QUEST_BLOB",
  "PIN_FRAME_LEVEL_SCENARIO_BLOB", "PIN_FRAME_LEVEL_MAP_HIGHLIGHT", "PIN_FRAME_LEVEL_DEBUG",
  "PIN_FRAME_LEVEL_DIG_SITE", "PIN_FRAME_LEVEL_DUNGEON_ENTRANCE", "PIN_FRAME_LEVEL_DELVE_ENTRANCE",
  "PIN_FRAME_LEVEL_FLIGHT_POINT", "PIN_FRAME_LEVEL_NEIGHBORHOOD_MAP_OBJECTS",
  "PIN_FRAME_LEVEL_INVASION", "PIN_FRAME_LEVEL_PET_TAMER", "PIN_FRAME_LEVEL_SELECTABLE_GRAVEYARD",
  "PIN_FRAME_LEVEL_DRAGONRIDING_RACE", "PIN_FRAME_LEVEL_AREA_POI", "PIN_FRAME_LEVEL_GOSSIP",
  -- line 281 adds PIN_FRAME_LEVEL_DEBUG a second time: the manager refuses it (it keeps line 269's)
  "PIN_FRAME_LEVEL_MAP_LINK", "PIN_FRAME_LEVEL_ENCOUNTER",
  "PIN_FRAME_LEVEL_CONTRIBUTION_COLLECTOR", "PIN_FRAME_LEVEL_VIGNETTE",
  "PIN_FRAME_LEVEL_QUEST_OFFER", "PIN_FRAME_LEVEL_SCENARIO", "PIN_FRAME_LEVEL_BONUS_OBJECTIVE",
  "PIN_FRAME_LEVEL_WORLD_QUEST", "PIN_FRAME_LEVEL_AREA_POI_EVENT", "PIN_FRAME_LEVEL_QUEST_PING",
  "PIN_FRAME_LEVEL_TRACKED_CONTENT", "PIN_FRAME_LEVEL_ACTIVE_QUEST",
  "PIN_FRAME_LEVEL_SUPER_TRACKED_CONTENT", "PIN_FRAME_LEVEL_SUPER_TRACKED_QUEST",
  "PIN_FRAME_LEVEL_VEHICLE_BELOW_GROUP_MEMBER",
  "PIN_FRAME_LEVEL_BATTLEFIELD_FLAG", "PIN_FRAME_LEVEL_WAYPOINT_LOCATION",
  "PIN_FRAME_LEVEL_GROUP_MEMBER", "PIN_FRAME_LEVEL_VEHICLE_ABOVE_GROUP_MEMBER",
  "PIN_FRAME_LEVEL_CORPSE", "PIN_FRAME_LEVEL_AREA_POI_BANNER",
}

function M.attach(map, opts)
  map.mapID = opts.mapID
  map.providers = map.providers or {}
  map.pins = map.pins or {}
  map.pinPools = {}
  local templates = {}
  for _, t in ipairs(opts.templates or {}) do templates[t.name] = t end

  local levels = { definitions = { PIN_FRAME_LEVEL_DEFAULT = { startLevel = 2000, range = 1 } } }
  for i, t in ipairs(M.WORLD_MAP_FRAME_LEVELS) do
    levels.definitions[t] = { startLevel = 2000 + i, range = 1 }
  end
  function levels:GetValidFrameLevel(t)
    local d = self.definitions[t] or self.definitions.PIN_FRAME_LEVEL_DEFAULT
    return d.startLevel
  end
  map.pinFrameLevelsManager = levels
  if map.GetPinFrameLevelsManager == nil then
    function map:GetPinFrameLevelsManager() return self.pinFrameLevelsManager end
  end

  function map:GetMapID() return self.mapID end
  function map:SetMapID(id)
    if id == self.mapID then return end
    self.mapID = id
    for _, p in ipairs(self.providers) do p:OnMapChanged() end
  end
  function map:AddDataProvider(p)
    self.providers[#self.providers + 1] = p
    p:OnAdded(self)
  end

  -- CreateFrame of the template: the mixin, the XML <Scripts> and the XML OnLoad.
  local function newPin(t)
    local pin = opts.newFrame(t.frameType, map, t.name, t)
    local mx = opts.env[t.mixin]
    assert(type(mx) == "table", "template " .. t.name .. ": mixin " .. tostring(t.mixin) .. " is not a table")
    mixin(pin, mx)
    for _, s in ipairs(t.scripts) do
      local method = s[2]
      pin:SetScript(s[1], function(self, ...) return self[method](self, ...) end)
    end
    local onLoad = pin:GetScript("OnLoad")
    if onLoad then onLoad(pin) end
    return pin
  end

  local function poolOf(self, name)
    local pool = self.pinPools[name]
    if not pool then
      pool = { activeObjects = {}, free = {} }
      function pool:EnumerateActive() return pairs(self.activeObjects) end
      function pool:GetNumActive()
        local n = 0
        for _ in pairs(self.activeObjects) do n = n + 1 end
        return n
      end
      self.pinPools[name] = pool
    end
    return pool
  end

  -- The pool's reset, MapCanvas's OnPinReleased (Blizzard_MapCanvas.lua:260-271): run on a
  -- released pin and on a pin the pool has just created (Pools.lua:65).
  local function reset(pin)
    pin:Hide()
    pin:ClearAllPoints()
    pin:OnReleased()
    pin.pinTemplate, pin.owningMap = nil, nil
  end

  local function onMouseUp(pin, button, upInside)
    pin:OnMouseUp(button, upInside)
    if upInside then pin:OnClick(button) end
  end

  function map:AcquirePin(name, ...)
    local t = assert(templates[name], "unknown pin template " .. tostring(name))
    local pool = poolOf(self, name)
    local pin = table.remove(pool.free)
    local new = pin == nil
    if new then
      pin = newPin(t)
      reset(pin)
    end
    pool.activeObjects[pin] = true
    self.pins[#self.pins + 1] = pin
    pin.pinTemplate, pin.owningMap = name, self
    if new and t.enableMouse then
      pin:SetScript("OnMouseUp", onMouseUp)
      pin:SetScript("OnMouseDown", pin.OnMouseDown)
      if not pin:DisableInheritedMotionScriptsWarning() then
        assert(pin:GetScript("OnEnter") == nil)
        assert(pin:GetScript("OnLeave") == nil)
      end
      pin:SetScript("OnEnter", pin.OnMouseEnter)
      pin:SetScript("OnLeave", pin.OnMouseLeave)
    end
    if new then pin:OnLoad() end
    pin:Show()
    pin:OnAcquired(...)
    return pin
  end

  function map:RemoveAllPinsByTemplate(name)
    local pool = self.pinPools[name]
    if not pool then return end
    -- in the order they became active (map.pins holds every active pin), so the frames are
    -- reused in a fixed order
    local i = 1
    while i <= #self.pins do
      local pin = self.pins[i]
      if pool.activeObjects[pin] then
        table.remove(self.pins, i)
        reset(pin)
        pool.activeObjects[pin] = nil
        pool.free[#pool.free + 1] = pin
      else
        i = i + 1
      end
    end
  end

  function map:EnumeratePinsByTemplate(name)
    local pool = self.pinPools[name]
    if not pool then return function() end end
    return pool:EnumerateActive()
  end

  function map:EnumerateAllPins()
    local list = {}
    for _, p in ipairs(self.pins) do list[#list + 1] = p end
    local i = 0
    return function()
      i = i + 1
      return list[i]
    end
  end

  return map
end

return M
