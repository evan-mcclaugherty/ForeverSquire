-- QuestsDone: each character's finished quests, read from the game at login and kept for the account (RULES.md
-- QUEST-05b), so availability, chains and the story ledger know what each character has done. A turn-in adds its quest
-- at once. Which client call answers is kept ("via"), to learn what Forever's client offers: the modern list, the
-- classic table, or one question a quest over the quest data.
local _, NS = ...
local G = NS.Game
local D = {}
NS.QuestsDone = D

D.READ_DELAY = 3          -- seconds after login (the game's list can be late)

function D.all()
    if type(ArthasForever2DB) ~= 'table' then return {} end
    if type(ArthasForever2DB.questsDone) ~= 'table' then ArthasForever2DB.questsDone = {} end
    return ArthasForever2DB.questsDone
end
local sets = {}             -- [char] = {rec = the record it was made from, set}
function D.set(char)
    char = char or G.charKey()
    local rec = D.all()[char]
    local c = sets[char]
    if c and c.rec == rec and (type(rec) ~= 'table' or c.n == #(rec.ids or {})) then return c.set end
    local s = {}
    for _, id in ipairs(type(rec) == 'table' and rec.ids or {}) do s[id] = true end
    sets[char] = {rec = rec, set = s, n = type(rec) == 'table' and #(rec.ids or {}) or 0}
    return s
end
function D.done(qid, char) return D.set(char)[tonumber(qid)] == true end

-- QUEST-17c: the account's story ledger. A story is experienced once any of his characters has finished its finale; one
-- nobody has finished that this character has outgrown (his level past its finale's full-experience window, QUEST-17e)
-- is left for the next character through. {finished, total, left = {{zone, finale, level, new}} lowest first}.
function D.ledger(level, window)
    local QD = NS.QData
    if not (QD and QD.loaded()) then return nil end
    local all = D.all()
    local finishedBy = {}
    for char in pairs(all) do
        for id in pairs(D.set(char)) do finishedBy[id] = true end
    end
    local out = {finished = 0, total = 0, left = {}}
    for _, st in ipairs(QD.allStories()) do
        out.total = out.total + 1
        local fin = QD.quest(st.finale)
        if finishedBy[st.finale] then
            out.finished = out.finished + 1
        elseif fin and fin.l and level and level > fin.l + (window or 0) then
            local z = QD.zone(st.zone)
            out.left[#out.left + 1] = {zone = z and z.name or st.zone, finale = fin.n, level = fin.l, new = QD.isNew(st.finale) or nil}
        end
    end
    table.sort(out.left, function(a, b) return (a.level or 0) < (b.level or 0) end)
    return out
end

function D.read()
    local list, via = {}, nil
    local ids = G.call('C_QuestLog.GetAllCompletedQuestIDs')
    if type(ids) == 'table' and #ids > 0 then
        for _, id in ipairs(ids) do if tonumber(id) then list[#list + 1] = tonumber(id) end end
        via = 'GetAllCompletedQuestIDs'
    else
        local t = G.call('GetQuestsCompleted')
        if type(t) == 'table' then
            for id, v in pairs(t) do if v and tonumber(id) then list[#list + 1] = tonumber(id) end end
            if #list > 0 then via = 'GetQuestsCompleted' end
        end
    end
    if #list == 0 and NS.QuestieData and NS.QuestieData.quests then
        for id in pairs(NS.QuestieData.quests) do
            if G.call('C_QuestLog.IsQuestFlaggedCompleted', id) then list[#list + 1] = id end
        end
        if #list > 0 then via = 'IsQuestFlaggedCompleted' end
    end
    if #list == 0 then return nil end                     -- nothing answered: what was kept stands
    table.sort(list)
    local char = G.charKey()
    D.all()[char] = {at = G.now(), n = #list, ids = list, via = via}
    sets[char] = nil
    return #list
end
function D.add(qid)
    qid = tonumber(qid)
    if not qid then return end
    local char = G.charKey()
    local rec = D.all()[char]
    if type(rec) ~= 'table' then rec = {at = G.now(), n = 0, ids = {}}; D.all()[char] = rec end
    if D.set(char)[qid] then return end
    rec.ids[#rec.ids + 1] = qid
    rec.n = #rec.ids                                       -- the set is made again at its next look (its count moved)
end

-- The story ledger's first read-out: this character's stories begun or finished, for Send debug.
function D.storyProgress(char)
    local QD = NS.QData
    if not (QD and QD.loaded()) then return nil end
    local done = D.set(char)
    local out = {}
    for _, st in ipairs(QD.allStories()) do
        local n = 0
        for _, q in ipairs(st.steps) do if done[q] then n = n + 1 end end
        if n > 0 then
            local z = QD.zone(st.zone)
            local fin = QD.quest(st.finale)
            out[#out + 1] = {zone = z and z.name or st.zone, finale = fin and fin.n, done = n, steps = #st.steps,
                finished = done[st.finale] or nil, new = QD.isNew(st.finale) or nil}
        end
    end
    table.sort(out, function(a, b) return tostring(a.zone) < tostring(b.zone) end)
    return out
end
function D.debug()
    local rec = D.all()[G.charKey()]
    return {counts = NS.QData and NS.QData.counts(), done = type(rec) == 'table' and rec.n or nil,
        via = type(rec) == 'table' and rec.via or nil, stories = D.storyProgress()}
end

G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.After then C_Timer.After(D.READ_DELAY, function() pcall(D.read) end) else pcall(D.read) end
end)
G.on('QUEST_TURNED_IN', function(_, qid) D.add(qid) end)
