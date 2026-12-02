# Glossary: Korean (koKR)

Terms used by `LevelingAdvisor/Locales/koKR.lua`.

**Source.** Blizzard's Korean client strings, read from wago.tools on 2026-11-28:
- `GlobalStrings` CSV (`https://wago.tools/db2/GlobalStrings/csv?locale=koKR`), current retail build (12.1.7.71087 on the site). The WoW Forever build 1.60.1 is not on wago.tools.
- `QuestInfo` DB2 CSV, for quest tags.

The "Source" column names the GlobalStrings tag (or `QuestInfo:<id>`). "no Blizzard term" means the client has no string for it, and the natural UI term is used.

## Core terms

| English | Korean | Source | Notes |
|---|---|---|---|
| Quest | 퀘스트 | `QUESTS_LABEL`, `BATTLE_PET_SOURCE_2` | |
| Quests | 퀘스트 | `TRACKER_HEADER_QUESTS` | Korean has no plural; counts are "퀘스트 %d개" |
| Quest log | 퀘스트 목록 | `QUEST_LOG` | |
| Turn in | 제출 | `TURN_IN_QUEST` | the action: "%s에게 제출" |
| Ready to turn in | 완료 가능 | `QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN` | a status |
| Pick up (a quest) | 수락 | `ACCEPT` | |
| Waypoint | 이동 지점 | `OPTION_TOOLTIP_SHOW_IN_GAME_NAVIGATION` ("tracked quest or waypoint" = "추적 중인 퀘스트나 이동 지점") | |
| Map pin (Blizzard's) | 지도 핀 | `MAP_PIN` | the pin our waypoint places; not used for the addon's icons |
| The addon's map pins / markers | 지도 아이콘 / 아이콘 | no Blizzard term | kept apart from 지도 핀 |
| Map | 지도 | `WORLD_MAP` | |
| World Map | 세계 지도 | `WORLDMAP_BUTTON` | |
| Minimap | 미니맵 | `MINIMAP_LABEL` | |
| Settings | 설정 | `SETTINGS` | |
| Level | 레벨 | `LEVEL` | "Level %d" = "%d 레벨" (`UNIT_LEVEL_TEMPLATE`) |
| Zone | 지역 | `ZONE` | |
| Dungeon | 던전 | `LFG_TYPE_DUNGEON` | |
| Entrance | 입구 | `DUNGEON_FLOOR_WESTFALL17` ("죽음의 폐광 입구"), `SHOW_INSTANCE_ENTRANCES_ON_MAP_TEXT` | |
| Talk to | 대화 | `NPEV2_INTRO_QUESTGIVER_INTERACT_ALLIANCE` | "Talk to %s" = "%s에게 말 걸기" (particle-safe) |
| Kill | 처치 | `COMBATLOG_HIGHLIGHT_KILL` | |
| Collect | 획득 | `WEEKLY_REWARDS_GET_CONCESSION` | |
| Use | 사용 | `USE` | |
| Reward / Rewards | 보상 | `REWARD`, `REWARDS` | |
| Experience | 경험치 | `COMBAT_XP_GAIN`, `EXPERIENCE_COLON` | "%s XP" = "경험치 %s" (`BONUS_OBJECTIVE_EXPERIENCE_FORMAT`) |
| Reputation | 평판 | `REPUTATION`, `QUEST_REPUTATION_REWARD_TITLE` ("%s 평판") | |
| Elite | 정예 | `ELITE` | |
| Group (quest tag) | 파티 | `QuestInfo:1`, `GROUP` | |
| Class | 직업 | `CLASS` | |
| Race | 종족 | `RACE` | |
| Faction | 진영 | `FACTION` | |
| Horde / Alliance | 호드 / 얼라이언스 | `HORDE`, `ALLIANCE` | |
| Hearthstone | 귀환석 | `TUTORIAL_TITLE31` | not in the key list today |
| Show on Map | 지도에 표시 | no Blizzard term; pattern of `SHOW_ON_BACKPACK` ("소지품에 표시") | |
| Track | 추적 | `TRACK_QUEST_ABBREV` | |
| Objective / Objectives | 목표 | `TRACKER_HEADER_OBJECTIVE` | |
| Objective tracker | 목표 추적기 | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` | "quest tracker" in the keys |

## Recurring nouns

| English | Korean | Source | Notes |
|---|---|---|---|
| Quest giver | 퀘스트 NPC | `TUTORIAL_TITLE1` | |
| Earlier (prerequisite) quest | 선행 퀘스트 | `ERR_QUEST_PUSH_PREREQUISITE_S` | |
| Item | 아이템 | `HELPFRAME_ITEM_TITLE` | |
| Object | 물체 | `SPELL_TARGET_TYPE7_DESC` | |
| Required items | 필요한 아이템 | `TURN_IN_ITEMS` | |
| You will receive / also receive / choose | 받게 될 보상 / 추가로 받게 될 보상 / 아래의 보상 중 한 가지를 선택할 수 있습니다 | `REWARD_ITEMS_ONLY`, `REWARD_ITEMS`, `REWARD_CHOICES` | used verbatim |
| You will learn | 배우게 될 능력 | `REWARD_SPELL` | |
| Spell | 주문 | `STAT_CATEGORY_SPELL` | |
| Money | 돈 | `MONEY_COLON` | |
| Coins g / s / c | 골 / 실 / 코 | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd (distance) | 미터 | `IN_GAME_NAVIGATION_RANGE`, `SPELL_RANGE` | Blizzard's Korean client says 미터 |
| Low level (grey) | 저레벨 | `TRIVIAL_QUEST_LABEL` | the "Grey" status |
| In progress | 진행 중 | `IN_PROGRESS` | the "In your log" status |
| Completed | 완료 | `GOAL_COMPLETED` | |
| Ignore / Unignore | 무시 / 무시 해제 | `IGNORE_QUEST`, `UNIGNORE_QUEST` | |
| Unlock | 잠금 해제 | `UNLOCK` | level unlocks ("%d 레벨에 잠금 해제") |
| Unlock Path (the prerequisite chain) | 선행 퀘스트 경로 | no Blizzard term | |
| Recommended | 추천 | `GRAPHICS_QUALITY_RECOMENDED`, `LFG_LIST_RECOMMENDED_ILVL` | |
| Search | 검색 | `SEARCH` | |
| Cancel / Back | 취소 / 뒤로 | `CANCEL`, `BACK` | |
| Show all | 모두 보기 | `INTERACT_ICONS_SHOW_ALL` | |
| Link to Chat | 대화창에 링크 | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` | |
| Combat | 전투 | `COMBAT` | |
| Raid / Raid leader / Raid assistant | 공격대 / 공격대장 / 부공격대장 | `RAID`, `RAID_LEADER`, `RAID_ASSISTANT` | |
| Target marker | 대상 표시기 | `BINDING_HEADER_RAID_TARGET` | |
| Shift+click / Right-click / Drag | Shift+클릭 / 오른쪽 클릭 / 끌기 | `CLUB_FINDER_SHIFT_CLICK_LINK` ("Shift 클릭"), `ITEM_OPENABLE`, `DRAG_MODEL` | the "+" kept as in the key |
| Players (group size) | %d인 | `QuestInfo:88` ("공격대 (10인)") | |
| Route | 경로 | `QUEST_WAYPOINT_ROUTE` | |
| Usage | 사용법 | `ERROR_SLASH_COMMENTATOROVERRIDE` | |
| Command | 명령어 | `CHAT_HELP_TEXT_LINE1` ("대화창 명령어:") | |
| Client | 클라이언트 | `VIDEO_OPTIONS_NEED_CLIENTRESTART` | |
| Version | 버전 | `VERSION` | |
| Tram / portal / zeppelin / boat / flight | 지하철 / 차원문 / 비행선 / 배 / 비행 경로 | `DUNGEON_FLOOR_DEEPRUNTRAM1` (깊은굴 지하철), `SPELL_FAILED_CUSTOM_ERROR_66` (차원문); 비행선, 배, 비행 경로: no Blizzard term found | |
| Flight master | 비행 조련사 | `MINIMAP_TRACKING_FLIGHTMASTER` | "Go to the flight master in %s" → "%s의 비행 조련사에게 이동" |
| Quest chain | 연계 퀘스트 | no Blizzard term (closest: `QUEST_CLASSIFICATION_QUESTLINE` 이야기 전개) | |
| Guide (the addon's auto-waypoint) | 길 안내 | no Blizzard term (`GUIDE` 길잡이 is the newcomer guide) | |
| The leveling book (the addon window) | 레벨업 안내서 / 안내서 | no Blizzard term | |
| The Leveling Advisor section (0.7.0, next to the quest tracker) | Leveling Advisor 섹션 | no Blizzard term | The addon's name stays English. |
| The compass (0.7.0, the on-screen arrow to the guide's waypoint) | 나침반 | no Blizzard term | "Show the compass" → "나침반 표시". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | 완료한 퀘스트 제출 / 레벨업 길 안내 재개; 퀘스트 제출 경로; 퀘스트 제출 경로 계속 | no Blizzard term | Was "퀘스트 제출 여정" (0.7.0). |
| Tooltips (0.8.0): one or two sentences on what a click does; "Close" | 동작은 "…합니다" ("레벨업 안내서를 엽니다."), 끌기는 "끌어서 …"; a checkbox's starts "선택하면 …"; 닫기 | `CLOSE` | |
| The advisor's data | 애드온 데이터 | no Blizzard term | |

## Conventions

- Korean particles that change with the word before them (이/가, 을/를, 은/는, 와/과, (으)로) never follow a `%s`: the slot ends the phrase, comes before a noun, or takes 에게, 에서, 의, 까지 or 부터.
- Commands in a sentence read "%s 명령어로 …".
- `—`, `·` and ASCII punctuation are kept as in English.
- Korean has one plural form: every plural key is `{ other = ... }`.
