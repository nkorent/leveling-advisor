"""The shipped data/curated/zones.toml against the real census (skipped when the census is not built)."""
from pathlib import Path

import pytest

from pipeline.census import read_census_json
from pipeline.curated import load_generated_links, load_zones_with_problems

ROOT = Path(__file__).parents[2]
CENSUS = ROOT / "data" / "census" / "maps.json"
CURATED = ROOT / "data" / "curated"

pytestmark = pytest.mark.skipif(not CENSUS.is_file(), reason="data/census/maps.json not built")


@pytest.fixture(scope="module")
def loaded():
    census = read_census_json(CENSUS)
    zones, problems = load_zones_with_problems(CURATED / "zones.toml", census, CURATED / "links.generated.toml")
    return census, zones, problems


def test_zones_load_against_census_and_every_generated_link_attaches(loaded):
    census, zones, problems = loaded
    assert set(zones) <= set(census["maps"])
    assert problems == []
    rows, _ = load_generated_links(CURATED / "links.generated.toml")
    assert sum(len(z["links"]) for z in zones.values()) >= len(rows)
    assert all(l["to"] in census["maps"] for z in zones.values() for l in z["links"])


def test_expected_factions_and_kinds(loaded):
    _, zones, _ = loaded
    assert {zones[m]["name"]: zones[m]["faction"] for m in (1411, 1454, 1429, 1453)} == {
        "Durotar": "Horde", "Orgrimmar": "Horde", "Elwynn Forest": "Alliance", "Stormwind City": "Alliance"}
    assert zones[1454]["kind"] == "city" and zones[1459]["kind"] == "battleground"
    assert "kind" not in zones[1411]


def test_forever_zones_present_and_continentless_zone_has_no_continent(loaded):
    _, zones, _ = loaded
    assert {m: zones[m]["name"] for m in (2482, 2521, 2524, 2548, 2652)} == {
        2482: "Mount Hyjal", 2521: "Zephras Isle", 2524: "Darkspear Islands", 2548: "Riverglades",
        2652: "Shen'dralas"}
    assert zones[2521]["continent"] is None and zones[2482]["continent"] == 1414
    # Riverglades: curated without one; its census rect on the Eastern Kingdoms stays for pipeline poi
    assert zones[2548]["continent"] is None and zones[2548]["rect_continent"] == 1415 and zones[2548]["rect"]


def _landmasses(zones):
    from pipeline.adjacency import landmasses
    return landmasses(zones)


def test_landmasses_teldrassil_with_darnassus_apart_from_darkshore(loaded):
    _, zones, _ = loaded
    lm = _landmasses(zones)
    assert lm[1438] == lm[1457]                  # Teldrassil and Darnassus
    assert lm[1439] != lm[1438]                  # Darkshore is the mainland


def test_teldrassil_tree_top_takes_no_swim_and_rut_theran_village_is_a_shore_of_its_own(loaded):
    """The tree top (Teldrassil outside its area, Darnassus with it) is reached only by the portal and
    the Hearthstone; Rut'theran Village, at the foot of the tree, is a landmass of its own."""
    from pipeline.adjacency import dry_landmasses
    _, zones, _ = loaded
    lm = _landmasses(zones)
    assert dry_landmasses({m: {**z, "landmass": lm.get(m)} for m, z in zones.items()}) == {lm[1438]}
    assert zones[1438]["swim"] is False and all("swim" not in z for m, z in zones.items() if m != 1438)
    (area,) = zones[1438]["areas"]
    assert (area["area"], area["name"]) == (702, "Rut'theran Village")
    assert area["area"] not in set(lm.values())
    assert all("areas" not in z for m, z in zones.items() if m != 1438)
    left, right, top, bottom = area["rect"]
    # Teldrassil's links, the boat dock and the portal up, are where the boat from Darkshore and the
    # portal down from Darnassus land (Travel.arrivalPoint: the link back's departure)
    assert {l["kind"] for l in zones[1438]["links"]} == {"boat", "portal"}
    for l in zones[1438]["links"]:
        assert left <= l["x"] <= right and top <= l["y"] <= bottom, l["label"]


def test_landmasses_riverglades_and_zephras_isle_are_islands_of_their_own(loaded):
    _, zones, _ = loaded
    lm = _landmasses(zones)
    for island in (2548, 2521):                  # Riverglades, Zephras Isle
        assert island in lm
        assert [m for m, v in lm.items() if v == lm[island]] == [island]
    # both are curated: neither has a continent to join by its rect
    assert zones[2548]["landmass"] == 2548 and zones[2521]["landmass"] == 2521


def test_landmasses_each_continent_has_one_mainland_besides_the_islands(loaded):
    _, zones, _ = loaded
    lm = _landmasses(zones)
    islands = {1438, 1457, 2548, 2521}
    for continent in (1414, 1415):
        mainland = {lm[m] for m, z in zones.items() if m in lm and m not in islands and z["continent"] == continent}
        assert len(mainland) == 1, continent
