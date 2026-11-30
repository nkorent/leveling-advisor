# Glossary — Brazilian Portuguese (ptBR)

The Blizzard terms used by `LevelingAdvisor/Locales/ptBR.lua`.

**Source.** Blizzard's Brazilian Portuguese GlobalStrings, read from the wago.tools DB2 export:
`https://wago.tools/db2/GlobalStrings/csv?locale=ptBR`, file `GlobalStrings.12.1.7.71087.csv`.
That is retail 12.1.7, build 71087. It was the nearest retail build available on 2026-11-28.
The tag column names the GlobalStrings `BaseTag`. "no Blizzard term" means GlobalStrings has no string for it. Those entries use the natural Brazilian UI term.

## Conventions

- **Register.** "você", with imperatives in the "você" form, as Blizzard writes them ("Você receberá:", "Clique com o botão direito…"): "Digite", "Clique", "Escolha", "Aceite".
- **Gender.** A quest is "missão" (feminine). Status words agree with it: "Concluída", "Ignorada", "Pronta para entregar", "Ainda não aceita". The guide is "o guia" (masculine): "Guia: ativado".
- **XP.** Blizzard writes "%s de EXP" (`BONUS_OBJECTIVE_EXPERIENCE_FORMAT`); the table does the same: "~%s de EXP".
- **Map pins and markers.** Blizzard calls a map pin "Marcador de mapa" and a raid target icon "Marcador de Alvo". The table says "marcador" for both; the context tells them apart ("marcadores do mapa", "Marcador para Shift+clique").
- **Plurals.** `one` for 0 and 1, `other` for 2 and up (the rule in `Core/Locale.lua`, as in CLDR for pt).
- **Typography.** Straight quotes around a search term or a command (`ABANDON_QUEST_CONFIRM`: Deseja abandonar "%s"?). "%" stays attached ("%d%%").

## Core terms

