"""Where a character sells and repairs (`python -m pipeline vendors`): Data/Vendors.lua.

The guide stops at a vendor when the bags are nearly full, and at one who repairs when the gear is
worn (1.11.0; the owner, 2026-12-13). QuestieDB Forever marks them: an NPC with the VENDOR flag
(npcFlags), friendly to a faction, with a spawn; the REPAIR flag says it repairs. One point per
vendor (its first spawn), packed as one string per map so the addon keeps no table of them until
it reads a map's (Core/DB.lua vendors):

    ns.Data.vendors = { format = 1, [uiMapID] = "<id>\t<faction>\t<repairs>\t<x>\t<y>\t<name>\n...", ... }

faction: 1 Alliance, 2 Horde, 3 both. repairs: 1 or 0.
"""
from __future__ import annotations

import sys
from pathlib import Path

from pipeline.common import write_json_atomic, write_text_atomic

FORMAT = 1
FACTION = {"A": 1, "H": 2, "AH": 3}
SIZE_LIMIT = 120_000  # bytes, Data/Vendors.lua
HEADER = ("-- Where a character sells and repairs, from QuestieDB {tag} Forever (GPL-3.0): the NPCs flagged as\n"
          "-- vendors, one point each. Written by pipeline/vendors.py. Do not edit.")


def _num(v: float) -> str:
    s = f"{v:.1f}"
    return s[:-2] if s.endswith(".0") else s


def vendors_of(npcs: dict, npc_spawns: dict, flags: dict) -> dict[int, list[tuple]]:
    """{uiMapID: [(npc id, faction, repairs 0|1, x, y, name), ...]} in map and NPC id order."""
    vendor, repair = flags.get("VENDOR"), flags.get("REPAIR") or 0
    out: dict[int, list[tuple]] = {}
    if not vendor:
        return out
    for nid in sorted(npcs):
        n = npcs[nid]
        bits, faction = n.get("flags") or 0, FACTION.get(n.get("friendly") or "")
        spawns = npc_spawns.get(nid) or []
        name = n.get("name")
        if bits & vendor and faction and spawns and name and "\t" not in name and "\n" not in name:
            s = spawns[0]
            out.setdefault(int(s["map_id"]), []).append(
                (nid, faction, 1 if bits & repair else 0, float(s["x"]), float(s["y"]), name))
    return dict(sorted(out.items()))


def vendors_text(data: dict[int, list[tuple]], header: str) -> str:
    lines = [header.rstrip("\n"), "local _, ns = ...", "ns.Data = ns.Data or {}", f"ns.Data.vendors = {{ format = {FORMAT},"]
    for m, rows in data.items():
        packed = "\\n".join("\\t".join([str(i), str(f), str(r), _num(x), _num(y), name.replace("\\", "\\\\").replace('"', '\\"')])
                            for i, f, r, x, y, name in rows)
        lines.append(f'  [{m}] = "{packed}",')
    lines.append("}")
    return "\n".join(lines) + "\n"


def run(args, log=print) -> int:
    """python -m pipeline vendors. 0 on success, 2 on a missing input or a failed gate."""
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
        data = vendors_of(qdb.npcs or {}, qdb.npc_spawns or {}, qdb.npc_flags or {})
        text = vendors_text(data, HEADER.format(tag=tag))
        size = len(text.encode("utf-8"))
        rows = [r for v in data.values() for r in v]
        report = {"questiedb": tag, "bytes": size, "maps": len(data), "vendors": len(rows),
                  "repairers": sum(r[2] for r in rows)}
        write_json_atomic(report_path, report)
        if not rows:
            raise ValueError("no vendor found (QuestieDB's npcFlags not read?)")
        if size > SIZE_LIMIT:
            raise ValueError(f"Data/Vendors.lua would be {size} bytes, over the {SIZE_LIMIT} byte gate (nothing written)")
        write_text_atomic(out_dir / "Vendors.lua", text)
    except (OSError, ValueError, KeyError) as e:
        print(f"vendors: {e}", file=sys.stderr)
        return 2
    log(f"vendors: {report['vendors']} vendors ({report['repairers']} repair) on {report['maps']} maps, "
        f"{report['bytes']} bytes -> {out_dir / 'Vendors.lua'}")
    return 0
