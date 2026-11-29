-- The translations are wired into the addon: the TOC loads them (after Core/Locale.lua,
-- before every file that reads L at load time), and the callers of
-- QuestInfo.liveProgress pass the objective and the quest's objective list, which the
-- position fallback of a non-English client needs (its length, and the entries other
-- objectives claim by name).
local H = require("spec.helpers.engine")
local ui = require("spec.helpers.ui")

-- The table a locale file registers for `code` (read with a stub registry, so the
-- expected text does not come from the addon under test).
local function tableOf(file, code)
  local ns = H.load()
  ns.Locale._use(code)
  local got
  local register = ns.Locale.register
  ns.Locale.register = function(c, t)
    if c == code then got = t end
    return register(c, t)
  end
  assert(loadfile("LevelingAdvisor/Locales/" .. file .. ".lua"))("LevelingAdvisor", ns)
  return assert(got, file .. " registers nothing for " .. code)
end

local function renderedTexts(fake)
  local out = {}
  for _, w in ipairs(fake.findAll(function(x) return type(x.GetText) == "function" end)) do
    out[w:GetText() or ""] = true
  end
  return out
end

describe("the TOC wires the translations", function()
  local CASES = {
    { "deDE", "deDE" }, { "frFR", "frFR" }, { "esES", "es" }, { "esMX", "es" },
    { "ptBR", "ptBR" }, { "ruRU", "ruRU" }, { "koKR", "koKR" }, { "zhTW", "zhTW" },
    { "zhCN", "zhCN" },
  }
  for _, case in ipairs(CASES) do
    local client, file = case[1], case[2]
    it("loads on a " .. client .. " client, opens the book and shows translated text", function()
      local code = file
      local t = tableOf(file, code)
      -- the probes differ from English in every language, so the checks below can fail
      assert.not_equal("Toggle Leveling Advisor", t["Toggle Leveling Advisor"])
      assert.not_equal("Elite quests", t["Elite quests"])
      local ns, env, fake = ui.load({ state = "S18", chardb = { settings = { guide = false } },
        globals = { GetLocale = function() return client end } })
      assert.same({}, env.errors)
      ns.UI.open()
      assert.is_true(ns.UI.isShown())
      -- a constant translated when its file loads: the translations came first
      assert.equal(t["Toggle Leveling Advisor"], env.BINDING_NAME_LEVELINGADVISOR_TOGGLE)
      -- and a string the open book renders
      assert.is_true(renderedTexts(fake)[t["Elite quests"]], "not rendered: " .. t["Elite quests"])
      assert.same({}, env.errors)
    end)
  end
end)

describe("callers of liveProgress pass the objective and the objective list", function()
  local function german() -- no game data: stub quests only; the German names never match
    local ns, env, fake = ui.load({ noData = true, globals = { GetLocale = function() return "deDE" end } })
    fake.useQuestTitles()
    return ns, env, fake
  end
  -- German live text (the English data name does not occur in it), type monster
  local LIVE_KILL = { { text = "Blutstoßzahnplünderer getötet: 3/10", type = "monster",
    numFulfilled = 3, numRequired = 10 } }

  it("the task box shows the live count by position", function()
    local ns = german()
    local db = {
      quest = function(_, id)
        if id ~= 1 then return nil end
        return { id = 1, name = "Hunt", giver = { kind = 1, id = 100, mapID = 1, x = 1, y = 2 },
          turnIn = { kind = 1, id = 100, mapID = 1, x = 1, y = 2 },
          objectives = { { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 7 } } }
      end,
      npc = function(_, id) return { id == 100 and "Marshal Dughan" or "Bloodtusk Raider" } end,
    }
    local m = ns.UI.TaskBox.model({ actions = { { 1, "objective" } } }, db, {}, function() return LIVE_KILL end)
    assert.equal("3/10", m.lines[1].progress) -- not the data's 0/7
  end)

  -- the log lists the two objectives the other way round; the client names the second one
  local SWAPPED = {
    { text = "Murlocräuber getötet: 1/5", type = "monster", numFulfilled = 1, numRequired = 5 },
    { text = "Blutstoßzahnplünderer getötet: 3/10", type = "monster", numFulfilled = 3, numRequired = 10 },
  }
  local TWO = {
    { index = 1, kind = 1, id = 200, name = "Bloodtusk Raider", count = 7 },
    { index = 2, kind = 1, id = 300, name = "Murloc Raider", count = 5 },
  }

  it("the task box passes the objective list: no count taken from an entry another objective names", function()
    local ns, _, fake = german()
    fake.npcNames[300] = "Murlocräuber"
    local db = {
      quest = function(_, id)
        if id ~= 1 then return nil end
        return { id = 1, name = "Hunt", objectives = TWO }
      end,
      npc = function() return nil end,
    }
    local m = ns.UI.TaskBox.model({ actions = { { 1, "objective" } } }, db, {}, function() return SWAPPED end)
    assert.is_nil(m.lines[1].progress) -- not the murlocs' 1/5
    assert.equal("1/5", m.lines[2].progress)
  end)

  it("the mini map tooltip passes the objective list", function()
    local ns, _, fake = german()
    fake.npcNames[300] = "Murlocräuber"
    local QI = ns.UI.QuestInfo
    local mm = QI.miniMap({}, { id = 1, objectives = TWO,
      points = { { mapID = 1, x = 10, y = 10, objective = TWO[1] } } }, {})
    assert.same(TWO, mm.objectives)
    local lines = QI.objectiveTooltip(mm.points[1], mm, SWAPPED)
    for _, l in ipairs(lines) do
      assert.is_nil(tostring(l[1]):find("1/5", 1, true), "a count from the murlocs' entry: " .. tostring(l[1]))
    end
  end)

  it("Items.model passes the objective list", function()
    local ns, _, fake = german()
    fake.itemNames[8] = "Murlocflosse"
    local q = { id = 1, name = "Fetch", items = { required = { { 9, 5 }, { 8, 3 } } },
      objectives = { { index = 1, kind = 3, id = 9, name = "Snuff", count = 5 },
        { index = 2, kind = 3, id = 8, name = "Murloc Fin", count = 3 } } }
    local live = { { text = "Murlocflosse: 1/3", type = "item", numFulfilled = 1, numRequired = 3 },
      { text = "Schnupftabak: 2/5", type = "item", numFulfilled = 2, numRequired = 5 } }
    local m = ns.UI.Items.model({}, q, {}, { count = function() return 0 end, objectives = live })
    assert.same({ { itemID = 9, count = 5, have = 0, note = "needed" },
      { itemID = 8, count = 3, have = 1, note = "needed" } }, m.required)
  end)

  it("Items.model shows the live count of a required item by position", function()
    local ns = german()
    local q = { id = 1, name = "Fetch", items = { required = { { 9, 5 } } },
      objectives = { { index = 1, kind = 3, id = 9, name = "Snuff", count = 5 } } }
    local live = { { text = "Schnupftabak: 2/8", type = "item", numFulfilled = 2, numRequired = 8 } }
    local m = ns.UI.Items.model({}, q, {}, { count = function() return 0 end, objectives = live })
    assert.same({ { itemID = 9, count = 8, have = 2, note = "needed" } }, m.required)
  end)
end)
