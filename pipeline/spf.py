"""Shortest Path Forever (SPF) walking maps, read as data (never run) for pipeline/walk.py.

SPF (https://github.com/cjber/shortest-path-forever, Cillian Berragan, GPL-3.0-or-later) bakes the
WoW: Forever client's terrain with TrinityCore's tools into an 8-yard walk grid per continent. We
read a sparse checkout at a pinned commit (``data/vendor/spf/``, git-ignored, never committed):

* ``Nav/Nav<map>.lua`` and its parts: per ADT tile ("cluster") the ``grid`` (cell class and the
  8-direction outgoing steps), ``floor`` (extra layers, their steps, ledge drops, clearance) and
  ``terrain`` (which layer is the ground) streams; ``height``, ``ceiling`` and ``graph`` are not read.
* ``Data/RoadCells.lua``: road-texture coverage 0..63 per cell.
* ``Data/ZoneCells.lua``, ``Data/TownAreas.lua``, ``Data/Taxi.lua`` (its ``TaxiNodes``): the zone
  map under each 64-yard square, the client's own town ground around flight masters, and the
  flight masters' sides. pipeline/walk.py tags nodes with them.

Everything is parsed with regular expressions (the Nav and road strings) or in the empty-environment
lupa sandbox pipeline/poi.py uses (the small Data tables). The streams' layout is documented in
SPF's Nav file headers (format 4, graph format 1, floor format 1); ``read_map`` decodes it.

Gates (``SpfError``, the CLI exits 2): the checkout's commit, every read file's SHA-256 against
``pipeline/spf_pin.json``, the bake header (client build, format numbers, grid origin and size, the
stream counts) and the exact consumption of every decoded stream.
"""
from __future__ import annotations

import base64
import hashlib
from array import array
import json
import math
import os
import re
import subprocess
import zlib
from pathlib import Path

import lupa

PIN_FILE = Path(__file__).with_name("spf_pin.json")
REPO = "https://github.com/cjber/shortest-path-forever"
SPARSE = ("/Nav/", "/Data/RoadCells.lua", "/Data/ZoneCells.lua", "/Data/TownAreas.lua", "/Data/Taxi.lua",
          "/LICENSE", "/THIRD_PARTY.md")
MAPS = {0: "Eastern Kingdoms", 1: "Kalimdor", 2991: "Zephras Isle"}
TILE = 1600 / 3            # one ADT tile (SPF cluster), yards
CELLS = 67                 # cells per cluster side
FLOORS_MAX = 7             # extra layers per cell (measured: at most 7)

ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
B64 = {ord(c): i for i, c in enumerate(ALPHABET)}

# SPF's step directions (its "floor link direction order"): +x, -x, +y, -y, +x+y, +x-y, -x+y, -x-y.
DX = (1, -1, 0, 0, 1, 1, -1, -1)
DY = (0, 0, 1, -1, 1, -1, 1, -1)
DIRECTION = {(DX[d], DY[d]): d for d in range(8)}

WATER, GROUND = 2, 1


class SpfError(Exception):
    """SPF's files are missing, changed or not in the expected format."""


# ---------------------------------------------------------------- pin, fetch, hashes

def load_pin(path: Path = PIN_FILE) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def file_hashes(root: Path, files) -> dict[str, str]:
    out = {}
    for rel in files:
        p = Path(root) / rel
        if not p.is_file():
            raise SpfError(f"SPF file missing: {p} (run `python -m pipeline walk --fetch`)")
        out[rel] = hashlib.sha256(p.read_bytes()).hexdigest()
    return out


def no_lazy_fetch() -> dict:
    """The environment for git commands that must never fetch a missing blob from GitHub on their own
    (the checkout is blob-filtered: git >= 2.44 honours GIT_NO_LAZY_FETCH)."""
    return {**os.environ, "GIT_NO_LAZY_FETCH": "1"}


