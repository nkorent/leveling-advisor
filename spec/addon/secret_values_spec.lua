-- Secret values (the client hides some values from addons): the live quest objectives and the
-- recorder's and the map pins' reads of GUIDs, positions and ids are read through the readable
-- helpers (Util.readable, Util.readableNumber), never compared or measured as they come.
-- A secret is simulated by value: issecretvalue says so for the marked ones, as it does on the
-- client, where type() of a secret still gives its real type.
local ui = require("spec.helpers.ui")

local SECRET_TEXT, SECRET_NUMBER = "secret text", -777

describe("live quest objectives with secret values", function()
  local ns, env, fake, SECRET_LIST
  local secrets -- more values the client keeps secret, by value or identity

  -- quest 4763 has one kill objective in the data
  local function patch(d) d.quests[4763][26] = { { 1, 601, "Thistle Boar", 8 } } end

  before_each(function()
    ns, env, fake = ui.load({ state = "S18", patch = patch })
    SECRET_LIST, secrets = {}, {}
    local base = env.issecretvalue
    env.issecretvalue = function(v)
      return rawequal(v, SECRET_LIST) or v == SECRET_TEXT or v == SECRET_NUMBER or secrets[v] == true or base(v)
    end
  end)

  local function live(list)
    fake.setLog(4763, {})
    env.C_QuestLog.GetQuestObjectives = function() return list end
  end

  local function boar(n, finished)
    return { text = "Thistle Boar: " .. n .. "/8", type = "monster", numFulfilled = n, numRequired = 8,
      finished = finished or false }
  end

  describe("Adapter.liveObjectives", function()
    it("is the client's list when everything in it is readable", function()
      local list = { boar(3) }
      live(list)
      assert.equal(list, ns.Adapter.liveObjectives(4763))
    end)

    it("is nil for a secret list, without the API, or when it fails", function()
      live(SECRET_LIST)
      assert.is_nil(ns.Adapter.liveObjectives(4763))
      env.C_QuestLog = nil
      assert.is_nil(ns.Adapter.liveObjectives(4763))
      fake.setLog(4763, {})
      env.C_QuestLog.GetQuestObjectives = function() error("boom") end
      assert.is_nil(ns.Adapter.liveObjectives(4763))
    end)

    it("replaces an entry with a secret field by an empty one, the others keep their places", function()
      local first, third = boar(1), boar(3)
      local secretText = { text = SECRET_TEXT, type = "monster", numFulfilled = 2, numRequired = 8 }
      local secretCount = { text = "x", type = "monster", numFulfilled = SECRET_NUMBER, numRequired = 8 }
      live({ first, secretText, third, secretCount })
      local out = ns.Adapter.liveObjectives(4763)
      assert.equal(4, #out)
      assert.equal(first, out[1])
      assert.same({}, out[2])
      assert.equal(third, out[3])
      assert.same({}, out[4])
    end)

    it("does not change the client's list", function()
      local secretText = { text = SECRET_TEXT, type = "monster" }
      local list = { secretText }
      live(list)
      ns.Adapter.liveObjectives(4763)
      assert.equal(secretText, list[1])
    end)
  end)

  describe("QuestInfo.liveObjectives", function()
    it("reads through the same guard", function()
      local first = boar(1)
      live({ first, { text = SECRET_TEXT, type = "monster" } })
      local out = ns.UI.QuestInfo.liveObjectives(4763)
      assert.equal(first, out[1])
      assert.same({}, out[2])
      live(SECRET_LIST)
      assert.is_nil(ns.UI.QuestInfo.liveObjectives(4763))
    end)

    it("still needs the quest in the log", function()
      live({ boar(1) })
      assert.is_nil(ns.UI.QuestInfo.liveObjectives(1))
    end)
  end)

  describe("Advisor.liveActionDone", function()
    local function done() return ns.Advisor.liveActionDone(4763, "objective", 1) end

    it("sees a finished objective, and none in a secret list or entry", function()
      local list = { boar(8, true) }
      live(list)
      env.C_QuestLog.IsComplete = function() return false end
      env.C_QuestLog.IsQuestFlaggedCompleted = function() return false end
      assert.is_true(done())
      -- the same list, secret; then readable again with the text that would match it secret
      secrets[list] = true
      assert.is_false(done())
      secrets[list], secrets[list[1].text] = nil, true
      assert.is_false(done())
      secrets[list[1].text] = nil
      assert.is_true(done())
      assert.same({}, env.errors)
    end)
  end)
end)

-- The map pins and the guide read the client's positions and ids through the readable helpers.
-- The marked value is one that would match if it were read.
describe("map pins and the guide with secret values", function()
  local ns, env, fake
  local secrets

  before_each(function()
    ns, env, fake = ui.load({ state = ui.g18(), chardb = { settings = { guide = false } } })
    secrets = {}
    local base = env.issecretvalue
    env.issecretvalue = function(v) return secrets[v] == true or base(v) end
  end)

  local SPOT = { mapID = 1439, x = 37.4, y = 40.1 }

  describe("MapPins.isWaypointAt", function()
    it("matches a readable waypoint, and not one whose map or position is secret", function()
      fake.setUserWaypoint(1439, 0.374, 0.401)
      assert.is_true(ns.MapPins.isWaypointAt(SPOT))
      secrets[1439] = true
      assert.is_false(ns.MapPins.isWaypointAt(SPOT))
      secrets[1439], secrets[0.374] = nil, true
      assert.is_false(ns.MapPins.isWaypointAt(SPOT))
      secrets[0.374] = nil
      assert.is_true(ns.MapPins.isWaypointAt(SPOT))
      assert.same({}, env.errors)
    end)

    it("is false for a secret waypoint", function()
      local wp = { uiMapID = 1439, position = { x = 0.374, y = 0.401 } }
      env.C_Map.GetUserWaypoint = function() return wp end
      assert.is_true(ns.MapPins.isWaypointAt(SPOT))
      secrets[wp] = true
      assert.is_false(ns.MapPins.isWaypointAt(SPOT))
    end)
  end)

  describe("MapPins.arrivedAt", function()
    it("needs a readable player position", function()
      env.C_Map.GetPlayerMapPosition = function()
        return { GetXY = function() return 0.374, 0.401 end }
      end
      assert.is_true(ns.MapPins.arrivedAt(SPOT))
      secrets[0.374] = true
      assert.is_false(ns.MapPins.arrivedAt(SPOT))
      secrets[0.374], secrets[0.401] = nil, true
      assert.is_false(ns.MapPins.arrivedAt(SPOT))
      assert.same({}, env.errors)
    end)
  end)

  describe("MapPins.task", function()
    it("keeps a tracked quest's task only while the readable super-tracked id is that quest", function()
      local task = { actions = { { 4763, "pickup" } } }
      ns.MapPins.setTrackedTask(4763, task)
      env.C_SuperTrack.SetSuperTrackedQuestID(4763)
      assert.same(task, ns.MapPins.task())
      secrets[4763] = true
      assert.is_nil(ns.MapPins.task())
    end)
  end)

  describe("the guide's super-tracking pause", function()
    it("does not pause for a secret super-tracked id", function()
      local Guide = ns.UI.Guide
      ns.Settings.set("guide", true)
      assert.is_false(Guide.paused())
      secrets[4763] = true
      env.C_SuperTrack.SetSuperTrackedQuestID(4763)
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      assert.is_false(Guide.paused())
      secrets[4763] = nil
      ns.Events.dispatch("SUPER_TRACKING_CHANGED")
      assert.is_true(Guide.paused())
      assert.same({}, env.errors)
    end)
  end)
end)
