local _, ns = ...; ns.UI = ns.UI or {}; ns.UI.Upgrades = ns.UI.Upgrades or {}

-- Quest rewards that are upgrades for the player (1.6.0, the owner: "kod svakog questa na ruti
-- oznaci nagradu koja je za tebe upgrade"). An item is an upgrade when:
--   * the player can wear it: its armor type is the best their class wears at their level (cloth,
--     leather, mail, plate; a cloak, a ring, a neck or a trinket is any class's), or its weapon a
--     type the class uses, at their level or below (its required level);
--   * its stats suit the class: a warrior or a rogue skips an item of intellect, spirit or spell
--     power with none of strength, agility, attack power, hit or crit; a mage, a priest or a
--     warlock skips the other way round; the hybrids and the hunter take either. Stamina suits all;
--   * it beats what the player wears there: a weapon by its damage per second, anything else by
--     its item level. Two slots (rings, trinkets, a dual wielder's one-handers) are compared with
--     the weaker of the two; an empty slot loses to anything.
-- Item data comes from the client (GetItemInfo, GetItemStats) and may arrive later: an item not
-- loaded yet is asked for and counts as no upgrade until GET_ITEM_INFO_RECEIVED; the section is
-- then redrawn. Every client API is optional.
--   Upgrades.check(item) -> upgrade (bool), slot name, the item's info
--   Upgrades.best(items) -> the upgrade among items with the most gain (its index, item), or nil
--   Upgrades.forQuest(db, questID) -> the best upgrade among the quest's data rewards (its item
--     ID and info), or nil
local Upgrades = ns.UI.Upgrades
local call, number = ns.Util.call, ns.Util.readableNumber

-- Armor subclasses (Enum.ItemArmorSubclass) and weapon subclasses (Enum.ItemWeaponSubclass).
local CLOTH, LEATHER, MAIL, PLATE, SHIELD, MISC = 1, 2, 3, 4, 6, 0
local W = { AXE1 = 0, AXE2 = 1, BOW = 2, GUN = 3, MACE1 = 4, MACE2 = 5, POLE = 6, SWORD1 = 7, SWORD2 = 8,
  STAFF = 10, FIST = 13, DAGGER = 15, THROWN = 16, XBOW = 18, WAND = 19 }
local ARMOR, WEAPON = 4, 2 -- item classes

-- The best armor each class wears: { below level 40, from 40 }.
local ARMOR_OF = {
  WARRIOR = { MAIL, PLATE }, PALADIN = { MAIL, PLATE }, HUNTER = { LEATHER, MAIL }, SHAMAN = { LEATHER, MAIL },
  ROGUE = { LEATHER, LEATHER }, DRUID = { LEATHER, LEATHER },
  MAGE = { CLOTH, CLOTH }, PRIEST = { CLOTH, CLOTH }, WARLOCK = { CLOTH, CLOTH },
}
local SHIELDS = { WARRIOR = true, PALADIN = true, SHAMAN = true }
local function set(...)
  local t = {}
  for _, v in ipairs({ ... }) do t[v] = true end
  return t
end
-- The weapon types each class uses (the classic trainers').
local WEAPONS_OF = {
  WARRIOR = set(W.AXE1, W.AXE2, W.BOW, W.GUN, W.MACE1, W.MACE2, W.POLE, W.SWORD1, W.SWORD2, W.STAFF, W.FIST, W.DAGGER,
    W.THROWN, W.XBOW),
  PALADIN = set(W.AXE1, W.AXE2, W.MACE1, W.MACE2, W.POLE, W.SWORD1, W.SWORD2),
  HUNTER = set(W.AXE1, W.AXE2, W.BOW, W.GUN, W.POLE, W.SWORD1, W.SWORD2, W.STAFF, W.FIST, W.DAGGER, W.THROWN, W.XBOW),
  ROGUE = set(W.BOW, W.GUN, W.MACE1, W.SWORD1, W.FIST, W.DAGGER, W.THROWN, W.XBOW),
  SHAMAN = set(W.AXE1, W.AXE2, W.MACE1, W.MACE2, W.STAFF, W.FIST, W.DAGGER),
  DRUID = set(W.MACE1, W.MACE2, W.STAFF, W.FIST, W.DAGGER),
  MAGE = set(W.SWORD1, W.STAFF, W.DAGGER, W.WAND),
  PRIEST = set(W.MACE1, W.STAFF, W.DAGGER, W.WAND),
  WARLOCK = set(W.SWORD1, W.STAFF, W.DAGGER, W.WAND),
}
local PHYSICAL = set("WARRIOR", "ROGUE")
local CASTER = set("MAGE", "PRIEST", "WARLOCK")

-- Equip locations and the inventory slots they fill (one-handers: the main hand, and the off hand
-- for a dual wielder).
local SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
  INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
  INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 },
}
Upgrades.SLOTS = SLOTS
-- the slot's name, as the client words it (INVTYPE_* global strings)
local function slotName(equipLoc)
  local s = rawget(_G, equipLoc)
  return type(s) == "string" and s or equipLoc
end

local cache = {} -- item (ID or link) -> its info; false while asked for
local waiting = false -- an item was asked for: GET_ITEM_INFO_RECEIVED redraws

local function statsOf(link)
  local C = C_Item
  local s = type(C) == "table" and call(C.GetItemStats, link) or nil
  if type(s) ~= "table" then s = call(GetItemStats, link) end
  return type(s) == "table" and s or {}
end

-- The client's info of an item (an ID or a link): { equipLoc, ilvl, minLevel, classID, subclassID,
-- dps, stats, icon, name, link }, or nil while it is not loaded (asked for).
function Upgrades.info(item)
  if item == nil then return nil end
  local c = cache[item]
  if c then return c end
  local C = C_Item
  local get = type(C) == "table" and type(C.GetItemInfo) == "function" and C.GetItemInfo or GetItemInfo
  local name, link, _, ilvl, minLevel, _, _, _, equipLoc, icon, _, classID, subclassID = call(get, item)
  if type(name) ~= "string" or type(link) ~= "string" then
    if c == nil then
      cache[item] = false
      waiting = true
      if type(C) == "table" then call(C.RequestLoadItemDataByID, item) end
    end
    return nil
  end
  local stats = statsOf(link)
  local dps = number(stats.ITEM_MOD_DAMAGE_PER_SECOND_SHORT)
  local info = { name = name, link = link, ilvl = number(ilvl) or 0, minLevel = number(minLevel) or 0,
    equipLoc = equipLoc, icon = icon, classID = number(classID), subclassID = number(subclassID), dps = dps,
    stats = stats }
  cache[item] = info
  return info
