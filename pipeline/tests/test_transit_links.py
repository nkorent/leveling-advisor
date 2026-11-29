"""The Deeprun Tram and the Rut'theran <-> Darnassus portal (zones.toml), from Blizzard's client tables.

fixtures/wago/ holds the rows the four points come from, copied verbatim from wago.tools' DB2 CSV
exports for build 1.60.1.71139 (data/REFERENCE_SOURCES.md): the AreaTrigger that moves the player
to the other city, and the UiMapAssignment row of each city map. The recomputed points must match
the curated links, in the loaded zones and in the built LevelingAdvisor/Data/Zones.lua.
"""
import csv
from pathlib import Path

import pytest

from pipeline.curated import load_zones, read_toml
from pipeline.tests.test_emit import load_lua, lua_values

HERE = Path(__file__).parent
FX = HERE / "fixtures" / "wago"
ROOT = HERE.parents[1]
CURATED = ROOT / "data" / "curated"
BUILD = "1.60.1.71139"

# (from uiMap, to uiMap, kind, label, AreaTrigger ID at the departure)
TRANSIT = [
    (1453, 1455, "tram", "tram to Ironforge", 2173),                # Stormwind City, Dwarven District
    (1455, 1453, "tram", "tram to Stormwind City", 2175),           # Ironforge, Tinker Town
    (1438, 1457, "portal", "portal to Darnassus", 542),             # Teldrassil, Rut'theran Village
    (1457, 1438, "portal", "portal to Rut'theran Village", 527),    # Darnassus
]


def read_csv(name: str) -> list[dict]:
    with open(FX / f"{name}.csv", newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


TRIGGERS = {int(r["ID"]): r for r in read_csv("AreaTrigger")}
ASSIGNMENTS = read_csv("UiMapAssignment")


def ui_map_point(ui_map: int, continent: int, world_x: float, world_y: float) -> tuple[float, float]:
    """World yards -> 0-100 on uiMap, through its UiMapAssignment row on that continent whose region holds
    the point. Region_0/1 are the minimum world X/Y, Region_3/4 the maximum; the map's x runs along
    world -Y and its y along world -X, over the UiMin..UiMax part of the map."""
    for r in ASSIGNMENTS:
        min_x, min_y, max_x, max_y = (float(r[k]) for k in ("Region_0", "Region_1", "Region_3", "Region_4"))
        if int(r["UiMapID"]) == ui_map and int(r["MapID"]) == continent \
                and min_x <= world_x <= max_x and min_y <= world_y <= max_y:
            u0, v0, u1, v1 = (float(r[k]) for k in ("UiMin_0", "UiMin_1", "UiMax_0", "UiMax_1"))
            return (100 * (u0 + (max_y - world_y) / (max_y - min_y) * (u1 - u0)),
                    100 * (v0 + (max_x - world_x) / (max_x - min_x) * (v1 - v0)))
    raise LookupError(f"no UiMapAssignment row of {ui_map} on map {continent} holds ({world_x}, {world_y})")


def trigger_point(ui_map: int, trigger: int) -> tuple[float, float]:
    t = TRIGGERS[trigger]
    return ui_map_point(ui_map, int(t["ContinentID"]), float(t["Pos_0"]), float(t["Pos_1"]))


def source(trigger: int) -> str:
    return f"wago.tools DB2 AreaTrigger {trigger} + UiMapAssignment (Blizzard client tables, build {BUILD})"


def test_the_trigger_points_on_their_city_maps():
    points = {trigger: tuple(round(v, 2) for v in trigger_point(src, trigger))
              for src, _, _, _, trigger in TRANSIT}
    assert points == {2173: (69.58, 30.27), 2175: (78.02, 51.37), 542: (55.87, 89.34), 527: (29.13, 41.21)}


@pytest.mark.parametrize("ui_map, continent, world, to", [
    (1438, 1, (8532.0, 1023.7), 1439),     # Rut'theran - Auberdine
    (1453, 0, (-8654.5, 1344.4), 1439),    # Stormwind - Auberdine
])
def test_the_conversion_reproduces_the_openmap_boat_links(ui_map, continent, world, to):
    """OpenMap Places.lua's boat departures (world yards), placed by pipeline.poi through the census rects."""
    x, y = ui_map_point(ui_map, continent, *world)
    rows = [r for r in read_toml(CURATED / "links.generated.toml")["links"]
            if (r["from"], r["to"], r["kind"]) == (ui_map, to, "boat")]
    assert len(rows) == 1
    assert (x, y) == (pytest.approx(rows[0]["x"], abs=0.1), pytest.approx(rows[0]["y"], abs=0.1))


@pytest.fixture(scope="module")
def zones():
    return load_zones(CURATED / "zones.toml", None, CURATED / "links.generated.toml")


@pytest.mark.parametrize("src, to, kind, label, trigger", TRANSIT)
def test_curated_zones_carry_the_link(zones, src, to, kind, label, trigger):
    links = [l for l in zones[src]["links"] if (l["to"], l["kind"]) == (to, kind)]
    assert len(links) == 1
    link = links[0]
    x, y = trigger_point(src, trigger)
    assert (link["x"], link["y"]) == (pytest.approx(x, abs=0.1), pytest.approx(y, abs=0.1))
    assert (link["label"], link["faction"], link["source"]) == (label, "Alliance", source(trigger))


@pytest.fixture(scope="module")
def built_zones():
    return load_lua(ROOT / "LevelingAdvisor" / "Data" / "Zones.lua").Data.zones


@pytest.mark.parametrize("src, to, kind, label, trigger", TRANSIT)
def test_built_zones_carry_the_link(built_zones, src, to, kind, label, trigger):
    links = [l for l in lua_values(built_zones[src].links) if (l.to, l.kind) == (to, kind)]
    assert len(links) == 1
    x, y = trigger_point(src, trigger)
    assert (links[0].x, links[0].y) == (pytest.approx(x, abs=0.1), pytest.approx(y, abs=0.1))
    assert (links[0].label, links[0].faction) == (label, 1)     # 1 = Alliance (emit.LINK_FACTION)