def checkout_commit(root: Path, run=subprocess.run) -> str | None:
    try:
        r = run(["git", "-C", str(root), "rev-parse", "HEAD"], capture_output=True, text=True, check=False,
                env=no_lazy_fetch())
    except OSError:
        return None
    return r.stdout.strip() or None if r.returncode == 0 else None


def check_pin(root: Path, pin: dict, run=subprocess.run) -> dict[str, str]:
    """The commit and every pinned file's SHA-256; SpfError naming what differs. Returns the hashes."""
    root = Path(root)
    commit = checkout_commit(root, run)
    if commit != pin["commit"]:
        raise SpfError(f"SPF checkout {root} is at {commit or 'no commit'}, the pin is {pin['commit']} "
                       "(run `python -m pipeline walk --fetch`)")
    hashes = file_hashes(root, sorted(pin["files"]))
    changed = sorted(f for f, h in hashes.items() if h != pin["files"][f])
    if changed:
        raise SpfError(f"SPF files differ from pipeline/spf_pin.json: {', '.join(changed)}")
    extra = sorted(str(p.relative_to(root)) for p in (root / "Nav").glob("Nav*.lua")
                   if str(p.relative_to(root)) not in pin["files"])
    if extra:
        raise SpfError(f"SPF has Nav files the pin does not list: {', '.join(extra)}")
    return hashes


def fetch(root: Path, commit: str, run=subprocess.run, log=print) -> None:
    """A sparse, shallow, blob-filtered checkout of SPF at `commit` into root (git-ignored). Every
    git call runs with GIT_NO_LAZY_FETCH=1 but the two that write the sparse paths (sparse-checkout,
    checkout): they alone fetch blobs, and only those of the files SPARSE names at the pinned commit."""
    root = Path(root)
    root.mkdir(parents=True, exist_ok=True)

    def git(*args, lazy=False):
        log("git " + " ".join(args))
        r = run(["git", "-C", str(root), *args], capture_output=True, text=True, check=False,
                env=None if lazy else no_lazy_fetch())
        if r.returncode != 0:
            raise SpfError(f"git {' '.join(args)} failed: {r.stderr.strip()}")
        return r.stdout

    if not (root / ".git").exists():
        git("init", "-q")
        git("remote", "add", "origin", REPO)
    git("sparse-checkout", "set", "--no-cone", *SPARSE, lazy=True)
    git("fetch", "--depth", "1", "--filter=blob:none", "origin", commit)
    git("checkout", "-q", "--detach", commit, lazy=True)


# ---------------------------------------------------------------- symbol helpers

def num(s: bytes, i: int, width: int) -> int:
    v = 0
    for j in range(i, i + width):
        v = v * 64 + B64[s[j]]
    return v


def _delta(s: bytes, pos: int) -> tuple[int, int]:
    """A delta: symbol 0-62, or 63 followed by delta - 63 in three symbols."""
    d = B64[s[pos]]
    if d == 63:
        return 63 + num(s, pos + 1, 3), pos + 4
    return d, pos + 1


# ---------------------------------------------------------------- Nav header and streams

_HEADER_INT = re.compile(r"^\s*(cx0|cy0|nx|ny|cells|format|graphFormat|floorFormat)\s*=\s*(-?\d+),", re.M)
_COUNTS = re.compile(r"^\s*counts\s*=\s*\{([^}]*)\}", re.M)
_SOURCE = re.compile(r"^-- Source: local (\S+ [\d.]+), TrinityCore ([0-9a-f]+), recipe ([0-9a-f]+)\.", re.M)
_PACKED = re.compile(r'^data\.packed\.(\w+)\[(\d+)\] = \{(.*)\}$')
_STRING = re.compile(r'"([^"]*)"')


def read_header(path: Path) -> dict:
    text = Path(path).read_text(encoding="utf-8")
    h = {k: int(v) for k, v in _HEADER_INT.findall(text)}
    m = _COUNTS.search(text)
    if m:
        h["counts"] = {k: int(v) for k, v in re.findall(r"(\w+)\s*=\s*(\d+)", m.group(1))}
    m = _SOURCE.search(text)
    if m:
        h["client"], h["trinitycore"], h["recipe"] = m.groups()
    return h


