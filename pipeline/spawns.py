"""Where the objects of the quests' objectives stand (`python -m pipeline spawns`): Data/Spawns.lua.

A quest's objective point (Data/Quests.lua field 13, from outof.games) marks one place. An object a
quest asks for can stand all over a zone: Un'Goro's Power Crystals have 148 spawns, but Crystals of
Power has one point. The addon lists such an objective in the section's "All the time" lines, and
"Collect ... along the way" finds the object nearest the way (1.4.0; the owner, 2026-12-06: "zasto mi
ne govori da pokupljam stvari usput kao crystale razne boje?").

* **Which objects.** For every objective of the shipped Data/Quests.lua (field 26) gathered from
  objects: an object to use (kind 2, its id) and an item found in objects (kind 3 with fromKind 2,
  its fromIds).
* **Where.** QuestieDB's Forever object spawns (pipeline/questiedb.py, the build's loader), as uiMapID
  and 0-100 map coordinates.
* **Thinned.** Per object and map: one spawn per CELL x CELL square of the map (the first in reading
  order), at most MAX_PER_MAP, kept evenly through the list when there are more; to 0.1.

* **Creatures hard to come by** (1.11.0; the owner, 2026-12-13: kill the mobs on the way, "pogotovo
  ako prolazis ili su rijetki spawn"). For every objective fought (kind 1, its id; kind 3 with
  fromKind 1, its fromIds): the creature's spawns when it is a rare (QuestieDB rank 2 or 4) or stands
  in RARE_SPAWNS places or fewer.

The file (FORMAT 1):
  ns.Data.spawns = { format = 1, [objectID] = { [uiMapID] = { x1, y1, x2, y2, ... }, ... }, ... }
  ns.Data.rares = { format = 1, [npcID] = { uiMapID, x, y, uiMapID, x, y, ... }, ... }
"""
from __future__ import annotations

import sys
from pathlib import Path

from pipeline import walk
from pipeline.common import write_json_atomic, write_text_atomic

FORMAT = 1
CELL = 1.5            # map percent: one spawn per square of this size
MAX_PER_MAP = 64      # spawns kept per object and map
SIZE_LIMIT = 400_000  # bytes, Data/Spawns.lua
RARE_RANKS = (2, 4)   # QuestieDB npc rank: rare elite, rare
RARE_SPAWNS = 2       # a creature with this many spawn points or fewer is a named one
RARE_POINTS = 4       # points kept per such creature
HEADER = ("-- Where the objects of the quests' objectives stand, from QuestieDB {tag} Forever (GPL-3.0): object\n"
          "-- spawns, thinned to one per {cell} % square and {cap} per map. Written by pipeline/spawns.py. Do not edit.\n")


def _at(t, i: int):
    """Field i (1-based) of a Lua record read by walk._plain: a list, or a dict where it had holes."""
    if isinstance(t, list):
        return t[i - 1] if 0 < i <= len(t) else None
    if isinstance(t, dict):
        return t.get(i)
    return None


def _items(t) -> list:
    if isinstance(t, list):
        return t
    if isinstance(t, dict):
        return [t[k] for k in sorted(k for k in t if isinstance(k, int))]
    return []


def objective_objects(quests: dict) -> set[int]:
    """The object ids the quests' objectives are gathered from: field 26, kind 2's id and kind 3's
    fromIds (8th) when fromKind (6th) is 2."""
    out = set()
    for q in quests.values():
        for o in _items(_at(q, 26)):
            kind = _at(o, 1)
            if kind == 2 and isinstance(_at(o, 2), int):
                out.add(_at(o, 2))
            elif kind == 3 and _at(o, 6) == 2:
                out.update(i for i in _items(_at(o, 8)) if isinstance(i, int))
    return out


def objective_npcs(quests: dict) -> set[int]:
    """The NPC ids the quests' objectives are fought: field 26, kind 1's id and kind 3's fromIds (8th)
    when fromKind (6th) is 1."""
    out = set()
    for q in quests.values():
        for o in _items(_at(q, 26)):
            kind = _at(o, 1)
            if kind == 1 and isinstance(_at(o, 2), int):
                out.add(_at(o, 2))
            elif kind == 3 and _at(o, 6) == 1:
                out.update(i for i in _items(_at(o, 8)) if isinstance(i, int))
    return out


def rares_of(npcs: dict, npc_spawns: dict, ids: set[int]) -> dict[int, list[tuple[int, float, float]]]:
    """{npc id: [(uiMapID, x, y), ...]} for the ids that are hard to come by: a rare or rare elite
    (rank 4 or 2), or a creature that stands in RARE_SPAWNS places or fewer (a named one). At most
    RARE_POINTS points each, to 0.1."""
    out = {}
    for nid in sorted(ids):
        pts = [(s["map_id"], round(float(s["x"]), 1), round(float(s["y"]), 1)) for s in npc_spawns.get(nid) or ()
               if isinstance(s.get("map_id"), int) and isinstance(s.get("x"), (int, float)) and isinstance(s.get("y"), (int, float))]
        rank = (npcs.get(nid) or {}).get("rank")
        if pts and (rank in RARE_RANKS or len(pts) <= RARE_SPAWNS):
            out[nid] = pts[:RARE_POINTS]
    return out


