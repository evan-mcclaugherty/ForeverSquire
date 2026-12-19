-- QuestNotes: what he meets that the quest data did not say (RULES.md QUEST-21..23; 11-24: "i have a feeling i'm going to
-- run into a lot of quest givers... that don't have quests ... is there an easy way we can set up an in game solution for
-- just 'Not here', and it gets logged, and then after the next reload or log or something then all of the quest
-- problems get sent to you?"; "1. yes. 2. yes."):
--   * not offered (QUEST-21): at a giver's window, a quest the route expected there that the NPC does not offer is left
--     out for this character (until he levels), noted with what the NPC did offer;
--   * not here (QUEST-22): his right-click on a quest row whose NPC is not standing there; the NPC is left out for an
--     hour, for everyone on the account (shared through the desktop app, DATA-14a);
--   * every note is a fact 'questNote' the desktop app sends with its shared discoveries (forever/sync.py), read with
--     python quest_notes.py (QUEST-23): no Send debug.
local _, NS = ...
local G, U = NS.Game, NS.U
local N = {}
NS.QuestNotes = N

NS.Store.KINDS.notHere = 'npc id'          -- QUEST-22: {at, by}: an NPC marked not there
NS.Store.KINDS.notOffered = 'character'    -- QUEST-21: {[quest id] = {at, lvl, npc}}
NS.Store.KINDS.questNote = 'note id'       -- QUEST-23: one note: {kind, at, char, level, map, x, y, quest, npc, ...}
NS.Store.KINDS.learnedCrumb = 'quest id'   -- QUEST-21c: {to, at, by}: a breadcrumb the game showed us (the account's)

N.HOUR = 3600               -- QUEST-22: how long an NPC marked not here stays left out (ours)
N.KEEP = 200                -- notes kept (ours)

function N.isNotHere(npc, now)
    local r = NS.store and NS.store:get('notHere', tonumber(npc))
    return U.notHereLive(r, now or G.now())                                                   -- QUEST-22a, QUEST-22c
end
-- QUEST-22c: how many times this NPC was missed (a mark within the week before counts), for the next mark.
N.WEEK = 7 * 86400
function N.missedBefore(npc, now)
    local old = NS.store and NS.store:get('notHere', tonumber(npc))
    if type(old) ~= 'table' or (now - (tonumber(old.at) or 0)) > N.WEEK then return 0 end
    return tonumber(old.n) or 1
end
-- QUEST-22c: an NPC marked not here whose nameplate he sees is back: the mark is cleared and said once.
function N.seenBack(units, npcOf)
    for unit in pairs(units or {}) do
        local npc = npcOf(unit)
        local r = npc and NS.store:get('notHere', npc)
        if type(r) == 'table' then
            NS.store:forget('notHere', npc)
            N.note('back', {npc = npc})
            G.say(tostring(G.call('UnitName', unit) or 'A quest giver') .. ' is here after all: their quests are on the list again.')
            if NS.QuestRoute and NS.QuestRoute.soon then NS.QuestRoute.soon(0.1) end
        end
    end
end

-- QUEST-22a (11-24, his partner sent to Alonso on the Talondeep Path at 17:55 and again at 18:36: "Quest giver not here" for
-- the 2nd time, no right-click made, her game in gamepad style): at the giver's spot of the row the arrow follows, with
-- nameplates showing other NPCs but never that one's for N.ABSENT_FOR seconds, it is marked not here; again within a
-- day, for a day.
N.ABSENT_NEAR = 15          -- yards from its spot (ours)
N.ABSENT_FOR = 10           -- seconds unseen (ours)
N.DAY = 86400
N.absent = nil
function N.markAbsent(npc, name, qid)
    local now = G.now()
    local n = N.missedBefore(npc, now) + 1                                                        -- QUEST-22c
    NS.store:set('notHere', npc, {at = now, by = G.charKey(), n = n, auto = true, keep = N.DAY})
    N.note('notHere', {quest = qid, npc = npc, auto = true, n = n})
    G.say(tostring(name or 'That quest giver') .. ' is not here: left out ' .. (n >= 2 and 'until you see them (missing twice)'
        or 'for a day') .. '. Right-click their row if they come back.')
    if NS.QuestRoute and NS.QuestRoute.soon then NS.QuestRoute.soon(0.1) end
end
function N.absentTick()
    if G.inCombat() or G.flying() then N.absent = nil; return end
    local C, PL = NS.Companion, NS.Plates
    local row = C and C.state and C.state.following
    local npc
    if row and (row.kind == 'quest-pickup' or row.kind == 'quest-turnin') and row.place and not row.grey then
        for _, s in ipairs(row.steps or {}) do npc = npc or tonumber(s.giverNpc) end
    end
    local d = npc and NS.Pos and NS.Arrow and NS.Arrow.locate and NS.Pos.distance(NS.Pos.read(), NS.Arrow.locate(row.place))
    if PL and PL.units and PL.npcOf then pcall(N.seenBack, PL.units, PL.npcOf) end            -- QUEST-22c
    if not (npc and d and d <= N.ABSENT_NEAR and PL and PL.units) or N.isNotHere(npc) then N.absent = nil; return end
    local a = N.absent
    if not (a and a.npc == npc) then a = {npc = npc, since = G.clock(), sawAny = false}; N.absent = a end
    for unit in pairs(PL.units) do
        a.sawAny = true
        if PL.npcOf(unit) == npc then N.absent = nil; return end                 -- there after all
    end
    if a.sawAny and G.clock() - a.since >= N.ABSENT_FOR then
        N.absent = nil
        local st = row.steps and row.steps[1] or {}
        N.markAbsent(npc, row.placeName, tonumber(st.quest))
    end
end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() pcall(N.absentTick) end) end
function N.isNotOffered(qid, char)
    local t = NS.store and NS.store:get('notOffered', char or G.charKey())
    local e = type(t) == 'table' and t[tonumber(qid)]
    if not e then return false end
    local lvl = tonumber(G.call('UnitLevel', 'player'))
    return not (lvl and e.lvl and lvl > e.lvl)                -- a level later, asked again
end

local function round(v) return v and math.floor(v * 1000 + 0.5) / 1000 or nil end
function N.note(kind, fields)
    if not NS.store then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    local at = G.now()
    local e = {kind = kind, at = at, char = G.charKey(), level = G.call('UnitLevel', 'player'), map = here.map,
        x = round(here.x), y = round(here.y), zone = here.zone, sub = here.sub, version = NS.VERSION}
    for k, v in pairs(fields or {}) do e[k] = v end
    local key = tostring(at) .. ':' .. tostring(kind) .. ':' .. tostring(fields and fields.quest or fields and fields.npc or '')
    NS.store:set('questNote', key, e)
    N.trim()
    return key
end
function N.trim()
    local all = NS.store and NS.store.db.facts.questNote
    if type(all) ~= 'table' then return end
    local keys = {}
    for k, r in pairs(all) do keys[#keys + 1] = {k = k, at = type(r) == 'table' and r.v and r.v.at or 0} end
    if #keys <= N.KEEP then return end
    table.sort(keys, function(a, b) return a.at < b.at end)
    for i = 1, #keys - N.KEEP do NS.store:forget('questNote', keys[i].k) end
end

-- QUEST-22: his right-click on a pickup's or a turn-in's row: its NPC is not there.
function N.npcOfRow(row)
    local st = row and row.steps and row.steps[1]
    local qid = st and tonumber(st.quest)
    if not qid then return nil end
    if row.kind == 'quest-pickup' then
        local r = NS.store and NS.store:get('questRoute', G.charKey())
        for _, e in ipairs(type(r) == 'table' and r.take or {}) do if e.id == qid then return e.npc, qid end end
        return tonumber(st.giverNpc), qid                                       -- Go's, a partner's, a retry's giver
    end
    local q = NS.QData and NS.QData.quest(qid)
    return q and q.fn and q.fn[1] or nil, qid
end
function N.notHereRow(row)
    if not (row and (row.kind == 'quest-pickup' or row.kind == 'quest-turnin')) then return false end
    local npc, qid = N.npcOfRow(row)
    if not npc then G.say('Not here: this quest\'s NPC is not known, nothing marked.'); return false end
    local now = G.now()
    -- QUEST-22c (11-27): his click marks the NPC for a day; missed a second time, until he sees it again
    local n = N.missedBefore(npc, now) + 1
    NS.store:set('notHere', npc, {at = now, by = G.charKey(), n = n, keep = N.DAY})
    local st = row.steps and row.steps[1] or {}
    N.note('notHere', {quest = qid, npc = npc, title = st.questTitle, row = row.title, kindOfRow = row.kind, n = n})
    row.grey = 'Not here: marked'                                         -- greyed in place at once (rows never vanish)
    G.say('Not here: ' .. tostring(row.placeName or 'that NPC') .. ' is left out ' .. (n >= 2 and 'until you see them again'
        or 'for a day') .. ', and noted for the quest data. Right-click the row if they come back.')
    if NS.QuestRoute and NS.QuestRoute.soon then NS.QuestRoute.soon(0.1) end
    return true
end

-- QUEST-22c: his "They're back": the mark comes off.
function N.backRow(row)
    local npc = N.npcOfRow(row)
    if not (npc and NS.store:get('notHere', npc)) then return false end
    NS.store:forget('notHere', npc)
    N.note('back', {npc = npc, row = row.title})
    G.say(tostring(row.placeName or 'That NPC') .. ': marked here again; their quests are on the list.')
    if NS.QuestRoute and NS.QuestRoute.soon then NS.QuestRoute.soon(0.1) end
    return true
end

-- QUEST-21c (11-25, Llana: "we need to know why our recordsd are wrong and make sure no other quest in our data base has
-- the same conditions"): a breadcrumb QuestieDB does not mark, learned from the game's refusal. The quests he has taken
-- or done; the one quest a "speak with" quest would lead to that he holds, else nil.
local function held(char)
    char = char or G.charKey()
    local done = NS.QuestsDone and NS.QuestsDone.set(char) or {}
    local inLog = {}
    local ql = NS.store and NS.store:get('quests', char)
    for _, e in ipairs(type(ql) == 'table' and ql.quests or {}) do if tonumber(e.id) then inLog[tonumber(e.id)] = true end end
    return done, inLog
end
local function asksNothing(q)
    local function any(t) return type(t) == 'table' and next(t) ~= nil end
    return not (any(q.k) or any(q.o) or any(q.i) or any(q.kc) or q.tr ~= nil)
end
function N.crumbTarget(qid)
    local QD = NS.QData
    local q = QD and QD.loaded() and QD.quest(qid)
    if not q or q.bf or not asksNothing(q) then return nil end
    local done, inLog = held()
    local hit
    for _, f in ipairs(q.fn or {}) do
        local row = NS.QuestieData and NS.QuestieData.npcs and NS.QuestieData.npcs[f]
        for _, t in ipairs(type(row) == 'table' and type(row[8]) == 'table' and row[8] or {}) do
            if t ~= q.id and t ~= tonumber(qid) and (done[t] or inLog[t]) then
                if hit and hit ~= t then return nil end                         -- two: cannot tell which
                hit = t
            end
        end
    end
    return hit
end
function N.learnedCrumb(qid)
    local r = NS.store and NS.store:get('learnedCrumb', tonumber(qid))
    return type(r) == 'table' and tonumber(r.to) or nil
end
if NS.QData then NS.QData.learnedCrumb = N.learnedCrumb end                    -- QUEST-07e reads it
-- The game offers a learned one with its quest held: it was no breadcrumb (or not this one's), the mark goes.
local function unlearn(qid, npc)
    local to = N.learnedCrumb(qid)
    if not to then return end
    local done, inLog = held()
    if done[to] or inLog[to] then
        NS.store:forget('learnedCrumb', tonumber(qid))
        N.note('crumbWrong', {quest = tonumber(qid), npc = npc, to = to})
    end
end

-- QUEST-21: a quest the route expected at this NPC that it does not offer. by: 'click' for his menu (QUEST-22b).
-- Returns the quest it leads to when learned as a breadcrumb (QUEST-21c).
function N.notOffered(qid, npc, offered, by)
    if not NS.store then return end
    local char = G.charKey()
    local t = U.copy(NS.store:get('notOffered', char) or {})
    qid = tonumber(qid)
    if t[qid] then return N.learnedCrumb(qid) end
    t[qid] = {at = G.now(), lvl = tonumber(G.call('UnitLevel', 'player')), npc = npc}
    NS.store:set('notOffered', char, t)
    local q = NS.QData and NS.QData.quest(qid)
    local crumb = N.learnedCrumb(qid) or N.crumbTarget(qid)                    -- QUEST-21c
    if crumb and not N.learnedCrumb(qid) then
        NS.store:set('learnedCrumb', qid, {to = crumb, at = G.now(), by = char})
    end
    N.note('notOffered', {quest = qid, npc = npc, title = q and q.n, offered = offered, by = by, crumbTo = crumb})
    if NS.QuestRoute and NS.QuestRoute.soon then NS.QuestRoute.soon(0.1) end
    return crumb
end
-- QUEST-22b: his menu's "Doesn't offer it" on a pickup row.
function N.notOfferedRow(row)
    if not (row and row.kind == 'quest-pickup') then return false end
    local npc, qid = N.npcOfRow(row)
    if not qid then G.say('No quest on this row: nothing marked.'); return false end
    local st = row.steps and row.steps[1] or {}
    local title = tostring(st.questTitle or 'This quest')
    local crumb = N.notOffered(qid, npc, nil, 'click')
    local cq = crumb and NS.QData and NS.QData.quest(crumb)
    if cq then
        G.say('Not offered: ' .. title .. ' leads to ' .. tostring(cq.n) .. ', which you have taken or done. Left out for '
            .. 'every character who has, and noted for the quest data.')
    else
        G.say('Not offered: ' .. title .. ' is left out for you until your next level, and noted for the quest data.')
    end
    return true
end
-- At a giver's window: what the route expected here (its picks with this NPC as the giver), against what it offers
-- ({quest ids} or {titles}).
function N.checkOffers(npc, offeredIds, offeredTitles)
    npc = tonumber(npc)
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    if not (npc and type(r) == 'table') then return 0 end
    local ids, titles = {}, {}
    for _, id in ipairs(offeredIds or {}) do ids[tonumber(id) or -1] = true end
    local list = {}
    for id in pairs(ids) do list[#list + 1] = id end
    for _, t in ipairs(offeredTitles or {}) do
        if U.titleKey(t) then titles[U.titleKey(t)] = true; list[#list + 1] = t end           -- QUEST-21a
    end
    -- QUEST-21c: a learned breadcrumb the NPC offers after all is dropped (by id, or a title among the quests it starts)
    for id in pairs(ids) do unlearn(id, npc) end
    if next(titles) then
        local row = NS.QuestieData and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
        for _, id in ipairs(type(row) == 'table' and type(row[8]) == 'table' and row[8] or {}) do
            local q = NS.QData and NS.QData.quest(id)
            if q and titles[U.titleKey(q.n)] then unlearn(id, npc) end
        end
    end
    local n = 0
    for _, e in ipairs(r.take or {}) do
        if e.npc == npc and not ids[e.id] and not titles[U.titleKey(e.title) or ''] then
            N.notOffered(e.id, npc, list)
            n = n + 1
        end
    end
    return n
end

function N.debug()
    local out = {}
    for k, r in pairs(NS.store and NS.store.db.facts.questNote or {}) do out[#out + 1] = r.v end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    for i = #out, 21, -1 do out[i] = nil end
    return out
end
