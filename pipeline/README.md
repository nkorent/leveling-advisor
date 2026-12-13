# Data pipeline

Offline Python pipeline that politely crawls outof.games and generates the addon's Lua data.

Setup (from the repo root):

    python3.12 -m venv .venv
    .venv/bin/pip install --index-url https://pypi.org/simple requests==2.34.2 beautifulsoup4==4.15.0 lxml==6.1.3 lupa==2.8 pytest==9.2.0
    .venv/bin/pytest pipeline/tests -q

Dependencies install with `--index-url https://pypi.org/simple`.

Commands (from the repo root):

    .venv/bin/python -m pipeline crawl                  # outof.games -> data/build/outofgames/ (resumable)
    .venv/bin/python -m pipeline crawl --refresh-lists  # same, but list pages are requested again (new quest ids)
    .venv/bin/python -m pipeline crawl --reparse        # rebuild the parsed JSON from the cached HTML (offline)
    .venv/bin/python -m pipeline crawl --dungeons       # the dungeon list and dungeon pages only
    .venv/bin/python -m pipeline dungeon-quests         # dungeon pages -> data/curated/dungeons.quests.generated.toml
    .venv/bin/python -m pipeline census                 # in-game census SavedVariables -> data/census/maps.json
    .venv/bin/python -m pipeline import-recorder FILE   # recorder export strings (one per line, - for stdin) -> data/recorder/
    .venv/bin/python -m pipeline build                  # -> LevelingAdvisor/Data/*.lua + data/build/report.json
    .venv/bin/python -m pipeline build --provisional    # same, before the in-game census exists
    .venv/bin/python -m pipeline poi                    # OpenMap + census -> data/curated/*.generated.toml
    .venv/bin/python -m pipeline walk --fetch           # SPF's walking maps -> LevelingAdvisor/Data/Walk*.lua
    .venv/bin/python -m pipeline passes                 # the walk graph's passes between zones -> LevelingAdvisor/Data/Passes.lua
    luajit tools/make-detours.lua                       # the walks round cliffs inside a zone -> LevelingAdvisor/Data/Detours.lua (after the quests or the walk graph change)
    .venv/bin/python -m pipeline spawns                 # where the objectives' objects stand (QuestieDB) -> LevelingAdvisor/Data/Spawns.lua
    .venv/bin/python -m pipeline vendors                # where to sell and repair (QuestieDB) -> LevelingAdvisor/Data/Vendors.lua
    .venv/bin/python -m pipeline trainers               # where each class trains (QuestieDB) -> LevelingAdvisor/Data/Trainers.lua
    .venv/bin/python -m pipeline guides                 # Questfarer's guide files (data/vendor/questfarer, pinned) -> Data/Guides.lua
    luajit tools/engine-smoke.lua                       # run the real engine on the generated Data files

`build` needs `data/census/maps.json` and `data/curated/{zones,dungeons}.toml`; without them it exits 2.
`--provisional` builds without both: zones come from the quest givers' maps (no yards, rects or travel
links), there are no continents or dungeons, and `Meta.lua` says `provisional = true`. The Questie source
is QuestieDB's Forever flavor (`--questiedb data/vendor/QuestieDB`) plus Questie master's quest blacklist
(`--questie-blacklist`); see `data/QUESTIE_SOURCE.md`. `--without questie` or `--without recorder`
rebuilds without that source; `--recorder DIR` adds recorder exports.

Each dungeon gets `run` (a typical group run, in seconds) and `mobs` (its full-clear creatures,
`{{level, count, elite}, ...}`) from the hand-maintained `data/curated/dungeon_runs.toml` (minutes, kill
counts and a note per dungeon, see its header), the QuestieDB creatures of the instance and OpenMap's
encounter names (`--places data/vendor/openmap/Places.lua`); see `pipeline/dungeon_mobs.py`. Without the
file the dungeons get neither (a report note); `--without questie` keeps `run` and drops `mobs`.
`report.json` `dungeons.estimates` gives per dungeon the run, creatures, bosses, kills and a rough
full-clear kill XP.

