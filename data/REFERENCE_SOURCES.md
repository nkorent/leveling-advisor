# Reference POI sources (downloaded locally, git-ignored under data/vendor/)

`python -m pipeline poi` (pipeline/poi.py) reads OpenMap's places of WoW: Forever and the in-game census
(`data/census/maps.json`) and writes our own files: `data/curated/links.generated.toml` and
`data/curated/dungeons.generated.toml` (committed), plus `data/build/poi-problems.json` (not committed).
The hand-maintained `zones.toml` / `dungeons.toml` always win over the generated files.
The vendor files are not committed. Credits are in the root `NOTICE.md`.

The quest database itself (QuestieDB Forever and the Questie quest blacklist, both under
`data/vendor/` as well) is described in `data/QUESTIE_SOURCE.md`.

The Deeprun Tram and the Rut'theran Village ↔ Darnassus portal come from Blizzard's client tables
(see "Blizzard's client tables (wago.tools)" below), as four hand-maintained rows in `zones.toml`.

## OpenMap

- Project: OpenMap, https://github.com/openmap-world/openmap
- Commit: `6c2299f6e1f9bdce1bbd92145f84a05b0c6c05a7`, path `OpenMap/Data/Forever/`
- Local files: `data/vendor/openmap/Places.lua` (read by `poi`; `build` reads its `bosses`),
  `Levels.lua` (read by `build`: zone level ranges), `FlightData.lua`, `Labels.lua` (downloaded, not
  read), `LICENSE`
- **License:** MIT, covering OpenMap's code and data tables (not its textures made from game art,
  which are not used). The copyright and permission notice is reproduced in the root `NOTICE.md`.
- What is used, from `ns.MapPlaces`:
  - `instances` (and `unplaced`): instance names (the Group Finder's, including the Scarlet Monastery
    and Dire Maul wing names), the raid flag (raids are skipped), the Group Finder minimum and maximum
    levels, and the entrance: in world yards per continent, or a `map =` spot (0..1 on a zone map).
  - `transports`: boat, zeppelin and airship routes, `{ kind, route, continent, x, y, toContinent,
    toX, toY }` in world yards, with an optional `faction =` (none at this commit). One link per row.
  - `bosses`: the encounter names per instance (one list shared by the wings). `build` counts a
    creature named there once in a dungeon's full-clear list (`pipeline/dungeon_mobs.py`), and the
    encounter counts set the run estimate of the dungeons new in Forever (`data/curated/dungeon_runs.toml`).
  - Not used: `sailings`.

## From world yards to a zone (pipeline/poi.py)

1. **Continent.** OpenMap continent 0 is the Eastern Kingdoms (census uiMap 1415), 1 is Kalimdor (1414).
   The classic `WorldMapArea` continent bounds (Kalimdor left 17066.6, right -19733.2, top 12799.9,
   bottom -11733.3; Eastern Kingdoms 16000.0, -19199.9, 7466.6, -15999.9) give
   `mapX = (left - worldY) / (left - right)`, `mapY = (top - worldX) / (top - bottom)`.
   **Gate:** the bounds are used only if `left - right` and `top - bottom` reproduce the census
   continent `yards` within 1 yard; otherwise `poi` stops (exit 2). Bounds are never fitted.
2. **Zone.** Among the live zones of zones.toml on that continent whose census `rect` contains the point:
   - the one zone rect that contains it;
   - else (classic zone maps overlap, so one point is often inside two or three rects) the zone named
     in the hand-maintained `data/curated/openmap_zone_hints.toml`, by OpenMap instance or route name
     and census zone name, and only if that zone's rect contains the point (a hint beats a city rect:
     the Orgrimmar zeppelin towers stand outside the gate, in Durotar);
   - else a city rect (`kind = "city"`), which wins over the zones around it;
   - else the point goes to the problems file. Nothing is snapped to a zone.
   x, y = the point on the chosen zone's own map (0-100).
3. A continent the census does not map (OpenMap's 2991, Zephras Isle: the census has it as uiMap 2521
   with no rect) gives no link: the row goes to the problems file.

