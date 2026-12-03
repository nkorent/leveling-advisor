"""pipeline/spf.py: Shortest Path Forever's walking maps read as data (formats, gates, the fine grid)."""
import hashlib
import json
import subprocess
from collections import Counter
from pathlib import Path

import pytest

from pipeline import spf

FX = Path(__file__).parent / "fixtures" / "spf"
A = spf.ALPHABET


def syms(*values_widths) -> bytes:
    """Base64-alphabet symbols: (value, width) each, big-endian 6-bit groups."""
    out = []
    for v, w in values_widths:
        out += [A[(v >> (6 * (w - 1 - i))) & 63] for i in range(w)]
    return "".join(out).encode()


# ---------------------------------------------------------------- stream decoders

def test_grid_stream_palette_literal_and_runs():
    # palette: ground with all steps, water with none; cells: ground, 3 more, a literal blocked, water
    s = syms((2, 1), (1 * 256 + 255, 2), (2 * 256, 2), (0, 1), (48 + 2, 1), (47, 1), (0, 2), (1, 1))
    vals, masks = spf.decode_grid(s, 6)
    assert list(vals) == [1, 1, 1, 1, 0, 2]
    assert list(masks) == [255, 255, 255, 255, 0, 0]
    with pytest.raises(spf.SpfError):
        spf.decode_grid(s, 7)


def test_terrain_stream_ground_layers_and_no_ground():
    s = syms((4, 1), (0, 1), (0, 1), (63, 1), (63, 1), (1, 3), (1, 1))
    # cell 4: layer 1; cell 5: no ground; cell 5 + 64 + 1 = 70: layer 2
    assert spf.decode_terrain(s) == {4: 1, 5: False, 70: 2}
    assert spf.decode_terrain(None) == {}


def floor_stream(C=3):
    """A 3 x 3 cluster: a floor on cell 3 (x 1, y 0) stepping +x onto cell 6's base (implicit) and -y
    off the cluster (an explicit landing: layers 0 and 2); the base of cell 0 stepping +x onto the floor
    (implicit: cell 3 has one floor); a drop from cell 2 to cell 5 costing 5 yd; a clearance plane for
    layer 0."""
    s = syms((1, 3), (3, 1), (1, 1), (2048, 2), (0b1001, 2),       # floor 0: cell 3, ground, +x and -y
             (1, 3), (0, 1), (0b1, 2),                             # base-to-floor: cell 0, +x
             (0, 3),                                               # no override stream
             (0b101, 1),                                           # floor 0's -y landing: layers 0 and 2
             (1, 3), (2, 3), (9, 1), (8, 1), (0, 1), (5, 2))       # a drop: node 2, dx 1, dy 0, layer 0
    last = C * C + 1
    plane = bytes([0]) + bytes([1] + [0] * (last - 1)) + bytes(last)   # node 0: +x not dry
    return s + b"~" + plane


def test_floor_stream_implicit_and_explicit_landings_drops_and_clearance():
    fl = spf.Floors(floor_stream(), C=3)
    assert fl.at == [3] and list(fl.fval) == [1] and fl.first == {3: 0} and fl.count == {3: 1}
    assert list(fl.links(9)) == [(1, 0, 0, 0), (0, -1, 0, 0), (0, -1, 2, 0)]     # the floor (node 9)
    assert list(fl.links(0)) == [(1, 0, 1, 0)]                                    # cell 0's base, up
    assert list(fl.links(2)) == [(1, 0, 0, 5)]                                    # the drop
    assert fl.dry_blocked(0, 0, 0) and not fl.dry_blocked(0, 1, 0) and not fl.dry_blocked(1, 0, 0)
    assert not fl.dry_blocked(0, 0, 3)                                            # no plane for layer 3


def test_floor_stream_refuses_a_bad_clearance_stride():
    with pytest.raises(spf.SpfError):
        spf.Floors(floor_stream() + b"\0", C=3)


# ---------------------------------------------------------------- a real cluster

