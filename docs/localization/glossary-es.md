# Glossary — Spanish (es: esES and esMX)

The Blizzard terms used by `LevelingAdvisor/Locales/es.lua`. One table serves both Spanish clients (`Core/Locale.lua` maps esES and esMX to the code `es`).

**Source.** Blizzard's Spanish GlobalStrings, read from the wago.tools DB2 export:
`https://wago.tools/db2/GlobalStrings/csv?locale=esES` and `?locale=esMX`, file `GlobalStrings.12.1.7.71087.csv`.
That is retail 12.1.7, build 71087. It was the nearest retail build available on 2026-11-28.
The tag column names the GlobalStrings `BaseTag`. "no Blizzard term" means GlobalStrings has no string for it. Those entries use the natural Spanish UI term.

## Conventions

- **One table for Spain and Mexico.** Where the two clients agree, the table uses that term. Where they differ, it takes the one both audiences read without friction and the row says which. The main case is Dungeon: esES "Mazmorra", esMX "Calabozo". The table uses **Mazmorra**: Mexican players know it from other games, and "calabozo" means a jail cell in Spain.
- **Register.** "tú", as both clients write it ("Recibirás:", "Haz clic derecho…"). No "vosotros" and no "usted".
- **Neutral verbs.** "Presiona" (esMX; understood in Spain) rather than "Pulsa"; "recoger", never "coger". Sentences avoid the Spain-only present perfect where they can ("Esta misión ya está completada.").
- **Gender.** A quest is "misión" (feminine). Status words agree with it: "Completada", "Ignorada", "Lista para entregar", "Aún no aceptada". The guide is "la guía": "Guía: activada".
- **Item vs. object.** Blizzard says "objeto" for both an item (`HELPFRAME_ITEM_TITLE`) and a world object (`SPELL_TARGET_TYPE7_DESC`). Where both can appear side by side (quest starts, objective kinds), a world object is "objeto del mundo" and an item is plain "objeto".
- **Plurals.** `one` for 1, `other` for everything else (0 included).
- **Typography.** Straight quotes around a search term or a command, as Blizzard writes them (`ABANDON_QUEST_CONFIRM`: ¿Abandonar "%s"?). "%" stays attached ("%d%%").

## Core terms

