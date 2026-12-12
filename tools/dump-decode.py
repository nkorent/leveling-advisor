#!/usr/bin/env python3
"""Decode an "/advisor dump" string (LA1Z: or LA1J:) into a Lua table for tools/dump-replay.lua.
Usage: tools/dump-decode.py <dump.txt> <out.lua>"""
import base64, json, sys, zlib


def decode(text):
    text = "".join(text.split())
    kind, _, body = text.partition(":")
    raw = base64.b64decode(body)
    if kind == "LA1Z":
        for wbits in (-15, 15, 31):
            try:
                raw = zlib.decompress(raw, wbits)
                break
            except zlib.error:
                continue
        else:
            raise SystemExit("dump-decode: cannot inflate the dump")
    elif kind != "LA1J":
        raise SystemExit("dump-decode: not a dump string")
    return json.loads(raw)


def lua(v, key=None):
    if isinstance(v, dict):
        items = []
        for k, x in v.items():
            name = "[%s]" % k if k.lstrip("-").isdigit() else "[%s]" % json.dumps(k)
            items.append("%s=%s" % (name, lua(x)))
        return "{" + ",".join(items) + "}"
    if isinstance(v, list):
        return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, bool):
        return "true" if v else "false"
    if v is None:
        return "nil"
    if isinstance(v, str):
        return json.dumps(v)
    return repr(v)


if __name__ == "__main__":
    src, out = sys.argv[1], sys.argv[2]
    with open(src, encoding="utf-8") as f:
        data = decode(f.read())
    with open(out, "w", encoding="utf-8") as f:
        f.write("return " + lua(data) + "\n")
    s = data.get("state", {})
    print("addon %s, level %s, map %s, %d finished, %d in log" % (
        data.get("addon"), s.get("level"), s.get("mapID"), len(s.get("completed", [])), len(s.get("log", {}))))
