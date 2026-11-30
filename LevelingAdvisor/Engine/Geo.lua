local _, ns = ...

local Geo = {}
ns.Geo = Geo

local sqrt, min = math.sqrt, math.min

-- Accepts {mapID, x, y} or {mapID = , x = , y = }.
local function unpack3(p)
  if not p then return nil, nil, nil end
  return p.mapID or p[1], p.x or p[2], p.y or p[3]
end
Geo.unpackPoint = unpack3

function Geo.zoneYards(db, mapID)
  local z = mapID and db:zone(mapID)
  local y = z and z.yards
  if y and y[1] and y[2] then return y[1], y[2] end
  local d = ns.Tuning.DEFAULT_ZONE_YARDS
  return d[1], d[2]
end

-- -> continentID, cx, cy (0-1), or nil when the zone has no rect.
function Geo.continentPoint(db, mapID, x, y)
  local z = mapID and db:zone(mapID)
  local r = z and z.rect
  if not (r and z.continent and x and y) then return nil end
  return z.continent,
    r[1] + (x / 100) * (r[2] - r[1]),
    r[3] + (y / 100) * (r[4] - r[3])
end

-- The inverse of continentPoint: a continent point (0-1) as a point of zone mapID -> x, y
-- (0-100), or nil when the zone has no rect.
function Geo.fromContinent(db, mapID, cx, cy)
  local z = mapID and db:zone(mapID)
  local r = z and z.rect
  if not (r and cx and cy) or r[2] == r[1] or r[4] == r[3] then return nil end
  return (cx - r[1]) / (r[2] - r[1]) * 100, (cy - r[3]) / (r[4] - r[3]) * 100
end

-- Point (m, x, y: 0-100 on zone m) on the shown map mapID -> nx, ny (0-1), or nil: on the zone's
-- own map; on the continent the zone lies on (continentPoint: its rect there; a zone without a
-- continent is on none); and for a capital (kind "city") on a zone map of its continent where it
-- lands inside that map (Orgrimmar on Durotar). Only capitals: zone rects are bounding boxes that
-- overlap, so a neighbour's point can land inside a zone's rect. The world map's own drawings use
-- it: the Turn-in journey's line (UI/JourneyMap.lua) and the map pulse (UI/MapPulse.lua).
function Geo.mapPoint(db, mapID, m, x, y)
  if m == nil or type(x) ~= "number" or type(y) ~= "number" then return nil end
  if m == mapID then return x / 100, y / 100 end
  if type(db) ~= "table" then return nil end
  local c, cx, cy = Geo.continentPoint(db, m, x, y)
  if c == nil then return nil end
  if c == mapID then return cx, cy end
  if db:zone(m).kind ~= "city" then return nil end
  local shown = db:zone(mapID)
  if not (shown and shown.continent == c) then return nil end
  local zx, zy = Geo.fromContinent(db, mapID, cx, cy)
  if zx and zx >= 0 and zx <= 100 and zy >= 0 and zy <= 100 then return zx / 100, zy / 100 end
  return nil
end

-- Per DB, built on first use: { zones = { [continentID] = { {id, rect, area}, ... } },
-- continents = { continentID, ... } } over the live zones with a rect. Each zone list is
-- smallest rect first (equal ones by id); continents ascend. Battlegrounds are instances,
-- never a place on the continent.
local indexes = setmetatable({}, { __mode = "k" })

local function bySize(a, b)
  if a.area ~= b.area then return a.area < b.area end
  return a.id < b.id
end

local function indexOf(db)
  local index = indexes[db]
  if index then return index end
  local zones, continents = {}, {}
  for _, id in ipairs(db:zoneIDs()) do
    local z = db:zone(id)
    local r = z.rect
    if z.live and z.continent and z.kind ~= "battleground" and r and r[2] > r[1] and r[4] > r[3] then
      local list = zones[z.continent]
      if not list then
        list = {}
        zones[z.continent] = list
        continents[#continents + 1] = z.continent
      end
      list[#list + 1] = { id = id, rect = r, area = (r[2] - r[1]) * (r[4] - r[3]) }
    end
  end
  for _, list in pairs(zones) do table.sort(list, bySize) end
  table.sort(continents)
  index = { zones = zones, continents = continents }
  indexes[db] = index
  return index
end

-- The continents that have a live zone with a rect, ascending. One list per DB: read only.
function Geo.continents(db)
  return indexOf(db).continents
end

local TIE = 1e-9 -- margins closer than this are equal

-- The live zone of continentID whose rect holds the continent point (0-1) most centrally ->
-- mapID, or nil when no rect holds it. Zone rects are bounding boxes and overlap (Durotar's
-- reaches over the Barrens' Crossroads), so the zone wins where the point keeps the largest
-- margin to the rect's nearest edge, in shares of the rect's size; a tie goes to the smaller
-- rect, then the lower map ID.
function Geo.zoneAt(db, continentID, cx, cy)
  if not (continentID and cx and cy) then return nil end
  local list = indexOf(db).zones[continentID]
  if not list then return nil end
  local best, bestMargin
  for i = 1, #list do
    local r = list[i].rect
    if cx >= r[1] and cx <= r[2] and cy >= r[3] and cy <= r[4] then
      local w, h = r[2] - r[1], r[4] - r[3]
      local margin = min(cx - r[1], r[2] - cx) / w
      local my = min(cy - r[3], r[4] - cy) / h
      if my < margin then margin = my end
      if not best or margin > bestMargin + TIE then best, bestMargin = list[i].id, margin end
    end
  end
  return best
end

-- -> yards|nil, sameContinent
function Geo.distance(db, a, b)
  local m1, x1, y1 = unpack3(a)
  local m2, x2, y2 = unpack3(b)
  if not (m1 and m2 and x1 and y1 and x2 and y2) then return nil, false end

  if m1 == m2 then
    local w, h = Geo.zoneYards(db, m1)
    local dx, dy = (x2 - x1) / 100 * w, (y2 - y1) / 100 * h
    return sqrt(dx * dx + dy * dy), true
  end

  local z1, z2 = db:zone(m1), db:zone(m2)
  local c1, c2 = z1 and z1.continent, z2 and z2.continent
  local same = (c1 ~= nil and c1 == c2)
  if not same then return nil, false end
  local k1, cx1, cy1 = Geo.continentPoint(db, m1, x1, y1)
  local k2, cx2, cy2 = Geo.continentPoint(db, m2, x2, y2)
  local cont = db:continent(c1)
  if not (k1 and k2 and cont and cont.yards) then return nil, same end
  local dx = (cx2 - cx1) * cont.yards[1]
  local dy = (cy2 - cy1) * cont.yards[2]
  return sqrt(dx * dx + dy * dy), true
end
