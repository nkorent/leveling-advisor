# Glossary — French (frFR)

Terms used in `LevelingAdvisor/Locales/frFR.lua`.

**Source.** Blizzard's GlobalStrings table for frFR (with enUS beside it), downloaded from
`https://wago.tools/db2/GlobalStrings/csv?locale=frFR`. That is retail build 12.1.7.71087, the
nearest retail build to Forever 1.60.1, which runs on the retail engine. The "Tag" column gives
the GlobalStrings key. "No Blizzard term" means the table has no entry for the term, so the
natural French UI word is used instead.

**Form of address.** The French client says "vous", and instructions use the "vous" imperative:
`HELP_TEXT_SIMPLE` "Tapez '/aide'…", `NPE_BINDPROMPT` "Parlez à l'aubergiste…". The addon
follows that.

**Typography.** Blizzard's frFR strings put a no-break space (U+00A0) before `:` `?` `!` and
inside `« »`, as in `EXPERIENCE_COLON` "Expérience :" and `QUEST_TOOLTIP_REQUIREMENTS`. The
French table does the same. Those spaces look like plain spaces in an editor, so keep them
when you edit a string.

**Gender.** "Quête" is feminine. Short quest statuses agree with it: "Terminée", "Ignorée",
"Exclue", "Trop élevée", "Grise", "Pas encore acceptée".

## Core terms

