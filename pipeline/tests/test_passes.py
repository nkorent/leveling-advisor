"""pipeline/passes.py: the passes between zones (Data/Passes.lua) from the shipped walk graph."""
import math
from pathlib import Path

import pytest

from pipeline import passes, walk
from pipeline.census import read_census_json

ROOT = Path(__file__).parents[2]
DATA = ROOT / "LevelingAdvisor" / "Data"
CENSUS = ROOT / "data" / "census" / "maps.json"

# Golden points. The flight masters are Shortest Path Forever's Data/Taxi.lua TaxiNodes (from the client's
# TaxiNodes table): 13 "Tarren Mill, Hillsbrad" and 17 "Hammerfall, Arathi", world yards on map 0.
TARREN_MILL = (1424, -0.06, -859.91)
HAMMERFALL = (1417, -916.29, -3496.89)
GILVERADIN = (1425, 26.7, 48.6)             # Gilveradin Sunchaser, The Hinterlands


# ---------------------------------------------------------------- synthetic graphs

def grid(cols, rows, zone_of, step=32.0, link=None, factor=1.6):
    """A grid of nodes `step` yd apart, joined two-way to their 4 neighbours where link(a, b) allows
    (cells (c, r)); labels from zone_of(c, r). Returns (graph, labels, {cell: node})."""
    g, labels, at = passes.Graph(), [], {}
    for c in range(cols):
        for r in range(rows):
            at[(c, r)] = g.node(c * step, r * step)
            labels.append(zone_of(c, r))
    for (c, r), u in at.items():
        for t in ((c + 1, r), (c, r + 1)):
            if t in at and (link is None or link((c, r), t)):
                g.edge(u, at[t], factor)
                g.edge(at[t], u, factor)
    return g, labels, at


def two_zones(c, r):
    return 1 if c < 2 else 2


def by_pair(rows):
    out = {}
    for row in rows:
        out.setdefault((row["from"], row["to"]), []).append(row)
    return out


# ---------------------------------------------------------------- crossings and passes

def test_a_ledge_gives_a_one_way_crossing():
    g = passes.Graph()
    a1, a2, b1, b2 = g.node(0, 0), g.node(32, 0), g.node(64, 0), g.node(96, 0)
    for u, v in ((a1, a2), (b1, b2)):
        g.edge(u, v)
        g.edge(v, u)
    g.edge(a2, b1)                                  # the drop off the ledge; no way back up
    rows = passes.passes_of(g, [1, 1, 2, 2])
    assert [(r["from"], r["to"], r["u"], r["v"]) for r in rows] == [(1, 2, a2, b1)]
    assert rows[0]["yards"] == pytest.approx(32.0) and rows[0]["edges"] == 1


def test_a_crossing_off_the_zone_main_ground_takes_no_seed_and_one_into_a_dead_end_no_tail():
    """1.3.0: Arathi's plateau by The Hinterlands is reached only by the drop from The Hinterlands, so the
    crossing back up from it cannot be walked to from Arathi's own ground (no seed), though the chain from
    The Hinterlands still passes it; a crossing whose landing never leads to the zone's ground gets no
    tail."""
    g = passes.Graph()
    # zone 1: main ground m1 <-> m2, and a plateau p one may only drop from (p -> m1), far from the rest
    m1, m2, p = g.node(0, 0), g.node(32, 0), g.node(600, 0)
    # zone 2: main ground n1 <-> n2, and a pit k one may drop into from zone 1 but never leave
    n1, n2, k = g.node(600, 32), g.node(32, 32), g.node(32, -300)
    for u, v in ((m1, m2), (n1, n2)):
        g.edge(u, v)
        g.edge(v, u)
    g.edge(p, m1)          # the plateau drops onto zone 1's ground
    g.edge(n1, p)          # zone 2 -> the plateau (zone 1): a crossing, its landing reaches zone 1's ground
    g.edge(p, n1)          # the plateau -> zone 2: a crossing whose start zone 1's ground never reaches
    g.edge(m2, n2)         # zone 1 -> zone 2 on the ground, and back
    g.edge(n2, m2)
    g.edge(m2, k)          # zone 1 -> the pit (zone 2): its landing never reaches zone 2's ground
    labels = [1, 1, 1, 2, 2, 2]
    rows = passes.passes_of(g, labels)
    ok = passes.reach_flags(g, labels, rows)
    got = {(r["from"], r["to"], r["u"], r["v"]): f for r, f in zip(rows, ok)}
    assert got[(1, 2, p, n1)] == passes.TAIL          # off zone 1's ground: no seed
    assert got[(2, 1, n1, p)] == passes.SEED | passes.TAIL
    assert got[(1, 2, m2, n2)] == passes.SEED | passes.TAIL
    assert got[(2, 1, n2, m2)] == passes.SEED | passes.TAIL
    assert got[(1, 2, m2, k)] == passes.SEED          # into the pit: no tail


