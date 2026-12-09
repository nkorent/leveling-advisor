"""The walk graph (`python -m pipeline walk`): SPF's walking maps reduced to LevelingAdvisor/Data/Walk*.lua.

Shortest Path Forever's 8-yard walk grid (pipeline/spf.py) is far too big to ship (30 MB). We keep
what a 2D way needs, per continent (instance map 0, 1 and 2991), in one encoded string per ADT tile:

* **Blocks** of 4 x 4 cells (about 32 yd); a tile is 17 x 17 blocks (the last one 3 cells wide).
* **Nodes**: one per walkable part of a block: the fine nodes (cells and their floors, never water)
  of one layer class (0 the cell's ground, 1 another floor: a cave, a building, a bridge deck) that
  two-way steps join inside the block, with at least PART_MIN of them; at most PARTS_MAX per block,
  the largest first. A node sits on its part's best cell: the most road (coverage >= ROAD_MIN), else
  the cell nearest the part's centre.
* **Edges** (directed), found on the fine grid inside the node's block widened by REACH blocks.
  SPF's steps are followed as given, so a ledge drop is one-way and no step lands on or leaves water:
  - to a part of its own or a neighbouring block, when the fine walk is at most DETOUR_MAX times the
    straight line;
  - to a part two blocks away that a fine walk reaches without entering a third node's part (a
    stair, a narrow bridge or a ledge path whose blocks hold no node of their own), when the drawn
    way is at least 1 / DETOUR_MAX of that walk.
  An edge is **plain** when the straight line itself is walkable (``sight``: it follows SPF's steps
  over walkable cells only, never squeezing between two blocked corners), else **bent**: the fine
  walk, string-pulled, then Douglas-Peucker at DP_YD, every drawn segment split until it is a
  straight walk or one fine step, with at most BENDS_MAX bend points (else the edge is dropped). So
  no drawn segment crosses water or a blocked cell, and the stored yards never understate the walk by
  more than the detour rule allows.
* **Thinning**: a bent edge goes when two plain edges by a third node replace it at most THIN times
  its cost.
* **Cost factor** per edge: 1.6 off road down to 1.0 on road, by the share of the edge's cells with
  road coverage >= ROAD_MIN, rounded to the classes 1.0, 1.2, 1.4, 1.6.
* **Open** nodes: their block and its 8 neighbours are all plain ground (no floor, no water, all 8
  steps there, two-way and dry), so a straight cut within a block of them stays walkable.
* **Tags** (the owner's 2026-12-03 answer: avoid the other faction's towns and much higher-level
  areas): faction 1 or 2 on that side's ground (a capital; a town round a flight master of only one
  side, SPF's rule; a village of our quest NPCs of one side) and the zone's minimum level (our
  Zones.lua), 0 when unknown or in a capital. See ``AreaTagger`` and ``npc_towns``.
* **Pruning**: only nodes a walker can both reach and leave stay: the map's largest strongly connected
  component, and any other that holds the nearest node of a quest giver, turn-in or objective point of
  our Data (an island's hub). Rooftops, rocks, pits, islets and unzoned plateaus go.

The tile string format (FORMAT 1, decoded by LevelingAdvisor/Engine/WalkGraph.lua; ``decode_tile`` is
the Python reference) is described at ``encode_tile``.
"""
from __future__ import annotations

import heapq
import math
import multiprocessing
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

import lupa

from pipeline import spf
from pipeline.common import write_json_atomic, write_text_atomic
from pipeline.emit import UNPACK_LUA
from pipeline.poi import CONTINENT_BOUNDS, check_bounds, world_to_continent

FORMAT = 1
WALK_SOURCE = "spf"        # build --without spf
BLOCK = 4                  # cells per block side
BLOCKS = 17                # blocks per tile side (16 of 4 cells, the last of 3)
PART_MIN = 3               # fine nodes a part needs to become a node
PARTS_MAX = 7              # nodes per block (an extra edge's target fits one symbol)
DETOUR_MAX = 1.3           # a neighbour edge's fine walk against its straight line
REACH = 2                  # blocks a fine search reaches round the node's block
ROAD_MIN = 32              # road coverage (of 63) that counts as road
OFFROAD = 1.6              # cost factor off road; 1.0 on road
FACTORS = (1.0, 1.2, 1.4, 1.6)
DP_YD = 8.0                # Douglas-Peucker tolerance for bends (cells are 7.96 yd)
THIN = 1.1                 # a bent edge goes when two plain edges by a third node cost at most this more
BENDS_MAX = 3
SNAP_YD = 40.0             # a quest point's nearest node within this keeps the node's component
DROPPED_LISTED = 10        # the largest dropped components walk-report.json lists
SIZE_LIMIT = 3_000_000     # bytes, all Walk*.lua together (the build gate)
TOWN_RADIUS, TOWN_SHARED = 150.0, 400.0     # SPF's hostile-town rule (Journey/Hazards.lua)
NPC_TOWN_YD, NPC_TOWN_MIN = 60.0, 4         # a village of our quest NPCs: 4 of one side within 60 yd
ZONE_SQUARE = 64.0         # SPF ZoneCells squares
TOWN_CHUNK = 100 / 3       # SPF TownAreas chunks
FACTION = {"Alliance": 1, "Horde": 2}
CONTINENT_OF_MAP = {0: 1415, 1: 1414}       # instance map -> census continent uiMap
ZONE_OF_MAP = {2991: 2521}                  # an instance map that is one zone (Zephras Isle)

ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
VALUE = {c: i for i, c in enumerate(ALPHABET)}
# Block offsets: the 8 neighbours (SPF's step order) and the block itself (8) ...
NEAR = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1), (0, 0))
NEAR_INDEX = {o: i for i, o in enumerate(NEAR)}
# ... and the ring of blocks two away.
RING = tuple((dx, dy) for dx in range(-REACH, REACH + 1) for dy in range(-REACH, REACH + 1)
             if max(abs(dx), abs(dy)) == REACH)
RING_INDEX = {o: i for i, o in enumerate(RING)}

ATTRIBUTION = ("-- Derived from Shortest Path Forever's walking maps (Cillian Berragan, GPL-3.0-or-later, commit {commit}),\n"
               "-- baked from the WoW: Forever {client} client's terrain with TrinityCore's tools; reduced by pipeline/walk.py.\n"
               "-- Road coverage: SPF's Data/RoadCells.lua (the client's road textures, with Polestar's reviewed road-texture\n"
               "-- list, Fitz, GPL-3.0-or-later). Zones and towns: SPF's Data/ZoneCells.lua, TownAreas.lua and Taxi.lua.\n"
               "-- Do not edit.")
EMPTY_HEADER = "-- Walk graph: built without Shortest Path Forever's data (build --without spf). Do not edit."


class WalkError(Exception):
    """An input is missing or a gate failed; the CLI prints it and exits 2."""


# ---------------------------------------------------------------- tile keys and positions

def tile_key(tx: int, ty: int) -> int:
    """The key of ADT tile (tx, ty) (world x in [tx T, (tx + 1) T), y likewise) in Data.walk[map]."""
    return (tx + 64) * 128 + (ty + 64)


def tile_of_key(key: int) -> tuple[int, int]:
    return key // 128 - 64, key % 128 - 64


def block_cells(b: int, cells: int = spf.CELLS) -> tuple[int, int, int, int]:
    """Block b's local cell range: lx in [x0, x1), ly in [y0, y1)."""
    bx, by = divmod(b, BLOCKS)
    return bx * BLOCK, min(bx * BLOCK + BLOCK, cells), by * BLOCK, min(by * BLOCK + BLOCK, cells)


def block_offset(tx: int, ty: int, b: int, dbx: int, dby: int) -> tuple[int, int, int]:
    """(tx, ty, b) of the block (dbx, dby) blocks from block b of tile (tx, ty), across tile edges."""
    bx, by = divmod(b, BLOCKS)
    bx, by = bx + dbx, by + dby
    tx, bx = tx + bx // BLOCKS, bx % BLOCKS
    ty, by = ty + by // BLOCKS, by % BLOCKS
    return tx, ty, bx * BLOCKS + by


def node_world(tx: int, ty: int, b: int, cell: int, cs: float = spf.TILE / spf.CELLS) -> tuple[float, float]:
    """World yards (x north, y west) of a node's cell centre."""
    bx, by = divmod(b, BLOCKS)
    cx, cy = divmod(cell, BLOCK)
    return tx * spf.TILE + (bx * BLOCK + cx + 0.5) * cs, ty * spf.TILE + (by * BLOCK + cy + 0.5) * cs


# ---------------------------------------------------------------- symbols

