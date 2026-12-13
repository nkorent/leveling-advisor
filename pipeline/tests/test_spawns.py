"""pipeline/spawns.py: where the objects of the quests' objectives stand (Data/Spawns.lua)."""
from pathlib import Path

from pipeline import spawns, walk

ROOT = Path(__file__).parents[2]
DATA = ROOT / "LevelingAdvisor" / "Data"


def test_objective_objects_reads_objects_and_items_found_in_objects():
    quests = {
        1: {1: "a", 26: [[2, 500, "Chest", 1]]},                                   # an object to use
        2: {1: "b", 26: [{1: 3, 2: 900, 3: "Crystal", 5: ["Crystal"], 6: 2, 8: [601, 602]}]},  # found in objects
        3: {1: "c", 26: [{1: 3, 2: 901, 3: "Fang", 5: ["Wolf"], 6: 1, 8: [77]}]},  # a drop: no object
        4: {1: "d", 26: [[1, 77, "Wolf", 5]]},                                      # a kill
        5: {1: "e"},                                                                # no objectives
    }
    assert spawns.objective_objects(quests) == {500, 601, 602}


def test_thin_keeps_one_spawn_per_cell_and_at_most_the_cap_evenly():
    pts = [(10.0, 10.0), (10.4, 10.4), (12.0, 10.0), (50.04, 60.06)]
    assert spawns.thin(pts, cell=1.5, cap=10) == [(10.0, 10.0), (12.0, 10.0), (50.0, 60.1)]
    many = [(float(i), 0.0) for i in range(0, 200, 2)]
    kept = spawns.thin(many, cell=1.5, cap=10)
    assert len(kept) == 10 and kept[0] == (0.0, 0.0)


def test_spawns_of_groups_by_object_and_map_and_skips_the_ones_without():
    sp = {601: [{"map_id": 1449, "x": 20.0, "y": 30.0}, {"map_id": 1449, "x": 60.0, "y": 70.0},
                {"map_id": 1446, "x": 5.0, "y": 5.0}], 602: []}
    assert spawns.spawns_of(sp, {601, 602, 603}) == {601: {1446: [(5.0, 5.0)], 1449: [(20.0, 30.0), (60.0, 70.0)]}}


def test_the_text_reads_back_as_lua():
    text = spawns.spawns_text({601: {1449: [(20.0, 30.5)]}}, "-- test\n")
    assert "[601] = {[1449] = {20, 30.5}}," in text
    assert "format = 1" in text


def test_the_shipped_file_holds_un_goros_power_crystals():
    path = DATA / "Spawns.lua"
    data = walk._plain(walk._data_file(path).spawns)
    assert data["format"] == spawns.FORMAT
    assert path.stat().st_size <= spawns.SIZE_LIMIT
    # the Power Crystals of Crystals of Power (4284): all over Un'Goro Crater
    for oid in (164658, 164659, 164660, 164661):
        pts = data[oid][1449]
        assert len(pts) >= 40          # x, y pairs: 20 places or more
        xs = pts[0::2]
        assert max(xs) - min(xs) > 40  # spread across the zone


def test_rares_of_keeps_the_objective_creatures_that_are_rare_or_stand_in_a_place_or_two():
    quests = {1: {26: [[1, 500, "Rare Wolf", 1], [3, 9, "Fang", 4, ["Wolf"], 1, None, [501, 502]], [2, 77, "Crate"]]}}
    assert spawns.objective_npcs(quests) == {500, 501, 502}
    npcs = {500: {"rank": 4}, 501: {"rank": 0}, 502: {"rank": 0}}
    many = [{"map_id": 1, "x": float(i), "y": 2.0} for i in range(9)]
    npc_spawns = {500: many, 501: many, 502: [{"map_id": 1, "x": 10.26, "y": 20.0}]}
    out = spawns.rares_of(npcs, npc_spawns, {500, 501, 502, 503})
    assert out == {500: [(1, 0.0, 2.0), (1, 1.0, 2.0), (1, 2.0, 2.0), (1, 3.0, 2.0)], 502: [(1, 10.3, 20.0)]}
    text = spawns.rares_text(out)
    assert "ns.Data.rares = { format = 1," in text and "[502] = {1, 10.3, 20}," in text
