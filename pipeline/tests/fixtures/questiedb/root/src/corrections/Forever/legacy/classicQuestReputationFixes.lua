-- Hand-written test fixture shaped like QuestieDB's Forever/legacy/classicQuestReputationFixes.lua (not a copy).
---@class QuestieClassicQuestReputationFixes
local QuestieClassicQuestReputationFixes = QuestieLoader:CreateModule("QuestieClassicQuestReputationFixes")

---@type QuestieDB
local QuestieDB = QuestieLoader:ImportModule("QuestieDB")

function QuestieClassicQuestReputationFixes:Load()
    local questKeys = QuestieDB.questKeys

    return {
        [100] = {
            [questKeys.reputationReward] = {{72,250},{47,50}},
        },
        [200] = {
            [questKeys.reputationReward] = {},
        },
        [9999] = { -- no such quest: a reputation row never creates or flags one
            [questKeys.reputationReward] = {{72,25}},
        },
    }
end
