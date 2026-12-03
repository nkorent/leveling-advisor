"""pipeline/walk.py: SPF's walk grid reduced to the encoded walk graph (Data/Walk*.lua)."""
import math
import random
from pathlib import Path

import pytest

from pipeline import spf, walk
from pipeline.build import build
from pipeline.emit import emit_meta
from pipeline.poi import CONTINENT_BOUNDS
from pipeline.tests.test_build import load_data, provisional_oog

ROOT = Path(__file__).parents[2]
C = spf.CELLS


# ---------------------------------------------------------------- synthetic fine grids

def field(nx=1, ny=1, cx0=-20, cy0=3) -> spf.FineMap:
    """A map of nx x ny clusters of flat ground (every cell steps to all 8 neighbours)."""
    fm = spf.FineMap(0, {"cells": C, "nx": nx, "ny": ny, "cx0": cx0, "cy0": cy0},
                     {"grid": {}, "floor": {}, "terrain": {}})
    fm.clusters = list(range(nx * ny))
    for k in fm.clusters:
        fm.floors[k], fm.ground[k] = spf.Floors(None), {}
    for gc in range(fm.GX * fm.GY):
        fm.val[gc] = spf.GROUND
    steps(fm)
    return fm


def steps(fm):
    """Every ground cell steps to each ground neighbour (two-way flat ground)."""
    for gx in range(fm.GX):
        for gy in range(fm.GY):
            gc, m = gx * fm.GY + gy, 0
            if fm.val[gc] == spf.GROUND:
                for d in range(8):
                    tx, ty = gx + spf.DX[d], gy + spf.DY[d]
                    if 0 <= tx < fm.GX and 0 <= ty < fm.GY and fm.val[tx * fm.GY + ty] == spf.GROUND:
                        m |= 1 << d
            fm.mask[gc] = m
    fm.clear_cache()


def paint(fm, value, xs, ys):
    for gx in xs:
        for gy in ys:
            fm.val[gx * fm.GY + gy] = value
    steps(fm)


