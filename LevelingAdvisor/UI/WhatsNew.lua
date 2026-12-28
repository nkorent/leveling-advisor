local _, ns = ...
local Style = ns.UI.Style
local L, Locale = ns.L, ns.Locale

-- "What's new" (1.12.0; the owner, 2026-12-13: a window that says in plain words what an update
-- changed, the first time the player logs in after it).
--   * NEWS: the releases worth telling, newest first, each with its items (a title and a text).
--     A release's items are written when it is made: short, plain sentences about what the player
--     gets, not how it is built.
--   * The window shows once per account and version (LevelingAdvisorDB.newsSeen), SHOW_DELAY s
--     after the player enters the world, with the items of every release newer than the one last
--     seen (MAX_ITEMS at most, the newest first). A new install sees the welcome window instead
--     (UI/Tour.lua) and starts with the news seen. Never in combat (it waits for the fight's end)
--     and not while the tour runs.
--   * /advisor news shows the latest items again (Core/Slash.lua).
--   * The window is a stock frame of the game (1.13.1, buildStock below); without its template,
--     the tour's panel (Tour.kit). Escape closes either.
ns.WhatsNew = ns.WhatsNew or {}
local WhatsNew = ns.WhatsNew

local SHOW_DELAY = 6 -- s after the player enters the world (after the welcome's 4)
local MAX_ITEMS = 6
local WIDTH = 520

local NEWS = {
  { "1.15.0", {
    { L["More quests, and better places for them"],
      L["The quest data was rebuilt from newer sources. The guide now knows more quests, above all in Mount Hyjal, and leads you to where most of a quest's creatures stand near the quest giver, not to a single one somewhere on the map. Quests that end with an event or a place to reach now have that place too."] },
    { L["The optimised route was updated"],
      L["The optimised route follows a newer order of steps, with fewer changes of zone on the way to level 60. It also no longer waits several levels for a single quest that is given later than the route expected."] },
  } },
  { "1.14.2", {
    { L["Quest places from the game's map"],
      L["For some quests, many of them in Mount Hyjal, the addon's data has no place for the objective, so the guide could only say where to pick the quest up and hand it in. Once such a quest is in your log, the guide now leads you to the place the game's own map shows for it, and to the turn-in after that."] },
  } },
  { "1.14.1", {
    { L["The needed item comes first"],
      L["Some quests need an item that the quest log does not list, such as the remains you bury in Marla's Last Wish. The guide now leads you to that item first, and only then to the place where you use it."] },
  } },
  { "1.14.0", {
    { L["Quest where you want"],
      L["On the main page, All zones and dungeons lists every zone and dungeon, not only the recommended ones. Open a zone and click Guide me here: the guide leads you there and through its quests. Open a dungeon and click Pick up its quests to add them to your route. Recommended guide hands the choice of zones back to the guide."] },
  } },
  { "1.13.1", {
    { L["A better-looking news window"],
      L["This window now uses the game's own window frame, with its metal border, title bar and close button, and shows the news on a dark panel. You can drag it by its frame."] },
  } },
  { "1.13.0", {
    { L["Your route on the map, numbered"],
      L["With the world map open, the guide now draws your route through the current step and the next ones. Each stop carries the same number as in the Next list, and gold dots show the walk between the stops where the addon knows the ground."] },
    { L["Roomier next steps"],
      L["The Next list under the minimap now reads like the game's own quest tracker: the label has its own line, each step uses the full width, the steps stand apart, and what to do is a dashed line under the quest's name."] },
    { L["Cliffs count on the route"],
      L["The route used to measure every walk inside a zone in a straight line, so a quest giver on top of a cliff looked close when the way up was half the zone long. It now knows how far the walk really is, and goes to such places when you are near the way up."] },
  } },
  { "1.12.0", {
    { L["News after every update"],
      L["From now on this window opens once after each update and tells you in plain words what changed. To read it again, type /advisor news."] },
    { L["Less walking on the optimised route"],
      L["Inside each zone, the optimised route now puts its steps in the order with the least walking, so you return to the same quest giver less often. The quests are the same; only their order changed."] },
    { L["Lighter on your computer"],
      L["The advisor used to work out its whole recommendation again after every kill that counted for a quest, which could make the game stutter. It now does that work only when something that matters changes: a quest taken, finished or handed in, a new level or a new zone."] },
    { L["Your next steps, and why"],
      L["The guide page of the book now lists your next steps, each with its number, and says why the current step comes now. The button How the guide works explains every switch in plain words."] },
    { L["Finished quests are handed in before you leave"],
      L["A quest you have finished gets its own line under the current step when its hand-in is in the zone you are in, or close to your way. You no longer leave a zone with a finished quest in your log."] },
  } },
  { "1.11.0", {
    { L["A zone is finished before you move on"],
      L["The optimised route now keeps you in a zone until your quests there are done and handed in. It no longer sends you across the world for a single quest."] },
    { L["Vendor stops"],
      L["When your bags are almost full or your gear is badly worn, the guide leads you to a vendor near your way. You can turn this off in the options."] },
    { L["Kills along the way"],
      L["If creatures for one of your quests stand near your way, the current step shows a line for them. You kill them in passing instead of coming back later."] },
  } },
  { "1.10.0", {
    { L["Fewer, better dungeon trips"],
      L["The optimised route leaves for a dungeon only when its quests are worth the trip, and picks up that dungeon's quests while you are in their zones anyway."] },
  } },
  { "1.9.0", {
    { L["The optimised route"],
      L["A fixed route for your race and class from level 1 to 60, step by step. Turn it on on the guide page, or type /advisor route on."] },
  } },
}

-- "1.13.0" as a number that orders versions; 0 for anything else.
local function rank(v)
  local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)")
  if not a then return 0 end
  return a * 1000000 + b * 1000 + c
end

-- WhatsNew.since(seen) -> items, version
--   The items ({ title, text }) of the releases newer than version `seen` (nil: all), the newest
--   release first, MAX_ITEMS at most; and the newest release's version. A new list.
function WhatsNew.since(seen)
  local floor, out = rank(seen), {}
  for _, release in ipairs(NEWS) do
    if rank(release[1]) > floor then
      for _, item in ipairs(release[2]) do
        if #out < MAX_ITEMS then out[#out + 1] = item end
      end
    end
  end
  return out, NEWS[1][1]
end

local frame

-- 1.13.1 (the owner, 2026-12-13: "volio bi da bude teksture i tih boja i background windowa kao i
-- recimo player-codex to ima"): the window is a stock frame of the game, as Player Codex's are:
-- PortraitFrameTemplate (the metal frame, the title strip, the red close button, the near-black
-- ground) with our logo for a portrait, the news in an InsetFrameTemplate well (titles in gold,
-- text in white) and a stock button under it. Nothing of the frame is drawn by us. Without the
-- template (no PortraitFrameMixin, or no SetTitle on the frame made) the tour's panel is used, as
-- before.
local NAME = "LevelingAdvisorWhatsNew"
local LOGO = "Interface\\AddOns\\LevelingAdvisor\\Media\\Logo"
local EDGE, HEAD, WELL_PAD, ITEM_GAP, BUTTON_H = 12, 64, 14, 16, 22

-- The stock frame's texts under each other in its well, and the height that holds them.
local function fitStock(f)
  local y, first = WELL_PAD, true
  for _, pair in ipairs(f.items) do
    if pair[1]:IsShown() then
      if not first then y = y + ITEM_GAP end
      first = false
      for k = 1, 2 do
        local fs = pair[k]
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", f.Well, "TOPLEFT", WELL_PAD, -y)
        y = y + math.ceil(ns.Util.readableNumber(fs:GetStringHeight()) or 0) + (k == 1 and 4 or 0)
      end
    end
  end
  f.Well:SetHeight(y + WELL_PAD)
  f:SetHeight(HEAD + y + WELL_PAD + 8 + BUTTON_H + EDGE)
end

local function buildStock()
  -- the template's mixin is a global of the client (Blizzard_SharedXML/PortraitFrame.lua): without
  -- it no frame is made here, so the tour's panel takes the name
  if type(PortraitFrameMixin) ~= "table" then return nil end
  local ok, f = pcall(CreateFrame, "Frame", NAME, UIParent, "PortraitFrameTemplate")
  if not ok or type(f) ~= "table" or type(f.SetTitle) ~= "function" then return nil end
  f:Hide()
  f:SetWidth(WIDTH)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:SetTitle(L["What's new in Leveling Advisor"])
  ns.Util.method(f, "SetPortraitToAsset", LOGO)
  -- our own close: the template's calls HideUIPanel, which refuses in combat
  if type(f.CloseButton) == "table" then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, NAME) end
  f.version = Style.text(f, "GameFontNormalLarge", Style.GOLD)
  f.version:SetPoint("TOPLEFT", f, "TOPLEFT", 66, -34)
  local well = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
  well:SetPoint("TOPLEFT", f, "TOPLEFT", EDGE, -HEAD)
  well:SetPoint("TOPRIGHT", f, "TOPRIGHT", -EDGE, -HEAD)
  f.Well = well
  f.items = {}
  for i = 1, MAX_ITEMS do
    local pair = { Style.text(well, "GameFontNormalLarge", Style.GOLD), Style.text(well, "GameFontHighlight") }
    for k = 1, 2 do
      pair[k]:SetWidth(WIDTH - 2 * EDGE - 2 * WELL_PAD)
      pair[k]:SetWordWrap(true)
    end
    f.items[i] = pair
  end
  f.close = Style.button(f, L["Got it"], 120)
  f.close:SetScript("OnClick", function() f:Hide() end)
  Style.tooltip(f.close, L["Got it"], L["Closes this window."])
  f.close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -EDGE, EDGE)
  f.laFit = fitStock
  return f
