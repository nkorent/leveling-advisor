"""Helpers and constants shared by the pipeline modules."""
from __future__ import annotations

import json
import os
from pathlib import Path

LINK_KINDS = ("walk", "boat", "zeppelin", "tram", "portal", "flight")
LINK_FACTIONS = ("Alliance", "Horde")


def is_number(v) -> bool:
    """An int or float, not a bool."""
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def write_text_atomic(path: Path, text: str) -> None:
    """Writes text to path through a temp file and os.replace, making the parent dir."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(text, encoding="utf-8")
    os.replace(tmp, path)


def write_json_atomic(path: Path, value, **dump_args) -> None:
    """JSON (ensure_ascii off, indent 1 unless dump_args say otherwise) written atomically."""
    dump_args.setdefault("indent", 1)
    dump_args.setdefault("ensure_ascii", False)
    write_text_atomic(path, json.dumps(value, **dump_args))
