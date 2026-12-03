# Changelog

## 0.10.0 (beta), 2026-12-03

- **The way on the map.** Gold dots on the world map and the minimap now lead you along the walking way to the guide's waypoint: along the roads, round cliffs, buildings and water, over bridges and up the ramp to an NPC on a hill, so you no longer have to look for the way up. The way never leads up a cliff (a ledge is taken downhill only) and never crosses water inside a zone. The dots stay until you are within 10 yards, after the game drops its waypoint at about 40.
- **Round the other faction and the dangerous areas.** The way goes round the other faction's towns and camps, and areas 5 or more levels above you, when a reasonable detour exists (on like ground a way round of up to 2.4 times, off the road round a town's road up to 1.5 times). It is a cost, never a block: with no way round, the dots still go through. An Alliance way past the Crossroads goes round the town (1,048 yd instead of 957); a Horde one goes through.
- **Where the addon does not know the ground, it shows nothing**, and the waypoint and the compass work as before: in instances and on the tram, for a target on another continent, more than 5,000 yards away or across a lake, and for a quest you track yourself from the quest log.
- **When the way is looked for:** a new waypoint, a Hearthstone, a portal or a flight's landing, leaving an instance, and walking more than 30 yards off the way for 2 seconds. A target too far at first gets its way once you are 100 yards nearer. Never in flight and never in combat: the dots already drawn stay and keep up with you, and a search waits for the end of the fight. It runs in small slices of at most about 8 ms, one per frame.
- **On the world map** the dots are 12 px apart and 6 px wide at every zoom, on zone and continent maps, under the map's pins, on the addon's own layer (no map pin, no hook). During a Turn-in route the gold line then starts at the next stop, and the dots are its first leg.
- **On the minimap** the dots are 10 px apart at every zoom, indoors and out, turn with a rotating minimap and stop at its round edge. They sit on the addon's own frame with the mouse off, so clicks, pings, tooltips and the zoom buttons work as before.
- **Two new settings**, both on: "Show the way on the world map" and "Show the way on the minimap", each with a tooltip. With both off nothing is computed.
- **The owner's choices** (2026-12-03): use Shortest Path Forever's walking maps, as data only, at build time ("Da, samo podaci"); data derived from the client's terrain is fine with credits ("Da, OK"); the full walk graph at once ("Odmah puna mreža"); go round the other faction and the dangerous areas ("Zaobilazi"); up to 5 MB in game. The addon does not record or learn your trails.
- **Credits.** Walking maps: Shortest Path Forever by Cillian Berragan (GPL-3.0-or-later), baked from the WoW: Forever client's terrain with TrinityCore's tools (GPL-2.0-or-later; Recast/Detour, zlib); road coverage from the client's road textures, with Polestar's reviewed road-texture list (Fitz, GPL-3.0-or-later, used with permission). Leveling Advisor is not affiliated with these projects, and they are not needed in game. They are named in the README, `NOTICE.md`, the settings' About line (`/advisor about`) and the data files' headers.
- **Measured** on interpreted Lua, as WoW runs it (`tools/way-eval.lua` under `luajit -joff` and Lua 5.5):
  - The walk data: 2.79 MB on disk (gate 3.00 MB), 2.71 MB in memory after login. A tile decodes in 0.16 ms on average (0.19 ms on Lua 5.5), 0.44 ms at worst (0.51 ms).
  - 20 sample ways (bridges, docks, the Gold Road, Auberdine to Astranaar, the Darkshore road, the Crossroads both ways, seeded ways on each continent and Zephras Isle): 17 found; the other 3, seeded pairs, have no walk between them inside the search's box, and show nothing. Auberdine to Astranaar (3,615 yd straight) is 4,207 yd, 4,341 nodes expanded, 67 ms in 10 slices; the Darkshore road way 568 yd for 528 straight, in 2 ms. The longest slice 7.8 to 8.1 ms, except the one in which the search's arrays grow on long ways (9 to 11 ms).
  - Memory after the 20 ways: 3.2 to 3.3 MB; the most in use during a search, 3.6 to 3.7 MB for these and 4.1 to 4.2 MB for the longest measured (13,732 nodes, Orgrimmar to Camp Taurajo). WoW's Lua 5.1 stores arrays less tightly: expect up to about 0.8 MB more during such a search.
