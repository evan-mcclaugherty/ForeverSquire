-- ForeverSquire foundation: the game adapter, quests (squire/spec/leveling.md).
-- The quest log, the quests a character finished, and the quest and talk windows: what they show and what the addon
-- does in them. Like Game.lua, this file touches WoW. Ported from ArthasForever2's Game/Readers.lua, QuestsDone.lua and
-- QuestTalk.lua, with their rule and quirk ids.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what, detail)
    if FS.recorder then FS.recorder.note('action', what .. (detail ~= nil and (' ' .. tostring(detail)) or '')) end
end

------------------------------------------------------------------------------------------------------------ the log
-- "Goretusk Liver: 3/8", "3/8 Goretusk Liver", "Slay the gnolls:" -> name, have, need.
function Game.parseObjective(text)
    if type(text) ~= 'string' then return nil end
    local name, h, n = text:match('^(.-):%s*(%d+)%s*/%s*(%d+)')
    if not name then h, n, name = text:match('^(%d+)%s*/%s*(%d+)%s+(.+)$') end
    if not name then name = text:match('^(.-):') end
    if not name then return nil end
    name = name:gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then return nil end
    return name, tonumber(h), tonumber(n)
end

-- QUEST-06h: the game's own "finished" wins over the counts.
-- QUEST-31 (11-30: "never do (Optional) things in a quest, find the MAIN thing the quest wants you to do": Blood Tithe's
-- "Listen to Alvarion Windfield's Story (Optional)" led over "Find Aamelia Windfield"): an objective the game words
-- "(Optional)" counts as done: never a step, never what a turn-in waits for.
local function objective(kind, text, numRequired, numFulfilled, finished)
    local name, have, need = Game.parseObjective(text)
    have, need = numFulfilled or have, numRequired or need
    local done
    if finished == true or finished == 1 then done = true
    elseif finished == false or finished == 0 then done = false
    else done = have ~= nil and need ~= nil and need > 0 and have >= need end
    local optional = tostring(text or ''):lower():find('(optional)', 1, true) ~= nil
    if optional then done = true end
    return {kind = kind, name = name or text, have = have, need = need, done = done or nil, optional = optional or nil}
end

