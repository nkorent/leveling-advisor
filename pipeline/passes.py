"""The passes between zones (`python -m pipeline passes`): LevelingAdvisor/Data/Passes.lua.

Where a walker can go from one zone into the next, and how far a zone's passes lie from one another
inside it, so the addon prices and draws a walk across zones through the passes (1.3.0; read by
Engine/Passes.lua). Derived from the shipped walk graph (Data/Walk0.lua and Walk1.lua, decoded by
walk.decode_tile, so the passes match what ships) and SPF's ZoneCells (walk.AreaTagger.zone_at). The
zones are our Zones.lua's that have a census rect on the map's continent.

* **Zones of nodes.** A node's zone is ZoneCells' answer. A node where that is no zone of ours (the
  continent itself, in an unnamed strip between zones or at a city gate) takes the zone of the nearest
  zoned node along the edges (``fill``).
* **Pockets.** A piece of a zone (its nodes joined by the zone's own edges) that is not the zone's
  largest and has fewer than PIECE_MIN nodes goes to the zone it shares the most edges with, counting
  only edges to that zone's major pieces, until none moves (``absorb``). A crossing into a pocket leads
  nowhere in that zone: a slope on the far side of a ridge (Arathi's slopes in The Hinterlands' squares),
  or a corner a road clips (Alterac Mountains' on the Tarren Mill road into The Hinterlands).
* **Crossings** are edges from a node of one zone to a node of another, so a ledge drop is one-way.
  Those of one zone pair and direction, between the same two pieces, within MERGE_YD of each other
  (chained) are one pass; a pass longer than SPLIT_YD along its main axis is cut into equal parts no
  longer than that (``passes_of``). The data's crossing is the pass's most road-like edge (factor), ties
  nearest the pass's middle; its point is that edge's end: where one stands having crossed.
* **Reach** (``reach_flags``, 1.3.0): a walk from a point is priced straight to a crossing out of its zone,
  so a crossing whose start the zone's ground (its strongly connected pieces of PIECE_MIN nodes or more,
  and its largest) never reaches takes no such start (Arathi's plateau by The Hinterlands, reached only by the drop from it), and one
  whose landing never reaches its far zone's ground ends no walk there (a pit). Flags 1 and 2.
* **Walks** (``walks_of``): per zone, from each crossing into it (its point), the shortest yards over the
  zone's own nodes to each crossing out of it (that edge's start), plus that edge. The road factor only
  chooses the pass's point.

The file (FORMAT 1, Contract P of the 1.3.0 plan):
  ns.Data.passes = { format = 1, crossings = { { from, to, x, y, inst, wx, wy[, flags] }, ... },
                     walks = { [zone] = { a, b, yards, ... }, ... } }
  x, y on `from`'s map (0-100, to 0.1; a point just across the border may lie a little outside), inst the
  instance map, wx, wy world yards (UnitPosition's frame: x north, y west; to 1); flags, only when not 3:
  1 a walk may start for the crossing from its zone's ground, 2 a walk may go on from it to its far zone's
  ground (``reach_flags``). walks[zone] holds the
  triples a, b, yards (whole yards) from crossing a (into zone) to crossing b (out of it). Crossings are
  sorted by instance map, from, to and position; triples by a, then b.
"""
from __future__ import annotations

import heapq
import math
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from pipeline import spf, walk
from pipeline.common import write_json_atomic, write_text_atomic

FORMAT = 1
MERGE_YD = 100.0           # crossings of one pass lie within this of each other (chained)
SPLIT_YD = 400.0           # a pass longer than this along its border is cut into equal parts
PIECE_MIN = 500            # nodes; a smaller piece of a zone (not its largest) goes to its neighbour
SIZE_LIMIT = 150_000       # bytes, Data/Passes.lua (the build gate)
MAPS = (0, 1)              # the continents; Zephras Isle (2991) is one zone
ZONE_CELLS = "Data/ZoneCells.lua"
# Golden walks for the report: (name, SPF Data/Taxi.lua flight master, target zone point). The owner's
# case (2026-12-05): Tarren Mill's road into The Hinterlands, not Hammerfall's mountains.
GOLDEN = (("Tarren Mill's flight master to Gilveradin Sunchaser", 13, (1425, 26.7, 48.6)),
          ("Hammerfall's flight master to Gilveradin Sunchaser", 17, (1425, 26.7, 48.6)))
