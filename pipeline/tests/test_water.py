"""pipeline/water.py: which water cells a walker swims (within SHORE_CELLS of ground)."""
from types import SimpleNamespace

from pipeline import spf, water


def grid(rows):
    """rows of characters (g ground, w water, # blocked), gx down the rows, gy along them."""
    code = {"g": spf.GROUND, "w": spf.WATER, "#": 0}
    val = bytearray(code[c] for row in rows for c in row)
    return SimpleNamespace(GX=len(rows), GY=len(rows[0]), val=val)


def test_water_near_a_shore_is_swum_and_open_water_is_not():
    fm = grid(["gwwwww#", "gwwwww#"])
    out = water.classes(fm, shore=2)
    assert [out[i] for i in range(7)] == [1, 2, 2, 3, 3, 3, 0]
    assert [out[7 + i] for i in range(7)] == [1, 2, 2, 3, 3, 3, 0]


def test_a_river_between_two_banks_is_swum_from_both():
    fm = grid(["gwwwwg"])
    assert list(water.classes(fm, shore=2)) == [1, 2, 2, 2, 2, 1]


def test_blocked_ground_is_no_shore_and_diagonals_count():
    fm = grid(["#ww", "www", "wwg"])
    out = water.classes(fm, shore=1)
    assert list(out) == [0, 3, 3, 3, 2, 2, 3, 2, 1]
