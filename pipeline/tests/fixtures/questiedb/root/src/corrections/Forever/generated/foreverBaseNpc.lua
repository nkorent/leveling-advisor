-- Hand-written test fixture shaped like QuestieDB's generated delta-base (not a copy).
local ForeverBaseNpc = QuestieLoader:CreateModule("ForeverBaseNpc")
local QuestieDB = QuestieLoader:ImportModule("QuestieDB")
local ZoneDB = QuestieLoader:ImportModule("ZoneDB")
function ForeverBaseNpc:Load()
    local npcKeys = QuestieDB.npcKeys
    local zoneIDs = ZoneDB.zoneIDs
    return {
        [20] = { -- Forever Giver : https://wowhead.com/forever/npc=20
            [npcKeys.name] = "Forever Giver",
            [npcKeys.minLevel] = 12,
            [npcKeys.spawns] = {[12] = {{44.4, 55.5}}},
            [npcKeys.friendlyToFaction] = "A",
            [npcKeys.zoneID] = zoneIDs.ELWYNN_FOREST,
        },
        [22] = { -- Unknown Side : created without friendlyToFaction (unknown, not hostile)
            [npcKeys.name] = "Unknown Side",
            [npcKeys.minLevel] = 8,
            [npcKeys.spawns] = {[12] = {{60.0, 70.0}}},
        },
        [21] = { -- no name and not in the data: skipped
            [npcKeys.minLevel] = 5,
        },
        [23] = { -- Instance Elite : inside an instance, at the (-1, -1) placeholder (no uiMap spawn)
            [npcKeys.name] = "Instance Elite",
            [npcKeys.minLevel] = 25,
            [npcKeys.maxLevel] = 27,
            [npcKeys.rank] = 1,
            [npcKeys.spawns] = {[1581] = {{-1, -1}}},
        },
        [24] = { -- Zone Boss : no spawns, placed by its zoneID guess
            [npcKeys.name] = "Zone Boss",
            [npcKeys.rank] = 3,
            [npcKeys.zoneID] = 16611,
        },
    }
end