- **Known limits:** through forest and rough ground the dots may zig-zag a little along the walk graph's 32-yard blocks; the addon does not read your height, so near a bridge or a terrace the way may start on the level above or below you; a square-minimap addon cuts the dots' circle at the corners; the walking maps follow Shortest Path Forever's bake of client 1.60.1 and are rebuilt after Forever patches once it re-bakes.
- **Restart the game after updating** (a /reload is not enough): there are eight new addon files (Data/Walk0.lua, Data/Walk1.lua, Data/Walk2991.lua, Engine/WalkGraph.lua, Engine/WalkRoute.lua, Core/Way.lua, UI/WayMap.lua and UI/WayMinimap.lua). Until you restart there are no dots; everything else works as in 0.9.2.
- Under the hood: the walk graph is built by the data pipeline (`python -m pipeline walk`) from Shortest Path Forever at a pinned commit, gated at 3,000,000 bytes, and the release build checks it too; the compass and the way share one target; new specs cover the triggers, combat, the settings, both views driven by the real way, a /reload-only update and real ways on the shipped data.

## 0.9.2 (beta), 2026-12-03

- **Every quest at a busy hub, by its NPC.** A step with quests from several NPCs now shows one line per NPC with every quest named. Before, the block listed the first three names and hid the rest behind "+2 more", crediting them all to the first NPC. In Tanaris, Pirate Hats Ahoy! was hidden that way behind the WANTED poster. Turn-ins get one "Turn in to" line per NPC, with the quest names under an NPC that has several.
- **The compass and "Next:" lines** say "Pick up N quests here" or "Turn in N quests here" when several NPCs are involved, instead of naming the first NPC only. One NPC reads as before.
- **No restart needed:** this update adds no file, so a /reload is enough after updating from 0.9.1.

## 0.9.1 (beta), 2026-12-03

- **Skip a step, abandon a quest, right from the section.** Ctrl+Right-click a step in the Leveling Advisor section (the block, one of its lines or a "Next:" line) for a menu:
  - **"Skip this step"** stops recommending that step's quests. The guide moves on, and the book drops them too. Undo it with `/advisor unignore <id>` or the book's menu.
  - **"Abandon <quest>"** asks with the addon's own confirm. Abandoning also skips the quest, so the guide does not send you back to it.
  - **"Skip this turn-in"** on a stop of the Turn-in route leaves that stop out of this route only (the quest is not ignored).
- **Leftover items, only when you say so.** After an abandon, the addon offers to destroy the quest's leftover items, one at a time, each with [Destroy] and [Keep]. It offers only items the quest gave you or quest items, never one that a quest still in your log needs, never without your click, and never in combat (a prompt waits for the fight to end). If the game will not let the addon destroy an item, chat says "Destroy <item> yourself."
- **"Ignore This Quest" in the book** now also takes a quest that is in your log off the route, as its tooltip says. Before, it hid only quests you had not taken.
- **No restart needed:** this update adds no file, so a /reload is enough after updating from 0.9.0.

## 0.9.0 (beta), 2026-12-02

