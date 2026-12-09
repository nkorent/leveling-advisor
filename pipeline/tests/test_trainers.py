"""pipeline/trainers.py: where each class trains (Data/Trainers.lua)."""
from pathlib import Path

import lupa.lua51 as lua51

from pipeline import trainers

ROOT = Path(__file__).parents[2]

NPCS = {
    911: {"name": "Llane Beshere", "sub_name": "Warrior Trainer", "friendly": "A"},
    3353: {"name": "Grezz Ragefist", "sub_name": "Warrior Trainer", "friendly": "H"},
    100: {"name": "A Vendor", "sub_name": "Weapon Vendor", "friendly": "AH"},     # no class trainer
    101: {"name": "No Spawn", "sub_name": "Mage Trainer", "friendly": "A"},       # nowhere to send to
    102: {"name": "Hostile", "sub_name": "Mage Trainer", "friendly": None},       # no faction
    103: {"name": "Loganaar", "sub_name": "Druid Trainer", "friendly": "AH"},
    104: {"name": "First Aid", "sub_name": "First Aid Trainer", "friendly": "AH"},  # a profession
}
SPAWNS = {
    911: [{"map_id": 1429, "x": 50.24, "y": 42.3}, {"map_id": 1429, "x": 1.0, "y": 1.0}],
    3353: [{"map_id": 1454, "x": 80.0, "y": 32.46}],
    100: [{"map_id": 1454, "x": 1.0, "y": 1.0}],
    102: [{"map_id": 1454, "x": 1.0, "y": 1.0}],
    103: [{"map_id": 1450, "x": 52.5, "y": 40.6}],
    104: [{"map_id": 1454, "x": 1.0, "y": 1.0}],
}


def test_trainers_of_keeps_class_trainers_with_a_faction_and_a_spawn():
    out = trainers.trainers_of(NPCS, SPAWNS)
    assert out["WARRIOR"] == [(911, 1, 1429, 50.24, 42.3, "Llane Beshere"), (3353, 2, 1454, 80.0, 32.46, "Grezz Ragefist")]
    assert out["DRUID"] == [(103, 3, 1450, 52.5, 40.6, "Loganaar")]
    assert out["MAGE"] == [] and set(out) == set(trainers.CLASSES)


def test_the_text_reads_back_through_the_addons_decoder():
    text = trainers.trainers_text(trainers.trainers_of(NPCS, SPAWNS), "-- test\n")
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    run = lua.eval("function(src, ns) local f = assert(loadstring(src)); f('LevelingAdvisor', ns); return ns end")
    ns = lua.table()
    run(text, ns)
    run((ROOT / "LevelingAdvisor/Core/DB.lua").read_text(encoding="utf-8"), ns)
    ns.Data.quests, ns.Data.zones = lua.table(), lua.table()
    db = ns.DB.new(ns.Data)
    rows = db.trainers(db, "WARRIOR")
    assert [(r.id, r.faction, r.mapID, r.x, r.y, r.name) for r in rows.values()] == [
        (911, 1, 1429, 50.2, 42.3, "Llane Beshere"), (3353, 2, 1454, 80, 32.5, "Grezz Ragefist")]
    assert len(list(db.trainers(db, "MAGE").values())) == 0
