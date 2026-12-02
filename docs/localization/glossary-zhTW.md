# Glossary: Traditional Chinese (zhTW)

Terms used by `LevelingAdvisor/Locales/zhTW.lua`.

**Source.** Blizzard's Taiwanese client strings, read from wago.tools on 2026-11-28:
- `GlobalStrings` CSV (`https://wago.tools/db2/GlobalStrings/csv?locale=zhTW`), current retail build (12.1.7.71087 on the site). The WoW Forever build 1.60.1 is not on wago.tools.
- `QuestInfo` DB2 CSV, for quest tags.

The "Source" column names the GlobalStrings tag (or `QuestInfo:<id>`). "no Blizzard term" means the client has no string for it, and the natural UI term is used. The zhTW and zhCN clients differ in many terms; each table follows its own client.

## Core terms

| English | Traditional Chinese | Source | Notes |
|---|---|---|---|
| Quest | 任務 | `QUESTS_LABEL` | |
| Quests | 任務 | `TRACKER_HEADER_QUESTS` | counts are "%d個任務" |
| Quest log | 任務紀錄 | `QUEST_LOG` | |
| Turn in | 回報 | `MAP_LEGEND_TURNIN`, `QUEST_WATCH_QUEST_READY` ("回報任務"), `ERR_QUEST_FAILED_MAX_COUNT_S` ("回報失敗") | `TURN_IN_QUEST` says 繳交; the quest texts say 回報 |
| Ready to turn in | 可回報 | `QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN` ("回報任務") | |
| Pick up (a quest) | 接取 | no exact term (`ACCEPT` 接受; tutorials say 承接任務) | |
| Waypoint | 路徑點 | `PLUNDERSTORM_CUSTOMIZE_BUTTON_TOOLTIP` | |
| Map pin (Blizzard's) | 地圖標記 | `MAP_PIN` | the pin our waypoint places; not used for the addon's icons |
| The addon's map pins / markers | 地圖圖示 / 圖示 | no Blizzard term | kept apart from 地圖標記 |
| Map | 地圖 | `WORLD_MAP` | |
| World Map | 世界地圖 | `WORLDMAP_BUTTON` | |
| Minimap | 小地圖 | `MINIMAP_LABEL` | |
| Settings | 設定 | `SETTINGS` | |
| Level | 等級 | `LEVEL` | "Level %s" = "等級%s" (`TOOLTIP_UNIT_LEVEL`) |
| Zone | 區域 | `ZONE` | |
| Dungeon | 地城 | `LFG_TYPE_DUNGEON` | |
| Entrance | 入口 | `DUNGEON_FLOOR_WESTFALL17` ("死亡礦坑入口"), `SHOW_INSTANCE_ENTRANCES_ON_MAP_TEXT` | |
| Talk to | 交談 | `NPEV2_INTRO_QUESTGIVER_INTERACT_ALLIANCE` | |
| Kill | 擊殺 | `COMBATLOG_HIGHLIGHT_KILL` | |
| Collect | 收集 | `WEEKLY_REWARDS_GET_CONCESSION` | |
| Use | 使用 | `USE` | |
| Reward / Rewards | 獎勵 | `REWARD`, `REWARDS` | |
| Experience | 經驗值 | `POWER_TYPE_EXPERIENCE`, `EXPERIENCE_COLON` | "%s XP" = "%s經驗值" (from `BONUS_OBJECTIVE_EXPERIENCE_FORMAT` "%s點經驗值", shortened) |
| Reputation | 聲望 | `REPUTATION`, `QUEST_REPUTATION_REWARD_TITLE` ("%s聲望") | |
| Elite | 精英 | `ELITE` | |
| Group (quest tag) | 團體 | `QuestInfo:1` | `GROUP` is 小隊 (a party) |
| Class | 職業 | `CLASS` | |
| Race | 種族 | `RACE` | |
| Faction | 陣營 | `FACTION` | |
| Horde / Alliance | 部落 / 聯盟 | `HORDE`, `ALLIANCE` | |
| Hearthstone | 爐石 | `TUTORIAL_TITLE31` | not in the key list today |
| Show on Map | 在地圖上顯示 | no Blizzard term; from `SETTINGS_PLAYER_MAP_COORDS_TOOLTIP` ("在地圖上顯示") | |
| Track | 追蹤 | `TRACK_QUEST_ABBREV` | |
| Objective / Objectives | 目標 | `TRACKER_HEADER_OBJECTIVE` | |
| Objective tracker | 目標追蹤器 | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` | "quest tracker" in the keys |

## Recurring nouns

| English | Traditional Chinese | Source | Notes |
|---|---|---|---|
| Quest giver | 任務給予者 | `TUTORIAL_TITLE1` | |
| Earlier (prerequisite) quest | 前置任務 | `ERR_QUEST_PUSH_PREREQUISITE_S` | |
| Item | 物品 | `HELPFRAME_ITEM_TITLE` | |
| Object | 物體 | `SPELL_TARGET_TYPE7_DESC` | |
| Starts from an item | 由物品觸發 | `ITEM_STARTS_QUEST` ("該物品將觸發一個任務") | |
| Required items | 需要物品 | `TURN_IN_ITEMS` | |
| You will receive / also receive / choose | 你將得到 / 你還可以得到 / 你可以從這些獎勵物品中選擇一件 | `REWARD_ITEMS_ONLY`, `REWARD_ITEMS`, `REWARD_CHOICES` | used verbatim |
| You will learn | 你將學會 | `REWARD_SPELL` | |
| Spell | 法術 | `STAT_CATEGORY_SPELL` | |
| Money | 金錢 | `MONEY_COLON` | |
| Coins g / s / c | 金 / 銀 / 銅 | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd (distance) | 碼 | `IN_GAME_NAVIGATION_RANGE`, `SPELL_RANGE` | |
| Low level (grey) | 低等級 | `TRIVIAL_QUEST_LABEL` | the "Grey" status |
| In progress | 進行中 | `IN_PROGRESS` | the "In your log" status |
| Completed | 已完成 | `ACCOUNT_COMPLETED_QUEST_NOTICE_LABEL` | |
| Ignore / Unignore | 忽略 / 取消忽略 | `IGNORE_QUEST`, `UNIGNORE_QUEST` | |
| Unlock | 解鎖 | `UNLOCK` | level unlocks ("等級%d解鎖") |
| Unlock Path (the prerequisite chain) | 前置任務路線 | no Blizzard term | |
| Recommended | 推薦 | `GRAPHICS_QUALITY_RECOMENDED`, `TIERED_ENTRANCE_ILVL_SUGGESTION` | |
| Search | 搜尋 | `SEARCH` | |
| Cancel / Back | 取消 / 返回 | `CANCEL`, `AUCTION_HOUSE_BACK_BUTTON` | |
| Show all | 顯示全部 | `INTERACT_ICONS_SHOW_ALL` | |
| Link to Chat | 連結至對話視窗 | `GUILD_NEWS_LINK_ITEM` ("將物品連結至對話視窗") | |
| Combat | 戰鬥 | `COMBAT` | |
| Raid / Raid leader / Raid assistant | 團隊 / 團隊隊長 / 團隊副手 | `RAID`, `RAID_LEADER`, `RAID_ASSISTANT` | |
| Target marker | 標記 | `BINDING_HEADER_RAID_TARGET` | |
| Shift+click / Right-click / Drag | Shift+點擊 / 右鍵點擊 / 拖曳 | `REMIX_ARTIFACT_TUTORIAL_CLICK_TO_OPEN_TEXT` ("Shift+右鍵"), `ITEM_OPENABLE`, `DRAG_MODEL` | most strings say 按住Shift鍵點擊; the short form fits the UI |
| Players (group size) | %d人 | no exact term (`QuestInfo:88` "團隊（10）") | |
| Route | 路線 | `WAYPOINT_BEST_ROUTE_TOOLTIP` ("最佳路線") | |
| Command | 指令 | `MACRO_HELP_TEXT_LINE3` ("動作指令") | `CHAT_HELP_TEXT_LINE1` says 對話命令 |
| Usage | 使用方式 | `ERROR_SLASH_COMMENTATOROVERRIDE` | |
| Client | 用戶端 | `AUTH_LOCALE_MISMATCH` | |
| Version | 版本 | `VERSION` | |
| Tram / portal / zeppelin / boat / flight | 地鐵 / 傳送門 / 飛艇 / 船 / 飛往 | `DUNGEON_FLOOR_DEEPRUNTRAM1` (礦道地鐵), `SPELL_FAILED_CUSTOM_ERROR_66` (傳送門); 飛艇, 船: no Blizzard term found | |
| Flight master | 飛行管理員 | `MINIMAP_TRACKING_FLIGHTMASTER` | |
| Quest chain | 任務鏈 | no Blizzard term (closest: `QUEST_CLASSIFICATION_QUESTLINE` 故事線) | |
| Guide (the addon's auto-waypoint) | 指引 | no Blizzard term (`GUIDE` 領隊 is the dungeon guide role) | |
| The leveling book (the addon window) | 升級手冊 / 手冊 | no Blizzard term | |
| The Leveling Advisor section (0.7.0, next to the quest tracker) | Leveling Advisor 區塊 | no Blizzard term | The addon's name stays English. |
| The compass (0.7.0, the on-screen arrow to the guide's waypoint) | 指南針 | no Blizzard term | "Show the compass" → "顯示指南針". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | 回報已完成任務 / 繼續升級指引；回報路線；繼續回報路線 | no Blizzard term | Was "回報之旅" (0.7.0). |
| Tooltips (0.8.0): one or two sentences on what a click does; "Close" | 動作直接陳述（「開啟升級手冊。」），拖曳寫「拖曳以……」；核取方塊以「勾選後，」開頭；關閉 | `CLOSE` | |
| The advisor's data | 插件資料 | no Blizzard term | |

## Conventions

- Full-width punctuation as in the client: `：`, `，`, `。`, `（）`, `、` for lists. A quoted text is `「%s」` (`ABANDON_QUEST_CONFIRM`).
- `—` and `·` are kept as in English, with spaces around them.
- Chinese has one plural form: every plural key is `{ other = ... }`.
