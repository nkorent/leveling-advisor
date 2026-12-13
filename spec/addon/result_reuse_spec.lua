-- What a result costs (1.12.0; the owner, 2026-12-13: the addon used too much of the processor and
-- the game flickered). A result the events ask for is made from what changed (Core/Advisor.lua):
-- nothing changed, no result; only an objective's count or a few steps, the last recommendation
-- with the new state; anything the engine decides from, the whole recommendation. The whole addon
-- loads (ui.load) with S18's druid in Darkshore.
local ui = require("spec.helpers.ui")

describe("a result is made from what changed (1.12.0)", function()
  local ns, env, fake, A, engine, results, state

  local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
  end

  local function load()
    ns, env, fake = ui.load({ state = "S18", chardb = { settings = { guide = false } } })
    A = ns.Advisor
    state = copy(A.last.state)
    ns.Adapter.snapshot = function() return copy(state) end
    A.compute()
    fake.flush()
    engine = ui.spy(ns.Engine, "compute")
    results = 0
    A.onUpdate(function() results = results + 1 end)
  end

  -- a quest of the log that is not finished
  local function open()
    for id, e in pairs(state.log) do
      if not (type(e) == "table" and e.complete) then return id end
    end
  end

  -- an event asks for a result
  local function ask()
    A.scheduler:request("open")
    fake.flush()
  end

  it("nothing changed: no recommendation is made and no view is told", function()
    load()
    local last = A.last
    for _ = 1, 5 do ask() end
    assert.equal(0, engine.n)
    assert.equal(0, results)
    assert.equal(last, A.last)
    assert.same({}, env.errors)
  end)

  it("an objective's count moved: the views get the new state, the recommendation stands", function()
    load()
    local rec = A.last.rec
    local id = open()
    state.log[id] = { objectives = { [1] = { have = 3, need = 8, finished = false } } }
    ask()
    engine.n, results = 0, 0 -- (the objective list is new to the log: a whole result)
    rec = A.last.rec
    state.log[id].objectives[1].have = 4
    ask()
    assert.equal(0, engine.n)
    assert.equal(1, results)
    assert.equal(rec, A.last.rec)
    assert.equal(4, A.last.state.log[id].objectives[1].have)
    assert.same({}, env.errors)
  end)

  it("a few steps: the recommendation stands; far from where it was made it is made again", function()
    load()
    state.x = state.x + 1 -- a map unit of Darkshore: some tens of yards
    ask()
    assert.equal(0, engine.n)
    assert.equal(1, results)
    state.x = state.x + 30
    ask()
    assert.equal(1, engine.n)
    assert.equal(2, results)
  end)

  it("what the engine decides from changed: the whole recommendation", function()
    load()
    local id = open()
    state.log[id] = { complete = true }
    ask()
    assert.equal(1, engine.n)
    state.level = state.level + 1
    ask()
    assert.equal(2, engine.n)
    state.completed[id], state.log[id] = true, nil
    ask()
    assert.equal(3, engine.n)
    state.settings.elite = not state.settings.elite
    ask()
    assert.equal(4, engine.n)
    assert.equal(4, results)
  end)

  it("a result asked for directly is whole; the guide's progress ask always gets its result", function()
    load()
    A.compute()
    assert.equal(1, engine.n)
    assert.equal(1, results)
    A.progressed()
    ask()
    assert.equal(1, engine.n)
    assert.equal(2, results)
    assert.is_true(A.last.progressed)
  end)
end)
