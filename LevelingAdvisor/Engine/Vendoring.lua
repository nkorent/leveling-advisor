local _, ns = ...

-- Selling and repairing (1.11.0; the owner, 2026-12-13): when the character should see a vendor
-- and which one is on the way. Pure: no WoW globals. The vendors are the data's (DB:vendors,
-- Data/Vendors.lua).
--   * Due: the bags have Tuning.VENDOR_BAGS_FREE free slots or fewer (state.bagsFree: sell), or
--     the most worn piece of gear is at VENDOR_DURABILITY of its durability or less
--     (state.durability, 0-1: repair). Neither is known without the client's answer (nil).
--   * The stop: while one is due, a vendor the character passes anyway is visited first: one in the
--     city they stand in, or within VENDOR_NEAR_YARDS in any other zone; once it is urgent
--     (VENDOR_BAGS_URGENT free slots or fewer, VENDOR_DURABILITY_URGENT or less), any in the zone
--     they stand in. For a repair only a vendor who repairs counts; to sell, one who repairs is
--     taken when it is no farther than VENDOR_REPAIRER_EXTRA yards more.
--   * state.vendorSeen ("sell" | "repair": the kind of vendor whose window the character opened
--     while it was due, Core/Advisor.lua) ends the stop: what they kept, they keep.
local Vendoring = {}
ns.Vendoring = Vendoring

local FACTION = { Alliance = 1, Horde = 2 }

-- What is due: { sell, repair, urgent } or nil.
function Vendoring.due(state)
  local T = ns.Tuning
  local free, worn = state.bagsFree, state.durability
  local sell = type(free) == "number" and free <= T.VENDOR_BAGS_FREE
  local repair = type(worn) == "number" and worn <= T.VENDOR_DURABILITY
  if not (sell or repair) then return nil end
  return { sell = sell, repair = repair,
    urgent = (sell and free <= T.VENDOR_BAGS_URGENT) or (repair and worn <= T.VENDOR_DURABILITY_URGENT) }
end

-- The vendor to visit now (the rule above) and what for ("sell" | "repair" | "both"), or nil.
function Vendoring.stop(db, state)
  local due = Vendoring.due(state)
  if not (due and state.mapID and state.x and state.y) then return nil end
  local seen = state.vendorSeen
  if seen == "repair" or (seen == "sell" and not due.repair) then return nil end
  local T = ns.Tuning
  local side, here = FACTION[state.faction], { state.mapID, state.x, state.y }
  local any, anyYards, fixer, fixerYards
  for _, v in ipairs(db:vendors(state.mapID)) do
    if v.faction == 3 or v.faction == side then
      local yards = ns.Geo.distance(db, here, { v.mapID, v.x, v.y })
      if yards and (anyYards == nil or yards < anyYards) then any, anyYards = v, yards end
      if yards and v.repairs and (fixerYards == nil or yards < fixerYards) then fixer, fixerYards = v, yards end
    end
  end
  local v, yards = fixer, fixerYards
  if not due.repair and any and not (fixer and fixerYards <= anyYards + T.VENDOR_REPAIRER_EXTRA) then
    v, yards = any, anyYards
  end
  if not v then return nil end
  local zone = db:zone(state.mapID)
  local city = type(zone) == "table" and zone.kind == "city"
  if not (city or yards <= T.VENDOR_NEAR_YARDS or due.urgent) then return nil end
  local what = due.repair and due.sell and "both" or due.repair and "repair" or "sell"
  if what ~= "sell" and not v.repairs then what = "sell" end
  return v, what
end
