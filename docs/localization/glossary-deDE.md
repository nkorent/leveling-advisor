# Glossary — German (deDE)

Terms used in `LevelingAdvisor/Locales/deDE.lua`.

**Source.** Blizzard's GlobalStrings table for deDE (with enUS beside it), downloaded from
`https://wago.tools/db2/GlobalStrings/csv?locale=deDE`. That is retail build 12.1.7.71087, the
nearest retail build to Forever 1.60.1, which runs on the retail engine. The "Tag" column gives
the GlobalStrings key. "No Blizzard term" means the table has no entry for the term, so the
natural German UI word is used instead.

**Form of address.** The German client still says "Ihr", "Euch", "Euer" and "Eure", capitalised.
Examples are `REWARD_ITEMS_ONLY` "Ihr bekommt:" and `TUTORIAL42` "Direkt vor Euch…".
Instructions use the "Ihr" imperative, as in `HELP_TEXT_SIMPLE` "Gebt '/hilfe' ein…" and
`NPE_BINDPROMPT` "Sprecht mit…". The addon follows that. Short action lines (task box, menu items,
settings) use the infinitive, as Blizzard's buttons do ("Quest teilen", "Diesen Platz ignorieren").

## Core terms

| English | German | Source (tag) |
|---|---|---|
| Quest / Quests | Quest / Quests (die Quest) | `QUESTS_LABEL`, `TRANSMOG_SOURCE_2` |
| Quest log | Questlog | `QUEST_LOG` |
| Quest giver | Questgeber | `TUTORIAL_TITLE1` |
| Turn in | Abgeben | `TURN_IN_QUEST`, `MAP_LEGEND_TURNIN` |
| Ready for turn-in | Bereit zur Abgabe | `QUEST_WATCH_QUEST_READY` |
| Accept / pick up | Annehmen | `ACCEPT` |
| Quest completed | Quest abgeschlossen | `QUEST_WATCH_QUEST_COMPLETE` |
| You have completed that quest. | Ihr habt diese Quest abgeschlossen. | `ERR_QUEST_ALREADY_DONE` |
| Objectives | Questziele / Ziele | `TRACKER_HEADER_OBJECTIVE`, `OBJECTIVES_TRACKER_LABEL` |
| Objective tracker | Questzielverfolgung | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` |
| Waypoint | Wegpunkt | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION` |
| Flight master | Flugmeister | `MINIMAP_TRACKING_FLIGHTMASTER` |
| Map pin | Kartenmarkierung | `MAP_PIN` |
| Map | Karte | `BRAWL_TOOLTIP_MAP` |
| World Map | Weltkarte | `WORLDMAP_BUTTON` |
| Show Map | Karte anzeigen | `SHOW_MAP` (the addon's "Show on Map" is "Auf der Karte zeigen", built from it) |
| Minimap | Minikarte | `MINIMAP_LABEL` (the minimap button is "Minikartensymbol": no Blizzard term) |
| Settings | Einstellungen | `CHAT_CONFIGURATION`, `EQUIPMENT_SET_SETTINGS` (Blizzard's `SETTINGS` reads "Optionen") |
| Level | Stufe | `LEVEL`, `TOOLTIP_UNIT_LEVEL` "Stufe %s" |
| Requires Level %d | Benötigt Stufe %d | `ITEM_MIN_LEVEL` |
| Zone | Zone | `ZONE` |
| Dungeon / Dungeons | Dungeon / Dungeons | `LFG_TYPE_DUNGEON`, `DUNGEONS` |
| Entrance | Eingang | `DUNGEON_FLOOR_WESTFALL17` "Eingang zu den Todesminen", `MAP_LEGEND_CAVE` |
| Elite | Elite | `ELITE` |
| Group | Gruppe | `GROUP`, `QUEST_SUGGESTED_GROUP_NUM_TAG` |
| Players | Spieler | `QUEST_SUGGESTED_GROUP_NUM` |
| Class | Klasse | `CLASS` |
| Race | Volk | `RACE`, `ERR_QUEST_FAILED_WRONG_RACE` |
| Alliance Only / Horde Only | Nur Allianz / Nur Horde | `ITEM_REQ_ALLIANCE`, `ITEM_REQ_HORDE` |
| Talk to | Sprecht mit / "Mit %s sprechen"; "Ansprechen" as the objective-kind label | `NPE_BINDPROMPT` "Sprecht mit dem Gastwirt…" |
| Kill / slay | Tötet / töten | `TORGHAST_DOMINANCE_BAR_TIP` "Tötet Gegner…" |
| Collect | Sammeln | `WEEKLY_REWARDS_GET_CONCESSION` |
| Use | Benutzen | `USE` |
| Item / Items | Gegenstand / Gegenstände | `HELPFRAME_ITEM_TITLE`, `ITEMS` |
| Object (game object) | Objekt | `SPELL_TARGET_TYPE7_DESC` |
| Rewards | Belohnungen | `QUEST_REWARDS` |
| You will receive: | Ihr bekommt: | `REWARD_ITEMS_ONLY` |
| You will also receive: | Ihr bekommt außerdem: | `REWARD_ITEMS` |
| You will be able to choose one of these rewards: | Auf Euch wartet eine dieser Belohnungen: | `REWARD_CHOICES` |
| You will learn: | Ihr erlernt: | `REWARD_SPELL` |
| Experience | Erfahrung | `COMBAT_XP_GAIN`, `EXPERIENCE_COLON` |
| XP | EP | `XP`, `XP_GAIN` "+%s EP" |
| Reputation | Ruf | `REPUTATION` |
| Money | Geld | `MONEY_COLON` |
| Gold / silver / copper symbols | G / S / K | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` |
| yd (distance) | m | `IN_GAME_NAVIGATION_RANGE` "%s m", `SPELL_RANGE` "%s Meter Reichweite" |
| Quest line (chain) | Questreihe | `REWARD_QUESTLINE_UNLOCK` |
| Track | Verfolgen | `TRACK_QUEST_ABBREV`, `CONTEXT_ACTION_LABEL_TRACK` |
| Ignore / Ignored | Ignorieren / Ignoriert | `IGNORE_QUEST`, `IGNORED` |
| Ignore This Slot (pattern) | Diesen Platz ignorieren | `EQUIPMENT_MANAGER_IGNORE_SLOT` → "Diese Quest ignorieren" |
| Link to Chat | Im Chat verlinken | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` |
| Chat | Chat | `CHAT` |
| Cancel | Abbrechen | `CANCEL` |
| Back | Zurück | `BACK` |
| Search | Suchen (button); "Suche" for the view title | `SEARCH` |
| Available / Unavailable | Verfügbar / Nicht verfügbar | `AVAILABLE`, `UNAVAILABLE` |
| Recommended | Empfohlen | `VIDEO_OPTIONS_RECOMMENDED` |
| On / Off | An / Aus | `LOC_OPTION_ON`, `LOC_OPTION_OFF` |
| Paused | Pausiert | `QUEUED_STATUS_SUSPENDED` |
| Disabled | Deaktiviert | `ADDON_DISABLED` |
| Mark Target | Ziel markieren | `PROMPT_APPLY_TARGET_MARKER` |
| Target marker icon | Zielmarkierung | `RAID_TARGET_ICON` "Zielmarkierungssymbole" |
| Raid leader / assistant | Schlachtzugsleiter / Assistent | `RAID_LEADER`, `RAID_ASSISTANT` |
| Shift (key) | Umschalt | `SHIFT_KEY_TEXT` "UMSCHALT", `QUEST_WATCH_TOOLTIP` "Umschalt-klickt" |
| Escape (key) | ESC | `KEY_ESCAPE` |
| Right-click | Rechtsklick | `NEWBIE_TOOLTIP_CHATOPTIONS` "Mit einem Rechtsklick…" |
| NPC | NSC | `PROF_CRAFTING_ORDER_TYPE_NPC`, `NPC_NAMES_DROPDOWN_ALL` |
| Combat | Kampf | `ERR_NOT_IN_COMBAT` "Während eines Kampfes…" |
| Type /help | Gebt … ein | `HELP_TEXT_SIMPLE` |
| Hearthstone | Ruhestein | not in GlobalStrings (an item name). From the German client's item name. No key uses it. |

## Addon terms (no Blizzard term)

| English | German | Note |
|---|---|---|
| Guide (the auto-waypoint feature) | Guide (der Guide) | Kept as the feature name. German players already say "Guide" (Leveling-Guide), and it fits the toggle button. |
| earlier quest (prerequisite) | Vorquest | The usual German player term. |
| chain | Questreihe; the chip is "Reihe %d/%d" | From Blizzard's "Questreihe". |
| route | Route | |
| Unlock Path | Freischaltungsweg | |
| leveling book (main window) | Levelbuch | |
| bookmark tab | Lesezeichen-Reiter | "Reiter" comes from `NARRATION_OBJECT_TAB`. |
| the Leveling Advisor section (0.7.0, next to the quest tracker; was the waypoint box) | Abschnitt Leveling Advisor | The addon's name stays English. "Hide this section" → "Diesen Abschnitt ausblenden". |
| the compass (0.7.0, the on-screen arrow to the guide's waypoint) | Kompass (der Kompass) | No Blizzard term. "Show the compass" → "Kompass anzeigen", "Hide the compass" → "Kompass ausblenden". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | "Fertige Quests abgeben" / "Leveling-Guide fortsetzen"; "Abgaberoute"; "Abgaberoute fortsetzen" | Was "Abgabereise" (0.7.0). Button labels: keep them short, they share one row of the book. |
| tooltips (0.8.0): one or two sentences on what a click does; "Close" | Third person for what happens ("Öffnet das Levelbuch."), the Ihr imperative for what to do ("Zieht, um …"); a checkbox's starts "Wenn aktiviert, …"; "Schließen" | `CLOSE` "Schließen". Enter is "Eingabetaste". |
| minimap button | Minikartensymbol | |
| map pins (the addon's) | Markierungen | |
| recorder | Aufzeichnungen / aufzeichnen | |
| the advisor's data | Addon-Daten | |
| Mark (giver ribbon setting) | kennzeichnen | Not "markieren", which is the raid-marker action. |
| Tram | Tiefenbahn | The Deeprun Tram's German name. |
