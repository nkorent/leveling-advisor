"""Fixed leveling guides (`python -m pipeline guides`): Data/Guides.lua.

The "optimised leveling guide" (1.9.0) leads a character along a fixed, hand-checked order of
steps instead of the live recommendation. The order comes from Questfarer
(https://github.com/slimbozs/Questfarer, ORF Studio, GPL-3.0), a step-by-step guide written for
WoW: Forever: its generated guide files (`Questfarer/Guides/*.lua`) are read as data at a pinned
commit from `data/vendor/questfarer/` (git-ignored, never committed), never run in the game and
never loaded as an addon. Only the order is taken: which quest to accept, do and hand in, the spot
a guide names for an objective, the level a part asks for, the flight masters and inns it stops
at. Names, objectives, rewards and travel are our own data's and engine's.

Each guide file calls `QF:RegisterGuide({...})` once; the files are run in an empty lupa sandbox
whose only global-free input is a stub of that one call (as pipeline/poi.py reads its tables).

    ns.Data.guides = { format = 1, source = "...", commit = "...",
      list = { { name, faction, races, lo, hi, map, next, side, class, chain, steps }, ... } }

`steps` is one string per guide (decoded only for the guide a character follows: Core/DB.lua),
one step per line, tab separated:

    kind  ids  x  y  map  classes  races  flags  text

kind: a accept, c complete, t turn in, l level (ids = the level), f get the flight path,
h set the hearthstone (text = the place's name). ids: quest IDs joined by "+". map: empty for the
guide's own. classes, races: comma lists the step is for (empty: everyone). flags: o optional,
e elite. Steps our engine does itself are left out: flights, hearthing, notes on the way, class
training, shopping.
"""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import lupa

from pipeline.common import write_json_atomic, write_text_atomic

FORMAT = 1
REPO = "https://github.com/slimbozs/Questfarer"
COMMIT = "e468acadaa35bdf3b009de75be8a356e240082f7"
QUEST_KINDS = (("accept", "a"), ("complete", "c"), ("turnin", "t"))
PLACE_KINDS = (("getfp", "f"), ("sethearth", "h"))
SKIPPED = ("fly", "hearth", "note", "train", "buy", "go")
HEADER = ("-- Fixed leveling guides: the order of steps from Questfarer ({commit}, GPL-3.0,\n"
          "-- https://github.com/slimbozs/Questfarer, ORF Studio), read as data. Names, objectives and travel\n"
          "-- are this addon's own. Written by pipeline/guides.py. Do not edit.")


class GuidesError(Exception):
    """The Questfarer checkout is missing, at another commit or not in the expected format."""


def _num(v) -> str:
    s = f"{float(v):.1f}"
    return s[:-2] if s.endswith(".0") else s


def _list(v) -> list:
    """A Lua value that is one item or an array of them, as a Python list."""
    if v is None:
        return []
    if lupa.lua_type(v) == "table":
        return [v[i] for i in range(1, len(v) + 1)]
    return [v]


def read_guides(guides_dir: Path) -> list[dict]:
    """Every guide the files under guides_dir register, as plain dicts (steps: list of dicts)."""
    files = sorted(guides_dir.glob("*.lua"))
    if not files:
        raise GuidesError(f"no guide files in {guides_dir}")
    out = []
    for path in files:
        lua = lupa.LuaRuntime(unpack_returned_tuples=True, register_eval=False, register_builtins=False)
        got = []
        stub = lua.eval("function(add) local QF = {} function QF:RegisterGuide(t) add(t) end return { QF = QF } end")
        ns = stub(got.append)
        chunk = lua.eval("function(src, env) local f = load(src, 'guide', 't', env) return f end")
        fn = chunk(path.read_text(encoding="utf-8"), lua.table())
        if fn is None:
            raise GuidesError(f"{path.name}: not loadable")
        fn(None, ns)
        for t in got:
            out.append(_guide(t, path.name))
    return out


def _guide(t, file: str) -> dict:
    name = t["name"]
    if not isinstance(name, str) or t["steps"] is None:
        raise GuidesError(f"{file}: a guide without a name or steps")
    steps = []
    for s in _list(t["steps"]):
        step = _step(s)
        if step:
            steps.append(step)
    return {
        "name": name, "file": file, "faction": t["faction"], "races": [str(r) for r in _list(t["races"])],
        "lo": int(t["minLevel"]), "hi": int(t["maxLevel"]), "map": int(t["map"]), "next": t["next"],
        "side": bool(t["side"]), "class": t["class"], "chain": t["chain"], "steps": steps,
    }


