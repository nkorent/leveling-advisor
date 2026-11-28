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

  it("on enUS never matches by position", function()
    local QI = load()
    assert.is_nil(QI.liveProgress(LIVE, OBJ.name, nil, OBJ, 1))
  end)
end)