class Writer:
    def __init__(self):
        self.out = []

    def sym(self, v: int) -> None:
        if not 0 <= v < 64:
            raise ValueError(f"symbol out of range: {v}")
        self.out.append(ALPHABET[v])

    def var(self, v: int) -> None:
        """Little-endian 5-bit groups; a symbol >= 32 carries 5 bits and says more follows."""
        if v < 0:
            raise ValueError(f"varint must not be negative: {v}")
        while v >= 32:
            self.sym(32 + v % 32)
            v //= 32
        self.sym(v)

    def pairs(self, values) -> None:
        """2-bit values, three to a symbol."""
        for i in range(0, len(values), 3):
            self.sym(sum(v << (2 * j) for j, v in enumerate(values[i:i + 3])))

    def text(self) -> str:
        return "".join(self.out)


class Reader:
    def __init__(self, s: str):
        self.s, self.pos = s, 0

    def sym(self) -> int:
        v = VALUE[self.s[self.pos]]
        self.pos += 1
        return v

    def var(self) -> int:
        v, shift = 0, 1
        while True:
            c = self.sym()
            if c < 32:
                return v + c * shift
            v += (c - 32) * shift
            shift *= 32

    def pairs(self, n: int) -> list[int]:
        out = []
        while len(out) < n:
            v = self.sym()
            out.extend((v >> (2 * j)) & 3 for j in range(3))
        return out[:n]


# ---------------------------------------------------------------- the tile format

def edge_order(e: dict) -> tuple:
    """The encoded order of a node's edges: part 0 of the 8 neighbours by direction (the mask), then
    the rest by their code."""
    off = (e["dbx"], e["dby"])
    if off in NEAR_INDEX and NEAR_INDEX[off] < 8 and e["part"] == 0:
        return 0, NEAR_INDEX[off], 0
    if off in NEAR_INDEX:
        return 1, e["part"] * 9 + NEAR_INDEX[off], 0
    return 2, RING_INDEX[off] * PARTS_MAX + e["part"], 0


