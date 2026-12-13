"""pipeline/vendors.py: where a character sells and repairs (Data/Vendors.lua)."""
from pathlib import Path

import lupa.lua51 as lua51

from pipeline import vendors

ROOT = Path(__file__).parents[2]
FLAGS = {"VENDOR": 4, "REPAIR": 16384}

NPCS = {
    54: {"name": "Corina Steele", "friendly": "A", "flags": 4 | 16384},
    3158: {"name": "Duokna", "friendly": "H", "flags": 4},
    100: {"name": "A Trainer", "friendly": "AH", "flags": 16},            # no vendor
    101: {"name": "No Spawn", "friendly": "A", "flags": 4},               # nowhere to send to
    102: {"name": "Hostile", "friendly": None, "flags": 4},               # no faction
    103: {"name": "Both Sides", "friendly": "AH", "flags": 4 | 16384},
}
SPAWNS = {
    54: [{"map_id": 1429, "x": 41.53, "y": 65.9}, {"map_id": 1429, "x": 1.0, "y": 1.0}],
    3158: [{"map_id": 1411, "x": 42.6, "y": 67.3}],
    100: [{"map_id": 1411, "x": 1.0, "y": 1.0}],
    102: [{"map_id": 1411, "x": 1.0, "y": 1.0}],
    103: [{"map_id": 1411, "x": 50.0, "y": 50.0}],
}


def test_vendors_of_keeps_vendors_with_a_faction_and_a_spawn_by_map():
    out = vendors.vendors_of(NPCS, SPAWNS, FLAGS)
    assert out == {1411: [(103, 3, 1, 50.0, 50.0, "Both Sides"), (3158, 2, 0, 42.6, 67.3, "Duokna")],
                   1429: [(54, 1, 1, 41.53, 65.9, "Corina Steele")]}
    assert vendors.vendors_of(NPCS, SPAWNS, {}) == {}


def test_the_text_reads_back_through_the_addons_decoder():
    text = vendors.vendors_text(vendors.vendors_of(NPCS, SPAWNS, FLAGS), "-- test\n")
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    run = lua.eval("function(src, ns) local f = assert(loadstring(src)); f('LevelingAdvisor', ns); return ns end")
    ns = lua.table()
    run(text, ns)
    run((ROOT / "LevelingAdvisor/Core/DB.lua").read_text(encoding="utf-8"), ns)
    ns.Data.quests, ns.Data.zones = lua.table(), lua.table()
    db = ns.DB.new(ns.Data)
    rows = db.vendors(db, 1411)
    assert [(r.id, r.faction, r.repairs, r.mapID, r.x, r.y, r.name) for r in rows.values()] == [
        (103, 3, True, 1411, 50, 50, "Both Sides"), (3158, 2, False, 1411, 42.6, 67.3, "Duokna")]
    assert len(list(db.vendors(db, 1).values())) == 0
