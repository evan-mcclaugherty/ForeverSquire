-- QuestRewards: each quest's rewards, read from the game and acted on (RULES.md QUEST-08; 11-24: "that's fine we can just
-- read the rewards and act on it then for upgrade or for vendor").
--   * Read once a quest: from his quest log (its entry selected a moment, the log's own selection put back; never while
--     the quest log is open on his screen) and from the window when a quest is offered (QUEST_DETAIL).
--   * Weighed on his spec's weights as the turn-in weighs them (Game/Value.lua P.rewardGain): the pick is the biggest
--     upgrade, else the one that sells for most (QUEST-06d takes it at the turn-in; the turn-in row names it), and each
--     slot a reward would fill as an upgrade within 2 levels (the gear finder leaves that slot alone, Rules/Gear.lua).
-- The 'questRewards' fact, per character: {[quest id] = {choices = {links}, fixed = {links}, via, pick = {name, how,
-- gain, sell}, slots = {[slot] = gain}, level}}.
local _, NS = ...
local G = NS.Game
local QR = {}
NS.QuestRewards = QR

QR.AHEAD = 2                -- QUEST-08: levels over him a reward may fill a slot the gear finder then leaves alone
QR.TRIES = 3                -- reads of a quest whose items the client has not loaded yet

local S = {tries = {}, err = nil}
QR.state = S

local function store() return NS.store end
local function me() return G.charKey() end

local function itemInfo(link)
    local r = {G.call('C_Item.GetItemInfo', link)}
    if #r == 0 or r[1] == nil then r = {G.call('GetItemInfo', link)} end
    if r[1] == nil then
        local id = NS.U.itemId(link)
        if id then G.call('C_Item.RequestLoadItemDataByID', id) end
        return nil
    end
    return {name = r[1], equip = r[9], req = tonumber(r[5]), ilvl = tonumber(r[4]), quality = tonumber(r[3]),
        class = tonumber(r[12]), sub = tonumber(r[13]), sell = tonumber(r[11]) or 0}
end

-- The pick and the slots of a quest's rewards, on his weights now; nil when an item is not loaded yet.
function QR.weigh(rec, questLevel)
    local V = NS.Value
    local best, bestGain, most, mostSell
    local slots = {}
    for _, link in ipairs(rec.choices or {}) do
        local info = itemInfo(link)
        if not info then return nil end
        local gain = V and V.rewardGain and select(2, pcall(V.rewardGain, link, info)) or nil
        if type(gain) == 'number' and gain > 0 and (not bestGain or gain > bestGain) then best, bestGain = info, gain end
        if not mostSell or info.sell > mostSell then most, mostSell = info, info.sell end
        -- QUEST-08: a slot it fills as an upgrade, up to QR.AHEAD levels over him
        local ahead = V and V.rewardGain and select(2, pcall(V.rewardGain, link, info, QR.AHEAD)) or nil
        local sl = V and V.EQUIP_SLOTS and info.equip and V.EQUIP_SLOTS[info.equip]
        if type(ahead) == 'number' and ahead > 0 and sl then
            for _, s in ipairs(sl) do slots[s] = math.max(slots[s] or 0, ahead) end
        end
    end
    local pick
    if best then pick = {name = best.name, how = 'upgrade', gain = bestGain}
    elseif most and #(rec.choices or {}) > 0 then pick = {name = most.name, how = 'sell', sell = mostSell} end
    return pick, slots
end

local function logIndex(qid)
    return G.call('C_QuestLog.GetLogIndexForQuestID', qid) or G.call('GetQuestLogIndexByID', qid)
end
local function logOpen()
    local f = rawget(_G, 'QuestLogFrame')
    return f and f.IsShown and f:IsShown() or false
end