-- QUEST-32 (11-30): where the game itself places a quest of his log, as Shortest Path asks Forever's client: its pin on
-- the quest's own map or the map he is on (C_QuestLog.GetQuestsOnMap), else its next waypoint
-- (C_QuestLog.GetNextWaypoint). {map, x, y (percent), from}, or nil.
function Game.questPlace(id)
    id = tonumber(id)
    if not id then return nil end
    local maps = {}
    local ok, qm = pcall(call, 'GetQuestUiMapID', id, true)
    if ok and type(qm) == 'number' and qm > 0 then maps[#maps + 1] = qm end
    local ok2, here = pcall(call, 'C_Map.GetBestMapForUnit', 'player')
    if ok2 and type(here) == 'number' and here ~= qm then maps[#maps + 1] = here end
    for _, m in ipairs(maps) do
        local ok3, pois = pcall(call, 'C_QuestLog.GetQuestsOnMap', m)
        for _, poi in ipairs(ok3 and type(pois) == 'table' and pois or {}) do
            if type(poi) == 'table' and poi.questID == id and tonumber(poi.x) and tonumber(poi.y) then
                return {map = m, x = poi.x * 100, y = poi.y * 100, from = 'pin'}
            end
        end
    end
    local ok4, m, x, y = pcall(call, 'C_QuestLog.GetNextWaypoint', id)
    if ok4 and tonumber(m) and tonumber(x) and tonumber(y) and m > 0 then
        return {map = m, x = x * 100, y = y * 100, from = 'waypoint'}
    end
    return nil
end

-- QUEST-25: the game's quest timers, {[log index] = seconds left}.
local function timers()
    local out = {}
    local list = {call('GetQuestTimers')}
    for i = 1, table.maxn(list) do
        local left = tonumber(list[i])
        local idx = tonumber((call('GetQuestIndexForTimer', i)))
        if left and idx then out[idx] = left end
    end
    return out
end

-- The quest log (QUEST-06a, Q-ITEM-19): C_QuestLog first, the old globals as the fallback. Each quest:
-- {id, title, level, zone (its header), complete, failed, objs = {{kind, name, have, need, done}}, useItem, timer}.
function Game.questLog()
    local out, zone = {}, nil
    local left = timers()
    local n = num((call('C_QuestLog.GetNumQuestLogEntries'))) or num((call('GetNumQuestLogEntries'))) or 0
    for i = 1, n do
        local info = call('C_QuestLog.GetInfo', i)
        local title, header, id, level, comp
        if type(info) == 'table' then
            title, header, id, level = info.title, info.isHeader, info.questID, info.level
            local _, _, _, _, _, c = call('GetQuestLogTitle', i)               -- QUEST-25a: -1 when it failed
            comp = c
        else
            local t, l, _, hd, _, c, _, qid = call('GetQuestLogTitle', i)
            title, header, id, level, comp = t, hd, qid, l, c
        end
        title, id = str(title), num(id)
        if title and header then zone = title end
        if title and not header and id then
            local q = {id = id, title = title, level = num(level), zone = zone, objs = {}}
            local done = call('C_QuestLog.IsComplete', id)
            if done == nil then done = comp == 1 or comp == true end
            q.complete = done and true or nil
            q.failed = (comp == -1 or call('C_QuestLog.IsFailed', id) == true) or nil
            local objs = call('C_QuestLog.GetQuestObjectives', id)
            if type(objs) == 'table' and #objs > 0 then
                for _, o in ipairs(objs) do
                    if type(o) == 'table' then
                        q.objs[#q.objs + 1] = objective(o.type, o.text, o.numRequired, o.numFulfilled, o.finished)
                    end
                end
            else
                for j = 1, (num((call('GetNumQuestLeaderBoards', i))) or 0) do
                    local text, kind, finished = call('GetQuestLogLeaderBoard', j, i)
                    if text then q.objs[#q.objs + 1] = objective(kind, text, nil, nil, finished) end
                end
            end
            local link = call('GetQuestLogSpecialItemInfo', i)                    -- QUEST-06e: the item to use
            q.useItem = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
            local secs = left[i]
            if not secs then
                local t, el = call('C_QuestLog.GetTimeAllowed', id)
                t, el = tonumber(t), tonumber(el)
                if t and t > 0 and el then secs = t - el end
            end
            if secs and secs > 0 then q.timer = secs end
            -- QUEST-06w: the quest's own words for what it wants (the log's "Sit near Eric's Basic Campfire and wait...")
            local okT, _, goal = pcall(call, 'GetQuestLogQuestText', i)
            if okT then q.goal = str(goal) end
            out[#out + 1] = q
        end
    end
    -- QUEST-06w: a client that gives the selected quest's words at every index (MFNameplates' check) gives none here
    local first, same, n = nil, true, 0
    for _, q in ipairs(out) do
        if q.goal then
            n = n + 1
            if first == nil then first = q.goal elseif q.goal ~= first then same = false end
        end
    end
    if n >= 2 and same then for _, q in ipairs(out) do q.goal = nil end end
    return out
end

-- The quests he finished (QUEST-05b): the modern list, the classic table, else one question a quest over `ids` (the
-- quest data's). Returns the list and the call that answered; nothing when no call answered.
function Game.questsCompleted(ids)
    local list = {}
    local all = call('C_QuestLog.GetAllCompletedQuestIDs')
    if type(all) == 'table' and #all > 0 then
        for _, id in ipairs(all) do if tonumber(id) then list[#list + 1] = tonumber(id) end end
        return list, 'GetAllCompletedQuestIDs'
    end
    local t = call('GetQuestsCompleted')
    if type(t) == 'table' then
        for id, v in pairs(t) do if v and tonumber(id) then list[#list + 1] = tonumber(id) end end
        if #list > 0 then return list, 'GetQuestsCompleted' end
    end
    for _, id in ipairs(ids or {}) do
        if call('C_QuestLog.IsQuestFlaggedCompleted', id) then list[#list + 1] = id end
    end
    if #list > 0 then return list, 'IsQuestFlaggedCompleted' end
    return nil
end

-------------------------------------------------------------------------------------------------------- the windows
-- The NPC he talks to: its id, its kind ('Creature', 'GameObject', 'Item' ...) and name.
function Game.npc()
    local guid = call('UnitGUID', 'npc')
    if type(guid) ~= 'string' or Game.secretValue(guid) then return nil end
    local kind, id = guid:match('^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-')
    return tonumber(id), kind, str((call('UnitName', 'npc')))
end

-- The talk window's quests (GOSSIP_SHOW): {questID, title, isComplete} lists.
function Game.gossipQuests()
    local active = call('C_GossipInfo.GetActiveQuests')
    local avail = call('C_GossipInfo.GetAvailableQuests')
    return type(active) == 'table' and active or {}, type(avail) == 'table' and avail or {}
end
-- The quest greeting's quests (QUEST_GREETING): titles by index.
function Game.greetingQuests()
    local active, avail = {}, {}
    for i = 1, (num((call('GetNumActiveQuests'))) or 0) do active[i] = str((call('GetActiveTitle', i))) end
    for i = 1, (num((call('GetNumAvailableQuests'))) or 0) do avail[i] = str((call('GetAvailableTitle', i))) end
    return active, avail
end
function Game.offeredQuest() return num((call('GetQuestID'))) end
function Game.offeredTitle() return str((call('GetTitleText'))) end
function Game.questCompletable() return call('IsQuestCompletable') and true or false end

-- The rewards to choose from at a turn-in: {{index, link, sell}}; sell is nil while the client has not loaded the item.
function Game.questChoices()
    local out = {}
    for i = 1, (num((call('GetNumQuestChoices'))) or 0) do
        local link = call('GetQuestItemLink', 'choice', i)
        local sell
        if link then
            local r = {call('C_Item.GetItemInfo', link)}
            if #r == 0 then r = {call('GetItemInfo', link)} end
            sell = tonumber(r[11])
        end
        out[#out + 1] = {index = i, link = link, sell = sell}
    end
    return out
end

-- What the addon does in the quest windows; each is kept in the recorder.
function Game.selectGossipQuest(active, id)
    note(active and 'gossip turn in' or 'gossip pick', id)
    if active then call('C_GossipInfo.SelectActiveQuest', id) else call('C_GossipInfo.SelectAvailableQuest', id) end
end
function Game.selectGreetingQuest(active, index)
    note(active and 'greeting turn in' or 'greeting pick', index)
    if active then call('SelectActiveQuest', index) else call('SelectAvailableQuest', index) end
end
function Game.acceptQuest() note('accept', Game.offeredQuest()); call('AcceptQuest') end
function Game.completeQuest() note('complete', Game.offeredQuest()); call('CompleteQuest') end
function Game.takeReward(index) note('reward', index); call('GetQuestReward', index) end
function Game.questShown()
    local f = rawget(_G, 'QuestFrame')
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return false end
    local ok, v = pcall(f.IsShown, f)
    return ok and v and true or false
end

-- QUEST-08b: our pick among a turn-in's reward choices, a gold frame round its button in the quest window, for him to
-- choose. The buttons as OneForAll finds them on Forever's client (QuestInfoRewardsFrame.RewardButtons, else
-- QuestInfoRewardsFrameQuestInfoItemN); a choice's button has type 'choice' and its index for an id.
local rewardMark
local function rewardButton(index)
    local list = {}
    local f = rawget(_G, 'QuestInfoRewardsFrame')
    if type(f) == 'table' and type(f.RewardButtons) == 'table' then
        for _, b in ipairs(f.RewardButtons) do list[#list + 1] = b end
    end
    for i = 1, 10 do
        local b = rawget(_G, 'QuestInfoRewardsFrameQuestInfoItem' .. i)
        if b then list[#list + 1] = b end
    end
    for _, b in ipairs(list) do
        if type(b) == 'table' and b.type == 'choice' and b.GetID and b:GetID() == index and b.IsShown and b:IsShown() then
            return b
        end
    end
end
function Game.markReward(index)
    local b = rewardButton(index)
    if not b then
        if rewardMark then rewardMark:Hide() end
        return false
    end
    local m = rewardMark
    if not m then
        m = CreateFrame('Frame', nil, b)
        local function edge(a1, a2, w, h)
            local t = m:CreateTexture(nil, 'OVERLAY')
            t:SetColorTexture(1, 0.82, 0, 1)
            t:SetPoint(a1, m, a1)
            t:SetPoint(a2, m, a2)
            if w then t:SetWidth(w) else t:SetHeight(h) end
        end
        edge('TOPLEFT', 'TOPRIGHT', nil, 3)
        edge('BOTTOMLEFT', 'BOTTOMRIGHT', nil, 3)
        edge('TOPLEFT', 'BOTTOMLEFT', 3, nil)
        edge('TOPRIGHT', 'BOTTOMRIGHT', 3, nil)
        rewardMark = m
    end
    m:SetParent(b)
    m:ClearAllPoints()
    m:SetPoint('TOPLEFT', b, 'TOPLEFT', -3, 3)
    m:SetPoint('BOTTOMRIGHT', b, 'BOTTOMRIGHT', 3, -3)
    if m.SetFrameLevel and b.GetFrameLevel then m:SetFrameLevel((b:GetFrameLevel() or 0) + 5) end
    m:Show()
    note('mark reward', index)
    return true
end
function Game.clearRewardMark() if rewardMark then rewardMark:Hide() end end
function Game.closeQuestWindows(kind)
    note('close', kind)
    if kind == 'gossip' then
        if not call('C_GossipInfo.CloseGossip') then call('CloseGossip') end
    else
        call('CloseQuest')
    end
end

---------------------------------------------------------------------------------------------------- letting go
-- QUEST-15b: a quest's place in the log, by its id; nothing when it is not in the log.
function Game.questLogIndex(id)
    id = num(id)
    if not id then return nil end
    local idx = num((call('C_QuestLog.GetLogIndexForQuestID', id))) or num((call('GetQuestLogIndexByID', id)))
    if idx and idx > 0 then return idx end
    return nil
end
function Game.questInLog(id) return Game.questLogIndex(id) ~= nil end
-- QUEST-06x: a quest's own story in his log (its description: "... You can find Muren at the Hall of Arms in the Military
-- Ward of Ironforge."), read when he hovers its row; nothing when it is not in the log.
function Game.questStory(id)
    local idx = Game.questLogIndex(id)
    if not idx then return nil end
    local ok, story = pcall(call, 'GetQuestLogQuestText', idx)
    return ok and str(story) or nil
end
-- QUEST-15b (ArthasForever2's Game/QuestTalk.lua T.abandon): abandoned by the client's own calls, C_QuestLog's where it
-- has them, else the old globals. Only inside his press. Whether it worked is the log's to say (2 s later).
function Game.abandonQuest(id)
    note('abandon', id)
    if rawget(_G, 'C_QuestLog') and C_QuestLog.SetAbandonQuest then
        call('C_QuestLog.SetSelectedQuest', id)
        call('C_QuestLog.SetAbandonQuest')
        call('C_QuestLog.AbandonQuest')
    else
        call('SelectQuestLogEntry', Game.questLogIndex(id))
        call('SetAbandonQuest')
        call('AbandonQuest')
    end
end
-- QUEST-15b: the client said no: the quest log opened at that quest (never in the gamepad interface style, OTHER-14f).
function Game.openQuestLogAt(id)
    if Game.gamepad() then return false end
    local idx = Game.questLogIndex(id)
    if not idx then return false end
    note('open quest log', id)
    if not call('QuestLog_OpenToQuest', idx) then
        local f = rawget(_G, 'QuestLogFrame')
        if f then call('ShowUIPanel', f) end
        call('QuestLog_SetSelection', idx)
    end
    return true
end

-------------------------------------------------------------------------------------------------- quest items
-- QUEST-06e: whether the game says an item is used (it has a spell of its own).
function Game.itemSpell(id)
    local s = call('C_Item.GetItemSpell', id)
    if s == nil then s = call('GetItemSpell', id) end
    return s ~= nil and s ~= false
end
-- BAG-06: the line a bag item's own tooltip shows when it begins a quest.
function Game.questStartText() return str(rawget(_G, 'ITEM_STARTS_QUEST')) or 'This Item Begins a Quest' end

-- QUEST-06o: what the game has him talking to ('QuestGiver', 'Gossip', both joined by '+', '' none; nil when the client
-- cannot say), and which windows show.
local function shown(name)
    local f = rawget(_G, name)
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return nil end
    local ok, v = pcall(f.IsShown, f)
    return ok and v and true or false
end
local function interactKinds()
    local PIM, E = rawget(_G, 'C_PlayerInteractionManager'), rawget(_G, 'Enum')
    local kinds = type(E) == 'table' and E.PlayerInteractionType
    if not (type(PIM) == 'table' and type(kinds) == 'table') then return nil end
    return PIM, kinds
end
function Game.talking()
    local PIM, kinds = interactKinds()
    if not (PIM and type(PIM.IsInteractingWithNpcOfType) == 'function') then return nil end
    local out = {}
    for _, k in ipairs({'QuestGiver', 'Gossip'}) do
        if kinds[k] ~= nil then
            local ok, yes = pcall(PIM.IsInteractingWithNpcOfType, kinds[k])
            if ok and yes == true then out[#out + 1] = k end
        end
    end
    return table.concat(out, '+')
end
function Game.talkState()
    local _, _, name = Game.npc()
    return {quest = shown('QuestFrame'), gossip = shown('GossipFrame'), talking = Game.talking(), npc = name,
            target = str((call('UnitName', 'target')))}
end
-- QUEST-06p: a stuck conversation ended: both windows closed and the game's talking cleared.
function Game.endTalk()
    note('end talk')
    pcall(call, 'CloseQuest')
    if not call('C_GossipInfo.CloseGossip') then call('CloseGossip') end
    local PIM, kinds = interactKinds()
    if PIM and type(PIM.ClearInteraction) == 'function' then
        for _, k in ipairs({'QuestGiver', 'Gossip'}) do
            if kinds[k] ~= nil then pcall(PIM.ClearInteraction, kinds[k]) end
        end
    end
end
