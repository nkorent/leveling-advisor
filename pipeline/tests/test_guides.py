"""pipeline/guides.py: the fixed leveling guides (Data/Guides.lua) from Questfarer's guide files."""
from pathlib import Path

import lupa.lua51 as lua51

from pipeline import guides

GUIDE = '''
local _, ns = ...
local QF = ns.QF
QF:RegisterGuide({
    name = "Undead 1-6 Deathknell", faction = "Horde", races = { "Scourge" }, minLevel = 1, maxLevel = 6,
    map = 1420, next = "Undead 6-13 Tirisfal Glades",
    steps = {
        { accept = 363, title = "Rude Awakening", npc = "Undertaker Mordo", x = 30.2, y = 71.7, qlevel = 1 },
        { complete = { 364, 365 }, titles = { "A", "B" }, text = "Kill.", x = 32.7, y = 63.2, map = 1421, optional = { 364 }, elite = true },
        { turnin = 363, title = "Rude Awakening", npc = "Sarvis", x = 30.8, y = 66.2, class = "MAGE", race = "Troll" },
        { level = 2, x = 31, y = 65, text = "Grind." },
        { getfp = "Brill", npc = "X", x = 60.1, y = 52 },
        { sethearth = "Brill", npc = "Y", x = 61, y = 52.5 },
        { fly = "Undercity", x = 1, y = 1 }, { note = "Run." }, { train = "Brill" }, { hearth = "Brill" },
    },
})
'''
SIDE = '''
local _, ns = ...
ns.QF:RegisterGuide({ name = "Warlock: Imp", faction = "Horde", minLevel = 4, maxLevel = 61, map = 1420, side = true,
    class = "WARLOCK", ability = "Imp", steps = { { accept = 1470, x = 1, y = 2, class = "WARLOCK" } } })
'''


def _read(tmp_path):
    (tmp_path / "A.lua").write_text(GUIDE, encoding="utf-8")
    (tmp_path / "B.lua").write_text(SIDE, encoding="utf-8")
    return guides.read_guides(tmp_path)


def test_read_guides_keeps_the_order_and_leaves_out_what_the_engine_does_itself(tmp_path):
    main, side = _read(tmp_path)
    assert (main["name"], main["faction"], main["races"], main["lo"], main["hi"], main["map"]) == (
        "Undead 1-6 Deathknell", "Horde", ["Scourge"], 1, 6, 1420)
    assert main["next"] == "Undead 6-13 Tirisfal Glades" and not main["side"]
    assert [s["kind"] for s in main["steps"]] == ["a", "c", "t", "l", "f", "h"]
    assert main["steps"][1]["ids"] == [364, 365] and main["steps"][1]["flags"] == "oe"
    assert main["steps"][2]["classes"] == ["MAGE"] and main["steps"][2]["races"] == ["Troll"]
    assert main["steps"][3]["ids"] == [2]
    assert main["steps"][4]["text"] == "Brill"
    assert side["side"] and side["class"] == "WARLOCK"


def test_encode_steps_is_one_tab_separated_line_per_step(tmp_path):
    main, _ = _read(tmp_path)
    lines = guides.encode_steps(main["steps"]).split("\n")
    assert lines[0] == "a\t363\t30.2\t71.7\t\t\t\t\t"
    assert lines[1] == "c\t364+365\t32.7\t63.2\t1421\t\t\toe\t"
    assert lines[2] == "t\t363\t30.8\t66.2\t\tMAGE\tTroll\t\t"
    assert lines[3] == "l\t2\t31\t65\t\t\t\t\t"
    assert lines[4] == "f\t\t60.1\t52\t\t\t\t\tBrill"


def test_guides_text_loads_as_lua_and_names_its_source(tmp_path):
    text = guides.guides_text(_read(tmp_path), "abc123")
    assert "Questfarer" in text and "GPL-3.0" in text
    lua = lua51.LuaRuntime()
    ns = lua.eval("{}")
    lua.eval("function(src, ns) loadstring(src)(nil, ns) end")(text, ns)
    g = ns["Data"]["guides"]
    assert g["format"] == guides.FORMAT and g["commit"] == "abc123" and g["source"] == guides.REPO
    assert g["list"][1]["name"] == "Undead 1-6 Deathknell" and g["list"][1]["races"][1] == "Scourge"
    assert g["list"][2]["side"] is True and g["list"][2]["class"] == "WARLOCK"
    assert g["list"][1]["steps"].split("\n")[0].startswith("a\t363\t")


def test_report_counts_guides_steps_and_quests(tmp_path):
    report = guides.report_of(_read(tmp_path))
    assert report == {"guides": 2, "side": 1, "steps": {"a": 2, "c": 1, "t": 1, "l": 1, "f": 1, "h": 1}, "quests": 4}
