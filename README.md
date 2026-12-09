![Leveling Advisor](docs/logo.png)

# Leveling Advisor

A leveling guide addon for WoW: Forever. It reads your character's level, zone, class and quest log, and recommends which quests to do next, which dungeons are worth running, and where to go, so you do not have to look anything up. Built for players with many alts.

Status: working addon with a full in-game book. It has a bookmark tab on the Map & Quest Log, zone routes, quest details with items and a mini map, a right-click menu, skip and abandon from the section, search, map pins, a section next to the quest tracker, the Turn-in route and an on-screen compass, a route that clears a zone in the shortest time, gold dots on the world map and the minimap along the walking way to your waypoint, time and level estimates on the zone and dungeon cards, the quest item button beside the step, "Collect … along the way", a welcome window with a guided tour, and a guide that asks before it changes zone. The data is built from QuestieDB Forever, outof.games, OpenMap, Blizzard's client tables (via wago.tools), an in-game census of map sizes and Shortest Path Forever's walking maps (full build, not provisional).

## Features

- **The welcome window and the tour.** The first time you enter the world with the addon, a welcome window offers an 8-step tour of the real interface: a gold ring round each part (the minimap button, the book's cards and route page, the section, the menus, the way on the map, the compass, the zone prompt) beside a card with Back, Next and Skip tour. It hides in combat and comes back at the same step. Start it again with "Show the tour" in the minimap button's or the section's right-click menu, the settings, or `/advisor tour`.
- **The book.** A two-page window with the recommended zones and your dungeon on the left and the quests on the right. Open it with `/advisor`, the key binding, or the Leveling Advisor bookmark on the Map & Quest Log. Make it bigger or smaller with the grip at its corner or in the settings; text size and map icon size are settings too.
- **Estimates on the cards.** Each zone card and the dungeon card say about how long it takes and the level you reach at the end ("~2 h 11 min · level 22 (75%) at the end"). A zone's time is its route at your running speed, about 30 s per quest step, plus the trip there from where you stand; the guide's zone counts your current route's steps left, and the other zones show a first figure at once and the optimizer's closer one a moment later. A dungeon's is a typical run with a group of 5, not a full clear: your quests there plus your share of most of the creatures' XP. They are estimates; the card's tooltip says what they assume.
- **Your route.** The quest list starts with the next steps of your top zone's route, in the order the guide takes you, with the guide's current step first. The lists below it (Ready to Turn In, Right Here, Class Quests, …) leave out the quests already in those steps.
- **Zone routes.** Pick a zone to see a step-by-step route. Each step lists the quests to pick up, do and turn in there, and the XP it is worth. The whole zone is planned for the shortest clear time: an area's objectives are batched into one visit and chain returns are done together. The guide follows the plan step by step; it plans again only when you go to another zone, take or abandon a quest, a step becomes impossible, or a level-up changes the quests, and it never takes you off the quest you are doing. Walking about the zone keeps your route; **"Recalculate route"** in the minimap button's and the section's right-click menus plans the best route again from where you stand. When the zone runs out, the route continues into the next zone with the boat, zeppelin, tram, portal, known flights or your Hearthstone, after the quests already in your log are finished. The route keeps its zone until you say otherwise: when you enter another zone off its way with 2 or more quests for you, our own window asks "You're in Feralas now. Plan your route here?" ([Plan here] or [Keep my route]), and after a level-up that gives the zone you are leaving enough quests again, "Tanaris has 3 quests for your level now. Stay here?". It never asks in combat, while you are dead, on a flight or on the boat or zeppelin your route takes, in an instance or during the Turn-in route; it waits until those are over. A step over a zone's border and back is no entering the zone. Quests that need the same item are collected together and handed in together, with "Keep them: 2 quests need 10." under the step.
- **Dungeons.** The dungeon that fits your level, chosen by its level range and the dungeon quests you have left (chains that end in the dungeon included), never by distance: "Best at 19 — 4 quests to do", or "Best at 19 — All quests done". Its page has a "Before You Go" list of the quests to pick up, the dungeon entrance and its level range.
- **Level fit.** Only yellow and green quests are recommended, and the zones and routes are the ones that fit your level. Quests that are too high wait in a collapsed "Later — too high for now" list, each with the level at which it gets good. A zone with many green quests you skipped says "Catch up".
- **The guide.** A waypoint to the next step of your top zone's route, set automatically and moved as you go (each finished objective counts), even with the book closed. Show on Map, a map pin click, a waypoint of your own or tracking a quest with the game's quest arrow pauses it (it never overrides yours), and "Resume leveling guide" continues it. The book's main page, the minimap button's right-click menu and the section's menu offer the same two modes: **"Turn in finished quests"** (the Turn-in route) and **"Resume leveling guide"** (stops a running route, and turns the guide on or resumes it). While the leveling guide runs, the two menus also offer **"Recalculate route"**: a new route from where you stand, its first step the waypoint. "Guide: On/Off" is on the book's heading line, and `/advisor guide` works too. Every button, menu item and setting has a tooltip that says what it does.
- **The Advisor Leveling Guide page.** "Leveling Guide" on the book's main page opens the guide's own page: its switch, your next step, your class training (whether new skills wait and where your nearest trainer is) and the next five zones the guide expects to lead you through, worked out from your character as it is now. When new skills wait and a trainer of your class is on your way, the guide leads you there first. Quests finished in one zone and handed in in another come up as a stop "On your way" when the detour is worth it.
- **Quest details.** Why the quest is recommended, its chain and XP, the items it provides, requires and rewards (with item tooltips), and a mini map of the zone. The mini map marks the giver, the turn-in and the objectives. Hover a marker for its name; an objective dot also says the item or creature, how many you need, where items drop and your progress. Click a marker to set a waypoint.
- **Quest chains.** A quest's details show its Unlock Path: the quests that unlock it, in order, with what is done and where to start. On a dungeon's quest list a chain-link badge marks quests that need earlier quests; a grey badge means the chain cannot be finished.
- **Search.** Type part of a quest name to find it, with its zone and whether it is available to you.
- **Right-click menu.** Right-click any quest to show it on the map, link it to chat, or ignore it.
- **At the quest giver.** When a quest giver offers a quest the advisor recommends, a small "Recommended — take it" ribbon under the quest page says why (its list, zone route step or dungeon) and roughly how much XP it gives.
- **Map pins.** Small gold-rimmed shields with ! (pick up) or ? (turn in) mark recommended quests on the world map; hover for details, click for a waypoint.
- **Shift+click marker.** Shift+click a quest giver, turn-in or enemy marker on the map (or the book's mini map) to put a raid marker on that NPC (X by default, changeable in the settings). It also sets the waypoint, works only when the NPC is close enough for the game to see it, and not in combat.
- **The Leveling Advisor section.** A section next to the game's quest tracker, left of "All Objectives" with the top edges level (under the tracker when there is no room there), in the tracker's own look. It shows what to do at your waypoint or for the quest you show on the map ("Talk to …", "Kill … 3/10", "Look for …"), the step's zone and, while the guide runs, "Next:" with the next steps after it (up to 10, set by "Steps shown"; several actions at one place on one line; a pickup reads "Pick up *quest* from *NPC*"). Hover a line or the title to light it up and click it to open the world map at that place, with a pulsing gold ring until the map closes (an objective line uses the objective's own place; your waypoint is unchanged), and the quest in the Map & Quest Log when it is in your log. When the step's quest has an item to use, a button with that item sits left of the step: click it to use the item (its count, cooldown and tooltip are the item's; it keeps working in combat). Under the step, up to two "Collect … along the way" lines name things other quests in your log need that lie by your way there (picked up from the ground, never creature drops), with live counts; click one to see its spot. Shift+click a line, or click ✖, to mark the NPC when you are near. Fold it with the header's collapse button, drag the header to move it, Ctrl+Right-click a step (the block, a line or a "Next:" line) to **skip it** ("Skip this step", "Skip this turn-in" on a Turn-in route stop) or **abandon its quest** ("Abandon <quest>", with our own confirm; abandoning also skips it). After an abandon the addon offers to destroy the quest's leftover items, one at a time and only on your click: items the quest gave you or quest items, never one that a quest still in your log needs, never in combat. Undo a skip with `/advisor unignore <id>` or the book's menu. Right-click the header for Pause guide, the two modes ("Turn in finished quests", "Resume leveling guide"), Recalculate route, Show the tour, Open the book, Reset position and Hide this section. It finds its spot again after Edit Mode; `/advisor tracker reset` puts it back in its default spot.
- **Turn-in route.** Hand in every completed quest by the fastest trip over the whole world from where you stand (exact up to 10 stops, Hearthstone choice included): press "Turn in finished quests" on the book's main page or in the minimap button's right-click menu, or type `/advisor journey`. The trip walks or rides at your own speed and takes boats, zeppelins, the Deeprun Tram, the Rut'theran Village ↔ Darnassus portal, the flight paths your character knows (learned when you open a flight master's map) and your Hearthstone when it is ready and saves time (its spot is learned when you bind at an innkeeper or after your first hearth). It swims only when that is clearly faster. A talk-to (breadcrumb) quest counts as ready to turn in, a flight reads "Go to the flight master in A, fly to B", and with no known flight point it asks once to open a flight master's map. While it runs, the guide's waypoint follows each step ("Turn in to …", "Take the boat to …", "Fly to …", "Use your Hearthstone (…)"), the section reads "Turn-in route · 3 of 9" with the next steps, and a gold line on the world map shows the way. Turning in or abandoning a quest drops its stop, and leaving the planned path plans again from where you are. Quests it can't route (a turn-in in the other faction's capital, a turn-in place the data doesn't know, or one nothing leads to) are listed in chat as "Turn in yourself". `/advisor journey stop`, "Resume leveling guide" or turning the guide off ends it.
- **The way on the map.** Gold dots on the world map and the minimap lead you along the walking way to the guide's waypoint: along the roads, round cliffs, buildings and water, over bridges and up the ramp to an NPC on a hill. The way never leads up a cliff or across water inside a zone, and it goes round the other faction's towns and areas well above your level when a reasonable detour exists. The dots stay until you are within 10 yards, after the game drops its waypoint at about 40. Where the addon does not know the ground (instances, the tram, a target on another continent or across a lake) it shows no dots, and the waypoint and the compass work as before. It looks for a new way when the waypoint moves, after a Hearthstone, portal or flight, and when you leave the way, and never in combat. Two settings turn the dots off on the world map or the minimap; with both off nothing is computed.
- **Compass.** A small compass at the top of the screen, in the look of the game's own waypoint, points at the guide's waypoint from where you face, with the distance and the step's words. It shows as soon as the guide sets a waypoint and hides when you get there or the guide is paused or off. Drag it anywhere; `/advisor compass reset` or its right-click menu puts it back, and a setting hides it.