`poi` reads `data/vendor/openmap/Places.lua`, `data/census/maps.json`, `data/curated/zones.toml` and
`data/curated/openmap_zone_hints.toml` (see `data/REFERENCE_SOURCES.md`) and writes
`data/curated/links.generated.toml` (boat and zeppelin links) and `data/curated/dungeons.generated.toml`
(committed) plus `data/build/poi-problems.json` (missing reverse links, self-links, points with no zone or
on overlapping zone maps without a hint, unused hints). OpenMap's world yards become zone coordinates
through the classic continent bounds, which must reproduce the census continent yards within 1 yard
(otherwise `poi` exits 2). `build` merges the generated files in under `zones.toml` and `dungeons.toml`,
which always win; generated links from or to a zone that `zones.toml` does not define are dropped
(counted in the report notes), and a zone can drop generated links with
`drop_generated = [[to, "kind"], ...]`. `build --without openmap` removes the generated rows.

## The walk graph (`walk`)

`walk` reduces Shortest Path Forever's walking maps (GPL-3.0-or-later; a sparse, shallow checkout at the
commit pinned in `pipeline/spf_pin.json`, in git-ignored `data/vendor/spf/`; `--fetch` makes it) to the
walk graph the addon draws its way from: `LevelingAdvisor/Data/Walk0.lua` (Eastern Kingdoms),
`Walk1.lua` (Kalimdor) and `Walk2991.lua` (Zephras Isle), each with SPF's attribution in its header, and
the SPF line in `Data/Meta.lua`'s sources. It also reads `LevelingAdvisor/Data/Zones.lua`, `NPCs.lua`,
`Quests.lua` and `data/census/maps.json` (area levels, and the quest points that keep an island's
nodes). It stops with exit 2, writing nothing, when the checkout's commit, a file's SHA-256, the bake
header (client build, format numbers, grid, stream counts) or the stream layout is not the pinned one,
or when the files would pass 3,000,000 bytes. `data/build/walk-report.json` gives per map the tiles,
nodes, edges, bends, bytes, what was dropped and the golden checks (bridges, docks, city gates, roads).
The method and its parameters are in pipeline/walk.py's docstring; the source pin in
`data/REFERENCE_SOURCES.md`. A full run takes about two minutes on 8 processes (`--workers`).
`build --without spf` writes the Walk files empty (no dots in game).

## Crawl cache and refreshing after a game patch

`crawl` caches every page under `data/raw/` and never requests a cached page again; it also reuses the
parsed JSON in `data/build/outofgames/`. A plain re-run therefore only fetches pages that are missing
(for example after errors). It does **not** notice new or changed quests. Two options do:

- `--refresh-lists` requests the quest list pages again (page 1, then pages 2..N from page 1's
  pagination; about 140 requests at the usual 2 s pace, robots.txt read first, never `/api/v2/forever/`),
  then crawls the quest and NPC pages of ids not seen before. Known quests are not refetched.
  With `--dungeons` it refreshes the dungeon list page.
- `--reparse` rebuilds every quest and NPC JSON from the cached HTML. On its own it makes no request at
  all (not even robots.txt); pages missing from the cache are listed in `errors.json`. With
  `--refresh-lists` it also fetches missing pages politely. Run it after a parser change.

Both exit with status 2 when list page 1 fails or lists no quest, so a shrunken crawl is never taken
for a complete one.

Per-patch procedure (after a Forever patch changes quests):

1. `crawl --refresh-lists` to find and crawl the new quest ids (and their NPCs).
2. For quests the patch changed (patch notes, recorder disagreements, an outof.games "Game data"
   version newer than `Meta.lua`'s `gameData`): delete their cached pages,
   `data/raw/outof.games/realms/forever/quest/<id>-*/`, and their JSON,
   `data/build/outofgames/quests/<id>.json`, then run `crawl` again; only those pages are requested.
   To refetch everything, move `data/raw/outof.games/realms/forever/quest/` aside first (about 6,900
   requests, roughly four hours).
3. `crawl --dungeons --refresh-lists`, then `dungeon-quests`, when dungeons changed.
4. `build`, then check `data/build/report.json`: kept/excluded counts, `excluded_by_reason`,
   `unknown_tags`, `unknown_requirements`, `prereq_rulings` (prerequisites of the other faction
   dropped, exclusive lists made "one of"), `rep_faction_ids` (reputation names left without a faction
   id) and `warnings` against the previous build, and commit the rebuilt `LevelingAdvisor/Data/*.lua`
   with the new counts in the build notes.
