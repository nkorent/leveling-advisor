-- The quest tracker and the world map are never written to (0.7.0 global constraints): nothing in
-- the addon moves, hooks or reparents ObjectiveTrackerFrame or its manager, and only UI/MapPins.lua
-- (the map pins of 0.4.0) adds a data provider to the world map or acquires a pin on it; nothing
-- adds an overlay frame (the journey's line and the map pulse's ring are drawn on our own frames,
-- UI/JourneyMap.lua and UI/MapPulse.lua).
-- Our own frame anchored relative to the tracker is allowed. Nothing shows or adds a Blizzard popup
-- (StaticPopup) or calls the restricted deletes (0.9.1: the abandon confirm and the destroy prompts
-- are our own frames; DeleteCursorItem from our own click is the one delete). Nothing uses the
-- tracker's quest item buttons or their protected UseQuestLogSpecialItem (1.1.0: the quest item
-- beside the section is our own secure button).

local ADDON = "LevelingAdvisor"

-- Every .lua file under the addon, as paths relative to it ("UI/MapPins.lua").
local function luaFiles()
  local out = {}
  local p = assert(io.popen('find "' .. ADDON .. '" -name "*.lua" -type f | sort'))
  for path in p:lines() do out[#out + 1] = path:sub(#ADDON + 2) end
  p:close()
  return out
end

local function read(rel)
  local f = assert(io.open(ADDON .. "/" .. rel, "r"))
  local s = f:read("*a")
  f:close()
  return s
end

-- { pattern, what, allowed file (or nil) }
local RULES = {
  { "ObjectiveTrackerFrame%s*:%s*SetPoint", "moves the quest tracker" },
  { "ObjectiveTrackerFrame%s*:%s*ClearAllPoints", "moves the quest tracker" },
  { ":%s*SetParent%s*%(%s*ObjectiveTrackerFrame", "puts a frame inside the quest tracker" },
  { "hooksecurefunc%s*%(%s*ObjectiveTrackerFrame", "hooks the quest tracker" },
  { "hooksecurefunc%s*%(%s*ObjectiveTrackerManager", "hooks the quest tracker's manager" },
  { "AddDataProvider", "adds a world map data provider", "UI/MapPins.lua" },
  { "AcquirePin", "acquires a world map pin", "UI/MapPins.lua" },
  { "AddOverlayFrame", "adds a world map overlay frame" },
  -- 0.9.1 (abandon, destroy): our own frames only; the restricted delete calls never
  { "StaticPopup_Show", "shows a Blizzard popup" },
  { "StaticPopupDialogs", "adds a Blizzard popup" },
  { "C_Item%.DeleteItem", "calls a restricted delete" },
  { "ConfirmDeleteItem", "calls a restricted delete" },
  -- 1.1.0 (the quest item button): our own secure button, never the tracker's item buttons
  { "QuestObjectiveItemButton", "uses the quest tracker's item buttons" },
  { "UseQuestLogSpecialItem", "calls the tracker's protected item use" },
}

-- The rule hits of source src in file rel: { "rel:line  what" }.
local function hits(rel, src)
  local out = {}
  local n = 0
  for line in (src .. "\n"):gmatch("([^\n]*)\n") do
    n = n + 1
    for _, r in ipairs(RULES) do
      if line:find(r[1]) and r[3] ~= rel then out[#out + 1] = string.format("%s:%d  %s", rel, n, r[2]) end
    end
  end
  return out
end

describe("the quest tracker and the world map stay untouched", function()
  it("no file moves, hooks or reparents the tracker, or adds to the map or acquires a pin outside UI/MapPins.lua", function()
    local files = luaFiles()
    assert.is_true(#files > 40)
    local found = {}
    for _, rel in ipairs(files) do
      for _, h in ipairs(hits(rel, read(rel))) do found[#found + 1] = h end
    end
    assert(#found == 0, "writes to Blizzard's tracker or map:\n" .. table.concat(found, "\n"))
  end)

  it("the scan sees each forbidden call, spaced or not; an anchor on the tracker is fine", function()
    local src = table.concat({
      "ObjectiveTrackerFrame:SetPoint('TOP')",
      "ObjectiveTrackerFrame : ClearAllPoints()",
      "f:SetParent(ObjectiveTrackerFrame)",
      "hooksecurefunc( ObjectiveTrackerFrame, 'Update', fn)",
      "hooksecurefunc(ObjectiveTrackerManager, 'UpdateAll', fn)",
      "WorldMapFrame:AddDataProvider(p)",
      "WorldMapFrame:AddOverlayFrame('X')",
      "WorldMapFrame:AcquirePin('T')",
      "f:SetPoint('TOPRIGHT', ObjectiveTrackerFrame, 'TOPLEFT', -10, 0)",
      "local left = ObjectiveTrackerFrame:GetLeft()",
      "StaticPopup_Show('DELETE_ITEM')",
      "StaticPopupDialogs.X = {}",
      "C_Item.DeleteItem(guid)",
      "C_Item.ConfirmDeleteItem(guid)",
      "DeleteCursorItem()",
      "CreateFrame('Button', nil, UIParent, 'QuestObjectiveItemButtonTemplate')",
      "UseQuestLogSpecialItem(index)",
      "local link, icon = GetQuestLogSpecialItemInfo(index)",
    }, "\n")
    assert.same({
      "UI/X.lua:1  moves the quest tracker",
      "UI/X.lua:2  moves the quest tracker",
      "UI/X.lua:3  puts a frame inside the quest tracker",
      "UI/X.lua:4  hooks the quest tracker",
      "UI/X.lua:5  hooks the quest tracker's manager",
      "UI/X.lua:6  adds a world map data provider",
      "UI/X.lua:7  adds a world map overlay frame",
      "UI/X.lua:8  acquires a world map pin",
      "UI/X.lua:11  shows a Blizzard popup",
      "UI/X.lua:12  adds a Blizzard popup",
      "UI/X.lua:13  calls a restricted delete",
      "UI/X.lua:14  calls a restricted delete",
      "UI/X.lua:16  uses the quest tracker's item buttons",
      "UI/X.lua:17  calls the tracker's protected item use",
    }, hits("UI/X.lua", src))
    -- the map pins' data provider and their pins are the ones allowed
    assert.same({}, hits("UI/MapPins.lua", "WorldMapFrame:AddDataProvider(p)\nmap:AcquirePin('T')"))
  end)
end)