## Languages

The addon follows the language of your game (the launcher's choice): English, German, French, Spanish (Europe and Latin America), Brazilian Portuguese, Russian, Korean and Chinese (Traditional and Simplified). Quest, NPC, zone and reputation faction names come from the game in your language; object names and dungeon names stay English. Shift+click on a non-English client works once the game knows the NPC, usually when you are near it. The translations are machine-made with Blizzard's own terms; corrections are welcome on the project's issue tracker.

## Install

1. Copy the `LevelingAdvisor` folder into your `Interface/AddOns` folder.
2. Restart the game client.

Release zips (`dist/LevelingAdvisor-<version>.zip`) already contain the `LevelingAdvisor` folder.

## Commands

| Command | What it does |
| --- | --- |
| `/advisor` | Open (or close) the book |
| `/advisor summary` | Print the recommendations in chat |
| `/advisor map <questID>` | Show a quest on the world map |
| `/advisor ignore <questID>` | Hide a quest on this character |
| `/advisor unignore <questID\|all>` | Show it again (or clear every ignored quest) |
| `/advisor settings` | Open the settings panel |
| `/advisor tour` | Show the welcome window and the guided tour again |
| `/advisor export` | Export recorder data |
| `/advisor about` | Version and data sources |
| `/advisor pins` | Count the map pins on the current map |
| `/advisor guide on\|off\|resume` | The guide: a waypoint to your next step (on by default, per character). It pauses when you remove or replace its waypoint or use Show on Map; `resume` (or `continue`) resumes it; `off` removes its waypoint |
| `/advisor journey [stop]` | Start the Turn-in route: hand in your completed quests, stop by stop (`stop`: Resume leveling guide, which ends the route and goes back to your leveling quests) |
| `/advisor tracker reset` | Put the Leveling Advisor section back in its default spot (`/advisor box reset` works too) |
| `/advisor compass reset` | Put the compass back in its default spot |
| `/advisor debug` | Diagnostics |
| `/advisor help` | List the commands |

The book also has a key binding (Options > Key Bindings > AddOns > Leveling Advisor) and a bookmark on the Map & Quest Log.

## Settings

- Include elite and group quests
- Recommend dungeons and their quests
- Show pins for all recommended quest givers
- Record quest data (local only)
- Show minimap button
- Mark recommended quests at quest givers
- Guide: set a waypoint to the next step automatically (per character)
- Guide: stop at your class trainer when new skills are due
- Show the Leveling Advisor section next to the quest tracker
- Show the compass
- Show the way on the world map
- Show the way on the minimap
- The Shift+click marker icon
- Map icon size, text size and window size (sliders; the book's corner grip sets the window size too)

## Recorder and export

The recorder is on by default and stays on your computer. It never sends anything by itself. It stores bounded lists of what you do while questing, so quest data can be improved later. Turn it off in the settings.

`/advisor export` produces a text string you can share on purpose. It contains:

- the addon version and the game data version;
- quest IDs;
- the IDs of the NPCs that give the quests;
- the map ID and your x/y position when you talked to the quest giver;
- reward XP, and reward and choice item IDs;
- your **character level** at each sighting, and the XP a quest gave at that level;
- quest levels seen in gossip windows;
- how many times each quest was seen (`seen` counts);
- **Unix timestamps, to the second,** for each time you viewed a quest and each time you accepted one, and the order of accepted quests.

The recorder store is **account-wide**: data from all of your characters is combined in one list. It contains no character name, realm or account information, so entries cannot be tied to a particular character.

## Credits and data sources

- **Questie** and **QuestieDB** (https://github.com/Questie/Questie, https://github.com/Questie/QuestieDB, GPL-3.0). The data pipeline imports QuestieDB's WoW: Forever quest, NPC and object data (including its Forever trace data from players' sessions) and Questie's quest blacklist. Because of this, Leveling Advisor is released under the same license. Leveling Advisor is not affiliated with Questie and does not use its name or logo as branding.
- **outof.games**: WoW: Forever quest, NPC and map data. The data pipeline crawls it politely: `robots.txt` is respected, there is at most one request every 2 seconds, and responses are cached.
- **OpenMap** (https://github.com/openmap-world/openmap, MIT): dungeon names and entrances, Group Finder level ranges, boat and zeppelin routes, and zone level ranges, used in the built data. See `NOTICE.md`.
- **Blizzard's client tables**, read from wago.tools' DB2 CSV exports (https://wago.tools, build 1.60.1.71139): the Deeprun Tram and the Rut'theran Village ↔ Darnassus portal, from the `AreaTrigger` table (where the game moves the player) and the `UiMapAssignment` table (the city maps' world bounds). It is read only through its CSV export, which its `robots.txt` allows crawlers to fetch.
- **Walking maps: Shortest Path Forever** by Cillian Berragan (https://github.com/cjber/shortest-path-forever, GPL-3.0-or-later), baked from the WoW: Forever client's terrain with TrinityCore's tools (GPL-2.0-or-later; Recast/Detour, zlib); road coverage from the client's road textures, with Polestar's reviewed road-texture list (Fitz, GPL-3.0-or-later, used with permission). The data pipeline reduces them to the walk graph the way on the map follows. Leveling Advisor is not affiliated with these projects, and they are not needed in game. See `NOTICE.md`.
- **In-game census**: zone map sizes and rects measured in the game client.
- **Your own recorder**: data recorded in-game by players.

The license notices and credits for this data are in `NOTICE.md`; where each dataset came from is recorded in the source repository (`data/REFERENCE_SOURCES.md`, `data/QUESTIE_SOURCE.md`).

## License

GPL-3.0. See `LICENSE`.

## Development

- Tests: `busted` (Lua 5.1 / LuaJIT; specs live in `spec/`).
- Syntax check: `tools/check-lua-syntax.sh LevelingAdvisor`.
- Install into the game folder: `tools/deploy.sh LevelingAdvisor`.
- Release build: `tools/build.sh` runs the syntax check and tests, requires the generated `Data/` files (the walk graph's `Walk*.lua` within 3,000,000 bytes), and writes `dist/LevelingAdvisor-<version>.zip`. A build whose `Data/Meta.lua` says `provisional = true` is named `-provisional` and prints a warning. Use `--allow-missing-data` to build without data; that zip is named `-nodata` and is for testing only.
- `pipeline/` is the data pipeline: it imports the QuestieDB Forever database, crawls outof.games (cached in `data/`), places OpenMap's dungeon entrances and boat and zeppelin docks on the census zone maps, carries the tram and portal links taken from Blizzard's client tables, groups the zones into landmasses, reduces Shortest Path Forever's walking maps to the walk graph (`python -m pipeline walk`; SPF is fetched at a pinned commit into the git-ignored `data/vendor/spf`, see `data/REFERENCE_SOURCES.md`), and writes `LevelingAdvisor/Data/*.lua`. Its tests run with `pytest pipeline/tests`; before a release, `tools/release-check.sh` runs them on a machine with the local data and fails when any test was skipped.
