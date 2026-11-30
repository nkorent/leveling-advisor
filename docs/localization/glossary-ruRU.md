# Glossary — Russian (ruRU)

The Blizzard terms used by `LevelingAdvisor/Locales/ruRU.lua`.

**Source.** Blizzard's Russian GlobalStrings, read from the wago.tools DB2 export:
`https://wago.tools/db2/GlobalStrings/csv?locale=ruRU`, file `GlobalStrings.12.1.7.71087.csv`.
That is retail 12.1.7, build 71087. It was the nearest retail build available on 2026-11-28.
The tag column names the GlobalStrings `BaseTag`. "no Blizzard term" means GlobalStrings has no string for it. Those entries use the natural Russian UI term, and the notes say where it comes from.

## Conventions

- **Register.** The polite "вы", as Blizzard writes it: "Вы получите:", "Щелкните, чтобы…".
- **No "ё".** Blizzard's Russian client writes "е", as in "Черный список" and "еще". This table does the same.
- **Quotes.** Quest and zone titles inside a sentence go in «…». That keeps them in the nominative case: "Начните с задания «%s».", "Задание для подземелья «%s»". Blizzard uses straight quotes in the same position (`ERR_QUEST_FORCE_REMOVED_S`: Задание "%1$s"…). The guillemets need no escaping in Lua strings.
- **Names in slots.** NPC, item, zone and quest names arrive in the nominative case and cannot be declined. A slot is therefore placed after a colon or a dash, or after a generic noun in apposition: "Поговорите с: %s", "Убейте: %s", "Сдать: %s", "Альтернатива — корабль: %s". A sentence can also be built so the name is its subject: "Задание выполнено, его принимает %s."
- **Plurals.** Every plural key has three forms: `one` for 1, 21, 31…, `few` for 2–4, 22–24…, and `many` for 0, 5–20, 25…. Blizzard uses the same three forms in its `|4one:few:many;` escapes, for example `QUEST_SUGGESTED_GROUP_NUM` "игрок:игрока:игроков". After "из" (out of), the noun is genitive: the one form is "из %d задания" and the other two are "из %d заданий".
- **Ordinal levels.** Blizzard writes "%d-й уровень" (`UNIT_LEVEL_TEMPLATE`, `ITEM_MIN_LEVEL`). After "с" (from), the form is "с %d-го уровня". Where the number can stand bare, this table writes "на уровне %d".

## Core terms

