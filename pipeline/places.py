"""Where a quest's objectives are done: the objective points (Contract A field 13) set against
QuestieDB's spawns (1.15.0).

outof.games gives one point per thing a quest asks for, and that point is one of the thing's spawns
picked with no regard for the others: for a third of the creatures with six spawns or more it stands
where fewer than half as many of them are as at their densest place ("Protect the Frontier": 3 Young
Forest Bears around the point, 18 around the densest one). And an objective outof.games has no point
for had no place at all, although QuestieDB knows where the creature stands.

Three steps, each from QuestieDB's spawns (``Names.npc_spawns`` / ``object_spawns``):

1. **Move** (``moved``). A point that is a spawn of exactly one NPC or object (within SAME of it)
   with MIN_SPAWNS spawns or more on that map goes to that creature's place (``spot``).
2. **Add** (``added``). An objective without a point (not a needed-first item) gets one when what it
   asks for stands on one of the quest's maps: the NPC or object, or for an item its drop sources
   (the NPCs, else the objects). When a point that names no objective already stands on one of
   those spawns, that point is the objective's (``named``) and none is added: Valuable Vantages'
   three lookouts are outof.games points without a name and the spawns of QuestieDB's three
   objectives, and a point with an objective is done when the objective is, not only with the
   quest.
3. **Event** (``events``). A quest still without any point takes QuestieDB's ``triggerEnd`` (the
   place of an event or a spot to reach: "Scout through the Fargodeep Mine") or, without one, its
   one ``extraObjectives`` place (a cannon to use, a spot to fish at), as a point that names no
   objective. One point at most: a point without an objective is done only with the quest, so the
   route could not tell which of several it has been to (Valuable Vantages has six lookouts in two
   zones: none is taken). Not for an escort: its triggerEnd is where the walk ends, and the walk starts at the
   giver. And not a place within AT_HAND of the quest's giver or turn-in: the route stands there
   anyway (a third of them: "Protect Daphne Stilwell" beside her, "Escort Ringo to Marshal's
   Refuge" at the turn-in), and a quest with a point counts as work of its own.

``spot``: among the spawns on a map, those with at least SHARE of the most neighbours any has
(within RADIUS map percent) are the dense places; the one nearest the anchor (the quest's giver,
when it stands on that map) is taken, else the densest. Always a real spawn, never an average
(which can fall between two camps). tools: the quest simulation of 2026-12-28 (1250 quests: walk,
fight, respawn) gave 4.4 % less time than outof.games' points, and no quest clearly slower.
"""
from __future__ import annotations

import math

RADIUS = 4.0       # map percent: spawns this near count as one place
SHARE = 0.4        # a dense place has at least this share of the most neighbours
MIN_SPAWNS = 3     # fewer spawns: the point stays where it is
SAME = 0.11        # map percent: a point this near a spawn is that spawn (points are to 0.1)
AT_HAND = 1.5      # map percent: an event place this near the giver or the turn-in adds no stop


def spot(spawns: list[tuple[float, float]], anchor: tuple[float, float] | None = None) -> tuple[float, float] | None:
    """The place to go for something that stands at ``spawns`` (x, y on one map); see the module text."""
    if not spawns:
        return None
    rows = []
    for p in spawns:
        near = [q for q in spawns if math.hypot(p[0] - q[0], p[1] - q[1]) <= RADIUS]
        cx, cy = sum(q[0] for q in near) / len(near), sum(q[1] for q in near) / len(near)
        rows.append((len(near), math.hypot(p[0] - cx, p[1] - cy), p))
    most = max(r[0] for r in rows)
    if anchor is None:
        return min(rows, key=lambda r: (-r[0], r[1], r[2]))[2]
    dense = [r for r in rows if r[0] >= SHARE * most]
    return min(dense, key=lambda r: (math.hypot(r[2][0] - anchor[0], r[2][1] - anchor[1]), -r[0], r[2]))[2]


class SpawnIndex:
    """Which NPC or object stands at a point: built once over QuestieDB's spawns."""

    def __init__(self, npc_spawns: dict, object_spawns: dict):
        self.tables = {"npc": npc_spawns or {}, "object": object_spawns or {}}
        self._cells: dict | None = None

    def _build(self) -> dict:
        cells: dict = {}
        for kind, table in self.tables.items():
            for ident in sorted(table):
                for s in table[ident]:
                    cells.setdefault((s["map_id"], round(s["x"] * 10), round(s["y"] * 10)), []).append((kind, ident, s))
        return cells

    def owners(self, map_id, x, y) -> list[tuple[str, int]]:
        """The distinct (kind, id) with a spawn within SAME of the point."""
        if self._cells is None:
            self._cells = self._build()
        out = []
        cx, cy = round(x * 10), round(y * 10)
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                for kind, ident, s in self._cells.get((map_id, cx + dx, cy + dy), ()):
                    if abs(s["x"] - x) <= SAME and abs(s["y"] - y) <= SAME and (kind, ident) not in out:
                        out.append((kind, ident))
        return out

    def on_map(self, kind: str, ident, map_id) -> list[tuple[float, float]]:
        return [(s["x"], s["y"]) for s in self.tables[kind].get(ident) or () if s["map_id"] == map_id]

    def maps(self, kind: str, ident) -> dict:
        """{map id: spawn count} of one NPC or object."""
        out: dict = {}
        for s in self.tables[kind].get(ident) or ():
            out[s["map_id"]] = out.get(s["map_id"], 0) + 1
        return out