def test_flags_are_written_only_when_not_both_and_search_and_finish_respect_them():
    data = {"format": 1, "crossings": [[1, 2, 10.0, 10.0, 0, 0, 0, passes.TAIL], [1, 2, 20.0, 20.0, 0, 100, 0],
                                       [2, 3, 30.0, 30.0, 0, 200, 0, passes.SEED]],
            "walks": {2: [2, 3, 50]}}
    text = passes.passes_text(data, "-- test\n")
    assert "{1, 2, 10, 10, 0, 0, 0, 2}" in text and "{1, 2, 20, 20, 0, 100, 0}" in text
    d, prev = passes.search(data, 1, lambda c: 5.0)
    assert d[1] == math.inf and d[2] == 5.0            # crossing 1 takes no seed
    assert d[3] == 55.0
    assert passes.finish(data, d, 2, lambda c: 1.0) == (6.0, 2)
    assert passes.finish(data, d, 3, lambda c: 1.0) is None    # crossing 3 takes no tail


def test_a_long_open_border_is_split_into_passes_no_longer_than_the_split_length():
    g, labels, at = grid(4, 63, two_zones)          # a 1,984-yard border, open all along
    rows = by_pair(passes.passes_of(g, labels))
    span = 62 * 32.0
    for pair, other in (((1, 2), 2), ((2, 1), 1)):
        found = rows[pair]
        assert len(found) == math.ceil(span / passes.SPLIT_YD)
        assert sum(r["edges"] for r in found) == 63
        for r in found:
            assert labels[r["v"]] == other and labels[r["u"]] != other
        ys = sorted(g.ys[r["v"]] for r in found)
        assert all(b - a <= passes.SPLIT_YD + 32 for a, b in zip(ys, ys[1:]))


def test_close_crossings_merge_and_far_ones_stay_apart():
    gaps = {2, 3, 15}                               # rows 2 and 3 are 32 yd apart, 15 is far off

    def link(a, b):
        return two_zones(*a) == two_zones(*b) or a[1] in gaps

    g, labels, _ = grid(4, 21, two_zones, link=link)
    rows = by_pair(passes.passes_of(g, labels))
    assert sorted(r["edges"] for r in rows[(1, 2)]) == [1, 2]
    assert sorted(r["edges"] for r in rows[(2, 1)]) == [1, 2]


def test_the_pass_point_is_its_most_road_like_crossing_ties_nearest_the_middle():
    g, labels, at = grid(4, 9, two_zones, link=lambda a, b: two_zones(*a) == two_zones(*b))
    for r in range(9):
        g.edge(at[(1, r)], at[(2, r)], 1.2 if r == 1 else 1.6)
    (row,) = passes.passes_of(g, labels)
    assert (row["u"], row["v"], row["factor"]) == (at[(1, 1)], at[(2, 1)], 1.2)
    g, labels, at = grid(4, 9, two_zones, link=lambda a, b: two_zones(*a) == two_zones(*b))
    for r in range(9):
        g.edge(at[(1, r)], at[(2, r)])
    (row,) = passes.passes_of(g, labels)
    assert row["v"] == at[(2, 4)]                   # all off road: the middle one


