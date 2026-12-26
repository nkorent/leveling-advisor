![Leveling Advisor: which quests to do next, where to go, and what to do when you get there](https://media.forgecdn.net/attachments/2374/139/banner-png.png)

> **For WoW: Forever only.** Leveling Advisor is built for the WoW: Forever client (1.60.x) and its quest data. It does not work on Classic Era, Hardcore, Anniversary or the retail (Midnight) game.

# Leveling Advisor

**Your leveling assistant for WoW: Forever: which quests to do next, where to go, and what to do when you get there.**

Leveling Advisor reads your character's level, race, class, zone and quest log, and works out which quests fit your level. It then tells you the best zone and the fastest route to clear it, and which dungeon is worth running. A waypoint, a compass and gold dots along the roads and the passes between zones take you there. You don't have to look anything up on a website, and you don't need a guide made by hand. It is built for players with many alts: every character gets advice for its own level, faction, race and class.

You choose how you are led: let the guide plan from your quests and level as you play, follow a fixed **optimised route** for your race and class from level 1 to 60, or pick any zone yourself and say **"Guide me here"**.

---

## What it recommends

![The best zone for your level: zone cards with the time each takes and the level you reach](https://media.forgecdn.net/attachments/2374/138/zones-png.png)

### Quests that fit your level
- **Only yellow and green quests are recommended,** the ones that are worth your time right now.
- **Orange quests** wait in a collapsed **"Later — too high for now"** list, and each one says at which level it gets good.
- **Grey and red quests are never recommended.**
- Elite and group quests are included by default. Switch them off in the settings if you play solo.

### The best zone for your level
- **Zones are ranked by the XP of the quests that fit you,** minus the travel to get there.
- **Your current zone stays on top** while it still has quests that fit you. When it runs out, the advisor points you to the next zone and how to get there (road, boat, zeppelin, tram or portal).
- **Catch up:** a zone with many green quests you skipped says so ("Catch up — 6 quests you skipped at your level"), so you can tidy up before moving on.
- **How long, and what level at the end:** each zone card says about how long the zone takes and the level you reach when you finish it, for example "~2 h 11 min · level 22 (75%) at the end". The time is the zone's route at your running speed, about 30 seconds per quest step, plus the trip there from where you stand. It is an estimate, made to compare one zone with another.

### Recommendation lists
- **Your route:** the next steps of your top zone's route, in the order the guide takes you, with the guide's current step first. The lists below leave out the quests already in it.
- **Ready to Turn In:** quests in your log that are complete.
- **Right Here:** fitting quests close to where you stand, or in the quest hub you are in.
- **Class Quests:** your class quests, when you can take them.
- **Continue Your Chains:** the next step of chains you have started.
- **For Your Next Zone:** quests worth picking up before you move on.
- **Later — too high for now:** orange quests and quests you can't take yet, each with the level at which it gets good.

### A route through the zone
Pick a zone and you get a step-by-step route: where to pick up, what to do, and where to turn in. Each step shows the quests and the XP it is worth.
- **Planned for the shortest clear time:** the whole zone is ordered at once. An area's objectives are batched into one visit and a chain's returns are done together. On real states it cuts the clear time by about 6% and raises XP per hour by about 7% against one stop at a time.
- **It follows the plan:** the guide goes through the steps in order, and your progress never reshuffles the list. It plans again only when you go to another zone, take or abandon a quest, a step becomes impossible, or a level-up changes the quests. Walking about the zone keeps your route, and **"Recalculate route"** (the minimap button's and the section's right-click menus) plans the best route again from where you stand. The quest you are doing always stays first.
- **It continues into the next zone,** after the quests already in your log are finished, with real travel: boat, zeppelin, tram, portal, the flights you know and your Hearthstone.
- **Walks between zones go through the real passes.** The addon knows the 349 places where a character can walk from one zone into the next, taken from the game's terrain. A walk into another zone goes through them, never in a straight line over the mountains, and some passes are one-way, like a ledge you can drop down but not climb.
- **It asks before it changes zone:** the route keeps its zone until you say otherwise. Stop in another zone off the way with quests for you and a small window asks "You're in Feralas now. Plan your route here?" ([Plan here] or [Keep my route]); after a level-up that gives the zone you are leaving enough quests again, it asks "Tanaris has 3 quests for your level now. Stay here?". Never in combat, while you are dead, in flight, on the boat or zeppelin your route takes, in an instance or during the Turn-in route.
- **Quests that need the same item** are collected together and handed in together, and the step says "Keep them: 2 quests need 10." so you don't sell them.
- **Higher-level quests with nothing to fight** (only something to pick up off the ground) are recommended too; orange quests that need higher-level mobs killed wait until you level.
- **It skips what isn't worth doing:** repeatable quests without XP and escort quests are never recommended, and a quest that adds far more travel than its XP is worth is left out of the route.
- **Collected along the way:** items that lie all over a zone get no walk of their own. The route takes the quest before its tour of the zone and hands it in after.
- **Timed with your mount and flight paths:** the route orders its steps by time at your speed, and where flying between two flight points you know beats the walk, the guide says "Go to the flight master in A, fly to B".
- **A quick quest is handed in at once:** when its objective and turn-in lie right by its giver, the route does it and hands it in before moving on.
- **Pickups read as pickups:** "Pick up *quest* from *NPC*" ("Pick up 4 quests from *NPC*" where space is short).
- **Cliffs count:** walks inside a zone are measured as walked, not in a straight line, so a quest giver on a plateau is not "near" when the only way up leads round half the zone.
- **The item a quest needs comes first:** where a quest needs an item its log does not list (the remains you bury, the key of a cage), getting it is a step of its own before the place it is used.
- **Places from the game's own map:** for a quest in your log whose objective place the data does not know (many in Mount Hyjal), the guide leads to the place the game's map shows for it.
- **City errands are left out:** a quest given and handed in in a capital with nothing to do outside one is not recommended.

### The optimised route
A switch on the guide's page ("Optimised route", or `/advisor route on`). On, the guide follows a fixed route written for your race and class from level 1 to 60: every quest to pick up, do and hand in, zone part after zone part. It is off by default and kept per character.
- **Stops on the route:** the flight paths to learn and the inns to bind your Hearthstone at are steps of the route.
- **No grinding between levels:** where the route's next quests need a level you don't have yet, the guide leads you through other quests nearby, from the zone you are in first, until you reach it.
- **A zone is finished before you leave it,** and its other quests that fit your level are taken along while your log has room. A character ahead of the route finishes what is left zone by zone.
- **Dungeons on the way:** the route runs the dungeons whose quests are worth the trip (15 for the Horde). It leads you to every quest of the dungeon and the chains that open more, then to the entrance, and lists what each quest asks for inside. "Skip this dungeon" leaves one out; `/advisor dungeon` lists them and sets your own choice.
- **"Find my place on the route"** works your place out again from your level, your finished quests and your log.
- The order of the route's steps comes from Questfarer (see the credits). Quest names, objectives, rewards and travel are Leveling Advisor's own.

### Quest where you want

![All zones and dungeons: open any zone and click Guide me here](IMAGE-TO-UPLOAD: docs/images/ownway.png)

- **All zones and dungeons.** A button on the book's main page lists every leveling zone of your side, lowest level first, with the number of quests it has for you now, and every dungeon with its quests to do. Click a row to open that zone or dungeon.
- **Guide me here.** On a zone's page, "Guide me here" makes the guide lead you to that zone and through its quests, whatever it would recommend itself. The optimised route waits meanwhile.
- **Recommended guide.** One click hands the choice of zones back to the guide (on the main page, the page of all zones, the chosen zone's page and both right-click menus). The guide also goes back by itself when your zone has nothing left for you, and says so in chat.
- **Pick up its quests.** Every dungeon has a page with its quests, where to pick each of them up, and its entrance. "Pick up its quests" adds that dungeon's quests to your route, whatever your level.

### Dungeons
The dungeon that fits your level, chosen by its level range and the dungeon quests you have left (chains that end inside the dungeon count too), never by how far away it is. You get:
- its level range and the level it is **best at**;
- how many of its quests you can do now ("Best at 19 — 4 quests to do"), or **"Best at 19 — All quests done"** when none are left;
- the entrance on the map;
- a **"Before You Go"** list of the dungeon quests to pick up first;
- about how long a typical run takes and the level you reach at the end ("~1 h 0 min · level 21 (86%) at the end"), for a group of 5 and not a full clear.

---

## How it helps you in the game

![The compass and the Leveling Advisor section show your next step](https://media.forgecdn.net/attachments/2374/137/guide-png.png)

![Gold dots on the map lead you along the roads to your next step](https://media.forgecdn.net/attachments/2374/136/way-png.png)

![Your route on the map, numbered like the Next list](IMAGE-TO-UPLOAD: docs/images/route.png)

- **A welcome window and a guided tour.** The first time you log in with the addon, an 8-step tour shows you the real interface, a gold ring round each part: the minimap button, the book, the section, the menus, the way on the map, the compass and the zone prompt. Start it again any time with "Show the tour" in the right-click menus, the settings, or `/advisor tour`.
- **The book.** A two-page window with your zones and dungeon on the left and the quests on the right. Open it with `/advisor`, a key binding, the minimap button, or the Leveling Advisor bookmark on the Map & Quest Log. Drag the grip at its corner to make it bigger or smaller.
- **The guide (automatic waypoint).** The game's waypoint arrow always points at your next step: the next quest giver, objective area or turn-in. It moves on by itself as you quest, even with the book closed: finish one objective and it points at the next. The book's "Your route" always starts where the guide points.
  - It steps aside when you track a quest yourself or place your own waypoint, and never overrides yours.
  - Two clear modes, the same in the book, the minimap button's menu and the section's menu: **"Turn in finished quests"** (the Turn-in route) and **"Resume leveling guide"** (stops a running route, turns the guide on if it is off, and resumes it if it is paused).
  - "Guide: On/Off" is on the book's heading line, and `/advisor guide` works too.
  - Every button, menu item and setting has a tooltip that says what it does.
- **The Advisor Leveling Guide page.** The small cog on the book's main page ("Guide settings") opens the guide's own page: its switches, your next steps as a numbered list with a line that says why the current step comes now, your class training and the zones ahead. "How the guide works" explains every switch on one page.
  - **Trainer stops.** When new skills wait for you and a trainer of your class is on your way (in the city you stand in, or close by in any zone), the guide leads you to the trainer first, then goes on with your route. You can turn the stops off in the settings.
  - **"Ahead"** lists the next five zones the guide expects to lead you through, each with the level you reach there. It is worked out from your character as it is now, never from a fixed path, so a dungeon run or a skipped quest changes nothing for the worse.
  - **Vendor stops.** When your bags are nearly full or your gear is badly worn, the guide leads you to a vendor on your way: "Sell and repair at …". A setting turns the stops off.
- **Errands on your way.** Quests finished in one zone and handed in in another are part of the guide: a city, or a zone where you only hand quests in, becomes a stop "On your way — 3 quests to turn in or pick up" when the detour is worth it.
- **The Leveling Advisor section.** A section next to the game's quest tracker, left of "All Objectives" with the top edges level, in the tracker's own look. It says what to do at your waypoint, with live counts: "Talk to …", "Turn in to …", "Kill Bloodtusk Raider 3/10", "Collect … — drops from …", "Look for Wanted Poster". Under the step it names the zone and, while the guide runs, the next steps (up to 10, set by "Steps shown", several actions at one place on one line).
  - Hover a line or the title to light it up, then click to open the world map at that place. A pulsing gold ring shows the spot and goes away when the map closes. An objective line opens its own place, and your waypoint stays as it is. A quest in your log opens in the Map & Quest Log too.
  - **The quest item buttons.** When your step's quest, or a quest in a "Next:" card, has an item to use, a button with that item sits left of the step or the card's number. Click it to use the item; it shows the item's count and cooldown, and it keeps working in combat.
  - **"Collect … along the way."** Up to two lines under the step name things other quests in your log need that lie by your way there, such as "Collect Fungal Spores along the way 0/4". It knows every spot where such objects stand. Only things picked up from the ground count, never creature drops. The counts are live, and a click shows the spot on the map.
  - **"All the time:"** what your quests ask for all over the zone you are in, each with the item's icon and your count, like Un'Goro's Power Crystals: "All the time: [Red Power Crystal] 3/7 [Blue Power Crystal] 0/7". Hover it for the names and quests.
  - **"Next:"** reads like the game's own quest tracker: each step has a round number badge and its place (the NPC, or the zone), then each quest in gold with what to do there on a dashed line under it, the item's icon and your count from the quest log, "Turn in" with its XP and the quest's rewards as icons (hover one for the item's tooltip), or "Pick up". A "Why:" line says why the current step comes now. Hover a step for its quests; a click shows its place on the map.
  - **"… along the way" and "… before you leave this zone".** Under the step, lines name what you can do in passing: a finished quest to hand in close to your way or anywhere in the zone you are in, creatures of your quests where your way passes them, and a rare or named creature near your way ("Kill … if it is up").
  - **Targets under "Collect …":** the creatures the item drops from, each with your marker's icon. Click one to target it and put the marker over its head (when it is near, out of combat).
  - Fold it with its collapse button, and drag its header anywhere. Right-click the header for Pause guide, the two modes, Recalculate route, Show the tour, Open the book, reset its position or hide it.
  - **Skip or abandon from the section.** Ctrl+Right-click a step (the block, a line or a "Next:" line) for "Skip this step" (the guide stops recommending its quests; undo with `/advisor unignore <id>` or the book's menu), "Abandon <quest>" (our own confirm; abandoning also skips it) and, on a Turn-in route stop, "Skip this turn-in". After an abandon the addon offers to destroy the quest's leftover items, one at a time: only items the quest gave you or quest items, never one a quest still in your log needs, never without your click, never in combat.
  - **Its top stays where it is:** the lines fill downwards, so the section never jumps up and down as your steps or the quest tracker change. Drag it and it keeps its top edge there.
  - It finds its spot again after Edit Mode; `/advisor tracker reset` puts it back.
- **The compass.** A small compass at the top of the screen, in the look of the game's own waypoint. It shows the distance to your next step and what to do there ("Pick up: The Blackwood Corrupted", "Turn in: Either Way", "Kill Young Panther", "Take the boat to Wetlands"). Once you reach an objective's area it says "Kill Young Panther around this area 3/10" until you are done or move on. While the dots of the way show, it points along them about 40 yards ahead, round the bend of the road. Without dots it points straight at the step. It shows as soon as the guide sets a waypoint and hides when you get there. Drag it anywhere; `/advisor compass reset` puts it back, and a setting hides it.
- **The way on the map.** Gold dots on the world map and the minimap lead you along the walking way to your next step.
  - **The ground:** the dots keep to the road as long as it doesn't go far out of the way, go round cliffs, buildings and water, cross bridges and climb the ramp to an NPC on a hill, so you never have to look for the way up.
  - **Caves:** when a quest's place is in a cave, the dots lead in through its entrance.
  - **Other zones:** when your step is in another zone, the way goes through the pass between the zones, even when the road bends far from the straight line.
  - **What it avoids:** it never leads up a cliff or across water inside a zone. It goes round the other faction's towns and areas well above your level when a reasonable detour exists.
  - **When they go:** the dots stay until you are within 10 yards.
  - **No dots where the ground is unknown:** in instances, for a target on another continent, or across a lake. The waypoint and the compass work as before there.
  - Two settings turn the dots off.
  - **Your route, numbered.** With the map open and the guide leading, a gold line runs from you through the current step and the next ones. Each stop carries the same number as in the "Next:" list. A flight, a boat or a zeppelin is drawn from the flight master or the dock to where it lands.
- **Shift+click to mark the NPC.** Shift+click a quest giver, turn-in or enemy on the map (or on the book's mini map). It sets the waypoint and puts a raid marker over that NPC's head in the same click: X by default, or pick skull, star, moon and the rest in the settings.
  - Shift+click a line in the Leveling Advisor section, or its ✖ button, to mark the NPC once you are near (your waypoint stays as it is).
  - Marking works when the NPC is close enough for the game to see it, and not in combat.
- **Map pins.** Small gold-rimmed shields with **!** (pick up) and **?** (turn in) mark the recommended quests on the world map. Hover one for the quests and XP, click it for a waypoint. Make them bigger or smaller in the settings.
- **At the quest giver.** When an NPC offers a quest the advisor recommends, a small **"Recommended — take it"** ribbon under the quest window says why and how much XP it gives.
- **Quest details.** For any quest you get:
  - why it is recommended, and its XP;
  - its chain, with an **Unlock Path** of the quests that unlock it and where to start;
  - the items it provides, requires and rewards, with item tooltips;
  - a **mini map** with the giver, the turn-in and the objective areas. Hover an objective dot to see what to kill or collect, how many, where it drops, and your progress.
- **What's new, after every update.** The first time you log in after an update, a window says in plain words what changed. It shows once; `/advisor news` opens it again.
- **Search** for any quest by name, and **right-click** any quest to show it on the map, link it to chat, or ignore it.

---

## The Turn-in route

![The Turn-in route: the fastest trip to hand in every finished quest](https://media.forgecdn.net/attachments/2374/135/turnin-png.png)

Finished quests scattered all over the world? Press **"Turn in finished quests"** in the book or in the minimap button's right-click menu, or type `/advisor journey`. Leveling Advisor plans the fastest trip over the whole world, from where you stand, to hand in every completed quest (exact up to 10 stops, Hearthstone choice included), and the guide takes you there step by step.
- **Every way to travel:** walking or riding at your own speed, boats, zeppelins, the Deeprun Tram, the portal between Rut'theran Village and Darnassus, the flight paths your character knows, and your Hearthstone when it is ready and saves time. It swims only when that is clearly faster.
- **Real walks between zones:** a walk into another zone is priced through the passes between them. Handing in quests at Gilveradin Sunchaser in The Hinterlands, a Horde character flies to Tarren Mill and takes the road from Hillsbrad, not to Hammerfall and over the mountains.
- **Talk-to quests and flights:** a talk-to (breadcrumb) quest counts as ready to turn in. A flight reads "Go to the flight master in A, fly to B". As soon as it takes off, the waypoint and the map move on to the next stop. With no known flight point, the route asks once to open a flight master's map.
- **Learned as you play:** your flight paths when you open a flight master's map, and your Hearthstone's spot when you bind at an innkeeper or after your first hearth.
- **Step by step:** "Turn in to …", "Take the boat to Wetlands", "Fly to …", "Use your Hearthstone (…)". The waypoint and the compass follow each step, and the Leveling Advisor section reads "Turn-in route · 3 of 9" with the next steps.
- **The whole route on the world map:** every walk of the route is drawn as gold dots along the ground and through the passes, found in the background a few seconds after the route starts. Flights, boats and zeppelins are a gold line.
- **It keeps up:** a quest you turn in or abandon drops its stop, and if you leave the planned path it plans the rest again from where you are.
- **Turn-ins it can't plan are listed:** a turn-in in the other faction's capital, an unknown turn-in place, or one nothing leads to is listed in chat as "Turn in yourself".
- `/advisor journey stop`, "Resume leveling guide" or turning the guide off ends it.

---

## Commands

| Command | What it does |
| --- | --- |
| `/advisor` | Open or close the book |
| `/advisor summary` | Print the recommendations in chat |
| `/advisor guide on \| off \| resume` | Switch the guide on or off, or resume it |
| `/advisor journey [stop]` | Start the Turn-in route, or stop it (Resume leveling guide) |
| `/advisor route [on \| off]` | Turn the optimised route on or off |
| `/advisor dungeon [<key> on \| off \| auto]` | List the dungeons, or set your own choice for one |
| `/advisor tracker reset` | Put the Leveling Advisor section back in its default spot |
| `/advisor compass reset` | Put the compass back in its default spot |
| `/advisor map <questID>` | Show a quest on the world map |
| `/advisor ignore <questID>` / `unignore` | Hide a quest on this character, or show it again |
| `/advisor settings` | Open the settings |
| `/advisor tour` | Show the welcome window and the guided tour again |
| `/advisor news` | Show what is new in this version again |
| `/advisor dump` | Copy your character's state for a bug report (no name, realm or account) |
| `/advisor help` | List every command |

## Settings

Include elite and group quests · Steps shown (1 to 10) · Recommend dungeons · Map pins for all recommended quest givers · Minimap button · "Recommended — take it" at quest givers · The guide (per character) · The optimised route (per character) · Run every dungeon that has quests · Trainer stops · Vendor stops · The Leveling Advisor section · The compass · The way on the world map · The way on the minimap · The Shift+click marker icon · The local quest recorder · Map icon size · Text size · Window size.

---

## Good to know

- **Feedback.** Please report anything that looks wrong on the project's issue tracker.
- **Restart the game after updating** when the release notes say so (new addon files need a restart; /reload is not enough).
- **Gamepad players:** the quest pins on the world map use the map's own pin system, which may cause problems with the gamepad interface. The journey's map line and the map ring don't use it.
- **Another addon in the same spot:** if another addon draws its own section next to the quest tracker where ours sits, drag ours away.
- **Bug reports:** `/advisor dump` copies what the advisor decides from (your faction, race, class, level, place, quest log, finished quests, settings, known flight points and bind spot). A report with it can be replayed exactly. No character name, realm or account is in it.
- **Quests whose place nobody knows:** for some newer quests the data has no objective place. Before you take such a quest the route knows only where it is picked up and handed in; once it is in your log, the guide uses the place the game's map shows.
- **Languages:** the addon follows your game's language (the launcher's choice): English, German, French, Spanish (Europe and Latin America), Brazilian Portuguese, Russian, Korean and Chinese (Traditional and Simplified). Quest, NPC, zone and reputation faction names come from the game in your language; object names and dungeon names stay English. Shift+click on a non-English client works once the game knows the NPC, usually when you are near it. The translations are machine-made with Blizzard's own terms; corrections are welcome on the project's issue tracker.
- **Privacy:** the optional quest recorder keeps its data on your computer and never sends anything. `/advisor export` makes a text you can share on purpose to help improve the data. Switch the recorder off in the settings.

## Credits and data sources

The quest data is built from:
- **QuestieDB** (WoW: Forever data, GPL-3.0);
- **outof.games** (WoW: Forever quest, NPC and map data);
- **OpenMap** (MIT: dungeon entrances, travel routes and zone levels);
- **Blizzard's client tables**, via wago.tools (the Deeprun Tram and the Rut'theran Village portal);
- an in-game census of zone map sizes.

Walking maps, and the passes between zones derived from them: **Shortest Path Forever** by Cillian Berragan (GPL-3.0-or-later), baked from the WoW: Forever client's terrain with TrinityCore's tools (GPL-2.0-or-later; Recast/Detour, zlib); road coverage from the client's road textures, with Polestar's reviewed road-texture list (Fitz, GPL-3.0-or-later, used with permission). Leveling Advisor is not affiliated with these projects, and they are not needed in game.

The order of the optimised route's steps comes from **Questfarer** by ORF Studio (GPL-3.0, https://github.com/slimbozs/Questfarer), read as data when the addon is built. Nothing of Questfarer is needed in game.

Leveling Advisor is open source under **GPL-3.0**, and is not affiliated with Questie or Questfarer.

Source code and issues: see the Source and Issues links on this page.