-- Read the rewards of the quests in his log not read yet (or whose items were not loaded), and weigh them all again.
function QR.readLog()
    local s = store()
    if not s then return end
    local log = s:get('quests', me())
    local all = NS.U.copy(s:get('questRewards', me()) or {})
    local inLog = {}
    local todo = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        local id = tonumber(e.id)
        if id then
            inLog[id] = e
            if not all[id] then todo[#todo + 1] = id end
        end
    end
    local changed = false
    -- read only where the game has the reward calls; select the classic way where it can, else the modern one, and put
    -- back his own selection either way
    local classic = type(rawget(_G, 'SelectQuestLogEntry')) == 'function'
    local readable = type(rawget(_G, 'GetNumQuestLogChoices')) == 'function'
    if #todo > 0 and readable and not logOpen() and not G.call('InCombatLockdown') then
        local prev = classic and G.call('GetQuestLogSelection') or G.call('C_QuestLog.GetSelectedQuest')
        for _, id in ipairs(todo) do
            local idx = logIndex(id)
            if idx then
                if classic then G.call('SelectQuestLogEntry', idx) else G.call('C_QuestLog.SetSelectedQuest', id) end
                local rec = {choices = {}, fixed = {}, via = 'log'}
                for i = 1, tonumber((G.call('GetNumQuestLogChoices', id))) or 0 do
                    local link = G.call('GetQuestLogItemLink', 'choice', i)
                    if link then rec.choices[#rec.choices + 1] = link end
                end
                for i = 1, tonumber((G.call('GetNumQuestLogRewards', id))) or 0 do
                    local link = G.call('GetQuestLogItemLink', 'reward', i)
                    if link then rec.fixed[#rec.fixed + 1] = link end
                end
                all[id], changed = rec, true
            end
        end
        if tonumber(prev) then                                                        -- his own selection, none too
            if classic then G.call('SelectQuestLogEntry', tonumber(prev)) else G.call('C_QuestLog.SetSelectedQuest', tonumber(prev)) end
        end
    end
    -- weighed again (his level and gear move); a quest left his log is forgotten
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local pending = false
    for id, rec in pairs(all) do
        if not inLog[id] then
            all[id], changed = nil, true
        elseif type(rec) == 'table' then
            local pick, slots = QR.weigh(rec)
            if pick == nil and slots == nil and #(rec.choices or {}) > 0 then
                pending = true
            else
                local q = NS.QData and NS.QData.quest(id)
                local new = {choices = rec.choices, fixed = rec.fixed, via = rec.via, pick = pick, slots = slots,
                    level = q and q.l or tonumber(inLog[id].level), at = rec.at or G.now()}
                if not NS.U.deepEqual or not NS.U.deepEqual(new, rec) then all[id], changed = new, true end
            end
        end
    end
    if changed then s:set('questRewards', me(), all) end
    if pending then
        S.tries.log = (S.tries.log or 0) + 1
        if S.tries.log <= QR.TRIES and C_Timer and C_Timer.After then C_Timer.After(2, function() pcall(QR.readLog) end) end
    else
        S.tries.log = 0
    end
    S.level = level
end

-- QUEST-08: the window offering a quest: its choices read there too.
function QR.fromWindow()
    local id = tonumber((G.call('GetQuestID')))
    local s = store()
    if not (id and s) then return end
    local rec = {choices = {}, fixed = {}, via = 'offer'}
    for i = 1, tonumber((G.call('GetNumQuestChoices'))) or 0 do
        local link = G.call('GetQuestItemLink', 'choice', i)
        if link then rec.choices[#rec.choices + 1] = link end
    end
    for i = 1, tonumber((G.call('GetNumQuestRewards'))) or 0 do
        local link = G.call('GetQuestItemLink', 'reward', i)
        if link then rec.fixed[#rec.fixed + 1] = link end
    end
    S.offered = {id = id, rec = rec, at = G.now()}
end

QR.pending = false
function QR.soon(delay)
    if QR.pending then return end
    QR.pending = true
    local function run()
        QR.pending = false
        local ok, err = pcall(QR.readLog)
        if not ok then S.err = tostring(err) end
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay or 2, run) else run() end
end

function QR.debug()
    local s = store()
    local all = s and s:get('questRewards', me()) or {}
    local out = {}
    for id, rec in pairs(type(all) == 'table' and all or {}) do
        out[#out + 1] = {id = id, n = #(rec.choices or {}), fixed = #(rec.fixed or {}), via = rec.via,
            pick = rec.pick and (tostring(rec.pick.name) .. ' (' .. tostring(rec.pick.how) .. ')') or nil}
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return {list = out, err = S.err, offered = S.offered and S.offered.id or nil}
end

G.on('QUEST_DETAIL', function() pcall(QR.fromWindow) end)
for _, e in ipairs({'QUEST_ACCEPTED', 'PLAYER_LEVEL_UP', 'PLAYER_EQUIPMENT_CHANGED'}) do G.on(e, function() QR.soon(2) end) end
G.on('PLAYER_LOGIN', function() QR.soon(8) end)
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(st)
    st:onChange(function(kind) if kind == 'quests' then QR.soon(2) end end)
end)
