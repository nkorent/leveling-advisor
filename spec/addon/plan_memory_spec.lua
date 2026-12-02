-- What a zone's plan keeps (Core/Plan.lua): not the advisor result it was made from (its record
-- pins every decoded quest the result held), and not a plan nothing has read for a while.
local ui = require("spec.helpers.ui")

local DARKSHORE, ASHENVALE = 1439, 1440

local function g18(x, y)
  local s = ui.g18()
  s.x, s.y = x or 38, y or 41
  return s
end

describe("Plan memory", function()
  local ns, env, fake, A

  before_each(function()
    ns, env, fake = ui.load({ state = g18(), chardb = { settings = { guide = false } } })
    A = ns.Advisor
  end)

  -- A fresh advisor result (the same player), and `mapID`'s plan read for it.
  local function result(mapID)
    fake.setState(g18())
    local plan = A.plan(mapID)
    fake.flush()
    return plan
  end

  local function collect()
    collectgarbage(); collectgarbage()
  end

  it("a plan does not keep the result it was made from", function()
    local plan = A.plan(DARKSHORE)
    fake.flush()
    assert.is_not_nil(plan)
    local held = setmetatable({}, { __mode = "v" })
    held.result, held.rec = A.last, A.last.rec
    result(DARKSHORE) -- the next result: the plan is checked against it and kept
    collect()
    assert.is_nil(held.result)
    assert.is_nil(held.rec)
    assert.equal(plan, A.cachedPlan(DARKSHORE))
    assert.same({}, env.errors)
  end)

  -- a result nobody reads a plan for
  local function results(n)
    for _ = 1, n do fake.setState(g18()) end
  end

  it("a plan nothing has read for a dozen results is dropped when another zone is first planned", function()
    A.plan(DARKSHORE)
    fake.flush()
    results(13)
    A.plan(ASHENVALE) -- a new plan: the sweep
    fake.flush()
    assert.is_nil(A.cachedPlan(DARKSHORE))
    assert.is_not_nil(A.cachedPlan(ASHENVALE))
    assert.same({}, env.errors)
  end)

  it("a plan read within the dozen results stays", function()
    A.plan(DARKSHORE)
    fake.flush()
    results(8)
    A.plan(DARKSHORE) -- read: seen again
    results(8)
    A.plan(ASHENVALE)
    fake.flush()
    assert.is_not_nil(A.cachedPlan(DARKSHORE))
    assert.same({}, env.errors)
  end)
end)