| English | French | Source (tag) |
|---|---|---|
| Quest / Quests | Quête / Quêtes | `QUESTS_LABEL`, `TRANSMOG_SOURCE_2` |
| Quest log | Journal des quêtes | `QUEST_LOG` |
| Quest giver | Donneur de quête | `TUTORIAL_TITLE43`, `NPEV2_QUEST_COMPLETE_HELP` |
| Turn in | Rendre la quête | `TURN_IN_QUEST`, `MAP_LEGEND_TURNIN` |
| Ready for turn-in | À rendre | `QUEST_WATCH_QUEST_READY` (long form: "Prête à être rendue", `QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN`) |
| Accept / pick up | Accepter | `ACCEPT` |
| Quest completed | Quête terminée | `QUEST_WATCH_QUEST_COMPLETE` |
| Objectives | Objectifs | `OBJECTIVES_TRACKER_LABEL`, `TRACKER_HEADER_OBJECTIVE` |
| Objective tracker | Suivi des objectifs | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` |
| Waypoint | Point de passage | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION` |
| Flight master | Maître de vol | `MINIMAP_TRACKING_FLIGHTMASTER` |
| Map pin | Repère cartographique | `MAP_PIN` |
| Map | Carte | `WORLD_MAP`, `BRAWL_TOOLTIP_MAP` |
| World Map | Carte du monde | `WORLDMAP_BUTTON` |
| Show on map | Afficher sur la carte | `MAJOR_FACTION_BUTTON_TOOLTIP_OPEN_MAP`, `SHOW_MAP` "Afficher la carte" |
| Minimap | Minicarte | `MINIMAP_LABEL` (the minimap button is "Bouton de la minicarte": no Blizzard term) |
| Settings | Réglages | `SETTINGS`, `CHAT_CONFIGURATION` (the game menu's "Options" is `GAMEMENU_OPTIONS`) |
| Level | Niveau | `LEVEL`, `TOOLTIP_UNIT_LEVEL` "Niveau %s" |
| Requires Level %d | Niveau %d requis | `ITEM_MIN_LEVEL` |
| Zone | Zone | `ZONE` |
| Dungeon / Dungeons | Donjon / Donjons | `LFG_TYPE_DUNGEON`, `DUNGEONS` |
| Entrance | Entrée | `DUNGEON_FLOOR_WESTFALL17` "Entrée des Mortemines", `MAP_LEGEND_CAVE` |
| Elite | Élite | `ELITE` |
| Group | Groupe | `GROUP`, `QUEST_SUGGESTED_GROUP_NUM_TAG` |
| Players | Joueurs | `QUEST_SUGGESTED_GROUP_NUM` |
| Class | Classe | `CLASS` |
| Race | Race | `RACE`, `ERR_QUEST_FAILED_WRONG_RACE` |
| Alliance Only / Horde Only | Alliance uniquement / Horde uniquement | `ITEM_REQ_ALLIANCE`, `ITEM_REQ_HORDE` |
| Talk to | Parlez à / Parler | `NPE_BINDPROMPT` "Parlez à l'aubergiste…" |
| Kill | Tuez / Tuer | `TORGHAST_DOMINANCE_BAR_TIP` "Tuez des ennemis…", `TUTORIAL55` |
| Collect | Collecter / Récupérez | `WEEKLY_REWARDS_GET_CONCESSION` "Collecter". Objective lines say "Récupérez", a common quest-text verb. |
| Use | Utiliser | `USE` |
| Item / Items | Objet / Objets | `HELPFRAME_ITEM_TITLE`, `ITEMS` |
| Object (game object) | objet, written "objet du décor" | `SPELL_TARGET_TYPE7_DESC` "objet". Blizzard uses the same word for items, and the addon lists both kinds side by side, so game objects get "du décor". |
| Rewards | Récompenses | `QUEST_REWARDS` |
| You will receive: | Vous recevrez : | `REWARD_ITEMS_ONLY` |
| You will also receive: | Ainsi que : | `REWARD_ITEMS` |
| You will be able to choose one of these rewards: | Vous pourrez choisir une de ces récompenses : | `REWARD_CHOICES` |
| You will learn: | Vous apprendrez : | `REWARD_SPELL` |
| Experience | Expérience | `COMBAT_XP_GAIN`, `EXPERIENCE_COLON` |
| XP | EXP | `XP`, `XP_GAIN` "+%s EXP" |
| Reputation | Réputation | `REPUTATION` |
| Money | Argent | `MONEY_COLON` |
| Gold / silver / copper symbols | o / a / c | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` |
| yd (distance) | m | `IN_GAME_NAVIGATION_RANGE` "mètres", `SPELL_RANGE` "%s m de portée" |
| Quest line (chain) | Suite de quêtes | `REWARD_QUESTLINE_UNLOCK`, `QUEST_CLASSIFICATION_QUESTLINE` |
| Track | Suivre / Suivi | `CONTEXT_ACTION_LABEL_TRACK`, `TRACK_QUEST_ABBREV` |
| Ignore / Ignored | Ignorer / Ignoré(e) | `IGNORE_QUEST`, `IGNORED` |
| Ignore This Slot (pattern) | Ignorer cet emplacement | `EQUIPMENT_MANAGER_IGNORE_SLOT` → "Ignorer cette quête" |
| Link to Chat | Poster le lien | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` |
| Chat | Discussion | `CHAT`, `CHAT_LABEL` |
| Cancel | Annuler | `CANCEL` |
| Back | Retour | `BACK` |
| Search | Recherche | `SEARCH` |
| Available / Unavailable | Disponible / Indisponible | `AVAILABLE`, `UNAVAILABLE` |
| Recommended | Recommandé(e) | `VIDEO_OPTIONS_RECOMMENDED` |
| On / Off | Activé / Désactivé | `LOC_OPTION_ON`, `LOC_OPTION_OFF` |
| Paused | En pause | `QUEUED_STATUS_SUSPENDED` |
| Mark Target | Marquer la cible | `PROMPT_APPLY_TARGET_MARKER` |
| Target marker | Marqueur de cible | `RAID_TARGET_ICON` |
| Raid leader / assistant | Chef de raid / Assistant | `RAID_LEADER`, `RAID_ASSISTANT` |
| Shift (key) | Maj | `SHIFT_KEY_TEXT` "MAJ", `SHIFT_KEY` "Touche MAJ" |
| Escape (key) | Échap | `KEY_ESCAPE` "Echap./Esc." |
| Right-click | Clic droit | `NEWBIE_TOOLTIP_CHATOPTIONS`, `TUTORIAL1_ORC` "clic droit" |
| NPC | PNJ | `PROF_CRAFTING_ORDER_TYPE_NPC`, `NPC_NAMES_DROPDOWN_ALL` |
| Combat | Combat | `ERR_NOT_IN_COMBAT` |
| Type /help | Tapez … | `HELP_TEXT_SIMPLE` |
| Hearthstone | Pierre de foyer | not in GlobalStrings (an item name). From the French client's item name. No key uses it. |

## Addon terms (no Blizzard term)

| English | French | Note |
|---|---|---|
| Guide (the auto-waypoint feature) | Guide (le guide) | |
| earlier quest (prerequisite) | Quête préalable | |
| chain | Suite de quêtes; the chip is "Suite %d/%d" | From Blizzard's "suite de quêtes". |
| route | Itinéraire | |
| turn-in NPC | Destinataire ("Donneur de quête et destinataire"); "Turn in: %s" is "Rendre à %s" | Not "Retour", which is Blizzard's *Back* (`BACK`). |
| Unlock Path | Chemin de déblocage | |
| leveling book (main window) | Livre de progression | |
| bookmark tab | Onglet marque-page | "Onglet" comes from `NARRATION_OBJECT_TAB`. |
| the Leveling Advisor section (0.7.0, next to the quest tracker; was the waypoint box) | section Leveling Advisor | The addon's name stays English. |
| the compass (0.7.0, the on-screen arrow to the guide's waypoint) | boussole (la boussole) | No Blizzard term. "Show the compass" → "Afficher la boussole". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | "Rendre les quêtes terminées" / "Reprendre la progression"; "Tournée de remise"; "Reprendre la tournée" | Leveling is "progression", as in "Livre de progression". Button labels: keep them short, they share one row of the book. |
| tooltips (0.8.0): one or two sentences on what a click does; "Close" | Third person for what happens ("Ouvre le livre de progression."), the vous imperative for what to do ("Faites glisser pour …"); a checkbox's starts "Si l'option est cochée, …"; "Fermer" | `CLOSE` "Fermer". Enter is "Entrée". |
| minimap button | Bouton de la minicarte | |
| map pins (the addon's) | Repères | From Blizzard's "repère cartographique". |
| recorder | Enregistrements / enregistrer | |
| the advisor's data | Données de l'addon | |
| Mark (giver ribbon setting) | Signaler | Not "marquer", which is the raid-marker action. |