def _step(s) -> dict | None:
    def common(kind, ids, text=""):
        flags = ("o" if s["optional"] is not None else "") + ("e" if s["elite"] else "")
        return {"kind": kind, "ids": ids, "x": s["x"], "y": s["y"], "map": s["map"],
                "classes": [str(c) for c in _list(s["class"])], "races": [str(r) for r in _list(s["race"])],
                "flags": flags, "text": text}
    for key, kind in QUEST_KINDS:
        if s[key] is not None:
            return common(kind, [int(i) for i in _list(s[key])])
    if s["level"] is not None:
        return common("l", [int(s["level"])])
    for key, kind in PLACE_KINDS:
        if s[key] is not None:
            return common(kind, [], str(s[key]))
    for key in SKIPPED:
        if s[key] is not None:
            return None
    raise GuidesError("a step of an unknown kind")


def encode_steps(steps: list[dict]) -> str:
    lines = []
    for s in steps:
        text = s["text"].replace("\t", " ").replace("\n", " ")
        lines.append("\t".join((
            s["kind"], "+".join(str(i) for i in s["ids"]),
            "" if s["x"] is None else _num(s["x"]), "" if s["y"] is None else _num(s["y"]),
            "" if s["map"] is None else str(int(s["map"])),
            ",".join(s["classes"]), ",".join(s["races"]), s["flags"], text)))
    return "\n".join(lines)


def _lua_string(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t") + '"'


def guides_text(guides: list[dict], commit: str) -> str:
    lines = [HEADER.format(commit=commit[:12]), "local _, ns = ...", "ns.Data = ns.Data or {}",
             f"ns.Data.guides = {{ format = {FORMAT}, source = {_lua_string(REPO)}, commit = {_lua_string(commit)},",
             "  list = {"]
    for g in guides:
        parts = [f"name = {_lua_string(g['name'])}", f"faction = {_lua_string(g['faction'])}"]
        if g["races"]:
            parts.append("races = { " + ", ".join(_lua_string(r) for r in g["races"]) + " }")
        parts += [f"lo = {g['lo']}", f"hi = {g['hi']}", f"map = {g['map']}"]
        if g["next"]:
            parts.append(f"next = {_lua_string(g['next'])}")
        if g["side"]:
            parts.append("side = true")
        if g["class"]:
            parts.append(f"class = {_lua_string(g['class'])}")
        if g["chain"]:
            parts.append(f"chain = {_lua_string(g['chain'])}")
        parts.append(f"steps = {_lua_string(encode_steps(g['steps']))}")
        lines.append("    { " + ", ".join(parts) + " },")
    lines += ["  },", "}"]
    return "\n".join(lines) + "\n"


def checkout_commit(root: Path) -> str:
    try:
        return subprocess.run(["git", "-C", str(root), "rev-parse", "HEAD"], check=True, capture_output=True,
                              text=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError) as e:
        raise GuidesError(f"{root} is not a git checkout of {REPO}: {e}") from e


def report_of(guides: list[dict]) -> dict:
    kinds: dict[str, int] = {}
    quests = set()
    for g in guides:
        for s in g["steps"]:
            kinds[s["kind"]] = kinds.get(s["kind"], 0) + 1
            if s["kind"] in "act":
                quests.update(s["ids"])
    return {"guides": len(guides), "side": sum(1 for g in guides if g["side"]), "steps": kinds,
            "quests": len(quests)}


def run(args, log=print) -> int:
    root = Path(args.questfarer)
    try:
        commit = checkout_commit(root)
        if commit != COMMIT:
            raise GuidesError(f"{root} is at {commit}, the pin is {COMMIT}")
        guides = read_guides(root / "Questfarer" / "Guides")
    except GuidesError as e:
        print(f"guides: {e}", file=sys.stderr)
        return 2
    out_dir = Path(args.out)
    write_text_atomic(out_dir / "Guides.lua", guides_text(guides, commit))
    report = report_of(guides)
    write_json_atomic(Path(args.report), report)
    log(f"guides: {report['guides']} guides ({report['side']} side), {report['quests']} quests, steps {report['steps']}")
    return 0