def test_crossings_into_different_pieces_of_a_zone_are_different_passes():
    # zone 2 is cut in two by a wall at row 4; both halves meet zone 1 next to each other
    def link(a, b):
        return not (two_zones(*a) == 2 and {a[1], b[1]} == {3, 4})

    g, labels, at = grid(4, 8, two_zones, link=link)
    rows = by_pair(passes.passes_of(g, labels))
    assert len(rows[(1, 2)]) == 2
    assert {labels[r["v"]] for r in rows[(1, 2)]} == {2}
    assert {g.ys[r["v"]] < 4 * 32 for r in rows[(1, 2)]} == {True, False}


# ---------------------------------------------------------------- zones of nodes

def test_unzoned_nodes_take_the_zone_of_the_nearest_zoned_node():
    g, labels, at = grid(7, 3, lambda c, r: 1 if c < 2 else (2 if c > 4 else None))
    assert passes.fill(g, labels) == 9
    assert [labels[at[(c, 0)]] for c in range(7)] == [1, 1, 1, 1, 2, 2, 2]
    rows = by_pair(passes.passes_of(g, labels))
    assert set(rows) == {(1, 2), (2, 1)}


def test_a_small_piece_of_a_zone_goes_to_the_zone_it_leads_into():
    # zone 1 at the left, zone 2 at the right; a 3-node slope of zone 2 hangs off zone 1 at the top
    # and does not reach the rest of zone 2 inside zone 2
    def zone_of(c, r):
        if r == 0 and c in (3, 4, 5):
            return 2
        return 1 if c < 6 else 2

    g, labels, at = grid(9, 6, zone_of, link=lambda a, b: {a, b} != {(5, 0), (6, 0)})
    assert passes.absorb(g, labels, piece_min=10) == 3
    assert [labels[at[(c, 0)]] for c in (3, 4, 5)] == [1, 1, 1]
    rows = passes.passes_of(g, labels)
    assert all(g.xs[r["v"]] >= 5 * 32 for r in rows)    # only the real border, at columns 5 / 6


def test_a_corner_a_road_clips_goes_to_the_neighbour_it_shares_most_edges_with():
    # zone 3 owns a big piece far away and a 2-node corner between zones 1 and 2 on the road
    g = passes.Graph()
    road = [g.node(32.0 * i, 0) for i in range(6)]
    far = [g.node(32.0 * i, 1000) for i in range(12)]
    side = g.node(64, 32)                              # zone 1's second way onto the corner
    labels = [1, 1, 3, 3, 2, 2] + [3] * 12 + [1]
    for u, v in [*zip(road, road[1:]), *zip(far, far[1:]), (side, road[1]), (side, road[2])]:
        g.edge(u, v)
        g.edge(v, u)
    assert passes.absorb(g, labels, piece_min=10) == 2
    assert labels[road[2]] == labels[road[3]] == 1
    assert [(r["from"], r["to"]) for r in passes.passes_of(g, labels)] == [(1, 2), (2, 1)]


# ---------------------------------------------------------------- walks inside a zone

def test_walks_inside_a_zone_are_the_shortest_yards_over_its_own_nodes():
    # zones 1 | 2 | 3 in columns; zone 2 has a wall the walk goes round
    def zone_of(c, r):
        return 1 if c < 2 else (2 if c < 6 else 3)

    def link(a, b):
        wall = {a, b} & {(3, r) for r in range(1, 5)}
        return not (wall and a[0] != b[0])           # no step across column 3 at rows 1-4

    g, labels, at = grid(8, 5, zone_of, link=link)
    rows = passes.passes_of(g, labels)
    walks = passes.walks_of(g, labels, rows)
    into = [i for i, r in enumerate(rows) if (r["from"], r["to"]) == (1, 2)]
    out = [j for j, r in enumerate(rows) if (r["from"], r["to"]) == (2, 3)]
    back = [j for j, r in enumerate(rows) if (r["from"], r["to"]) == (2, 1)]
    (a,), (b,) = into, out
    assert (rows[a]["v"], rows[b]["u"]) == (at[(2, 2)], at[(5, 2)])     # both passes' middles
    # from (2, 2) up to row 0, across, down to (5, 2), then over b's edge into zone 3
    assert walks[(a, b)] == pytest.approx(64 + 96 + 64 + 32)
    assert walks[(a, back[0])] == pytest.approx(32)                     # into zone 2 and straight back
    for i, j in walks:                                # a walk runs inside the zone i leads into and j leaves
        assert rows[i]["to"] == rows[j]["from"]


