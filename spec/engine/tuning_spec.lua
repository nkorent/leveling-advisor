local E = require("spec.helpers.engine")

-- What the engine relies on, not the tuned numbers themselves (those are free to change).
describe("Tuning invariants", function()
  local T
  before_each(function() T = E.load().Tuning end)

  it("holds the values the engine relies on", function()
    -- the improver ends because every move must gain at least this much
    assert.is_true(T.ROUTE_IMPROVE_MIN_GAIN_YD > 0)
    assert.is_true(T.ROUTE_IMPROVE_MAX_EVALUATED > 0)
    -- the zone route optimizer (0.9.0 Task 2b): its cost model, its in-game slices within its
    -- whole time, and a search that ends (kicks in a row without a gain)
    assert.is_true(T.ROUTE_ACTION_S > 0)
    assert.is_true(T.ROUTE_IMPROVE_SLICE_MS > 0 and T.ROUTE_IMPROVE_SLICE_MS <= T.ROUTE_IMPROVE_MAX_MS)
    assert.is_true(T.ROUTE_IMPROVE_MAX_KICKS >= 0)
    assert.is_true(T.ROUTE_IMPROVE_KICK_MOVES >= 1 and T.ROUTE_IMPROVE_KICK_TRIES >= T.ROUTE_IMPROVE_KICK_MOVES)
    assert.is_true(T.ROUTE_IMPROVE_SEED > 0 and T.ROUTE_IMPROVE_SEED < 2147483647)
    assert.is_true(T.ROUTE_IMPROVE_STAGE_STEPS >= 1)
    assert.is_true(T.HUB_RADIUS_YD > 0)
    assert.is_true(T.RIGHT_HERE_YD > 0)
    -- green before grey (0.9.0): an urgency only raises a zone's value; 0 is off
    assert.is_true(type(T.ZONE_GREEN_URGENCY) == "number" and T.ZONE_GREEN_URGENCY >= 0)
    -- off the route (0.9.0 Task 2c): wider than a hub's spread, so working a step around its
    -- point never counts, and at least one result
    assert.is_true(T.ROUTE_OFF_YD >= 2 * T.HUB_RADIUS_YD)
    assert.is_true(T.ROUTE_OFF_RESULTS >= 1)
    -- off the legs' way (0.9.0 Task 3): a share of the way's length, a walk somewhat longer than
    -- straight still on it
    assert.is_true(T.ROUTE_LEG_OFF_SHARE > 0 and T.ROUTE_LEG_OFF_SHARE < 1)
    -- a ride is boarded nearer its dock than a landing counts (0.9.0 Task 3)
    assert.is_true(T.JOURNEY.BOARD_YDS > 0 and T.JOURNEY.BOARD_YDS <= T.JOURNEY.ARRIVE_YDS)
  end)

  it("holds the journey numbers the planner relies on (0.7.0 Task 4)", function()
    local J = T.JOURNEY
    for _, k in ipairs({ "WALK_YDS", "FLIGHT_YDS", "FLIGHT_DETOUR", "HEARTH_S", "MAX_2OPT_MOVES", "SWIM_YDS" }) do
      assert.is_true(type(J[k]) == "number" and J[k] > 0, k)
    end
    assert.is_true(J.FLIGHT_OVERHEAD_S >= 0)
    -- a flight path is never shorter than the straight line
    assert.is_true(J.FLIGHT_DETOUR >= 1)
    -- the link kinds of the zone data, each a cost in seconds
    for _, kind in ipairs({ "boat", "zeppelin", "tram", "portal" }) do
      assert.is_true(type(J.LINK_S[kind]) == "number" and J.LINK_S[kind] >= 0, kind)
    end
    -- the Hearthstone is worth a step only when it saves at least a minute (the plan's rule)
    assert.equals(60, J.HEARTH_MIN_GAIN_S)
    -- a swim: an unbuffed character's swim speed, and the owner's "only when it is clearly
    -- faster" (a swim's seconds count 1.5 times)
    assert.equals(4.72, J.SWIM_YDS)
    assert.equals(1.5, J.SWIM_EFFORT)
    assert.is_true(J.SWIM_YDS < J.WALK_YDS)
  end)

  it("shows 8 route steps on the main page (0.6.1 Task 14)", function()
    -- the owner's ruling, not a tuned number; since 0.9.0 Task 2b the whole route is optimized,
    -- these steps too (step 1 when no re-plan keeps it, 0.9.0 Task 2f)
    assert.equals(8, T.ROUTE_SHOWN_STEPS)
  end)
end)
