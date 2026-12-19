-- QuestTalk: quests turned in by themselves at their NPC, and a chain's next step taken there (RULES.md QUEST-06d,
-- 11-24: "go" for step 3). When he talks to an NPC:
--   * a quest of his that is done is picked from the NPC's list, handed in, and its reward taken: the biggest upgrade on
--     his spec's weights (Game/Value.lua P.rewardGain), else the one that sells for most;
--   * the next step of a chain (its earlier step turned in just now) is picked and accepted (QUEST-06d).
-- Any other quest is taken only when it is on his list: the route's, Go's, a failed quest's retry (QUEST-06d). Never while Shift is held (he talks for himself then), and never in
-- the gamepad interface style: the game's own quest window closes when a quest is taken, and there that has the game
-- block the next interaction in the addon's name (OTHER-14f). What it did is kept for Send debug.
local _, NS = ...
local G = NS.Game
local T = {}
NS.QuestTalk = T

T.LOG_KEEP = 20

-- QUEST-06n (11-25: "auto turn in and auto accept both each have an on/off switch"): the account's switches, on at first.
local function acct()
    local s = NS.store and NS.store:get('settings', 'account')
    return type(s) == 'table' and s or {}
end
function T.autoTurnIn() return acct().noAutoTurnIn ~= true end
function T.autoAccept() return acct().noAutoAccept ~= true end

function T.allowed()
    if G.call('IsShiftKeyDown') then return false, 'Shift held' end
    if G.gamepadUI and G.gamepadUI() then return false, 'gamepad style' end
    if G.call('InCombatLockdown') then return false, 'in combat' end
    return true
end