def check_header(map_id: int, header: dict, expected: dict) -> None:
    for key, want in expected.items():
        if header.get(key) != want:
            raise SpfError(f"SPF Nav{map_id}.lua: {key} is {header.get(key)!r}, expected {want!r}")


def read_streams(root: Path, map_id: int, fields=("grid", "floor", "terrain")) -> dict[str, dict[int, bytes]]:
    """{field: {cluster k (0-based): decompressed stream}} from Nav<map>_*.lua."""
    out = {f: {} for f in fields}
    parts = sorted(Path(root, "Nav").glob(f"Nav{map_id}_*.lua"), key=lambda p: int(p.stem.split("_")[1]))
    for p in parts:
        with p.open(encoding="utf-8") as fh:
            for line in fh:
                m = _PACKED.match(line.rstrip("\n"))
                if not m or m.group(1) not in out:
                    continue
                chunks = _STRING.findall(m.group(3))
                try:
                    out[m.group(1)][int(m.group(2)) - 1] = b"".join(
                        zlib.decompress(base64.b64decode(c)) for c in chunks)
                except (ValueError, zlib.error) as e:
                    raise SpfError(f"{p.name}: undecodable {m.group(1)}[{m.group(2)}]: {e}") from e
    return out


# ---------------------------------------------------------------- stream decoders

def decode_grid(s: bytes, n_cells: int) -> tuple[bytes, bytes]:
    """grid stream -> (value per cell: 0 blocked, 1 ground, 2 water; outgoing base-to-base step mask)."""
    count = B64[s[0]]
    palette = [num(s, 1 + 2 * e, 2) for e in range(count)]
    vals, masks = bytearray(), bytearray()
    i, code = 1 + 2 * count, 0
    while i < len(s):
        sym = B64[s[i]]
        i += 1
        if sym >= 48:
            vals.extend(bytes([code >> 8]) * (sym - 47))
            masks.extend(bytes([code & 255]) * (sym - 47))
            continue
        if sym == 47:
            code, i = num(s, i, 2), i + 2
        else:
            code = palette[sym]
        vals.append(code >> 8)
        masks.append(code & 255)
    if len(vals) != n_cells:
        raise SpfError(f"grid stream holds {len(vals)} cells, expected {n_cells}")
    return bytes(vals), bytes(masks)


def decode_terrain(s: bytes | None) -> dict[int, int | bool]:
    """terrain stream -> {local cell: ground layer (1..63, the ith floor) or False (no ground)}."""
    out = {}
    cell, pos = -1, 0
    while s and pos < len(s):
        sym = B64[s[pos]]
        pos += 1
        if sym < 63:
            cell += sym + 1
        else:
            cell += 64 + num(s, pos, 3)
            pos += 3
        layer = B64[s[pos]]
        pos += 1
        out[cell] = False if layer == 63 else layer + 1
    return out