ARATHI, HINTERLANDS = 1417, 1425
SEED, TAIL = 1, 2          # a crossing's flags (the file's optional 8th field; both when absent)

ATTRIBUTION = ("-- Derived from Shortest Path Forever's walking maps (Cillian Berragan, GPL-3.0-or-later, commit {commit}),\n"
               "-- baked from the WoW: Forever {client} client's terrain with TrinityCore's tools, through our walk graph\n"
               "-- (Data/Walk*.lua, pipeline/walk.py); passes by pipeline/passes.py. Road coverage: SPF's Data/RoadCells.lua\n"
               "-- (the client's road textures, with Polestar's reviewed road-texture list, Fitz, GPL-3.0-or-later).\n"
               "-- Zones: SPF's Data/ZoneCells.lua. Do not edit.")


# ---------------------------------------------------------------- the graph

class Graph:
    """Nodes at world yards (x north, y west) and directed edges (to, yards, factor) per node."""

    def __init__(self):
        self.xs: list[float] = []
        self.ys: list[float] = []
        self.adj: list[list[tuple[int, float, float]]] = []

    def node(self, x: float, y: float) -> int:
        self.xs.append(float(x))
        self.ys.append(float(y))
        self.adj.append([])
        return len(self.xs) - 1

    def edge(self, u: int, v: int, factor: float = walk.OFFROAD, yards: float | None = None) -> None:
        if yards is None:
            yards = math.hypot(self.xs[v] - self.xs[u], self.ys[v] - self.ys[u])
        self.adj[u].append((v, yards, factor))


def read_walk(path: Path, inst: int) -> dict[int, str]:
    """A shipped Data/Walk<inst>.lua -> {tile key: tile string}."""
    data = walk._data_file(path)
    tiles = data.walk[inst] if data is not None and data.walk is not None else None
    if tiles is None:
        raise walk.WalkError(f"{path} holds no walk graph for map {inst} (run: python -m pipeline walk)")
    return {int(k): (s.decode() if isinstance(s, bytes) else s) for k, s in tiles.items()}


def graph_of(tiles: dict[int, str]) -> Graph:
    """The walk graph of one map's tiles, as Engine/WalkGraph.lua reads it: a node at its cell's centre, an
    edge's yards along its bends to the target node; an edge to a node that is not there is skipped."""
    g, ids, decoded = Graph(), {}, []
    cs = spf.TILE / spf.CELLS
    for key in sorted(tiles):
        tx, ty = walk.tile_of_key(key)
        for n in walk.decode_tile(tiles[key])[1]:
            ids[(key, n["b"], n["part"])] = g.node(*walk.node_world(tx, ty, n["b"], n["cell"]))
            decoded.append((tx, ty, n))
    for u, (tx, ty, n) in enumerate(decoded):
        bx, by = divmod(n["b"], walk.BLOCKS)
        gx, gy = bx * walk.BLOCK + n["cell"] // walk.BLOCK, by * walk.BLOCK + n["cell"] % walk.BLOCK
        for e in n["edges"]:
            ntx, nty, nb = walk.block_offset(tx, ty, n["b"], e["dbx"], e["dby"])
            v = ids.get((walk.tile_key(ntx, nty), nb, e["part"]))
            if v is None:
                continue
            px, py, yards = g.xs[u], g.ys[u], 0.0
            for dx, dy in e["bends"]:
                qx, qy = tx * spf.TILE + (gx + dx + 0.5) * cs, ty * spf.TILE + (gy + dy + 0.5) * cs
                yards += math.hypot(qx - px, qy - py)
                px, py = qx, qy
            g.edge(u, v, walk.FACTORS[e["factor"]], yards + math.hypot(g.xs[v] - px, g.ys[v] - py))
    return g