def _anchor(giver: dict | None, map_id) -> tuple[float, float] | None:
    if giver and giver.get("map_id") == map_id and giver.get("x") is not None and giver.get("y") is not None:
        return giver["x"], giver["y"]
    return None


def _sources(objective: dict, items: dict) -> list[tuple[str, int]]:
    """What stands on the map for an objective: the NPC or object itself, or an item's drop sources."""
    kind, ident = objective.get("kind"), objective.get("id")
    if ident is None:
        return []
    if kind in ("npc", "other"):
        return [("npc", ident)]
    if kind == "object":
        return [("object", ident)]
    if kind == "item":
        item = items.get(ident) or {}
        npcs = sorted(set(item.get("npc_drops") or ()))
        return [("npc", i) for i in npcs] or [("object", i) for i in sorted(set(item.get("object_drops") or ()))]
    return []


def _at_hand(map_id, at, *places) -> bool:
    return any(p and p.get("map_id") == map_id and p.get("x") is not None and p.get("y") is not None
               and math.hypot(p["x"] - at[0], p["y"] - at[1]) <= AT_HAND for p in places)


def place_points(points: list[dict], objectives: list[dict], index: SpawnIndex, items: dict, giver: dict | None,
                 maps, *, turn_in: dict | None = None, trigger_end: dict | None = None,
                 extra_objectives: list | None = None, escort: bool = False) -> tuple[list[dict], dict]:
    """(points, {"moved", "added", "named", "events"}): the quest's points after the three steps of the module
    text. points: [{"map_id", "x", "y", "objective"}] (not changed in place); maps: the quest's maps
    (its giver's, its turn-in's, its points' and its zone's)."""
    counts = {"moved": 0, "added": 0, "named": 0, "events": 0}
    out, maps = [], {m for m in maps or () if m is not None}
    for p in points:
        p = dict(p)
        owners = index.owners(p["map_id"], p["x"], p["y"]) if p.get("x") is not None else []
        if len(owners) == 1:
            spawns = index.on_map(*owners[0], p["map_id"])
            at = spot(spawns, _anchor(giver, p["map_id"])) if len(spawns) >= MIN_SPAWNS else None
            if at is not None and (abs(at[0] - p["x"]) > SAME or abs(at[1] - p["y"]) > SAME):
                p["x"], p["y"] = at
                counts["moved"] += 1
        out.append(p)
    have = {p.get("objective") for p in out}
    for i, objective in enumerate(objectives, start=1):
        if i in have or objective.get("first"):
            continue
        per_map: dict = {}
        for kind, ident in _sources(objective, items):
            for m in index.maps(kind, ident):
                if m in maps:
                    per_map.setdefault(m, []).extend(index.on_map(kind, ident, m))
        if not per_map:
            continue
        mine = [p for p in out if p.get("objective") is None and p.get("x") is not None and any(
            abs(p["x"] - x) <= SAME and abs(p["y"] - y) <= SAME for x, y in per_map.get(p["map_id"], ()))]
        if mine:
            for p in mine:
                p["objective"] = i
            counts["named"] += 1
            continue
        m = min(per_map, key=lambda k: (-len(per_map[k]), k))
        at = spot(per_map[m], _anchor(giver, m))
        out.append({"map_id": m, "x": at[0], "y": at[1], "objective": i})
        counts["added"] += 1
    if not out:
        rows = [] if escort or not trigger_end else [trigger_end]
        rows = rows or list(extra_objectives or ())
        for row in rows if len(rows) == 1 else ():
            per_map = {}
            for s in row.get("spots") or ():
                per_map.setdefault(s["map_id"], []).append((s["x"], s["y"]))
            if not per_map:
                continue
            # the quest's own maps first: QuestieDB lists every place the thing stands
            m = min(per_map, key=lambda k: (k not in maps, -len(per_map[k]), k))
            at = spot(per_map[m], _anchor(giver, m))
            if _at_hand(m, at, giver, turn_in):
                continue
            out.append({"map_id": m, "x": at[0], "y": at[1], "objective": None})
            counts["events"] += 1
    return out, counts