def test_a_pair_with_no_walk_inside_the_zone_is_absent():
    g = passes.Graph()
    a, b1, b2, c = g.node(0, 0), g.node(32, 0), g.node(64, 0), g.node(96, 0)
    g.edge(a, b1)
    g.edge(b2, c)                                    # zone 2's two nodes are not joined inside zone 2
    rows = passes.passes_of(g, [1, 2, 2, 3])
    assert passes.walks_of(g, [1, 2, 2, 3], rows) == {}


# ---------------------------------------------------------------- the data file

def sample_data():
    return {"format": 1,
            "crossings": [[1424, 1425, 81.2, 33.0, 0, 1234, -567], [1425, 1424, -0.4, 101.3, 0, 1240, -560],
                          [1413, 1440, 50.0, 1.5, 1, -98, 3000]],
            "walks": {1424: [2, 1, 40], 1425: [1, 2, 1840]}}


def test_format_round_trip(tmp_path):
    data = sample_data()
    header = passes.ATTRIBUTION.format(commit="c7a1e42db753db84758ac6df96cfd6ae036e9259", client="1.60.1.71139")
    path = tmp_path / "Passes.lua"
    size = passes.emit(path, data, header)
    text = path.read_text(encoding="utf-8")
    assert size == len(text.encode("utf-8"))
    assert text.startswith("-- Derived from Shortest Path Forever's walking maps (Cillian Berragan, "
                           "GPL-3.0-or-later, commit c7a1e42db753db84758ac6df96cfd6ae036e9259)")
    assert "TrinityCore" in text and "Polestar" in text and "ZoneCells" in text and "Do not edit." in text
    assert "local _, ns = ...\nns.Data = ns.Data or {}\nns.Data.passes = {\n  format = 1," in text
    assert passes.read_passes(path) == data


def test_the_size_gate():
    passes.check_size(passes.SIZE_LIMIT)
    with pytest.raises(walk.WalkError, match="gate"):
        passes.check_size(passes.SIZE_LIMIT + 1)


def test_world_to_zone_inverts_zone_to_world():
    census = read_census_json(CENSUS)
    to_world, to_zone = walk.zone_to_world(census), walk.world_to_zone(census)
    for zone, x, y in ((1425, 26.7, 48.6), (1413, 3.0, 97.5), (1424, -1.5, 101.0)):
        inst, wx, wy = to_world(zone, x, y)
        assert to_zone(zone, inst, wx, wy) == pytest.approx((x, y))
    assert to_zone(2521, 2991, 0, 0) is None         # Zephras Isle has no census rect
    assert to_zone(1425, 1, *to_world(1425, 50, 50)[1:]) is None   # The Hinterlands is not on Kalimdor


# ---------------------------------------------------------------- the search (the reference of Engine/Passes.lua)

