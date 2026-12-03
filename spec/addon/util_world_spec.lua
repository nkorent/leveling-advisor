-- Core/Util.lua's world helpers, shared by the compass and the way on the map: the player's
-- world place (UnitPosition), a map spot's world place (C_Map.GetWorldPosFromMapPos), and the
-- distance between two world places.
local ui = require("spec.helpers.ui")

describe("Util world helpers", function()
  local Util, world, now

  before_each(function()
    world = { 100, 200, 0, 1 }
    now = 1000
    Util = ui.load({
      noData = true,
      globals = { UnitPosition = function() return unpack(world) end, GetTime = function() return now end },
      wrap = {
        C_Map = function(m)
          m.GetWorldPosFromMapPos = function(mapID, pos)
            if mapID ~= 1439 then return nil end
            return 1, ui.vector(1000 - pos.y * 1000, 1000 - pos.x * 1000)
          end
          return m
        end,
      },
    }).Util
  end)

  describe("playerWorld()", function()
    it("is the player's world x, y and continent", function()
      assert.same({ 100, 200, 1 }, { Util.playerWorld() })
    end)

    it("is nil in an instance (no continent), without a position, or with a value that is no number", function()
      world = { 100, 200, 0, nil }
      assert.is_nil(Util.playerWorld())
      world = { nil, nil, nil, nil }
      assert.is_nil(Util.playerWorld())
      world = { "100", 200, 0, 1 }
      assert.is_nil(Util.playerWorld())
    end)
  end)

  describe("placeWorld(spot)", function()
    it("is the continent and world place of a spot { mapID, x, y } (0-100 on its map)", function()
      assert.same({ 1, 900, 500 }, { Util.placeWorld({ mapID = 1439, x = 50, y = 10 }) })
    end)

    it("is nil for no spot, a spot without numbers, or a map the client cannot place", function()
      assert.is_nil(Util.placeWorld(nil))
      assert.is_nil(Util.placeWorld({ mapID = 1439, x = "5", y = 5 }))
      assert.is_nil(Util.placeWorld({ mapID = 1439, y = 5 }))
      assert.is_nil(Util.placeWorld({ mapID = 1, x = 5, y = 5 }))
    end)
  end)

  describe("placeWorld(p) (1.1.0: the data's points for \"Collect … along the way\")", function()
    it("is placeWorld's answer, the map read once: three client calls per map, none per point after", function()
      local calls = 0
      local worldPos = Util.worldPos
      Util.worldPos = function(...)
        calls = calls + 1
        return worldPos(...)
      end
      for _, p in ipairs({ { mapID = 1439, x = 50, y = 10 }, { mapID = 1439, x = 0, y = 0 },
          { mapID = 1439, x = 12.5, y = 87.5 }, { mapID = 1439, x = 100, y = 100 } }) do
        local c, x, y = Util.placeWorld(p)
        local c2, x2, y2 = worldPos(p.mapID, p.x / 100, p.y / 100)
        assert.same({ c2, x2, y2 }, { c, x, y })
      end
      assert.equal(3, calls)
    end)

    it("is nil for no point, one without numbers, or a map the client cannot place (asked again after a while)", function()
      assert.is_nil(Util.placeWorld(nil))
      assert.is_nil(Util.placeWorld(5))
      assert.is_nil(Util.placeWorld({ mapID = 1439, x = "5", y = 5 }))
      assert.is_nil(Util.placeWorld({ mapID = 1439, y = 5 }))
      local calls = 0
      local worldPos = Util.worldPos
      Util.worldPos = function(...)
        calls = calls + 1
        return worldPos(...)
      end
      assert.is_nil(Util.placeWorld({ mapID = 1, x = 5, y = 5 }))
      assert.is_nil(Util.placeWorld({ mapID = 1, x = 5, y = 5 }))
      assert.equal(3, calls) -- not asked again at once
      now = now + 11
      assert.is_nil(Util.placeWorld({ mapID = 1, x = 5, y = 5 }))
      assert.equal(6, calls) -- but after a while
    end)
  end)

  describe("dist(ax, ay, bx, by)", function()
    it("is the yards between two world places", function()
      assert.equal(50, Util.dist(0, 0, 30, 40))
      assert.equal(0, Util.dist(3, 3, 3, 3))
    end)
  end)
end)