end

local function build()
  local stock = buildStock()
  if stock then return stock end
  local kit = ns.Tour.kit
  local f = kit.panel(NAME, WIDTH, 28, 24)
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  f.title = kit.text(f, "GameFontNormalHuge", Style.GOLD)
  f.title:SetText(L["What's new in Leveling Advisor"])
  f.version = kit.text(f, "GameFontHighlight", kit.DIM, 4)
  f.items = {}
  for i = 1, MAX_ITEMS do
    f.items[i] = { kit.text(f, "GameFontNormalLarge", Style.GOLD, 16), kit.text(f, "GameFontHighlightMedium", nil, 4) }
  end
  f.close = kit.button(f, L["Got it"], L["Closes this window."], function() f:Hide() end, 120)
  f.close:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", f.laPadX, f.laPadY)
  f.laFit = kit.fit
  return f
end

-- WhatsNew.show(seen) -> true when the window shows
--   The items newer than version `seen` (nil: the latest ones). Not in combat, not while the tour
--   runs, not without the tour's panel (an update applied with a /reload only) or without items.
function WhatsNew.show(seen)
  local Tour = ns.Tour
  if type(Tour) ~= "table" or type(Tour.kit) ~= "table" or Tour.active() or ns.Util.inCombat() then return false end
  local items = WhatsNew.since(seen)
  if #items == 0 then return false end
  frame = frame or build()
  frame.version:SetText(Locale.format("Version %s", tostring(ns.VERSION)))
  for i, pair in ipairs(frame.items) do
    local item = items[i]
    for k = 1, 2 do
      pair[k]:SetText(item and item[k] or "")
      pair[k]:SetShown(item ~= nil)
    end
  end
  frame.laFit(frame)
  frame:Show()
  return true
end

---------------------------------------------------------------------------
-- Once after an update.
---------------------------------------------------------------------------
local pending = false -- due, waiting for the delay or the end of a fight

local function once()
  local db = ns.db
  if not pending or type(db) ~= "table" then return end
  if ns.Util.inCombat() then return end -- PLAYER_REGEN_ENABLED tries again
  pending = false
  WhatsNew.show(db.newsSeen)
  db.newsSeen = ns.VERSION
end

local entered = false
ns.Events.on("PLAYER_ENTERING_WORLD", function()
  local db = ns.db
  if entered or type(db) ~= "table" then return end
  entered = true
  if not db.tourSeen then
    db.newsSeen = ns.VERSION -- a new install: the welcome window says it all
    return
  end
  if db.newsSeen == ns.VERSION then return end
  pending = true
  if not ns.Util.after(SHOW_DELAY, once) then once() end
end)

ns.Events.on("PLAYER_REGEN_ENABLED", once)

Style.onFontScale(function()
  if frame and frame:IsShown() then frame.laFit(frame) end
end)