| English | Brazilian Portuguese | Tag (source) | Notes |
|---|---|---|---|
| Quest | Missão | `TRANSMOG_SOURCE_2`, `BATTLE_PET_SOURCE_2` | |
| Quests | Missões | `QUESTS_LABEL` | |
| Quest Log | Registro de Missões | `QUEST_LOG` | "In your log" → "No seu registro" |
| Turn in | Entregar | `TURN_IN_QUEST`, `MAP_LEGEND_TURNIN` | |
| Accept (pick up) | Aceitar | `ACCEPT` | "pick up a quest" → "aceitar" |
| Quest giver | Recrutador (de missões) | `TUTORIAL_TITLE1` ("Recrutadores de missões") | short label "Recrutador: %s" |
| Waypoint | Ponto de rota | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION`, `PLUNDERSTORM_CUSTOMIZE_BUTTON_TOOLTIP` | set a waypoint → "definir um ponto de rota" |
| Map Pin | Marcador de mapa | `MAP_PIN` | |
| Map / World Map | Mapa | `WORLD_MAP` | |
| Show Map | Exibir mapa | `SHOW_MAP` | "Show on Map" (no Blizzard term) → "Mostrar no mapa" |
| Settings | Configurações | `SETTINGS` | |
| Level | Nível | `LEVEL`, `LEVEL_GAINED` ("Nível %d") | |
| Requires level %d | Requer o nível %d | `ITEM_MIN_LEVEL`, `SPELL_FAILED_EXPERT_RIDING_REQUIREMENT` | |
| Low-level (grey) quest | nível baixo / cinza | `TRIVIAL_QUEST_LABEL`, `QUEST_BG_LIGHT3` ("Cinza") | |
| Zone | Zona | `ZONE` | |
| Dungeon | Masmorra | `LFG_TYPE_DUNGEON`, `DUNGEONS` | |
| Entrance | Entrada | `DUNGEON_FLOOR_TIRISFAL13` ("Entrada do Monastério Escarlate") | "%s entrance" → "Entrada de %s" |
| Talk to | Fale com / Falar com | `NPE_BINDPROMPT` ("Fale com o Estalajadeiro…") | no Blizzard label; taken from the sentence |
| Kill | Matar / Mate | `GUILD_CHALLENGE_TOOLTIP2` ("Matar qualquer chefe…") | |
| Collect | Coletar | `WEEKLY_REWARDS_GET_CONCESSION` | |
| Use | Usar | `USE` | |
| Objectives | Objetivos | `OBJECTIVES_LABEL`, `QUEST_OBJECTIVES` | |
| Objective Tracker | Rastreador de objetivos | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` ("Rastreador de Objetivo") | "quest tracker" → this |
| Track (a quest) | Rastrear | `TRACKING` ("Rastreando"), `MINIMAP_TRACKING_QUEST_POIS` ("Rastrear…") | `TRACK_QUEST` is "Listar Missão" (a button label); the sentence uses "rastrear" |
| Rewards | Recompensas | `REWARDS`, `QUEST_REWARDS` | |
| You will receive: | Você receberá: | `REWARD_ITEMS_ONLY` | |
| You will also receive: | Também receberá: | `REWARD_ITEMS` | |
| You will be able to choose one of these rewards: | Você poderá escolher uma dentre estas recompensas: | `REWARD_CHOICES` | |
| You will learn | Você aprenderá | `REWARD_SPELL` ("Você aprenderá o seguinte:") | |
| Spell | Feitiço | `QUEST_SPELL_NEEDED` ("Aprender feitiço: %s") | |
| Experience | Experiência | `COMBAT_XP_GAIN`, `EXPERIENCE_COLON` | |
| XP | EXP ("de EXP") | `XP`, `BONUS_OBJECTIVE_EXPERIENCE_FORMAT` ("%s de EXP") | |
| Reputation | Reputação | `REPUTATION` | "%s reputation %s" → "Reputação com %s: %s" |
| Money | Dinheiro | `MONEY_COLON` | |
| Gold / silver / copper (abbr.) | o / p / c | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd | m | `SPELL_RANGE` ("Alcance de %s m") | |
| Elite | Elite | `ELITE` | |
| Elite Quests | Missões elite | `TUTORIAL_TITLE41` | |
| Group | Grupo | `GROUP`, `PARTY` | |
| Players | Jogadores | `QUEST_SUGGESTED_GROUP_NUM` ("Jogadores sugeridos") | |
| Class | Classe | `CLASS` | |
| Race | Raça | `RACE` | |
| Faction / Alliance / Horde | Facção / Aliança / Horda | `FACTION`, `ALLIANCE`, `HORDE` | |
| Hearthstone | Pedra de regresso | `TUTORIAL_TITLE31` ("Pedras de regresso") | not used by the current keys |
| Item | Item | `HELPFRAME_ITEM_TITLE` | |
| Object (world object) | Objeto | `SPELL_TARGET_TYPE7_DESC` | |
| This Item Begins a Quest | Este item inicia uma missão | `ITEM_STARTS_QUEST` | "Starts from an item" → "Começa com um item" |
| Drop (loot source) | Saque | `BATTLE_PET_SOURCE_1` | "Drops from: %s" → "Saque de: %s" |
| Completed | Concluída | `ACCOUNT_COMPLETED_QUEST_NOTICE_LABEL` | |
| Ignore / Ignored | Ignorar / Ignorada | `IGNORE_QUEST`, `IGNORED` ("Ignorado") | feminine for a quest |
| Cancel | Cancelar | `CANCEL` | |
| Back | Voltar | `BACK` | |
| Search | Busca / Buscar | `AUCTION_HOUSE_SEARCH_BUTTON` ("Busca"); `SEARCH` is "Procurar" | heading "Busca", placeholder "Buscar missões" |
| Show All | Mostrar tudo | `INTERACT_ICONS_SHOW_ALL` | |
| Link to Chat | Link no bate-papo | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` | |
| Chat | Bate-papo | `CHAT` | |
| Raid / Raid Assistant | Raide / assistente | `RAID`, `RAID_ASSISTANT` ("Assistente do raide") | |
| Target marker | Marcador | `RAID_TARGET_ICON` ("Ícone Marcador de Alvo") | Shift+click marking |
| SHIFT key | Shift | `SHIFT_KEY_TEXT` ("SHIFT") | "Shift+click" → "Shift+clique" |
| Right-click | Clique direito | `RIGHT_CLICK_FOR_MORE` ("Clique com o botão direito…") | shortened to fit a label |
| Minimap | Minimapa | `MINIMAP_LABEL` | |
| NPC | PNJ | `SHOW_NPC_NAMES` ("Nomes de PNJs") | |
| Usage | Uso | `ERROR_SLASH_COMMENTATOROVERRIDE` | |
| Escape key | Esc | `KEY_ESCAPE` | |
| Flight | Voo | `MINIMAP_TRACKING_FLIGHTMASTER` ("Mestre de voo") | "flight to %s" → "voo para %s" |
| Tram | Metrô | `DUNGEON_FLOOR_DEEPRUNTRAM1` ("Metrô Correfundo") | |
| Boat, zeppelin, portal | barco, zepelim, portal | no Blizzard term | natural Portuguese |
| Quest chain | Cadeia (de missões) | no Blizzard term (`QUEST_CLASSIFICATION_QUESTLINE` is "História", a different idea) | "Chain %d/%d" → "Cadeia %d/%d" |
| Leveling | Ganho / subida de nível | `CLUB_FINDER_FOCUS_SOCIAL_LEVELING` ("Social e ganho de nível") | "leveling book" → "livro de subida de nível" |
| the Leveling Advisor section (0.7.0, next to the quest tracker) | seção Leveling Advisor | no Blizzard term | The addon's name stays English. |
| the compass (0.7.0, the on-screen arrow to the guide's waypoint) | bússola (a bússola) | no Blizzard term | "Show the compass" → "Mostrar a bússola". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | "Entregar missões concluídas" / "Voltar a subir de nível"; "Rota de entregas"; "Seguir a rota de entregas" | no Blizzard term | Button labels: keep them short, they share one row of the book. |
| tooltips (0.8.0): one or two sentences on what a click does; "Close" | Third person for what happens ("Abre o livro de subida de nível."), the imperative for what to do ("Arraste para …"); a checkbox's starts "Quando marcada, …"; "Fechar" | `CLOSE` | Enter is "Enter". |
| the advisor (the addon) | o addon | no Blizzard term | "advisor's data" → "dados do addon" |
