# Changelog

## 1.15.0 — 28 December 2026 · Alpha
*More quests and better places for them, above all in the zones where the guide was weak, and an updated optimised route.*

### New
- **More quests, from newer data.** The quest database was rebuilt from a month of newer QuestieDB data (prerequisites and quest relations recorded since by many more characters). The guide knows more quests and their order: Mount Hyjal has 148 quests instead of 83, and quests such as "Praise" are offered only after the quest that opens them.
- **An objective's place is where its creatures are.** The place of an objective used to be one of the creature's spawns picked at random, often a single one far from the others. It is now the place where most of them stand, the nearest such place to the quest giver. An objective that had no place gets one where the data knows the creature, the object or what drops the item.
- **Places for events and spots to reach.** A quest that ends with an event or a place to reach ("Investigate the Camp" in Stranglethorn Vale) had no place, so the guide planned it as picked up and handed in on the spot. It now leads to the place and back.
- **The optimised route follows Questfarer 1.6.0.** Its newer order of steps has fewer changes of zone on the way to level 60 (275 guides, 1863 quests).

### Fixed
- **The optimised route no longer waits several levels for one quest.** When a part of the route took a quest that the data gives only at a higher level than the part's own top, the guide stopped following the route until that level. Such a quest is now left out and the part goes on.
- **Reputation rewards name their faction for more quests.** The factions of all 50 reputation names in the data are now known by their id (before: 49, and one not at all), so the reward line shows the faction in your language.

## 1.14.2 — 16 December 2026 · Release
*Quests without a place in the data are led by the game's own map, and a bug report can carry your travel.*

### New
- **Quest places from the game's map.** For some quests, many of them in Mount Hyjal, the data has no place for the objective, so the route knew only where the quest is picked up and handed in, and led back to the giver more often than needed. Once such a quest is in your log and not complete, the guide now takes the place the game's own map shows for it (the quest's marker in the quest's zone) and leads there before the turn-in. Where the game shows no place, nothing changes.
- **"/advisor dump" carries your travel.** The dump for a bug report now also holds what the Turn-in route is planned from: your known flight points, your bind spot and whether the Hearthstone is ready, your speed, and the Turn-in route's steps at that moment. Place names only, as before: no character, realm or account.

## 1.14.1 — 14 December 2026 · Release
*A quest that needs an item first sends you for the item first.*

### Fixed
- **The item a quest needs comes before the place it is used.** Some quests need an item the quest log does not list as an objective: the remains you bury in "Marla's Last Wish" (Tirisfal Glades), the key of a cage, a candle to summon with. The guide knew only the listed objective, so it led to Marla's grave before Samuel Fipps, who carries the remains. Where the game data names one source at one spot for such an item, getting it is now a step of its own, before the quest's other objectives, in the route, the Next list and on the map; the step is done once the item is in your bags. 17 quests have such a step.

## 1.14.0 — 13 December 2026 · Release
*Quest where you want: every zone and dungeon, and a guide that follows your choice.*

### New
- **All zones and dungeons.** A new button on the book's main page, beside "Recommended Zones", opens a page that lists every leveling zone of your side (lowest level first, with the number of quests it has for you now) and every dungeon (with its quests to do). A row opens that zone's or dungeon's page. Until now only the three recommended zones and the one recommended dungeon could be opened.
- **Guide me here.** A zone's page has the button "Guide me here". The guide then leads you to that zone and through its quests, whatever it would recommend itself; it is turned on or resumed if it was not leading. The optimised route waits meanwhile and the zone question ("Plan your route here?") is not asked. "Recalculate route" keeps your zone.
- **Recommended guide.** While you quest in a zone of your own choice, the button "Recommended guide" hands the choice of zones back to the guide (tooltip: "Continue the recommended leveling guide"). It is on the main page (where "Resume leveling guide" otherwise shows), on the page of all zones and dungeons, on the chosen zone's page, and in the menus of the minimap button and the Leveling Advisor section. The guide also goes back by itself when your zone has nothing left to do, and says so in chat.
- **Pick up its quests.** Every dungeon of your side now has a page, not only the recommended one: its quests, where to pick each of them up, and its entrance. "Pick up its quests" makes that dungeon the one whose quests join your route, whatever your level; the optimised route runs it. "Stop picking them up" gives the decision back to the guide. It is the same choice "/advisor dungeon <key> on" makes.

### Fixed
- **The numbered route on the world map treats a ride as a ride.** When your next step was a flight, a boat or a zeppelin, the map drew the way from the flight master to the step after it as if you walked there, across the zones between. Now number 1 is on the flight master (or the dock), the line goes from there to where the ride lands, and number 2 is the next thing to do after landing, walked to from the landing.

### Changed
- **The "Leveling Guide" button is a cog.** The way to the guide's page (its switches, your next step, your class training) on the main page is now a small cog button, "Guide settings", which leaves room for "All zones and dungeons".

## 1.13.1 — 13 December 2026 · Release
*The "What's new" window looks like a window of the game.*

### Changed
- **The "What's new" window is a stock window of the game.** It used a flat dark panel with a gold line round it. It is now built from the game's own window frame, as Player Codex's windows are: the metal border, the title bar with "What's new in Leveling Advisor", the addon's logo in the corner, the red close button, and the news on a dark inset panel with titles in gold and text in white. The window can be dragged by its frame. Escape and "Got it" close it as before.

## 1.13.0 — 13 December 2026 · Release
*The route knows where the cliffs are, shows on the map with numbers, and the next steps have room.*