def test_search_finish_and_chain():
    data = {"format": 1, "crossings": [
        [1, 2, 0, 0, 0, 0, 0], [2, 3, 0, 0, 0, 0, 0], [3, 2, 0, 0, 0, 0, 0], [1, 3, 0, 0, 0, 0, 0],
        [3, 4, 0, 0, 0, 0, 0]],
        "walks": {2: [1, 2, 100], 3: [2, 3, 10, 2, 5, 30, 4, 5, 500, 4, 3, 1]}}
    seeds = {1: 50, 4: 20}
    d, prev = passes.search(data, 1, lambda c: seeds.get(c))
    assert d[1] == 50 and d[2] == 150 and d[4] == 20 and d[3] == 21 and d[5] == 180
    assert passes.chain(prev, 5) == [1, 2, 5]
    assert passes.chain(prev, 3) == [4, 3]
    assert passes.finish(data, d, 4, lambda c: 7) == (187, 5)
    assert passes.finish(data, d, 9, lambda c: 7) is None
    d, _ = passes.search(data, 4, lambda c: 0)        # no crossing leads out of zone 4
    assert all(v == math.inf for v in d.values())


# ---------------------------------------------------------------- the shipped data

def shipped():
    return passes.read_passes(DATA / "Passes.lua")


def chain_walk(data, start, target):
    """The least walk through the passes from a world point (zone, x, y) on map 0 to a zone point."""
    census = read_census_json(CENSUS)
    inst, tx, ty = walk.zone_to_world(census)(*target)
    zone, sx, sy = start
    rows = data["crossings"]

    def seed(c):
        return math.hypot(rows[c - 1][5] - sx, rows[c - 1][6] - sy)

    d, prev = passes.search(data, zone, seed)
    yards, c = passes.finish(data, d, target[0], lambda c: math.hypot(rows[c - 1][5] - tx, rows[c - 1][6] - ty))
    return yards, [(rows[k - 1][0], rows[k - 1][1]) for k in passes.chain(prev, c)]


def test_the_shipped_passes_hold_our_zones_and_stay_small():
    data = shipped()
    zones = walk.load_zones(DATA / "Zones.lua")
    assert (DATA / "Passes.lua").stat().st_size <= passes.SIZE_LIMIT
    assert data["format"] == passes.FORMAT and len(data["crossings"]) > 100
    for a, b, x, y, inst, wx, wy, *flags in data["crossings"]:
        assert a in zones and b in zones and a != b and inst in (0, 1)
        assert flags in ([], [passes.SEED], [passes.TAIL], [0])
        # a point is just across the border; a node filled or moved to a zone can lie past its map's edge
        # (the Swamp of Sorrows' pass into Redridge runs through a strip of Riverglades' squares: y -34.9)
        assert -50 <= x <= 150 and -50 <= y <= 150
    for zone, triples in data["walks"].items():
        assert len(triples) % 3 == 0
        for k in range(0, len(triples), 3):
            a, b, yards = triples[k:k + 3]
            assert data["crossings"][a - 1][1] == zone and data["crossings"][b - 1][0] == zone and yards >= 0


def test_the_arathi_hinterlands_pass_takes_no_start_from_arathi_ground():
    """The owner (2026-12-05): no walk from Arathi's ground crosses into The Hinterlands; the walk graph's
    crossing there starts on a plateau only the drop from The Hinterlands reaches."""
    data = shipped()
    for row in data["crossings"]:
        if (row[0], row[1]) == (1417, 1425):
            assert not passes._flags(row) & passes.SEED


def test_golden_tarren_mill_is_the_nearer_way_to_gilveradin_sunchaser():
    """The owner's case (2026-12-05): from Tarren Mill the road leads into The Hinterlands; from Hammerfall
    the mountains are in the way, though Hammerfall is nearer in a straight line."""
    data = shipped()
    census = read_census_json(CENSUS)
    _, gx, gy = walk.zone_to_world(census)(*GILVERADIN)
    assert math.hypot(gx - HAMMERFALL[1], gy - HAMMERFALL[2]) < math.hypot(gx - TARREN_MILL[1], gy - TARREN_MILL[2])
    tarren, tarren_chain = chain_walk(data, TARREN_MILL, GILVERADIN)
    hammer, _ = chain_walk(data, HAMMERFALL, GILVERADIN)
    assert tarren < hammer
    assert tarren_chain == [(1424, 1425)]            # straight over the Hillsbrad - Hinterlands pass
