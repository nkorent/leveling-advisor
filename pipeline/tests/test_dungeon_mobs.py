"""Dungeon run times and creature lists (pipeline/dungeon_mobs.py, Contract D of the 1.1.0 plan)."""
from pathlib import Path

import pytest

from pipeline.curated import load_dungeons
from pipeline.dungeon_mobs import (RUNS_FILE, dungeon_creatures, encounters_by_name, estimate_dungeons,
                                   load_runs, mob_rows, rough_kill_xp)

CURATED = Path(__file__).parents[2] / "data" / "curated"
AREA = 1581


def npc(name, level, max_level=None, rank=1, friendly=None, areas=None):
    """A QuestieDB NPC as pipeline.questiedb returns it (an instance creature: one placeholder, 0 points)."""
    return {"name": name, "friendly": friendly, "level": level, "faction_known": True, "max_level": max_level,
            "rank": rank, "areas": {AREA: 0} if areas is None else areas}


def dungeon(min_level=17, max_level=26, name="Deadmines"):
    return {"name": name, "entrance": [1436, 38.2, 77.5], "min_level": min_level, "max_level": max_level,
            "group_size": 5, "faction": "Both", "live": True, "quests": [], "source": "openmap"}


# ---------------------------------------------------------------- which creatures count

def test_creatures_leave_out_friendly_neutral_critters_and_unlevelled():
    npcs = {
        1: npc("Defias Pirate", 19, 20),
        2: npc("Rat", 1, 1, rank=0, friendly="AH"),            # a critter: friendly to both
        3: npc("Kresh", 20, 20, friendly="AH"),                  # neutral: not hostile to either faction
        4: npc("Sorcerer Ashcrombe", 18, 18, friendly="A"),      # a quest NPC friendly to one faction
        5: npc("Deathstalker Adamant", 18, 18, friendly="H"),
        6: npc("[DNT] Kill Credit", None, rank=None),            # no level
        7: npc(None, 20),                                        # no name
        8: npc("Hostile Critter", 1, 1, rank=0),                 # level 1: below the band
    }
    assert [c["id"] for c in dungeon_creatures(npcs, {AREA}, (12, 28))] == [1]


def test_creatures_must_be_inside_and_in_the_level_band():
    npcs = {
        1: npc("Inside", 19, 20),
        2: npc("Westfall Watchman", 16, 18, areas={40: 8}),      # spawns outside the instance only
        3: npc("Both Places", 16, 18, areas={40: 8, AREA: 0}),   # outside and inside: counts
        4: npc("Raid Bomb", 41, 41),                             # above the band (a raid's creature)
        5: npc("Placeholder Level", 9999, 9999),
    }
    assert [c["id"] for c in dungeon_creatures(npcs, {AREA}, (12, 28))] == [1, 3]


def test_creature_middle_level_rounds_half_up_and_elite_ranks():
    npcs = {1: npc("A", 18, 19, rank=0), 2: npc("B", 30, 30, rank=1), 3: npc("C", 54, 56, rank=2),
            4: npc("D", 20, None, rank=3), 5: npc("E", 21, 20, rank=4)}
    got = {c["name"]: (c["level"], c["elite"]) for c in dungeon_creatures(npcs, {AREA}, (1, 63))}
    assert got == {"A": (19, False), "B": (30, True), "C": (55, True), "D": (20, True), "E": (21, False)}


def test_duplicate_names_count_once_lowest_id_kept():
    npcs = {20: npc("Aku'mai", 28, 28), 10: npc("Aku'mai", 27, 27), 30: npc("Aku'mai Fisher", 24, 24)}
    got = dungeon_creatures(npcs, {AREA}, (1, 63))
    assert [(c["id"], c["name"], c["level"]) for c in got] == [(10, "Aku'mai", 27), (30, "Aku'mai Fisher", 24)]


def test_unknown_faction_counts_as_hostile_and_real_points_are_summed():
    n = npc("New Forever Elite", 25, 26, areas={AREA: 3, 4242: 1})
    n["faction_known"] = False
    got = dungeon_creatures({1: n}, {AREA, 4242}, (1, 63))
    assert [(c["name"], c["points"]) for c in got] == [("New Forever Elite", 4)]


# ---------------------------------------------------------------- grouping

def creature(cid, level, elite=True, rank=1, name=None):
    return {"id": cid, "name": name or f"c{cid}", "level": level, "elite": elite, "rank": rank, "points": 0}


def test_bosses_once_trash_spread_evenly_grouped_by_level_and_elite():
    found = [creature(1, 18, elite=False, rank=0), creature(2, 18), creature(3, 19), creature(4, 19),
             creature(5, 21, name="Edwin VanCleef"), creature(6, 20, rank=2)]
    # 10 trash over 4 trash creatures: 3, 3, 2, 2 in (level, id) order; the encounter and the rare once each
    assert mob_rows(found, 10, frozenset({"Edwin VanCleef"})) == [
        [18, 3, False], [18, 3, True], [19, 4, True], [20, 1, True], [21, 1, True]]