### New
- **Your route on the world map, numbered.** With the map open and the guide leading, a gold line runs from you through the current step and the steps the "Next:" list shows. Each stop carries its number in a round badge just above its spot (1 is the current step, the rest are the list's numbers; stops at one spot share a badge, "2, 5"). Where the addon knows the ground, the walk between two stops is drawn as gold dots along it instead of the straight line (the setting "Show the way on the world map"). The route is read and its walks are searched only while the map is open. A Turn-in journey keeps its own line.

### Changed
- **The "Next:" list under the minimap reads like the game's quest tracker.** The label stands on a line of its own, so each step has the section's whole width instead of what was left beside the label. The steps stand apart. A step shows its place in white, each quest's name in gold flush under it, and what to do there as a dashed line under the name, without the deep indents. A long name wraps instead of being cut off. Icons are larger: an objective's item 16 px (was the text's height), a turn-in's rewards 26 px on a line of their own (was 16 at most), a step's number badge 20 px (was 16).
- **Walks inside a zone are measured as walked, not in a straight line.** The route measured every leg inside a zone by the straight line, so a quest giver on a plateau looked near when the only way up led round half the zone. In Mount Hyjal the giver of Spear of the Skylord is 211 yards from the ground below the cliff and 3,349 yards on foot, and the route led there from below. The addon now ships, per zone, how much longer the shortest walk is than the straight line between the places quests send you to (45 zones, about 24,000 pairs of places, 110 KB), worked out from the same walking maps the gold dots follow. The order of a zone's steps, the choice of the next stop and the time a leg is priced at all use it, on the optimised route and on the live one. A river or a lake is swum, not walked round, so only ground you cannot cross counts. Played on the shipped data, Hyjal's visit walks 27 % less (12,400 to 9,100 yards) and comes to the plateau from the west; levels 51 to 60 walk 8 % less for an Orc Warrior and 5 % less for a Human Paladin. Not known: lifts, boats and tunnels the walking maps do not join (the straight line, as before), and Zephras Isle.

## 1.12.0 — 13 December 2026 · Release
*Lighter on the game, less walking inside a zone, a guide page that says what comes next and why, and news after every update.*

### Fixed
- **The addon used too much of the processor and could make the game stutter.** It worked out its whole recommendation again (reading every quest it knows) each time an objective's count moved: after every kill of a kill quest with the guide on, and at every quest log update with the map or the book open. Now a result is made from what changed. Nothing changed: nothing is done. Only a count moved or you walked a little: the views are redrawn from the last recommendation. The whole recommendation is made again only when something it is decided from changes: a quest taken, finished, handed in or abandoned, an objective finished, a level, a zone, a setting, full bags or worn gear, or about 150 yards from where it was last made. Measured on the shipped data with a level 34 character: a result with nothing changed went from 20.8 ms and 1.6 MB of memory to 0.06 ms and 19 KB. "Recalculate route" still works everything out again. `/advisor debug` counts both cases.

### New
- **What's new, after every update.** The first time you log in after an update, a window says in plain words what changed and what you get from it. It shows once; `/advisor news` opens it again. A new install sees the welcome window instead.

### Changed
- **Less walking inside a zone on the optimised route.** Which quests the route does in a zone is unchanged, but their order within the visit is now worked out for the least travel, as the live route's always was: a quest is still picked up before it is done and done before it is handed in. The written order, joined from several parts of the route, went back to the same quest giver again and again. Played from level 1 to 60 on the shipped data (Orc Warrior), the route walks 16 % fewer yards between its steps (725,000 to 610,000) and makes 8 % fewer visits to quest givers; for a Human Paladin 9 % fewer yards.
- **The guide page lists your next steps.** "Your next steps" shows the coming steps as a numbered list (3 to 10 of them, the setting "Steps shown"), each with where it is and what it is for; a click shows it on the map. Under the current step a line says why it comes now. The section under the minimap shows the same numbers in round badges and its own "Why:" line, and fills the list with the zones the route goes on to when the zone has few steps left.
- **"How the guide works".** A button on the guide page opens one page that explains Guide: On / Off, Optimised route, Recalculate route, Resume leveling guide, the Elite quests and Dungeons boxes and what they do to the route. The tooltips of those buttons and boxes say the same in a sentence or two.
- **"Find my place on the route"** replaces "Start over from my level": it works your place out again from your level, the quests you have done and your log, and keeps the flight paths and inns you visited and the dungeons you did or skipped.
- **The "show on map" button has a map marker for an icon**, not a shield.
- **A finished quest in your zone is handed in before you leave.** The line for a finished quest no longer depends on distance alone: any finished quest whose hand-in is in the zone you are in gets a line under the step, "Turn in … before you leave this zone" (up to three). One close to your way in a zone you only pass through still reads "Turn in … along the way".

## 1.11.1 — 13 December 2026 · Release
*Finished quests are handed in by the way.*

### New
- **Finished quests are handed in by the way.** A quest you have finished, whether the route knows of it or not, gets a line "Turn in … along the way" under the step when the place to hand it in is within about 150 yards of you or of the way you walk to the step, also in a zone you only pass through. A click on the line shows the place.

## 1.11.0 — 13 December 2026 · Release
*The optimised route stays in a zone until it is done there, and travels less between levels.*

### Changed
- **A zone is finished before you leave it.** If you carry a quest that is none of the route's and it has something to do or to hand in where you stand, that comes first; the page says "Finishing the quests you carry in this zone, then: …". Such a quest whose place is elsewhere waits until the route is in its zone, and is done there with the zone's own steps. Before, each one could send you across the world for a single hand-in.
- **More of each zone.** While the route is in a zone it also takes that zone's other quests that fit your level and are taken, done and handed in there, as long as your log has room. That leaves less of a gap before the next level.
- **The gap before a level is filled close by.** The other quests come from the zone you are in first, then from the zone the route goes on in, and only then from another zone, and only one with at least two quests for you.
- **Parts one level ahead are joined.** Steps of the part that starts within one level of yours, and that are in the zone you are in, are done in the same visit.
- **A lone hand-in elsewhere waits.** When the next thing the route has is one hand-in in another zone, it goes on with what follows and makes that hand-in when it is in that zone for more.

### New
- **Vendor stops.** When your bags are nearly full (4 free slots or fewer) the guide leads you to a vendor on your way, and when your gear is badly worn (the most worn piece at 30 % or less) to one who repairs: "Sell and repair at …". It stops at one within about 250 yards, at any in a city you stand in, and at any in the zone once the bags are full or a piece is nearly broken. It ends when you open a vendor's window. The option "Guide: stop at a vendor when your bags are full or your gear is worn" turns it off. The addon knows 1,076 vendors, 330 of whom repair.
- **Kills along the way.** The lines under the current step now also name the creatures of the quests you carry when your way passes where they are: "Kill Gray Wolf along the way". Before, only things picked up from the ground were named.
- **Creatures that are hard to come by.** A rare, or a named creature that stands in one or two places, is named from farther off (about 150 yards from your way): "Kill … if it is up: hard to come by, and near your way".
- **Dungeons in the "Ahead" list.** With the optimised route on, the list shows the dungeons it will run where they are expected: "Blackfathom Deeps — dungeon run, around level 27".

### Good to know
- In the simulation of all 90 race and class pairs a character changes zone about 160 times on the way to 60 without dungeons (212 before) and about 180 times with them (203 before).
- The Hearthstone is already part of the journeys the guide plans.

## 1.10.0 — 13 December 2026 · Release
*The optimised route crosses the world less: leftovers zone by zone, fewer dungeons, their quests on the way.*

### Changed
- **A character ahead of the route finishes its leftovers zone by zone.** If your level is past a part of the route (you turned the route on late, or dungeons carried you ahead), what is left of every such part in one zone is done in one visit. Before, the parts were followed in their written order, and a level 57 character with most quests done was sent to Mount Hyjal five times and to Silithus three times for a few quests each.
- **Only dungeons worth the trip.** The route leaves for a dungeon only when its quests are worth about a third of a level. For the Horde that is 15 dungeons, the last one Blackrock Depths; the Scarlet Monastery wings, Dire Maul, Scholomance, Stratholme and the Blackrock Spires are left to you. The option "Optimised route: run every dungeon that has quests" brings them all back.
- **A dungeon next to the route comes sooner.** One whose entrance is in the zone you are in, or the zone the route goes on in, is run as soon as all its quests can be taken, not only at its best level.
- **Dungeon quests on the way.** While the route is in a zone, the quests and chain steps of a coming dungeon that are in that zone are done with the zone's own steps, so the run starts with less of a tour.

### New
- **/advisor dungeon** lists the dungeons with whether the optimised route runs each; **/advisor dungeon <key> on|off|auto** sets your own choice for one, kept per character.

### Good to know
- A stop for a single quest can remain where that quest opens the next ones (a quest taken in Orgrimmar that is handed in in Silithus).

## 1.9.2 — 12 December 2026 · Release
*A command that copies what the advisor sees, for bug reports.*

### New
- **/advisor dump** opens a window with a text to copy: your character's faction, race, class, level, place, quest log, finished quests, settings and where the optimised route stands. It is what the advisor decides from, so a report with it can be replayed exactly. No character name, realm or account is in it.

## 1.9.1 — 11 December 2026 · Release
*No more quests that only run you around a capital.*

### Changed
- **City quests are out.** A quest given in a capital, handed in in a capital and with nothing to do outside one is no longer recommended: it pays little for the time it takes. Quests of your class and dungeon quests are kept, and a quest a city gives that sends you out into a zone still counts as a quest of that zone. Quests you already carry are handled as before, and a city is still visited to hand quests in.
- **Optimised route: the gap before a level is never filled in a city.** While the route waits for a level, the other quests it leads you through are no longer ones a capital gives.

## 1.9.0 — 11 December 2026 · Release
*An optimised route for your race and class, step by step, with the dungeons on the way.*

### New
- **Optimised route.** A switch on the "Advisor Leveling Guide" page (and in the options: "Guide: follow the optimised route for your race and class"). On, the guide no longer plans from your quests and level: it follows a fixed route written for your race and class from level 1 to 60. Every quest to pick up, do and hand in comes in a set order, zone part after zone part, and the page shows the part you are on and the parts that come next. It is off by default and kept per character.
- **Stops on the route.** The route names the flight paths to learn and the inns to bind your Hearthstone at. Rides between zones, the way on the map and the class trainer stops work as before.
- **No grinding between levels.** Where the route's next quests need a level you do not have yet, the guide steps aside and leads you through other quests nearby until you reach it: first quests that start and end in one zone, then any other. The route's own quests are left for the route. Once you have the level, the quests you still carry from this are finished first, and no new one is taken. The page says "Other quests until level 12, then: <part>". Only when no quest is left at all does it say "Reach level 12: fight the creatures around here".
- **Dungeons on the route.** Once you are at a dungeon's best level and it has quests for you, the guide turns to the dungeon: it leads you to every quest of the dungeon, through the quest chains that open more of them (grey steps too, and quests that only ask you to talk to someone are handed in straight away), then to the entrance, and lists there what each quest asks for inside. After the run it leads you to the hand-ins and goes on with the route, or with the next dungeon that is due. A run you outgrow half way is still finished. "Skip this dungeon" leaves one out.
- **Quests that start from an item.** 83 quests that begin with an item you loot are now in the data, 46 of them on the optimised route: "Loot Sharptalon's Claw from Sharptalon and use it to start Sharptalon's Claw". The step stands where the item drops. The live guide recommends them too, except items that drop rarely from a whole area's creatures (the OOX distress beacons).
- **/advisor route [on|off]** turns the optimised route on or off, and a chat line says once per character that it exists.
- **Class quests** of your class are part of the route where their level begins.
- **Start over from my level** on the guide page puts you at the part for your level again.

### Fixed
- **A new character is no longer sent to another race's zone.** Right after logging in the game does not say yet where the character is. The addon then picked the zone with the most XP anywhere, and kept it once the place was known: a new Undead was told to take the zeppelin to Durotar. Now it waits for the place, and uses the last known one for a character it has seen before.

### Good to know
- The route's order comes from Questfarer by ORF Studio (GPL-3.0, https://github.com/slimbozs/Questfarer), read as data when the addon is built. Quest names, objectives, rewards and travel are Leveling Advisor's own. See NOTICE.md.
- The route leads only to quests in the addon's data: 1747 of the route's 1849 quests. The rest (mostly quests the addon's sources disagree on) are passed over; other quests fill what they leave.
- The game's quest log is limited. With many dungeon quests collected at once the log can fill up; hand some in or skip the dungeon.
- Elite and group quests of the route follow "Include elite and group quests".
- Turning the route on at a higher level starts at the part for your level; quests you have done or carry are passed over.
- **Updating:** restart the game client (new files: Data/Guides.lua, Engine/Guided.lua).

## 1.8.4 — 11 December 2026 · Release
*The dots lead to what the words name.*

### Fixed
- **The waypoint stands where the named thing is.** A step of the route can hold several things to do close to each other. The words named the first of them ("Pick up: ..."), but the waypoint and the dots led to the middle of the group, which could be well away from it. Now they lead to the quest giver for a pickup, to the turn-in place for a turn-in, and to the nearest spot of the objective for an objective. When that is done, they move on to the next thing of the step.

### Notes
- **Updating:** a /reload is enough (no new files).

## 1.8.3 — 11 December 2026 · Release
*Quests you only hand in: the item first, then the hand-in.*

### Fixed
- **Quests that are never picked up no longer get a "Pick up" step.** Some quests are only handed in when you have their item ("Locked Away": a key opens a cabinet; the cloth donations, the library's books). The addon told you to pick them up at the giver, who offers nothing without the item. Now it leads you to the item first and to the hand-in once the item is in your bags. Where the item's place is not known, the quest comes up only when you carry the item.

### Notes
- When neither the data nor the game says how many of an item such a quest takes, the addon counts one.
- **Updating:** a /reload is enough (no new files).

## 1.8.2 — 10 December 2026 · Release
*Two quests the game does not offer are gone.*

### Fixed
- **"Poisoned Water" and "Stormers and Rumblers" are no longer recommended.** The addon sent level 55 characters to Duke Hydraxis in Azshara for them, but he offers neither on Forever. Both are out of the data.

### Notes
- **Updating:** a /reload is enough (no new files).

## 1.8.1 — 10 December 2026 · Release
*The compass says what to do with a quest.*

### Changed
- **The compass names what to do with a quest.** Under the arrow a pickup now reads "Pick up: <quest>" and a turn-in "Turn in: <quest>". Before, it could show the quest's name alone, or "Turn in at ..." with no quest named.

### Notes
- **Updating:** a /reload is enough (no new files).

## 1.8.0 — 9 December 2026 · Release
*The Advisor Leveling Guide: trainer stops, the zones ahead, errands to cities, and half the memory.*

### New
- **The "Advisor Leveling Guide" page.** The main page has a new "Leveling Guide" button beside "Recommended Zones". Its page has the guide's switch, "Now" (your next step, with a button that shows it on the map), "Training" and "Ahead".
- **Trainer stops.** When new skills wait for you and a trainer of your class is on your way, the waypoint and the section lead to the trainer first ("Visit your class trainer, ..."), and your route's own step is the first "Next:" card. "On your way" means: in the city you stand in, within 250 yards in any zone, or anywhere in your zone once 4 levels of skills wait. The stop goes when you open the trainer's window. A new checkbox in the settings turns it off.
- **"Training" on the page** says since which level skills wait and names your nearest trainer, or says at which level the next skills come.
- **"Ahead": the next five zones.** The page lists the zones the guide expects to lead you through next, each with the level you reach there, or how many quests you hand in or pick up in a city. It is worked out from your character as it is now, and made again as you play.
- **Errands to cities and other zones.** A quest finished in one zone and handed in in another is now part of the guide. A city, or a zone where you only hand quests in, becomes a stop "On your way — 3 quests to turn in or pick up". It comes up when the detour is worth it, and the quests it unlocks count for it.

### Changed
- **The data takes about half the memory.** Before: quests and NPCs took 11.5 MB. Now: 5.5 MB. Each record is kept packed and unpacked when it is read.
- **A quest counts where you do it next.** Before: a quest counted in its own zone, so a zone could rank first with nothing left to do there. Now: it counts in the zone of its next step: the turn-in, the quest giver or the next objective.
- **Fewer changes of zone.** Before: the guide hopped to a zone for one to four steps and back. Now: a trip to another zone weighs four times as much against that zone's XP.
- **Boats and zeppelins are priced from anywhere on the continent.** Before: a trip to another continent cost the same from every zone unless you stood where the ride leaves. Now: the walk to the ride counts.

### Fixed
- **A new human was sent to Stormwind first.** Before: at level 1, with one quest at hand, three delivery quests in Stormwind ranked above Elwynn Forest. Now: a city where quests are only picked up never comes before the zone you stand in while that has a quest.

### Good to know
- **Restart the game** after updating: this version adds new files, and a /reload is not enough.
- The training levels are Classic's: every even level from 4. A character the addon sees for the first time counts as trained at its level, so the first stop comes at the next training level.
- The guide never sends you to another zone only for training. The page names the nearest trainer instead.
- "Ahead" counts as much XP from creatures as from quests, so its levels can differ from the zone cards, which count quests alone. It is an estimate.

### Under the hood
- The owner (9 December 2026): "dodamo jos jednu sekciju u nas guide a to je 'Advisor Leveling Guide' i kad ga ukljucis onda te on prakticki vodi korak po korak na autopilot", "treba uzet u obzir i training skillova i kad to pokupiti", and on fixed paths per race and class against the live guide: "moze zivi autopilot".
- `tools/playthrough.lua` plays a character from level 1 to 60 on the shipped data. All 56 race and class pairs: 90.7 model hours with 1.7.0's rules, 77.4 with these (the model walks everywhere and takes no flight paths, so the hours compare rules and promise nothing). A fixed order of zones, tested on one character, lost 7 hours when the character leveled 20 % slower than the run it was recorded on, so the guide stays live.
- New: `Engine/Training.lua`, `Engine/Forecast.lua`, `Core/Ahead.lua`, `UI/GuideView.lua`, `Data/Trainers.lua` (234 class trainers from QuestieDB, `python -m pipeline trainers`). `LevelingAdvisorCharDB.trained` is the level last trained at, written at TRAINER_SHOW. `Tuning.ZONE_TRAVEL_WEIGHT` 4, `TRAIN_NEAR_YARDS` 250, `TRAIN_OVERDUE_LEVELS` 4, `FORECAST_KILL_SHARE` 1.

## 1.7.0 — 9 December 2026 · Release
*Better routes: no pointless quests, items collected along the way, and legs timed with your mount and flight paths.*

### New
- **Repeatable quests without XP are never recommended.** Un'Goro's Crystal Restore, Crystal Force, Crystal Ward, Crystal Yield, Crystal Charge and Crystal Spire, Dadanga is Hungry! and the like are gone from the route, the lists and "Later". A repeatable quest that gives XP is still recommended.
- **Escort quests are skipped.** A quest where you walk an NPC somewhere and keep it alive is no longer recommended, and neither is a quest that only sends you to that NPC ("Lost!" in Un'Goro). An escort with a rare (blue) or better reward would still be recommended; the game data has none right now.
- **Items found all over a zone are collected along the way.** A quest like Crystals of Power no longer gets its own walk to one spot. The route picks it up before the tour of the zone and hands it in after it, and the quests it unlocks follow. The section's "All the time:" line names the items meanwhile, as before.
- **Quests not worth their walk are left out.** When a quest adds much more travel than its XP is worth next to the rest of the route, the route leaves it out, for example Excelsior in Stranglethorn (handed in at Booty Bay, done in the far north). It stays in the zone's lists, and comes back into the route when what is left is no better.
- **Legs are timed with your mount and your flight paths.** The route now orders its steps by time at your speed, mounted, and knows the flight points you know. Where "walk to the flight master, fly, walk on" beats walking across the zone (Grom'gol to Booty Bay, or out by Gadgetzan and back to Marshal's Refuge), the guide shows that leg as "Go to the flight master in A, fly to B", just as it does on the way to another zone.

### Changed
- Your fastest speed is remembered for the character, so after a /reload the routes are still timed at your mount's speed before you mount again.

### Good to know
- No restart is needed: a /reload is enough.
- A quest you already have in your log is never dropped by these rules: its steps and its turn-in stay.
- Flights are used only between flight points the addon has seen you know. Open a flight master's map once on each continent so it learns them.
- The escort list is checked by hand, 60 quests. If the guide still offers an escort, or skips a quest that is none, tell us the quest's name.

### Under the hood
- The owner (9 December 2026): "un goro zona bas i nije dobro poslozena ruta", "crystal restore i crystal pylon ... su repeatable questovi", "escort questovi se preskacu osim ako nemaju znacajnu nagradu", "mount 60% or 100% vs walking to gadzetan and taking a flight path that should be accounted for"; and the same day: a repeatable "could yield XP first time - so if 0xp then def skip".
- Data: quest flag bits 64 `escort` (`pipeline/escorts.py`, a hand-verified list: QuestieDB's flags also mark talks and discoveries) and 128 `rare_reward` (a reward item of quality 3 or better on outof.games).
- `Candidates.skipped` (used by `Candidates.build` and the route's chain follow-ups); `Route` ride points for scattered objectives (`Along.wideIn`), the value check (`Tuning.ROUTE_VALUE_MIN_SHARE` 0.5, judged on the greedy route) and `Route.legs` (the improver's `opts.leg`); `PlanLegs` hop makes a flight inside the zone the plan's legs; `LevelingAdvisorCharDB.speed`.
- Measured on the shipped data, straight-line yards: Un'Goro at 51 from Torwa 20,400 → 15,367 yd for the same 73,675 XP; Stranglethorn at 37 from Grom'gol 34,000 → 35,900 XP/h on foot and 47,100 XP/h with a 60 % mount and the two flight points.

## 1.6.3 — 9 December 2026 · Release
*The item a quest needs you to use now sits beside its "Next:" card too.*

### New
- **Quest items beside the "Next:" cards.** When a quest in a "Next:" card has an item to use, that item's button now sits left of the card's number, at the card's top, just like the one beside the current step. Click it to use the item; hover it for the item's tooltip. It shows the item's count and cooldown and keeps working in combat. Cards without such a quest get no button.

### Good to know
- No restart is needed: a /reload is enough.
- In a fight the buttons stay where they are. They catch up with the cards when the fight ends, as the step's button always has.
- For a macro: card "2."'s button is `LevelingAdvisorQuestItemButton2`, card "3."'s is `...Button3`, and so on. The step's button is still `LevelingAdvisorQuestItemButton`.

### Under the hood
- The owner (9 December 2026): "da se item koji moram iskoristiti u questu, pojavi lijevo ispred dijela gdje je numeriran taj quest".
- `UI/QuestItem.lua` keeps one secure button per slot: the block, then each card. Each button is made at its slot's first item, out of combat. `QuestItem.follow(block, task, cards)` gets each shown card's top and quests from the section. A card button that would overlap the button above it goes under it. No new strings.

## 1.6.2 — 8 December 2026 · Release
*A turn-in's card shows the quest's rewards, and the cards count up as you go.*

### New
- **Rewards in the "Next:" cards.** Under a turn-in, a "Rewards" line shows the items the quest gives as icons: the ones you choose from, then the ones you always get. Hover an icon for the game's own tooltip of the item and decide for yourself. Nothing is judged or compared for you.

### Fixed
- **The cards' counts didn't move.** Before: a "Next:" card showed the count from the quest data ("0/10") even after you had killed or collected some. Now: it counts from your quest log ("3/10") and goes up as you collect, like the current step above it.

### Good to know
- No restart is needed: a /reload is enough.

### Under the hood
- The owner (7 December 2026): what he had wanted from the gear question was the quests' rewards shown plainly, to choose himself, not upgrade marks. And: "uz npr crystals of power pise i broj '0/1' ili '0/15' pa kad skupim onda se poveca broj jelda?"
- `Model.stepRows` takes a live-objectives reader, and the section passes `QuestInfo.liveObjectives`. The reward icons are small frames over the card's "Rewards" line, and `GameTooltip:SetItemByID` shows each item's tooltip. No new strings: "Rewards" is the book's.

## 1.6.1 — 7 December 2026 · Release
*The upgrade marks of 1.6.0 are gone again.*

### Removed
- **"Upgrade" on the route and "Best reward for you".**
  - *Before (1.6.0):* the "Next:" cards marked a quest whose reward would be an upgrade for you, and at a reward choice a ribbon named the best one.
  - *Now:* both are gone, and the section and the quest window are as they were in 1.5.0. You asked for clear quest information, not for gear advice.

### Good to know
- No restart is needed: a /reload is enough. The file UI/Upgrades.lua that 1.6.0 added is no longer loaded, and you may delete it from the addon's folder.

### Under the hood
- The owner (7 December 2026): "ne zelim znati jel mi to upgrade ili ne. samo sam htio simple informacije o questovima na lijep nacin". The addon's code is 1.5.0's again; only the version differs.

## 1.6.0 — 7 December 2026 · Release
*Quest rewards that are upgrades for your character are marked, and at a quest's reward choice the ribbon names the best one for you.*

### New
- **"Upgrade" on the route.** In a "Next:" card, a quest whose reward would be an upgrade for you gets a green "Upgrade" mark and the item's icon after what to do.
- **"Best reward for you."** When you hand in a quest that lets you choose a reward, a ribbon under the quest window names the choice that is the biggest upgrade for you, with its icon and slot. When none of the choices is an upgrade, no ribbon shows.
- **What counts as an upgrade:**
  - **You can wear it:** the best armor type your class wears at your level (a warrior plate from 40, before that mail), or a weapon type your class uses. A cloak, a ring, a neck or a trinket suits any class. You also need its required level.
  - **Its stats suit you:** a warrior or a rogue skips a piece of only intellect, spirit or spell power, and a mage, a priest or a warlock skips a piece of only strength, agility, attack power, hit or crit. Stamina suits everyone.
  - **It beats what you wear there:** a weapon by its damage per second, anything else by its item level. A ring, a trinket or a dual wielder's one-hander is compared with the weaker of your two, and an empty slot loses to anything. A two-hander is never an upgrade while you dual wield.

### Good to know
- **Updating:** restart the game after updating, because there is a new file (UI/Upgrades.lua) and a /reload is not enough. Until you restart, there are no upgrade marks. Everything else works.
- **It's a quick rule, not a stat weight.** Item level is a rough measure: a higher item level with the wrong stats for your spec (a tank piece for a damage dealer) can still be marked. Read the item's tooltip before you choose.
- Items the game hasn't shown you yet are loaded in the background. Their mark appears a moment later.

### Under the hood
- The owner's request (7 December 2026): mark the quest rewards that are upgrades for the character, after a look at his armory (a level 52 Orc warrior who dual wields).
- New UI/Upgrades.lua: `Upgrades.check`, `Upgrades.best` and `Upgrades.forQuest` read the client's item info (`C_Item.GetItemInfo`, `C_Item.GetItemStats`) and what you wear (`GetInventoryItemLink`). It compares again when your gear changes (`PLAYER_EQUIPMENT_CHANGED`) or an item arrives (`GET_ITEM_INFO_RECEIVED`).
- The ribbon reads the reward choices the game shows (`GetQuestItemLink`), not our data, so it matches the quest window exactly.
- Two new strings in 8 languages: "Upgrade" and "Best reward for you".

## 1.5.0 — 6 December 2026 · Release
*"Next:" as a card per step, the creatures an item drops from as targets to click, and the compass telling you what to do once you reach the area.*

### New
- **Targets under "Collect …".** A "Collect …" line shows the creatures the item drops from as small buttons, each with the marker icon you chose in the settings. Click one to target that creature and put the marker over its head, so you can see where it is. This works when it is near and you are out of combat; in combat the buttons dim. Hover one for what a click does.
- **The compass at the area.**
  - *Before:* when you reached the waypoint of an objective, the compass hid.
  - *Now:* it stays and says what to do there, with your count, for example "Kill Tar Beast around this area 2/8". It shows no arrow or distance until you are 150 yards away or the objective is done. Pickups and turn-ins hide on arrival as before.

### Changed
- **"Next:" shows a card per step.**
  - *Before (1.4.0):* one line per quest, with the quest's name, the words and the count packed into it.
  - *Now:* each step is a small card. It starts with its number and where it is: the NPC for a pickup or a turn-in, otherwise the zone. Under that comes each quest's name in gold, and under each name what to do there: the objectives with the item's icon and your count, "Turn in" with the XP it gives, or "Pick up".
  - Hover a card for its quests. A click shows its place on the map, and Ctrl+Right-click opens the step menu.
- **Steps shown: 5 by default** (it was 10), because a card is taller than a line. If you set it yourself, your setting stays.

### Good to know
- **No restart needed:** a /reload is enough after updating from 1.4.0.
- **Marker icons:** a target shows the marker you chose in the settings, the same one Shift+click puts on. A creature's picture is not available until you target it.

### Under the hood
- The owner's requests (6 December 2026): "taj 'drops from' bi trebala biti lista targeta sa ikonama da mogu kliknut na svaku da ju targetam i markam"; "'next:' bi trebao biti lijepsi i pregledniji"; "kad dodem do nekog podrucja, pise 'kill XXXX around this area'". The mockup was approved before the build.
- **Targets.** `QuestInfo.objectiveDroppers` gives up to 3 names and their NPC ids. The section lays them out in rows under the line, and each takes Mark's secure cover, the same one the Shift+click marking uses.
- **Cards.** One text per step, built from `Model.stepRows`, with the quest names in the tracker's title colour.
- **Compass.** `Tuning.WAY.COMPASS_AREA_YD = 150`.
- **New strings in 8 languages:** "%s around this area" and "Pick up".

## 1.4.0 — 6 December 2026 · Release
*A clearer "Next:" list, an "All the time" line for things to pick up all over a zone, dots that keep to the road, and the way into a cave.*

### New
- **"All the time:"** Under your step, one line names what your quests ask for all over the zone you are in, each with the item's icon and how many you have: "All the time: [Red Power Crystal] 3/7 [Blue Power Crystal] 0/7 …" in Un'Goro Crater with Crystals of Power. Hover it for the items' names, counts and quests. It shows only while you are in that zone, and an item leaves it once you have enough.

### Changed
- **The "Next:" list is easier to read.**
  - *Before:* one dimmed line per step, its things to do joined with " + ", with no quest name and no count.
  - *Now:* one line per quest, numbered by step ("2.", "3.", …); a step's second quest is indented under the first. An objective's line starts with its quest's name in gold, then what to do and the item's icon with your count: "2. Crystals of Power: Collect Red Power Crystal [icon] 3/7". Pickups and turn-ins read as before ("Pick up … from …", "Turn in to …").
  - Hover a line for its quest's name and its things to do. A click shows its place on the map, and Ctrl+Right-click opens the step menu.
- **"Collect … along the way" knows where things really are.**
  - *Before:* it looked for an objective only at the one place the quest data gives. Un'Goro's Power Crystals stand all over the zone but were never named along the way.
  - *Now:* it also looks for every spot where the objects stand (taken from QuestieDB). Things that stand all over your zone go on the "All the time" line instead.
- **The dots on the map keep to the road.**
  - *Before:* a walk off the road counted 1.6 times its length, and the dots cut across fields at the road's bends.
  - *Now:* a walk off the road counts 2.5 times its length, and the dots follow the road round its bends. They leave the road only when it goes more than 2.5 times as far. Orgrimmar to the Crossroads now follows the road over the bridge.
- **The way into a cave.**
  - *Before:* when a quest's place was in a cave, the dots led to the ground above it, often onto the hill over the cave.
  - *Now:* the dots lead to whichever is reachable, the ground or the cave's floor below, so a place in a cave is reached through its entrance. The same goes for the Turn-in route's stops.

### Good to know
- **Updating:** restart the game after updating, because there is a new file (Data/Spawns.lua) and a /reload is not enough. Until you restart, there is no "All the time" line, and "along the way" uses only the quest data's places. Everything else works.
- **Caves:** the quest data has no height, so the dots choose between the ground and a cave's floor by which one they can reach. Please report a cave the dots still lead past (the issue form "Path or order issue").

### Under the hood
- The owner's requests (6 December 2026):
  - "zasto mi ne govori da pokupljam stvari usput kao crystale razne boje?";
  - "jel mozes taj 'next' ipak napraviti da bude bolje i korisnije prikazano? sto je quest, koji itemi";
  - "'all the time:' - look for crystals (i onda ikone itema koje trazim plus brojanje)";
  - "breadcrumbsi na mapi bi trebali fakat pratit maksimalno cestu";
  - "trebao bi te fino vodit do ulaza u cave".
- **Spawns.** `python -m pipeline spawns` writes Data/Spawns.lua (116 KB): QuestieDB's spawns of the 539 objects that quests' objectives are gathered from, 8,657 places in all. It keeps one per 1.5 % square, and at most 64 per object and map.
  - `Along.near` finds the spawn nearest the way.
  - `Along.anywhere` lists the objectives whose objects stand all over a zone: 8 or more spawns, spread over 30 % of the map or more.
- **The road.** `Tuning.WAY.ROAD_FACTORS` = 1.0, 1.5, 2.0, 2.5 by how much of a stretch is road, and the avoidance factors keep their "1.5 times" rule (3.75). A node reached along a road, or that a road leaves, is never smoothed away.
  - On the 20 test ways (`tools/way-eval.lua`), every way is found or missed as before; a few follow the road further.
- **The cave.** The way's target and the Turn-in route's stops join the nearest walk-graph nodes of each layer, as the player already did. A cave or building map still joins the floor.
- **The lines.** `Model.stepRows` splits a step's open actions by quest. The section numbers the steps, and for an objective puts the quest's name first. Two new strings are in all 8 languages: "All the time:" and "Pick these up wherever you see them in this zone."

## 1.3.1 — 6 December 2026 · Release
*Higher-level quests with nothing to fight are recommended, and a quest done right by its giver is handed in at once.*

### Changed
- **An orange quest with nothing to fight is recommended.**
  - *Before:* the guide recommended only yellow and green quests. An orange quest (3 or 4 levels above you) waited in "Later — too high for now", even one that only needs something picked up off the ground. At level 51 in Un'Goro Crater, Uncanny Crystal (level 55) waited there, though its crystal lies right by the entrance.
  - *Now:* an orange quest whose every objective is an object to use or an item found in an object (a crystal, a chest, a plant on the ground) is recommended like a yellow one. It is in your zone's route and in the lists, and it counts for the zone's ranking.
  - Orange quests that need a fight stay in Later: a kill, a drop from a creature, or anything the data cannot tell. So do red quests (5 or more levels above you).
- **A quick quest is handed in at once.**
  - *Before:* the route ordered a zone for its shortest clear time. A quest whose objective and turn-in lie right by its giver could be carried to the zone's end. Uncanny Crystal was picked up at step 1, its crystal fetched at step 14, and handed in at step 35.
  - *Now:* a quest whose objectives and turn-in all lie within 250 yards of its giver is done and handed in right after you pick it up: pick up from Torwa Pathfinder, the crystal 200 yards away, back to Torwa. Steps on the way there stay in between.

### Good to know
- **Orange in the lists:** a recommended orange quest keeps its orange colour in the book and the section, so you can see it is higher than you.
- **No restart needed:** a /reload is enough after updating from 1.3.0.

### Under the hood
- The owner's report (6 December 2026): "doso sam u ungoro. kao lvl 51. zsto mi odma na ulazu nije reko da pokupim uncanny crystal koji je lvl 55", and "ako se radi o ubijanju higher lvl mobova, onda se taj quest ne preporuci jednako kao i pokupljanje predmeta s poda".
- **The rule.** `Candidates.noFight`: a quest has objective data, and every objective is kind 2 (an object) or kind 3 found in objects (`fromKind` 2). `Candidates.fitsQuest` and `Candidates.recommendable` let such an orange quest through, and so do Route's chain follow-ups.
- **Quick quests.** `Route.quick`, with `Tuning.ROUTE_QUICK_YD = 250`, pulls a quick quest's objectives and turn-in up behind its pickup, as the timed quests' rule does. It runs on the greedy route and, through `opts.post`, on the optimizer's result.
- **The route evaluation** (`tools/route-eval.lua`, 104 cases):
  - XP 5,656,890 → 5,666,970 in 156 h 35 min → 159 h 57 min, as the routes take more quests and some zones' rankings change.
  - Quick quests alone cost 51 minutes over the 104 cases (0.5 %).
- **Golden cases on the shipped data:**
  - at 51 by Torwa Pathfinder, for Horde and Alliance alike, Uncanny Crystal is picked up first, the crystal is fetched next, and it is handed in after that;
  - The Apes of Un'Goro (a kill quest at 55) stays in Later.

## 1.3.0 — 5 December 2026 · Release
*The way through the passes between zones: the Turn-in route and the dots on the map now follow the roads and passes from zone to zone, not a straight line over the mountains. Also: the section's top stays put, and a flight moves the waypoint on as soon as you take off.*

### New
- **The whole Turn-in route on the map follows the ground.** Every walk of the route is drawn as gold dots along the roads and through the passes between zones, not only the walk to the next stop. The walks are found in the background, one after the other, after the way to your next stop. Until a walk is found, or where none is found, its gold line runs through the passes it takes, never straight across a zone's border. Flights, boats, zeppelins, the tram, portals, the Hearthstone and swims keep their straight gold line.
- **The way to your next point goes through the passes.** When your next point is in another zone, the dots are found piece by piece: to the pass, from pass to pass, then to the point. A road that bends far from the straight line is now found. If one piece is not found, the dots stop at the end of the last piece found.
- **The compass points along the way.** While the dots show and you are on them, the compass arrow points about 40 yards ahead along them, not straight at the target over a cliff. The yards it shows are still the distance to the target.

### Changed
- **Walks from one zone into another go through the passes.**
  - *Before:* the guide priced every walk as a straight line, mountains or not. A Horde character with quests to hand in at Gilveradin Sunchaser in The Hinterlands was sent to Hammerfall, which is nearer in a straight line, and from there over the mountains into The Hinterlands.
  - *Now:* a walk into another zone goes to a pass out of your zone, through the passes, then on to the point. The guide knows 349 such passes, every place a character can walk from one zone into the next, taken from the game's terrain. In that case the route flies to Tarren Mill and takes the road from Hillsbrad into The Hinterlands. This applies to the Turn-in route, to the way into your route's next zone, and to the time estimates.
- **The Leveling Advisor section's top stays where it is.**
  - *Before:* next to the quest tracker the section followed the tracker on every update, so its top moved up and down as the tracker grew and shrank with your quests. Dragged into the middle of the screen, it was anchored by its middle and grew both up and down.
  - *Now:* once the section is placed, its top stays where it is and its lines fill downwards. A drag is saved by the top edge. A spot saved by an earlier version is kept by its top from the first update.

### Fixed
- **Flying, the waypoint stayed on the town you flew from.** Before: during a flight, the pin and the map's line still pointed at the flight master you had left. Now: as soon as you are on the taxi, the flight counts as taken, and the waypoint and the line move to the next point of the route, both on the Turn-in route and on the way into your route's next zone.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: Data/Passes.lua, Engine/Passes.lua, Core/JourneyWalks.lua). Until you restart, the guide prices walks in a straight line and draws the route as before. Everything else works.
- **Walks within one zone are still straight** when the guide orders your steps. Mountains inside a zone come later.
- **Some passes are one way.** A ledge you can drop down but not climb is a pass in one direction only. A pass that starts on a ledge your zone's ground never leads to is not used to leave the zone. The pass between Arathi Highlands and The Hinterlands is such a ledge.
- **Placed under the quest tracker**, the section no longer moves down when the tracker grows, so a long tracker can now reach over it. Drag the section by its header to where you want it.
- **The Steamwheedle Port boat to Riverglades** is confirmed in game for both factions.

### Under the hood
- The owner's report (5 December 2026): "trebao sam ic u tarren mill i onda kroz put koji vodi u hinterlands … moras UVIJEK gledati gdje su prelazi izmedu zona i prema tome racunati put i tako ga i iscrtati na mapi". Also: "vrh bi uvijek trebao biti anchor", and "kad letim na flying pathu … maknuti pin sa mape na iduci point".
- **The passes.** `python -m pipeline passes` derives them from the shipped walk graph (Data/Walk*.lua) and Shortest Path Forever's zone map. It writes Data/Passes.lua, 57 KB: 349 crossings (194 in the Eastern Kingdoms, 155 in Kalimdor) and 2,460 walks between a zone's passes inside it.
  - Crossings closer than 100 yd merge into one pass. A pass longer than 400 yd along its border is split.
  - A crossing is flagged when a walk from a point cannot start there (its start is a ledge the zone's ground never reaches) or cannot end there (its landing never leads to the zone's ground). A zone's ground is its strongly connected parts of 500 nodes or more, plus its largest part.
  - Engine/Passes.lua searches them with Dijkstra, and makes no table per search.
- **The Turn-in route's planner** (Engine/Journey.lua) prices a walk across zones as the shortest chain through the passes. It falls back to the straight line when no chain joins the two zones, so a gap in the data drops no quest. Each step carries `via`, the passes of the walk before it.
  - The route's own evaluation (`tools/journey-eval.lua`, 546 cases) now totals 729 h instead of 597 h, because the walks are priced as the ground allows. The fastest order still matches the brute-force optimum on all 240 small cases.
  - A plan takes up to about 15 ms longer: at most 121 ms, without the JIT.
  - The zone route's own order (`tools/route-eval.lua`) is unchanged.
- **The way** (Core/Way.lua) searches its pieces with the new `WalkRoute.chainJob`. The background walks of the Turn-in route (new Core/JourneyWalks.lua) search only while the way does not. They keep at most 12 walks, and never search in combat.
- **Golden cases on the shipped data:**
  - the owner's Horde case flies to Tarren Mill, and the same plan without the passes flies to Hammerfall;
  - Tarren Mill's flight master to Gilveradin Sunchaser walks 1,790 yd through the Hillsbrad pass;
  - from Hammerfall it is 3,233 yd, through Hillsbrad.

## 1.2.0 — 3 December 2026 · Release
*A welcome window and a guided tour, a guide that asks before it changes zone, "Recalculate route", and quests that share an item collected together.*

### New
- **The welcome window.** The first time you enter the world with 1.2.0, a few seconds after login and never in combat, a window says what the advisor does: "Where to level next.", "Step by step." and "Always in view.", and that a short tour takes about a minute. Click "Start the tour", or "Not now" to close it.
- **The guided tour.** Eight steps, each with a card ("Step 3 of 8") beside a gold glowing ring round the real part of the interface it is about:
  1. the minimap button (click it, or press Next);
  2. the book's zone cards and the dungeon card (the tour opens the book);
  3. the book's route page and its "Guide: On" button;
  4. your current step in the Leveling Advisor section;
  5. the right-click menus, "Recalculate route" and Ctrl+Right-click on a step;
  6. the way on the world map (the tour opens the map, and closes it on the next step);
  7. the compass;
  8. changing zones (the zone prompt below, as a demo whose buttons do nothing).
  - Back, Next and Skip tour move through it; a closing window, "You're ready", says how to start it again.
  - The tour hides in combat and comes back at the same step after the fight. Escape ends it. When the thing a step is about is hidden (the section turned off, say), the card shows in the middle of the screen without a ring.
  - **Start it again any time:** "Show the tour" in the minimap button's right-click menu or the section's right-click menu, the "Show the tour" button in the settings, or `/advisor tour`.
- **The guide asks before it changes zone.** Your route keeps its zone until you say otherwise. When you enter another zone that has 2 or more quests for you, our own window near the top of the screen asks "You're in Feralas now. Plan your route here?": "Plan here" plans the route there from where you stand; "Keep my route" (or Escape) keeps it, and you are not asked again in that zone until you leave it and come back.
  - **After a level-up**, when the route is taking you away from your zone and that zone now has enough quests for you again: "Tanaris has 3 quests for your level now. Stay here?" with "Stay here" and "Keep going". This also asks while the guide is still finishing the last quests of your log there.
  - **It doesn't ask** in a zone on the way to your route's zone, in the route's own zone, in a city or an instance, or for a step over a zone's border and back (that is no entering the zone, and an answer holds through it). It waits while you are in combat, dead or running back to your corpse, on a flight, on the boat or zeppelin your route takes, in an instance, during the Turn-in route, or while the guide is paused or off, and asks once that is over.
  - **A timed quest** you take in the zone you are in, when that is not your route's zone, asks "Plan your route here?" again, also after "Keep my route".
  - **No question needed:** your first route of the session and "Recalculate route" choose the zone directly.
  - Drag the window anywhere; it keeps its spot.

### Changed
- **"Recalculate route".**
  - *Before:* the right-click menus' entry was called "Best route from here".
  - *Now:* it is called "Recalculate route", in the same places, with the tooltip "Plans the best route again from where you stand." It plans the best route from where you stand, the zone included: in a zone with 2 or more quests for you, that zone becomes your route's without a question.
- **Quests that need the same item are collected together and handed in together.**
  - *Before (1.1.0):* with 7 Water Pouches and two quests that need 5 each, the guide handed in one quest, then sent you to collect 3 more for the other.
  - *Now:* the guide collects all 10 first, then hands both in, one after the other. Neither quest counts as complete until your bags hold enough for both: both objective lines read "Water Pouch 7/10 (2 quests)", and the Turn-in route leaves both out until then. Under the step, a dimmed line says "Keep them: 2 quests need 10."; its tooltip: "Other quests in your log need these too. Don't sell or destroy them."

### Fixed
- **The guide no longer moves your route to another zone on its own.** Before: on the way to another zone, stopping in a zone with 2 or more quests for you (a boat landing there, or a detour off the way) could make that zone the route's, without a word, and so could walking back into a zone whose last quests the guide had been finishing. Now: the route keeps its zone, and the guide asks first (see New).

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: UI/ZonePrompt.lua, UI/Tour.lua). Until you restart there is no welcome window and no tour, and the guide does not ask before a zone change: it keeps your route's zone, and "Recalculate route" moves it. Everything else works.
- **The welcome window shows once per account,** also for players who had an earlier version, the first time they enter the world with 1.2.0 after the restart. "Not now" closes it for good; the tour stays a right-click away.
- **When your route's zone runs out,** the guide still moves on to the next zone by itself, with the dimmed line saying why: that is your route going on, not a change of zone, so nothing asks.
- **After a /reload or a new login,** the guide keeps your route's zone (it is saved for each character) while that zone still has quests for you; otherwise the first route is chosen afresh, without a question.

### Under the hood
- The owner's requests (3 December 2026): a first-run screen and a guided tour, "kao wizard koji ti pokazuje po interfaceu sto da kliknes i sto da radis"; a prompt on a zone change, "you switched zone, should we adjust your leveling advisor?"; "recalculate route" in the right-click menu; and for a shared item, "nek skupim za sve questove dovoljno i predam ih odjednom", with a short "keep them" note.
- Core/PlanRoute.lua keeps the zone the route is committed to. It changes only on the first plan, as the route goes on from its own zone, and through `Plan.commit` (the prompt's yes and Recalculate route). It is kept in `LevelingAdvisorCharDB.route` and read back at login or a /reload. While you stand elsewhere, that zone is pinned first in the ranking (while the route finishes a zone's last quests, the zone it goes on to), so neither the zone you are in nor a new ranking takes the route over. Walking about a zone still never plans again (1.0.0).
- The zone prompt is our own window (`Style.dialog`, now shared with the abandon confirm), never StaticPopup. The tour is new UI/Tour.lua: our own plain frames at FULLSCREEN_DIALOG, never Blizzard's tutorial frames or anything secure. Its ring is anchored to our own frames; round the world map it follows the map's rect, read at most every 0.5 s, without a table per tick. The map is opened and closed only out of combat. `LevelingAdvisorDB.tourSeen` records that the welcome window was seen.
- The 1.1.0 hand-in order for shared items is gone: the order between quests, the route's waits, the optimizer's wait pairs and the re-plan on a late wait. Core/Adapter.lua now keeps every quest that shares an item open until the bags hold the sum. The offline route evaluation (`tools/route-eval.lua`) is unchanged.
- New specs cover the tour (the welcome window once, each step's ring and fallback, the minimap click, the world map, combat, Escape, the ways to start it, and step 8 with the real zone prompt), the zone prompt (a landing off the way, Plan here, Keep my route, each wait, the commits without a question, the demo, and the level-up on the shipped data: a level 46 Orc in Tanaris reaching 47), and shared items on a fixture and on the shipped data (Tanaris' Water Pouch quests 379 and 1707 with 3, 7 and 10 pouches).

## 1.1.1 — 3 December 2026 · Release
*Timed quests first, the way back to your corpse, and no more Alliance boats for the Horde.*

### New
- **The way back to your corpse.** While you are a ghost and the guide runs, the dots on the map and the minimap lead back to your corpse in light brown, and the compass points there and says "Run back to your corpse"; once you are alive again, they lead to your guide's step in gold.

### Fixed
- **Timed quests come first.** Before: after you picked up a quest with a time limit, the guide could send you around the zone before it, as if it had all the time in the world. Now: once a timed quest is in your log, its steps and its turn-in come next; only steps at the same place or right by the way stay in between. While the step is the timed quest's, the section shows the time left under it, for example "29:41 left", and warns in red when the time left gets close to what the route needs. The game tells us a quest is timed only once it is in your log.
- **Horde characters were sent on Alliance boats.** Before: a Horde character in Tanaris or Dustwallow Marsh could be told "Take the boat to Wetlands", from Theramore, an Alliance town. The Turn-in route and the zone ranking could take the Alliance boats between Menethil Harbor, Theramore, Southshore, Auberdine, Rut'theran Village and Stormwind too. Now: those boat routes are Alliance only, so a Horde character's route to the Eastern Kingdoms takes the zeppelin from Durotar. The Steamwheedle Port boat to Riverglades stays open to both factions until it is checked in game.

### Changed
- **Why the guide leaves your zone.** Before: the guide sent you to another zone without saying why, even while your zone still had a quest for you. Now: when the route takes you out of your zone, a dimmed line under the step in the Leveling Advisor section says why, for example "Tanaris: only 1 quest left for your level, more at level 47", or "Tanaris: no quests left for your level". When the guide picks your next zone, it stays in yours while 2 or more of its quests are yellow or green for you; with fewer, it takes you where you get the most XP. Once it has set out for another zone, it keeps going there (in 1.2.0 it will ask you first). The line's tooltip says so.

### Good to know
- **Updating:** from 1.1.0 a /reload is enough. From 1.0.0 or earlier, restart the game (1.1.0 added new files).
- **The way back to your corpse** needs the corpse on your continent and outside an instance; where the game doesn't tell us where it is, there are no dots and no compass.
- **Timed quests:** the game tells us a quest has a time limit only once it is in your log.

### Under the hood
- The owner's report (3 December 2026): a Horde character of about level 46 in Tanaris was sent to the Alliance boat, and the guide recommended another zone for 8 quests over Tanaris; he found it "very confusing and buggy". Since 26 November the boats came from OpenMap, whose rows have no faction field. The pipeline now names the Alliance-only boat routes (`ROUTE_FACTIONS` in pipeline/poi.py); the rebuilt Data/Zones.lua differs only by `faction = 1` on those nine links.
- New specs check on the shipped data that a Horde character's Turn-in route, the zone route's legs and the zone ranking never take an Alliance link, and an Alliance character's never a Horde one.
- Timed quests are read from the client (`C_QuestLog.GetTimeAllowed`); our data sources carry no time limits. The route moves a timed quest's remaining steps right after its pickup, and the optimizer keeps that order. The clock is set at most once a second without making a table per tick.
- The way back to your corpse reads `C_DeathInfo.GetCorpseMapPosition` on your map and its parents, and the same walk data as the way to your step.
- The owner's reports (3 December 2026): a timed quest of 2 hours the guide did not lead to first ("me salje okolo"), the corpse marker, and a different colour for the "revive run".

## 1.1.0 — 3 December 2026 · Release
*How long a zone takes and the level you reach there, on its card; your quest item beside the step; things to pick up on the way.*

### New
- **Estimates on the zone cards.** Each recommended zone's card has a new line under its XP: about how long the zone takes and the level you reach when you finish it. A level 21 Horde warrior at the Crossroads sees, for example, "~2 h 11 min · level 22 (75%) at the end" on The Barrens, "~40 min · level 21 (43%) at the end" on Stonetalon Mountains and "~29 min · level 21 (14%) at the end" on Ashenvale.
  - The time is the zone's route at your running speed (mounted once you ride), about 30 seconds for each quest step, plus the trip there when you are elsewhere, by the same roads, boats, flights and Hearthstone the guide would take.
  - The zone your guide is in counts the steps left on your current route. The other zones show a first figure at once and a closer one a moment later, once their fastest order is worked out.
  - The level counts each turn-in at the level you will have by then.
  - Hover the card: its tooltip says what the line assumes.
- **Estimates on the dungeon card.** The recommended dungeon's card gets the same line, for example "~1 h 0 min · level 21 (86%) at the end" for Wailing Caverns: a typical run, the XP of your quests there, and your share of the creatures' XP.
- **The quest item button.** When the quest of your current step has an item to use (the one Blizzard's quest tracker shows beside it), a button with that item appears left of the step in the Leveling Advisor section. Click it to use the item. It shows the item's count and cooldown, and its tooltip is the item's. A button already shown keeps working in combat; a new one waits for the end of the fight.
- **"Collect … along the way."** Under the current step, up to two lines name things other quests in your log need that lie by your way there, for example "Collect Fungal Spores along the way 0/4" on the way from the Crossroads to the zhevras. They follow the dots on the map when there are dots, else the straight line to the step.
  - Only things you pick up from the ground count, never drops from creatures, and never your current step's own objectives.
  - The count is live, a line goes once you have them all, and the next one takes its place. Lines you have walked past go.
  - Click a line to see its spot on the map.
- **A click opens the quest log too.** Clicking a quest in the Leveling Advisor section opens it in the Map & Quest Log as well as on the map, so you don't have to look for it in the log. The tooltip says "Click: show on the map and the quest log." where that is so. A quest you have not picked up yet opens the map only, and in combat the quest log stays closed.

### Fixed
- **Two quests that need the same item.** Before: with 7 Water Pouches both quests needing 5 showed complete, so the guide sent you to hand in both. Now: the addon shares your real bag count between them in turn-in order; the second shows 2/5, and the guide hands in the first before sending you to collect 3 more for the second; the objective line reads e.g. "Water Pouch 7/10 (2 quests)". A quest that still needs items also keeps its quest item button.
- **The settings fit their window.** Before: with many settings the list ran past the window and could not scroll. Now: the settings scroll inside the window.

### Good to know
- **Updating:** Restart the game after updating from 1.0.0; a /reload is not enough (new files: Engine/Estimate.lua, Engine/Along.lua, UI/QuestItem.lua). Until you restart there are no estimate lines, no item button and no "along the way" lines; everything else works.
- **Estimates are estimates.** They assume you go straight from step to step and spend about 30 seconds at each. How fast you kill, a busy zone, deaths and the way the ground lies all change real times. Use them to compare one card with another.
- **Dungeon numbers** assume a group of 5 and not a full clear. In a group of 5 each player gets about 28% of a creature's XP (the game's group bonus), and a typical run kills about 90% of the creatures. The run times are typical leveling groups' runs, not speed runs. The creature lists come from QuestieDB, but how many of each a dungeon holds is our estimate. Dungeons new in WoW: Forever have no creature data yet: their line counts your quests only, and their run time is a rough estimate from their number of bosses.

### Under the hood
- The owner's requests (3 December 2026): the time and the level at the end on the zone and dungeon cards ("koji lvl ce lik bit kad zavrsi zonu? to da se vidi na slicicama zone? ili dungeona"), with dungeon creature XP cut by 10% because groups never clear everything; the quest item left of the active step; "collect XYZ along the way"; and a section click that also opens the quest in the quest log.
- New Engine/Estimate.lua replays a route in the route optimizer's own cost model, with the classic XP-to-level table (now in Engine/Tuning.lua) and the classic kill XP formula. A card's first figure is its greedy route; the optimizer then runs in slices of at most 8 ms, one per frame, and the line changes once, usually under half a second later. Measured on interpreted Lua (`luajit -joff` and Lua 5.5), a card takes at most about 3 ms (Riverglades' 81 steps) before its optimizer slices, and the dungeon line well under 0.1 ms.
- The data pipeline gives every dungeon a typical run time and the 25 classic ones their creature lists (levels and elites from QuestieDB Forever, counts curated).
- New Engine/Along.lua finds the things to pick up along the way without making a table per call (about 0.3 ms with 25 quests in the log). New UI/QuestItem.lua is our own secure item button on UIParent; nothing touches Blizzard's quest tracker or its item buttons.
- New specs cover the estimates (the guide's plan, the optimizer's order, the trip, combat, a newer recommendation, a /reload-only update), the quest item button in and out of combat, the along lines and the quest-log click.

## 1.0.0 — 3 December 2026 · Release
*Leveling Advisor leaves beta: the guide now keeps your route while you move about a zone, and plans a fresh one from where you stand when you ask.*

### New
- **"Best route from here."** Plans the most rewarding route from where you stand right now. Find it in the minimap button's right-click menu and in the section's right-click menu. The waypoint moves to the new route's first step, and chat says "New route from here."
  - The new route starts with the ready step nearest to you, unless another order clears the zone at least a minute faster. After that it follows the zone's fastest order.
  - It is there while the leveling guide runs. It is greyed out while the guide is paused or off (its tooltip says to click "Resume leveling guide" first), and it is not offered during a Turn-in route.
  - In combat, chat says to try again after the fight.
  - Its tooltip reads: "Plans the most rewarding route from where you stand. Otherwise the guide keeps your route until you change zones." It is translated into all 8 languages.

### Changed
- **Your route stays while you move about the zone.**
  - *Before:* the guide threw your route away when you stood about 400 yards nearer a later step than the one it showed, and that far off the way to it, on two checks in a row. The new route started with the quest nearest to you, so drifting a little on auto-walk on your way to a quest could send you to another one.
  - *Now:* the route stays until you go to another zone (after two checks there, as before; a cave or a building inside the zone still counts as the zone), take or abandon a quest the route would do, a step becomes impossible, or a level-up or another dungeon changes the route's quests. The dots on the map keep leading you back to the same target. For a fresh route, use "Best route from here".

### Good to know
- **Updating:** Restart the game after updating from 0.10.0; a /reload is not enough (new file: UI/Abandon.lua). Until you restart, the step menu (Ctrl+Right-click) has no skip or abandon entries; everything else works.

### Under the hood
- The skip and abandon actions (the confirm, the destroy prompts, the pending abandons) moved out of UI/Menu.lua into the new UI/Abandon.lua; Menu keeps the menus. The way is told the guide's target through `Way.useTarget` instead of reading the UI, and the way and the compass share one world-position helper.
- The in-zone "off the way" check is gone. The check that a trip to another zone has left its legs' way stays as it was.
- New specs cover a long drift inside the zone, a cave far off the way, the menu entry in each guide state, the click, combat, and the new route's first step and waypoint. The specs that expected the old re-plan now expect the route to stay, or ask for "Best route from here".
- The owner's request (3 December 2026): "zadrzava tvoju rutu osim ako se bas znacajno ne maknes, tipa odes u drugu zonu" (keep my route unless I really move away, for example to another zone).

## 0.10.0 — 3 December 2026 · Beta
*The way on the map: gold dots on the world map and the minimap lead you along the walking way to the guide's waypoint.*

### New
- **The way on the map.** Gold dots on the world map and the minimap lead you along the walking way to the guide's waypoint: along the roads, round cliffs, buildings and water, over bridges and up the ramp to an NPC on a hill. You no longer have to look for the way up. The dots stay until you are within 10 yards, after the game drops its waypoint at about 40.
  - The way never leads up a cliff (a ledge is taken downhill only) and never crosses water inside a zone.
- **Round the other faction and dangerous areas.** The way goes round the other faction's towns and camps, and round areas 5 or more levels above you, when a reasonable detour exists. It is a cost, never a block: with no way round, the dots still go through.
  - A reasonable detour is up to 2.4 times as long on like ground, and up to 1.5 times off the road round a town's road.
  - Example: an Alliance way past the Crossroads goes round the town (1,048 yd instead of 957); a Horde one goes through.
- **Dots on the world map.** They are 12 px apart and 6 px wide at every zoom, on zone and continent maps, under the map's pins.
- **Dots on the minimap.** They are 10 px apart at every zoom, indoors and out. They turn with a rotating minimap and stop at its round edge. Clicks, pings, tooltips and the zoom buttons work as before.
- **Two new settings,** both on by default: "Show the way on the world map" and "Show the way on the minimap" (`/advisor settings`), each with a tooltip. With both off, nothing is computed.

### Changed
- **The Turn-in route's gold line on the world map.**
  - *Before:* the gold line ran from you through the stops.
  - *Now:* while the dots lead you to the next stop, the line starts at that stop, and the dots are its first leg.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: Data/Walk0.lua, Data/Walk1.lua, Data/Walk2991.lua, Engine/WalkGraph.lua, Engine/WalkRoute.lua, Core/Way.lua, UI/WayMap.lua and UI/WayMinimap.lua). Until you restart there are no dots; everything else works as in 0.9.2.
- **Where you see no dots:** where the addon does not know the ground, it shows nothing, and the waypoint and the compass work as before. This happens in instances and on the tram, for a target on another continent, more than 5,000 yards away or across a lake, and for a quest you track yourself from the quest log.
- **When the way is looked for:** a new waypoint, a Hearthstone, a portal or a flight's landing, leaving an instance, and walking more than 30 yards off the way for 2 seconds. A target too far at first gets its way once you are 100 yards nearer. Never in flight and never in combat: the dots already drawn stay and keep up with you, and a search waits for the end of the fight.
- **Performance and memory:** a search runs in small slices of at most about 8 ms, one per frame. The walk data takes 2.79 MB on disk and 2.71 MB in memory after login; the longest search measured peaks at about 4.2 MB in use, and WoW's Lua may need up to about 0.8 MB more.
- **Privacy:** the addon does not record or learn your trails.
- **Known limits:**
  - Through forest and rough ground the dots may zig-zag a little along the walk graph's 32-yard blocks.
  - The addon does not read your height, so near a bridge or a terrace the way may start on the level above or below you.
  - A square-minimap addon cuts the dots' circle at the corners.
  - The walking maps follow Shortest Path Forever's bake of client 1.60.1. They are rebuilt after Forever patches once it re-bakes.
- **Credits:** walking maps from Shortest Path Forever by Cillian Berragan (GPL-3.0-or-later), baked from the WoW: Forever client's terrain with TrinityCore's tools (GPL-2.0-or-later; Recast/Detour, zlib); road coverage from the client's road textures, with Polestar's reviewed road-texture list (Fitz, GPL-3.0-or-later, used with permission). Leveling Advisor is not affiliated with these projects, and they are not needed in game. They are named in the README, `NOTICE.md`, the settings' About line (`/advisor about`) and the data files' headers.

### Under the hood
- The owner's choices (3 December 2026): Shortest Path Forever's walking maps as data only, at build time ("Da, samo podaci"); data derived from the client's terrain is fine with credits ("Da, OK"); the full walk graph at once ("Odmah puna mreža"); go round the other faction and the dangerous areas ("Zaobilazi"); up to 5 MB in game.
- The dots sit on the addon's own layer on the world map (no map pin, no hook) and on the addon's own frame on the minimap, with the mouse off.
- The walk graph is built by the data pipeline (`python -m pipeline walk`) from Shortest Path Forever at a pinned commit, gated at 3,000,000 bytes; the release build checks it too. The compass and the way share one target.
- New specs cover the triggers, combat, the settings, both views driven by the real way, a /reload-only update and real ways on the shipped data.
- Measured on interpreted Lua, as WoW runs it (`tools/way-eval.lua` under `luajit -joff` and Lua 5.5):
  - Walk data: 2.79 MB on disk (gate 3.00 MB), 2.71 MB in memory after login. A tile decodes in 0.16 ms on average (0.19 ms on Lua 5.5), 0.44 ms at worst (0.51 ms).
  - 20 sample ways (bridges, docks, the Gold Road, Auberdine to Astranaar, the Darkshore road, the Crossroads both ways, seeded ways on each continent and Zephras Isle): 17 found. The other 3, seeded pairs, have no walk between them inside the search's box, and show nothing.
  - Auberdine to Astranaar (3,615 yd straight) is 4,207 yd: 4,341 nodes expanded, 67 ms in 10 slices. The Darkshore road way is 568 yd for 528 straight, in 2 ms.
  - The longest slice is 7.8 to 8.1 ms, except the one in which the search's arrays grow on long ways (9 to 11 ms).
  - Memory after the 20 ways: 3.2 to 3.3 MB. The most in use during a search: 3.6 to 3.7 MB for these, and 4.1 to 4.2 MB for the longest measured (13,732 nodes, Orgrimmar to Camp Taurajo). WoW's Lua 5.1 stores arrays less tightly: expect up to about 0.8 MB more during such a search.

## 0.9.2 — 3 December 2026 · Beta
*Busy quest hubs: every quest is listed, under the NPC who gives it or takes it.*

### Changed
- **Steps with quests from several NPCs.**
  - *Before:* the section's step listed the first three quest names and hid the rest behind "+2 more", crediting them all to the first NPC. In Tanaris, Pirate Hats Ahoy! was hidden that way behind the WANTED poster.
  - *Now:* the step shows one line per NPC, with every quest named. Turn-ins get one "Turn in to" line per NPC, with the quest names under an NPC that has several.
- **The compass and the "Next:" lines.**
  - *Before:* with several NPCs at a step, they named the first NPC only.
  - *Now:* they say "Pick up N quests here" or "Turn in N quests here". A step with one NPC reads as before.

### Good to know
- **Updating:** A /reload is enough after updating from 0.9.1 (no new files).

## 0.9.1 — 3 December 2026 · Beta
*Skip a step or abandon a quest right from the section, and clear out the quest's leftover items only when you say so.*

### New
- **Skip a step or abandon a quest from the section.** Ctrl+Right-click a step in the section (the block, one of its lines or a "Next:" line) for a menu:
  - **"Skip this step"** stops recommending that step's quests. The guide moves on, and the book drops them too. Undo it with `/advisor unignore <id>` or the book's menu.
  - **"Abandon *quest*"** asks with the addon's own confirm. Abandoning also skips the quest, so the guide does not send you back to it.
  - **"Skip this turn-in"** on a stop of the Turn-in route leaves that stop out of this route only (the quest is not ignored).
- **Leftover items, only when you say so.** After an abandon, the addon offers to destroy the quest's leftover items, one at a time, each with [Destroy] and [Keep].
  - It offers only items the quest gave you or quest items, never one that a quest still in your log needs.
  - Nothing is destroyed without your click, and never in combat: a prompt waits for the fight to end.
  - If the game will not let the addon destroy an item, chat says "Destroy *item* yourself."

### Changed
- **"Ignore This Quest" in the book.**
  - *Before:* it hid only quests you had not taken.
  - *Now:* it also takes a quest that is in your log off the route, as its tooltip says.

### Good to know
- **Updating:** A /reload is enough after updating from 0.9.0 (no new files).

## 0.9.0 — 2 December 2026 · Beta
*The best route to clear a zone: the guide plans the whole zone for the shortest clear time, follows that plan step by step, and leads you on into the next zone.*

### New
- **The route continues into the next zone, with real travel.** When a zone runs out, the guide leads you on with the boat, zeppelin, tram, portal, known flights or Hearthstone ("Take the boat to Tanaris", "Fly to …"), not just "Travel to". It finishes the quests already in your log before it leaves. A trip in progress is not taken over by a zone you pass through, and a boat ride follows its known route.
- **"Steps shown" setting.** Choose how many next steps the section shows, from 1 to 10 (default 10), in the addon's settings (`/advisor settings`).

### Changed
- **How the zone route is planned.**
  - *Before:* the guide chose the next stop one at a time.
  - *Now:* it plans the whole zone for the shortest clear time. It batches an area's objectives into one visit and does a chain's returns together. On a grid of 104 real states (levels 10 to 58, both factions) the total time drops 6.4% and XP per hour rises 6.8%, and no state is slower. Example: a level 43 in Riverglades on the Alliance side clears the zone in 2h55 instead of 3h00.
- **The guide follows the plan, step by step.**
  - *Before:* progress planned the route again from where you stood, so the list could reshuffle.
  - *Now:* progress never reshuffles the list. The guide plans again only when you leave the route, take a new quest it would use, abandon one, a step becomes impossible, or a level-up or dungeon change alters the quests. A cave or a building counts as its zone, so walking into one does not re-plan.
- **The quest you are doing stays first.**
  - *Before:* a re-plan could pull you off the step you were on. In Stranglethorn, a kill re-plan sent you to Offense of Grom'gol in the middle of a quest.
  - *Now:* re-plans never pull you off the step you are on until it is done or can no longer be done. A new plan starts with the nearest step, unless another order saves at least a minute.
- **Pickup steps read as pickups.**
  - *Before:* a pickup step read only "Talk to *NPC*".
  - *Now:* it reads "Pick up *quest* from *NPC*", and "Pick up 4 quests from *NPC*" where space is short (the compass and the "Next:" lines).
- **More steps in the section.**
  - *Before:* "Next:" showed the two steps after the current one.
  - *Now:* the section shows up to 10 next steps (set by "Steps shown"), with several actions at one place on one line.
- **The Turn-in route is the fastest order over the whole world.**
  - *Before:* "Turn in finished quests" used a quicker, approximate order. On real quest logs it was 1.45% slower than the best order on average, and 23% slower at worst.
  - *Now:* the order is exact up to 10 stops, including when to use the Hearthstone, with a stronger search above that. On real quest logs the gap to the best order is now 0% on average and at worst, and the total time dropped 2.8%.
- **Talk-to quests and flights in the Turn-in route.**
  - *Before:* a talk-to (breadcrumb) quest did not count as ready to turn in, and a flight step read "Fly to …".
  - *Now:* a talk-to quest counts as ready to turn in. A flight reads "Go to the flight master in A, fly to B", and the route then leads on to the quest giver. With no known flight point yet, the route asks once to open a flight master's map.
- **Choosing a zone.**
  - *Before:* the zone ranking did not look at how soon a zone's quests turn grey.
  - *Now:* the zone choice prefers a zone whose quests are about to turn grey. The same idea inside a zone was measured slower and left out.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: Core/Plan.lua, Core/PlanRules.lua, Core/PlanLegs.lua, Core/PlanRoute.lua and Engine/JourneyOrder.lua). Until you restart, the leveling route stays empty: the guide has no next step, the book's "Your route" is empty and the map shows no route pins. Only the Turn-in route works, without its new fastest order.
- **Lighter and faster:** the first quest search makes about 1.2 MB of garbage instead of 14.5 MB, the first Unlock Path view 0.6 MB instead of 15.5 MB, and working out a level 58's recommendations about 2.3 MB instead of 4 to 5 MB. Old plans are no longer kept in memory. The zone route's optimizer and the Turn-in search run in small slices of at most about 8 ms after their first frame; a click on the Turn-in route takes about 10 to 14 ms.

### Under the hood
- New specs and evaluators (`tools/route-eval.lua`, `tools/journey-eval.lua`) measure the zone route and the Turn-in order on real data.

## 0.8.1 — 30 November 2026 · Beta
*Nothing to turn in, no Turn-in route.*

### New
- **Back to the leveling guide by itself.** When a Turn-in route still starts or continues with nothing left to hand in (after `/advisor journey`, a click on a button that had not caught up yet, or a /reload after the route's quests were handed in or abandoned), it goes back to the leveling guide. Chat says "You have no quests to turn in." once, and a paused guide resumes.

### Changed
- **The turn-in buttons when no finished quest can be handed in.**
  - *Before:* "Turn in finished quests" was hidden, but a paused route could still offer "Continue turn-in route". `/advisor journey` only said "No completed quests with a known turn-in." in chat.
  - *Now:* "Turn in finished quests" and "Continue turn-in route" are greyed out in the book, the minimap button's menu and the section's menu, and their tooltip says "You have no quests to turn in." "Resume leveling guide" works as before.

### Fixed
- **"Continue turn-in route" after a /reload.** It could lead to your leveling quests instead of the Turn-in route. Fixed.

### Good to know
- **Updating:** A /reload is enough (no new files).

## 0.8.0 — 30 November 2026 · Beta
*Two clear guide modes, a tooltip on everything, and a section you can click to see places on the map.*

### New
- **A tooltip on every button, menu item and setting,** saying what happens when you use it. The addon's entry in the minimap's Addons menu shows one too.

### Changed
- **Two clear guide modes.** The book's main page, the minimap button's right-click menu and the section's right-click menu now offer the same pair.
  - *Before:* the controls were "Turn-in journey", "Stop journey" and "Resume guide".
  - *Now:* **"Turn in finished quests"** starts the Turn-in route. While it runs the button is greyed out and its tooltip reads "Turn-in route · 2 of 9"; while the guide is paused in the middle of a route it reads "Continue turn-in route". **"Resume leveling guide"** stops a running Turn-in route, turns the guide on if it is off, and resumes it if it is paused.
- **The name "Turn-in route".**
  - *Before:* "Turn-in journey".
  - *Now:* "Turn-in route" everywhere.
- **"Guide: On/Off" in the book.**
  - *Before:* in a row of guide buttons under the heading of the book's main page.
  - *Now:* up on the heading line.
- **Clicking the section.**
  - *Before:* a click on the step set its waypoint again, or resumed a paused guide. The icons were 14 px.
  - *Now:* a line or the title lights up when you hover it. Click one to open the world map at that place, with a pulsing gold ring that goes away when the map closes. An objective line shows the objective's own place. Your waypoint is unchanged. The icons are bigger (20 px). Shift+click still marks the NPC; in combat, Shift+click does nothing.
- **"Recalculate route" is gone.**
  - *Before:* the zone route view had a "Recalculate route" button.
  - *Now:* the guide re-plans on its own.

### Fixed
- **"Resume" went on with the Turn-in route** instead of going back to leveling. "Resume leveling guide" now always goes back to leveling.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new file: UI/MapPulse.lua).

### Under the hood
- One shared tooltip path for buttons and menu items. The guide and the Turn-in route share one set of mode actions. New specs cover the modes, the tooltips and the section click.

## 0.7.1 — 29 November 2026 · Beta
*Map pins show as soon as the map opens, and the compass gets a size setting.*

### New
- **"Compass size" setting.** A slider in the addon's settings, next to the other size sliders. It scales the compass live and keeps its spot.

### Changed
- **Map pins when the world map opens.**
  - *Before:* the addon's pins appeared only after you zoomed the map out and back in.
  - *Now:* they show as soon as the world map opens, with no zoom needed, and they sit on the top layer: above the quest and POI icons, below your waypoint and the player arrow. Tooltips, click to set the waypoint and Shift+click to mark still work on them.

### Good to know
- **Updating:** A /reload is enough (no new files).

## 0.7.0 — 29 November 2026 · Beta
*The Leveling Advisor section next to the quest tracker, the Turn-in journey and the compass.*

### New
- **The Leveling Advisor section.** It sits next to the game's quest tracker, left of "All Objectives" with the top edges level (under the tracker when there is no room there), and looks like part of it: a "Leveling Advisor" header with a collapse button, and lines in the tracker's font. It shows the step, its objectives with counts, the ✖ to mark the NPC, the step's zone and, while the guide runs, "Next:" with the two steps after it.
  - Click the step to set its waypoint again, or to resume a paused guide. Shift+click a line to mark its NPC.
  - Drag the header to move the section. Right-click it for Pause guide or Resume guide, Open the book, Reset position and Hide this section.
  - It finds its spot again after Edit Mode. `/advisor tracker reset` puts it back (`/advisor box reset` still works).
- **The Turn-in journey** (called the Turn-in route since 0.8.0). Finished quests scattered across the world? Press "Turn-in journey" in the book (next to the guide button) or in the minimap button's right-click menu, or type `/advisor journey`. It plans the fastest trip from where you stand to hand in every completed quest, and chat says how many stops there are and about how long it takes.
  - **How it travels:** it walks or rides at your own speed (the fastest the addon has seen you move this session). It takes boats, zeppelins, the Deeprun Tram, the portal between Rut'theran Village and Darnassus, the flight paths your character knows, and your Hearthstone when it is ready and saves at least a minute. It swims only when that is clearly faster than a boat, a flight or the way around.
  - **Land and sea:** the journey knows which zones share land. The top of Teldrassil (Dolanaar, Darnassus) is reached only by the Rut'theran Village portal or your Hearthstone, never on foot or swimming. Rut'theran Village at the foot of the tree has the boat to Darkshore and can be swum to. Riverglades and Zephras Isle are islands of their own.
  - **On the way:** the guide's waypoint follows each step, and the section reads "Turn-in journey · 3 of 9" with the step ("Turn in to …", "Take the boat to Wetlands", "Fly to …", "Use your Hearthstone (…)", "Swim to …") and the next ones. A quest you turn in or abandon drops its stop. Leaving the planned path (another zone, or the Hearthstone used early) plans the rest again from where you are. After the last turn-in the journey ends and the guide goes back to your route.
  - **Stopping:** a /reload keeps the journey going. "Stop journey", `/advisor journey stop` or turning the guide off ends it; pausing the guide keeps it.
  - **Quests it can't route** (a turn-in in the other faction's capital, a turn-in place the data doesn't know, or one nothing leads to) are listed in chat as "Turn in yourself".
- **A gold line on the world map** shows the journey's way, from you through the stops, on zone and continent maps (a capital's stops show on its zone's map too). The line does not join a Hearthstone or portal jump.
- **Flight paths and your Hearthstone are learned as you play.** The journey learns the flight paths you know when you open a flight master's map, and your Hearthstone's spot when you bind at an innkeeper or after your first hearth. Until then it leaves them out.
- **The compass.** A small compass at the top of the screen, in the look of the game's own waypoint. It points at the guide's waypoint from where you face, with the distance and the step's words ("Kill Young Panther", "Take the boat to Wetlands").
  - It appears as soon as the guide sets a waypoint (Resume, turning the guide on, a journey's start, each new step). It hides within 40 yards of the waypoint and while the guide is paused or off.
  - Where the game doesn't give your facing or position (in instances, for example) the arrow hides. For a target on another continent only the icon and the words show.
  - Drag it anywhere. Right-click it for Reset position or Hide the compass; `/advisor compass reset` puts it back. New setting: "Show the compass" (on by default).

### Changed
- **The waypoint box is now the section.**
  - *Before:* a small box above the quest tracker showed what to do at the waypoint. Its setting was "Show what to do at the waypoint".
  - *Now:* the section replaces it and shows the same, plus the step's zone and the next steps. The box's old saved spot isn't used, so everyone starts in the new place. `/advisor tracker reset` puts the section back (`/advisor box reset` still works). The setting is now "Show the Leveling Advisor section next to the quest tracker".
- **The zone ranking and travel.**
  - *Before:* the zone ranking treated Riverglades as next to the Badlands, so it could send you there on foot.
  - *Now:* Riverglades is an island the boat from Tanaris reaches, so the zone ranking no longer sends you there on foot. The ranking also uses the Deeprun Tram and the Rut'theran Village ↔ Darnassus portal.

### Fixed
- **The guide's waypoint after quest progress.** The guide sometimes kept its old waypoint until your next progress. Fixed.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough. The section, the journey, its map line, the compass and the travel memory are new files (UI/Section.lua, Engine/Journey.lua, UI/Journey.lua, UI/JourneyMap.lua, UI/Compass.lua and Core/TravelMemory.lua).
- **Lighter and faster:** the addon now reads a quest's data only when it needs it, so it uses much less memory after working out your recommendations, and works them out faster.
- **Safe with the game's frames:** the addon never moves or hooks the game's quest tracker, and the journey's map line is drawn on the addon's own layer, never as a world map pin. Automated checks keep it that way.
- **Known issues:**
  - The world map's quest pins (not the journey line) use the map's data provider, which may cause problems for gamepad players; this release doesn't change that.
  - If another addon draws its own section at the same spot next to the quest tracker, drag ours away.
  - Inside one piece of land the journey walks in straight lines and doesn't see lakes or mountains, so some walking times are too short.
- **Credits:** the Deeprun Tram and the Rut'theran Village ↔ Darnassus portal come from Blizzard's client tables, via wago.tools (credited in the About line).

## 0.6.1 — 29 November 2026 · Beta
*The guide follows each objective, the book starts with your route, dungeons are picked by level, and many fixes.*

### New
- **"Your route" in the book.** The book's quest list now starts with the next steps of your top zone's route, in the order the guide takes you, with the guide's current step first. "+N more steps" opens the zone's route. It follows your progress while the book is open, even with the guide off.
  - The lists below it leave out the quests already in those steps; collapse "Your route" to see them all.
  - The "Recommended — take it" ribbon names the route step, and `/advisor summary` lists your route first.
- **Size settings.** New settings for map icon size, text size and window size. The book also has a grip at its corner: drag it to make the whole book bigger or smaller.

### Changed
- **The guide follows your progress.**
  - *Before:* the waypoint moved on only when the whole quest was done.
  - *Now:* each objective counts on its own: finish one and the waypoint moves on to the next objective or stop, planned again from where you stand. The next stop weighs how much you can do there against how far it is, so a spot with three objectives beats a lone quest a little closer, and the waypoint no longer flips between two stops that are about as good.
- **The recommended dungeon.**
  - *Before:* the distance to the dungeon counted in the choice.
  - *Now:* the recommended dungeon is the one whose level range fits you and whose quests you still have to do, including chains that end inside it. Distance no longer counts. It says why: "Best at 19 — 4 quests to do", or "Best at 19 — All quests done". Its page skips "Before You Go" when there is nothing to pick up.
- **Right Here.**
  - *Before:* it counted only what is within about 300 yards.
  - *Now:* it also counts the quest hub you are standing in.
- **Names in your language.**
  - *Before:* reputation names in quest rewards were always English.
  - *Now:* they come from the game. NPC names on the open book page and quest titles switch to your language as soon as the game has them.
- **Where the waypoint box sits.**
  - *Before:* its spot above the quest tracker could cover the minimap.
  - *Now:* when it would, the box sits left of the tracker instead, and it finds its spot again after you change the layout in Edit Mode. `/advisor box reset` in combat says the box moves after the fight.
- **Show on Map for a quest whose turn-in place is not known.**
  - *Before:* for a quest in your log whose turn-in place is not known (some turn in inside a dungeon), the box stayed empty or said there was no map position.
  - *Now:* Show on Map (and a click on the quest giver's marker in the book's mini map) sets the turn-in at the quest giver's spot. The box says whom to turn in to, or "Go to the waypoint". The map shows a pin even when the game cannot set a waypoint.

### Fixed
- **The waypoint box's objectives.** An event or area objective now shows the game's own text and progress. On non-English clients the box no longer mixes up the counts of two objectives in a rare case.
- **Routes in busy zones.** In zones with many quests the route planner ran out of time before it could shorten the route after its first steps. Fixed.
- **Shift+click marking:**
  - releasing one Shift key while holding the other keeps marking on;
  - the fallback map pin (shown when no waypoint can be set) can be marked too;
  - the tooltip says "off in combat" as soon as a fight starts;
  - a mini map shield shared by two different NPCs names both ("Quest giver: A · Turn in: B").
- **Quest data:**
  - 18 quests whose earlier steps are alternatives (for example the first Taming the Beast, Call of Water and Moonglade) now open after any one of them instead of all of them.
  - 4 quests no longer wait for a quest of the other faction (for example Mission Accomplished!).
- **The About line in the settings** now wraps.

### Good to know
- **Updating:** Restart the game after installing this update; a /reload is not enough. The minimap button and the "Recommended — take it" ribbon at quest givers moved into new files (UI/MinimapButton.lua and UI/GiverRibbon.lua), which the game loads only on a restart. Until you restart, those two are missing; everything else works.

### Under the hood
- A large code cleanup (shared helpers instead of copies, the quest log tab split into three files), stronger automated tests, and data pipeline cleanups.

## 0.6.0 — 28 November 2026 · Beta
*The addon in your game's language.*

### New
- **In your language.** The addon follows the language of your game (the launcher's choice): German, French, Spanish (Europe and Latin America), Brazilian Portuguese, Russian, Korean and Chinese (Traditional and Simplified). Quest, NPC and zone names come from the game in your language; object names, dungeon names and reputation faction names stay English.

### Changed
- **Shift+click marking in every language.**
  - *Before:* it needed an English game client.
  - *Now:* it works in every language. On a non-English client it works once the game knows the NPC, usually when you are near it.

### Fixed
- **Objective counts ("3/10")** now work in every language.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: Core/Locale.lua, UI/Names.lua and the eight files in Locales).
- **Translations:** machine-made with Blizzard's own terms. Corrections are welcome on the project's issue tracker.

## 0.5.0 — 28 November 2026 · Beta
*Mark an NPC with a Shift+click, and see what to do at your waypoint in a small box.*

### New
- **Shift+click marker.** Shift+click a quest giver, turn-in or enemy marker on the map (or on the book's mini map) to put a raid marker on that NPC: X by default, or pick another in the settings. The click also sets the waypoint as before.
  - It works when the NPC is close enough for the game to see it, and not in combat.
  - Marking needs an English game client for now (every language since 0.6.0).
- **The waypoint box** (replaced by the section in 0.7.0). A small box above the quest tracker shows what to do at your waypoint or for the quest you show on the map ("Talk to …", "Kill … 3/10", "Look for Wanted Poster", …). Click **✖** to mark the NPC when you are near. Drag the box to move it; `/advisor box reset` puts it back.
  - Show on Map for a quest you are already on also fills the box with that quest's objectives.

### Changed
- **Quests given by objects.**
  - *Before:* the object (a poster, a book) was not named.
  - *Now:* the quest names the object.

### Fixed
- **Reward names in the book** could run outside their frame. They now wrap inside it, like the game's own reward list.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: UI/Mark.lua and UI/TaskBox.lua).

## 0.4.0 — 28 November 2026 · Beta
*The guide steps aside for a quest you track yourself, and "Resume guide" always picks up from fresh data.*

### Changed
- **The guide steps aside for a quest you track.**
  - *Before:* tracking a quest with the game's quest arrow did not pause the guide.
  - *Now:* the guide steps aside when you track a quest with the game's quest arrow. Click **Resume guide** to continue to your next quest.
- **"Continue with waypoint" is now "Resume guide".**
  - *Before:* "Continue with waypoint".
  - *Now:* "Resume guide" on the button, in the minimap menu and as `/advisor guide resume` (`continue` still works).

### Fixed
- **The guide paused by itself.** It no longer pauses when the game itself starts tracking a quest you just accepted or turned in, or right after you log in.
- **"Resume guide" and old data.** It always continues from up-to-date data, and after a /reload the guide does not send you back to a spot you already reached.

### Good to know
- **Updating:** A /reload is enough (no new files).
- **Faster:** recommendations are computed about 15% quicker, and the world-map pins are no longer rebuilt while the map is closed.

### Under the hood
- Code cleanup, removal of unused code, and stronger automated tests.

## 0.3.0 — 27 November 2026 · Beta
*Level fit and the guide: only quests that suit your level, and a waypoint that leads you through your zone route.*

### New
- **The guide.** It sets a waypoint to the next step of your zone route and moves it when the step changes. It waits out combat.
  - Show on Map, a map pin click or a waypoint of your own pauses it until you press "Resume guide", and so does removing its waypoint. It never overrides your own waypoint.
  - While it is paused, the book and the minimap menu say "Guide: Paused" (chat says so once).
  - Turning it off removes its waypoint. `/advisor guide on|off|resume` controls it.
- **Guide controls.** Right-click the minimap button for "Guide: On/Paused/Off", "Resume guide" and "Settings". The book's main page has the same guide toggle and a "Resume guide" button.
- **"Later — too high for now."** A new, collapsed list in the book with the quests that are too high for now. Each row says at which level it gets good. The list remembers whether it is open, per character.
- **Catch-up.** A zone with mostly green quests shows "Catch up — N quests you skipped at your level".
- **"Recommended — take it" at the quest giver.** When you open a quest the advisor recommends, a small ribbon under the quest window says why (its list, zone route step or dungeon) and about how much XP it gives. To turn it off, clear "Mark recommended quests at quest givers" in the settings.

### Changed
- **Level fit.**
  - *Before:* orange quests and quests you could not take yet appeared in the recommendations.
  - *Now:* the advisor recommends only yellow and green quests, and steers you to the zone and route that fit your level.
- **One waypoint marker.**
  - *Before:* Show on Map and the map pins put our extra gold pin, and the game's square map pin, on top of the game's waypoint pinpoint.
  - *Now:* only the game's own waypoint pinpoint is left. A waypoint you place yourself keeps its pin. `/advisor debug` now lists the world map's pins, in case a pin still doubles up.
- **The quest mini map.**
  - *Before:* a blue dot showed your own position, and the objective dots did not say what they were.
  - *Now:* the blue dot is gone. The objective dots say what they are: the item or creature, how many you need, where items drop, and your progress.
- **Chain badge.**
  - *Before:* a chain you could not finish showed a green icon.
  - *Now:* it shows a grey icon, and a dungeon quest your character cannot take says why (for example "Horde only").
- **The book's bookmark on the Map & Quest Log.**
  - *Before:* it had its own look, outside the column of side tabs.
  - *Now:* it looks like the other side tabs and sits with them.

### Fixed
- **Blurry text on the book's parchment.** The text no longer has a blurry shadow.
- **Required item counts.** They are now right: for example, Up to Snuff needs 15, not 1.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new file: UI/Guide.lua).

## 0.2.0 — 27 November 2026 · Beta
*Quest chains: see which quests unlock a quest, and which dungeon quests need earlier ones.*

### New
- **Unlock Path.** A quest's details show the chain of quests that unlock it, in order, with what is done, where to start, and the XP on the way. Long chains fold their done steps. Prerequisite quests that the advisor does not recommend (for example ones started from an item) still appear in the chain by name.
- **Chain badge.** On a dungeon's quest list, a chain-link icon marks quests that need earlier quests, with how many are left.

### Changed
- **"Chain n/m" in a quest's details.**
  - *Before:* it used a count of its own, which could disagree with the Unlock Path.
  - *Now:* it counts the same quests as the Unlock Path.

### Fixed
- **A Lua error after every recompute** while the world map had not been opened yet. Fixed.

### Good to know
- **Updating:** Restart the game after updating; a /reload is not enough (new files: Engine/Unlock.lua and UI/UnlockPath.lua).

## 0.1.0 — 26 November 2026 · Beta
*First public beta for WoW: Forever (1.60.1).*

### New
- **The book.** Open it with `/advisor`, a key binding (Options > Key Bindings > AddOns > Leveling Advisor), the bookmark on the Map & Quest Log, or the minimap button. It shows the recommended zones, quests and dungeon for your character.
- **Zone routes.** An ordered, step-by-step plan through a zone, with done steps checked off.
- **Quest details.** Levels, chain progress, giver location, a zone mini map with markers, objectives, and reward items with tooltips, links and dressing-room preview.
- **Quest search and a right-click menu.** Search quests by name. Right-click a quest for Show on Map, Link to Chat or Ignore.
- **World-map pins** for recommended quest givers and turn-ins. Click a pin to set a waypoint.
- **Dungeon advice.** Which quests to pick up before you go, and where the entrance is.
- **Every race and class, including Skyborne.** A quest is never recommended when the data says your character cannot take it.

### Good to know
- **Installing:** copy the LevelingAdvisor folder into your Interface/AddOns folder, then restart the game.
- **Data sources:** the quest, NPC and map data is built from QuestieDB Forever (Questie, GPL-3.0), outof.games and OpenMap (MIT), with an in-game census of map sizes. See the README and `NOTICE.md`.
