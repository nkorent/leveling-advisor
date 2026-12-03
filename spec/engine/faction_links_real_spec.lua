-- The other faction's transports on the shipped data (1.1.1, the owner's report: a Horde
-- character in Tanaris sent to the boat from Theramore). The boats that dock only in Alliance
-- towns are Alliance links (faction 1: pipeline/poi.py ROUTE_FACTIONS), the zeppelins Horde ones
-- (faction 2). A Horde character's Turn-in route (Journey.plan), the zone route's legs
-- (Journey.legs) and the zone ranking's reach (Travel.fromPlayer) never take a faction 1 link, an
-- Alliance character's never a faction 2 one: from the departure of every such link, towards
-- where it leads. Skipped when the generated data is absent.
local H = require("spec.helpers.engine")

local FACTION = { Alliance = 1, Horde = 2 }
local RIDES = { boat = true, zeppelin = true, tram = true, portal = true }

;(H.haveData() and describe or pending)("The other faction's transports on the shipped data", function()
  local ns, db

  setup(function()
    ns = H.load()
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
  end)

  local function character(faction, mapID, x, y)
    return { faction = faction, raceMask = faction == "Horde" and 2 or 1, classFile = "WARRIOR", classMask = 1,
      level = 40, xp = 0, xpMax = 1, mapID = mapID, x = x, y = y, completed = {}, log = {}, ignored = {},
      recordedXP = {}, settings = { elite = true, dungeons = true } }
  end

  -- Every link the faction may not take: { mapID, link }, in zone ID then link order.
  local function closedTo(faction)
    local out = {}
    for _, id in ipairs(db:zoneIDs()) do
      for _, l in ipairs(db:zone(id).links or {}) do
        if ns.Eligibility.otherFaction(l.faction, FACTION[faction]) then out[#out + 1] = { id, l } end
      end
    end
    return out
  end

  -- The shipped data without the links the faction may not take: the graph it should travel on.
  local function openTo(faction)
    local data, zones = {}, {}
    for k, v in pairs(ns.Data) do data[k] = v end
    for id, z in pairs(ns.Data.zones) do
      local copy, links = {}, {}
      for k, v in pairs(z) do copy[k] = v end
      for _, l in ipairs(z.links or {}) do
        if not ns.Eligibility.otherFaction(l.faction, FACTION[faction]) then links[#links + 1] = l end
      end
      copy.links = z.links and links or nil
      zones[id] = copy
    end
    data.zones = zones
    return ns.DB.new(data)
  end

  -- Asserts each ride of `steps` (Journey's travel steps) leaves by a link of the data the
  -- faction may take: the link at the step's departure to its zone, of its kind.
  local function ridesOpen(steps, faction, what)
    for _, s in ipairs(steps) do
      if RIDES[s.kind] then
        local link
        for _, l in ipairs(db:zone(s.mapID).links or {}) do
          if l.to == s.to and l.kind == s.kind and l.x == s.x and l.y == s.y then link = l end
        end
        assert(link, what .. ": no " .. s.kind .. " link from " .. s.mapID .. " to " .. tostring(s.to))
        assert.is_false(ns.Eligibility.otherFaction(link.faction, FACTION[faction]),
          what .. ": " .. s.kind .. " from " .. s.mapID .. " to " .. s.to)
      end
    end
  end

  -- A quest whose turn-in is in zone mapID (a point there), else nil.
  local function turnInIn(mapID)
    for _, id in ipairs(db:questIDs()) do
      local t = db:quest(id).turnIn
      if t and t.mapID == mapID and t.x and t.y then return id end
    end
    return nil
  end

  it("tags the boats that dock only in Alliance towns as Alliance's, the zeppelins as the Horde's", function()
    local boats, zeppelins = {}, {}
    for _, id in ipairs(db:zoneIDs()) do
      for _, l in ipairs(db:zone(id).links or {}) do
        if l.kind == "boat" and l.faction == 1 then boats[#boats + 1] = id .. ">" .. l.to end
        if l.kind == "zeppelin" then zeppelins[#zeppelins + 1] = l.faction end
        if l.kind == "boat" then assert.is_true(l.faction == nil or l.faction == 1, id .. ">" .. l.to) end
      end
    end
    -- Menethil Harbor - Theramore; Menethil - Southshore - Auberdine; Rut'theran - Auberdine;
    -- Stormwind - Auberdine (Hillsbrad 1424, Wetlands 1437, Teldrassil 1438, Darkshore 1439,
    -- Dustwallow Marsh 1445, Stormwind City 1453)
    assert.same({ "1424>1439", "1437>1445", "1437>1424", "1438>1439", "1439>1438", "1439>1437", "1439>1453",
      "1445>1437", "1453>1439" }, boats)
    assert.same({ 2, 2, 2, 2, 2, 2 }, zeppelins)
  end)

  for _, faction in ipairs({ "Horde", "Alliance" }) do
    describe(faction, function()
      it("the zone ranking's reach is the one without the other faction's links, from every zone", function()
        local open = openTo(faction)
        for _, id in ipairs(db:zoneIDs()) do
          local s = character(faction, id, 50, 50)
          assert.same(ns.Travel.fromPlayer(open, s), ns.Travel.fromPlayer(db, s), faction .. " from " .. id)
        end
      end)

      it("the legs and the Turn-in route from the other faction's docks never ride its links", function()
        local closed = closedTo(faction)
        assert.is_true(#closed >= 6)
        for _, c in ipairs(closed) do
          local mapID, l = c[1], c[2]
          local what = faction .. " at " .. mapID .. " (" .. l.label .. ")"
          local s = character(faction, mapID, l.x, l.y)
          local steps = ns.Journey.legs(db, s, { mapID, l.x, l.y }, ns.Travel.arrivalPoint(db, l.to, mapID, l.kind))
          ridesOpen(steps or {}, faction, what .. ", legs")
          local quest = turnInIn(l.to)
          if quest then
            s.log[quest] = { complete = true }
            local plan = ns.Journey.plan(db, s, {})
            ridesOpen(plan and plan.steps or {}, faction, what .. ", Turn-in route")
          end
        end
      end)
    end)
  end
end)