- **The best route to clear a zone.** The guide now plans the whole zone for the shortest clear time, not one stop at a time. It batches an area's objectives into one visit and does a chain's returns together. On a grid of 104 real states (levels 10 to 58, both factions) the total time drops 6.4% and XP per hour rises 6.8%, and no state is slower. A level 43 in Riverglades on the Alliance side clears the zone in 2h55 instead of 3h00.
- **The guide follows the plan, step by step.** Progress never reshuffles the list. It plans again only when you leave the route, take a new quest it would use, abandon one, a step becomes impossible, or a level-up or dungeon change alters the quests. A cave or building counts as its zone, so walking into one does not re-plan.
- **The quest you are doing stays first.** Re-plans never pull you off the step you are on until it is done or can no longer be done (the Stranglethorn case: a kill re-plan used to send you to Offense of Grom'gol in the middle of a quest). A new plan starts with the nearest step, unless another order saves at least a minute.
- **The route continues into the next zone, with real travel.** When a zone runs out, the guide leads you on with the boat, zeppelin, tram, portal, known flights or Hearthstone ("Take the boat to Tanaris", "Fly to …"), not a bare "Travel to". It finishes the quests already in your log before it leaves, a trip in progress is not taken over by a zone you pass through, and a boat ride follows its known route.
- **The Turn-in route is the fastest order over the whole world.** "Turn in finished quests" is now exact up to 10 stops, including when to use the Hearthstone, and uses a stronger search above that. On real quest logs the mean gap to the best order went from 1.45% to 0%, the worst from 23% to 0%, and the total time dropped 2.8%.
- **Talk-to quests and flights in the Turn-in route.** A talk-to (breadcrumb) quest counts as ready to turn in. A flight reads "Go to the flight master in A, fly to B", and the route then leads on to the quest giver. With no known flight point yet, the route asks once to open a flight master's map.
- **Pickup steps read as pickups:** "Pick up *quest* from *NPC*", and "Pick up 4 quests from *NPC*" where space is short (the compass and the "Next:" lines).
- **More steps in the section.** It shows up to 10 next steps, with several actions at one place on one line. The new setting "Steps shown" (1 to 10, default 10) changes the number.
- **Zone choice** still prefers a zone whose quests are about to turn grey. The same idea inside a zone was measured slower and left out.
- **Lighter and faster.** The first quest search makes about 1.2 MB of garbage instead of 14.5 MB, the first Unlock Path view 0.6 MB instead of 15.5 MB, and working out a level 58's recommendations about 2.3 MB instead of 4 to 5 MB. Old plans are no longer kept in memory. The zone optimizer and the Turn-in search run in small slices of at most about 8 ms after their first frame (a click on the Turn-in route takes about 10 to 14 ms).
- **Restart the game after updating** (a /reload is not enough): there are new addon files (Core/Plan.lua, Core/PlanRules.lua, Core/PlanLegs.lua, Core/PlanRoute.lua and Engine/JourneyOrder.lua). Until you restart, the leveling route stays empty: the guide has no next step, the book's "Your route" is empty and the map shows no route pins. Only the Turn-in route works, without its new fastest order.
- Under the hood: new specs and evaluators (`tools/route-eval.lua`, `tools/journey-eval.lua`) measure the zone route and the Turn-in order on real data.

## 0.8.1 (beta), 2026-11-30

- **Nothing to turn in, no turn-in route.** When no finished quest in your log can be handed in, "Turn in finished quests" and "Continue turn-in route" are greyed out in the book, the minimap button's menu and the section's menu, and their tooltip says "You have no quests to turn in." "Resume leveling guide" works as before.
- **The route goes back to the leveling guide by itself** when there is nothing left to hand in: after `/advisor journey`, a click on a button that had not caught up yet, or a /reload after the route's quests were handed in or abandoned. Chat says "You have no quests to turn in." once, and a paused guide resumes.
- **Fix:** after a /reload, "Continue turn-in route" could lead to your leveling quests instead of the turn-in route.
- **No restart needed:** this update adds no file, so a /reload is enough.

## 0.8.0 (beta), 2026-11-30

- **Two clear guide modes**, the same pair in the book's main page, the minimap button's menu and the section's menu:
  - **"Turn in finished quests"** starts the Turn-in route. While it runs the button is greyed out and its tooltip reads "Turn-in route · 2 of 9"; while the guide is paused in the middle of a route it reads "Continue turn-in route".
  - **"Resume leveling guide"** stops a running Turn-in route, turns the guide on if it is off, and resumes it if it is paused.
  - **Fix:** "Resume" used to carry on with the Turn-in route instead of going back to leveling.
  - "Guide: On/Off" moved up to the heading line. The wording is "Turn-in route" everywhere.
- **A tooltip on every button, menu item and setting**, saying what happens when you use it. The addon's entry in the minimap's Addons menu shows one too.
- **A clickable section.** The icons are bigger (20 px), and a line or the title lights up when you hover it. Click one to open the world map at that place, with a pulsing gold ring that goes away when the map closes. An objective line shows the objective's own place. Your waypoint is unchanged. Shift+click still marks the NPC; in combat it does nothing.
- **"Recalculate route" is gone.** The guide re-plans on its own.
- **Restart the game after updating:** there is a new file (UI/MapPulse.lua), and /reload is not enough.
- Under the hood: one shared tooltip path for buttons and menu items, the guide and the Turn-in route now share one set of mode actions, and new specs cover the modes, the tooltips and the section click.

## 0.7.1 (beta), 2026-11-29

- **Map pins show as soon as the world map opens**, with no zoom needed, and they sit on the top layer: above the quest and POI icons, below your waypoint and the player arrow. Tooltips, click to set the waypoint and Shift+click to mark still work on them.
- **A "Compass size" setting** in the addon's options scales the on-screen compass live and keeps its spot.

## 0.7.0 (beta), 2026-11-29

- **The Leveling Advisor section** replaces the waypoint box. It sits next to the game's quest tracker, left of "All Objectives" with the top edges level (under the tracker when there is no room there), and looks like part of it: a "Leveling Advisor" header with a collapse button, and lines in the tracker's font. It shows what the box showed (the step, its objectives with counts, the ✖ to mark the NPC), plus the step's zone and, while the guide runs, "Next:" with the two steps after it. Click the step to set its waypoint again, or to resume a paused guide; Shift+click a line to mark its NPC. Drag the header to move the section; right-click it for Pause guide or Resume guide, Open the book, Reset position and Hide this section. It finds its spot again after Edit Mode. The box's old saved spot isn't used, so everyone starts in the new place. `/advisor tracker reset` puts it back (`/advisor box reset` still works). The setting is now "Show the Leveling Advisor section next to the quest tracker".
- **The Turn-in journey:** finished quests scattered across the world? Press "Turn-in journey" in the book (next to the guide button) or in the minimap button's right-click menu, or type `/advisor journey`. It plans the fastest trip from where you stand to hand in every completed quest, and chat says how many stops and about how long it takes. The trip walks or rides at your own speed (the fastest the addon has seen you move this session). It takes boats, zeppelins, the Deeprun Tram, the portal between Rut'theran Village and Darnassus, the flight paths your character knows, and your Hearthstone when it is ready and saves at least a minute. It swims only when that is clearly faster than a boat, a flight or the way around. Quests it can't route (a turn-in in the other faction's capital, a turn-in place the data doesn't know, or one nothing leads to) are listed in chat as "Turn in yourself".
- **On the journey:** the guide's waypoint follows each step, and the section reads "Turn-in journey · 3 of 9" with the step ("Turn in to …", "Take the boat to Wetlands", "Fly to …", "Use your Hearthstone (…)", "Swim to …") and the next ones. A quest you turn in or abandon drops its stop, and leaving the planned path (another zone, or the Hearthstone used early) plans the rest again from where you are. After the last turn-in the journey ends and the guide goes back to your route. A /reload keeps the journey going. "Stop journey", `/advisor journey stop` or turning the guide off ends it; pausing the guide keeps it.
- **A gold line on the world map** shows the journey's way, from you through the stops, on zone and continent maps (a capital's stops show on its zone's map too). The line does not join a Hearthstone or portal jump.
- **Flight paths and your Hearthstone are learned as you play.** The journey learns the flight paths you know when you open a flight master's map, and your Hearthstone's spot when you bind at an innkeeper or after your first hearth. Until then it leaves them out.
- **The compass:** a small compass at the top of the screen, in the look of the game's own waypoint. It points at the guide's waypoint from where you face, with the distance and the step's words ("Kill Young Panther", "Take the boat to Wetlands"). It appears as soon as the guide sets a waypoint (Resume, turning the guide on, a journey's start, each new step), and hides within 40 yards of it and while the guide is paused or off. Where the game doesn't give your facing or position (in instances, for example) the arrow hides; for a target on another continent only the icon and the words show. Drag it anywhere; right-click it for Reset position or Hide the compass; `/advisor compass reset` puts it back. New setting: "Show the compass" (on by default).
- **Travel data:** the Deeprun Tram and the Rut'theran Village ↔ Darnassus portal come from Blizzard's client tables (via wago.tools, credited in the About line), and the zone ranking uses them too. The journey knows which zones share land: the top of Teldrassil (Dolanaar, Darnassus) is reached only by the Rut'theran Village portal or your Hearthstone, never on foot or swimming, while Rut'theran Village at the foot of the tree has the boat to Darkshore and can be swum to; Riverglades and Zephras Isle are islands of their own. Riverglades is no longer treated as next to the Badlands: it is an island the boat from Tanaris reaches, so the zone ranking no longer sends you there on foot.
- **Lighter and faster:** the addon now reads a quest's data only when it needs it, so it uses much less memory after working out your recommendations, and works them out faster.
- **Fixed:** after quest progress the guide sometimes kept its old waypoint until your next progress.
- **Restart the game after updating** (a /reload is not enough): the section, the journey, its map line, the compass and the travel memory are new addon files.
- **Known issues:** the world map's quest pins (not the journey line) use the map's data provider, which may cause problems for gamepad players; this release doesn't change that. If another addon draws its own section at the same spot next to the quest tracker, drag ours away. Inside one piece of land the journey walks in straight lines and doesn't see lakes or mountains, so some walking times are too short.
- **Safe with the game's frames:** the addon never moves or hooks the game's quest tracker, and the journey's map line is drawn on the addon's own layer, never as a world map pin. Automated checks keep it that way.

