"""Rect adjacency between zones, from the census: a gap report and the landmasses.

A rectangle cannot see a mountain wall, so these links are never added to the data: they are
compared with the generated and curated walk links, and the pairs that are rect-adjacent
but unlinked go to data/build/adjacency-gaps.json for a human to add or drop in the TOML.

The landmasses (`landmasses`) are the connected parts of the zones' rects per continent: the
Turn-in journey walks within one and swims between two, unless one of them takes no swim
(`dry_landmasses`).

A census ``rect`` is [left, right, top, bottom] on the zone's continent, each 0..1.
"""
from __future__ import annotations

EDGE_TOLERANCE = 0.002     # two edges are "equal" when they differ by at most this
MIN_SHARED = 0.01          # shared segment must be longer than 1% of the continent


def _zone_ids(census: dict) -> set[int]:
    return {m for m, z in census["maps"].items() if z.get("mapType") == 3 and z.get("rect")}


def _overlap(lo1: float, hi1: float, lo2: float, hi2: float) -> tuple[float, float] | None:
    lo, hi = max(lo1, lo2), min(hi1, hi2)
    return (lo, hi) if hi - lo > MIN_SHARED else None


def _local(value: float, lo: float, hi: float) -> float:
    return round((value - lo) / (hi - lo) * 100, 1)


def _edge_link(src: int, dst: int, a: list, direction: str, seg: tuple[float, float], horizontal: bool) -> dict:
    """Link from zone src (rect `a`) across the edge it shares with dst; (x, y) in a's own 0-100 coordinates."""
    mid = (seg[0] + seg[1]) / 2
    left, right, top, bottom = a
    if horizontal:   # edge runs along x: crossing at the top or bottom edge
        x, y = _local(mid, left, right), 100.0 if direction == "south" else 0.0
    else:
        x, y = 100.0 if direction == "east" else 0.0, _local(mid, top, bottom)
    return {"from": src, "to": dst, "kind": "walk", "x": x, "y": y, "label": f"walk {direction}"}


def _shared_edges(a: list, b: list):
    """The edges rects a and b share: (a's side, b's side, the shared segment, horizontal) each.

    One's right equals the other's left (or bottom equals top) within EDGE_TOLERANCE, and the
    ranges on the other axis overlap by more than MIN_SHARED.
    """
    al, ar, at, ab = a
    bl, br, bt, bb = b
    for (a_edge, b_edge, da, db, horizontal, span) in (
        (ar, bl, "east", "west", False, _overlap(at, ab, bt, bb)),
        (al, br, "west", "east", False, _overlap(at, ab, bt, bb)),
        (ab, bt, "south", "north", True, _overlap(al, ar, bl, br)),
        (at, bb, "north", "south", True, _overlap(al, ar, bl, br)),
    ):
        if span and abs(a_edge - b_edge) <= EDGE_TOLERANCE:
            yield da, db, span, horizontal


def walk_links(census: dict, zone_ids=None) -> list[dict]:
    """Walk links ({from, to, kind, x, y, label}, both directions) between rect-adjacent zones.

    Two zones on the same continent are adjacent when their rects share an edge segment longer than
    1% of the continent: one's right equals the other's left (or bottom equals top) within 0.002,
    with overlapping ranges on the other axis. The crossing is the midpoint of the shared segment,
    in each zone's own 0-100 coordinates. zone_ids: the zones to consider (default: every map of
    type Zone with a rect).
    """
    maps = census["maps"]
    ids = sorted(_zone_ids(census) if zone_ids is None else {m for m in zone_ids if maps.get(m, {}).get("rect")})
    links = []
    for i, a_id in enumerate(ids):
        for b_id in ids[i + 1:]:
            a, b = maps[a_id], maps[b_id]
            if a.get("continent") is None or a.get("continent") != b.get("continent"):
                continue
            for da, db, span, horizontal in _shared_edges(a["rect"], b["rect"]):
                links.append(_edge_link(a_id, b_id, a["rect"], da, span, horizontal))
                links.append(_edge_link(b_id, a_id, b["rect"], db, span, horizontal))
    return links


