"""The water a walker may swim (`python -m pipeline.water`): data/build/water-<map>.bin.

The walk graph (pipeline/walk.py) has no water: a river is a wall to it, as a cliff is. For the
drawn way that is right (it leads over the bridge). For the detours inside a zone
(tools/make-detours.lua: how much longer the walk between two quest places is than the straight
line) it is not: a river is swum in seconds, a cliff is not climbed. This writes, per continent,
which cells of SPF's fine grid are water near a shore, so that tool lets a walk swim them.

The file (a build artefact, git-ignored; read by tools/make-detours.lua):
  one line "cx0 cy0 GX GY\\n" (the grid's first ADT tile and its size in cells: gx along world x
  north, gy along world y west; cell (gx, gy) is world x (cx0 * 67 + gx + 0.5) * cs, cs = TILE / 67),
  then GX * GY bytes, cell gx * GY + gy: 0 blocked, 1 ground, 2 water within SHORE_CELLS cells of
  ground (swum), 3 other water (open sea, the middle of a wide lake: not swum).
"""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

from pipeline import spf

SHORE_CELLS = 16           # cells of 7.96 yd: a river or lake up to some 250 yd across is swum
MAPS = (0, 1)              # the continents (pipeline/passes.py)


def classes(fm: spf.FineMap, shore: int = SHORE_CELLS) -> bytearray:
    """fm's cell classes with the water split: 2 within `shore` cells (8-neighbour steps) of a ground
    cell, 3 further out."""
    GX, GY = fm.GX, fm.GY
    val = fm.val
    out = bytearray(val)
    depth = {}
    queue = deque()
    for g in range(GX * GY):
        if val[g] == spf.WATER:
            out[g] = 3
        elif val[g] == spf.GROUND:
            gx, gy = divmod(g, GY)
            for d in range(8):
                x, y = gx + spf.DX[d], gy + spf.DY[d]
                if 0 <= x < GX and 0 <= y < GY:
                    n = x * GY + y
                    if val[n] == spf.WATER and n not in depth:
                        depth[n] = 1
                        queue.append(n)
    while queue:
        g = queue.popleft()
        out[g] = 2
        if depth[g] >= shore:
            continue
        gx, gy = divmod(g, GY)
        for d in range(8):
            x, y = gx + spf.DX[d], gy + spf.DY[d]
            if 0 <= x < GX and 0 <= y < GY:
                n = x * GY + y
                if val[n] == spf.WATER and n not in depth:
                    depth[n] = depth[g] + 1
                    queue.append(n)
    return out


def run(root: Path = Path("data/vendor/spf"), out_dir: Path = Path("data/build"), log=print) -> int:
    try:
        pin = spf.load_pin()
        spf.check_pin(root, pin)
        out_dir.mkdir(parents=True, exist_ok=True)
        for m in MAPS:
            fm, _ = spf.read_map(root, m, pin["maps"][str(m)])
            data = classes(fm)
            path = out_dir / f"water-{m}.bin"
            path.write_bytes(f"{fm.cx0} {fm.cy0} {fm.GX} {fm.GY}\n".encode("ascii") + bytes(data))
            log(f"water: map {m}: {data.count(2)} cells swum, {data.count(3)} open water -> {path}")
    except spf.SpfError as e:
        log(f"water: {e}")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(run())
