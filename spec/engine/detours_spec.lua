-- Engine/Detours.lua (1.13.0): the extra yards of a walk inside a zone where a cliff lies between
-- two places, read from Data/Detours.lua's strings.
local H = require("spec.helpers.engine")

describe("Detours", function()
  local ns, D, data, db
  local A, B, C = { 10.5, 10.5 }, { 50.5, 50.5 }, { 90.5, 10.5 }

  before_each(function()
    ns = H.load()
    D = ns.Detours
    local a, b, c = D.cell(A[1], A[2]), D.cell(B[1], B[2]), D.cell(C[1], C[2])
    data = { format = D.FORMAT, zones = {
      -- a to b is 1,003 yd longer than straight, b to a (a ledge to drop from) is not; a to c 400
      [1] = D.encode({ [a * 4096 + b] = 1003, [a * 4096 + c] = 400 }, { a, b, c }),
    } }
    -- a zone of 6,400 x 6,400 yd: a cell is 100 yd
    db = {
      zone = function(_, id) return (id == 1 or id == 2) and { yards = { 6400, 6400 } } or nil end,
      detours = function() return data end,
    }
  end)

  it("puts a zone point in a cell of the 64 x 64 grid, the edges inside", function()
    assert.equal(0, D.cell(0, 0))
    assert.equal(6 * 64 + 6, D.cell(10.5, 10.5))
    assert.equal(63 * 64 + 63, D.cell(100, 100))
    assert.equal(0, D.cell(-3, -0.1))
    assert.equal(63 * 64, D.cell(104, -2))
  end)

  it("gives a pair's extra yards, one way, to the file's 8 yards", function()
    assert.equal(1000, D.extra(db, 1, A[1], A[2], B[1], B[2]))
    assert.equal(0, D.extra(db, 1, B[1], B[2], A[1], A[2]))
    assert.equal(400, D.extra(db, 1, A[1], A[2], C[1], C[2]))
    assert.equal(0, D.extra(db, 1, B[1], B[2], C[1], C[2]))
    assert.equal(0, D.extra(db, 1, A[1], A[2], A[1] + 0.2, A[2] + 0.2))
  end)

  it("adds the extra to the straight line inside a zone, and nothing between zones", function()
    local a, b = { mapID = 1, x = A[1], y = A[2] }, { mapID = 1, x = B[1], y = B[2] }
    local straight = ns.Geo.distance(db, a, b)
    assert.near(straight + 1000, D.walk(db, a, b), 1e-9)
    assert.near(straight, D.walk(db, b, a), 1e-9)
    assert.is_nil(D.walk(db, a, { mapID = 2, x = B[1], y = B[2] }))
    assert.is_nil(D.walk(db, a, nil))
  end)

  it("counts a point in the wilds as the nearest place within 3 cells, and as none further out", function()
    -- 2 cells east and 1 south of a
    assert.equal(1000, D.extra(db, 1, A[1] + 3.2, A[2] + 1.6, B[1], B[2]))
    assert.equal(1000, D.extra(db, 1, A[1], A[2], B[1] - 4.5, B[2]))
    -- 4 cells off
    assert.equal(0, D.extra(db, 1, A[1] + 6.4, A[2], B[1], B[2]))
  end)

  it("is 0 without data: no file, another format, a zone not listed, a string that does not read", function()
    assert.equal(0, D.extra(db, 2, A[1], A[2], B[1], B[2]))
    data.zones[2] = "0A|0A0100" -- a group that says one pair and holds none
    assert.equal(0, D.extra(db, 2, A[1], A[2], B[1], B[2]))
    assert.is_nil(D.count(db, 2))
    data.zones[2] = "0A*|"
    assert.is_nil(D.count(db, 2))
    data.format = D.FORMAT + 1
    assert.equal(0, D.extra(db, 1, A[1], A[2], B[1], B[2]))
    data = nil
    assert.equal(0, D.extra(db, 1, A[1], A[2], B[1], B[2]))
    assert.equal(0, D.extra({}, 1, A[1], A[2], B[1], B[2]))
  end)

  it("counts a zone's pairs and keeps reading it after other zones were read", function()
    assert.equal(2, D.count(db, 1))
    for id = 3, 8 do
      data.zones[id] = data.zones[1]
      assert.equal(1000, D.extra(db, id, A[1], A[2], B[1], B[2]))
    end
    assert.equal(1000, D.extra(db, 1, A[1], A[2], B[1], B[2]))
  end)

  it("the route's optimizer goes round: a place behind a cliff is taken where the walk to it is short", function()
    -- three places in a row, 20 map units apart; the middle one is behind a cliff from the west
    -- (2,000 yd extra) and plain from the east
    local w, m, e = { 30.5, 50.5 }, { 50.5, 50.5 }, { 70.5, 50.5 }
    local cw, cm, ce = D.cell(w[1], w[2]), D.cell(m[1], m[2]), D.cell(e[1], e[2])
    data.zones[1] = D.encode({ [cw * 4096 + cm] = 2000, [cm * 4096 + cw] = 2000 }, { cw, cm, ce })
    local function step(id, p)
      return { mapID = 1, x = p[1], y = p[2], actions = { { id, "pickup" } }, counts = { pickup = 1, objective = 0, turnin = 0 }, xp = 100 }
    end
    local steps = { step(1, m), step(2, e), step(3, w) }
    local start = { mapID = 1, x = 29.5, y = 50.5 }
    local opts = { deps = {}, fixed = 0 }
    local out = ns.RouteImprove.improve(db, steps, start, opts)
    assert.same({ 3, 2, 1 }, { out[1].actions[1][1], out[2].actions[1][1], out[3].actions[1][1] })
    -- by straight lines it is west, middle, east
    data = nil
    out = ns.RouteImprove.improve(db, steps, start, opts)
    assert.same({ 3, 1, 2 }, { out[1].actions[1][1], out[2].actions[1][1], out[3].actions[1][1] })
  end)
end)
