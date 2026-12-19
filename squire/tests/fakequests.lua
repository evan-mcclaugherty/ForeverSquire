-- Fakes for the Quests tests (test_quests.py): letting a quest go (QUEST-15b), the log's item to use (QUEST-06e) and the
-- line a quest-starting item's tooltip shows (BAG-06). Loaded after fakegame.lua; it only adds what fakegame.lua lacks.

-- a quest log entry's item to use: fake.questLog[i].useItem = item id
function GetQuestLogSpecialItemInfo(i)
    local e = fake.questLog[i]
    if e and e.useItem then return 'item:' .. e.useItem end
    return nil
end

-- the log's index of a quest, and abandoning it: fake.refuseAbandon = true and the client says no (it stays)
C_QuestLog.GetLogIndexForQuestID = function(id)
    for i, e in ipairs(fake.questLog) do if e.id == id then return i end end
    return nil
end
C_QuestLog.SetSelectedQuest = C_QuestLog.SetSelectedQuest or function(id) fake.selectedQuest = id end
C_QuestLog.SetAbandonQuest = function() fake.abandoning = fake.selectedQuest end
C_QuestLog.AbandonQuest = function()
    local id = fake.abandoning
    table.insert(fake.acts, {'abandon', id})
    if fake.refuseAbandon then return end
    for i, e in ipairs(fake.questLog) do
        if e.id == id then table.remove(fake.questLog, i); break end
    end
    fake.fire('QUEST_REMOVED', id)
    fake.fire('QUEST_LOG_UPDATE')
end
function QuestLog_OpenToQuest(idx) table.insert(fake.acts, {'openLog', idx}); return true end

ITEM_STARTS_QUEST = 'This Item Begins a Quest'