class Floors:
    """A cluster's floor stream (format 4, floor format 1), decoded.

    Floor node f (0-based) stands on local cell at[f] with class fval[f]; first[cell] is the cell's
    first floor node and count[cell] how many it has (its layers 1..count, lowest first). links(n) are
    the directed steps out of node n (n < cells*cells: a base cell; else cells*cells + f), as
    (dx, dy, layer, cost): the cell offset, the landing layer (0 the base, i the ith floor) and the
    drop's yards (0 for a step). Clearance says which steps have no straight dry segment."""

    def __init__(self, s: bytes | None, C: int = CELLS):
        self.C, self.N = C, C * C
        self.at, self.fval, self.first, self.count = [], bytearray(), {}, {}
        self._pending: dict[int, list] = {}
        self.planes = self.wet = None
        self.records: dict[tuple[int, int], int] = {}
        self.index, self.packed = array("I"), array("q")
        if s:
            self._decode(s)
            self._compact()

    def _link(self, node, dx, dy, layer, cost=0):
        self._pending.setdefault(node, []).append((((dx + 8) * 64 + dy + 8) * 64 + layer) * 2048 + cost)

    def _compact(self) -> None:
        """The links as flat arrays: node n's are packed[index[n]:index[n + 1]] (memory: a map holds
        millions of them)."""
        last = self.N + len(self.at)
        at = 0
        for n in range(last):
            self.index.append(at)
            for v in self._pending.get(n, ()):
                self.packed.append(v)
                at += 1
        self.index.append(at)
        self._pending = {}

    def links(self, node: int):
        """The directed steps out of node: (dx, dy, layer, cost) each."""
        if node + 1 >= len(self.index):
            return
        for i in range(self.index[node], self.index[node + 1]):
            v = self.packed[i]
            yield (v >> 23) - 8, (v >> 17 & 63) - 8, v >> 11 & 63, v & 2047

    def _decode(self, s: bytes) -> None:
        C, N = self.C, self.N
        pos, lc, masks = 3, 0, {}
        for f in range(num(s, 0, 3)):       # [cell delta, value(1), height(2), mask(2)]
            d, pos = _delta(s, pos)
            lc += d
            self.at.append(lc)
            self.fval.append(B64[s[pos]])
            self.first.setdefault(lc, f)
            self.count[lc] = self.count.get(lc, 0) + 1
            masks[N + f] = num(s, pos + 3, 2)
            pos += 5
        last = N + len(self.at)
        bases, node = [], 0
        count, pos = num(s, pos, 3), pos + 3
        for _ in range(count):
            d, pos = _delta(s, pos)
            node += d
            bases.append(node)
            masks[node] = num(s, pos, 2)
            pos += 2
        override, override_end = pos + 3, pos + 3 + num(s, pos, 3)
        pos = override_end
        state = {"pos": pos, "override": override, "next": 0, "ordinal": 0}

        def advance():
            if state["override"] >= override_end:
                state["next"] = math.inf
                return
            d, state["override"] = _delta(s, state["override"])
            state["next"] += d

        def landing(frm, dx, dy, p):
            layers = B64[s[p]]
            p += 1
            if layers == 0:
                n = num(s, p, 2)
                p += 2
                for _ in range(n):
                    self._link(frm, dx, dy, B64[s[p]])
                    p += 1
                return p
            layer = 0
            while layers:
                if layers & 1:
                    self._link(frm, dx, dy, layer)
                layer, layers = layer + 1, layers >> 1
            return p

        def directed(frm):
            bits = masks.get(frm, 0)
            cell = frm if frm < N else self.at[frm - N]
            x, y = divmod(cell, C)
            for d in range(8):
                if not bits >> d & 1:
                    continue
                dx, dy, layer = DX[d], DY[d], None
                tx, ty = x + dx, y + dy
                if 0 <= tx < C and 0 <= ty < C:
                    t = tx * C + ty
                    floors = self.count.get(t, 0)
                    if frm < N:
                        if floors == 1:
                            layer = 1       # base to a cell with one floor lands on it
                    elif floors == 0:
                        layer = 0           # a floor to a cell without floors lands on its base
                if layer is None:
                    state["pos"] = landing(frm, dx, dy, state["pos"])
                    continue
                state["ordinal"] += 1
                if state["ordinal"] == state["next"]:
                    state["override"] = landing(frm, dx, dy, state["override"])
                    advance()
                else:
                    self._link(frm, dx, dy, layer)

        advance()
        for frm in range(N, last):
            directed(frm)
        for b in bases:
            directed(b)
        if state["override"] != override_end:
            raise SpfError("floor stream: override landings not fully read")
        pos = state["pos"]
        drops, pos = num(s, pos, 3), pos + 3
        for _ in range(drops):
            node, cost = num(s, pos, 3), num(s, pos + 6, 2)
            self._link(node, B64[s[pos + 3]] - 8, B64[s[pos + 4]] - 8, B64[s[pos + 5]], cost % 2048)
            pos += 8
        self._clearance(s, pos, last)

    def _clearance(self, s: bytes, pos: int, last: int) -> None:
        if pos < len(s) and s[pos] == 126:              # "~": per-layer planes of raw byte masks
            rest = s[pos + 1:]
            stride = 2 * last + 1
            if len(rest) % stride:
                raise SpfError("floor stream: clearance planes do not fill their stride")
            self.planes = {rest[p]: rest[p + 1:p + 1 + last] for p in range(0, len(rest), stride)}
            return
        if pos < len(s) and s[pos] == 33:               # "!": base-layer masks, then records
            self.wet = s[pos + 1:pos + 1 + last]
            pos += 2 * last + 1
        node = 0
        while pos < len(s):
            d, pos = _delta(s, pos)
            node += d
            code = num(s, pos, 2)
            pos += 2
            if code // 64 < 8:                           # direction + 8: centre-line clearance only
                key = (node, code % 64)
                self.records[key] = self.records.get(key, 0) | 1 << (code // 64)

    def dry_blocked(self, node: int, direction: int, layer: int) -> bool:
        """The step has no straight dry segment (it crosses water), as SPF's dryBlocked (on centre)."""
        if self.planes is not None:
            plane = self.planes.get(layer)
            return plane is not None and bool(plane[node] >> direction & 1)
        if layer == 0 and self.wet is not None:
            return bool(self.wet[node] >> direction & 1)
        return bool(self.records.get((node, layer), 0) >> direction & 1)


# ---------------------------------------------------------------- road coverage

_ROAD_MAP = re.compile(r"^\t\[(\d+)\] = \{$")
_ROAD_ROW = re.compile(r'^\t\t\[(\d+)\] = "([^"]*)",$')


def read_roads(path: Path) -> dict[int, dict[int, bytes]]:
    """Data/RoadCells.lua -> {map: {cluster k: coverage per local cell (0..63)}}."""
    out, current = {}, None
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = _ROAD_MAP.match(line)
        if m:
            current = out.setdefault(int(m.group(1)), {})
            continue
        m = _ROAD_ROW.match(line)
        if m and current is not None:
            s = m.group(2).encode("ascii")
            cells, pos = bytearray(), 0
            while pos < len(s):
                run, cov = num(s, pos, 2), B64[s[pos + 2]]
                cells.extend(bytes([cov]) * run)
                pos += 3
            if len(cells) > CELLS * CELLS:
                raise SpfError(f"RoadCells: cluster {m.group(1)} has {len(cells)} cells")
            current[int(m.group(1)) - 1] = bytes(cells.ljust(CELLS * CELLS, b"\0"))
    return out


# ---------------------------------------------------------------- the fine walk grid of one map

class FineMap:
    """One continent's SPF walk grid. A fine node is key = global cell * 8 + surface, where the
    global cell is gx * GY + gy (gx along world x north, gy along world y west, from the grid's
    origin) and the surface is 0 for the base, i for the cell's ith floor. ``steps(key)`` lists the
    directed steps a walker takes from it, never onto or off water (class 2) or blocked ground."""

    def __init__(self, map_id: int, header: dict, streams: dict, roads: dict[int, bytes] | None = None):
        self.map_id = map_id
        self.C = C = header["cells"]
        self.N = C * C
        self.nx, self.ny, self.cx0, self.cy0 = header["nx"], header["ny"], header["cx0"], header["cy0"]
        self.GX, self.GY = self.nx * C, self.ny * C
        self.cs = TILE / C
        self.val = bytearray(self.GX * self.GY)
        self.mask = bytearray(self.GX * self.GY)
        self.road = bytearray(self.GX * self.GY)
        self.floors: dict[int, Floors] = {}
        self.ground: dict[int, dict] = {}
        self.clusters = sorted(streams["grid"])
        empty = Floors(None, C)
        for k in self.clusters:
            vals, masks = decode_grid(streams["grid"][k], self.N)
            road = (roads or {}).get(k)
            ox, oy = (k // self.ny) * C, (k % self.ny) * C
            for lx in range(C):
                g = (ox + lx) * self.GY + oy
                self.val[g:g + C] = vals[lx * C:lx * C + C]
                self.mask[g:g + C] = masks[lx * C:lx * C + C]
                if road:
                    self.road[g:g + C] = road[lx * C:lx * C + C]
            fl = streams["floor"].get(k)
            self.floors[k] = Floors(fl, C) if fl else empty
            self.ground[k] = decode_terrain(streams["terrain"].get(k))
        self._steps: dict[int, tuple] = {}

    # -- addressing
    def cluster_of(self, gx: int, gy: int) -> tuple[int, int]:
        C = self.C
        return (gx // C) * self.ny + gy // C, (gx % C) * C + gy % C

    def tile_of_cluster(self, k: int) -> tuple[int, int]:
        """The ADT tile (tx, ty) of cluster k: world x in [tx T, (tx + 1) T), y in [ty T, ...)."""
        return self.cx0 + k // self.ny, self.cy0 + k % self.ny

    def world(self, gx: float, gy: float) -> tuple[float, float]:
        """The world point (yards) of a (fractional) global cell position; cell centres at +0.5."""
        return self.cx0 * TILE + gx * self.cs, self.cy0 * TILE + gy * self.cs

    def surfaces(self, gc: int) -> int:
        """How many floors global cell gc has (its surfaces are 0..count)."""
        gx, gy = divmod(gc, self.GY)
        k, lc = self.cluster_of(gx, gy)
        fl = self.floors.get(k)
        return fl.count.get(lc, 0) if fl else 0

    def walkable(self, key: int) -> bool:
        gc, s = divmod(key, 8)
        if s == 0:
            return self.val[gc] == GROUND
        gx, gy = divmod(gc, self.GY)
        k, lc = self.cluster_of(gx, gy)
        fl = self.floors.get(k)
        if not fl or s > fl.count.get(lc, 0):
            return False
        return fl.fval[fl.first[lc] + s - 1] == GROUND

    def ground_layer(self, gc: int):
        """The surface that is the ground of cell gc (0 the base, i a floor), or False (none)."""
        gx, gy = divmod(gc, self.GY)
        k, lc = self.cluster_of(gx, gy)
        return self.ground.get(k, {}).get(lc, 0)

    def steps(self, key: int) -> tuple:
        """((target key, length in cells, wet), ...): the directed steps out of a walkable fine node. wet:
        the straight segment of the step is not dry (SPF draws no straight line over it; its own
        search still walks it, as we do)."""
        out = self._steps.get(key)
        if out is None:
            out = self._steps[key] = tuple(self._compute_steps(key))
        return out

    def clear_cache(self) -> None:
        self._steps.clear()

    def _compute_steps(self, key: int):
        if not self.walkable(key):
            return
        GX, GY, val = self.GX, self.GY, self.val
        gc, s = divmod(key, 8)
        gx, gy = divmod(gc, GY)
        k, lc = self.cluster_of(gx, gy)
        fl = self.floors.get(k)
        if s == 0:
            node, m = lc, self.mask[gc]
            for d in range(8):
                if m >> d & 1:
                    tx, ty = gx + DX[d], gy + DY[d]
                    if 0 <= tx < GX and 0 <= ty < GY and val[tx * GY + ty] == GROUND:
                        yield ((tx * GY + ty) * 8, 1.0 if d < 4 else math.sqrt(2),
                               bool(fl and fl.dry_blocked(node, d, 0)))
        else:
            node = self.N + fl.first[lc] + s - 1
        for dx, dy, layer, cost in (fl.links(node) if fl else ()):
            tx, ty = gx + dx, gy + dy
            if not (0 <= tx < GX and 0 <= ty < GY):
                continue
            target = (tx * GY + ty) * 8 + layer
            if layer > FLOORS_MAX or not self.walkable(target):
                continue
            wet = cost == 0 and (dx or dy) and abs(dx) <= 1 and abs(dy) <= 1 \
                and fl.dry_blocked(node, DIRECTION[(dx, dy)], layer)
            yield target, math.hypot(dx, dy), bool(wet)


def read_map(root: Path, map_id: int, expected: dict, roads: dict | None = None) -> tuple[FineMap, dict]:
    """Gate the Nav header against `expected`, decode the map; (FineMap, header)."""
    header = read_header(Path(root, "Nav", f"Nav{map_id}.lua"))
    check_header(map_id, header, expected)
    streams = read_streams(root, map_id)
    for field in ("grid", "floor", "terrain"):
        if len(streams[field]) != header["counts"][field]:
            raise SpfError(f"Nav{map_id}: {len(streams[field])} {field} streams, the header counts "
                           f"{header['counts'][field]}")
    return FineMap(map_id, header, streams, roads), header


# ---------------------------------------------------------------- area data (zones, towns, flight masters)

_DATA_LUA = """
function(src, name, field)
  local ns = {}
  local f, err = load(src, "=" .. name, "t", {})
  if not f then error(err, 0) end
  f(nil, ns)
  return ns[field]
end
"""


def _lua_table(path: Path, field: str):
    src = Path(path).read_text(encoding="utf-8")
    src = src.replace("local ns = select(2, ...)", "local _, ns = ...")
    lua = lupa.LuaRuntime(register_eval=False, register_builtins=False)
    try:
        t = lua.eval(_DATA_LUA)(src, Path(path).name, field)
    except lupa.LuaError as e:
        raise SpfError(f"cannot read {path}: {e}") from e
    if lupa.lua_type(t) != "table":
        raise SpfError(f"{path} does not set ns.{field}")
    return t


def _s(v):
    return v.decode("utf-8") if isinstance(v, bytes) else v


def read_zone_cells(path: Path) -> dict[int, dict]:
    """Data/ZoneCells.lua -> {map: {"i0", "j0", "columns": [[(zone, count), ...], ...]}}: the zone
    uiMap of each 64-yard square, x-major columns of runs from row j0 up (zone 0: none)."""
    t = _lua_table(path, "ZoneCells")
    out = {}
    for m in t.keys():
        g = t[m]
        cols = [[(int(z), int(c)) for z, c in re.findall(r"(\d+) (\d+)", _s(g.columns[i]))]
                for i in range(1, len(g.columns) + 1)]
        out[int(m)] = {"i0": int(g.i0), "j0": int(g.j0), "columns": cols}
    return out


def read_town_areas(path: Path) -> dict[int, dict]:
    """Data/TownAreas.lua -> {flight master: {area, map, i0, j0, w, h, cells: set of chunk numbers}}
    (chunks of 100/3 yd, x-major from (i0, j0), six bits per base64 symbol)."""
    t = _lua_table(path, "TownAreas")
    out = {}
    for fm in t.keys():
        a = t[fm]
        cells, bit = set(), 0
        for ch in _s(a.cells):
            v = ALPHABET.index(ch)
            for b in range(5, -1, -1):
                if v >> b & 1:
                    cells.add(bit)
                bit += 1
        out[int(fm)] = {"area": int(a.area), "map": int(a.map), "i0": int(a.i0), "j0": int(a.j0),
                        "w": int(a.w), "h": int(a.h), "cells": cells}
    return out


def read_taxi_nodes(path: Path) -> dict[int, dict]:
    """Data/Taxi.lua's TaxiNodes -> {flight master: {map, x, y, name, faction}} (faction may be None)."""
    t = _lua_table(path, "TaxiNodes")
    return {int(i): {"map": int(n.map), "x": float(n.x), "y": float(n.y), "name": _s(n.name),
                     "faction": _s(n.faction)} for i, n in ((k, t[k]) for k in t.keys())}