def test_a_cluster_cut_from_spfs_files():
    """Zephras Isle's cluster 14 (pipeline/tests/fixtures/spf, from the pinned commit): the classes,
    floors, drops, ground layers and clearance as decoded, every stream read to its end, and every
    step landing on walkable ground within a drop's reach."""
    header = spf.read_header(FX / "Nav" / "Nav2991.lua")
    assert (header["client"], header["format"], header["floorFormat"], header["cells"]) == \
        ("wowf 1.60.1.71139", 4, 1, 67)
    streams = spf.read_streams(FX, 2991)
    assert {f: list(v) for f, v in streams.items()} == {"grid": [14], "floor": [14], "terrain": [14]}
    vals, masks = spf.decode_grid(streams["grid"][14], 67 * 67)
    assert Counter(vals) == {1: 4058, 0: 240, 2: 191}
    fl = spf.Floors(streams["floor"][14])
    links = [link for n in range(len(fl.index) - 1) for link in fl.links(n)]
    assert (len(fl.at), Counter(fl.fval), len(links)) == (1268, {1: 1239, 2: 29}, 11940)
    assert sum(1 for link in links if link[3] > 0) == 306
    assert sorted(fl.planes) == [0, 1, 2, 3, 4] and max(fl.count.values()) == 4
    assert Counter(spf.decode_terrain(streams["terrain"][14]).values()) == {1: 149, 2: 53, False: 8, 3: 6}
    fm = spf.FineMap(2991, header, streams)
    assert fm.tile_of_cluster(14) == (4, 2)
    steps = wet = 0
    for gc in range(len(fm.val)):
        for s in range(fm.surfaces(gc) + 1):
            for t, length, is_wet in fm.steps(gc * 8 + s):
                assert fm.walkable(t)
                assert fm.val[t // 8] != spf.WATER or t % 8
                ax, ay = divmod(gc, fm.GY)
                bx, by = divmod(t // 8, fm.GY)
                assert max(abs(ax - bx), abs(ay - by)) <= 8 and length >= 0
                steps, wet = steps + 1, wet + is_wet
    assert (steps, wet) == (38851, 14317)


def test_steps_never_touch_water_or_blocked_cells():
    header = {"cells": 67, "nx": 1, "ny": 1, "cx0": 0, "cy0": 0}
    fm = spf.FineMap(0, header, {"grid": {}, "floor": {}, "terrain": {}})
    fm.clusters, fm.floors[0], fm.ground[0] = [0], spf.Floors(None), {}
    for gc in range(67 * 67):
        fm.val[gc], fm.mask[gc] = 1, 255
    fm.val[5 * 67 + 6], fm.val[5 * 67 + 4] = 2, 0          # water east, a wall west of cell (5, 5)
    targets = {t // 8 for t, _, _ in fm.steps((5 * 67 + 5) * 8)}
    assert 5 * 67 + 6 not in targets and 5 * 67 + 4 not in targets and len(targets) == 6
    assert fm.steps((5 * 67 + 6) * 8) == ()                 # nothing leaves water


# ---------------------------------------------------------------- roads and area data

def test_road_cells(tmp_path):
    p = tmp_path / "RoadCells.lua"
    p.write_text('ns.RoadCells = {\n\t[0] = {\n\t\t[3] = "AFAABh",\n\t},\n}\n')
    roads = spf.read_roads(p)
    cells = roads[0][2]
    assert len(cells) == 67 * 67 and list(cells[:7]) == [0, 0, 0, 0, 0, 33, 0]


def test_zone_cells_towns_and_flight_masters(tmp_path):
    (tmp_path / "ZoneCells.lua").write_text(
        'local _, ns = ...\nns.ZoneCells = { [0] = { i0 = -2, j0 = 5, columns = { "1429 3 0 2", "1453 1" } } }\n')
    (tmp_path / "TownAreas.lua").write_text(
        'local ns = select(2, ...)\nns.TownAreas = { [4] = { area = 108, map = 0, i0 = -3, j0 = 2, w = 2, h = 3, '
        'cells = "o" } }\n')
    (tmp_path / "Taxi.lua").write_text(
        'local _, ns = ...\nns.TaxiNodes = { [2] = { map = 0, x = -1.5, y = 2.25, z = 1, name = "Here", '
        'faction = "Alliance" }, [9] = { map = 1, x = 0, y = 0, name = "There" } }\n')
    zc = spf.read_zone_cells(tmp_path / "ZoneCells.lua")
    assert zc == {0: {"i0": -2, "j0": 5, "columns": [[(1429, 3), (0, 2)], [(1453, 1)]]}}
    towns = spf.read_town_areas(tmp_path / "TownAreas.lua")
    assert towns[4]["cells"] == {0, 2} and (towns[4]["w"], towns[4]["h"]) == (2, 3)   # "o" = 40 = 101000
    taxi = spf.read_taxi_nodes(tmp_path / "Taxi.lua")
    assert taxi[2] == {"map": 0, "x": -1.5, "y": 2.25, "name": "Here", "faction": "Alliance"}
    assert taxi[9]["faction"] is None


# ---------------------------------------------------------------- gates

def test_header_gate_refuses_another_format():
    header = spf.read_header(FX / "Nav" / "Nav2991.lua")
    spf.check_header(2991, header, {"format": 4, "client": "wowf 1.60.1.71139"})
    with pytest.raises(spf.SpfError, match="format"):
        spf.check_header(2991, header, {"format": 5})
    with pytest.raises(spf.SpfError, match="client"):
        spf.check_header(2991, header, {"client": "wowf 1.61.0.1"})


def fake_git(commit):
    def run(cmd, **kw):
        return subprocess.CompletedProcess(cmd, 0, stdout=commit + "\n", stderr="")
    return run


def test_pin_gate_checks_the_commit_and_every_hash(tmp_path):
    (tmp_path / "Nav").mkdir()
    (tmp_path / "Nav" / "Nav0.lua").write_text("x")
    (tmp_path / "LICENSE").write_text("gpl")
    pin = {"commit": "abc", "files": {f: hashlib.sha256(t.encode()).hexdigest() for f, t in
                                      (("Nav/Nav0.lua", "x"), ("LICENSE", "gpl"))}}
    assert spf.check_pin(tmp_path, pin, run=fake_git("abc")) == pin["files"]
    with pytest.raises(spf.SpfError, match="is at def"):
        spf.check_pin(tmp_path, pin, run=fake_git("def"))
    (tmp_path / "LICENSE").write_text("changed")
    with pytest.raises(spf.SpfError, match="LICENSE"):
        spf.check_pin(tmp_path, pin, run=fake_git("abc"))
    (tmp_path / "LICENSE").write_text("gpl")
    (tmp_path / "Nav" / "Nav0_1.lua").write_text("new")
    with pytest.raises(spf.SpfError, match="Nav0_1.lua"):
        spf.check_pin(tmp_path, pin, run=fake_git("abc"))
    (tmp_path / "LICENSE").unlink()
    with pytest.raises(spf.SpfError, match="missing"):
        spf.check_pin(tmp_path, pin, run=fake_git("abc"))


def test_fetch_is_sparse_shallow_and_pinned(tmp_path):
    calls = []

    lazy = {}

    def run(cmd, **kw):
        calls.append(cmd[3:])
        lazy[cmd[3]] = (kw.get("env") or {}).get("GIT_NO_LAZY_FETCH") != "1"
        return subprocess.CompletedProcess(cmd, 0, stdout="", stderr="")

    spf.fetch(tmp_path / "spf", "c7a1e42", run=run, log=lambda m: None)
    # only the commands that write the sparse paths may fetch a blob on their own
    assert lazy == {"init": False, "remote": False, "sparse-checkout": True, "fetch": False, "checkout": True}
    assert calls[0] == ["init", "-q"] and calls[1][:2] == ["remote", "add"]
    assert calls[2][:3] == ["sparse-checkout", "set", "--no-cone"] and "/Nav/" in calls[2]
    assert calls[3] == ["fetch", "--depth", "1", "--filter=blob:none", "origin", "c7a1e42"]
    assert calls[4] == ["checkout", "-q", "--detach", "c7a1e42"]


def test_the_pin_file_lists_every_file_read():
    pin = spf.load_pin()
    files = set(pin["files"])
    assert {"Data/RoadCells.lua", "Data/ZoneCells.lua", "Data/TownAreas.lua", "Data/Taxi.lua", "LICENSE",
            "THIRD_PARTY.md", "Nav/Nav0.lua", "Nav/Nav1.lua", "Nav/Nav2991.lua"} <= files
    assert set(pin["maps"]) == {"0", "1", "2991"}
    assert all(m["format"] == 4 and m["floorFormat"] == 1 and m["client"] == "wowf 1.60.1.71139"
               for m in pin["maps"].values())
    assert json.loads(spf.PIN_FILE.read_text())["commit"] == pin["commit"]