| English | Spanish (table) | esES | esMX | Tag (source) | Notes |
|---|---|---|---|---|---|
| Quest | Misión | Misión | Misión | `TRANSMOG_SOURCE_2`, `BATTLE_PET_SOURCE_2` | |
| Quests | Misiones | Misiones | Misiones | `QUESTS_LABEL` | |
| Quest Log | Registro de misiones | = | = | `QUEST_LOG` | "In your log" → "En tu registro" |
| Turn in | Entregar | Entregar | Entregar | `TURN_IN_QUEST`, `MAP_LEGEND_TURNIN` | esMX legend says "Para entregar" |
| Accept (pick up) | Aceptar | Aceptar | Aceptar | `ACCEPT` | "pick up a quest" → "aceptar" |
| Quest giver | Asignador de misiones | = | = | `TUTORIAL_TITLE1` | short label "Asignador: %s" |
| Waypoint | Punto de ruta | punto de ruta | punto de ruta | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION` (esES), `PLUNDERSTORM_CUSTOMIZE_BUTTON_TOOLTIP` (esMX) | set a waypoint → "fijar un punto de ruta" |
| Map Pin | Marca (de mapa) | Marca de mapa | Marcador de mapa | `MAP_PIN` | differs: the table says "marca" so "marcador" stays the raid target marker |
| Map / World Map | Mapa | Mapa | Mapa | `WORLD_MAP` | |
| Show Map | Mostrar mapa | = | = | `SHOW_MAP` | "Show on Map" (no Blizzard term) → "Mostrar en el mapa" |
| Settings | Configuración | Configuración | Configuración | `SETTINGS` | |
| Level | Nivel | Nivel | Nivel | `LEVEL`, `LEVEL_GAINED` ("Nivel %d") | |
| Requires level %d | Requiere nivel %d | Necesitas ser de nivel %d | Requiere ser nivel %d | `ITEM_MIN_LEVEL`, `ITEM_LEVEL_RANGE` ("Requiere nivel %d a %d", both) | differs: the table uses the shared `ITEM_LEVEL_RANGE` wording |
| Low-level (grey) quest | nivel bajo / gris | = | = | `TRIVIAL_QUEST_LABEL`, `QUEST_BG_LIGHT3` ("Gris") | |
| Zone | Zona | Zona | Zona | `ZONE` | |
| Dungeon | Mazmorra | Mazmorra | Calabozo | `LFG_TYPE_DUNGEON`, `DUNGEONS` | differs: see Conventions |
| Entrance | Entrada | Entrada | Entrada | `DUNGEON_FLOOR_TIRISFAL13` ("Entrada del Monasterio Escarlata") | "%s entrance" → "Entrada de %s" |
| Talk to | Habla con / Hablar con | = | = | `NPE_BINDPROMPT` ("Habla con el posadero…") | no Blizzard label; taken from the sentence |
| Kill | Matar / Mata a | = | = | `GUILD_CHALLENGE_TOOLTIP2` ("Mata a cualquier jefe…") | |
| Collect | Recoger | Recoger | Recolectar | `WEEKLY_REWARDS_GET_CONCESSION` | differs: "recoger" is read the same in both |
| Use | Usar | Usar | Usar | `USE` | |
| Objectives | Objetivos | Objetivos | Objetivos | `OBJECTIVES_LABEL`, `QUEST_OBJECTIVES` | |
| Objective Tracker | Rastreador de objetivos | = | = | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` | "quest tracker" → this |
| Track (a quest) | Seguir / Seguimiento | Seguimiento | Seguimiento | `TRACK_QUEST` | "Tracking %s" → "Siguiendo %s" |
| Rewards | Recompensas | Recompensas | Recompensas | `REWARDS`, `QUEST_REWARDS` | |
| You will receive: | Recibirás: | = | = | `REWARD_ITEMS_ONLY` | |
| You will also receive: | También recibirás: | = | = | `REWARD_ITEMS` | |
| You will be able to choose one of these rewards: | Podrás elegir una de estas recompensas: | = | = | `REWARD_CHOICES` | |
| You will learn | Aprenderás | = | = | `REWARD_SPELL` ("Aprenderás lo siguiente:") | |
| Spell | Hechizo | = | = | `QUEST_SPELL_NEEDED` ("Aprende hechizo: %s") | |
| Experience | Experiencia | Experiencia | Experiencia | `COMBAT_XP_GAIN`, `EXPERIENCE_COLON` | |
| XP | PE | PE | PE | `XP`, `BONUS_OBJECTIVE_EXPERIENCE_FORMAT` ("%s PE") | "~%s XP" → "~%s PE" |
| Reputation | Reputación | Reputación | Reputación | `REPUTATION` | "%s reputation %s" → "Reputación con %s: %s" |
| Money | Dinero | Dinero | Dinero | `MONEY_COLON` | |
| Gold / silver / copper (abbr.) | o / p / c | o / p / c | o / p / c | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd | m | m | m | `SPELL_RANGE` ("Alcance de %s m") | |
| Elite | Élite | Élite | Élite | `ELITE` | |
| Elite Quests | Misiones de élite | = | = | `TUTORIAL_TITLE41` | |
| Group | Grupo | Grupo | Grupo | `GROUP`, `PARTY` | |
| Players | Jugadores | = | = | `QUEST_SUGGESTED_GROUP_NUM` ("Jugadores sugeridos") | |
| Class | Clase | Clase | Clase | `CLASS` | |
| Race | Raza | Raza | Raza | `RACE` | |
| Faction / Alliance / Horde | Facción / Alianza / Horda | = | = | `FACTION`, `ALLIANCE`, `HORDE` | |
| Hearthstone | Piedra de hogar | Piedra de hogar | Piedra de hogar | `TUTORIAL_TITLE31` ("Piedras de hogar") | not used by the current keys |
| Item | Objeto | Objeto | Objeto | `HELPFRAME_ITEM_TITLE` | |
| Object (world object) | Objeto del mundo | objeto | objeto | `SPELL_TARGET_TYPE7_DESC` | see Conventions |
| This Item Begins a Quest | Este objeto inicia una misión | = | = | `ITEM_STARTS_QUEST` | "Starts from an item" → "Empieza con un objeto" |
| Drop (loot source) | Botín | Botín | Botín | `BATTLE_PET_SOURCE_1` | "Drops from: %s" → "Botín de: %s" |
| Completed | Completada | Completado | Completada | `ACCOUNT_COMPLETED_QUEST_NOTICE_LABEL`, `GOAL_COMPLETED` | feminine for a quest |
| Ignore / Ignored | Ignorar / Ignorada | Ignorar / Ignorado | = | `IGNORE_QUEST`, `IGNORED` | feminine for a quest |
| Cancel | Cancelar | = | = | `CANCEL` | |
| Back | Volver | Volver | Volver | `BACK` | |
| Search | Buscar | Buscar | Buscar | `SEARCH` | |
| Show All | Mostrar todos | = | = | `INTERACT_ICONS_SHOW_ALL` | |
| Link to Chat | Enlace al chat | = | = | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` | |
| Chat | Chat | Chat | Chat | `CHAT` | |
| Raid / Raid Assistant | Banda / ayudante | Banda / Ayudante de banda | = | `RAID`, `RAID_ASSISTANT` | |
| Target marker | Marcador | Marcador de objetivo | = | `RAID_TARGET_ICON` | Shift+click marking |
| SHIFT key | Mayús | Mayús | Mayús | `SHIFT_KEY` | "Shift+click" → "Mayús+clic" (as in `TRANSMOG_MOUSE_CLICK_TUTORIAL`) |
| Right-click | Clic derecho | Haz clic derecho | Clic derecho | `RIGHT_CLICK_FOR_MORE` | short esMX form fits a label |
| Minimap | Minimapa | = | = | `MINIMAP_LABEL` | |
| NPC | PNJ | PNJ | PNJ | `SHOW_NPC_NAMES` | |
| Usage | Uso | Uso | Uso | `ERROR_SLASH_COMMENTATOROVERRIDE` | |
| Escape key | Escape | Escape | Escape | `KEY_ESCAPE` | |
| Flight | Vuelo | = | = | `MINIMAP_TRACKING_FLIGHTMASTER` ("Maestro de vuelo") | "flight to %s" → "vuelo a %s" |
| Tram | Tranvía | = | = | `DUNGEON_FLOOR_DEEPRUNTRAM1` ("Tranvía Subterráneo") | |
| Boat, zeppelin, portal | barco, zepelín, portal | | | no Blizzard term | natural Spanish |
| Quest chain | Cadena (de misiones) | | | no Blizzard term (`QUEST_CLASSIFICATION_QUESTLINE` is "Trama"/"Historia", a different idea) | "Chain %d/%d" → "Cadena %d/%d" |
| Leveling | Subida de nivel | Subida de nivel | Subir de nivel | `CLUB_FINDER_FOCUS_SOCIAL_LEVELING` | "leveling book" → "libro de subida de nivel" |
| the Leveling Advisor section (0.7.0, next to the quest tracker) | sección Leveling Advisor | = | = | no Blizzard term | The addon's name stays English. |
| the compass (0.7.0, the on-screen arrow to the guide's waypoint) | brújula (la brújula) | = | = | no Blizzard term | "Show the compass" → "Mostrar la brújula". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | "Entregar misiones completadas" / "Volver a subir de nivel"; "Ruta de entregas"; "Seguir la ruta de entregas" | = | = | no Blizzard term | Button labels: keep them short, they share one row of the book. |
| tooltips (0.8.0): one or two sentences on what a click does; "Close" | Third person for what happens ("Abre el libro de subida de nivel."), the tú imperative for what to do ("Arrastra para …"); a checkbox's starts "Si está marcada, …"; "Cerrar" | = | = | `CLOSE` | Enter is "Intro". |
| the advisor (the addon) | el asesor | | | no Blizzard term | "advisor's data" → "datos del asesor" |
