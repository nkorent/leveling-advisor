"""Where each class trains (`python -m pipeline trainers`): Data/Trainers.lua.

The Advisor Leveling Guide (1.8.0) sends a character to their class trainer. QuestieDB Forever names
them: an NPC whose sub name is "<Class> Trainer" (npcKeys subName), friendly to a faction, with a
spawn. One point per trainer (its first spawn), packed as one string per class so the addon keeps
no table of them until it reads one (Core/DB.lua trainers):

    ns.Data.trainers = { format = 1, WARRIOR = "<id>\t<faction>\t<map>\t<x>\t<y>\t<name>\n...", ... }

faction: 1 Alliance, 2 Horde, 3 both. A trainer in an instance or without a usable spawn is left out.
"""
from __future__ import annotations

import sys
from pathlib import Path

from pipeline.common import write_json_atomic, write_text_atomic

FORMAT = 1
CLASSES = ("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID")
FACTION = {"A": 1, "H": 2, "AH": 3}
HEADER = ("-- Where each class trains, from QuestieDB {tag} Forever (GPL-3.0): the NPCs titled \"<Class> Trainer\",\n"
          "-- one point each. Written by pipeline/trainers.py. Do not edit.")


def _num(v: float) -> str:
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def trainers_of(npcs: dict, npc_spawns: dict) -> dict[str, list[tuple]]:
    """{CLASS: [(npc id, faction, map, x, y, name), ...]} in ascending NPC id."""
    titles = {f"{c.title()} Trainer": c for c in CLASSES}
    out: dict[str, list[tuple]] = {c: [] for c in CLASSES}
    for nid in sorted(npcs):
        n = npcs[nid]
        cls, faction = titles.get(n.get("sub_name") or ""), FACTION.get(n.get("friendly") or "")
        spawns = npc_spawns.get(nid) or []
        name = n.get("name")
        if cls and faction and spawns and name and "\t" not in name and "\n" not in name:
            s = spawns[0]
            out[cls].append((nid, faction, int(s["map_id"]), float(s["x"]), float(s["y"]), name))
    return out


def trainers_text(data: dict[str, list[tuple]], header: str) -> str:
    lines = [header.rstrip("\n"), "local _, ns = ...", "ns.Data = ns.Data or {}", f"ns.Data.trainers = {{ format = {FORMAT},"]
    for cls in CLASSES:
        rows = "\\n".join("\\t".join([str(i), str(f), str(m), _num(x), _num(y), name.replace("\\", "\\\\").replace('"', '\\"')])
                          for i, f, m, x, y, name in data.get(cls) or [])
        lines.append(f'  {cls} = "{rows}",')
    lines.append("}")
    return "\n".join(lines) + "\n"


def run(args, log=print) -> int:
    """python -m pipeline trainers. 0 on success, 2 on a missing input."""
    from pipeline.questiedb import load_questiedb
    out_dir, report_path = Path(args.out), Path(args.report)
    try:
        version = Path(args.questiedb).parent / "QUESTIE_VERSION"
        tag = "(version unknown)"
        if version.is_file():
            for line in version.read_text(encoding="utf-8").splitlines():
                if line.startswith("tag:"):
                    tag = line.split(":", 1)[1].strip()
        qdb = load_questiedb(Path(args.questiedb), Path(args.questie_blacklist))
        data = trainers_of(qdb.npcs or {}, qdb.npc_spawns or {})
        text = trainers_text(data, HEADER.format(tag=tag))
        report = {"questiedb": tag, "bytes": len(text.encode("utf-8")), "trainers": {c: len(v) for c, v in data.items()}}
        write_json_atomic(report_path, report)
        write_text_atomic(out_dir / "Trainers.lua", text)
    except (OSError, ValueError, KeyError) as e:
        print(f"trainers: {e}", file=sys.stderr)
        return 2
    log(f"trainers: {sum(report['trainers'].values())} trainers, {report['bytes']} bytes -> {out_dir / 'Trainers.lua'}")
    return 0