end

local function playerClass()
  local _, file = call(UnitClass, "player")
  return type(file) == "string" and file or nil
end

local function playerLevel() return number(call(UnitLevel, "player")) or 1 end

-- Whether the class can wear item info at level.
local function wearable(info, class, level)
  if info.minLevel > level then return false end
  if info.classID == ARMOR then
    local sub = info.subclassID
    if sub == MISC or info.equipLoc == "INVTYPE_CLOAK" then return true end
    if sub == SHIELD then return SHIELDS[class] == true end
    local best = ARMOR_OF[class]
    return best ~= nil and sub == best[level >= 40 and 2 or 1]
  elseif info.classID == WEAPON then
    local uses = WEAPONS_OF[class]
    return uses ~= nil and uses[info.subclassID] == true
  end
  return false
end

local function has(stats, ...)
  for _, k in ipairs({ ... }) do
    if (number(stats[k]) or 0) > 0 then return true end
  end
  return false
end

-- Whether item info's stats suit the class.
local function suits(info, class)
  local s = info.stats
  local physical = has(s, "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT",
    "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_CRIT_RATING_SHORT")
  local magic = has(s, "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_SPELL_POWER_SHORT")
  if PHYSICAL[class] and magic and not physical then return false end
  if CASTER[class] and physical and not magic then return false end
  return true