# ---------------------------------------------------------------- zones of nodes

def zone_labels(g: Graph, inst: int, zone_at, zones) -> list:
    """Each node's zone by ZoneCells (zone_at(inst, x, y)), None where that is not one of `zones`."""
    out = []
    for x, y in zip(g.xs, g.ys):
        z = zone_at(inst, x, y)
        out.append(z if z in zones else None)
    return out


def undirected(g: Graph) -> list[list[tuple[int, float]]]:
    both = [[] for _ in g.xs]
    for u, edges in enumerate(g.adj):
        for v, yards, _ in edges:
            both[u].append((v, yards))
            both[v].append((u, yards))
    return both


def fill(g: Graph, labels: list) -> int:
    """Gives each unzoned node the zone of the nearest zoned node along the edges (either way; a tie to
    the one reached first). Nodes no zoned node reaches stay None. Returns how many were filled."""
    both, dist, heap = undirected(g), [math.inf] * len(labels), []
    for i, z in enumerate(labels):
        if z is not None:
            dist[i] = 0.0
            heap.append((0.0, i))
    heapq.heapify(heap)
    filled = 0
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist[u]:
            continue
        for v, yards in both[u]:
            if d + yards < dist[v]:
                filled += labels[v] is None
                dist[v], labels[v] = d + yards, labels[u]
                heapq.heappush(heap, (d + yards, v))
    return filled