## 0.6.1 (beta), 2026-11-29

- **The guide follows your progress.** Each objective counts on its own: finish one and the waypoint moves on to the next objective or stop, planned again from where you stand. The next stop weighs how much you can do there against how far it is, so a spot with three objectives beats a lone quest a little closer, and the waypoint no longer flips between two stops that are about as good.
- **Your route:** the book's quest list now starts with the next steps of your top zone's route, in the order the guide takes you, with the guide's current step first. The lists below it leave out the quests already in those steps (collapse "Your route" to see them all), and "+N more steps" opens the zone's route. It follows your progress while the book is open, even with the guide off. The "Recommended — take it" ribbon names the route step, and `/advisor summary` lists your route first.
- **Dungeons by level:** the recommended dungeon is the one whose level range fits you and whose quests you still have to do, including chains that end inside it. Distance no longer counts. It says why: "Best at 19 — 4 quests to do", or "Best at 19 — All quests done". Its page skips "Before You Go" when there is nothing to pick up.
- **Right Here** also counts the quest hub you are standing in, not only what is within about 300 yards.
- **New settings:** map icon size, text size and window size. The book also has a grip at its corner: drag it to make the whole book bigger or smaller. The About line in the settings now wraps.
- **More names in your language:** reputation names in quest rewards now come from the game. NPC names on the open book page and quest titles switch to your language as soon as the game has them.
- **The waypoint box** no longer covers the minimap: when its spot above the quest tracker would, it sits left of the tracker instead, and it finds its spot again after you change the layout in Edit Mode. `/advisor box reset` in combat says the box moves after the fight. An event or area objective shows the game's own text and progress, and on non-English clients the box no longer mixes up the counts of two objectives in a rare case.
- **Better routes in busy zones:** in zones with many quests the route planner no longer runs out of time before it can shorten the route after its first steps.
- **Show on Map** (and a click on the quest giver's marker in the book's mini map) for a quest in your log whose turn-in place is not known (some turn in inside a dungeon) now sets the turn-in at the quest giver's spot: the box says whom to turn in to, or "Go to the waypoint", instead of staying empty or saying there is no map position. The map shows a pin even when the game cannot set a waypoint.
- **Shift+click marking:** releasing one Shift key while holding the other keeps marking on; the fallback map pin (shown when no waypoint can be set) can be marked too; the tooltip says "off in combat" as soon as a fight starts; a mini map shield shared by two different NPCs names both ("Quest giver: A · Turn in: B").
- **Quest data fixes:** 18 quests whose earlier steps are alternatives (for example the first Taming the Beast, Call of Water and Moonglade) now open after any one of them instead of all of them, and 4 quests no longer wait for a quest of the other faction (for example Mission Accomplished!).
- **Restart the game after installing this update** (a /reload is not enough): the minimap button and the "Recommended — take it" ribbon at quest givers moved into new addon files, which the game loads only on a restart. Until you restart, those two are missing; everything else works.
- Under the hood: a large code cleanup (shared helpers instead of copies, the quest log tab split into three files), stronger automated tests, and data pipeline cleanups.

