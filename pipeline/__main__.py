"""CLI:
  python -m pipeline crawl [--max N] [--refresh-lists] [--reparse] [--out DIR] [--cache DIR]
  python -m pipeline crawl --dungeons [--max N] [--refresh-lists] [--out DIR] [--cache DIR]   # dungeon list + pages only
  python -m pipeline dungeon-quests [--oog DIR] [--curated DIR] [--report FILE]   # pages -> dungeons.quests.generated.toml
  python -m pipeline census [--input FILE] [--out FILE]
  python -m pipeline import-recorder <file-or-> [--out DIR]
  python -m pipeline build [--provisional] [--without SOURCE ...] [--recorder DIR] [--oog DIR] [--questiedb DIR]
                           [--questie-blacklist FILE] [--curated DIR] [--census FILE] [--levels FILE]
                           [--places FILE] [--out DIR] [--report FILE]
  python -m pipeline poi [--openmap PATH] [--census FILE] [--curated DIR] [--problems FILE]
  python -m pipeline walk [--fetch] [--spf DIR] [--maps MAP ...] [--workers N] [--data DIR] [--census FILE]
                          [--out DIR] [--report FILE]
  python -m pipeline walk --sample-fixture FILE   # the Lua specs' sample tiles (spec/fixtures/walk_sample.lua)
  python -m pipeline passes [--spf DIR] [--data DIR] [--census FILE] [--out DIR] [--report FILE]
  python -m pipeline trainers [--questiedb DIR] [--questie-blacklist FILE] [--out DIR] [--report FILE]
  python -m pipeline vendors [--questiedb DIR] [--questie-blacklist FILE] [--out DIR] [--report FILE]
  python -m pipeline guides [--questfarer DIR] [--out DIR] [--report FILE]
  python -m pipeline spawns [--data DIR] [--questiedb DIR] [--questie-blacklist FILE] [--out DIR] [--report FILE]
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

from pipeline.build import run as run_build
from pipeline.census import load_census
from pipeline.crawl import crawl_dungeons, crawl_outofgames
from pipeline.common import write_json_atomic
from pipeline.fetch import USER_AGENT, PoliteFetcher
from pipeline.httpfetch import make_http_get
from pipeline.merge import REMOVABLE_SOURCES
from pipeline.poi import run as run_poi
from pipeline.recorder_import import cmd_import_recorder
from pipeline.robots import RobotsRules
from pipeline.walk import WALK_SOURCE

PRODUCT_TOKEN = "LevelingAdvisorDataBuilder"
ROBOTS_URL = "https://outof.games/robots.txt"


def cmd_crawl(args) -> int:
    cache = Path(args.cache)
    log = lambda m: print(m, flush=True)  # noqa: E731
    if args.reparse and not args.refresh_lists:
        # offline: the cached HTML only, no request at all (not even robots.txt)
        fetcher = PoliteFetcher.offline(cache)
        if args.dungeons:
            result = crawl_dungeons(fetcher, Path(args.out), log=log, max_dungeons=args.max)
        else:
            result = crawl_outofgames(fetcher, Path(args.out), max_quests=args.max, log=log,
                                      refresh_lists=False, reparse=True)
        print(result, flush=True)
        return _crawl_exit(result, args)
    http_get = make_http_get(timeout=30)
    print(f"GET {ROBOTS_URL}", flush=True)
    robots_started = time.monotonic()   # PoliteFetcher's default clock
    try:
        status, text = http_get(ROBOTS_URL, {"User-Agent": USER_AGENT})
    except Exception as e:  # noqa: BLE001
        print(f"robots.txt request failed: {e}", file=sys.stderr)
        return 2
    if status != 200:
        print(f"robots.txt returned HTTP {status}; refusing to crawl", file=sys.stderr)
        return 2
    robots_path = cache / "outof.games" / "robots.txt"
    robots_path.parent.mkdir(parents=True, exist_ok=True)
    robots_path.write_text(text, encoding="utf-8")
    robots = RobotsRules.parse(text, agent=PRODUCT_TOKEN)

    fetcher = PoliteFetcher(cache, robots, http_get)
    # robots.txt was a request too: the first crawl request waits min_interval after it.
    fetcher.note_request(robots_started)
    if args.dungeons:
        result = crawl_dungeons(fetcher, Path(args.out), log=log, refresh_lists=args.refresh_lists,
                                max_dungeons=args.max)
    else:
        result = crawl_outofgames(fetcher, Path(args.out), max_quests=args.max, log=log,
                                  refresh_lists=args.refresh_lists, reparse=args.reparse)
    print(result, flush=True)
    return _crawl_exit(result, args)


def _crawl_exit(result: dict, args) -> int:
    if result.get("list_failed"):
        what = "dungeon list page" if args.dungeons else "quest list page 1"
        print(f"{what} failed or listed nothing; the crawl is incomplete", file=sys.stderr)
        return 2
    return 0


def cmd_dungeon_quests(args) -> int:
    from pipeline.curated import read_toml
    from pipeline.dungeon_quests import build_quest_lists, write_quests_toml
    oog, curated = Path(args.oog), Path(args.curated)
    files = sorted((oog / "dungeons").glob("*.json"))
    if not files:
        print(f"dungeon-quests: no dungeon pages in {oog / 'dungeons'} (run: crawl --dungeons)", file=sys.stderr)
        return 2
    pages = []
    for p in files:
        try:
            page = json.loads(p.read_text(encoding="utf-8"))
        except (OSError, ValueError) as e:     # JSONDecodeError and UnicodeDecodeError are ValueErrors
            print(f"dungeon-quests: cannot read {p}: {e}", file=sys.stderr)
            return 2
        if not (isinstance(page, dict) and isinstance(page.get("name"), str)
                and isinstance(page.get("quest_ids"), list)):
            print(f"dungeon-quests: {p} is not a dungeon page (needs a name and quest_ids); "
                  "run: crawl --dungeons --reparse", file=sys.stderr)
            return 2
        pages.append(page)
    try:
        dungeons = read_toml(curated / "dungeons.generated.toml").get("dungeons") or {}
    except (OSError, ValueError) as e:
        print(f"dungeon-quests: cannot read dungeons.generated.toml: {e} (run: poi)", file=sys.stderr)
        return 2
    known = {int(p.stem) for p in (oog / "quests").glob("*.json") if p.stem.isdigit()}
    lists, report = build_quest_lists(pages, dungeons, known)
    write_quests_toml(lists, curated / "dungeons.quests.generated.toml")
    report_path = Path(args.report)
    write_json_atomic(report_path, report, sort_keys=True)
    print(f"dungeon-quests: {len(pages)} pages, {len(lists)} dungeons with a list, "
          f"{len(report['unmatched_pages'])} unmatched pages, {len(report['zero_quests'])} with 0 quests, "
          f"{len(report['ambiguous_wing'])} ambiguous-wing pages -> {report_path}", flush=True)
    return 0


def cmd_build(args) -> int:
    return run_build(args, log=lambda m: print(m, flush=True))


def cmd_poi(args) -> int:
    return run_poi(args, log=lambda m: print(m, flush=True))


def cmd_walk(args) -> int:
    from pipeline import walk
    if args.sample_fixture:
        walk.write_sample_fixture(Path(args.sample_fixture))
        print(f"walk: sample fixture -> {args.sample_fixture}", flush=True)
        return 0
    return walk.run(args, log=lambda m: print(m, flush=True))


def cmd_passes(args) -> int:
    from pipeline import passes
    return passes.run(args, log=lambda m: print(m, flush=True))


def cmd_trainers(args) -> int:
    from pipeline import trainers
    return trainers.run(args, log=lambda m: print(m, flush=True))


def cmd_vendors(args) -> int:
    from pipeline import vendors
    return vendors.run(args, log=lambda m: print(m, flush=True))


def cmd_guides(args) -> int:
    from pipeline import guides
    return guides.run(args, log=lambda m: print(m, flush=True))


def cmd_spawns(args) -> int:
    from pipeline import spawns
    return spawns.run(args, log=lambda m: print(m, flush=True))


def cmd_census(args) -> int:
    src = Path(args.input)
    if not src.is_file():
        print(f"census: input not found: {src} (run the diagnostic addon in-game, then copy its "
              "LevelingAdvisorDiag.lua SavedVariables file there)", file=sys.stderr)
        return 2
    try:
        census = load_census(src)
    except ValueError as e:
        print(f"census: {e}", file=sys.stderr)
        return 2
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    write_json_atomic(out, census)
    maps = census["maps"].values()
    continents = sum(1 for m in maps if m["mapType"] == 2)
    zones = sum(1 for m in maps if m["mapType"] == 3)
    print(f"census: {len(census['maps'])} maps, {continents} continents, {zones} zones, "
          f"{len(census['here'])} here records -> {out}", flush=True)
    return 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="pipeline")
    sub = ap.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("crawl", help="crawl outof.games quests and NPCs")
    c.add_argument("--max", type=int, default=None, help="stop after N quests (with --dungeons: after N dungeon pages)")
    c.add_argument("--dungeons", action="store_true",
                   help="crawl only the dungeon list and dungeon pages (no quests or NPCs)")
    c.add_argument("--refresh-lists", action="store_true",
                   help="request the list pages again (politely) so new quest ids are found; known pages stay cached")
    c.add_argument("--reparse", action="store_true",
                   help="rebuild the parsed JSON from the cached HTML; without --refresh-lists it makes no request")
    c.add_argument("--out", default="data/build/outofgames")
    c.add_argument("--cache", default="data/raw")
    c.set_defaults(func=cmd_crawl)

    dq = sub.add_parser("dungeon-quests", help="dungeon quest lists (data/curated/dungeons.quests.generated.toml) "
                                               "from the crawled dungeon pages")
    dq.add_argument("--oog", default="data/build/outofgames")
    dq.add_argument("--curated", default="data/curated")
    dq.add_argument("--report", default="data/build/dungeon-quests-report.json")
    dq.set_defaults(func=cmd_dungeon_quests)

    n = sub.add_parser("census", help="convert the in-game census SavedVariables into data/census/maps.json")
    n.add_argument("--input", default="data/census/LevelingAdvisorDiag.lua")
    n.add_argument("--out", default="data/census/maps.json")
    n.set_defaults(func=cmd_census)

    r = sub.add_parser("import-recorder", help="store recorder export strings (one per line) in data/recorder/")
    r.add_argument("file", help="file with one export per line, or - for stdin")
    r.add_argument("--out", default="data/recorder")
    r.set_defaults(func=cmd_import_recorder)

    b = sub.add_parser("build", help="build LevelingAdvisor/Data/*.lua and data/build/report.json")
    b.add_argument("--provisional", action="store_true",
                   help="build without the census and curated zones (zones from quest givers, no dungeons)")
    removable = sorted(REMOVABLE_SOURCES | {WALK_SOURCE})
    b.add_argument("--without", action="extend", nargs="+", default=[], choices=removable,
                   metavar="SOURCE", help=f"build without a source ({', '.join(removable)}); without spf the "
                                          "Walk*.lua files are written empty (no dots)")
    b.add_argument("--recorder", default=None, help="recorder export directory (optional)")
    b.add_argument("--oog", default="data/build/outofgames", help="crawl output directory")
    b.add_argument("--questiedb", default="data/vendor/QuestieDB", help="QuestieDB clone (Forever flavor is read)")
    b.add_argument("--questie-blacklist", default="data/vendor/Questie-master/Database/Corrections/QuestieQuestBlacklist.lua",
                   help="Questie master quest blacklist")
    b.add_argument("--curated", default="data/curated", help="directory with zones.toml and dungeons.toml")
    b.add_argument("--census", default="data/census/maps.json")
    b.add_argument("--levels", default="data/vendor/openmap/Levels.lua",
                   help="OpenMap Levels.lua (zone level ranges; zones.toml levels win, quest percentiles fill the rest)")
    b.add_argument("--places", default="data/vendor/openmap/Places.lua",
                   help="OpenMap Places.lua (the dungeons' encounter names: their bosses count once)")
    b.add_argument("--out", default="LevelingAdvisor/Data")
    b.add_argument("--report", default="data/build/report.json")
    b.set_defaults(func=cmd_build)

    p = sub.add_parser("poi", help="generate travel links and dungeon references from OpenMap and the census "
                                   "(data/curated/*.generated.toml)")
    p.add_argument("--openmap", default="data/vendor/openmap/Places.lua")
    p.add_argument("--census", default="data/census/maps.json")
    p.add_argument("--curated", default="data/curated",
                   help="zones.toml, openmap_zone_hints.toml and dungeons.toml (its keys are kept); "
                        "where the generated TOML files go")
    p.add_argument("--problems", default="data/build/poi-problems.json")
    p.set_defaults(func=cmd_poi)

    w = sub.add_parser("walk", help="the walk graph (LevelingAdvisor/Data/Walk*.lua) from Shortest Path Forever's "
                                    "walking maps (data/vendor/spf, see data/REFERENCE_SOURCES.md)")
    w.add_argument("--fetch", action="store_true",
                   help="first make the sparse, shallow checkout of SPF at the pinned commit (pipeline/spf_pin.json)")
    w.add_argument("--spf", default="data/vendor/spf", help="SPF checkout (git-ignored)")
    w.add_argument("--maps", nargs="+", choices=["0", "1", "2991"], default=None,
                   help="only these instance maps (a partial build, for trials)")
    w.add_argument("--workers", type=int, default=os.cpu_count() or 1, help="processes for the reduction")
    w.add_argument("--data", default="LevelingAdvisor/Data", help="our Data files (Zones.lua for the area levels; "
                                                                  "NPCs.lua and Quests.lua for the points that keep islets)")
    w.add_argument("--census", default="data/census/maps.json")
    w.add_argument("--out", default="LevelingAdvisor/Data")
    w.add_argument("--report", default="data/build/walk-report.json")
    w.add_argument("--sample-fixture", default=None, metavar="FILE",
                   help="write the Lua specs' sample tiles and their expected decoding to FILE, and stop")
    w.set_defaults(func=cmd_walk)

    s = sub.add_parser("passes", help="the passes between zones (LevelingAdvisor/Data/Passes.lua) from the shipped "
                                      "walk graph and SPF's zone map (see data/REFERENCE_SOURCES.md)")
    s.add_argument("--spf", default="data/vendor/spf", help="SPF checkout (git-ignored): Data/ZoneCells.lua, Data/Taxi.lua")
    s.add_argument("--data", default="LevelingAdvisor/Data", help="our Data files (Walk0.lua, Walk1.lua, Zones.lua)")
    s.add_argument("--census", default="data/census/maps.json")
    s.add_argument("--out", default="LevelingAdvisor/Data")
    s.add_argument("--report", default="data/build/passes-report.json")
    s.set_defaults(func=cmd_passes)

    sp = sub.add_parser("spawns", help="where the objects of the quests' objectives stand (LevelingAdvisor/Data/Spawns.lua) "
                                       "from QuestieDB's object spawns")
    sp.add_argument("--data", default="LevelingAdvisor/Data", help="our Data files (Quests.lua)")
    sp.add_argument("--questiedb", default="data/vendor/QuestieDB", help="QuestieDB clone (Forever flavor is read)")
    sp.add_argument("--questie-blacklist", default="data/vendor/Questie-master/Database/Corrections/QuestieQuestBlacklist.lua")
    sp.add_argument("--out", default="LevelingAdvisor/Data")
    sp.add_argument("--report", default="data/build/spawns-report.json")
    sp.set_defaults(func=cmd_spawns)
    tr = sub.add_parser("trainers", help="where each class trains (LevelingAdvisor/Data/Trainers.lua) from QuestieDB's NPCs")
    tr.add_argument("--questiedb", default="data/vendor/QuestieDB", help="QuestieDB clone (Forever flavor is read)")
    tr.add_argument("--questie-blacklist", default="data/vendor/Questie-master/Database/Corrections/QuestieQuestBlacklist.lua")
    tr.add_argument("--out", default="LevelingAdvisor/Data")
    tr.add_argument("--report", default="data/build/trainers-report.json")
    tr.set_defaults(func=cmd_trainers)
    vd = sub.add_parser("vendors", help="where a character sells and repairs (LevelingAdvisor/Data/Vendors.lua) from QuestieDB's NPCs")
    vd.add_argument("--questiedb", default="data/vendor/QuestieDB", help="QuestieDB clone (Forever flavor is read)")
    vd.add_argument("--questie-blacklist", default="data/vendor/Questie-master/Database/Corrections/QuestieQuestBlacklist.lua")
    vd.add_argument("--out", default="LevelingAdvisor/Data")
    vd.add_argument("--report", default="data/build/vendors-report.json")
    vd.set_defaults(func=cmd_vendors)
    gd = sub.add_parser("guides", help="fixed leveling guides (LevelingAdvisor/Data/Guides.lua) from Questfarer's guide files")
    gd.add_argument("--questfarer", default="data/vendor/questfarer", help="Questfarer clone at the pinned commit")
    gd.add_argument("--out", default="LevelingAdvisor/Data")
    gd.add_argument("--report", default="data/build/guides-report.json")
    gd.set_defaults(func=cmd_guides)
    args = ap.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
