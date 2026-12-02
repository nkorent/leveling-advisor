local H = require("spec.helpers.engine")

describe("Difficulty and XP", function()
  local ns, D, XP
  before_each(function()
    ns = H.load()
    D, XP = ns.Difficulty, ns.XP
  end)

  it("grey level fallback", function()
    assert.equals(0, D.greyAtOrBelow(5)); assert.equals(12, D.greyAtOrBelow(18))
    assert.equals(31, D.greyAtOrBelow(40)); assert.equals(47, D.greyAtOrBelow(60))
  end)

  it("colors", function()
    assert.equals("red", D.color(23, 18, 12)); assert.equals("orange", D.color(21, 18, 12))
    assert.equals("yellow", D.color(16, 18, 12)); assert.equals("green", D.color(13, 18, 12))
    assert.equals("grey", D.color(12, 18, 12))
  end)

  it("xp scaling", function()
    local q = { id = 4763, xp = 1700, level = 18 }
    assert.equals(1700, XP.estimate(q, 18)); assert.equals(1700, XP.estimate(q, 23))
    assert.equals(1360, XP.estimate(q, 24)); assert.equals(340, XP.estimate(q, 27))
    assert.equals(170, XP.estimate(q, 30)); assert.equals(0, XP.estimate({ id = 1, level = 10 }, 10))
    assert.equals(1875, XP.estimate(q, 18, { [4763] = { [18] = 1875 } }))
  end)

  it("xp rounds to the nearest 5, not down", function()
    local q = { id = 1, xp = 1235, level = 18 }
    assert.equals(990, XP.estimate(q, 24))   -- 1235 x 0.8 = 988
    assert.equals(740, XP.estimate(q, 25))   -- 1235 x 0.6 = 741
    assert.equals(1235, XP.estimate(q, 18))  -- already a multiple of 5
    assert.equals(125, XP.estimate(q, 28))   -- 1235 x 0.1 = 123.5
  end)

  it("color is grey when a level is missing", function()
    assert.equals("grey", D.color(nil, 18, 12))
    assert.equals("grey", D.color(18, nil, 12))
    assert.equals("grey", D.color(nil, nil))
  end)

  it("color defaults greyAtOrBelow from the player level when nil", function()
    -- playerLevel 18 -> greyAtOrBelow 12, so quest level 13 is green, 12 is grey
    assert.equals("green", D.color(13, 18, nil))
    assert.equals("grey", D.color(12, 18, nil))
  end)

  it("xp factor boundaries at d = 5 and d = 10", function()
    assert.equals(1.0, XP.factor(20, 15)) -- d = 5
    assert.equals(0.1, XP.factor(20, 10)) -- d = 10
    assert.equals(0.1, XP.factor(20, 1))  -- d > 10 stays at 0.1
  end)

  -- 0.9.0 (green before grey): the share of a quest's XP lost when the player gains one level,
  -- XP.factor(P, L) - XP.factor(P + 1, L), for each step of the factor (d = P - L)
  it("loss at the next level: none up to d = 4, 0.2 from d = 5 to 8, 0.1 at d = 9, none from 10", function()
    for d = -3, 4 do assert.equals(0, XP.loss(43, 43 - d), "d = " .. d) end
    for d = 5, 8 do assert.near(0.2, XP.loss(43, 43 - d), 1e-9, "d = " .. d) end
    assert.near(0.1, XP.loss(43, 34), 1e-9)   -- d = 9: 0.2 -> 0.1
    for d = 10, 12 do assert.equals(0, XP.loss(43, 43 - d), "d = " .. d) end
    -- the owner's case: at 43 a 38 (d = 5) and a 37 (d = 6) lose value at 44, a 40 does not
    assert.is_true(XP.loss(43, 38) > 0 and XP.loss(43, 37) > 0)
    assert.equals(0, XP.loss(43, 40))
    -- no level known: no loss
    assert.equals(0, XP.loss(nil, 38)); assert.equals(0, XP.loss(43, nil))
  end)

  it("goodAt: yellow level, never below the required level", function()
    assert.equals(18, D.goodAt({ level = 20 }))
    assert.equals(18, D.goodAt({ level = 20, requiredLevel = 10 }))
    assert.equals(19, D.goodAt({ level = 20, requiredLevel = 19 }))
  end)
end)