def node_cell(fm, part):
    return divmod(part.key // 8, fm.GY)


def edges_between(red, src_ok, dst_ok):
    fm = red.fm
    out = []
    for (k, b, i), elist in red.edges.items():
        a = node_cell(fm, red.parts[(k, b)][i])
        for e in elist:
            t = node_cell(fm, red.parts[(e[2], e[3])][e[4]])
            if src_ok(a) and dst_ok(t):
                out.append((a, t, e))
    return out


def segments(red):
    """Every drawn segment: (from cell, to cell), node to bends to target."""
    fm = red.fm
    for (k, b, i), elist in red.edges.items():
        ax, ay = node_cell(fm, red.parts[(k, b)][i])
        for e in elist:
            pts = [(ax, ay), *((ax + dx, ay + dy) for dx, dy in e[6]), node_cell(fm, red.parts[(e[2], e[3])][e[4]])]
            yield from zip(pts, pts[1:])


def crosses(fm, p, q):
    """The cells a drawn segment crosses that hold no walkable surface (water, blocked)."""
    return [(x, y) for x, y in walk.line_cells(*p, *q) if not walk.any_walkable(fm, x, y)]


def one_step(fm, p, q):
    """Some surface of cell p steps straight onto a surface of cell q (a ledge drop)."""
    a, b = p[0] * fm.GY + p[1], q[0] * fm.GY + q[1]
    return any(t // 8 == b for s in range(fm.surfaces(a) + 1) for t, _, _ in fm.steps(a * 8 + s))


def reachable(red, src, dst):
    seen, todo = {src}, [src]
    while todo:
        n = todo.pop()
        for e in red.edges.get(n, ()):
            if e[2:5] not in seen:
                seen.add(e[2:5])
                todo.append(e[2:5])
    return dst in seen


# ---------------------------------------------------------------- the reduction

def test_open_ground_one_node_a_block_eight_plain_edges():
    red = walk.reduce_map(field(), workers=1)
    assert len(red.parts) == walk.BLOCKS ** 2 and all(len(p) == 1 for p in red.parts.values())
    for (k, b), (part,) in red.parts.items():
        bx, by = divmod(b, walk.BLOCKS)
        inner = 1 <= bx <= walk.BLOCKS - 2 and 1 <= by <= walk.BLOCKS - 2
        # open: the block and its 8 neighbours have every step; the map's edge cells lack the outer ones
        assert part.open == (2 <= bx <= walk.BLOCKS - 3 and 2 <= by <= walk.BLOCKS - 3)
        edges = red.edges[(k, b, 0)]
        if inner:
            assert sorted((e[0], e[1]) for e in edges) == sorted(walk.NEAR[:8])
            assert all(e[4] == 0 and e[5] == 3 and e[6] == [] for e in edges)   # plain, off road


def test_a_cliff_splits_a_block_and_its_edges_go_down_only():
    fm = field()
    for gy in range(C):                               # x 10 -> 9 drops down; 9 -> 10 is no step
        gc = 9 * fm.GY + gy
        fm.mask[gc] &= ~(1 << 0 | 1 << 4 | 1 << 5)
    fm.clear_cache()
    red = walk.reduce_map(fm, workers=1)
    for by in range(walk.BLOCKS):
        parts = red.parts[(0, 2 * walk.BLOCKS + by)]     # block x 2 holds cells 8..11
        assert len(parts) == 2 and {node_cell(fm, p)[0] >= 10 for p in parts} == {True, False}
    assert edges_between(red, lambda a: a[0] <= 9, lambda t: t[0] >= 10) == []
    down = edges_between(red, lambda a: a[0] >= 10, lambda t: t[0] <= 9)
    assert down and any(e[0] == 0 and e[1] == 0 for _, _, e in down)      # top to bottom in its block


def test_a_pond_is_walked_round_and_never_drawn_across():
    fm = field()
    paint(fm, spf.WATER, range(26, 38), range(26, 38))
    red = walk.reduce_map(fm, workers=1)
    assert all(not crosses(fm, p, q) for p, q in segments(red))
    west, east = (0, 5 * walk.BLOCKS + 8, 0), (0, 10 * walk.BLOCKS + 8, 0)     # either side of the pond
    assert node_cell(fm, red.parts[west[:2]][0])[0] < 26 and node_cell(fm, red.parts[east[:2]][0])[0] > 37
    assert reachable(red, west, east) and reachable(red, east, west)


def test_a_detour_over_1_3_times_drops_the_edge_and_the_way_goes_round():
    fm = field()
    paint(fm, 0, [24], range(0, 60))                  # a wall between block columns 5 and 6, open at y >= 60
    red = walk.reduce_map(fm, workers=1)
    a, b = (0, 5 * walk.BLOCKS + 5, 0), (0, 6 * walk.BLOCKS + 5, 0)
    assert all(e[2:5] != b for e in red.edges[a]) and all(e[2:5] != a for e in red.edges[b])
    assert not edges_between(red, lambda p: p[0] < 24 and p[1] < 52, lambda t: t[0] > 24 and t[1] < 52)
    assert reachable(red, a, b) and reachable(red, b, a)
    assert all(not crosses(fm, p, q) for p, q in segments(red))


def test_a_long_detour_inside_two_blocks_drops_their_edge():
    """Two lone blocks joined only round a wall: the walk enters no third node's part, yet at more
    than 1.3 times the straight line the edge goes (a neighbour edge keeps the detour rule)."""
    fm = field()
    paint(fm, 0, range(C), range(C))
    paint(fm, spf.GROUND, range(20, 28), range(20, 24))       # blocks (5, 5) and (6, 5) only
    paint(fm, 0, [22], range(20, 23))                         # a zig-zag: through y 23, then y 20
    paint(fm, 0, [25], range(21, 24))
    red = walk.reduce_map(fm, workers=1)
    (pa,), (pb,) = red.parts[(0, 5 * walk.BLOCKS + 5)], red.parts[(0, 6 * walk.BLOCKS + 5)]
    dist, _ = walk.search(fm, pa.key, (0, fm.GX, 0, fm.GY))
    (ax, ay), (bx, by) = node_cell(fm, pa), node_cell(fm, pb)
    assert dist[pb.key] > walk.DETOUR_MAX * math.hypot(bx - ax, by - ay)     # the setup is a long detour
    assert red.edges[(0, 5 * walk.BLOCKS + 5, 0)] == [] and red.edges[(0, 6 * walk.BLOCKS + 5, 0)] == []


def test_every_drawn_segment_is_walkable_on_a_real_cluster():
    """Zephras Isle's cluster 14 cut from SPF's files: no drawn segment crosses water or a blocked cell,
    except a single step of SPF's own (a ledge drop)."""
    root = Path(__file__).parent / "fixtures" / "spf"
    fm = spf.FineMap(2991, spf.read_header(root / "Nav" / "Nav2991.lua"), spf.read_streams(root, 2991))
    red = walk.reduce_map(fm, workers=1)
    drawn = list(segments(red))
    assert len(drawn) > 3000 and sum(1 for e in red.edges.values() for x in e if x[6]) > 100
    bad = [(p, q) for p, q in drawn if crosses(fm, p, q) and not one_step(fm, p, q)]
    assert bad == []


def test_water_is_never_crossed():
    fm = field()
    paint(fm, spf.WATER, [30], range(C))
    red = walk.reduce_map(fm, workers=1)
    assert edges_between(red, lambda a: a[0] < 30, lambda t: t[0] > 30) == []
    assert edges_between(red, lambda a: a[0] > 30, lambda t: t[0] < 30) == []
    assert edges_between(red, lambda a: a[0] < 30, lambda t: t[0] < 30)


def test_road_cells_hold_the_nodes_and_lower_the_cost():
    fm = field()
    for gx in range(C):
        fm.road[gx * fm.GY + 21] = 63                 # a road along y = 21 (block row 5, cell 1)
    red = walk.reduce_map(fm, workers=1)
    for bx in range(walk.BLOCKS - 1):
        assert node_cell(fm, red.parts[(0, bx * walk.BLOCKS + 5)][0])[1] == 21
    along = edges_between(red, lambda a: a[1] == 21, lambda t: t[1] == 21)
    assert along and all(e[5] == 0 for _, _, e in along)                  # factor 1.0
    away = edges_between(red, lambda a: a[1] > 30, lambda t: t[1] > 30)
    assert away and all(e[5] == 3 for _, _, e in away)                    # factor 1.6


def test_a_wall_bends_the_edges_round_it_on_walkable_cells():
    fm = field()
    paint(fm, 0, range(30, 34), range(20, 40))
    red = walk.reduce_map(fm, workers=1)
    bent = [(a, e) for a, _, e in edges_between(red, lambda a: True, lambda t: True) if e[6]]
    assert bent
    for (ax, ay), e in bent:
        assert 1 <= len(e[6]) <= walk.BENDS_MAX
        for dx, dy in e[6]:
            assert fm.val[(ax + dx) * fm.GY + ay + dy] == spf.GROUND
    assert all(not crosses(fm, p, q) for p, q in segments(red))          # no drawn line cuts the wall


def test_open_is_cleared_by_a_neighbouring_drop_or_water():
    def opened(fm):
        red = walk.reduce_map(fm, workers=1)
        return red.parts[(0, 5 * walk.BLOCKS + 5)][0].open, red.parts[(0, 10 * walk.BLOCKS + 10)][0].open

    assert opened(field()) == (True, True)
    fm = field()
    fm.mask[25 * fm.GY + 21] &= ~1                    # in block (6, 5): one cell cannot step +x
    fm.clear_cache()
    assert opened(fm) == (False, True)
    fm = field()
    paint(fm, spf.WATER, [26], [22])                  # one water cell in block (6, 5)
    assert opened(fm) == (False, True)


def test_thinning_drops_a_bent_edge_two_plain_edges_replace():
    fm = field()
    red = walk.Reduction(fm)
    for b, cell in ((5 * walk.BLOCKS + 5, (21, 21)), (6 * walk.BLOCKS + 5, (25, 21)), (7 * walk.BLOCKS + 5, (29, 21))):
        red.parts[(0, b)] = [walk.Part(0, b, 0, (cell[0] * fm.GY + cell[1]) * 8)]
    a, c, t = ((0, b, 0) for b in (5 * walk.BLOCKS + 5, 6 * walk.BLOCKS + 5, 7 * walk.BLOCKS + 5))
    red.edges = {a: [(1, 0, *c, 3, []), (2, 0, *t, 3, [(4, 1)])], c: [(1, 0, *t, 3, [])], t: []}
    assert walk.thin(red) == 1 and red.edges[a] == [(1, 0, *c, 3, [])]
    red.edges = {a: [(1, 0, *c, 3, [(2, 3)]), (2, 0, *t, 3, [(4, 1)])], c: [(1, 0, *t, 3, [])], t: []}
    assert walk.thin(red) == 0                        # no plain way round: both stay


def test_a_narrow_passage_without_nodes_still_joins_its_ends(monkeypatch):
    """A 4-cell corridor (one row of one block) is no part with PART_MIN 5: the blocks on either side
    meet by an edge two blocks long, found without entering any third node's part."""
    monkeypatch.setattr(walk, "PART_MIN", 5)
    fm = field()
    paint(fm, 0, range(16, 20), range(C))             # block column 4 blocked ...
    paint(fm, spf.GROUND, range(16, 20), [33])        # ... but for one row
    red = walk.reduce_map(fm, workers=1)
    assert not any(b // walk.BLOCKS == 4 for _, b in red.parts)
    across = edges_between(red, lambda a: a[0] < 16, lambda t: t[0] >= 20)
    back = edges_between(red, lambda a: a[0] >= 20, lambda t: t[0] < 16)
    assert across and back and all(abs(e[0]) == 2 for _, _, e in across)


def test_islets_go_unless_a_quest_point_is_on_them():
    fm = field()
    paint(fm, spf.WATER, range(40, 60), range(40, 60))
    paint(fm, spf.GROUND, range(48, 56), range(48, 56))     # an islet of 2 x 2 blocks
    island = fm.world(52, 52)

    def nodes(points):
        red = walk.reduce_map(fm, workers=1)
        report = walk.prune(red, points)
        return sum(len(p) for p in red.parts.values()), report

    without, report = nodes([])
    assert report["components_dropped"] == 1 and report["nodes_dropped"] == 4
    assert [d["nodes"] for d in report["largest_dropped"]] == [4]
    kept, report = nodes([island])
    assert kept == without + 4 and report["components_kept_for_quest_points"] == 1


def test_pruning_keeps_only_what_one_can_reach_and_leave():
    fm = field()
    for gy in range(C):                               # x <= 9 only drops into the rest: a source
        fm.mask[9 * fm.GY + gy] &= 0
        fm.mask[9 * fm.GY + gy] |= 1 << 0
        for d in (0, 4, 5):
            fm.mask[10 * fm.GY + gy] &= ~(1 << spf.DIRECTION[(-spf.DX[d], -spf.DY[d])])
    fm.clear_cache()
    red = walk.reduce_map(fm, workers=1)
    walk.prune(red, [])
    assert all(node_cell(fm, p)[0] >= 10 for plist in red.parts.values() for p in plist)
    for elist in red.edges.values():
        for e in elist:
            assert e[4] < len(red.parts[(e[2], e[3])])       # renumbered targets exist


def test_edges_cross_cluster_edges():
    red = walk.reduce_map(field(nx=2), workers=1)
    k0, k1 = red.fm.ny * 0, red.fm.ny * 1
    crossing = [e for (k, b, i), elist in red.edges.items() if k == k0 for e in elist if e[2] == k1]
    assert crossing and all(e[0] >= 1 for e in crossing)


# ---------------------------------------------------------------- tags

def tagger():
    zone_cells = {0: {"i0": 0, "j0": 0, "columns": [[(1429, 2), (1453, 1), (0, 1)]] * 40}}
    towns = {7: {"area": 1, "map": 0, "i0": 30, "j0": 0, "w": 2, "h": 2, "cells": {0, 3}}}
    taxi = {7: {"map": 0, "x": 1010, "y": 10, "name": "Town", "faction": "Horde"},
            8: {"map": 0, "x": 2000, "y": 20, "name": "Camp", "faction": "Alliance"},
            9: {"map": 0, "x": 1500, "y": 1500, "name": "Shared A", "faction": "Alliance"},
            10: {"map": 0, "x": 1600, "y": 1500, "name": "Shared H", "faction": "Horde"},
            11: {"map": 0, "x": 50, "y": 140, "name": "Capital", "faction": "Alliance"}}
    zones = {1429: {"faction": 1, "minLevel": 5, "kind": None},
             1453: {"faction": 1, "minLevel": 10, "kind": "city"}}
    return walk.AreaTagger(zone_cells, towns, taxi, zones)


def test_villages_of_our_quest_npcs():
    def ring(npc0, side, m, x, y, n, r=20):
        return [(npc0 + i, side, m, x + r * math.cos(i), y + r * math.sin(i)) for i in range(n)]

    village = ring(100, 1, 0, 1000, 1000, 5)
    camp = ring(200, 2, 0, 5000, 5000, 3)                       # too few
    mixed = ring(300, 1, 0, 9000, 9000, 6) + [(399, 2, 0, 9100, 9000)]   # the other side within 150 yd
    other_map = ring(400, 2, 1, 1000, 1000, 4)
    towns = walk.npc_towns(village + camp + mixed + other_map + [(100, 1, 0, 1001, 1000)])
    assert [(t["map"], t["side"], t["npcs"]) for t in towns] == [(0, 1, 5), (1, 2, 4)]
    assert towns[0]["x"] == pytest.approx(1000, abs=20) and towns[0]["y"] == pytest.approx(1000, abs=20)
    t = walk.AreaTagger({}, {}, {}, {1429: {"faction": 1, "minLevel": 1, "kind": None}}, towns)
    assert t.tag(0, 1100, 1000)[0] == 1 and t.tag(0, 1200, 1000)[0] == 0 and t.tag(1, 1000, 1000)[0] == 2
    assert len(t.npc_towns) == 2


def test_tags_zone_levels_capitals_and_towns():
    t = tagger()
    assert t.tag(0, 10, 10) == (0, 5, 1429)                     # Elwynn ground
    assert t.tag(0, 10, 140) == (1, 0, 1453)                    # a capital: its side, no level
    assert t.tag(0, 10, 200) == (0, 0, None)                    # no zone
    assert t.tag(0, 1010, 10)[0] == 2                           # in the town's own chunk
    assert t.tag(0, 1010, 40)[0] == 0                           # a chunk of the area that is not the town's
    assert t.tag(0, 1043, 40)[0] == 2
    assert t.tag(0, 2100, 20)[0] == 1 and t.tag(0, 2200, 20)[0] == 0   # no area: a 150-yd circle
    assert t.tag(0, 1500, 1500)[0] == 0 and sorted(t.shared) == [9, 10]
    assert t.tag(2991, 0, 0)[2] == 2521                         # Zephras Isle is one zone
    assert t.unknown[None] >= 1


# ---------------------------------------------------------------- the format

def random_tile(rng):
    nodes, blocks = [], sorted(rng.sample(range(walk.BLOCKS ** 2), rng.randint(1, 40)))
    for b in blocks:
        for part in range(rng.randint(1, walk.PARTS_MAX)):
            offs = list(walk.NEAR) + list(walk.RING)
            edges = []
            for off in rng.sample(offs, rng.randint(0, 12)):
                for p in rng.sample(range(walk.PARTS_MAX), rng.randint(1, 2)):
                    edges.append({"dbx": off[0], "dby": off[1], "part": p, "factor": rng.choice((3, 3, 0, 1, 2)),
                                  "bends": [(rng.randint(-11, 11), rng.randint(-11, 11))
                                            for _ in range(rng.choice((0, 0, 0, 1, 2, 3)))]})
            edges.sort(key=walk.edge_order)
            nodes.append({"b": b, "part": part, "cell": rng.randrange(16), "layer": rng.randint(0, 1),
                          "open": rng.random() < 0.3, "area": rng.randrange(3), "edges": edges})
    return nodes, [(0, 0), (1, 25), (2, 60)]


def test_encode_decode_round_trip():
    rng = random.Random(7)
    for _ in range(200):
        nodes, palette = random_tile(rng)
        s = walk.encode_tile(nodes, palette)
        assert set(s) <= set(walk.ALPHABET)
        assert walk.decode_tile(s) == (palette, nodes)


def test_encoder_refuses_what_the_format_cannot_hold():
    node = {"b": 0, "part": 0, "cell": 0, "layer": 0, "open": False, "area": 0, "edges": []}
    with pytest.raises(ValueError):
        walk.encode_tile([{**node, "part": 1}], [(0, 0)])
    with pytest.raises(ValueError):
        walk.encode_tile([{**node, "edges": [{"dbx": 0, "dby": 1, "part": 0, "factor": 3, "bends": []},
                                             {"dbx": 1, "dby": 0, "part": 0, "factor": 3, "bends": []}]}],
                         [(0, 0)])
    with pytest.raises(ValueError):
        walk.encode_tile([{**node, "edges": [{"dbx": 0, "dby": 1, "part": 0, "factor": 3,
                                              "bends": [(40, 0)]}]}], [(0, 0)])
    with pytest.raises(ValueError):
        walk.encode_tile([node], [(0, 128)])
    many = [{"dbx": dx, "dby": dy, "part": 0, "factor": 3, "bends": [(0, 0)] * 3}
            for dx, dy in walk.RING[:16]] + [{"dbx": dx, "dby": dy, "part": 0, "factor": 3, "bends": [(0, 0)] * 3}
                                             for dx, dy in walk.NEAR[:6]]
    with pytest.raises(ValueError, match="63 bends"):
        walk.encode_tile([{**node, "edges": sorted(many, key=walk.edge_order)}], [(0, 0)])


def test_tiles_of_encodes_the_reduction():
    red = walk.reduce_map(field(), workers=1)
    walk.prune(red, [])
    tiles, counts = walk.tiles_of(red, tagger())
    assert list(tiles) == [walk.tile_key(-20, 3)]
    palette, nodes = walk.decode_tile(tiles[walk.tile_key(-20, 3)])
    assert len(nodes) == counts["nodes"] == walk.BLOCKS ** 2
    assert sum(len(n["edges"]) for n in nodes) == counts["edges"]
    by_block = {(n["b"], n["part"]): n for n in nodes}
    for (k, b, i), elist in red.edges.items():
        assert sorted((e[0], e[1], e[4]) for e in elist) == \
            sorted((e["dbx"], e["dby"], e["part"]) for e in by_block[(b, i)]["edges"])


def test_tile_keys_and_positions():
    assert walk.tile_of_key(walk.tile_key(-30, 12)) == (-30, 12)
    x, y = walk.node_world(-20, 3, 16 * walk.BLOCKS + 5, 3 * 4 + 1)
    cs = spf.TILE / C
    assert x == pytest.approx(-20 * spf.TILE + (16 * 4 + 3 + 0.5) * cs)
    assert y == pytest.approx(3 * spf.TILE + (5 * 4 + 1 + 0.5) * cs)
    assert walk.block_offset(-20, 3, 16 * walk.BLOCKS + 0, 2, -1) == (-19, 2, 1 * walk.BLOCKS + 16)


def test_the_lua_sample_fixture_is_current():
    path = ROOT / "spec" / "fixtures" / "walk_sample.lua"
    assert path.read_text(encoding="utf-8") == walk.sample_fixture_text(), \
        "run: python -m pipeline walk --sample-fixture spec/fixtures/walk_sample.lua"


# ---------------------------------------------------------------- files, gates, sources

def test_walk_files_carry_the_attribution(tmp_path):
    header = walk.ATTRIBUTION.format(commit="c7a1e42db753db84758ac6df96cfd6ae036e9259", client="1.60.1.71139")
    size = walk.emit_walk(tmp_path / "Walk0.lua", 0, {5699: "1000"}, header, {"tiles": 1})
    text = (tmp_path / "Walk0.lua").read_text(encoding="utf-8")
    assert size == len(text.encode())
    assert text.startswith("-- Derived from Shortest Path Forever's walking maps (Cillian Berragan, "
                           "GPL-3.0-or-later, commit c7a1e42db753db84758ac6df96cfd6ae036e9259)")
    assert "TrinityCore" in text and "Polestar" in text and "Do not edit." in text
    assert 'ns.Data.walk[0] = {\n  [5699] = "1000",\n}' in text
    assert walk.shipped_source(tmp_path) == walk.spf_source("c7a1e42db753db84758ac6df96cfd6ae036e9259")
    assert walk.shipped_source(tmp_path).startswith("Shortest Path Forever c7a1e42 walking maps (Cillian Berragan, "
                                                    "GPL-3.0-or-later;")
    walk.emit_walk(tmp_path / "Walk0.lua", 0, {}, walk.EMPTY_HEADER)
    assert walk.shipped_source(tmp_path) is None
    assert "ns.Data.walk[0]" not in (tmp_path / "Walk0.lua").read_text(encoding="utf-8")


def test_the_size_gate():
    walk.check_size({"Walk0.lua": walk.SIZE_LIMIT - 1, "Walk1.lua": 1})
    with pytest.raises(walk.WalkError, match="gate"):
        walk.check_size({"Walk0.lua": walk.SIZE_LIMIT, "Walk1.lua": 1})


def test_meta_sources_follow_the_walk_data(tmp_path):
    meta = {"built": "2026-12-03", "gameData": "1.60.1", "sources": ["outof.games (game data 1.60.1)"],
            "counts": {"quests": 1, "npcs": 2}}
    emit_meta(meta, tmp_path / "Meta.lua")
    before = (tmp_path / "Meta.lua").read_text(encoding="utf-8")
    walk.update_meta_sources(tmp_path / "Meta.lua", walk.spf_source("c7a1e42db753"))
    after = (tmp_path / "Meta.lua").read_text(encoding="utf-8")
    assert after == before.replace('"outof.games (game data 1.60.1)"}', '"outof.games (game data 1.60.1)", '
                                   '"' + walk.spf_source("c7a1e42db753") + '"}')
    walk.update_meta_sources(tmp_path / "Meta.lua", None)
    assert (tmp_path / "Meta.lua").read_text(encoding="utf-8") == before


def test_build_lists_the_walk_source_and_without_spf_empties_the_walk_files(tmp_path):
    out = tmp_path / "Data"
    header = walk.ATTRIBUTION.format(commit="c7a1e42db753db84758ac6df96cfd6ae036e9259", client="1.60.1.71139")
    walk.emit_walk(out / "Walk0.lua", 0, {5699: "1000"}, header)
    build(provisional_oog(), {}, out, tmp_path / "report.json", provisional=True)
    assert walk.spf_source("c7a1e42db753") in list(load_data(out).meta.sources.values())
    build(provisional_oog(), {}, out, tmp_path / "report.json", provisional=True, without={"spf"})
    assert not any("Shortest Path" in s for s in load_data(out).meta.sources.values())
    for m in (0, 1, 2991):
        text = (out / f"Walk{m}.lua").read_text(encoding="utf-8")
        assert "without Shortest Path Forever" in text and f"ns.Data.walk[{m}]" not in text


def test_world_points_from_zone_maps():
    census = {"maps": {1415: {"yards": [CONTINENT_BOUNDS[1415][0] - CONTINENT_BOUNDS[1415][1],
                                        CONTINENT_BOUNDS[1415][2] - CONTINENT_BOUNDS[1415][3]]},
                       1414: {"yards": [CONTINENT_BOUNDS[1414][0] - CONTINENT_BOUNDS[1414][1],
                                        CONTINENT_BOUNDS[1414][2] - CONTINENT_BOUNDS[1414][3]]},
                       1429: {"continent": 1415, "rect": [0.4, 0.5, 0.6, 0.7]},
                       2521: {"continent": None, "rect": None}}}
    out = walk.world_points([(1429, 0, 0), (1429, 100, 100), (2521, 50, 50)], census)
    left, right, top, bottom = CONTINENT_BOUNDS[1415]
    assert out[0][0] == pytest.approx((top - 0.6 * (top - bottom), left - 0.4 * (left - right)))
    assert out[0][1] == pytest.approx((top - 0.7 * (top - bottom), left - 0.5 * (left - right)))
    assert len(out[0]) == 2 and 2991 not in out


def test_golden_checks_find_the_way_or_say_why(monkeypatch):
    fm = field()
    paint(fm, spf.WATER, range(30, 34), range(C))
    a, b, far = fm.world(5.5, 5.5), fm.world(25.5, 60.5), fm.world(60.5, 5.5)
    monkeypatch.setattr(walk, "GOLDEN", (("near", 0, a, b, 1.5), ("over water", 0, a, far, 9.0),
                                         ("off the map", 0, a, (0.0, 0.0), 2.0)))
    red = walk.reduce_map(fm, workers=1)
    near, water, off = walk.golden_checks(red)
    assert near["ok"] and 1.0 <= near["ratio"] <= 1.5
    assert not water["ok"] and water["walk"] is None
    assert not off["ok"]
    assert math.isclose(near["straight"], round(math.hypot(b[0] - a[0], b[1] - a[1])))