T.log = {}
function T.note(what, detail)
    T.log[#T.log + 1] = {at = G.now(), what = what, detail = detail}
    while #T.log > T.LOG_KEEP do table.remove(T.log, 1) end
    pcall(T.talk, 'ours: ' .. tostring(what), detail)                                   -- QUEST-06o
    T.watchStuck()                                                                       -- QUEST-06p
end

-- QUEST-06o (11-25: "some quest givers get stuck accepting quests ... a green circle forms at the npcs feet ... they won't
-- talk to you. it is not until i hit the todo button to move on does it free the npc up"; his report came after a reload,
-- which had emptied the record of that conversation): each step of a conversation with an NPC, the game's own and the
-- addon's quest calls, with the windows showing after it, what the game has him talking to, his target and interact
-- target; kept over reloads (Store.LOGS.npcTalk). Nearby steps (a red error line, a target change, a block) only within
-- T.NEAR seconds of a conversation step; a big-button press within T.PRESS_NEAR.
T.NEAR = 20                 -- seconds (ours)
T.PRESS_NEAR = 120          -- seconds (ours)
T.lastTalk = -1e9
local function shown(name)
    local f = rawget(_G, name)
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return nil end
    local ok, v = pcall(f.IsShown, f)
    return ok and v and true or false
end
-- What the game has him talking to: the interaction kinds it says are open ('' none; nil when the client cannot say).
function T.talking()
    local PIM = rawget(_G, 'C_PlayerInteractionManager')
    local E = rawget(_G, 'Enum')
    local kinds = type(E) == 'table' and E.PlayerInteractionType
    if not (type(PIM) == 'table' and type(PIM.IsInteractingWithNpcOfType) == 'function' and type(kinds) == 'table') then
        return nil
    end
    local out = {}
    for _, k in ipairs({'QuestGiver', 'Gossip'}) do
        if kinds[k] ~= nil then
            local ok, yes = pcall(PIM.IsInteractingWithNpcOfType, kinds[k])
            if ok and yes == true then out[#out + 1] = k end
        end
    end
    return table.concat(out, '+')
end
local function nameOf(unit)
    local n = G.call('UnitName', unit)
    if n == nil then return nil end
    if G.secret(n) then return '(secret)' end                                           -- OTHER-14n
    return tostring(n)
end
function T.state()
    return {quest = shown('QuestFrame'), gossip = shown('GossipFrame'), talking = T.talking(),
        npc = nameOf('npc'), soft = nameOf('softinteract'), target = nameOf('target')}
end
-- near: a step kept only close to a conversation, and not counted as one.
function T.talk(what, detail, near)
    if near and G.clock() - T.lastTalk > (near == 'press' and T.PRESS_NEAR or T.NEAR) then return false end
    if not near then T.lastTalk = G.clock() end
    if not NS.store then return false end
    local e = T.state()
    e.what = tostring(what)
    if detail ~= nil then e.detail = G.secret(detail) and '(secret)' or tostring(detail):sub(1, 90) end
    pcall(NS.store.append, NS.store, 'npcTalk', e)
    return true
end
function T.notePress(title) return T.talk('big button pressed', title, 'press') end
local function interactName(t)
    local E = rawget(_G, 'Enum')
    local kinds = type(E) == 'table' and type(E.PlayerInteractionType) == 'table' and E.PlayerInteractionType or {}
    for k, v in pairs(kinds) do if v == t then return k end end
    return tostring(t)
end
-- QUEST-06p: three seconds after one of the addon's quest calls, the game still has him talking to an NPC while neither
-- its quest window nor its talk window shows: kept as stuck, the taint log switched on, and (11-27: "2. yes", after
-- Gubber Blump never sent Fruit of the Sea's page) the conversation closed by itself so his next click talks again.
T.STUCK_AFTER = 3           -- seconds (ours)
T.callSeq = 0
function T.watchStuck()
    T.callSeq = T.callSeq + 1
    local seq = T.callSeq
    if C_Timer and C_Timer.After then C_Timer.After(T.STUCK_AFTER, function() pcall(T.checkStuck, seq) end) end
end
function T.checkStuck(seq)
    if seq and seq ~= T.callSeq then return false end                    -- a later call checks for itself
    local st = T.state()
    if not (st.talking and st.talking ~= '' and not st.quest and not st.gossip) then return false end
    T.talk('stuck: the game has you talking with no window open', st.talking, nil)
    if NS.Debug and NS.Debug.taintLogOn then pcall(NS.Debug.taintLogOn) end            -- OTHER-14e
    T.unstick(st)
    return true
end
-- The stuck conversation ended: the quest and talk windows closed and the game's talking with the NPC cleared.
function T.unstick(st)
    pcall(G.call, 'CloseQuest')
    if not G.call('C_GossipInfo.CloseGossip') then G.call('CloseGossip') end
    local PIM, E = rawget(_G, 'C_PlayerInteractionManager'), rawget(_G, 'Enum')
    local kinds = type(E) == 'table' and E.PlayerInteractionType
    if type(PIM) == 'table' and type(PIM.ClearInteraction) == 'function' and type(kinds) == 'table' then
        for _, k in ipairs({'QuestGiver', 'Gossip'}) do
            if kinds[k] ~= nil then pcall(PIM.ClearInteraction, kinds[k]) end
        end
    end
    local after = T.state()
    T.talk('closed by the addon: it was stuck', after.talking ~= '' and ('still ' .. tostring(after.talking)) or 'ended', nil)
    local who = (st and st.npc and st.npc ~= '(secret)') and st.npc or (st and st.target) or 'That NPC'
    G.say(tostring(who) .. ' was stuck (talking, but no window opened): closed, so you can talk to them again. '
        .. 'Press To do or right-click them.')
end

-- The quests in his log that are done (the game's log, Game/Readers.lua), by id and by title.
local function doneInLog()
    local q = NS.store and NS.store:get('quests', G.charKey())
    local byId, byTitle = {}, {}
    for _, e in ipairs(type(q) == 'table' and q.quests or {}) do
        local done = e.complete
        if not done and #(e.objs or {}) > 0 then
            done = true
            for _, o in ipairs(e.objs) do if not o.done then done = false end end
        end
        if done then
            if tonumber(e.id) then byId[tonumber(e.id)] = true end
            if e.title then byTitle[NS.U.titleKey(e.title)] = true end                -- QUEST-21a
        end
    end
    return byId, byTitle
end

-- QUEST-06d (11-24: "yes, absoluetely accept the NEXT step immediately ... if i click on a person or npc that just happens
-- to also have a quest do not auto accept if its not on our list"): a chain's next step is a quest whose earlier step he
-- turned in just now (T.NEXT_WINDOW): any one of p1, all of pg with one of them just now, or the step naming it next.
-- (was: whenever its earlier step was ever done, which took an NPC's quest he only happened to talk to)
T.NEXT_WINDOW = 300         -- seconds after a turn-in its next step counts as "the next step" (ours)
T.turnedAt = {}             -- [quest id] = when he turned it in (this session)
function T.justTurnedIn(qid)
    local at = T.turnedAt[tonumber(qid) or -1]
    return at ~= nil and G.now() - at <= T.NEXT_WINDOW
end
function T.followUp(qid)
    local QD, D = NS.QData, NS.QuestsDone
    qid = tonumber(qid)
    local q = qid and QD and QD.loaded() and QD.quest(qid)
    if not (q and D) then return false end
    if D.done(qid) then return false end
    local done = D.set()
    -- QUEST-06m (11-24: "i think its trying to accept them too fast"): turned in just now is done, before the game's
    -- list of finished quests has caught up
    if q.p1 then for _, p in ipairs(q.p1) do if T.justTurnedIn(p) then return true end end end
    if q.pg and #q.pg > 0 then
        local all, recent = true, false
        for _, p in ipairs(q.pg) do
            if not (done[p] or T.justTurnedIn(p)) then all = false end
            if T.justTurnedIn(p) then recent = true end
        end
        if all and recent then return true end
    end
    for id in pairs(T.turnedAt) do                                        -- the step naming it next
        local e = T.justTurnedIn(id) and QD.quest(id)
        if e and tonumber(e.nx) == qid then return true end
    end
    return false
end
-- QUEST-25a: a failed quest's retry (abandoned, taken again) unless he gave it up.
function T.retry(qid)
    local f = NS.store and NS.store:get('questFails', G.charKey())
    local e = type(f) == 'table' and f[tonumber(qid) or -1]
    return type(e) == 'table' and (e.n or 0) > 0 and not e.giveUp or false
end
-- An offered quest known by its title only (the greeting's list): among the quests this NPC gives (QuestieDB's list for
-- it), never the whole book.
local function followUpByTitle(title)
    local QD = NS.QData
    if not (QD and QD.loaded() and title and NS.Readers and NS.Readers.npc) then return false end
    local npc = NS.Readers.npc()
    local row = npc and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
    for _, id in ipairs(type(row) == 'table' and type(row[8]) == 'table' and row[8] or {}) do
        local q = QD.quest(id)
        if q and NS.U.titleKey(q.n) == NS.U.titleKey(title) and T.followUp(id) then return true end      -- QUEST-21a
    end
    return false
end
-- QUEST-06d: what is taken at an NPC: the next step, else a quest on his list (the route's, Go's, a failed quest's retry).
function T.onList(qid)
    local R = NS.QuestRoute
    return T.followUp(qid) or T.routed(qid) or T.retry(qid)
        or (R ~= nil and R.savedForNext ~= nil and R.savedForNext(qid))               -- QUEST-06r: while he is here
        or (NS.Partner ~= nil and NS.Partner.has(qid))                         -- QUEST-13d: shared by his partner
end
function T.onListByTitle(title)
    local R = NS.QuestRoute
    if followUpByTitle(title) or (R and R.takesTitle(title)) then return true end
    if R and R.savedForNextTitle and R.savedForNextTitle(title) then return true end            -- QUEST-06r
    local QD = NS.QData
    if not (QD and QD.loaded() and NS.Readers and NS.Readers.npc) then return false end
    local npc = NS.Readers.npc()
    local row = npc and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
    for _, id in ipairs(type(row) == 'table' and type(row[8]) == 'table' and row[8] or {}) do
        local q = QD.quest(id)
        if q and NS.U.titleKey(q.n) == NS.U.titleKey(title) and T.retry(id) then return true end         -- QUEST-21a
    end
    return false
end

-- QUEST-07a: a quest the route takes.
function T.routed(qid) return NS.QuestRoute and NS.QuestRoute.takes(qid) or false end


-- The NPC's lists: a done quest of his first, else a chain's next step or a quest the route takes.
-- QUEST-21b (11-25, Llana in Astranaar: a vendor with no quest for him opens her shop at once): the NPC's own window
-- with no quest list first (a shop, lessons, a flight map, one quest's page) shows all it offers now. A list seen from
-- that NPC in the last T.LIST_FRESH seconds was checked then (his pick from it opens the shop or the page).
T.LIST_FRESH = 60
T.listAt = {}
local function listSeen()
    local npc = NS.Readers and NS.Readers.npc and NS.Readers.npc()
    if npc then T.listAt[npc] = G.clock() end
end
function T.directWindow(kind)
    if not (NS.QuestNotes and NS.Readers and NS.Readers.npc) then return nil end
    local npc, unitKind = NS.Readers.npc()
    if not npc or unitKind ~= 'Creature' then return nil end                 -- an item's, an object's, a player's
    local at = T.listAt[npc]
    if at and G.clock() - at < T.LIST_FRESH then return nil end
    local ids = {}
    if kind == 'detail' then
        local q = tonumber(G.call('GetQuestID'))
        if q and q > 0 then ids[1] = q end
    end
    return NS.QuestNotes.checkOffers(npc, ids, nil)
end

-- QUEST-06q (11-26: "just close the window after we pickup all the quests we want to pick up"): what was done at
-- this NPC a moment ago, and the window closed once nothing more is wanted there (the To do's other work there aside).
T.DONE_FOR = 15             -- seconds a take or hand-in counts for its window (ours)
function T.did()
    local npc = NS.Readers and NS.Readers.npc and NS.Readers.npc()
    T.doneHere = {npc = npc, at = G.clock()}
end
function T.wantsMoreHere(npc)
    local key = ':' .. tostring(npc)
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        local st = tostring(r.stop or '')
        if not r.grey and not tostring(r.kind or ''):find('^quest') and st:sub(-#key) == key then return true end
    end
    return false
end
function T.closeIfDone(kind)
    local d = T.doneHere
    if not d or G.clock() - d.at > T.DONE_FOR then return false end
    local npc = NS.Readers and NS.Readers.npc and NS.Readers.npc()
    if npc ~= d.npc then return false end
    if npc and T.wantsMoreHere(npc) then return false end
    T.doneHere = nil
    if kind == 'gossip' then
        if not G.call('C_GossipInfo.CloseGossip') then G.call('CloseGossip') end
    else
        G.call('CloseQuest')
    end
    T.note('closed: nothing more wanted here', npc)
    return true
end

function T.gossip()
    listSeen()                                                                 -- QUEST-21b
    -- QUEST-21: what this NPC offers, against what the route expected here (passive: Shift or a gamepad never stop it)
    local avail0 = G.call('C_GossipInfo.GetAvailableQuests')
    if NS.QuestNotes and NS.Readers and NS.Readers.npc then
        local ids = {}
        for _, a in ipairs(type(avail0) == 'table' and avail0 or {}) do if a.questID then ids[#ids + 1] = a.questID end end
        pcall(NS.QuestNotes.checkOffers, (NS.Readers.npc()), ids, nil)
    end
    local ok, why = T.allowed()
    if not ok then return nil, why end
    local byId = doneInLog()
    local active = T.autoTurnIn() and G.call('C_GossipInfo.GetActiveQuests') or nil              -- QUEST-06n
    for _, a in ipairs(type(active) == 'table' and active or {}) do
        local id = tonumber(a.questID)
        if id and (a.isComplete or byId[id]) then
            G.call('C_GossipInfo.SelectActiveQuest', id)
            T.note('turn in', a.title or id)
            T.did()                                                                   -- QUEST-06q
            return 'active'
        end
    end
    local avail = T.autoAccept() and G.call('C_GossipInfo.GetAvailableQuests') or nil            -- QUEST-06n
    for _, a in ipairs(type(avail) == 'table' and avail or {}) do
        if T.onList(a.questID) then                                               -- QUEST-06d: his list only
            G.call('C_GossipInfo.SelectAvailableQuest', a.questID)
            T.note('pick up', a.title or a.questID)
            T.did()                                                                   -- QUEST-06q
            return 'available'
        end
    end
    if T.closeIfDone('gossip') then return 'closed' end                               -- QUEST-06q
    return nil
end
function T.greeting()
    listSeen()                                                                 -- QUEST-21b
    if NS.QuestNotes and NS.Readers and NS.Readers.npc then                   -- QUEST-21
        local titles = {}
        for i = 1, (G.call('GetNumAvailableQuests') or 0) do titles[#titles + 1] = G.call('GetAvailableTitle', i) end
        pcall(NS.QuestNotes.checkOffers, (NS.Readers.npc()), nil, titles)
    end
    local ok, why = T.allowed()
    if not ok then return nil, why end
    local _, byTitle = doneInLog()
    for i = 1, (T.autoTurnIn() and G.call('GetNumActiveQuests') or 0) do                         -- QUEST-06n
        local title = G.call('GetActiveTitle', i)
        if title and byTitle[NS.U.titleKey(title)] then                             -- QUEST-21a
            G.call('SelectActiveQuest', i)
            T.note('turn in', title)
            T.did()                                                                   -- QUEST-06q
            return 'active'
        end
    end
    for i = 1, (T.autoAccept() and G.call('GetNumAvailableQuests') or 0) do                      -- QUEST-06n
        local title = G.call('GetAvailableTitle', i)
        if T.onListByTitle(title) then                                            -- QUEST-06d: his list only
            G.call('SelectAvailableQuest', i)
            T.note('pick up', title)
            T.did()                                                                   -- QUEST-06q
            return 'available'
        end
    end
    if T.closeIfDone('greeting') then return 'closed' end                             -- QUEST-06q
    return nil
end

-- A quest offered: taken only when it is on his list (QUEST-06d).
function T.detail()
    local ok, why = T.allowed()
    if not ok then return nil, why end
    if not T.autoAccept() then return nil, 'auto accept off' end                             -- QUEST-06n
    local id = G.call('GetQuestID')
    if T.onList(id) then                                                          -- QUEST-06d: his list only
        G.call('AcceptQuest')
        T.note('accept', id)
        T.did()                                                                       -- QUEST-06q
        return 'accepted'
    end
    if id then T.note('left: not on the list', id) end                           -- Send debug: why it was not taken
    return nil
end
-- A quest being handed in: completed when the game says it can be.
function T.progress()
    local ok, why = T.allowed()
    if not ok then return nil, why end
    if not T.autoTurnIn() then return nil, 'auto turn-in off' end                            -- QUEST-06n
    if G.call('IsQuestCompletable') then
        G.call('CompleteQuest')
        T.note('complete', G.call('GetQuestID'))
        return 'completed'
    end
    return nil
end

-- The reward: the biggest upgrade, else the most money. {index, gain, sell} per choice; returns the index.
function T.pick(choices)
    local best, bestGain
    for _, c in ipairs(choices) do
        if c.gain and c.gain > 0 and (not bestGain or c.gain > bestGain) then best, bestGain = c.index, c.gain end
    end
    if best then return best, 'upgrade' end
    local most, mostSell
    for _, c in ipairs(choices) do
        if not mostSell or (c.sell or 0) > mostSell then most, mostSell = c.index, c.sell or 0 end
    end
    return most or 1, 'money'
end
function T.choices()
    local out = {}
    for i = 1, (G.call('GetNumQuestChoices') or 0) do
        local link = G.call('GetQuestItemLink', 'choice', i)
        local info, sell = nil, 0
        if link then
            local r = {G.call('C_Item.GetItemInfo', link)}
            if #r == 0 then r = {G.call('GetItemInfo', link)} end
            sell = tonumber(r[11]) or 0
            info = {equip = r[9], req = tonumber(r[5]), ilvl = tonumber(r[4]), quality = tonumber(r[3]),
                class = tonumber(r[12]), sub = tonumber(r[13])}
        end
        local gain = nil
        if link and info and NS.Value and NS.Value.rewardGain then
            local okG, g = pcall(NS.Value.rewardGain, link, info)
            if okG then gain = g end
        end
        out[#out + 1] = {index = i, link = link, gain = gain, sell = sell}
    end
    return out
end
function T.complete()
    local ok, why = T.allowed()
    if not ok then return nil, why end
    if not T.autoTurnIn() then return nil, 'auto turn-in off' end                            -- QUEST-06n
    local n = G.call('GetNumQuestChoices') or 0
    local id = G.call('GetQuestID')
    if n <= 1 then
        G.call('GetQuestReward', n)
        T.note('reward', tostring(id) .. (n == 1 and ' (its one item)' or ''))
        return n
    end
    local list = T.choices()
    local pick, how = T.pick(list)
    G.call('GetQuestReward', pick)
    T.note('reward', tostring(id) .. ': choice ' .. pick .. ' (' .. how .. ')')
    return pick, how
end

-- QUEST-15b: the router's let-go. Abandoned by the client's own calls; still in the log 2 s later, the client said no:
-- the row says so and its next press opens the quest log at it (never in the gamepad interface style, OTHER-14f).
T.ABANDON_CHECK = 2
T.refused = {}
local function logIndex(qid)
    local idx = G.call('C_QuestLog.GetLogIndexForQuestID', qid) or G.call('GetQuestLogIndexByID', qid)
    return tonumber(idx)
end
local function inLog(qid) return logIndex(qid) ~= nil and logIndex(qid) > 0 end
function T.refusedAbandon(row)
    local st = row and row.steps and row.steps[1]
    return st and T.refused[tonumber(st.quest) or -1] or false
end
function T.abandon(row)
    local st = row and row.steps and row.steps[1]
    local qid = st and tonumber(st.quest)
    if not qid then return 'nothing', 'No quest to abandon' end
    if not inLog(qid) then return 'nothing', 'It is not in your log' end
    if T.refused[qid] then
        if G.gamepadUI and G.gamepadUI() then return 'skip', 'Abandon ' .. tostring(st.questTitle) .. ' in your quest log' end
        local idx = logIndex(qid)
        if not G.call('QuestLog_OpenToQuest', idx) then
            G.call('ShowUIPanel', rawget(_G, 'QuestLogFrame'))
            G.call('QuestLog_SetSelection', idx)
        end
        return 'shown', 'Your quest log is open at ' .. tostring(st.questTitle) .. ': abandon it there'
    end
    if C_QuestLog and C_QuestLog.SetAbandonQuest then
        G.call('C_QuestLog.SetSelectedQuest', qid)
        G.call('C_QuestLog.SetAbandonQuest')
        G.call('C_QuestLog.AbandonQuest')
    else
        G.call('SelectQuestLogEntry', logIndex(qid))
        G.call('SetAbandonQuest')
        G.call('AbandonQuest')
    end
    T.note('abandon', qid)
    local function check()
        if inLog(qid) then
            T.refused[qid] = true
            T.note('abandon refused', qid)
            if NS.Companion and NS.Companion.refresh then pcall(NS.Companion.refresh) end
        end
    end
    if C_Timer and C_Timer.After then C_Timer.After(T.ABANDON_CHECK, check) else check() end
    return 'acting', 'Abandoned ' .. tostring(st.questTitle)
end

-- QUEST-25a: a click gives up a quest that failed twice: never offered again.
function T.giveUp(row)
    local st = row and row.steps and row.steps[1]
    local qid = st and tonumber(st.quest)
    if not (qid and NS.store) then return 'nothing', 'No quest to give up' end
    local f = NS.U.copy(NS.store:get('questFails', G.charKey()) or {})
    local e = type(f[qid]) == 'table' and f[qid] or {n = 0}
    e.giveUp = true
    f[qid] = e
    NS.store:set('questFails', G.charKey(), f)
    T.note('give up', qid)
    return 'acting', 'Gave up ' .. tostring(st.questTitle) .. ': it is not offered again'
end

function T.debug() return {log = T.log} end

-- QUEST-06o: the game's own steps, kept before the addon acts on them (its calls follow in order)
for _, ev in ipairs({'GOSSIP_SHOW', 'GOSSIP_CLOSED', 'QUEST_GREETING', 'QUEST_DETAIL', 'QUEST_PROGRESS', 'QUEST_COMPLETE',
        'QUEST_FINISHED', 'QUEST_ACCEPTED', 'QUEST_ACCEPT_CONFIRM'}) do
    G.on(ev, function(event, a)
        if event == 'QUEST_DETAIL' then a = G.call('GetQuestID') end
        pcall(T.talk, event, a)
    end)
end
for _, ev in ipairs({'PLAYER_INTERACTION_MANAGER_FRAME_SHOW', 'PLAYER_INTERACTION_MANAGER_FRAME_HIDE'}) do
    G.on(ev, function(event, kind)
        local k = interactName(kind)
        if k == 'QuestGiver' or k == 'Gossip' then pcall(T.talk, event, k) else pcall(T.talk, event, k, 'near') end
    end)
end
G.on('UI_ERROR_MESSAGE', function(event, _, msg) pcall(T.talk, event, msg, 'near') end)
G.on('PLAYER_SOFT_INTERACT_CHANGED', function(event) pcall(T.talk, event, nameOf('softinteract'), 'near') end)
G.on('PLAYER_TARGET_CHANGED', function(event) pcall(T.talk, event, nameOf('target'), 'near') end)
G.on('ADDON_ACTION_BLOCKED', function(event, addon, fn) pcall(T.talk, event, tostring(addon) .. ' ' .. tostring(fn), 'near') end)
G.on('ADDON_ACTION_FORBIDDEN', function(event, addon, fn) pcall(T.talk, event, tostring(addon) .. ' ' .. tostring(fn), 'near') end)

G.on('QUEST_TURNED_IN', function(_, qid) if tonumber(qid) then T.turnedAt[tonumber(qid)] = G.now() end end)   -- QUEST-06d
G.on('GOSSIP_SHOW', function() pcall(T.gossip) end)
G.on('QUEST_GREETING', function() pcall(T.greeting) end)
G.on('QUEST_DETAIL', function() pcall(T.directWindow, 'detail'); pcall(T.detail) end)      -- QUEST-21b
G.on('MERCHANT_SHOW', function() pcall(T.directWindow, 'shop') end)
G.on('TRAINER_SHOW', function() pcall(T.directWindow, 'lessons') end)
G.on('TAXIMAP_OPENED', function() pcall(T.directWindow, 'flights') end)
G.on('QUEST_PROGRESS', function() pcall(T.progress) end)
G.on('QUEST_COMPLETE', function() pcall(T.complete) end)