## Rules

- **Links.** From the departure zone to the arrival zone, at the departure point. Kind: boat, or
  zeppelin (an airship is a zeppelin, labelled "airship to ..."). Label "<kind> to <arrival zone>".
  Faction: OpenMap's `faction =` when present; else Alliance for the boats that dock only in
  Alliance towns, by route name (`ROUTE_FACTIONS` in pipeline/poi.py: "Menethil Ships",
  "Rut'theran - Auberdine", "Menethil - Southshore - Auberdine", "Stormwind - Auberdine"; OpenMap
  gives them no faction field); else Horde for zeppelins (the classic rule); else none. Booty Bay -
  Ratchet is anyone's; Steamwheedle Port - Powderfuse Port (Tanaris - Riverglades) stays untagged
  until it is checked in game.
  A row whose two ends are in one zone (Feathermoon ↔ the Feralas coast) is a `self-link` problem.
  Every link without a link of the same kind back is reported as `missing-reverse`; none is invented.
  There are no walk, tram or portal links: OpenMap has none. Tram and portal links come from the
  client tables (below); other zone-to-zone travel falls back to the straight-line distance from the
  census rects.
- **Dungeons.** One per 5-player instance (and per wing), keyed by the name's initials
  (`SEED_KEYS` keeps "BFD" for Blackfathom Deeps; a dungeons.toml key for the same name is kept).
  Faction: Alliance or Horde when the entrance is in one of that faction's capitals, else Both.
- `data/build/poi-problems.json` lists every row that gave nothing, with the candidate zones and
  their coordinates, and every hint no point needed (`unused-hint`).
- zones.toml can drop generated links from a zone without replacing them:
  `drop_generated = [[to, "kind"], ...]`.

## Removing OpenMap

