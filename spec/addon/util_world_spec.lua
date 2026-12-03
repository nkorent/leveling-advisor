-- Core/Util.lua's world helpers, shared by the compass and the way on the map: the player's
-- world place (UnitPosition), a map spot's world place (C_Map.GetWorldPosFromMapPos), and the
-- distance between two world places.
local ui = require("spec.helpers.ui")

describe("Util world helpers", function()
  local Util, world

  before_each(function()
    world = { 100, 200, 0, 1 }
    Util = ui.load({
      noData = true,
      globals = { UnitPosition = function() return unpack(world) end },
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

  describe("dist(ax, ay, bx, by)", function()
    it("is the yards between two world places", function()
      assert.equal(50, Util.dist(0, 0, 30, 40))
      assert.equal(0, Util.dist(3, 3, 3, 3))
    end)
  end)
end)
