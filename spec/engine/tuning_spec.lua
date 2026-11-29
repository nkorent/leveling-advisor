local E = require("spec.helpers.engine")

-- What the engine relies on, not the tuned numbers themselves (those are free to change).
describe("Tuning invariants", function()
  local T
  before_each(function() T = E.load().Tuning end)

  it("holds the values the engine relies on", function()
    -- the improver ends because every move must gain at least this much
    assert.is_true(T.ROUTE_IMPROVE_MIN_GAIN_YD > 0)
    assert.is_true(T.ROUTE_IMPROVE_MAX_PASSES >= 1)
    assert.is_true(T.ROUTE_IMPROVE_MAX_EVALUATED > 0)
    assert.is_true(T.HUB_RADIUS_YD > 0)
    assert.is_true(T.RIGHT_HERE_YD > 0)
  end)

  it("shows 8 route steps on the main page, kept in the greedy's order (0.6.1 Task 14)", function()
    -- the owner's ruling, not a tuned number
    assert.equals(8, T.ROUTE_SHOWN_STEPS)
  end)
end)
