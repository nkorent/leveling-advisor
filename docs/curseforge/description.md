> **For WoW: Forever only.** Leveling Advisor is built for the WoW: Forever client (1.60.x) and its quest data. It does not work on Classic Era, Hardcore, Anniversary or the retail (Midnight) game.

# Leveling Advisor

**Your leveling assistant for WoW: Forever: which quests to do next, where to go, and what to do when you get there.**

Leveling Advisor reads your character's level, race, class, zone and quest log, and works out which quests fit your level. It then tells you the best zone and route for them, and which dungeon is worth running. You don't have to look anything up on a website, and you don't need a guide made by hand. It is built for players with many alts: every character gets advice for its own level, faction, race and class.

---

## What it recommends

### Quests that fit your level
- **Only yellow and green quests are recommended,** the ones that are worth your time right now.
- **Orange quests** wait in a collapsed **"Later — too high for now"** list, and each one says at which level it gets good.
- **Grey and red quests are never recommended.**
- Elite and group quests are included by default. Switch them off in the settings if you play solo.

### The best zone for your level
- **Zones are ranked by the XP of the quests that fit you,** minus the travel to get there.
- **Your current zone stays on top** while it still has quests that fit you. When it runs out, the advisor points you to the next zone and how to get there (road, boat, zeppelin, tram or portal).
- **Catch up:** a zone with many green quests you skipped says so ("Catch up — 6 quests you skipped at your level"), so you can tidy up before moving on.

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
- **The next stop is worth the walk:** a spot where you can do several things beats a lone quest a little closer.
- **It follows your progress:** each objective you finish counts, and the route is planned again from where you stand.

### Dungeons
The dungeon that fits your level, chosen by its level range and the dungeon quests you have left (chains that end inside the dungeon count too), never by how far away it is. You get:
- its level range and the level it is **best at**;
- how many of its quests you can do now ("Best at 19 — 4 quests to do"), or **"All quests done"**;
- the entrance on the map;
- a **"Before You Go"** list of the dungeon quests to pick up first.

---

## How it helps you in the game

- **The book.** A two-page window with your zones and dungeon on the left and the quests on the right. Open it with `/advisor`, a key binding, the minimap button, or the Leveling Advisor bookmark on the Map & Quest Log. Drag the grip at its corner to make it bigger or smaller.
- **The guide (automatic waypoint).** The game's waypoint arrow always points at your next step: the next quest giver, objective area or turn-in. It moves on by itself as you quest, even with the book closed: finish one objective and it points at the next. The book's "Your route" always starts where the guide points.
  - It steps aside when you track a quest yourself or place your own waypoint, and never overrides yours.
  - "Resume guide" brings it back.
  - Turn it on or off from the minimap button's right-click menu, the book, or `/advisor guide`.
- **What to do at your waypoint.** A small box near the quest tracker (its default spot keeps clear of the minimap) says what to do there, with live counts: "Talk to …", "Turn in to …", "Kill Bloodtusk Raider 3/10", "Collect … — drops from …", "Look for Wanted Poster". Drag it anywhere; `/advisor box reset` puts it back in its default spot.
- **Shift+click to mark the NPC.** Shift+click a quest giver, turn-in or enemy on the map (or on the book's mini map). It sets the waypoint and puts a raid marker over that NPC's head in the same click: X by default, or pick skull, star, moon and the rest in the settings.
  - The ✖ button in the box does the same once you are near.
  - Marking works when the NPC is close enough for the game to see it, and not in combat.
- **Map pins.** Small gold-rimmed shields with **!** (pick up) and **?** (turn in) mark the recommended quests on the world map. Hover one for the quests and XP, click it for a waypoint. Make them bigger or smaller in the settings.
- **At the quest giver.** When an NPC offers a quest the advisor recommends, a small **"Recommended — take it"** ribbon under the quest window says why and how much XP it gives.
- **Quest details.** For any quest you get:
  - why it is recommended, and its XP;
  - its chain, with an **Unlock Path** of the quests that unlock it and where to start;
  - the items it provides, requires and rewards, with item tooltips;
  - a **mini map** with the giver, the turn-in and the objective areas. Hover an objective dot to see what to kill or collect, how many, where it drops, and your progress.
- **Search** for any quest by name, and **right-click** any quest to show it on the map, link it to chat, or ignore it.

---

## Commands

| Command | What it does |
| --- | --- |
| `/advisor` | Open or close the book |
| `/advisor summary` | Print the recommendations in chat |
| `/advisor guide on \| off \| resume` | Switch the guide on or off, or resume it |
| `/advisor box reset` | Put the waypoint box back in its default spot |
| `/advisor map <questID>` | Show a quest on the world map |
| `/advisor ignore <questID>` / `unignore` | Hide a quest on this character, or show it again |
| `/advisor settings` | Open the settings |
| `/advisor help` | List every command |

## Settings

Include elite and group quests · Recommend dungeons · Map pins for all recommended quest givers · Minimap button · "Recommended — take it" at quest givers · The guide (per character) · The waypoint box · The Shift+click marker icon · The local quest recorder · Map icon size · Text size · Window size.

---

## Good to know

- **Beta.** The addon is in active development; please report anything that looks wrong.
- **Restart the game after updating** when the release notes say so (new addon files need a restart; /reload is not enough).
- **Languages:** the addon follows your game's language (the launcher's choice): English, German, French, Spanish (Europe and Latin America), Brazilian Portuguese, Russian, Korean and Chinese (Traditional and Simplified). Quest, NPC, zone and reputation faction names come from the game in your language; object names and dungeon names stay English. Shift+click on a non-English client works once the game knows the NPC, usually when you are near it. The translations are machine-made with Blizzard's own terms; corrections are welcome on the project's issue tracker.
- **Privacy:** the optional quest recorder keeps its data on your computer and never sends anything. `/advisor export` makes a text you can share on purpose to help improve the data. Switch the recorder off in the settings.

## Credits and data sources

The quest data is built from:
- **QuestieDB** (WoW: Forever data, GPL-3.0);
- **outof.games** (WoW: Forever quest, NPC and map data);
- **OpenMap** (MIT: dungeon entrances, travel routes and zone levels);
- an in-game census of zone map sizes.

Leveling Advisor is open source under **GPL-3.0**, and is not affiliated with Questie.

Source code and issues: see the Source and Issues links on this page.