`python -m pipeline build --without openmap` removes every generated link and every generated
dungeon (and OpenMap's zone levels). Rows in zones.toml and dungeons.toml are never removed. The
report notes how many rows were taken out.

## Updating OpenMap

Replace the files under `data/vendor/openmap/`, update `OPENMAP_COMMIT` in pipeline/poi.py and this
file, then run `.venv/bin/python -m pipeline poi` and review the diff of the generated TOML files and
`data/build/poi-problems.json` (new ambiguous points need a hint; unused hints should go).

## Blizzard's client tables (wago.tools)

- What: the game client's DB2 tables, as published by wago.tools in its CSV export.
  wago.tools' `robots.txt` allows crawlers only `/db2/*/csv?...` (and `/api/`); its DB2 browsing pages
  are disallowed.
- Build: `1.60.1.71139` (the WoW: Forever 1.60.1 client).
- Requests: three on 2026-11-29, robots.txt-checked, at least 2 seconds apart, with the pipeline's
  user agent (`LevelingAdvisorDataBuilder/0.1`):
  - `https://wago.tools/robots.txt`
  - `https://wago.tools/db2/AreaTrigger/csv?build=1.60.1.71139`
  - `https://wago.tools/db2/UiMapAssignment/csv?build=1.60.1.71139`
  The cache is in `data/raw/wago/` (not committed). The rows used are copied verbatim to
  `pipeline/tests/fixtures/wago/`.
- What is used:
  - `AreaTrigger` (columns `Pos_0`, `Pos_1` = world X, Y; `ContinentID` = the world map): the trigger
    that moves the player to the other city. 2173 is the Stormwind side of the Deeprun Tram (the
    portal at the end of the Dwarven District tunnel, about 78 yards past its doorway), 2175 the
    Ironforge side (Tinker Town), 542 the Rut'theran Village side of the Darnassus portal and 527
    the Darnassus side.
  - `UiMapAssignment` (`UiMapID`, `MapID`, `Region_0`/`Region_1` = minimum world X/Y,
    `Region_3`/`Region_4` = maximum, `UiMin_*`/`UiMax_*` = the part of the map it covers, here all
    of it): the world bounds of Stormwind City (1453), Ironforge (1455), Teldrassil (1438) and
    Darnassus (1457).
- From world yards to the map: the row of that uiMap on the trigger's `ContinentID` whose region holds
  the point gives `x = (Region_4 - worldY) / (Region_4 - Region_1) * 100` and
  `y = (Region_3 - worldX) / (Region_3 - Region_0) * 100` (the map's x runs along world -Y, its y
  along world -X). The same rows reproduce OpenMap's Rut'theran and Stormwind boat docks in
  `links.generated.toml` to 0.1, and the census rects give the same four points.
- Result (zones.toml, `faction = "Alliance"`, `source = "wago.tools DB2 AreaTrigger <id> +
  UiMapAssignment (Blizzard client tables, build 1.60.1.71139)"`):

  | from | to | kind | x, y | trigger |
  |---|---|---|---|---|
  | Stormwind City 1453 | Ironforge 1455 | tram | 69.6, 30.3 | 2173 |
  | Ironforge 1455 | Stormwind City 1453 | tram | 78.0, 51.4 | 2175 |
  | Teldrassil 1438 | Darnassus 1457 | portal | 55.9, 89.3 | 542 |
  | Darnassus 1457 | Teldrassil 1438 | portal | 29.1, 41.2 | 527 |

- Checks: `pipeline/tests/test_transit_links.py` recomputes the points from the fixture and
  checks them against zones.toml and the built `Data/Zones.lua`. A build whose zones carry such a
  link lists "Blizzard client tables via wago.tools (build ...)" in `Data/Meta.lua` sources.
- Updating: fetch the two CSVs for the new build the same way (robots.txt checked first, at least
  2 seconds between requests, the pipeline's user agent; no fetcher is committed, so this is the
  rule), copy the rows into the fixture, update the build in the test, the zones.toml `source =`
  strings and this file, and rerun the test.

## Shortest Path Forever (the walk graph)

`python -m pipeline walk` (pipeline/walk.py, pipeline/spf.py) reduces Shortest Path Forever's walking maps
to our own walk graph, `LevelingAdvisor/Data/Walk0.lua`, `Walk1.lua` and `Walk2991.lua` (committed, each with
the attribution in its header), and writes `data/build/walk-report.json` (not committed).

- Project: Shortest Path Forever by Cillian Berragan, https://github.com/cjber/shortest-path-forever
- **License:** GPL-3.0-or-later (its `LICENSE`; `THIRD_PARTY.md` calls the navigation bake "derived data,
  GPL-3.0-or-later; Blizzard's EULA applies to the client files"). Compatible with our GPL-3.0.
- Commit: `c7a1e42db753db84758ac6df96cfd6ae036e9259` (2026-12-02), pinned in `pipeline/spf_pin.json`.
- Local copy: `data/vendor/spf/` (git-ignored, never committed): a sparse, shallow, blob-filtered checkout
  made by `python -m pipeline walk --fetch` (one `git fetch --depth 1` of the pinned commit). Only these paths
  are checked out and read: `Nav`, `Data/RoadCells.lua`, `Data/ZoneCells.lua`, `Data/TownAreas.lua`, `Data/Taxi.lua`, `LICENSE`, `THIRD_PARTY.md`.
- Read as data, never run: the Nav and road strings by regular expression, the small Data tables in the
  empty-environment lupa sandbox.
- What is used:
  - `Nav/Nav<map>*.lua`: per ADT tile the `grid` (cell class blocked / ground / water and the 8-direction
    steps the bake's navmesh walk allows), `floor` (extra layers, their steps and landing layers, ledge drops,
    the clearance of each step) and `terrain` (which layer is the ground) streams. `height`, `ceiling` and
    `graph` are not read.
  - `Data/RoadCells.lua`: road-texture coverage 0..63 per cell (the client's ADT road textures, with
    Polestar's reviewed road-texture list, Fitz, GPL-3.0-or-later, used by SPF with permission).
  - `Data/ZoneCells.lua` (the zone map the client names for each 64-yard square), `Data/TownAreas.lua`
    (the client's own town ground round flight masters, from the terrain's area ids) and `Data/Taxi.lua`'s
    `TaxiNodes` (flight masters' positions and sides, from the client's TaxiNodes table): the node tags
    (the other side's towns, the zones' levels).
- The bake header of each map (gated: another client build, format, grid or stream count stops the build):

  | Map | Name | Client | TrinityCore | Recipe | Clusters | Grid streams |
  |---|---|---|---|---|---|---|
  | 0 | Eastern Kingdoms | `wowf 1.60.1.71139` | `e3916b2adcf2f8a70ae33817fc57b6c0266e2fb0` | `f36d51ebcaa0084fe99eef1dac4dce063e19e277d67d0098f21f76706df4d29f` | 42 x 23 from (-30, -14) | 736 |
  | 1 | Kalimdor | `wowf 1.60.1.71139` | `e3916b2adcf2f8a70ae33817fc57b6c0266e2fb0` | `9cfd34afde8b98fa9b39814c363e29a4d83a723d11098e8a40d98452cf2a5280` | 56 x 49 from (-24, -17) | 979 |
  | 2991 | Zephras Isle | `wowf 1.60.1.71139` | `e3916b2adcf2f8a70ae33817fc57b6c0266e2fb0` | `f3731fb43149de95e392123e6af7bc39f8e86bc1ca51de8f130927eef3ed5de4` | 7 x 6 from (2, 0) | 25 |

  Format 4, graph format 1, floor format 1, 67 x 67 cells of 7.96 yd per ADT tile.
- Gates (exit 2, nothing written): the checkout's commit, each file's SHA-256 (below and in
  `pipeline/spf_pin.json`), a Nav file the pin does not list, the bake header, a stream that does not read to
  its end, and the walk files passing 3,000,000 bytes.

### The passes between zones (1.3.0)

`python -m pipeline passes` (pipeline/passes.py) derives `LevelingAdvisor/Data/Passes.lua` (committed, with
the same attribution in its header) from the shipped walk graph, and writes `data/build/passes-report.json`
(not committed). It is derived data of the same SPF commit; nothing else is added.

- Read: the shipped `Data/Walk0.lua` and `Walk1.lua` (decoded with `walk.decode_tile`, so the passes match the
  graph that ships; their header must name the pinned commit), SPF's `Data/ZoneCells.lua` (each node's zone)
  and `Data/Taxi.lua` (the golden check's flight masters), both checked against the pin's SHA-256, our
  `Data/Zones.lua` and the census (`data/census/maps.json`: zone map <-> world yards).
- What it is: each place a walker crosses from one zone into the next (a crossing per direction, so a ledge
  drop is one-way), with the shortest walk in yards inside each zone between its crossings. Crossings of one
  zone pair within 100 yd of each other are one pass, a pass longer than 400 yd is cut, and its point is its
  most road-like crossing. Nodes in squares that name no zone of ours take the nearest zone along the graph;
  a small piece of a zone (under 500 nodes) that is cut off inside it goes to the zone it leads into. The
  details and the file format are in pipeline/passes.py's docstring.
- Gates (exit 2, nothing written): the walk files' SPF commit, the two SPF files' hashes, and 150,000 bytes.

### Updating SPF

After a Forever patch, once SPF has re-baked: set the new commit in `pipeline/spf_pin.json`, run
`python -m pipeline walk --fetch`; it stops naming each file whose hash changed. Read SPF's changelog and the
Nav headers (format numbers, client build), update `maps` and `files` in the pin from the new files
(`shasum -a 256`), and this section; then rebuild and compare `walk-report.json` (node and edge counts,
dropped parts, the golden checks) with the previous one before committing the new Walk files. Then run
`python -m pipeline passes` and compare `passes-report.json` (crossings, walks, unjoined zone pairs, the
golden walks) the same way before committing the new Passes.lua.

### SHA-256 of the files read

| File | SHA-256 |
|---|---|
| `Nav/Nav0.lua` | `ae1679893cd0b71f864ae09a0bca965923377dacdfbc7904b5f8ea98ace84965` |
| `Nav/Nav0_1.lua` | `570fff115336c7092c5786c6eef9cb5968d4c8c66ad106ae1637aae0777ecff7` |
| `Nav/Nav0_10.lua` | `6f6e84fe45d96ae9b66100668a31918cc6bd7befeb4867c5cd0782393092ea09` |
| `Nav/Nav0_11.lua` | `979540a3cb7547dd81346cb3ae8ad30f17e63837620026639007fdee9de7c0a4` |
| `Nav/Nav0_12.lua` | `45391152f173581a48e87d7a5da259174cb00d1f61ca1c6b7f04196368a5a60d` |
| `Nav/Nav0_13.lua` | `0a85abaffdc30f2da6fcc15aa4f963970c56f8819379189058f367ed9c8f1663` |
| `Nav/Nav0_14.lua` | `f63dc02b8d2ede903690db340bc199c284ecc0f9a7b4e49ed813e1cfa4970517` |
| `Nav/Nav0_15.lua` | `61b07b9333ea889bc7a00685a2fe3cc12d2771806e8bf9de916b94f2de720e4e` |
| `Nav/Nav0_16.lua` | `fab7e27866ead6cd5e7f389fd4c0ce61a6df1b2921a13cd7956559427848b85f` |
| `Nav/Nav0_17.lua` | `5d8b3ab3d7a29a67d99fcb0733000741c756325ddc27872a76cf1983bc7dbf88` |
| `Nav/Nav0_18.lua` | `7d288916a4b2383527726d12e4fd0500ce74339d8a8631cadace027f8a9257df` |
| `Nav/Nav0_19.lua` | `a66c0532d5a670e388d1809bad417e7e8140ddd5824dc1f951c1a4df2c1fca53` |
| `Nav/Nav0_2.lua` | `bb47283771f32087c20b981647b221207d465df679c2512f9d973e038b3cb1d6` |
| `Nav/Nav0_20.lua` | `2c65197d894b41f88ca843e4276911dfadacd05a954d5d1633145bd244ac797c` |
| `Nav/Nav0_21.lua` | `c6c6e0911df427356536e23c89d3e0fd82dcb06dc1d9865851f387daa8cce8fb` |
| `Nav/Nav0_22.lua` | `02f251d43fc999bf70f076d4f07947d04dabb4f75d01a799a6622fe452ae0ab8` |
| `Nav/Nav0_23.lua` | `611c44b8f628c34d14e6d7bd697d9e55f958d23743199e14d91958ac4085b6e8` |
| `Nav/Nav0_24.lua` | `a57766fca5cb6711f79c6314954507b55ab269622a50d3080a78d7a4ccf2472c` |
| `Nav/Nav0_25.lua` | `e516b81d38f1f4b724d2bd89da01df9443c8e02052ab30a5779f6c78a2f74c87` |
| `Nav/Nav0_26.lua` | `3c3dc16fa571174e2d7a476c1ac0dfa9113b1316d02b7cc74ead5ddf68ef48dc` |
| `Nav/Nav0_3.lua` | `26d97337d72ba66db9a6018737f6917e6810977bfc2d09b24c7d97d22bfe4537` |
| `Nav/Nav0_4.lua` | `06c4866aaffbddd66120297915eb3521d973711d31899d99e97941fdc48d38a7` |
| `Nav/Nav0_5.lua` | `34b6480ea96baaa78362d53eafccb57f46b4689977e1391b79352acd640e5f55` |
| `Nav/Nav0_6.lua` | `b94450929ea08200cff72c9c9721bf8d4866db3b9fea50de30809cfde9e6eda1` |
| `Nav/Nav0_7.lua` | `aafa3a7930f5bfe14b1352ccf776b7ca0658538a23c11d41b30c7cbc5bf83175` |
| `Nav/Nav0_8.lua` | `71452dba3f0eaa23557b5104df1c12dbe1b9e675e1c7be5f5da0171e9b79a977` |
| `Nav/Nav0_9.lua` | `74d65397fbbd1cf676f182b27e04bf834ac8b063cc31f83699b1058eed87af5b` |
| `Nav/Nav1.lua` | `bf97f4f03e866f26b93faf1c554824a27ff4bc81c3604deaafd50847995475bd` |
| `Nav/Nav1_1.lua` | `0d34a267d86ffaddd4691b70856900f877d1b650d9f0ff04315eba94e329c876` |
| `Nav/Nav1_10.lua` | `2902b0c0cd126e705c6fcbd76a23ef603bd17fbe1dd7e5f04fc0c73784895a9a` |
| `Nav/Nav1_11.lua` | `3b0ace0ac71cc9e9a42cb63279529d5b9659cee22ae7b92db8081e5fa66256f0` |
| `Nav/Nav1_12.lua` | `6368a801aa4c9666f2eb3e05de7b49f7efed9a07f37890124b3fd9f5687433da` |
| `Nav/Nav1_13.lua` | `21f1129ea1e0fcac302b266c2d1a33bf4ccdfcd1703aeba7154c1d924f76bbf6` |
| `Nav/Nav1_14.lua` | `5bc8bbceada0afb5d875f4d638c0949c6a17b422bec494be71bd45bbb0c5f2f8` |
| `Nav/Nav1_15.lua` | `3e5f4a634bb797f13b4d780cdd91b5c62a1c9145c4829e44d8d45361fae41f0d` |
| `Nav/Nav1_16.lua` | `a6c6d6a2aacc44281c2ba745056121c7cd5ad850c42823051b415c53f1d87e6a` |
| `Nav/Nav1_17.lua` | `2276709c9635d3156132c227ff800564b25743d941a3d4afaa28f02ce2c1c2ff` |
| `Nav/Nav1_18.lua` | `d8d2b2e9f822fbbec1ddc9ce8a6f1bfc67ff8dbce453c38efd9c0510ed51a7bb` |
| `Nav/Nav1_19.lua` | `9ec5e95b855bf8060591d5025c6a798abbd0af4af2af02badbfe8c06980aeed3` |
| `Nav/Nav1_2.lua` | `2d996a3c7558c839261915699bddb00f891701ff71717acd2ca20cc44912e618` |
| `Nav/Nav1_20.lua` | `8ac189d33c4692c4f3f195aa0bdbb1a641c2e6446ee5c85b38d814a4001a6d5f` |
| `Nav/Nav1_21.lua` | `70922f46eda1be65dff65a02356a78b88e72f02217eafdbd45aa92a3151eaceb` |
| `Nav/Nav1_22.lua` | `3f2224da3cf9e48dc47504cc9bb8aa864a6e9865c9f304e134fe1d1764eb03ad` |
| `Nav/Nav1_23.lua` | `a6e6609adc10650c8ac3b1f33f9b2c662823071f60873b9f3ebcb99d9ec593cf` |
| `Nav/Nav1_24.lua` | `a32adb88809a8e5a7ee1d4b1af34200ff2058b0b81053cd4a069561e4ff8aeb1` |
| `Nav/Nav1_25.lua` | `17ef54729bf93e17c8b0051d6f5d4aeb117dc6d0a92dcab196ee48101d00751a` |
| `Nav/Nav1_26.lua` | `4ddf483e5b2c75424ac8d1652d60c54889f34a546212d54d39884faee57a13d6` |
| `Nav/Nav1_27.lua` | `788f5264e91b7882a13bbc4161b70ab5924fdd0291ddf040c2c8e0f137bb23d7` |
| `Nav/Nav1_28.lua` | `bb09d66631e5a472ff44f3fa49233315cfbc313ade2dfee01db3c908d32d5e07` |
| `Nav/Nav1_29.lua` | `d9be96a18c71ea7e119bca4448a9b2509bf04b1c07e35b07ede6302737ef0d45` |
| `Nav/Nav1_3.lua` | `2e431ddf36546eac10f2a0ffc34e42e006a7633a19097939494ed8f82f3959ec` |
| `Nav/Nav1_30.lua` | `d21e4828e4ef7c75cab4a764c2924b6b8461c7782f8494d46020ac5caad9491f` |
| `Nav/Nav1_31.lua` | `66142ade515dc44bf9620ed1c77134b3298f5f488796c66b9ae231895c5d5e47` |
| `Nav/Nav1_32.lua` | `053605a8b1895cd16994b3e638c71da3c01d7319157d5cae93c6107b9409bf69` |
| `Nav/Nav1_33.lua` | `8403f848bc9dd17ba3c27484981cf5f8c019e6fe840a4b8bb97a04455c9e003c` |
| `Nav/Nav1_4.lua` | `2d490454e0064dd0640efb669b77e04078b667f19c4423caa1fe7bea4db28d93` |
| `Nav/Nav1_5.lua` | `ff92121a6271bca003aa1ef3b3d65756ce402be020a8947818f61e847f9fdfdd` |
| `Nav/Nav1_6.lua` | `7a9ab0d8c482ce71bad5c3d5ef9a4c97fc4d37defe1f11372e471297e765704f` |
| `Nav/Nav1_7.lua` | `dfbfc607cee48db6844b71bf37f937b735a1b39030ffb3174061d7472d58597e` |
| `Nav/Nav1_8.lua` | `fa050178dee7cea222d027b7713866d047d031804f4b8aa1885fc8e078642f42` |
| `Nav/Nav1_9.lua` | `a5c7de4f1287ddba95f324416076c36d8bc4abe95f57fcc5777eb896da788ff5` |
| `Nav/Nav2991.lua` | `60ce5554672b377037e111c8092d99d3231efc76ae800c2e349d7314797e3a97` |
| `Nav/Nav2991_1.lua` | `8408d6a7be7fb94c60c63be24279cc12c1af5c2184d37f5c0e5f15ccf713e832` |
| `Data/RoadCells.lua` | `3e843e30463261538106f430ae7b7906b3bf515a5a54833ed196254350d5f72c` |
| `Data/Taxi.lua` | `2755910afd5e68cff708e4a5e70cb67931fc0c09320e12ca63dbfd0a6926d2f1` |
| `Data/TownAreas.lua` | `f1df0f875b3ae76097285dec3cb3e835691a577d4045c93e4306b3859749d86f` |
| `Data/ZoneCells.lua` | `f0d5274d9e75625c09dccdcc582dd8e0b12c7dffdb023e8614e2dd1edc6385cd` |
| `LICENSE` | `3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986` |
| `THIRD_PARTY.md` | `c60304801c8ed43d6fc5ba073b85f61dac391e15e5ea3ade3fb8045d5d5ebf26` |

## Questfarer (the optimised route's order)

- Project: Questfarer by ORF Studio, https://github.com/slimbozs/Questfarer
- Commit: `e468acadaa35bdf3b009de75be8a356e240082f7` (pinned in `pipeline/guides.py`), path `Questfarer/Guides/`
- Local files: a clone under `data/vendor/questfarer/` (git-ignored, never committed):
  `git clone https://github.com/slimbozs/Questfarer data/vendor/questfarer && git -C data/vendor/questfarer checkout <commit>`
- **License:** GPL-3.0. Credits are in the root `NOTICE.md` and in the addon's about line.
- What is used (`python -m pipeline guides` writes `LevelingAdvisor/Data/Guides.lua`): per guide its name,
  faction, races, level range, map, `next`, `side`/`class`; per step the kind (accept, complete, turn in,
  level, flight path, set Hearthstone), the quest IDs, the spot, the class and race filters and the
  optional and elite flags.
- Not used: the titles, NPC names, objective texts, tips, notes, flights, hearth and training steps, the
  dungeon chain guides (the dungeon runs use our own `Engine/Dungeons.lua`), and all of Questfarer's code.
- Simulator: `luajit tools/guided-sim.lua` plays every race and class through the route on the shipped data.

