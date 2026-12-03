-- 0.9.0 fix 092, the owner's report (2026-12-03): in Tanaris the guide suggested WANTED and two
-- more quests at the place "Pirate Hats Ahoy!" is given, but never said to pick it up. A pickup
-- step is one line per giver, naming all that giver's quests; the compact words do not credit
-- every quest to the first giver. Skipped without the generated data.
local ui = require("spec.helpers.ui")
local H = require("spec.helpers.engine")

local TANARIS = 1446

;(H.haveData() and describe or pending)("Tanaris pickups on the shipped data (fix 092)", function()
  local ns, db, state, step

  setup(function()
    ns = ui.load({ noData = true, state = false })
    H.loadData(ns)
    db = ns.DB.new(ns.Data)
    state = {
      faction = "Horde", raceMask = 2, classFile = "WARRIOR", classMask = 1, level = 44, xp = 0, xpMax = 1,
      mapID = TANARIS, x = 66.9, y = 23.0, completed = {}, log = {}, ignored = {}, recordedXP = {},
      settings = { elite = true, dungeons = true },
    }
    local rec = ns.Engine.compute(db, state)
    local steps = ns.Route.forZone(db, state, TANARIS, ns.Candidates.build(db, state),
      { dungeonKey = rec.dungeon and rec.dungeon.key })
    step = steps[1]
  end)

  it("names Pirate Hats Ahoy! and its giver, both WANTED quests together, no +N more", function()
    local m = ns.UI.TaskBox.model({ actions = step.actions }, db, state, function() end)
    local texts = {}
    for _, line in ipairs(m.lines) do
      texts[#texts + 1] = line.text
      assert.is_nil(line.text:find("more", 1, true))
    end
    local all = table.concat(texts, "\n")
    assert.truthy(all:find("Pirate Hats Ahoy!", 1, true))
    assert.truthy(all:find("Southsea Shakedown", 1, true))
    assert.truthy(all:find("Screecher Spirits", 1, true))
    local hats
    for _, t in ipairs(texts) do if t:find("Pirate Hats Ahoy!", 1, true) then hats = t end end
    assert.truthy(hats:find(" from ", 1, true))
    local wanted = 0
    for _, t in ipairs(texts) do
      local n = select(2, t:gsub("WANTED", ""))
      if n == 2 then wanted = n end
    end
    assert.equal(2, wanted)
    assert.equal("5 quests", m.title)
    assert.equal("Pick up 5 quests here", m.words)
  end)
end)