def rares_text(data: dict) -> str:
    lines = ["-- The creatures of the quests' objectives that are hard to come by (a rare, or one that stands in a",
             "-- place or two): { [npcID] = { uiMapID, x, y, ... } }.",
             f"ns.Data.rares = {{ format = {FORMAT},"]
    for nid, pts in data.items():
        lines.append(f"  [{nid}] = {{{', '.join(f'{m}, {_num(x)}, {_num(y)}' for m, x, y in pts)}}},")
    lines.append("}")
    return "\n".join(lines) + "\n"


def thin(points: list[tuple[float, float]], cell: float = CELL, cap: int = MAX_PER_MAP) -> list[tuple[float, float]]:
    """One point per cell x cell square (the first in order), then at most cap kept evenly."""
    seen, kept = set(), []
    for x, y in points:
        key = (int(x // cell), int(y // cell))
        if key not in seen:
            seen.add(key)
            kept.append((round(x, 1), round(y, 1)))
    if len(kept) > cap:
        step = len(kept) / cap
        kept = [kept[int(i * step)] for i in range(cap)]
    return kept


def spawns_of(object_spawns: dict, ids: set[int]) -> dict[int, dict[int, list[tuple[float, float]]]]:
    """{object id: {uiMapID: thinned points}} for the ids with spawns, in id and map order."""
    out = {}
    for oid in sorted(ids):
        per_map = {}
        for s in object_spawns.get(oid) or ():
            m, x, y = s.get("map_id"), s.get("x"), s.get("y")
            if isinstance(m, int) and isinstance(x, (int, float)) and isinstance(y, (int, float)):
                per_map.setdefault(m, []).append((float(x), float(y)))
        if per_map:
            out[oid] = {m: thin(pts) for m, pts in sorted(per_map.items())}
    return out


def _num(v: float) -> str:
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def spawns_text(data: dict, header: str) -> str:
    lines = [header.rstrip("\n"), "local _, ns = ...", "ns.Data = ns.Data or {}",
             f"ns.Data.spawns = {{ format = {FORMAT},"]
    for oid, per_map in data.items():
        maps = ", ".join(f"[{m}] = {{{', '.join(_num(v) for xy in pts for v in xy)}}}" for m, pts in per_map.items())
        lines.append(f"  [{oid}] = {{{maps}}},")
    lines.append("}")
    return "\n".join(lines) + "\n"


def run(args, log=print) -> int:
    """python -m pipeline spawns. 0 on success, 2 on a missing input or a failed gate."""
    from pipeline.questiedb import load_questiedb
    data_dir, out_dir, report_path = Path(args.data), Path(args.out), Path(args.report)
    try:
        version = Path(args.questiedb).parent / "QUESTIE_VERSION"
        tag = "(version unknown)"
        if version.is_file():
            for line in version.read_text(encoding="utf-8").splitlines():
                if line.startswith("tag:"):
                    tag = line.split(":", 1)[1].strip()
        quests = walk._plain(walk._data_file(data_dir / "Quests.lua").quests)
        ids = objective_objects(quests)
        qdb = load_questiedb(Path(args.questiedb), Path(args.questie_blacklist))
        data = spawns_of(qdb.object_spawns or {}, ids)
        rares = rares_of(qdb.npcs or {}, qdb.npc_spawns or {}, objective_npcs(quests))
        text = spawns_text(data, HEADER.format(tag=tag, cell=_num(CELL), cap=MAX_PER_MAP)) + rares_text(rares)
        size = len(text.encode("utf-8"))
        report = {"objects_asked": len(ids), "objects_with_spawns": len(data),
                  "points": sum(len(p) for m in data.values() for p in m.values()), "bytes": size,
                  "rares": len(rares),
                  "questiedb": tag, "cell": CELL, "max_per_map": MAX_PER_MAP}
        write_json_atomic(report_path, report)
        if size > SIZE_LIMIT:
            raise ValueError(f"Data/Spawns.lua would be {size} bytes, over the {SIZE_LIMIT} byte gate (nothing written)")
        write_text_atomic(out_dir / "Spawns.lua", text)
    except (OSError, ValueError, KeyError, walk.WalkError) as e:
        print(f"spawns: {e}", file=sys.stderr)
        return 2
    log(f"spawns: {report['objects_with_spawns']} of {report['objects_asked']} objects, {report['points']} points, "
        f"{report['bytes']} bytes -> {out_dir / 'Spawns.lua'}")
    return 0
