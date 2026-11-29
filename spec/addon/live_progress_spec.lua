-- QuestInfo.liveProgress: live quest-log progress in any client language.
local ui = require("spec.helpers.ui")

local function load(code)
  local opts = { state = "S18", chardb = { settings = { guide = false } } }
  if code then opts.globals = { GetLocale = function() return code end } end
  local ns, env, fake = ui.load(opts)
  fake.useQuestTitles()
  fake.useClock()
  return ns.UI.QuestInfo, fake
end

local LIVE = { { text = "Blutstoßzahnplünderer getötet: 3/10", type = "monster", numFulfilled = 3, numRequired = 10 } }
local OBJ = { index = 1, kind = 1, id = 3649, name = "Bloodtusk Raider", total = 1 }

describe("QuestInfo.liveProgress in other languages", function()
  it("matches by the client NPC name when it is known", function()
    local QI, fake = load("deDE")
    fake.npcNames[3649] = "Blutstoßzahnplünderer"
    local p = QI.liveProgress(LIVE, OBJ.name, nil, { index = 5, kind = 1, id = 3649 }, 1)
    assert.same({ have = 3, need = 10, done = false }, p)
  end)

  it("falls back to the position when the name is unknown", function()
    local QI = load("deDE")
    assert.same({ have = 3, need = 10, done = false }, QI.liveProgress(LIVE, OBJ.name, nil, OBJ, 1))
  end)

  it("gives nil when the lengths differ, for kind 4, or on a type mismatch", function()
    local QI = load("deDE")
    assert.is_nil(QI.liveProgress(LIVE, OBJ.name, nil, OBJ, 2))
    assert.is_nil(QI.liveProgress(LIVE, "x", nil, { index = 1, kind = 4 }, 1))
    assert.is_nil(QI.liveProgress(LIVE, "x", nil, { index = 1, kind = 3, id = 1 }, 1))
  end)

  it("folds capitals of the client language", function()
    local QI = load("deDE")
    local list = { { text = "Ärgerliche Wache: 1/2", type = "monster" } }
    assert.equal(2, QI.liveProgress(list, "ärgerliche wache").need)
  end)

  describe("given the quest's objective list", function()
    -- the log lists the objectives in another order than the data: the first live entry
    -- is the second objective's, which the client names; the first objective's name is unknown
    local RAIDER = { index = 1, kind = 1, id = 3649, name = "Bloodtusk Raider" }
    local MURLOC = { index = 2, kind = 1, id = 515, name = "Murloc Raider" }
    local OBJS = { RAIDER, MURLOC }
    local SWAPPED = {
      { text = "Murlocräuber getötet: 1/5", type = "monster", numFulfilled = 1, numRequired = 5 },
      { text = "Blutstoßzahnplünderer getötet: 3/10", type = "monster", numFulfilled = 3, numRequired = 10 },
    }

    it("the position fallback skips an entry another objective claims by name", function()
      -- no client name known: nothing claims the first entry, the position gives it
      assert.same({ have = 1, need = 5, done = false }, load("deDE").liveProgress(SWAPPED, RAIDER.name, nil, RAIDER, OBJS))
      local QI, fake = load("deDE")
      fake.npcNames[515] = "Murlocräuber"
      assert.is_nil(QI.liveProgress(SWAPPED, RAIDER.name, nil, RAIDER, OBJS))
      assert.same({ have = 1, need = 5, done = false }, QI.liveProgress(SWAPPED, MURLOC.name, nil, MURLOC, OBJS))
      -- the number of objectives alone (older callers): position as before
      assert.same({ have = 1, need = 5, done = false }, QI.liveProgress(SWAPPED, RAIDER.name, nil, RAIDER, 2))
    end)

    it("an entry no other objective claims is still taken by position", function()
      local QI = load("deDE")
      local inOrder = { SWAPPED[2], SWAPPED[1] }
      assert.same({ have = 3, need = 10, done = false }, QI.liveProgress(inOrder, RAIDER.name, nil, RAIDER, OBJS))
      assert.same({ have = 1, need = 5, done = false }, QI.liveProgress(inOrder, MURLOC.name, nil, MURLOC, OBJS))
    end)
  end)

  it("on enUS never matches by position", function()
    local QI = load()
    assert.is_nil(QI.liveProgress(LIVE, OBJ.name, nil, OBJ, 1))
  end)
end)
