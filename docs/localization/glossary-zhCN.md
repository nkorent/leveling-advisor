# Glossary: Simplified Chinese (zhCN)

Terms used by `LevelingAdvisor/Locales/zhCN.lua`.

**Source.** Blizzard's mainland client strings, read from wago.tools on 2026-11-28:
- `GlobalStrings` CSV (`https://wago.tools/db2/GlobalStrings/csv?locale=zhCN`), current retail build (12.1.7.71087 on the site). The WoW Forever build 1.60.1 is not on wago.tools.
- `QuestInfo` DB2 CSV, for quest tags.

The "Source" column names the GlobalStrings tag (or `QuestInfo:<id>`). "no Blizzard term" means the client has no string for it, and the natural UI term is used. The table is not a character conversion of zhTW: it follows the mainland client's own terms (地下城 not 地城, 地区 not 區域, 交还 not 回報, 设置 not 設定, 寻路点 not 路徑點).

## Core terms

| English | Simplified Chinese | Source | Notes |
|---|---|---|---|
| Quest | 任务 | `QUESTS_LABEL` | |
| Quests | 任务 | `TRACKER_HEADER_QUESTS` | counts are "%d个任务" |
| Quest log | 任务日志 | `QUEST_LOG` | |
| Turn in | 交还 | `TURN_IN_QUEST` | |
| Ready to turn in | 可完成 | `QUEST_WATCH_QUEST_READY`, `QUEST_PROGRESS_TOOLTIP_QUEST_READY_FOR_TURN_IN` | a status |
| Pick up (a quest) | 接取 | no exact term (`ACCEPT` 接受) | |
| Waypoint | 寻路点 | `PLUNDERSTORM_CUSTOMIZE_BUTTON_TOOLTIP` | |
| Map pin (Blizzard's) | 地图标记 | `MAP_PIN` | the pin our waypoint places; not used for the addon's icons |
| The addon's map pins / markers | 地图图标 / 图标 | no Blizzard term | kept apart from 地图标记 |
| Map | 地图 | `WORLD_MAP` | |
| World Map | 世界地图 | `WORLDMAP_BUTTON` | |
| Minimap | 小地图 | `HUD_EDIT_MODE_MINIMAP_LABEL` | (`MINIMAP_LABEL` still says 微缩地图) |
| Settings | 设置 | `SETTINGS` | |
| Level | 等级 | `LEVEL` | "Level %s" = "等级 %s" (`TOOLTIP_UNIT_LEVEL`) |
| Zone | 地区 | `ZONE` | |
| Dungeon | 地下城 | `LFG_TYPE_DUNGEON` | |
| Entrance | 入口 | `DUNGEON_FLOOR_WESTFALL17` ("死亡矿井入口"), `SHOW_INSTANCE_ENTRANCES_ON_MAP_TEXT` | |
| Talk to | 交谈 | `NPEV2_INTRO_QUESTGIVER_INTERACT_ALLIANCE` | |
| Kill | 杀死 | `COMBATLOG_HIGHLIGHT_KILL` | |
| Collect | 收集 | `WEEKLY_REWARDS_GET_CONCESSION` | |
| Use | 使用 | `USE` | |
| Reward / Rewards | 奖励 | `REWARD`, `REWARDS` | |
| Experience | 经验值 | `POWER_TYPE_EXPERIENCE`, `EXPERIENCE_COLON` | "%s XP" = "%s经验值" (from `BONUS_OBJECTIVE_EXPERIENCE_FORMAT` "%s点经验值", shortened) |
| Reputation | 声望 | `REPUTATION`, `QUEST_REPUTATION_REWARD_TITLE` ("%s声望") | |
| Elite | 精英 | `ELITE` | |
| Group (quest tag) | 组队 | `QuestInfo:1` | `GROUP` is 小队 (a party) |
| Class | 职业 | `CLASS` | |
| Race | 种族 | `RACE` | |
| Faction | 阵营 | `FACTION` | |
| Horde / Alliance | 部落 / 联盟 | `HORDE`, `ALLIANCE` | |
| Hearthstone | 炉石 | `TUTORIAL_TITLE31` | not in the key list today |
| Show on Map | 在地图上显示 | no Blizzard term; from `SETTINGS_PLAYER_MAP_COORDS_TOOLTIP` ("在地图上显示") | |
| Track | 追踪 | `TRACK_QUEST_ABBREV` | |
| Objective / Objectives | 目标 | `TRACKER_HEADER_OBJECTIVE` | |
| Objective tracker | 目标追踪栏 | `HUD_EDIT_MODE_OBJECTIVE_TRACKER_LABEL` | "quest tracker" in the keys |

## Recurring nouns

| English | Simplified Chinese | Source | Notes |
|---|---|---|---|
| Quest giver | 任务给予者 | `TUTORIAL_TITLE57` | (`TUTORIAL_TITLE1` says 任务NPC) |
| Earlier (prerequisite) quest | 前置任务 | `ERR_QUEST_PUSH_PREREQUISITE_S` | |
| Item | 物品 | `HELPFRAME_ITEM_TITLE` | |
| Object | 物体 | `SPELL_TARGET_TYPE7_DESC` | |
| Starts from an item | 由物品触发 | `ITEM_STARTS_QUEST` ("该物品将触发一个任务") | |
| Required items | 需要物品 | `TURN_IN_ITEMS` | |
| You will receive / also receive / choose | 你将得到 / 你还将得到 / 你可以从这些奖励品中选择一件 | `REWARD_ITEMS_ONLY`, `REWARD_ITEMS`, `REWARD_CHOICES` | used verbatim |
| You will learn | 你将学会 | `REWARD_SPELL` | |
| Spell | 法术 | `STAT_CATEGORY_SPELL` | |
| Money | 金钱 | `MONEY_COLON` | |
| Coins g / s / c | 金 / 银 / 铜 | `GOLD_AMOUNT_SYMBOL`, `SILVER_AMOUNT_SYMBOL`, `COPPER_AMOUNT_SYMBOL` | |
| yd (distance) | 码 | `IN_GAME_NAVIGATION_RANGE`, `SPELL_RANGE` | |
| Low level (grey) | 低等级 | `TRIVIAL_QUEST_LABEL` | the "Grey" status |
| In progress | 进行中 | `IN_PROGRESS` | the "In your log" status |
| Completed | 已完成 | `ACCOUNT_COMPLETED_QUEST_NOTICE_LABEL` | |
| Ignore / Unignore | 忽略 / 取消忽略 | `IGNORE_QUEST`, `UNIGNORE_QUEST` | |
| Unlock | 解锁 | `UNLOCK` | level unlocks ("等级%d解锁") |
| Unlock Path (the prerequisite chain) | 前置任务路线 | no Blizzard term | |
| Recommended | 推荐 | `RECOMMENDED` | |
| Search | 搜索 | `SEARCH` | |
| Cancel / Back | 取消 / 返回 | `CANCEL`, `PROFESSIONS_CRAFTING_FORM_BACK` | |
| Show all | 显示全部 | `INTERACT_ICONS_SHOW_ALL` | |
| Link to Chat | 链接至聊天栏 | `COMMUNITIES_INVITE_MANAGER_LINK_TO_CHAT` | |
| Combat | 战斗 | `COMBAT` | |
| Raid / Raid leader / Raid assistant | 团队 / 团队领袖 / 团队助理 | `RAID`, `RAID_LEADER`, `RAID_ASSISTANT` | |
| Target marker | 标记 | `BINDING_HEADER_RAID_TARGET` (队伍标记) | |
| Shift+click / Right-click / Drag | Shift+点击 / 右键点击 / 拖曳 | `TALENT_BUTTON_TOOLTIP_REPURCHASE_INSTRUCTIONS`, `ITEM_OPENABLE`, `DRAG_MODEL` | |
| Players (group size) | %d人 | no exact term (`QuestInfo:88` "团队（10）") | |
| Route | 路线 | `WAYPOINT_BEST_ROUTE_TOOLTIP` ("最佳路线") | |
| Command | 命令 | `COMMAND`, `CHAT_HELP_TEXT_LINE1` ("聊天命令：") | |
| Usage | 用法 | no exact term (`ERROR_SLASH_COMMENTATOROVERRIDE` says "使用：") | |
| Client | 客户端 | `AUTH_VERSION_MISMATCH` | |
| Version | 版本 | `VERSION` | |
| Tram / portal / zeppelin / boat / flight | 地铁 / 传送门 / 飞艇 / 船 / 飞往 | `DUNGEON_FLOOR_DEEPRUNTRAM1` (矿道地铁), `SPELL_FAILED_CUSTOM_ERROR_66` (传送门); 飞艇, 船: no Blizzard term found | |
| Flight master | 飞行管理员 | `MINIMAP_TRACKING_FLIGHTMASTER` | |
| Quest chain | 任务链 | no Blizzard term (closest: `QUEST_CLASSIFICATION_QUESTLINE` 故事线) | |
| Guide (the addon's auto-waypoint) | 指引 | no Blizzard term (`GUIDE` 向导 is the newcomer guide) | |
| The leveling book (the addon window) | 升级手册 / 手册 | no Blizzard term | |
| The Leveling Advisor section (0.7.0, next to the quest tracker) | Leveling Advisor 区块 | no Blizzard term | The addon's name stays English. |
| The compass (0.7.0, the on-screen arrow to the guide's waypoint) | 指南针 | no Blizzard term | "Show the compass" → "显示指南针". |
| the two guide modes (0.8.0): "Turn in finished quests" / "Resume leveling guide"; the running one is the "Turn-in route"; paused while it runs, "Continue turn-in route" | 交还已完成任务 / 继续升级指引；交还路线；继续交还路线 | no Blizzard term | Was "交还之旅" (0.7.0). |
| Tooltips (0.8.0): one or two sentences on what a click does; "Close" | 动作直接陈述（“打开升级手册。”），拖曳写“拖曳以……”；复选框以“勾选后，”开头；关闭 | `CLOSE` | |
| The advisor's data | 插件数据 | no Blizzard term | |

## Conventions

- Full-width punctuation as in the client: `：`, `，`, `。`, `（）`, `、` for lists. A quoted text is `“%s”` (`ERR_QUEST_PUSH_PREREQUISITE_TO_RECIPIENT_S`).
- `—` and `·` are kept as in English, with spaces around them.
- Chinese has one plural form: every plural key is `{ other = ... }`.