| English | Russian | Tag (source) | Notes |
|---|---|---|---|
| Quest | Задание | `BATTLE_PET_SOURCE_2`, `LOOT_JOURNAL_LEGENDARIES_SOURCE_QUEST` | |
| Quests | Задания | `QUESTS_LABEL`, `TRACKER_HEADER_QUESTS` | |
| Quest Log | Журнал заданий | `QUEST_LOG`, `QUESTLOG_BUTTON` | "In your log" → "В журнале" |
| Quest line / chain | цепочка заданий | `REWARD_QUESTLINE_REWARD`, `SPELL_FAILED_CUSTOM_ERROR_517` | short form: "цепочка" |
| Prerequisite (earlier) quests | предыдущие задания | `ERR_QUEST_PUSH_PREREQUISITE_S` | |
| Turn in | Сдать задание | `TURN_IN_QUEST` | |
| Ready for turn-in | Можно сдать | `QUEST_WATCH_QUEST_READY`, `QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN` | |
| Ready to Turn In (heading) | Готово к сдаче | `MAP_LEGEND_TURNIN` | |
| Waypoint | точка маршрута | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION`, `PLUNDERSTORM_CUSTOMIZE_BUTTON_TOOLTIP` ("Поставить точку маршрута…") | "set a waypoint" → "поставить точку маршрута". `MAP_LEGEND_FLIGHTPOINT` also reads "Точка маршрута". `MAP_PIN` (the user pin's own name) is "Точка на карте". |
| Map | Карта | `WORLD_MAP` | |
| World Map | Карта мира | `WORLDMAP_BUTTON` | |
| Minimap | Мини-карта | `MINIMAP_LABEL` | "minimap button" → "кнопка у мини-карты" |
| Settings | Параметры | `SETTINGS`, `SETTINGS_TITLE`, `OPTIONS` | `GAMEOPTIONS_MENU` reads "Настройки". This table uses "Параметры", the title of the window that the addon's settings open in. |
| Level | Уровень | `LEVEL` | |
| Level %d | %d-й уровень | `UNIT_LEVEL_TEMPLATE` | |
| Requires Level %d | Требуется %d-й уровень | `ITEM_MIN_LEVEL` | |
| Level Range | Уровни | `LEVEL_RANGE` | "Level %s" for a range → "Уровни %s" |
| Requires | Требуется | `REQUIRES_LABEL` | |
| Zone | Игровая зона / Зона | `ZONE` / `COMMUNITIES_ROSTER_COLUMN_TITLE_ZONE` | the short "Зона" fits the UI |
| Dungeon | Подземелье | `LFG_TYPE_DUNGEON`, `TRACKER_HEADER_DUNGEON` | |
| Dungeons | Подземелья | `DUNGEONS` | |
| Entrance | Вход | `MAP_LEGEND_CAVE` ("Вход в пещеру"), `SHOW_INSTANCE_ENTRANCES_ON_MAP_TEXT` ("Входы в подземелья") | |
| Talk to | Поговорить / Поговорите с: %s | no Blizzard term | Blizzard's tutorials write "поговорите с …" in running text (`TUTORIAL25`). The colon keeps the name nominative. |
| Kill | Убить / Убейте: %s | no Blizzard term | `COMBATLOG_HIGHLIGHT_KILL` is "Убийство". `QUEST_MONSTERS_KILLED` writes "%1$s – убито". |
| Collect | Соберите: %s | no Blizzard term | |
| Use | Использовать | `USE` | |
| Reward | Награда | `REWARD` | |
| Rewards | Награды | `QUEST_REWARDS`, `REWARDS` | |
| You will receive: | Вы получите: | `REWARD_ITEMS_ONLY` | |
| You will also receive: | Вы также получите: | `REWARD_ITEMS` | |
| You will be able to choose one of these rewards: | Вы сможете выбрать одну из наград: | `REWARD_CHOICES` | |
| You will learn: | Вы узнаете: | `REWARD_SPELL` | |
| Experience / XP | Опыт | `XP`, `COMBAT_XP_GAIN` | "~%s XP" → "~%s опыта" |
| Experience: | Опыт: | `EXPERIENCE_COLON` | |
| Reputation | Репутация | `REPUTATION` | |
| Money: | Деньги: | `MONEY_COLON` | |
| g / s / c (coins) | з / с / м | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd | м | `SPELL_RANGE` ("%s м"), `IN_GAME_NAVIGATION_RANGE` | Blizzard writes yards as "м". |
| Elite | элита | `ELITE` | The quest chip reads "Элитное", agreeing with "задание". |
| Elite Quests | Элитные задания | `TUTORIAL_TITLE41` | |
| Group | Группа | `GROUP` | |
| Quest (Group) | Задание (групповое) | `LFG_TYPE_QUEST` | "elite and group quests" → "элитные и групповые задания" |
| 5 Player | 5 игроков | `DUNGEON_DIFFICULTY_5PLAYER`, `QUEST_SUGGESTED_GROUP_NUM` | |
| Class | Класс | `CLASS` | |
| Race | Раса | `RACE` | |
| Faction | Фракция | `FACTION` | |
| Alliance / Horde | Альянс / Орда | `ALLIANCE`, `HORDE` | |
| Not available to your race. | Это задание недоступно для вашей расы. | `ERR_QUEST_FAILED_WRONG_RACE` | "Недоступно для …" pattern |
| You have completed that quest. | Вы выполнили это задание. | `ERR_QUEST_ALREADY_DONE` | |
| Hearthstone | Камень возвращения | `TUTORIAL_TITLE31` ("Камни возвращения"), `TUTORIAL31` | no key uses it today |
| Show on Map | Показать на карте | no Blizzard term | `SHOW_MAP` is "Показать карту". |
| Track | Отслеживать | `TRACK_QUEST`, `TRACK_QUEST_ABBREV` | "you are tracking a quest" → "вы отслеживаете задание" |
| Objectives | Задачи | `OBJECTIVES_LABEL`, `OBJECTIVES_TRACKER_LABEL` | the objective tracker |
| Objective | Цель | `TOAST_OBJECTIVE_COMPLETE` ("Цель достигнута!"), `QUEST_OBJECTIVES` ("Цели задания") | |
| Quest giver | Персонаж, дающий задание | `TUTORIAL_TITLE1` ("Персонажи, дающие задания") | Short labels use "Выдает задание(: %s)". |
| Recommended | Рекомендуется | `RECOMMENDED` | the adjective is "рекомендуемый" |
| Available | Доступно | `AVAILABLE` | |
| Completed | Выполнено | `GOAL_COMPLETED`, `COMPLETE` | |
| Done | Готово | `DONE` | |
| Ignore (quest) | Игнорировать | `IGNORE_QUEST` | |
| Ignored | Игнорируются | `IGNORED` | used in the singular for one quest: "Игнорируется" |
| Item | Предмет | `HELPFRAME_ITEM_TITLE`, `ENCOUNTER_JOURNAL_ITEM` | |
| Required items: | Требующиеся предметы: | `TURN_IN_ITEMS` | |
| Search | Поиск | `SEARCH` | |
| Cancel | Отмена | `CANCEL` | |
| Back | Назад | `BACK` | |
| Unknown | Неизвестно | `UNKNOWN` | |
| In combat | В бою | `HUD_EDIT_MODE_SETTING_ACTION_BAR_VISIBLE_SETTING_IN_COMBAT` | |
| Raid / Raid Leader | Рейд / Лидер рейда | `RAID`, `RAID_LEADER` | |
| Raid Assistant | Помощник лидера рейда | `RAID_ASSISTANT` | short form: "помощник" |
| Target marker | Метка цели | `RAID_TARGET_ICON`, `BINDING_HEADER_RAID_TARGET` ("Метки") | |
| Right-click: … | ПКМ: … | `RIGHT_CLICK_FOR_MORE` ("ПКМ: подробное описание") | "Click:" → "ЛКМ:" (`NEWBIE_TOOLTIP_CHATOPTIONS` uses ПКМ/ЛКМ) |
| Shift + click | Shift+ЛКМ | `ITEM_ARTIFACT_VIEWABLE` ("Shift+ПКМ") | |
| Click to … | Щелкните, чтобы … | `CLICK_TO_LEARN`, `MINIMAP_TRACKING_TOOLTIP_NONE` | |
| Key Bindings | Назначение клавиш | `KEY_BINDINGS` | Blizzard's binding names drop "Toggle" (`BINDING_NAME_TOGGLEMINIMAP` "Мини-карта"). |
| Deeprun Tram | Подземный поезд | `DUNGEON_FLOOR_DEEPRUNTRAM1` | tram → "поезд" |
| Flight Master | Распорядитель полетов | `MINIMAP_TRACKING_FLIGHTMASTER` | flight → "перелет" |
| Zeppelin | дирижабль | no Blizzard term in GlobalStrings | the client's transport name, from knowledge of the Russian client |
| Boat / Portal | корабль / портал | no Blizzard term for the transport; the words appear in `GARRISON_SHIPYARD_*` and `UNITNAME_SUMMON_TITLE53` | |

## Addon terms (no Blizzard term)

| English | Russian | Notes |
|---|---|---|
| Guide (auto-waypoint feature) | Гид | Blizzard's `GUIDE` is "Лидер", the dungeon-finder role, so it does not fit. "Guide: On/Paused/Off" → "Гид: вкл./пауза/выкл." |
| advisor | советник | "not in the advisor's data" → "нет в данных советника". The addon's name "Leveling Advisor" stays in English. |
| leveling book / advisor book | книга советника | |
| route | маршрут | "Your route · step %d of %d" → "Ваш маршрут · шаг %d из %d" |
| step | шаг | |
| chain | цепочка | from Blizzard's "цепочка заданий" |
| unlock path | путь к заданию | |
| map pins (the addon's markers on the map) | значки на карте | Not "метки": that word is the raid target marker. Not "точки": that word is the waypoint. |
| the Leveling Advisor section (0.7.0, next to the quest tracker; was the waypoint box) | раздел Leveling Advisor | The addon's name stays English. |
| the compass (0.7.0, the on-screen arrow to the guide's waypoint) | компас | No Blizzard term. "Show the compass" → "Показывать компас" (the settings' form). |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | "Сдать выполненные задания" / "Вернуться к прокачке"; "Сдача заданий"; "Продолжить сдачу заданий" | Leveling is "прокачка". Button labels: keep them short, they share one row of the book. |
| tooltips (0.8.0): one or two sentences on what a click does; "Close" | Third person for what happens ("Открывает книгу советника."), the вы imperative for what to do ("Перетащите, чтобы …"); a checkbox's starts "Если включено, …"; "Закрыть" | `CLOSE` "Закрыть". Clicks are ЛКМ / ПКМ / Shift+ЛКМ, as in the keys' labels. |
| quest tracker | список задач | Blizzard calls the tracker "Задачи". |
| bookmark tab | закладка | |
| breadcrumb (not needed) | Не нужно | |
| ruled out | исключено | |
| catch up | наверстайте | |
| recorder | записи / записывать данные | |