def test_ranks_boss_and_rare_count_once_without_an_encounter_list():
    found = [creature(1, 30), creature(2, 33, rank=3), creature(3, 32, elite=False, rank=4)]
    assert mob_rows(found, 7) == [[30, 7, True], [32, 1, False], [33, 1, True]]


def test_fewer_trash_kills_than_creatures_drops_empty_rows():
    found = [creature(1, 10), creature(2, 11), creature(3, 12)]
    assert mob_rows(found, 2) == [[10, 1, True], [11, 1, True]]


def test_only_bosses():
    assert mob_rows([creature(1, 30, name="Boss")], 50, frozenset({"Boss"})) == [[30, 1, True]]


def test_rough_kill_xp_is_the_classic_same_level_figure_elites_double():
    assert rough_kill_xp([[20, 2, True], [20, 1, False]]) == 2 * 145 * 2 + 145
    assert rough_kill_xp([]) == 0


# ---------------------------------------------------------------- encounter names

def test_encounters_by_name_wings_share_their_instance_list():
    places = {"instances": [{"members": [{"id": 36, "name": "Deadmines"}]},
                            {"members": [{"id": 189, "name": "Scarlet Monastery - Graveyard"},
                                         {"id": 189, "name": "Scarlet Monastery - Library"}]}],
              "unplaced": [{"id": 999, "name": "The Hidden Vault"}],
              "bosses": {36: ["Edwin VanCleef"], 189: ["Interrogator Vishas", "Arcanist Doan"], 999: ["Keeper"]}}
    enc = encounters_by_name(places)
    assert enc["deadmines"] == {"Edwin VanCleef"}
    assert enc["scarlet monastery graveyard"] == enc["scarlet monastery library"] == {"Interrogator Vishas",
                                                                                      "Arcanist Doan"}
    assert enc["hidden vault"] == {"Keeper"}
    assert encounters_by_name({"instances": [{"members": [{"id": 1, "name": "X"}]}]}) == {"x": frozenset()}


# ---------------------------------------------------------------- the curated table

def write(tmp_path, text):
    p = tmp_path / RUNS_FILE
    p.write_text(text, encoding="utf-8")
    return p


def test_load_runs(tmp_path):
    p = write(tmp_path, '[D]\nrun = 50\nareas = [1581]\ntrash = 150\nnote = "community 45-60 min"\n\n'
                        '[SMG]\nrun = 20\nareas = [796]\nlevels = [30, 33]\ntrash = 45\nnote = "x"\n\n'
                        '[ROL]\nrun = 50\nnote = "7 encounters x 7 min"\n')
    runs = load_runs(p, {"D": dungeon(), "SMG": dungeon(), "ROL": dungeon(), "RC": dungeon()})
    assert runs["D"] == {"run": 50, "note": "community 45-60 min", "areas": frozenset({1581}), "trash": 150,
                         "levels": None}
    assert runs["SMG"]["levels"] == (30, 33)
    assert runs["ROL"] == {"run": 50, "note": "7 encounters x 7 min", "areas": None, "trash": None, "levels": None}
    assert "RC" not in runs


@pytest.mark.parametrize("row, match", [
    ('[XX]\nrun = 5\nnote = "x"\n', "not a dungeon"),
    ('[D]\nrun = 5\nnote = "x"\nspeed = 3\n', "unknown field"),
    ('[D]\nrun = 0\nnote = "x"\n', "run"),
    ('[D]\nrun = 2.5\nnote = "x"\n', "run"),
    ('[D]\nrun = 5\n', "note"),
    ('[D]\nrun = 5\nnote = " "\n', "note"),
    ('[D]\nrun = 5\nnote = "x"\nareas = [1581]\n', "go together"),
    ('[D]\nrun = 5\nnote = "x"\ntrash = 9\n', "go together"),
    ('[D]\nrun = 5\nnote = "x"\nareas = []\ntrash = 9\n', "AreaTable"),
    ('[D]\nrun = 5\nnote = "x"\nareas = [1581]\ntrash = 0\n', "AreaTable"),
    ('[D]\nrun = 5\nnote = "x"\nlevels = [1, 2]\n', "levels"),
    ('[D]\nrun = 5\nnote = "x"\nareas = [1]\ntrash = 9\nlevels = [9, 2]\n', "levels"),
    ('D = 5\n', "not a table"),
])
def test_load_runs_rejects(tmp_path, row, match):
    with pytest.raises(ValueError, match=match):
        load_runs(write(tmp_path, row), {"D": dungeon()})