## 0.6.0 (beta), 2026-11-28

- **In your language:** the addon follows the language of your game (the launcher's choice): German, French, Spanish (Europe and Latin America), Brazilian Portuguese, Russian, Korean and Chinese (Traditional and Simplified). Quest, NPC and zone names come from the game in your language; object names, dungeon names and reputation faction names stay English. Shift+click on a non-English client works once the game knows the NPC, usually when you are near it.
- **Shift+click marking now works in every language** (it needed an English client before).
- Objective counts ("3/10") now work in every language.
- The translations are machine-made with Blizzard's own terms; corrections are welcome on the project's issue tracker.
- **Restart the game after updating** (new addon files).

## 0.5.0 (beta), 2026-11-28

- **Shift+click** a quest giver, turn-in or enemy marker on the map (or on the book's mini map) to put a raid marker on that NPC (X by default; pick another in the settings). The click also sets the waypoint as before. It works when the NPC is close enough for the game to see it, and not in combat. Marking needs an English game client for now.
- **A small box above the quest tracker** shows what to do at your waypoint or for the quest you show on the map ("Talk to …", "Kill … 3/10", "Look for Wanted Poster", …). Click **✖** to mark the NPC when you are near. Drag the box to move it; `/advisor box reset` puts it back.
- **Quests given by objects** (posters, books) now name the object.
- Reward names in the book now wrap inside their frame, like the game's own reward list.
- **Show on Map** for a quest you are already on also fills the waypoint box with that quest's objectives.
- **Restart the game after updating** (new addon files).

## 0.4.0 (beta), 2026-11-28

- The guide steps aside when you track a quest with the game's quest arrow; click **Resume guide** to continue to your next quest.
- "Continue with waypoint" is now **Resume guide** (the button, the minimap menu and `/advisor guide resume`; `continue` still works).
- The guide no longer pauses when the game itself starts tracking a quest you just accepted or turned in, or right after you log in.
- **Resume guide** always continues from up-to-date data, and after a /reload the guide does not send you back to a spot you already reached.
- Faster: recommendations are computed about 15% quicker, and the world-map pins are no longer rebuilt while the map is closed.
- Under the hood: code cleanup, removal of unused code, and stronger automated tests.

## 0.3.0 (beta), 2026-11-27

- **Restart the game after updating** (this version adds new files; /reload is not enough).
- Text on the book's parchment no longer has a blurry shadow.
- **Level fit:** the advisor recommends only yellow and green quests, and steers you to the zone and route that fit your level. Orange quests and quests you cannot take yet no longer appear in the recommendations.
- **Later — too high for now:** a new, collapsed list in the book with the quests that are too high for now. Each row says at which level it gets good. The list remembers whether it is open, per character.
- **Catch-up:** a zone with mostly green quests shows "Catch up — N quests you skipped at your level".
- **The guide:** it sets a waypoint to the next step of your zone route and moves it when the step changes. Show on Map, a map pin click or a waypoint of your own pauses it until you press "Resume guide", and so does removing its waypoint; it never overrides your own waypoint. While it is paused, the book and the minimap menu say "Guide: Paused" (chat says so once). It waits out combat. Turning it off removes its waypoint. `/advisor guide on|off|resume` controls it.
- **Guide controls:** right-click the minimap button for "Guide: On/Paused/Off", "Resume guide" and "Settings". The book's main page has the same guide toggle and a "Resume guide" button.
- **Quest mini map:** the blue dot for your own position is gone.
- **One waypoint marker:** Show on Map and the map pins now leave just the game's own waypoint pinpoint. Our extra gold pin and the game's square map pin no longer sit on top of it. A waypoint you place yourself keeps its pin. `/advisor debug` now lists the world map's pins, in case a pin still doubles up.
- **At the quest giver:** when you open a quest the advisor recommends, a small "Recommended — take it" ribbon under the quest window says why (its list, zone route step or dungeon) and about how much XP it gives. You can turn it off in the settings: "Mark recommended quests at quest givers".
- **Chain badge:** a chain you cannot finish shows a grey icon instead of a green one, and a dungeon quest your character cannot take says why (for example "Horde only").
- The book's bookmark on the Map & Quest Log now looks like the other side tabs and sits with them.
- The quest mini map's objective dots now say what they are: the item or creature, how many you need, where items drop, and your progress.
- Fixed: required item counts (e.g. Up to Snuff needs 15, not 1).

## 0.2.0 (beta), 2026-11-27

- **Restart the game after updating** (this version adds new files; /reload is not enough).
- **Unlock Path:** a quest's details show the chain of quests that unlock it, in order, with what is done, where to start, and the XP on the way. Long chains fold their done steps.
- **Chain badge:** on a dungeon's quest list, a chain-link icon marks quests that need earlier quests, with how many are left.
- Prerequisite quests that the advisor does not recommend (for example ones started from an item) still appear in the chain by name.
- **Chain n/m** now counts the same quests as the Unlock Path.
- **Fixed:** a Lua error after every recompute while the world map had not been opened yet.

## 0.1.0 (beta), 2026-11-26

First public beta for WoW: Forever (1.60.1).

- **Book window** (`/advisor`, a key binding, the bookmark on the Map & Quest Log, or the minimap button): recommended zones, quests and dungeon for your character.
- **Zone routes:** an ordered, step-by-step plan through a zone, with done steps checked off.
- **Quest details:** levels, chain progress, giver location, a zone mini map with markers, objectives, and reward items with tooltips, links and dressing-room preview.
- **Quest search** by name, and a **right-click menu**: Show on Map, Link to Chat, Ignore.
- **World-map pins** for recommended quest givers and turn-ins; click a pin to set a waypoint.
- **Dungeon advice:** which quests to pick up before you go, and where the entrance is.
- Every race and class, including Skyborne. A quest is never recommended when the data says your character cannot take it.