end

-- What decides between two items of a slot: a weapon's damage per second, else the item level.
local function value(info)
  if info.classID == WEAPON and info.dps then return info.dps end
  return info.ilvl
end

-- The weakest of the slots' worn items: its value (0 for an empty slot), or nil while one is not loaded.
local function weakestWorn(slots, info)
  local low
  for _, slot in ipairs(slots) do
    local link = call(GetInventoryItemLink, "player", slot)
    local v = 0
    if type(link) == "string" then
      local worn = Upgrades.info(link)
      if not worn then return nil end
      -- a one-hander against the off hand: only while the player wields a weapon there (dual wield)
      if slot == 17 and info.equipLoc == "INVTYPE_WEAPON" and worn.classID ~= WEAPON then v = nil else v = value(worn) end
    elseif slot == 17 and info.equipLoc == "INVTYPE_WEAPON" then
      v = nil -- no off-hand weapon: the one-hander is for the main hand
    end
    if v ~= nil and (low == nil or v < low) then low = v end
  end
  return low or 0
end

-- -> whether item (an ID or a link) is an upgrade for the player, the slot's name, its info, and the gain.
function Upgrades.check(item)
  local info = Upgrades.info(item)
  if not info then return false end
  local slots = SLOTS[info.equipLoc]
  local class = playerClass()
  if not (slots and class) then return false end
  if not (wearable(info, class, playerLevel()) and suits(info, class)) then return false end
  -- a two-hander for a dual wielder: no
  if info.equipLoc == "INVTYPE_2HWEAPON" then
    local off = call(GetInventoryItemLink, "player", 17)
    local offInfo = type(off) == "string" and Upgrades.info(off)
    if offInfo and offInfo.classID == WEAPON then return false end
  end
  local worn = weakestWorn(slots, info)
  if worn == nil then return false end
  local gain = value(info) - worn
  return gain > 0, slotName(info.equipLoc), info, gain
end

-- The upgrade with the most gain among items (a list of IDs or links): its index and item, or nil.
function Upgrades.best(items)
  local bestI, bestGain
  for i, item in ipairs(type(items) == "table" and items or {}) do
    local up, _, _, gain = Upgrades.check(item)
    if up and (bestGain == nil or gain > bestGain) then bestI, bestGain = i, gain end
  end
  if bestI then return bestI, items[bestI] end
  return nil
end

-- The best upgrade among quest questID's data rewards (its choices, then its fixed items): the item
-- ID and its info, or nil.
function Upgrades.forQuest(db, questID)
  local q = type(db) == "table" and db:quest(questID)
  local r = type(q) == "table" and q.rewards
  if type(r) ~= "table" then return nil end
  local ids = {}
  for _, list in ipairs({ r.choice, r.fixed }) do
    for _, e in ipairs(type(list) == "table" and list or {}) do
      local id = type(e) == "table" and e[1] or e
      if type(id) == "number" then ids[#ids + 1] = id end
    end
  end
  local i, id = Upgrades.best(ids)
  if not i then return nil end
  return id, Upgrades.info(id)
end

-- The gear changed or an item arrived: what was compared is compared again.
Upgrades.version = 0 -- bumped when what was compared may differ (the section's cards read it)
local function redraw()
  Upgrades.version = Upgrades.version + 1
  local S = ns.UI.Section
  if type(S) == "table" and type(S.refresh) == "function" then ns.Util.safe(S.refresh) end
end

ns.Events.on("PLAYER_EQUIPMENT_CHANGED", redraw)
ns.Events.on("GET_ITEM_INFO_RECEIVED", function()
  -- the items asked for may be in now: forget the ones still missing, so they are asked again
  if not waiting then return end
  waiting = false
  for k, v in pairs(cache) do
    if v == false then cache[k] = nil end
  end
  redraw()
end)
