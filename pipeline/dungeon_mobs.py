"""Dungeon run times and full-clear creature lists: Contract D of the 1.1.0 plan.

Each dungeon of Data/Dungeons.lua gains
  run  = a typical group run in seconds (a leveling group at a normal pace, not a speed run);
  mobs = {{level, count, elite}, ...}: what a full clear kills, grouped by level and elite flag.
The addon takes 0.9 of that full clear's kill XP (the owner's rule: nobody clears everything); the
kill-XP formula lives in the Engine (Estimate.killXP), not here.

Inputs:
  * data/curated/dungeon_runs.toml (hand-maintained, see its header): per dungeon key `run` (minutes)
    and `note` (where the figures come from); for the dungeons QuestieDB knows the creatures of,
    `areas` (the instance's AreaTable IDs, QuestieDB's zone ids), `trash` (the kills of a full clear
    besides the bosses) and, for wings that share an area, `levels`.
  * QuestieDB Forever NPCs after every correction layer (pipeline.questiedb: name, minLevel,
    maxLevel, rank, friendlyToFaction, the zone ids of the spawns, else zoneID).
  * The instance's encounter names (OpenMap's ``bosses``, from the game's tables; pipeline.poi).

Why the counts are curated: QuestieDB lists each creature inside an instance once, at a (-1, -1)
placeholder spawn. It says which creatures live there, at what levels and ranks, but not how many.
So each boss counts once, and the curated `trash` is spread evenly over the other creatures (the
first ones in level order take the remainder). The build report gives, per dungeon, the creatures,
the spawn points QuestieDB has inside (0 when only placeholders) and a rough full-clear kill XP.

A creature is a dungeon's when one of its areas is the dungeon's and its middle level (min and max
level, rounded half up) lies in the dungeon's band: `levels` when given, else the dungeon's level
range from BAND_BELOW under to BAND_ABOVE over (summons, event and raid creatures share the
instance's areas). Left out:
  * creatures friendly to either faction (friendlyToFaction "A", "H" or "AH"): quest NPCs,
    vendors, neutral creatures and critters (QuestieDB's critters are "AH"; level 1 is below every
    band as well);
  * creatures without a level or a name (kill credits, triggers, rows a Forever layer made without one);
  * a second creature with a name already taken (the lowest NPC id is kept).
Elite: rank 1 (elite), 2 (rare elite) or 3 (boss). Counted once: a name in the encounter list, or
rank 2, 3 or 4 (rare elite, boss, rare).
"""
from __future__ import annotations

from collections import Counter
from pathlib import Path

from pipeline.curated import name_key, read_toml

RUNS_FILE = "dungeon_runs.toml"
ELITE_RANKS = frozenset({1, 2, 3})
ONCE_RANKS = frozenset({2, 3, 4})
BAND_BELOW, BAND_ABOVE = 5, 2
_FIELDS = {"run", "note", "areas", "trash", "levels"}


def _positive_int(v) -> bool:
    return isinstance(v, int) and not isinstance(v, bool) and v > 0


def load_runs(path: Path, dungeons: dict) -> dict[str, dict]:
    """dungeon_runs.toml -> {key: {"run": minutes, "note", "areas": frozenset | None, "trash", "levels"}}.

    ValueError (naming the dungeon) for a key that is not a dungeon, an unknown field, a run or
    trash that is not a positive whole number, a missing note, `areas` without `trash` or the other
    way round, or `levels` that is not [lo, hi] with lo <= hi on a dungeon with areas.
    """
    out = {}
    for key, row in (read_toml(path) or {}).items():
        where = f"{path}: [{key}]"
        if key not in dungeons:
            raise ValueError(f"{where} is not a dungeon")
        if not isinstance(row, dict):
            raise ValueError(f"{where} is not a table")
        if set(row) - _FIELDS:
            raise ValueError(f"{where}: unknown field(s) {', '.join(sorted(set(row) - _FIELDS))}")
        if not _positive_int(row.get("run")):
            raise ValueError(f"{where}: run must be a positive number of minutes")
        if not isinstance(row.get("note"), str) or not row["note"].strip():
            raise ValueError(f"{where}: note must say where the figures come from")
        areas, trash, levels = row.get("areas"), row.get("trash"), row.get("levels")
        if (areas is None) != (trash is None):
            raise ValueError(f"{where}: areas and trash go together")
        if areas is not None and (not isinstance(areas, list) or not areas
                                  or not all(_positive_int(a) for a in areas) or not _positive_int(trash)):
            raise ValueError(f"{where}: areas must be AreaTable IDs and trash a positive number of kills")
        if levels is not None and (areas is None or not isinstance(levels, list) or len(levels) != 2
                                   or not all(_positive_int(v) for v in levels) or levels[0] > levels[1]):
            raise ValueError(f"{where}: levels must be [lo, hi] (lo <= hi) on a dungeon with areas")
        out[key] = {"run": row["run"], "note": row["note"], "areas": frozenset(areas) if areas else None,
                    "trash": trash, "levels": tuple(levels) if levels else None}
    return out


