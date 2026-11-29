# Changelog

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
