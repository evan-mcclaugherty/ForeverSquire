-- QuestWatch: the game's own quest list emptied once the addon shows his quests (RULES.md QUEST-18a, 11-24: "3. yes" to
-- un-watching his quests and turning off auto-watch so the game's quest list goes empty). The list only shows watched
-- quests: every one is un-watched and the game's automatic watching (on accepting, and on progress where the client
-- has that) is turned off. No game frame is hidden or moved (Forever's client is strict about the game's own frames).
-- What the game had (its settings and the quests watched) is kept the first time, and Settings' switch puts it back.
-- Never in combat. Which calls this client answers is kept for Send debug, to learn what Forever offers.
local _, NS = ...
local G = NS.Game
local W = {}
NS.QuestWatch = W

W.DELAY = 2                  -- seconds after login, and after a quest change, before the list is looked at
W.CVARS = {'autoQuestWatch', 'autoQuestProgress'}

local function account()
    local s = NS.store and NS.store:get('settings', 'account')
    return type(s) == 'table' and s or {}
end
-- The game's list is shown again only when he asked for it in Settings.
function W.wanted() return account().gameQuestList == true end

local function saved()
    if type(ArthasForever2DB) ~= 'table' then return nil end
    if type(ArthasForever2DB.questWatch) ~= 'table' then ArthasForever2DB.questWatch = {} end
    return ArthasForever2DB.questWatch
end

-- The quests the game watches now: {quest id or log index, ...} and which calls answered.
function W.watched()
    local out, via = {}, nil
    local n = G.call('C_QuestLog.GetNumQuestWatches')
    if type(n) == 'number' then
        via = 'C_QuestLog'
        for i = 1, n do
            local id = G.call('C_QuestLog.GetQuestIDForQuestWatchIndex', i)
            if id then out[#out + 1] = id end
        end
        return out, via
    end
    n = G.call('GetNumQuestWatches')
    if type(n) == 'number' then
        via = 'classic'
        for i = 1, n do
            local idx = G.call('GetQuestIndexForWatch', i)
            local id = idx and select(8, G.call('GetQuestLogTitle', idx))
            if idx then out[#out + 1] = id or idx end
        end
    end
    return out, via
end

local function unwatch(id)
    if C_QuestLog and type(C_QuestLog.RemoveQuestWatch) == 'function' then G.call('C_QuestLog.RemoveQuestWatch', id); return true end
    local idx = G.call('C_QuestLog.GetLogIndexForQuestID', id) or (G.call('GetQuestLogIndexByID', id))
    if idx then G.call('RemoveQuestWatch', idx); return true end
    return false
end
local function watch(id)
    if C_QuestLog and type(C_QuestLog.AddQuestWatch) == 'function' then G.call('C_QuestLog.AddQuestWatch', id); return true end
    local idx = G.call('C_QuestLog.GetLogIndexForQuestID', id) or (G.call('GetQuestLogIndexByID', id))
    if idx then G.call('AddQuestWatch', idx); return true end
    return false
end

-- Empty the list: keep what the game had (once), auto-watch off, every watched quest un-watched.
function W.empty()
    if W.wanted() or G.call('InCombatLockdown') then return false end
    local s = saved()
    if not s then return false end
    if not s.kept then
        s.cvars = {}
        for _, c in ipairs(W.CVARS) do s.cvars[c] = G.call('GetCVar', c) end
        s.quests = (W.watched())
        s.kept = G.now()
    end
    for _, c in ipairs(W.CVARS) do
        if G.call('GetCVar', c) ~= nil and G.call('GetCVar', c) ~= '0' then G.call('SetCVar', c, '0') end
    end
    local list, via = W.watched()
    for i = #list, 1, -1 do unwatch(list[i]) end
    local after = W.watched()
    s.last = {at = G.now(), via = via, before = #list, after = #after, cvars = {}}
    for _, c in ipairs(W.CVARS) do s.last.cvars[c] = G.call('GetCVar', c) end
    return #after == 0
end

-- Put back what the game had: its settings and the quests it watched that are still in the log.
function W.restore()
    if G.call('InCombatLockdown') then return false end
    local s = saved()
    if not (s and s.kept) then return false end
    for c, v in pairs(s.cvars or {}) do
        if v ~= nil then G.call('SetCVar', c, v) end
    end
    for _, id in ipairs(s.quests or {}) do watch(id) end
    s.kept, s.cvars, s.quests = nil, nil, nil
    s.last = {at = G.now(), restored = true}
    return true
end

function W.apply()
    if W.wanted() then return W.restore() end
    return W.empty()
end
function W.soon(delay)
    if W.pending then return end
    W.pending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or W.DELAY, function() W.pending = false; pcall(W.apply) end)
    else
        W.pending = false
        pcall(W.apply)
    end
end
function W.debug()
    local s = saved() or {}
    local list, via = W.watched()
    return {hidden = not W.wanted(), watchedNow = #list, via = via, kept = s.kept, keptQuests = s.quests and #s.quests,
        keptCvars = s.cvars, last = s.last}
end

G.on('PLAYER_LOGIN', function() W.soon() end)
G.on('QUEST_ACCEPTED', function() W.soon() end)
G.on('QUEST_WATCH_LIST_CHANGED', function() if not W.wanted() then W.soon() end end)
G.on('QUEST_WATCH_UPDATE', function() if not W.wanted() then W.soon() end end)
G.on('PLAYER_REGEN_ENABLED', function() if not W.pending and not W.wanted() and #(W.watched()) > 0 then W.soon(1) end end)