def _has_area(rect) -> bool:
    return bool(rect) and rect[1] > rect[0] and rect[3] > rect[2]


def _holds(a: list, b: list) -> bool:
    return a[0] <= b[0] and b[1] <= a[1] and a[2] <= b[2] and b[3] <= a[3]


def _joined(a: list, b: list) -> bool:
    """Rects a and b join when one holds the other (a city in its zone, however small), share an
    edge (as walk_links has it), or overlap by more than MIN_SHARED both ways. A sliver of
    overlap, or a corner, does not join: zone rects are bounding boxes, and a coast's box reaches
    over the water."""
    if _holds(a, b) or _holds(b, a):
        return True
    if _overlap(a[0], a[1], b[0], b[1]) and _overlap(a[2], a[3], b[2], b[3]):
        return True
    return next(_shared_edges(a, b), None) is not None


def landmasses(zones: dict[int, dict]) -> dict[int, int]:
    """{uiMapID: landmass} for the zones (load_zones output) that have one.

    A landmass is named by a uiMapID. A zone's curated `landmass` wins, and its rect joins
    nothing. The other zones with a continent and a rect of some size join by their rects
    (_joined, per continent); each connected part is named by its smallest uiMapID. A zone
    with neither a curated landmass nor a continent and rect has none.
    """
    out = {m: z["landmass"] for m, z in zones.items() if z.get("landmass") is not None}
    ids = sorted(m for m, z in zones.items()
                 if m not in out and z.get("continent") is not None and _has_area(z.get("rect")))
    parent = {m: m for m in ids}

    def root(m):
        while parent[m] != m:
            parent[m] = parent[parent[m]]
            m = parent[m]
        return m

    for i, a in enumerate(ids):
        for b in ids[i + 1:]:
            za, zb = zones[a], zones[b]
            if za["continent"] == zb["continent"] and _joined(za["rect"], zb["rect"]):
                ra, rb = root(a), root(b)
                if ra != rb:
                    parent[max(ra, rb)] = min(ra, rb)
    for m in ids:
        out[m] = root(m)
    return out


def dry_landmasses(zones: dict[int, dict]) -> set[int]:
    """The landmasses no swim reaches or leaves: those of the zones curated `swim = false`
    (Teldrassil's tree top, Darnassus with it). zones: load_zones output with each zone's
    `landmass` set (landmasses). ValueError for such a zone without a landmass."""
    dry = set()
    for map_id, z in sorted(zones.items()):
        if z.get("swim") is False:
            if z.get("landmass") is None:
                raise ValueError(f"zone {map_id}: swim = false, but it has no landmass")
            dry.add(z["landmass"])
    return dry


def adjacency_gaps(census: dict, zones: dict[int, dict]) -> list[dict]:
    """Rect-adjacent leveling-zone pairs with no walk link between them, in either direction.

    zones: load_zones output (curated and generated links merged). Cities, battlegrounds, zones
    curated without a continent (Riverglades: no straight line on the continent reaches it) and
    maps that are not in zones are left out. One entry per pair, lower uiMapID first:
    {a, b, a_name, b_name, a_to_b, b_to_a} where the two are the computed links (x, y, label).
    """
    leveling = {m for m, z in zones.items() if not z.get("kind") and z.get("continent") is not None}
    linked = {(m, l["to"]) for m, z in zones.items() for l in z.get("links") or [] if l.get("kind") == "walk"}
    computed = {(l["from"], l["to"]): l for l in walk_links(census, leveling)}
    gaps = []
    for (a, b), link in sorted(computed.items()):
        if a > b or (a, b) in linked or (b, a) in linked:
            continue
        gaps.append({"a": a, "b": b, "a_name": zones[a]["name"], "b_name": zones[b]["name"],
                     "a_to_b": {k: link[k] for k in ("x", "y", "label")},
                     "b_to_a": {k: computed[(b, a)][k] for k in ("x", "y", "label")}})
    return gaps
