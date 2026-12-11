-- The owner's report (1.1.1): a Horde character of about level 46 in Tanaris was told to take the
-- boat to Wetlands (from Theramore, the Alliance's) and sent elsewhere with no word on why. On the
-- shipped data through the whole addon (Advisor, Plan, PlanRoute, PlanLegs, Guide, Section): a
-- level 46 Orc Warrior in Gadgetzan who has done every Horde quest up to level 44 and every Tanaris
-- quest up to level 48, no flight point known, no Hearthstone. Tanaris counts one quest for a 46
-- (fewer than Tuning.HERE_MIN_QUESTS; its next ones are orange: yellow at 47), so the route leads
-- to the Hinterlands; the way there is the Horde's (the zeppelin from Durotar), and the section
-- says why the guide leaves Tanaris.
-- Skipped without the data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local TANARIS, HINTERLANDS, DUSTWALLOW, WETLANDS = 1446, 1425, 1445, 1437
local FERALAS = 1444

local function copy(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = copy(v) end
  return out
end

;(H.haveData() and describe or pending)("A Horde character in Tanaris (the owner's report), on the shipped data", function()
  local ns, env, fake, A, Guide, db, state, done

  local function load()
    ns, env, fake = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    A, Guide = ns.Advisor, ns.UI.Guide
    A.db = db
    -- every Horde (or both) Orc Warrior quest up to level 44, every Tanaris one up to 48, and
    -- their prerequisites; repeatables are never flagged completed by the client
    done = {}
    local function complete(id, depth)
      if done[id] or depth > 30 then return end
      done[id] = true
      local q = db:quest(id)
      if not q then return end
      for _, p in ipairs(q.prereq.all) do complete(p, depth + 1) end
      if q.prereq.any[1] then complete(q.prereq.any[1], depth + 1) end
    end
    local allows = ns.Eligibility.maskAllows
    for _, id in ipairs(db:questIDs()) do
      local q = db:quest(id)
      local horde = (q.faction == 2 or q.faction == 3) and allows(q.raceMask, 2) and allows(q.classMask, 1)
      -- Feralas a little further (1.9.0: The Gordunni Scroll, a quest that starts from an item, opens
      -- a chain there that would outrank the Hinterlands)
      -- and The Ancient Egg (4787, level 50: nothing to fight, so a 46 takes it since 1.3.1), done:
      -- Tanaris keeps one quest for a 46
      if (horde and not q.repeatable and q.level and q.level <= (q.zone == TANARIS and 48 or q.zone == FERALAS and 47 or 44)) or id == 4787 then
        complete(id, 0)
      end
    end
    ns.Adapter.snapshot = function() return copy(state) end
  end

  local function at(level, mapID, x, y)
    state = { faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = level, xp = 0,
      xpMax = 1, mapID = mapID, x = x, y = y, completed = copy(done), log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true } }
    A.compute()
    fake.flush()
    return Guide.target()
  end

  it("level 46 in Gadgetzan: the zeppelin from Durotar, never the boat from Theramore", function()
    load()
    local t = at(46, TANARIS, 51, 28)
    assert.equal(HINTERLANDS, ns.UI.Model.topZone(A.last.rec).mapID)
    local plan = A.routePlan()
    assert.equal(HINTERLANDS, plan.mapID)
    for _, l in ipairs(plan.legs) do
      assert.are_not.equal(DUSTWALLOW, l.mapID, "a leg from Theramore")
      assert.are_not.equal(WETLANDS, l.to, "a leg to Menethil Harbor")
    end
    assert.same({ "zeppelin", 1411, 1420 }, { plan.legs[1].kind, plan.legs[1].mapID, plan.legs[1].to })
    assert.equal("Take the zeppelin to Tirisfal Glades", t.label)
    assert.equal("Take the zeppelin to Tirisfal Glades", ns.UI.Section.frame.title:GetText())
    assert.same({}, env.errors)
  end)

  it("says why the guide leaves Tanaris: one quest left for a 46, more at 47", function()
    load()
    at(46, TANARIS, 51, 28)
    assert.same({ mapID = TANARIS, quests = 1, moreAt = 47 }, A.last.rec.here)
    local why = ns.UI.Section.frame.why
    assert.is_true(fake.visible(why))
    assert.equal("Tanaris: only 1 quest left for your level, more at level 47", why:GetText())
    assert.same({}, env.errors)
  end)
end)