def pieces(g: Graph, labels: list) -> list:
    """Each zoned node's piece (a node of it): the nodes of one zone joined by edges between them, either
    way. None for an unzoned node."""
    parent = list(range(len(labels)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    for u, edges in enumerate(g.adj):
        for v, _, _ in edges:
            if labels[u] is not None and labels[u] == labels[v]:
                parent[find(u)] = find(v)
    return [find(i) if labels[i] is not None else None for i in range(len(labels))]


def absorb(g: Graph, labels: list, piece_min: int = PIECE_MIN) -> int:
    """Moves each minor piece of a zone (not its largest, fewer than piece_min nodes) to the zone whose
    major pieces it shares the most edges with (a tie to the lower zone), until none moves. A moved piece
    joins a major piece, so it never moves again. Returns how many nodes moved."""
    moved = 0
    while True:
        piece = pieces(g, labels)
        size = Counter(p for p in piece if p is not None)
        largest = {}
        for p, s in sorted(size.items()):
            if s > size.get(largest.get(labels[p]), 0):
                largest[labels[p]] = p
        major = {p for p, s in size.items() if s >= piece_min or largest[labels[p]] == p}
        touch = defaultdict(Counter)
        for u, edges in enumerate(g.adj):
            for v, _, _ in edges:
                pu, pv = piece[u], piece[v]
                if pu is None or pv is None or labels[u] == labels[v]:
                    continue
                if pv in major:
                    touch[pu][labels[v]] += 1
                if pu in major:
                    touch[pv][labels[u]] += 1
        to = {p: max(c.items(), key=lambda kv: (kv[1], -kv[0]))[0] for p, c in touch.items() if p not in major}
        if not to:
            return moved
        for i, p in enumerate(piece):
            if p in to:
                labels[i] = to[p]
                moved += 1


# ---------------------------------------------------------------- crossings and passes

def cluster(points: list[tuple[float, float]], merge: float, split: float) -> list[list[int]]:
    """Indexes of points in groups: chained within `merge` of each other, then each group longer than
    `split` along its main axis cut into equal parts no longer than that."""
    parent = list(range(len(points)))

    def find(x):
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    grid = defaultdict(list)
    for i, (x, y) in enumerate(points):
        cx, cy = math.floor(x / merge), math.floor(y / merge)
        for a in (-1, 0, 1):
            for b in (-1, 0, 1):
                for j in grid.get((cx + a, cy + b), ()):
                    if math.hypot(points[j][0] - x, points[j][1] - y) <= merge:
                        parent[find(i)] = find(j)
        grid[(cx, cy)].append(i)
    groups = defaultdict(list)
    for i in range(len(points)):
        groups[find(i)].append(i)
    out = []
    for members in groups.values():
        mx = sum(points[i][0] for i in members) / len(members)
        my = sum(points[i][1] for i in members) / len(members)
        sxx = sum((points[i][0] - mx) ** 2 for i in members)
        syy = sum((points[i][1] - my) ** 2 for i in members)
        sxy = sum((points[i][0] - mx) * (points[i][1] - my) for i in members)
        angle = 0.5 * math.atan2(2 * sxy, sxx - syy)
        along = sorted(((points[i][0] - mx) * math.cos(angle) + (points[i][1] - my) * math.sin(angle), i)
                       for i in members)
        length = along[-1][0] - along[0][0]
        parts = max(1, math.ceil(length / split))
        cut = defaultdict(list)
        for p, i in along:
            cut[min(parts - 1, int((p - along[0][0]) / length * parts)) if parts > 1 else 0].append(i)
        out += [cut[k] for k in sorted(cut)]
    return out


def passes_of(g: Graph, labels: list, merge: float = MERGE_YD, split: float = SPLIT_YD) -> list[dict]:
    """The passes: [{from, to, u, v (the chosen edge's ends), yards, factor, edges (crossings merged)}],
    sorted by from, to and position."""
    piece = pieces(g, labels)
    groups = defaultdict(list)
    for u, edges in enumerate(g.adj):
        for v, yards, factor in edges:
            a, b = labels[u], labels[v]
            if a is not None and b is not None and a != b:
                groups[(a, b, piece[u], piece[v])].append((u, v, yards, factor))
    rows = []
    for (a, b, _, _), crossings in sorted(groups.items()):
        mids = [((g.xs[u] + g.xs[v]) / 2, (g.ys[u] + g.ys[v]) / 2) for u, v, _, _ in crossings]
        for part in cluster(mids, merge, split):
            cx = sum(mids[i][0] for i in part) / len(part)
            cy = sum(mids[i][1] for i in part) / len(part)
            u, v, yards, factor = crossings[min(part, key=lambda i: (crossings[i][3],
                                                                     math.hypot(mids[i][0] - cx, mids[i][1] - cy)))]
            rows.append({"from": a, "to": b, "u": u, "v": v, "yards": yards, "factor": factor, "edges": len(part)})
    rows.sort(key=lambda r: (r["from"], r["to"], g.xs[r["v"]], g.ys[r["v"]]))
    return rows


def shortest(g: Graph, src: int, labels: list, zone) -> dict[int, float]:
    """Yards from src to every node of `zone` it reaches over that zone's nodes only."""
    dist, heap = {src: 0.0}, [(0.0, src)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist[u]:
            continue
        for v, yards, _ in g.adj[u]:
            if labels[v] == zone and d + yards < dist.get(v, math.inf):
                dist[v] = d + yards
                heapq.heappush(heap, (d + yards, v))
    return dist


def walks_of(g: Graph, labels: list, rows: list[dict]) -> dict[tuple[int, int], float]:
    """{(i, j): yards} for pass i into a zone and pass j out of it (rows' indexes): the shortest walk inside
    the zone from i's point to j's edge, plus that edge. A pair with no walk inside the zone is absent."""
    into, out = defaultdict(list), defaultdict(list)
    for i, r in enumerate(rows):
        into[r["to"]].append(i)
        out[r["from"]].append(i)
    walks = {}
    for zone, starts in into.items():
        for i in starts:
            dist = shortest(g, rows[i]["v"], labels, zone)
            for j in out.get(zone, ()):
                if rows[j]["u"] in dist:
                    walks[(i, j)] = dist[rows[j]["u"]] + rows[j]["yards"]
    return walks


def _intra_sccs(g: Graph, labels: list) -> list[int]:
    """Each node's strongly connected component over the edges inside one zone (iterative Tarjan)."""
    n = len(g.xs)
    index, low, comp = [-1] * n, [0] * n, [-1] * n
    on, stack, counter, ncomp = [False] * n, [], 0, 0
    for root in range(n):
        if index[root] != -1:
            continue
        work = [(root, 0)]
        while work:
            u, i = work.pop()
            if i == 0:
                index[u] = low[u] = counter
                counter += 1
                stack.append(u)
                on[u] = True
            edges, recurse = g.adj[u], False
            while i < len(edges):
                v = edges[i][0]
                i += 1
                if labels[v] != labels[u] or labels[u] is None:
                    continue
                if index[v] == -1:
                    work.append((u, i))
                    work.append((v, 0))
                    recurse = True
                    break
                if on[v]:
                    low[u] = min(low[u], index[v])
            if recurse:
                continue
            if low[u] == index[u]:
                while True:
                    w = stack.pop()
                    on[w] = False
                    comp[w] = ncomp
                    if w == u:
                        break
                ncomp += 1
            if work:
                parent = work[-1][0]
                low[parent] = min(low[parent], low[u])
    return comp


def reach_flags(g: Graph, labels: list, rows: list[dict], ground_min: int = PIECE_MIN) -> list[int]:
    """Per pass, SEED when its start (u) can be walked to from its zone's ground, TAIL when its zone's
    ground can be walked to from its landing (v); both over the zone's own nodes. A zone's ground is its
    strongly connected pieces of ground_min nodes or more, and its largest: Thousand Needles' mesas and
    Feralas' isle are ground, a plateau of a few hundred nodes is not. Arathi's plateau by The Hinterlands is reached only by
    the drop from The Hinterlands: the crossing back up from it is no way out of Arathi for a walker on
    Arathi's own ground (1.3.0), though a chain from The Hinterlands passes it."""
    comp = _intra_sccs(g, labels)
    size = Counter((labels[u], comp[u]) for u in range(len(g.xs)) if labels[u] is not None)
    largest = {}
    for (zone, c), k in size.items():
        if k > largest.get(zone, (None, -1))[1]:
            largest[zone] = (c, k)
    ground = {(zone, c) for (zone, c), k in size.items() if k >= ground_min or largest[zone][0] == c}
    rev = [[] for _ in g.xs]
    for u, edges in enumerate(g.adj):
        for v, _, _ in edges:
            if labels[u] is not None and labels[u] == labels[v]:
                rev[v].append(u)

    def spread(adjacent):
        seen = [False] * len(g.xs)
        todo = [u for u in range(len(g.xs)) if (labels[u], comp[u]) in ground]
        for u in todo:
            seen[u] = True
        while todo:
            u = todo.pop()
            for v in adjacent(u):
                if not seen[v] and labels[v] == labels[u]:
                    seen[v] = True
                    todo.append(v)
        return seen

    forward = spread(lambda u: (v for v, _, _ in g.adj[u]))
    backward = spread(lambda u: rev[u])
    return [(SEED if forward[r["u"]] else 0) | (TAIL if backward[r["v"]] else 0) for r in rows]


def assemble(maps: dict[int, tuple], place) -> dict:
    """The file's table from each instance map's (graph, passes, walks[, flags]); place(zone, inst, wx, wy)
    -> (x, y) on the zone's map. Crossings are numbered from 1 in their sorted order; a crossing's flags
    (reach_flags) are its 8th field when they are not both."""
    order = []
    for inst, (g, rows, _, *rest) in sorted(maps.items()):
        flags = rest[0] if rest else None
        for i, r in enumerate(rows):
            wx, wy = g.xs[r["v"]], g.ys[r["v"]]
            x, y = place(r["from"], inst, wx, wy)
            row = [r["from"], r["to"], round(x, 1) + 0.0, round(y, 1) + 0.0, inst, round(wx), round(wy)]
            if flags is not None and flags[i] != SEED | TAIL:
                row.append(flags[i])
            order.append(((inst, r["from"], r["to"], row[5], row[6], i), inst, i, row))
    order.sort(key=lambda t: t[0])
    index = {(inst, i): k for k, (_, inst, i, _) in enumerate(order, 1)}
    triples = sorted((rows[i]["to"], index[(inst, i)], index[(inst, j)], round(yards))
                     for inst, (_, rows, walks, *_) in maps.items() for (i, j), yards in walks.items())
    walks = defaultdict(list)
    for zone, a, b, yards in triples:
        walks[zone] += [a, b, yards]
    return {"format": FORMAT, "crossings": [row for *_, row in order], "walks": dict(sorted(walks.items()))}


# ---------------------------------------------------------------- the file

def num(v) -> str:
    s = repr(v)
    return s[:-2] if isinstance(v, float) and s.endswith(".0") else s


def passes_text(data: dict, header: str) -> str:
    rows, walks = data["crossings"], data["walks"]
    per_map = Counter(r[4] for r in rows)
    lines = [header,
             f"-- {len(rows)} crossings ({', '.join(f'{n} on map {m}' for m, n in sorted(per_map.items()))}), "
             f"{sum(len(t) for t in walks.values()) // 3} walks. Format {FORMAT}, read by Engine/Passes.lua; "
             "described in pipeline/passes.py.",
             "-- crossings[c] = { from, to, x, y (on from's map), inst, wx, wy (world yards)[, flags] }; flags "
             "(when not 3): 1 a walk may start for it from its zone's ground, 2 one may go on from it to its far "
             "zone's ground. walks[zone] = { a, b, yards, ... }.",
             "local _, ns = ...", "ns.Data = ns.Data or {}", "ns.Data.passes = {", f"  format = {FORMAT},",
             "  crossings = {"]
    lines += ["    {" + ", ".join(num(v) for v in r) + "}," for r in rows]
    lines += ["  },", "  walks = {"]
    for zone, t in walks.items():
        lines.append(f"    [{zone}] = {{")
        for k in range(0, len(t), 30):
            lines.append("      " + ", ".join(num(v) for v in t[k:k + 30]) + ",")
        lines.append("    },")
    lines += ["  },", "}"]
    return "\n".join(lines) + "\n"


def emit(path: Path, data: dict, header: str) -> int:
    text = passes_text(data, header)
    write_text_atomic(Path(path), text)
    return len(text.encode("utf-8"))


def read_passes(path: Path) -> dict:
    """Data/Passes.lua -> {format, crossings: [[from, to, x, y, inst, wx, wy]], walks: {zone: [a, b, yards, ...]}}."""
    data = walk._data_file(path)
    if data is None or data.passes is None:
        raise walk.WalkError(f"{path} does not set ns.Data.passes")
    t = walk._plain(data.passes)
    return {"format": t["format"], "crossings": t.get("crossings") or [], "walks": t.get("walks") or {}}


def check_size(size: int) -> None:
    if size > SIZE_LIMIT:
        raise walk.WalkError(f"Data/Passes.lua would be {size} bytes, over the {SIZE_LIMIT} byte gate (nothing written)")


# ---------------------------------------------------------------- the search (Engine/Passes.lua's reference)

def _flags(row) -> int:
    return row[7] if len(row) > 7 else SEED | TAIL


def search(data: dict, zone, seed) -> tuple[dict, dict]:
    """Dijkstra over the crossings from a point in `zone`: seed(c) -> yards to crossing c out of zone, or
    None. ({c: least yards to stand at c having crossed it, inf when not reached}, {c: previous or None})."""
    rows = data["crossings"]
    out = defaultdict(list)
    for t in data["walks"].values():
        for k in range(0, len(t), 3):
            out[t[k]].append((t[k + 1], t[k + 2]))
    d = {c: math.inf for c in range(1, len(rows) + 1)}
    prev = dict.fromkeys(d)
    heap = []
    for c in d:
        s = seed(c) if rows[c - 1][0] == zone and _flags(rows[c - 1]) & SEED else None
        if s is not None and s < d[c]:
            d[c] = s
            heap.append((s, c))
    heapq.heapify(heap)
    while heap:
        dc, c = heapq.heappop(heap)
        if dc > d[c]:
            continue
        for b, yards in out[c]:
            if dc + yards < d[b]:
                d[b], prev[b] = dc + yards, c
                heapq.heappush(heap, (dc + yards, b))
    return d, prev


def finish(data: dict, d: dict, zone, tail):
    """(least d[c] + tail(c), c) over the reached crossings c into zone (tail None: not used), or None."""
    best = None
    for c, dc in d.items():
        if dc < math.inf and data["crossings"][c - 1][1] == zone and _flags(data["crossings"][c - 1]) & TAIL:
            t = tail(c)
            if t is not None and (best is None or dc + t < best[0]):
                best = (dc + t, c)
    return best


def chain(prev: dict, c) -> list:
    """The crossings of the search's path to c, in walking order."""
    out = []
    while c is not None:
        out.append(c)
        c = prev[c]
    return out[::-1]


def unjoined(data: dict, zones: dict[int, dict]) -> list[tuple[int, int]]:
    """(a, b): zones on one landmass (Zones.lua) that both have crossings, where no chain leads from a to b."""
    rows = data["crossings"]
    has = sorted({r[0] for r in rows} | {r[1] for r in rows})
    out = []
    for a in has:
        d, _ = search(data, a, lambda c: 0)
        reached = {rows[c - 1][1] for c, v in d.items() if v < math.inf}
        out += [(a, b) for b in has if b != a and b not in reached
                and zones[a].get("landmass") is not None and zones[a].get("landmass") == zones[b].get("landmass")]
    return out


# ---------------------------------------------------------------- run

def walk_bake(data_dir: Path) -> tuple[str, str]:
    """(SPF commit, client build) from the shipped Data/Walk0.lua's attribution header."""
    head = (Path(data_dir) / "Walk0.lua").read_text(encoding="utf-8")[:600]
    m = re.search(r"commit ([0-9a-f]{40})\),\n-- baked from the WoW: Forever (\S+) client", head)
    if not m:
        raise walk.WalkError(f"{data_dir}/Walk0.lua carries no Shortest Path Forever header (run: python -m pipeline walk)")
    return m.group(1), m.group(2)


def run(args, log=print) -> int:
    """python -m pipeline passes. 0 on success, 2 on a missing input or a failed gate."""
    from pipeline.census import read_census_json
    data_dir, out_dir, report_path = Path(args.data), Path(args.out), Path(args.report)
    try:
        pin, root = spf.load_pin(), Path(args.spf)
        commit, client = walk_bake(data_dir)
        if commit != pin["commit"]:
            raise walk.WalkError(f"the shipped walk graph is from SPF {commit}, the pin is {pin['commit']} "
                                 "(run: python -m pipeline walk)")
        for name, digest in spf.file_hashes(root, [ZONE_CELLS, "Data/Taxi.lua"]).items():
            if digest != pin["files"][name]:
                raise walk.WalkError(f"SPF's {name} differs from pipeline/spf_pin.json")
        census = read_census_json(Path(args.census))
        place, to_world = walk.world_to_zone(census), walk.zone_to_world(census)
        zones = walk._plain(walk._data_file(data_dir / "Zones.lua").zones)       # {uiMap: Zones.lua's row}
        tagger = walk.AreaTagger(spf.read_zone_cells(root / ZONE_CELLS), {}, {}, zones)
        report = {"spf": {"commit": commit, "client": client}, "parameters": {
            "merge_yd": MERGE_YD, "split_yd": SPLIT_YD, "piece_min": PIECE_MIN}, "maps": {}}
        maps = {}
        for inst in MAPS:
            log(f"passes: map {inst} ({spf.MAPS[inst]})")
            g = graph_of(read_walk(data_dir / f"Walk{inst}.lua", inst))
            ours = {z for z in zones if place(z, inst, 0.0, 0.0) is not None}
            labels = zone_labels(g, inst, tagger.zone_at, ours)
            filled = fill(g, labels)
            moved = absorb(g, labels)
            rows = passes_of(g, labels)
            walks = walks_of(g, labels, rows)
            flags = reach_flags(g, labels, rows)
            maps[inst] = (g, rows, walks, flags)
            report["maps"][str(inst)] = {"nodes": len(g.xs), "nodes_filled": filled, "nodes_moved": moved,
                                         "nodes_unzoned": sum(z is None for z in labels), "crossings": len(rows),
                                         "crossing_edges": sum(r["edges"] for r in rows), "walks": len(walks),
                                         "no_seed": sum(not f & SEED for f in flags),
                                         "no_tail": sum(not f & TAIL for f in flags)}
            log(f"  {len(g.xs)} nodes ({filled} filled, {moved} moved), {len(rows)} crossings, {len(walks)} walks")
        data = assemble(maps, place)
        text = passes_text(data, ATTRIBUTION.format(commit=commit, client=client))
        report["bytes"] = len(text.encode("utf-8"))
        report["unjoined"] = [{"from": a, "to": b, "names": [zones[a]["name"], zones[b]["name"]]}
                              for a, b in unjoined(data, zones)]
        report["arathi_hinterlands"] = [
            {"from": r[0], "to": r[1], "on_from": [r[2], r[3]],
             "on_to": [round(v, 1) for v in place(r[1], r[4], r[5], r[6])], "world": [r[5], r[6]]}
            for r in data["crossings"] if {r[0], r[1]} == {ARATHI, HINTERLANDS}]
        taxi = spf.read_taxi_nodes(root / "Data" / "Taxi.lua")
        report["golden"] = [golden(data, name, taxi[node], tagger.zone_at(taxi[node]["map"], taxi[node]["x"],
                                                                          taxi[node]["y"]), target, to_world)
                            for name, node, target in GOLDEN]
        write_json_atomic(report_path, report)
        check_size(report["bytes"])
        write_text_atomic(out_dir / "Passes.lua", text)
    except (spf.SpfError, walk.WalkError, ValueError, OSError, KeyError) as e:
        print(f"passes: {e}", file=sys.stderr)
        return 2
    for g in report["golden"]:
        log(f"  golden: {g['name']}: {g['walk']} yd through {g['chain']} (straight {g['straight']} yd)")
    for r in report["arathi_hinterlands"]:
        log(f"  Arathi Highlands - The Hinterlands crossing: {r['from']} -> {r['to']} at {r['on_from']} "
            f"(on {r['to']}'s map {r['on_to']})")
    log(f"  {len(report['unjoined'])} zone pairs on one landmass that no chain joins")
    log(f"  {out_dir / 'Passes.lua'}: {report['bytes']} bytes; report: {report_path}")
    return 0


def golden(data: dict, name: str, fm: dict, zone, target: tuple, to_world) -> dict:
    """The walk through the passes from a flight master (SPF taxi node, standing in `zone`) to a zone point,
    as the addon prices it: straight to a crossing out of the zone, the walks, straight to the target."""
    _, tx, ty = to_world(*target)
    rows = data["crossings"]
    d, prev = search(data, zone, lambda c: math.hypot(rows[c - 1][5] - fm["x"], rows[c - 1][6] - fm["y"]))
    best = finish(data, d, target[0], lambda c: math.hypot(rows[c - 1][5] - tx, rows[c - 1][6] - ty))
    return {"name": name, "zone": zone, "straight": round(math.hypot(tx - fm["x"], ty - fm["y"])),
            "walk": best and round(best[0]),
            "chain": best and [[rows[c - 1][0], rows[c - 1][1], rows[c - 1][2], rows[c - 1][3]]
                               for c in chain(prev, best[1])]}
