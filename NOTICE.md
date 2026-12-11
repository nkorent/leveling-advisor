# Notices

Leveling Advisor is licensed under GPL-3.0 (see `LICENSE`). Its data comes partly from the projects below.
Where the data was taken from is recorded in the source repository, in `data/REFERENCE_SOURCES.md`
and `data/QUESTIE_SOURCE.md`.

## OpenMap (MIT)

Dungeon names, the raid flag, Group Finder level ranges, dungeon entrances, boat and zeppelin routes,
and zone level ranges come from OpenMap (https://github.com/openmap-world/openmap, commit
`6c2299f6e1f9bdce1bbd92145f84a05b0c6c05a7`, files `OpenMap/Data/Forever/Places.lua` and `Levels.lua`).
OpenMap's license notice:

```text
MIT License

Copyright (c) 2026 OpenMap contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Shortest Path Forever (GPL-3.0-or-later)

The walk graph that the way on the map follows (`Data/Walk0.lua`, `Walk1.lua` and `Walk2991.lua`) is
derived from the walking maps of Shortest Path Forever by Cillian Berragan
(https://github.com/cjber/shortest-path-forever, commit `c7a1e42db753db84758ac6df96cfd6ae036e9259`):
its `Nav/Nav*.lua` (the walkable cells, their steps and ledge drops), `Data/RoadCells.lua` (road
coverage), and `Data/ZoneCells.lua`, `Data/TownAreas.lua` and `Data/Taxi.lua` (zones, towns and flight
masters, for the faction and level tags). Leveling Advisor's pipeline (`pipeline/walk.py`) reads them as
data at build time and reduces them to its own encoded graph; SPF's code is never run, nothing of SPF is
needed in game, and Leveling Advisor is not affiliated with it. Shortest Path Forever is free software,
licensed under the GNU General Public License as published by the Free Software Foundation, either
version 3 of the License, or (at your option) any later version; Leveling Advisor's `LICENSE` is the
same GPL-3.0 text.

SPF credits these upstream sources for the walking maps (its `THIRD_PARTY.md` at that commit):

- **The WoW: Forever client's terrain**, baked locally by SPF with
  [TrinityCore](https://github.com/TrinityCore/TrinityCore)'s tools (GPL-2.0-or-later, with its vendored
  CascLib, MIT, and Recast/Detour, zlib) and the player's collision limits from
  [benilla-re](https://github.com/samwhosung/benilla-re) (MIT OR Apache-2.0): the walkable cells, their
  steep down-only ground, steps and ledge drops. SPF licenses the derived data GPL-3.0-or-later;
  Blizzard's EULA applies to the client files.
- **Road coverage** from the client's road textures, with [Polestar](https://github.com/fitzforge/polestar)'s
  reviewed road-texture list by Fitz (GPL-3.0-or-later), used by SPF with permission.
- **WoW: Forever client tables**, via wago.tools (https://wago.tools): taxi nodes and areas; Blizzard
  Entertainment's game data.

## Questfarer (GPL-3.0)

The order of steps of the optimised route (`Data/Guides.lua`) comes from the guides of Questfarer by ORF
Studio (https://github.com/slimbozs/Questfarer, commit `e468acadaa35bdf3b009de75be8a356e240082f7`): which
quest is accepted, done and handed in in which order for each race and class, the spot a guide names for
an objective, the level a part asks for, and the flight masters and inns it stops at. Leveling Advisor's
pipeline (`pipeline/guides.py`) reads Questfarer's generated guide files as data at build time and writes
its own encoded list; Questfarer's code is never run, nothing of Questfarer is needed in game, and
Leveling Advisor is not affiliated with it. Quest names, objectives, rewards, travel and the dungeon runs
are Leveling Advisor's own. Questfarer is free software, licensed under the GNU General Public License
version 3; its quest data in turn comes from QuestieDB (GPL-3.0).

## Blizzard's client tables (via wago.tools)

The Deeprun Tram and the Rut'theran Village ↔ Darnassus portal positions are computed from the game
client's `AreaTrigger` and `UiMapAssignment` tables (build 1.60.1.71139), read from the CSV export
of wago.tools (https://wago.tools). The tables are Blizzard Entertainment's game data. Only four
positions, worked out from them, are used.

## Questie and QuestieDB (GPL-3.0)

The quest database is imported from QuestieDB (https://github.com/Questie/QuestieDB, commit `6c9c712`),
Questie's data repository, in its WoW: Forever flavor: Era data converted to Forever map frames, the
generated Forever delta-base, the Forever trace layers and the Forever quest XP tables. The quest
blacklist comes from Questie (https://github.com/Questie/Questie, commit `7cbd9c3`).

Questie is licensed under GPL-3.0. Per QuestieDB's LICENSE.md, the content QuestieDB imported from
Questie, and its later modifications, follow Questie's licensing; that is why Leveling Advisor is
GPL-3.0 too. The same file says the Questie team accepts forks and copies of QuestieDB under the GPLv3
terms but cannot promise that every historic contributor agrees (not all have consented), and that
content not otherwise covered is to be treated as "all rights reserved" when in doubt. The authors of
the Forever trace and delta-base data (Logon, Muehe and others) are on its list of contributors who put
their contributions under GPLv3. The Questie name and logo are not ours and are not used as Leveling
Advisor's branding.