def encode_tile(nodes: list[dict], palette: list[tuple[int, int]]) -> str:
    """One tile's string. nodes: in ascending (block, part) order, each
    {b, part, cell (cx * 4 + cy), layer (0/1), open (bool), area (palette index),
     edges: [{dbx, dby (the target's block offset, -2..2), part, factor (class 0-3),
              bends: [(dx, dy) cells from the node's cell]}] in edge_order}.

    Layout: sym(FORMAT); var(palette size), then var(faction), var(level) per entry; var(non-empty
    blocks); per such block var(skip * 8 + count - 1), skip = the empty blocks since the last one; per
    node:
      sym  cell + 16 * layer + 32 * open
      2 sym (low 6 bits first): bits 0-7 an edge to part 0 of neighbour 0-7 (NEAR) | 256 more edges |
            512 road classes | 1024 bends | 2048 an area index follows (else the previous node's)
      [var area]
      [var n, then n targets: sym(part * 9 + NEAR index) for a neighbour or the own block, else
       sym(63), var(RING index * PARTS_MAX + part)]
      [the edges' factor classes, 2 bits, 3 per sym; without: all 3 (1.6)]
      [the edges' bend counts 0-3, the same way; then each bend: sym(dx + 32), sym(dy + 32)]
    Varints are little-endian 5-bit groups; a symbol >= 32 says more follows."""
    w = Writer()
    w.sym(FORMAT)
    w.var(len(palette))
    if any(not (0 <= f <= 3 and 0 <= lv <= 127) for f, lv in palette):
        raise ValueError("a tag's faction must be 0-3 and its level 0-127")
    for faction, level in palette:
        w.var(faction)
        w.var(level)
    by_block = defaultdict(list)
    for n in nodes:
        by_block[n["b"]].append(n)
    w.var(len(by_block))
    prev, area = -1, 0
    for b in sorted(by_block):
        group = by_block[b]
        if [n["part"] for n in group] != list(range(len(group))) or len(group) > PARTS_MAX:
            raise ValueError(f"block {b}: parts must be 0..n-1 (n <= {PARTS_MAX})")
        w.var((b - prev - 1) * 8 + len(group) - 1)
        prev = b
        for n in group:
            edges = n["edges"]
            keys = [edge_order(e) for e in edges]
            if keys != sorted(keys) or len(set(keys)) != len(keys):
                raise ValueError("edges must be in edge_order, one per target")
            mask = sum(1 << k[1] for k in keys if k[0] == 0)
            extra = [(k, e) for k, e in zip(keys, edges) if k[0] > 0]
            factors = [e["factor"] for e in edges]
            bends = [len(e["bends"]) for e in edges]
            if sum(bends) > 63:
                raise ValueError("a node holds at most 63 bends (the decoder's bend indexes)")
            road, bent, new_area = any(f != 3 for f in factors), any(bends), n["area"] != area
            w.sym(n["cell"] + 16 * n["layer"] + 32 * bool(n["open"]))
            flags = mask | 256 * bool(extra) | 512 * road | 1024 * bent | 2048 * new_area
            w.sym(flags % 64)
            w.sym(flags // 64)
            if new_area:
                w.var(n["area"])
                area = n["area"]
            if extra:
                w.var(len(extra))
                for (kind, code, _), _e in extra:
                    if kind == 1:
                        w.sym(code)
                    else:
                        w.sym(63)
                        w.var(code)
            if road:
                w.pairs(factors)
            if bent:
                w.pairs(bends)
                for e in edges:
                    for dx, dy in e["bends"]:
                        w.sym(dx + 32)
                        w.sym(dy + 32)
    return w.text()


def decode_tile(s: str) -> tuple[list[tuple[int, int]], list[dict]]:
    """The Python reference decoder: (palette, nodes in encode_tile's shape)."""
    r = Reader(s)
    if r.sym() != FORMAT:
        raise ValueError("unknown tile format")
    palette = [(r.var(), r.var()) for _ in range(r.var())]
    nodes, b, area = [], -1, 0
    for _ in range(r.var()):
        v = r.var()
        b += v // 8 + 1
        for part in range(v % 8 + 1):
            c = r.sym()
            flags = r.sym() + 64 * r.sym()
            if flags & 2048:
                area = r.var()
            edges = [{"dbx": NEAR[d][0], "dby": NEAR[d][1], "part": 0} for d in range(8) if flags >> d & 1]
            if flags & 256:
                for _ in range(r.var()):
                    t = r.sym()
                    if t < 63:
                        off, p = NEAR[t % 9], t // 9
                    else:
                        t = r.var()
                        off, p = RING[t // PARTS_MAX], t % PARTS_MAX
                    edges.append({"dbx": off[0], "dby": off[1], "part": p})
            factors = r.pairs(len(edges)) if flags & 512 else [3] * len(edges)
            counts = r.pairs(len(edges)) if flags & 1024 else [0] * len(edges)
            for e, f, n in zip(edges, factors, counts):
                e["factor"] = f
                e["bends"] = [(r.sym() - 32, r.sym() - 32) for _ in range(n)]
            nodes.append({"b": b, "part": part, "cell": c % 16, "layer": c // 16 % 2, "open": c >= 32,
                          "area": area, "edges": edges})
    if r.pos != len(s):
        raise ValueError("trailing symbols in a tile")
    return palette, nodes


# ---------------------------------------------------------------- fine-grid geometry

def line_cells(x0: int, y0: int, x1: int, y1: int) -> list[tuple[int, int]]:
    """The cells a straight line between two cell centres crosses, each a step of one cell
    (diagonal where the line passes a corner exactly)."""
    dx, dy = x1 - x0, y1 - y0
    sx, sy = (1 if dx > 0 else -1), (1 if dy > 0 else -1)
    nx, ny = abs(dx), abs(dy)
    out, ix, iy, x, y = [(x0, y0)], 0, 0, x0, y0
    while ix < nx or iy < ny:
        decision = (1 + 2 * ix) * ny - (1 + 2 * iy) * nx
        if decision == 0:
            x, y, ix, iy = x + sx, y + sy, ix + 1, iy + 1
        elif decision < 0:
            x, ix = x + sx, ix + 1
        else:
            y, iy = y + sy, iy + 1
        out.append((x, y))
    return out


def any_walkable(fm: spf.FineMap, gx: int, gy: int) -> bool:
    if not (0 <= gx < fm.GX and 0 <= gy < fm.GY):
        return False
    gc = gx * fm.GY + gy
    return any(fm.walkable(gc * 8 + s) for s in range(fm.surfaces(gc) + 1))


def sight(fm: spf.FineMap, a: int, b: int) -> list[int] | None:
    """The straight walk between fine nodes a and b, following each surface a step lands on: the
    crossed cells' global numbers, or None when it is not walkable. It never crosses a water or a
    blocked cell, and a diagonal step also needs one of its two corner cells walkable (it never
    squeezes between two blocked corners). A wet step (SPF: its straight segment touches water
    narrower than a cell, a stream) is a walkable step, as in SPF's own search."""
    GY = fm.GY
    ax, ay = divmod(a // 8, GY)
    bx, by = divmod(b // 8, GY)
    cells = line_cells(ax, ay, bx, by)
    current = {a}
    for (px, py), (qx, qy) in zip(cells, cells[1:]):
        if px != qx and py != qy and not (any_walkable(fm, qx, py) or any_walkable(fm, px, qy)):
            return None
        target = qx * GY + qy
        current = {t for key in current for t, _, _ in fm.steps(key) if t // 8 == target}
        if not current:
            return None
    return [x * GY + y for x, y in cells] if b in current else None


def search(fm: spf.FineMap, a: int, box: tuple[int, int, int, int], limit: float = math.inf,
           owner: dict | None = None, own=None):
    """Dijkstra over fine nodes from a, inside box (gx0, gx1, gy0, gy1, half-open), up to limit cells:
    (dist, prev) by fine key. With owner ({fine key: part}), a walk that enters a part other than own
    stays inside that part."""
    GY = fm.GY
    gx0, gx1, gy0, gy1 = box
    dist, prev, heap = {a: 0.0}, {a: None}, [(0.0, a)]
    while heap:
        d, key = heapq.heappop(heap)
        if d > dist[key]:
            continue
        if d > limit:
            break
        inside = owner.get(key) if owner is not None else None
        if inside == own:
            inside = None
        for t, length, _ in fm.steps(key):
            tx, ty = divmod(t // 8, GY)
            if not (gx0 <= tx < gx1 and gy0 <= ty < gy1):
                continue
            if inside is not None and owner.get(t) != inside:
                continue
            nd = d + length
            if nd < dist.get(t, math.inf):
                dist[t], prev[t] = nd, key
                heapq.heappush(heap, (nd, t))
    return dist, prev


def path_to(prev: dict, b: int) -> list[int]:
    out = []
    while b is not None:
        out.append(b)
        b = prev[b]
    return out[::-1]


def pull(fm: spf.FineMap, path: list[int]) -> list[int]:
    """String-pulling: from each kept point, the farthest later point of the walk in straight sight.
    Returns the kept points' indexes in path: each kept segment is in sight, or one fine step."""
    out, i = [0], 0
    while i < len(path) - 1:
        j = len(path) - 1
        while j > i + 1 and sight(fm, path[i], path[j]) is None:
            j -= 1
        out.append(j)
        i = j
    return out


def douglas_peucker(points: list[tuple[float, float]], tol: float, ok=None) -> list[int]:
    """Indexes of the points kept (always the first and the last). A segment stays only when no point
    between its ends is farther than tol from it and ok(i, j) holds (when given)."""
    keep = {0, len(points) - 1}
    stack = [(0, len(points) - 1)]
    while stack:
        i, j = stack.pop()
        if j <= i + 1:
            continue
        (ax, ay), (bx, by) = points[i], points[j]
        length = math.hypot(bx - ax, by - ay)
        best, at = -1.0, None
        for k in range(i + 1, j):
            px, py = points[k]
            if length == 0:
                dd = math.hypot(px - ax, py - ay)
            else:
                dd = abs((bx - ax) * (ay - py) - (ax - px) * (by - ay)) / length
            if dd > best:
                best, at = dd, k
        if best > tol or (ok is not None and not ok(i, j)):
            keep.add(at)
            stack += [(i, at), (at, j)]
    return sorted(keep)


def bends_of(fm: spf.FineMap, path: list[int], stats: Counter) -> list[int] | None:
    """The interior points (fine keys) of a bent edge, or None when it would need more than BENDS_MAX.

    The walk is string-pulled, then simplified by Douglas-Peucker at DP_YD; a segment is also split
    while it is not walkable straight (sight) and is more than one fine step, so every drawn segment
    is a straight walk or a single step of the walk (a ledge drop, a narrow wet step). The tolerance
    doubles while more than BENDS_MAX bends remain; when the walkable splits alone are more, the edge
    is dropped and the graph goes round by other nodes."""
    at = pull(fm, path)
    pulled = [path[i] for i in at]
    pts = [(x * fm.cs, y * fm.cs) for x, y in (divmod(k // 8, fm.GY) for k in pulled)]
    seen = {}

    def ok(i, j):
        if at[j] - at[i] <= 1:
            return True
        if (i, j) not in seen:
            seen[(i, j)] = sight(fm, pulled[i], pulled[j]) is not None
        return seen[(i, j)]

    tol = DP_YD
    while True:
        kept = douglas_peucker(pts, tol, ok)
        if len(kept) - 2 <= BENDS_MAX:
            return [pulled[i] for i in kept[1:-1]]
        if tol > 1000:
            stats["edges_too_bent"] += 1
            return None
        tol *= 2
        stats["bends_tolerance_raised"] += 1


def walk_length(path: list[int], GY: int) -> float:
    """A fine walk's length in cells (a drop counts its horizontal offset)."""
    cells = [divmod(k // 8, GY) for k in path]
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(cells, cells[1:]))


def factor_class(fm: spf.FineMap, cells: list[int]) -> int:
    road = sum(1 for c in cells if fm.road[c] >= ROAD_MIN)
    factor = OFFROAD - (OFFROAD - 1.0) * road / len(cells)
    return min(range(4), key=lambda i: abs(FACTORS[i] - factor))


# ---------------------------------------------------------------- nodes (parts of blocks)

class Part:
    """A node in the making: its block, layer class, best fine node and open flag."""
    __slots__ = ("k", "b", "cls", "key", "open")

    def __init__(self, k, b, cls, key, open_=False):
        self.k, self.b, self.cls, self.key, self.open = k, b, cls, key, open_


def block_parts(fm: spf.FineMap, k: int, b: int, stats: Counter | None = None) -> list[tuple[int, list[int]]]:
    """The walkable parts of block b of cluster k, largest first (at most PARTS_MAX): (class, sorted
    fine keys) each."""
    C, GY = fm.C, fm.GY
    ox, oy = (k // fm.ny) * C, (k % fm.ny) * C
    x0, x1, y0, y1 = block_cells(b, C)
    cls = {}
    for lx in range(x0, x1):
        for ly in range(y0, y1):
            gc = (ox + lx) * GY + oy + ly
            ground = fm.ground_layer(gc)
            for s in range(fm.surfaces(gc) + 1):
                if fm.walkable(gc * 8 + s):
                    cls[gc * 8 + s] = 0 if s == ground else 1
    parent = {key: key for key in cls}

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for key in cls:
        for t, _, _ in fm.steps(key):
            if t in cls and cls[t] == cls[key] and t > key and any(r == key for r, _, _ in fm.steps(t)):
                parent[find(t)] = find(key)
    groups = defaultdict(list)
    for key in cls:
        groups[find(key)].append(key)
    parts = []
    for keys in sorted(groups.values(), key=lambda g: (-len(g), min(g))):
        if len(keys) < PART_MIN:
            if stats is not None:
                stats["parts_small"] += 1
            continue
        if len(parts) == PARTS_MAX:
            if stats is not None:
                stats["parts_over_max"] += 1
            continue
        parts.append((cls[keys[0]], sorted(keys)))
    return parts


def best_key(fm: spf.FineMap, keys: list[int]) -> int:
    """The part's best fine node: the most road (>= ROAD_MIN), else nearest the part's centre."""
    cells = [divmod(k // 8, fm.GY) for k in keys]
    mx = sum(x for x, _ in cells) / len(cells)
    my = sum(y for _, y in cells) / len(cells)

    def centre(i):
        return (cells[i][0] - mx) ** 2 + (cells[i][1] - my) ** 2, keys[i]

    road = max(fm.road[k // 8] for k in keys)
    pool = [i for i in range(len(keys)) if fm.road[keys[i] // 8] == road] if road >= ROAD_MIN else range(len(keys))
    return keys[min(pool, key=centre)]


def open_block(fm: spf.FineMap, k: int, b: int) -> bool:
    """Every cell of the block is plain ground: no floor, no water, all 8 steps and none of them wet."""
    C, GY = fm.C, fm.GY
    ox, oy = (k // fm.ny) * C, (k % fm.ny) * C
    x0, x1, y0, y1 = block_cells(b, C)
    fl = fm.floors.get(k)
    for lx in range(x0, x1):
        for ly in range(y0, y1):
            gc = (ox + lx) * GY + oy + ly
            if fm.val[gc] != spf.GROUND or fm.mask[gc] != 255 or fm.surfaces(gc):
                return False
            if fl and any(fl.dry_blocked(lx * C + ly, d, 0) for d in range(8)):
                return False
    return True


# ---------------------------------------------------------------- the per-map reduction

class Reduction:
    """The walk graph of one map: parts by (cluster, block), and the edges between them as
    {(k, b, i): [(dbx, dby, k2, b2, i2, factor class, bends), ...]}."""

    def __init__(self, fm: spf.FineMap):
        self.fm = fm
        self.parts: dict[tuple[int, int], list[Part]] = {}
        self.edges: dict[tuple[int, int, int], list[tuple]] = {}
        self.stats = Counter()

    def offset(self, k: int, b: int, dbx: int, dby: int):
        """(k, b) of the block (dbx, dby) from block b of cluster k, or None off the grid."""
        fm = self.fm
        tx, ty = fm.tile_of_cluster(k)
        ntx, nty, nb = block_offset(tx, ty, b, dbx, dby)
        ix, iy = ntx - fm.cx0, nty - fm.cy0
        if not (0 <= ix < fm.nx and 0 <= iy < fm.ny):
            return None
        return ix * fm.ny + iy, nb


_STATE: dict = {}


def _cluster_parts(k: int):
    fm, stats, out = _STATE["fm"], Counter(), {}
    for b in range(BLOCKS * BLOCKS):
        parts = block_parts(fm, k, b, stats)
        if parts:
            out[b] = [(cls, best_key(fm, keys)) for cls, keys in parts]
    opens = {b for b in out if len(out[b]) == 1 and open_block(fm, k, b)}
    fm.clear_cache()
    return k, out, opens, stats


def _cluster_edges(k: int):
    """Edges out of every part of cluster k: {(b, i): edges_from's list}."""
    fm, parts, red = _STATE["fm"], _STATE["parts"], _STATE["red"]
    stats, out, seen, owner = Counter(), {}, set(), {}

    def own_keys(kb):           # the fine nodes of a block's parts, once per block in this task
        if kb not in seen:
            seen.add(kb)
            for j, (_, keys) in enumerate(block_parts(fm, *kb)):
                for key in keys:
                    owner[key] = (kb, j)

    for b in range(BLOCKS * BLOCKS):
        for i, part in enumerate(parts.get((k, b), ())):
            targets = []
            for dbx in range(-REACH, REACH + 1):
                for dby in range(-REACH, REACH + 1):
                    kb = red.offset(k, b, dbx, dby)
                    if kb is None or kb not in parts:
                        continue
                    own_keys(kb)
                    targets += [(dbx, dby, kb, j, p[1]) for j, p in enumerate(parts[kb]) if kb != (k, b) or j != i]
            out[(b, i)] = edges_from(fm, k, b, part[1], ((k, b), i), targets, owner, stats)
    fm.clear_cache()
    return k, out, stats


def edges_from(fm: spf.FineMap, k: int, b: int, a: int, own, targets: list, owner: dict,
               stats: Counter) -> list[tuple]:
    """The edges from the part with best fine node a (own: its (k, b), index) to the target parts
    [(dbx, dby, (k2, b2), index, best key)]: [(dbx, dby, k2, b2, index, factor class, bends as cell
    offsets from a's cell)].

    * A part of the own or a neighbouring block: the straight line when it is walkable (plain), else
      the shortest fine walk when it is at most DETOUR_MAX times the straight line.
    * A part two blocks away: the shortest fine walk that enters no third node's part, when the drawn
      way (its bends) is at least 1 / DETOUR_MAX of the walk, so the stored yards never understate the
      walk by more than the detour rule allows.
    * Either way, every drawn segment is walkable (bends_of), else the edge is dropped."""
    GY = fm.GY
    ax, ay = divmod(a // 8, GY)
    C = fm.C
    ox, oy = (k // fm.ny) * C, (k % fm.ny) * C
    x0, x1, y0, y1 = block_cells(b, C)
    reach = REACH * BLOCK
    box = (max(0, ox + x0 - reach), min(fm.GX, ox + x1 + reach),
           max(0, oy + y0 - reach), min(fm.GY, oy + y1 + reach))
    out, near, far = [], [], []

    def straight(bkey):
        bx, by = divmod(bkey // 8, GY)
        return max(1.0, math.hypot(bx - ax, by - ay))

    def add(t, bends, cells):
        dbx, dby, (k2, b2), j, _ = t
        bends = [(bx - ax, by - ay) for bx, by in (divmod(p // 8, GY) for p in bends)]
        out.append((dbx, dby, k2, b2, j, factor_class(fm, cells), bends))
        stats["edges_bent" if bends else "edges_plain"] += 1

    for t in targets:
        if abs(t[0]) <= 1 and abs(t[1]) <= 1:
            cells = sight(fm, a, t[4])
            if cells is not None:
                add(t, [], cells)
            else:
                near.append(t)
        else:
            far.append(t)
    if near:
        dist, prev = search(fm, a, box, DETOUR_MAX * max(straight(t[4]) for t in near))
        for t in near:
            if dist.get(t[4], math.inf) > DETOUR_MAX * straight(t[4]):
                stats["edges_over_detour" if t[4] in dist else "edges_unreached"] += 1
                continue
            path = path_to(prev, t[4])
            bends = bends_of(fm, path, stats)
            if bends is not None:
                add(t, bends, [p // 8 for p in path])
    if far:
        dist, prev = search(fm, a, box, owner=owner, own=own)
        for t in far:
            if t[4] not in dist:
                stats["edges_unreached"] += 1
                continue
            path = path_to(prev, t[4])
            bends = bends_of(fm, path, stats)
            if bends is None:
                continue
            drawn = walk_length([a, *bends, t[4]], GY)
            if dist[t[4]] > DETOUR_MAX * max(1.0, drawn):
                stats["edges_over_detour"] += 1
                continue
            add(t, bends, [p // 8 for p in path])
            stats["edges_far"] += 1
    return out


def _pool(workers: int):
    return multiprocessing.get_context("fork").Pool(workers) if workers > 1 else None


def _map(pool, fn, items):
    return pool.imap_unordered(fn, items, chunksize=4) if pool else map(fn, items)


def reduce_map(fm: spf.FineMap, workers: int = 1, log=print) -> Reduction:
    """Parts, open flags and edges of every cluster (pruning and tags come after). The work is
    split by cluster over `workers` forked processes (read-only use of fm)."""
    red, opens = Reduction(fm), set()
    _STATE.clear()
    _STATE.update(fm=fm, red=red)
    try:
        pool = _pool(workers)
        try:
            for n, (k, out, op, stats) in enumerate(_map(pool, _cluster_parts, fm.clusters), 1):
                for b, plist in out.items():
                    red.parts[(k, b)] = [Part(k, b, cls, key) for cls, key in plist]
                opens |= {(k, b) for b in op}
                red.stats.update(stats)
                if n % 200 == 0:
                    log(f"  map {fm.map_id}: parts of {n}/{len(fm.clusters)} tiles")
        finally:
            if pool:
                pool.close()
                pool.join()
        for (k, b), plist in red.parts.items():         # open: the block and its 8 neighbours
            plist[0].open = (k, b) in opens and all(red.offset(k, b, *NEAR[d]) in opens for d in range(8))
        _STATE["parts"] = {kb: [(p.cls, p.key) for p in plist] for kb, plist in red.parts.items()}
        pool = _pool(workers)
        try:
            for n, (k, out, stats) in enumerate(_map(pool, _cluster_edges, fm.clusters), 1):
                for (b, i), edges in out.items():
                    red.edges[(k, b, i)] = edges
                red.stats.update(stats)
                if n % 200 == 0:
                    log(f"  map {fm.map_id}: edges of {n}/{len(fm.clusters)} tiles")
        finally:
            if pool:
                pool.close()
                pool.join()
    finally:
        _STATE.clear()
    return red


def thin(red: Reduction) -> int:
    """Drop each bent edge that two plain edges through a third node replace at most THIN times its
    cost (yards x factor): the way goes round by that node, and its bends are not stored. Returns how
    many edges went."""
    fm = red.fm
    cell = {(k, b, i): divmod(p.key // 8, fm.GY) for (k, b), plist in red.parts.items() for i, p in enumerate(plist)}

    def cost(n, e):
        (ax, ay), t = cell[n], cell[e[2:5]]
        pts = [(ax, ay), *((ax + dx, ay + dy) for dx, dy in e[6]), t]
        return sum(math.hypot(q[0] - p[0], q[1] - p[1]) for p, q in zip(pts, pts[1:])) * FACTORS[e[5]]

    plain = {n: {e[2:5]: cost(n, e) for e in elist if not e[6]} for n, elist in red.edges.items()}
    dropped = 0
    for n, elist in red.edges.items():
        mine = plain[n]
        keep = []
        for e in elist:
            if e[6]:
                t, limit = e[2:5], THIN * cost(n, e)
                if any(c != t and t in plain.get(c, ()) and pc + plain[c][t] <= limit for c, pc in mine.items()):
                    dropped += 1
                    continue
            keep.append(e)
        red.edges[n] = keep
    return dropped


# ---------------------------------------------------------------- area tags

class AreaTagger:
    """(faction, level, zone) of a world point, the way SPF's Journey/Hazards.lua sees areas:

    * zone: SPF's ZoneCells (the client's C_Map answer per 64-yard square); a map in ZONE_OF_MAP is
      that one zone;
    * level: that zone's minLevel in our Zones.lua, 0 when the zone is unknown, has none, or is a
      capital;
    * faction: a capital's side (our Zones.lua kind "city"), else the side of a town whose ground the
      point is on, 0 elsewhere. Towns come from two sources:
      - SPF's rule: a flight master of one side with none of the other side within TOWN_SHARED yd;
        its ground is the client's town area (SPF's TownAreas), else a TOWN_RADIUS circle;
      - our Data (npc_towns): a cluster of quest NPCs of one side with none of the other side near,
        a village without a flight master (Goldshire, Razor Hill); its ground a TOWN_RADIUS circle.
      A point on the ground of towns of both sides is 0."""

    def __init__(self, zone_cells: dict, towns: dict, taxi: dict, zones: dict, npc_towns=()):
        self.zones = zones
        self.columns = {}
        for m, g in zone_cells.items():
            cols = []
            for runs in g["columns"]:
                at, ends = g["j0"], []
                for zone, count in runs:
                    at += count
                    ends.append((at, zone))
                cols.append(ends)
            self.columns[m] = (g["i0"], g["j0"], cols)
        self.towns = defaultdict(list)          # map -> [(side, area | None, x, y, flight master)]
        self.shared = []
        for i, t in sorted(taxi.items()):
            side = FACTION.get(t["faction"])
            if side is None:
                continue
            if any(o["map"] == t["map"] and FACTION.get(o["faction"]) not in (None, side)
                   and math.hypot(o["x"] - t["x"], o["y"] - t["y"]) <= TOWN_SHARED for o in taxi.values()):
                self.shared.append(i)
                continue
            if (zones.get(self.zone_at(t["map"], t["x"], t["y"])) or {}).get("kind") == "city":
                continue
            self.towns[t["map"]].append((side, towns.get(i), t["x"], t["y"], i))
        self.npc_towns = []
        for town in npc_towns:
            if (zones.get(self.zone_at(town["map"], town["x"], town["y"])) or {}).get("kind") != "city":
                self.towns[town["map"]].append((town["side"], None, town["x"], town["y"], None))
                self.npc_towns.append(town)
        self.unknown = Counter()

    def zone_at(self, m: int, x: float, y: float):
        if m in ZONE_OF_MAP:
            return ZONE_OF_MAP[m]
        col = self.columns.get(m)
        if not col:
            return None
        i0, j0, cols = col
        i, j = math.floor(x / ZONE_SQUARE) - i0, math.floor(y / ZONE_SQUARE)
        if not (0 <= i < len(cols)) or j < j0:
            return None
        for end, zone in cols[i]:
            if j < end:
                return zone or None
        return None

    def town_side(self, m: int, x: float, y: float) -> int:
        sides = set()
        for side, area, tx, ty, _ in self.towns.get(m, ()):
            if area is None or area["map"] != m:
                if math.hypot(x - tx, y - ty) <= TOWN_RADIUS:
                    sides.add(side)
                continue
            i, j = math.floor(x / TOWN_CHUNK) - area["i0"], math.floor(y / TOWN_CHUNK) - area["j0"]
            if 0 <= i < area["w"] and 0 <= j < area["h"] and i * area["h"] + j in area["cells"]:
                sides.add(side)
        return sides.pop() if len(sides) == 1 else 0

    def tag(self, m: int, x: float, y: float) -> tuple[int, int, int | None]:
        zone = self.zone_at(m, x, y)
        z = self.zones.get(zone)
        if z is None:
            self.unknown[zone] += 1
            return self.town_side(m, x, y), 0, zone
        if z.get("kind") == "city":
            return (z.get("faction") if z.get("faction") in (1, 2) else 0), 0, zone
        return self.town_side(m, x, y), int(z.get("minLevel") or 0), zone


# ---------------------------------------------------------------- our Data: zones and quest points

_DATA_LUA = """
function(src, name)
  local ns = {}
  local f, err = load(src, "=" .. name, "t", {})
  if not f then error(err, 0) end
  f(nil, ns)
  return UNPACK(ns.Data)
end
"""


def _data_file(path: Path):
    lua = lupa.LuaRuntime(register_eval=False, register_builtins=False)
    try:
        lua.globals().UNPACK = lua.eval(UNPACK_LUA)     # packed quests (emit.pack_quest) read as records
        return lua.eval(_DATA_LUA)(Path(path).read_text(encoding="utf-8"), Path(path).name)
    except lupa.LuaError as e:
        raise WalkError(f"cannot read {path}: {e}") from e


def _plain(v):
    if lupa.lua_type(v) == "table":
        keys = list(v.keys())
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [_plain(v[i]) for i in range(1, len(keys) + 1)]
        return {(k.decode() if isinstance(k, bytes) else k): _plain(v[k]) for k in keys}
    return v.decode() if isinstance(v, bytes) else v


def load_zones(path: Path) -> dict[int, dict]:
    """Our Data/Zones.lua -> {uiMap: {faction, minLevel, kind}}."""
    data = _data_file(path)
    zones = data.zones if data is not None else None
    if lupa.lua_type(zones) != "table":
        raise WalkError(f"{path} does not set ns.Data.zones")
    return {int(m): {"faction": zones[m].faction, "minLevel": zones[m].minLevel, "kind": _plain(zones[m].kind)}
            for m in zones.keys()}


def load_quest_points(data_dir: Path) -> list[tuple[int, float, float]]:
    """(uiMap, x, y) of every NPC spawn, quest giver, turn-in and objective point in our Data
    (Contract A: NPC field 4; quest fields 11 and 12 {kind, id, map, x, y}, 13 {{map, x, y, i}})."""
    out = []
    npcs = _data_file(Path(data_dir) / "NPCs.lua")
    for n in (npcs.npcs.values() if npcs is not None and npcs.npcs is not None else ()):
        for s in (n[4].values() if n[4] is not None else ()):
            out.append((int(s[1]), float(s[2]), float(s[3])))
    quests = _data_file(Path(data_dir) / "Quests.lua")
    for q in (quests.quests.values() if quests is not None and quests.quests is not None else ()):
        for field in (11, 12):
            p = q[field]
            if p is not None and p[3] is not None and p[4] is not None:
                out.append((int(p[3]), float(p[4]), float(p[5])))
        for p in (q[13].values() if q[13] is not None else ()):
            out.append((int(p[1]), float(p[2]), float(p[3])))
    return out


def zone_to_world(census: dict):
    """A function (uiMap, x, y 0-100) -> (instance map, world x, world y), or None for a zone without a
    census rect on a continent (Zephras Isle), through the census zone rects and the classic continent
    bounds (pipeline/poi.py, gated against the census)."""
    check_bounds(census)
    maps = census["maps"]
    map_of = {c: m for m, c in CONTINENT_OF_MAP.items()}

    def convert(zone, x, y):
        z = maps.get(zone) or {}
        rect, continent = z.get("rect"), z.get("continent")
        if not rect or continent not in map_of or rect[1] == rect[0]:
            return None
        left, right, top, bottom = CONTINENT_BOUNDS[continent]
        mx = rect[0] + x / 100 * (rect[1] - rect[0])
        my = rect[2] + y / 100 * (rect[3] - rect[2])
        return map_of[continent], top - my * (top - bottom), left - mx * (left - right)
    return convert


def world_to_zone(census: dict):
    """zone_to_world's inverse: a function (uiMap, instance map, world x, world y) -> (x, y) on the zone's
    map (0-100, not clamped), or None for a zone without a census rect on that map's continent."""
    check_bounds(census)
    maps = census["maps"]

    def convert(zone, inst, wx, wy):
        z = maps.get(zone) or {}
        rect, continent = z.get("rect"), z.get("continent")
        if not rect or rect[1] == rect[0] or rect[3] == rect[2] or CONTINENT_OF_MAP.get(inst) != continent:
            return None
        mx, my = world_to_continent(continent, wx, wy)
        return (mx - rect[0]) / (rect[1] - rect[0]) * 100, (my - rect[2]) / (rect[3] - rect[2]) * 100
    return convert


def world_points(points, census: dict) -> dict[int, list[tuple[float, float]]]:
    """Zone points -> {instance map: [(world x, world y)]} (zone_to_world; zones without a rect are
    left out)."""
    convert = zone_to_world(census)
    out = defaultdict(list)
    for zone, x, y in points:
        w = convert(zone, x, y)
        if w:
            out[w[0]].append(w[1:])
    return out


def load_npc_sides(data_dir: Path) -> list[tuple[int, int, int, float, float]]:
    """(npc, side 1 or 2, uiMap, x, y) for every spawn of a one-side NPC in our Data/NPCs.lua."""
    out = []
    npcs = _data_file(Path(data_dir) / "NPCs.lua")
    if npcs is None or npcs.npcs is None:
        return out
    for i in npcs.npcs.keys():
        n = npcs.npcs[i]
        if n[2] in (1, 2) and n[4] is not None:
            out += [(int(i), int(n[2]), int(p[1]), float(p[2]), float(p[3])) for p in n[4].values()]
    return out


def npc_towns(spawns: list[tuple[int, int, int, float, float]]) -> list[dict]:
    """Villages from our quest NPCs: spawns (npc, side, map, world x, world y). A spawn is a town's core
    when at least NPC_TOWN_MIN distinct NPCs of its side stand within NPC_TOWN_YD of it and no NPC of
    the other side within TOWN_RADIUS; cores within NPC_TOWN_YD of each other make one town, centred
    on their mean, which no other-side NPC may stand within TOWN_RADIUS of either. Returns
    [{map, side, x, y, npcs}]."""
    cell = NPC_TOWN_YD
    grid = defaultdict(list)
    for s in spawns:
        grid[(s[2], math.floor(s[3] / cell), math.floor(s[4] / cell))].append(s)

    def near(m, x, y, r):
        k = math.ceil(r / cell)
        cx, cy = math.floor(x / cell), math.floor(y / cell)
        for i in range(-k, k + 1):
            for j in range(-k, k + 1):
                for s in grid.get((m, cx + i, cy + j), ()):
                    if math.hypot(s[3] - x, s[4] - y) <= r:
                        yield s

    cores = []
    for s in spawns:
        npc, side, m, x, y = s
        same = {o[0] for o in near(m, x, y, NPC_TOWN_YD) if o[1] == side}
        if len(same) >= NPC_TOWN_MIN and not any(o[1] != side for o in near(m, x, y, TOWN_RADIUS)):
            cores.append((s, same))
    parent = list(range(len(cores)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for i, (a, _) in enumerate(cores):
        for j in range(i):
            b = cores[j][0]
            if a[1] == b[1] and a[2] == b[2] and math.hypot(a[3] - b[3], a[4] - b[4]) <= NPC_TOWN_YD:
                parent[find(i)] = find(j)
    groups = defaultdict(list)
    for i in range(len(cores)):
        groups[find(i)].append(cores[i])
    towns = []
    for members in groups.values():
        side, m = members[0][0][1], members[0][0][2]
        x = sum(c[0][3] for c in members) / len(members)
        y = sum(c[0][4] for c in members) / len(members)
        if any(o[1] != side for o in near(m, x, y, TOWN_RADIUS)):
            continue
        towns.append({"map": m, "side": side, "x": round(x, 1), "y": round(y, 1),
                      "npcs": len(set().union(*(c[1] for c in members)))})
    return sorted(towns, key=lambda t: (t["map"], t["x"], t["y"]))


# ---------------------------------------------------------------- pruning, tiles, files

def node_xy(fm: spf.FineMap, key: int) -> tuple[float, float]:
    gx, gy = divmod(key // 8, fm.GY)
    return fm.world(gx + 0.5, gy + 0.5)


def strong_components(nodes: list, adj: dict) -> dict:
    """{node: its strongly connected component's id} (iterative Kosaraju)."""
    order, seen = [], set()
    for start in nodes:
        if start in seen:
            continue
        seen.add(start)
        stack = [(start, iter(adj[start]))]
        while stack:
            n, it = stack[-1]
            t = next(it, None)
            if t is None:
                order.append(n)
                stack.pop()
            elif t not in seen:
                seen.add(t)
                stack.append((t, iter(adj[t])))
    radj = defaultdict(list)
    for n in nodes:
        for t in adj[n]:
            radj[t].append(n)
    comp = {}
    for start in reversed(order):
        if start in comp:
            continue
        comp[start] = start
        stack = [start]
        while stack:
            n = stack.pop()
            for t in radj[n]:
                if t not in comp:
                    comp[t] = start
                    stack.append(t)
    return comp


def prune(red: Reduction, points: list[tuple[float, float]], zone_of=None) -> dict:
    """Keep the nodes a walker can both reach and leave: the largest strongly connected component of
    the map, and every other component that holds the nearest node (within SNAP_YD) of a quest point
    of our Data (an island's quest hub). Rooftops and rocks one can only drop off, pits one can only
    drop into, islets and unzoned plateaus go. Renumber the parts left; return the report entry, with
    the DROPPED_LISTED largest dropped components (size, centre and zones by zone_of(x, y)) for a
    human to look over."""
    ids = [(k, b, i) for (k, b), plist in red.parts.items() for i in range(len(plist))]
    adj = {n: [e[2:5] for e in red.edges.get(n, ())] for n in ids}
    comp = strong_components(ids, adj)
    sizes = Counter(comp.values())
    main = sizes.most_common(1)[0][0] if sizes else None
    grid = defaultdict(list)
    for n in ids:
        x, y = node_xy(red.fm, red.parts[n[:2]][n[2]].key)
        grid[(math.floor(x / SNAP_YD), math.floor(y / SNAP_YD))].append((x, y, n))
    protected = set()
    for x, y in points:
        cx, cy = math.floor(x / SNAP_YD), math.floor(y / SNAP_YD)
        near = [(math.hypot(nx - x, ny - y), n) for i in (-1, 0, 1) for j in (-1, 0, 1)
                for nx, ny, n in grid.get((cx + i, cy + j), ())]
        d, n = min(near, default=(math.inf, None))
        if d <= SNAP_YD and comp[n] != main:
            protected.add(comp[n])
    keep = {main} | protected
    dropped = {n for n in ids if comp[n] not in keep}
    largest = []
    for c, size in sizes.most_common():
        if len(largest) == DROPPED_LISTED:
            break
        if c in keep:
            continue
        where = [node_xy(red.fm, red.parts[n[:2]][n[2]].key) for n in ids if comp[n] == c]
        zones = Counter(zone_of(x, y) for x, y in where) if zone_of else Counter()
        largest.append({"nodes": size, "x": round(sum(p[0] for p in where) / size),
                        "y": round(sum(p[1] for p in where) / size),
                        "zones": {str(z): k for z, k in zones.most_common(3)}})
    renumber = {}
    for (k, b), plist in list(red.parts.items()):
        kept = [(i, p) for i, p in enumerate(plist) if (k, b, i) not in dropped]
        for new, (old, _) in enumerate(kept):
            renumber[(k, b, old)] = new
        if kept:
            red.parts[(k, b)] = [p for _, p in kept]
        else:
            del red.parts[(k, b)]
    red.edges = {(k, b, renumber[(k, b, i)]): [(*e[:4], renumber[e[2:5]], *e[5:]) for e in elist
                                               if e[2:5] not in dropped]
                 for (k, b, i), elist in red.edges.items() if (k, b, i) not in dropped}
    return {"components": len(sizes), "main_component": sizes.get(main, 0),
            "components_kept_for_quest_points": len(protected),
            "nodes_kept_for_quest_points": sum(sizes[c] for c in protected),
            "components_dropped": len(sizes) - len(keep), "nodes_dropped": len(dropped),
            "largest_dropped": largest}


def tiles_of(red: Reduction, tagger: AreaTagger) -> tuple[dict[int, str], dict]:
    """{tile key: string} for the map, and its counts."""
    fm = red.fm
    per_tile, counts, factions = defaultdict(list), Counter(), Counter()
    for (k, b), plist in sorted(red.parts.items()):
        tx, ty = fm.tile_of_cluster(k)
        ox, oy = (k // fm.ny) * fm.C, (k % fm.ny) * fm.C
        x0, _, y0, _ = block_cells(b, fm.C)
        for i, p in enumerate(plist):
            gx, gy = divmod(p.key // 8, fm.GY)
            cell = (gx - ox - x0) * BLOCK + (gy - oy - y0)
            faction, level, _ = tagger.tag(fm.map_id, *node_world(tx, ty, b, cell, fm.cs))
            factions[faction] += 1
            edges = sorted(({"dbx": e[0], "dby": e[1], "part": e[4], "factor": e[5], "bends": e[6]}
                            for e in red.edges.get((k, b, i), ())), key=edge_order)
            for e in edges:
                counts["edges"] += 1
                counts["edges_bent"] += bool(e["bends"])
                counts["bends"] += len(e["bends"])
                counts["edges_far"] += max(abs(e["dbx"]), abs(e["dby"])) == REACH
                counts["edges_road"] += e["factor"] < 3
            per_tile[tile_key(tx, ty)].append({"b": b, "part": i, "cell": cell, "layer": p.cls, "open": p.open,
                                               "tag": (faction, level), "edges": edges})
            counts["nodes"] += 1
            counts["open"] += p.open
            counts["floor_nodes"] += p.cls
    tiles = {}
    for key, nodes in sorted(per_tile.items()):
        palette = sorted({n["tag"] for n in nodes})
        index = {t: i for i, t in enumerate(palette)}
        for n in nodes:
            n["area"] = index[n.pop("tag")]
        tiles[key] = encode_tile(nodes, palette)
    counts["tiles"] = len(tiles)
    counts["faction_alliance"], counts["faction_horde"] = factions[1], factions[2]
    return tiles, dict(counts)


def walk_text(map_id: int, tiles: dict[int, str], header: str, counts: dict | None = None) -> str:
    """Data/Walk<map>.lua: the attribution header, then ns.Data.walk[map] = { [tile key] = "...", ... }."""
    lines = [header,
             f"-- Map {map_id} ({spf.MAPS.get(map_id, '?')}). Format {FORMAT}: one string per ADT tile of "
             f"{spf.TILE:.2f} yd, keyed (tx + 64) * 128 + (ty + 64),",
             "-- tx = floor(x / tile), ty = floor(y / tile) (UnitPosition's frame: x north, y west); blocks of "
             f"{BLOCK} x {BLOCK} cells of {spf.TILE / spf.CELLS:.2f} yd.",
             "-- Decoded by Engine/WalkGraph.lua; the format is described in pipeline/walk.py (encode_tile)."]
    if counts:
        lines.append(f"-- {counts.get('tiles', 0)} tiles, {counts.get('nodes', 0)} nodes, "
                     f"{counts.get('edges', 0)} edges ({counts.get('edges_bent', 0)} bent).")
    lines += ["local _, ns = ...", "ns.Data = ns.Data or {}", "ns.Data.walk = ns.Data.walk or {}"]
    if tiles:
        lines.append(f"ns.Data.walk[{map_id}] = {{")
        lines += [f'  [{key}] = "{s}",' for key, s in sorted(tiles.items())]
        lines.append("}")
    return "\n".join(lines) + "\n"


def emit_walk(path: Path, map_id: int, tiles: dict[int, str], header: str, counts: dict | None = None) -> int:
    text = walk_text(map_id, tiles, header, counts)
    write_text_atomic(Path(path), text)
    return len(text.encode("utf-8"))


def empty_writers() -> dict:
    """_write_data writers for Walk*.lua without SPF data (build --without spf): no tiles, no dots."""
    return {f"Walk{m}": (lambda p, m=m: emit_walk(p, m, {}, EMPTY_HEADER)) for m in spf.MAPS}


def spf_source(commit: str) -> str:
    """The Meta source line: SPF at its pin, and the upstream sources SPF credits for its walking maps."""
    return (f"Shortest Path Forever {commit[:7]} walking maps (Cillian Berragan, GPL-3.0-or-later; from the client's "
            "terrain with TrinityCore's tools, GPL-2.0-or-later; road textures reviewed by Polestar's Fitz, "
            "GPL-3.0-or-later)")


def shipped_source(out_dir: Path) -> str | None:
    """The Meta source line for the Walk*.lua files in out_dir, when they hold SPF-derived data."""
    for m in spf.MAPS:
        p = Path(out_dir) / f"Walk{m}.lua"
        if p.is_file():
            head = p.read_text(encoding="utf-8")[:400]
            if head.startswith("-- Derived from Shortest Path Forever"):
                return spf_source(head.split("commit ", 1)[1].split(")", 1)[0])
    return None


def update_meta_sources(meta_path: Path, source: str | None) -> None:
    """Keep Data/Meta.lua's sources in step with the walk data: drop any SPF line, add `source`. Only
    the sources list's text changes (Meta.lua is otherwise build's)."""
    from pipeline.emit import lua_literal
    path = Path(meta_path)
    if not path.is_file():
        return
    data = _data_file(path)
    if data is None or lupa.lua_type(data.meta) != "table":
        return
    sources = [s for s in _plain(data.meta).get("sources") or [] if not s.startswith("Shortest Path Forever")]
    if source:
        sources.append(source)
    text = path.read_text(encoding="utf-8")
    new, n = re.subn(r'sources = \{(?:"(?:[^"\\]|\\.)*"(?:, )?)*\}', lambda _: "sources = " + lua_literal(sources),
                     text, count=1)
    if n != 1:
        raise WalkError(f"{path}: no sources list to update")
    write_text_atomic(path, new)


# ---------------------------------------------------------------- golden checks

GOLDEN = (
    # name, map, from (x, y), to (x, y), the longest way accepted as a multiple of the straight line
    ("Goldshire to Sentinel Hill (the Elwynn-Westfall bridge)", 0, (-9460.0, 60.0), (-10628.9, 1036.7), 1.6),
    ("Goldshire to Lakeshire (the Lakeshire bridge)", 0, (-9460.0, 60.0), (-9429.1, -2231.4), 1.6),
    ("Stormwind's flight master to Goldshire, and back", 0, (-8832.8, 478.6), (-9460.0, 60.0), 1.8),
    ("Goldshire to Stormwind's flight master", 0, (-9460.0, 60.0), (-8832.8, 478.6), 1.8),
    ("Menethil Harbor to its docks", 0, (-3792.3, -783.3), (-3896.0, -593.0), 2.0),
    ("Menethil Harbor to its other dock", 0, (-3792.3, -783.3), (-3721.0, -577.0), 2.0),
    ("The Crossroads to Ratchet (the road east)", 1, (-441.8, -2596.1), (-894.6, -3773.0), 1.6),
    ("The Crossroads to Camp Taurajo (the Gold Road)", 1, (-441.8, -2596.1), (-2380.7, -1882.7), 1.6),
    ("Orgrimmar's flight master to the Crossroads", 1, (1677.6, -4315.7), (-441.8, -2596.1), 1.8),
    ("Auberdine to Astranaar", 1, (6341.4, 557.7), (2827.3, -289.2), 1.8),
)


def golden_checks(red: Reduction) -> list[dict]:
    """Shortest ways on the reduced graph (node-to-node yards) between fixed world points: from the
    nearest few nodes within SNAP_YD of the start to those of the end. ok when the way exists and is
    at most its ratio times the straight line. They prove bridges, docks and city gates stayed walkable."""
    fm = red.fm
    pos = {(k, b, i): node_xy(fm, p.key) for (k, b), plist in red.parts.items() for i, p in enumerate(plist)}

    def near(x, y):
        return [n for n, (nx, ny) in pos.items() if math.hypot(nx - x, ny - y) <= SNAP_YD]

    out = []
    for name, m, (ax, ay), (bx, by), ratio in GOLDEN:
        if m != fm.map_id:
            continue
        starts, ends = near(ax, ay), set(near(bx, by))
        entry = {"name": name, "straight": round(math.hypot(bx - ax, by - ay)), "max_ratio": ratio}
        dist = {n: math.hypot(pos[n][0] - ax, pos[n][1] - ay) for n in starts}
        heap = [(d, n) for n, d in dist.items()]
        heapq.heapify(heap)
        walk = None
        while heap:
            d, n = heapq.heappop(heap)
            if d > dist[n]:
                continue
            if n in ends:
                walk = d + math.hypot(pos[n][0] - bx, pos[n][1] - by)
                break
            for e in red.edges.get(n, ()):
                t = e[2:5]
                nd = d + math.hypot(pos[t][0] - pos[n][0], pos[t][1] - pos[n][1])
                if nd < dist.get(t, math.inf):
                    dist[t] = nd
                    heapq.heappush(heap, (nd, t))
        ok = walk is not None and walk <= ratio * entry["straight"]
        out.append({**entry, "ok": ok, "walk": None if walk is None else round(walk),
                    "ratio": None if walk is None else round(walk / entry["straight"], 2)})
    return out


# ---------------------------------------------------------------- the sample tiles for the Lua specs

def sample_tiles() -> tuple[int, dict[int, str], list[dict]]:
    """Two hand-made tiles of map 0 that exercise every part of the format: (map, {key: string}, the
    nodes as the Lua decoder must give them back: x, y, layer, faction, level, open and the edges
    {x, y (the target's position), factor, yards, bends {{x, y}, ...}} in iteration order)."""
    a, b = (-20, 3), (-19, 3)            # b's tile is a's +x neighbour
    nodes = {
        # (tile, block, part): cell, layer, open, (faction, level), edges [(tile, block, part, factor, bends)]
        (a, 16 * 17 + 5, 0): (5, 0, True, (0, 12), [(b, 0 * 17 + 5, 0, 3, []), (a, 16 * 17 + 6, 0, 0, [])]),
        # a floor one can drop off (a one-way edge to its own block's ground) and reach from the east
        (a, 16 * 17 + 5, 1): (10, 1, False, (2, 12), [(a, 16 * 17 + 5, 0, 2, [(0, 1), (-1, 2)])]),
        (a, 16 * 17 + 6, 0): (0, 0, False, (0, 12), [(a, 16 * 17 + 5, 0, 0, []), (b, 1 * 17 + 7, 0, 1, [(3, 2)])]),
        (b, 0 * 17 + 5, 0): (15, 0, False, (1, 0), [(a, 16 * 17 + 5, 0, 3, []), (a, 16 * 17 + 5, 1, 3, [(-1, 0)])]),
        (b, 1 * 17 + 7, 0): (3, 0, False, (1, 0), [(a, 16 * 17 + 6, 0, 1, [(-3, -2), (-4, -1), (-5, 0)])]),
    }
    tiles, expect = {}, []
    cs = spf.TILE / spf.CELLS

    def where(key):
        (tx, ty), blk, _ = key
        return node_world(tx, ty, blk, nodes[key][0], cs)

    for tile in (a, b):
        rows = []
        tag_list = sorted({v[3] for k, v in nodes.items() if k[0] == tile})
        for key in sorted(k for k in nodes if k[0] == tile):
            (tx, ty), blk, part = key
            cell, layer, is_open, tag, targets = nodes[key]
            edges = []
            for (ttile, tblk, tpart, factor, bends) in targets:
                sbx, sby = divmod(blk, BLOCKS)
                tbx, tby = divmod(tblk, BLOCKS)
                edges.append({"dbx": (ttile[0] - tx) * BLOCKS + tbx - sbx, "dby": (ttile[1] - ty) * BLOCKS + tby - sby,
                              "part": tpart, "factor": factor, "bends": bends, "target": (ttile, tblk, tpart)})
            edges.sort(key=edge_order)
            rows.append({"b": blk, "part": part, "cell": cell, "layer": layer, "open": is_open,
                         "area": tag_list.index(tag), "edges": edges})
            x, y = where(key)
            gx = (blk // BLOCKS) * BLOCK + cell // BLOCK
            gy = (blk % BLOCKS) * BLOCK + cell % BLOCK
            out_edges = []
            for e in edges:
                tx2, ty2 = where(e["target"])
                pts = [(tx * spf.TILE + (gx + dx + 0.5) * cs, ty * spf.TILE + (gy + dy + 0.5) * cs)
                       for dx, dy in e["bends"]]
                line = [(x, y), *pts, (tx2, ty2)]
                yards = sum(math.hypot(q[0] - p[0], q[1] - p[1]) for p, q in zip(line, line[1:]))
                out_edges.append({"x": tx2, "y": ty2, "factor": FACTORS[e["factor"]], "yards": yards,
                                  "bends": pts})
            expect.append({"x": x, "y": y, "layer": layer, "faction": tag[0], "level": tag[1], "open": is_open,
                           "edges": out_edges})
        tiles[tile_key(*tile)] = encode_tile(rows, tag_list)
    return 0, tiles, expect


def write_sample_fixture(path: Path) -> None:
    write_text_atomic(Path(path), sample_fixture_text())


def sample_fixture_text() -> str:
    from pipeline.emit import lua_literal
    m, tiles, expect = sample_tiles()

    def num(v):
        return repr(round(v, 4)) if isinstance(v, float) else str(v).lower()

    lines = ["-- Generated by `python -m pipeline walk --sample-fixture` (pipeline/walk.py, sample_tiles). Do not edit.",
             "-- Two tiles of the walk format and the nodes Engine/WalkGraph.lua must decode from them.",
             "return {", f"  map = {m},", f"  data = {{ [{m}] = {{"]
    lines += [f"    [{k}] = {lua_literal(s)}," for k, s in sorted(tiles.items())]
    lines += ["  } },", "  nodes = {"]
    for n in expect:
        edges = ", ".join("{ x = %s, y = %s, factor = %s, yards = %s, bends = { %s } }" % (
            num(e["x"]), num(e["y"]), num(e["factor"]), num(e["yards"]),
            ", ".join("{ %s, %s }" % (num(px), num(py)) for px, py in e["bends"])) for e in n["edges"])
        lines.append("    { x = %s, y = %s, layer = %d, faction = %d, level = %d, open = %s, edges = { %s } }," % (
            num(n["x"]), num(n["y"]), n["layer"], n["faction"], n["level"], num(n["open"]), edges))
    lines += ["  },", "}"]
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------- run

def check_size(sizes: dict[str, int]) -> None:
    """The build gate: the Walk files together stay within SIZE_LIMIT bytes (WalkError otherwise)."""
    total = sum(sizes.values())
    if total > SIZE_LIMIT:
        raise WalkError(f"walk files would be {total} bytes, over the {SIZE_LIMIT} byte gate (nothing written)")


def run(args, log=print) -> int:
    """python -m pipeline walk. 0 on success, 2 on a missing input or a failed gate."""
    out_dir, report_path = Path(args.out), Path(args.report)
    try:
        pin = spf.load_pin()
        root = Path(args.spf)
        if args.fetch:
            spf.fetch(root, pin["commit"], log=log)
        hashes = spf.check_pin(root, pin)
        roads = spf.read_roads(root / "Data" / "RoadCells.lua")
        from pipeline.census import read_census_json
        census = read_census_json(Path(args.census))
        points = world_points(load_quest_points(Path(args.data)), census)
        convert = zone_to_world(census)
        spawns = [(npc, side, *w) for npc, side, zone, x, y in load_npc_sides(Path(args.data))
                  if (w := convert(zone, x, y))]
        tagger = AreaTagger(spf.read_zone_cells(root / "Data" / "ZoneCells.lua"),
                            spf.read_town_areas(root / "Data" / "TownAreas.lua"),
                            spf.read_taxi_nodes(root / "Data" / "Taxi.lua"),
                            load_zones(Path(args.data) / "Zones.lua"), npc_towns(spawns))
        report = {"spf": {"commit": pin["commit"], "files": hashes}, "parameters": {
            "block_cells": BLOCK, "part_min": PART_MIN, "parts_max": PARTS_MAX, "detour_max": DETOUR_MAX,
            "reach_blocks": REACH, "road_min": ROAD_MIN, "factors": FACTORS, "dp_yd": DP_YD,
            "bends_max": BENDS_MAX, "thin": THIN, "snap_yd": SNAP_YD, "town_radius_yd": TOWN_RADIUS,
            "town_shared_yd": TOWN_SHARED, "npc_town_yd": NPC_TOWN_YD, "npc_town_min": NPC_TOWN_MIN}, "maps": {}}
        texts, client = {}, "?"
        for m in [int(m) for m in args.maps] if args.maps else sorted(spf.MAPS):
            log(f"walk: map {m} ({spf.MAPS[m]})")
            fm, header = spf.read_map(root, m, pin["maps"][str(m)], roads.get(m))
            client = header["client"].split()[-1]
            red = reduce_map(fm, workers=args.workers, log=log)
            thinned = thin(red)
            pruning = prune(red, points.get(m, []), lambda x, y, m=m: tagger.zone_at(m, x, y))
            golden = golden_checks(red)
            tiles, counts = tiles_of(red, tagger)
            texts[m] = (tiles, counts)
            report["maps"][str(m)] = {"name": spf.MAPS[m], "bake": {k: header.get(k) for k in (
                "client", "trinitycore", "recipe")}, **counts, "dropped": {
                "parts_under_min": red.stats["parts_small"], "parts_over_max": red.stats["parts_over_max"],
                "edges_unreached": red.stats["edges_unreached"], "edges_over_detour": red.stats["edges_over_detour"],
                "edges_too_bent": red.stats["edges_too_bent"], "edges_thinned": thinned, **pruning},
                "bends_tolerance_raised": red.stats["bends_tolerance_raised"], "golden": golden}
            for g in golden:
                log(f"  golden {'ok' if g['ok'] else 'FAILED'}: {g['name']} (ratio {g.get('ratio')})")
            log(f"  {counts.get('nodes', 0)} nodes, {counts.get('edges', 0)} edges, {counts.get('tiles', 0)} tiles")
            del fm, red
        header = ATTRIBUTION.format(commit=pin["commit"], client=client)
        files = {f"Walk{m}.lua": walk_text(m, tiles, header, counts) for m, (tiles, counts) in texts.items()}
        sizes = {name: len(text.encode("utf-8")) for name, text in files.items()}
        report["outputs"] = sizes
        report["unknown_zones"] = {str(k): v for k, v in tagger.unknown.most_common()}
        report["shared_towns"] = tagger.shared
        report["towns"] = {"flight_masters": {str(m): len([t for t in ts if t[4] is not None])
                                              for m, ts in sorted(tagger.towns.items())},
                           "npc_towns": [{**t, "zone": tagger.zone_at(t["map"], t["x"], t["y"])}
                                         for t in tagger.npc_towns]}
        for m in texts:
            report["maps"][str(m)]["bytes"] = sizes[f"Walk{m}.lua"]
        write_json_atomic(report_path, report)
        check_size(sizes)
        for name, text in files.items():
            write_text_atomic(out_dir / name, text)
        update_meta_sources(out_dir / "Meta.lua", spf_source(pin["commit"]))
    except (spf.SpfError, WalkError, ValueError, OSError) as e:
        print(f"walk: {e}", file=sys.stderr)
        return 2
    for name, size in sizes.items():
        log(f"  {out_dir / name}: {size} bytes")
    log(f"  total {sum(sizes.values())} bytes; report: {report_path}")
    return 0