def encounters_by_name(places: dict) -> dict[str, frozenset]:
    """{name_key(instance name): its encounter names} from load_openmap_places output (wings share one list)."""
    bosses = places.get("bosses") or {}
    members = [m for g in places.get("instances") or [] for m in g["members"]] + list(places.get("unplaced") or [])
    return {name_key(m["name"]): frozenset(bosses.get(m["id"]) or ()) for m in members}


def dungeon_creatures(npcs: dict[int, dict], areas, band: tuple[int, int]) -> list[dict]:
    """The creatures a full clear of the dungeon meets (see the module doc for what is left out):
    [{"id", "name", "level": middle level, "elite", "rank", "points": real spawn points inside}],
    in NPC id order."""
    out, names = [], set()
    for nid in sorted(npcs):
        n = npcs[nid]
        inside = set(n.get("areas") or ()) & set(areas)
        if not inside or n.get("friendly") or not n.get("name") or not n.get("level"):
            continue
        lo = n["level"]
        hi = max(n.get("max_level") or lo, lo)
        level = (lo + hi + 1) // 2
        if not band[0] <= level <= band[1] or n["name"] in names:
            continue
        names.add(n["name"])
        out.append({"id": nid, "name": n["name"], "level": level, "elite": n.get("rank") in ELITE_RANKS,
                    "rank": n.get("rank"), "points": sum(n["areas"][a] for a in inside)})
    return out


def is_boss(creature: dict, encounters) -> bool:
    return creature["name"] in encounters or creature["rank"] in ONCE_RANKS


def mob_rows(creatures: list[dict], trash: int, encounters=frozenset()) -> list[list]:
    """[[level, count, elite], ...] by level, then normal before elite: each boss once, `trash` kills
    spread evenly over the other creatures in (level, id) order, the first ones taking the remainder."""
    counts = Counter((c["level"], c["elite"]) for c in creatures if is_boss(c, encounters))
    rest = sorted((c for c in creatures if not is_boss(c, encounters)), key=lambda c: (c["level"], c["id"]))
    if rest:
        each, extra = divmod(trash, len(rest))
        for i, c in enumerate(rest):
            counts[(c["level"], c["elite"])] += each + (i < extra)
    return [[level, n, elite] for (level, elite), n in sorted(counts.items()) if n]


def rough_kill_xp(rows: list[list]) -> int:
    """For the report only: 5 x mob level + 45 per kill (the classic same-level kill XP), elites x 2;
    no level difference and no group split."""
    return sum(n * (5 * level + 45) * (2 if elite else 1) for level, n, elite in rows)


def estimate_dungeons(dungeons: dict[str, dict], runs: dict[str, dict], npcs: dict[int, dict],
                      encounters: dict[str, frozenset]) -> tuple[dict[str, dict], dict]:
    """Every dungeon with `run` (seconds) and `mobs` added where runs and the creatures allow, and the report:
    {"dungeons": {key: {run_min, note, creatures, bosses, trash, mobs_elite, mobs_normal, rough_kill_xp,
    mid_level, spawn_points}}, "without_run": [key], "without_mobs": {key: reason}, "warnings": [...]}."""
    out, report = {}, {"dungeons": {}, "without_run": [], "without_mobs": {}, "warnings": []}
    for key in sorted(dungeons):
        d, r = dungeons[key], runs.get(key)
        if r is None:
            out[key] = d
            report["without_run"].append(key)
            report["without_mobs"][key] = f"not in {RUNS_FILE}"
            continue
        entry = {"run_min": r["run"], "note": r["note"]}
        report["dungeons"][key] = entry
        rows = None
        if r["areas"] is None:
            report["without_mobs"][key] = f"no areas in {RUNS_FILE}: QuestieDB has no levelled creature for it"
        else:
            band = r["levels"] or (d["min_level"] - BAND_BELOW, d["max_level"] + BAND_ABOVE)
            found = dungeon_creatures(npcs, r["areas"], band)
            names = encounters.get(name_key(d["name"]), frozenset())
            for area in sorted(r["areas"]):
                if not any(area in (n.get("areas") or ()) for n in npcs.values()):
                    report["warnings"].append(f"{key}: area {area} has no QuestieDB creature")
            if found:
                rows = mob_rows(found, r["trash"], names)
                entry.update(creatures=len(found), bosses=sum(is_boss(c, names) for c in found), trash=r["trash"],
                             mobs_elite=sum(n for _l, n, e in rows if e),
                             mobs_normal=sum(n for _l, n, e in rows if not e),
                             rough_kill_xp=rough_kill_xp(rows), mid_level=(d["min_level"] + d["max_level"]) // 2,
                             spawn_points=sum(c["points"] for c in found))
            else:
                report["without_mobs"][key] = "no hostile creature with a level in its areas"
        out[key] = {**d, "run": r["run"] * 60, "mobs": rows}
    return out, report