def test_shipped_table_covers_every_shipped_dungeon():
    dungeons = load_dungeons(CURATED / "dungeons.toml", CURATED / "dungeons.generated.toml",
                             quests_generated=CURATED / "dungeons.quests.generated.toml")
    runs = load_runs(CURATED / RUNS_FILE, dungeons)
    assert set(runs) == set(dungeons)
    assert all(5 <= r["run"] <= 180 for r in runs.values())
    shared = [k for k, r in runs.items() if r["areas"] and any(r["areas"] & o["areas"] for j, o in runs.items()
                                                                 if j != k and o["areas"])]
    assert shared and all(runs[k]["levels"] for k in shared)      # wings sharing an area are split by level
    for area in {a for r in runs.values() if r["areas"] for a in r["areas"]}:
        bands = sorted(r["levels"] for r in runs.values() if r["areas"] and area in r["areas"] and r["levels"])
        assert all(lo[1] < hi[0] for lo, hi in zip(bands, bands[1:])), area   # no creature in two wings


# ---------------------------------------------------------------- per dungeon

def test_estimate_dungeons():
    dungeons = {"D": dungeon(), "ROL": dungeon(15, 22, "Ruins of Lordaeron"), "RC": dungeon(13, 18, "Ragefire Chasm"),
                "WC": dungeon(15, 24, "Wailing Caverns")}
    runs = {"D": {"run": 50, "note": "n", "areas": frozenset({AREA, 77}), "trash": 4, "levels": None},
            "ROL": {"run": 50, "note": "n", "areas": None, "trash": None, "levels": None},
            "WC": {"run": 60, "note": "n", "areas": frozenset({718}), "trash": 9, "levels": None}}
    npcs = {1: npc("Defias Pirate", 19, 20), 2: npc("Defias Miner", 18, 18, rank=0),
            3: npc("Edwin VanCleef", 21, 21), 4: npc("Rat", 1, 1, rank=0, friendly="AH"),
            5: npc("Wailing Critter", 1, 1, rank=0, friendly="AH", areas={718: 0})}
    out, report = estimate_dungeons(dungeons, runs, npcs, {"deadmines": frozenset({"Edwin VanCleef"})})
    assert out["D"]["run"] == 3000 and out["D"]["mobs"] == [[18, 2, False], [20, 2, True], [21, 1, True]]
    assert out["D"]["quests"] == [] and out["D"]["name"] == "Deadmines"            # the other fields stay
    assert (out["ROL"]["run"], out["ROL"]["mobs"]) == (3000, None)
    assert "run" not in out["RC"] and out["RC"] == dungeons["RC"]
    assert (out["WC"]["run"], out["WC"]["mobs"]) == (3600, None)
    d = report["dungeons"]["D"]
    assert (d["creatures"], d["bosses"], d["mobs_elite"], d["mobs_normal"], d["mid_level"], d["spawn_points"]) == (
        3, 1, 3, 2, 21, 0)
    assert d["rough_kill_xp"] == 2 * (5 * 18 + 45) + 2 * 2 * (5 * 20 + 45) + 2 * (5 * 21 + 45)
    assert report["without_run"] == ["RC"]
    assert set(report["without_mobs"]) == {"RC", "ROL", "WC"}
    assert report["warnings"] == ["D: area 77 has no QuestieDB creature"]


# ---------------------------------------------------------------- real data (skipped without the vendor copy)

VENDOR = Path(__file__).parents[2] / "data" / "vendor"
REAL_ROOT = VENDOR / "QuestieDB"
REAL_BLACKLIST = VENDOR / "Questie-master" / "Database" / "Corrections" / "QuestieQuestBlacklist.lua"


@pytest.fixture(scope="module")
def real_npcs():
    if not REAL_ROOT.is_dir() or not REAL_BLACKLIST.is_file():
        pytest.skip("data/vendor/QuestieDB or the Questie master blacklist is absent")
    from pipeline.questiedb import load_questiedb
    return load_questiedb(REAL_ROOT, REAL_BLACKLIST).npcs


def test_real_shipped_table_finds_the_creatures_of_every_listed_dungeon(real_npcs):
    dungeons = load_dungeons(CURATED / "dungeons.toml", CURATED / "dungeons.generated.toml",
                             quests_generated=CURATED / "dungeons.quests.generated.toml")
    runs = load_runs(CURATED / RUNS_FILE, dungeons)
    _out, report = estimate_dungeons(dungeons, runs, real_npcs, {})
    assert report["warnings"] == [] and report["without_run"] == []
    assert {k for k, r in runs.items() if r["areas"]} == set(report["dungeons"]) - set(report["without_mobs"])
    # the curated trash counts rest on this: inside the instances QuestieDB has placeholders only
    assert all(d.get("spawn_points", 0) == 0 for d in report["dungeons"].values())


def test_real_deadmines_creatures(real_npcs):
    found = {c["name"]: c for c in dungeon_creatures(real_npcs, {1581}, (12, 28))}
    assert found["Edwin VanCleef"]["elite"] and found["Defias Pirate"]["elite"]
    assert not found["Defias Miner"]["elite"]
    assert "Rat" not in found and not any(name.startswith("[DNT]") for name in found)
