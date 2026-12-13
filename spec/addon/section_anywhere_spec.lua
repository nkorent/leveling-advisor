-- 1.4.0 (the owner, 2026-12-06: "dodati 'all the time:' - look for crystals (i onda ikone itema koje
-- trazim plus brojanje koliko mi ih treba)"): under the step, one dimmed line names what the log's
-- quests ask for that stands all over the player's zone (Along.anywhere over Data/Spawns.lua), each
-- an item's icon (its name without one) and its count; the tooltip lists them with their quests.
local ui = require("spec.helpers.ui")

describe("Section: All the time", function()
  -- 966 (in the log, Darkshore) asks for Red Power Crystals, found in object 9002, which stands all
  -- over Darkshore (1439)
  local WIDE = {}
  for i = 0, 11 do WIDE[#WIDE + 1] = 5 + 8 * i; WIDE[#WIDE + 1] = (i % 2 == 0) and 10 or 90 end
  local function patch(data)
    data.quests[966][26] = { { 3, 5101, "Red Power Crystal", 7, { "Red Power Crystal" }, 2, nil, { 9002 } } }
    data.spawns = { format = 1, [9002] = { [1439] = WIDE } }
  end

  local ns, env, fake, f
  local function load(opts)
    opts = opts or {}
    opts.state = opts.state or ui.g18()
    opts.chardb = opts.chardb or {}
    opts.patch = opts.patch or patch
    ns, env, fake = ui.load(opts)
    fake.flush()
    f = ns.UI.Section.frame
  end

  it("names the items to pick up all over the zone, with their counts", function()
    load()
    assert.is_true(fake.visible(f.anywhere))
    assert.is_true(fake.visible(f.anywhereHit))
    local text = f.anywhere:GetText()
    assert.is_truthy(text:find("^All the time: "))
    -- no icon in the test client: the item's name, and the data's count
    assert.is_truthy(text:find("Red Power Crystal 0/7", 1, true))
    -- the tooltip: what to do, then each item with its count and quest
    assert.equal("All the time:", f.anywhereHit.laTipTitle)
    assert.is_truthy(f.anywhereHit.laTipText:find("Pick these up wherever you see them in this zone.", 1, true))
    assert.is_truthy(f.anywhereHit.laTipText:find("Red Power Crystal 0/7 (The Tower of Althalaxx)", 1, true))
    assert.same({}, env.errors)
  end)

  it("shows an item's icon when the client has one", function()
    load({ globals = { C_Item = { GetItemIconByID = function(id) return id == 5101 and 134085 or nil end } } })
    assert.is_truthy(f.anywhere:GetText():find("|T134085:16:16|t 0/7", 1, true))
  end)

  it("shows nothing without objects all over the zone, or out of the zone", function()
    load({ patch = function(data)
      data.quests[966][26] = { { 3, 5101, "Red Power Crystal", 7, { "Red Power Crystal" }, 2, nil, { 9002 } } }
      data.spawns = { format = 1, [9002] = { [1439] = { 50, 50, 51, 51 } } }
    end })
    assert.is_false(fake.visible(f.anywhere))
    load({ state = ui.with("S18", { log = { [966] = { complete = false } }, mapID = 1440, x = 50, y = 50 }) })
    assert.is_false(fake.visible(f.anywhere))
    assert.same({}, env.errors)
  end)
end)
