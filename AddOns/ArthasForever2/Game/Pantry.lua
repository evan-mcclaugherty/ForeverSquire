-- Pantry: QUEST-11 (11-23: "quests that you can just buy the required items from the Auction House and just turn them in
-- when we get to that zone"; "hold in our bags like 3 levels worth of quest items"). What to lay up for the quests up to
-- 3 levels over his band's top (QUEST-11a), and the most each item is worth (QUEST-11b): the 'pantry' fact; Rules/Quest.lua
-- makes its wants. Weighed a little at a time (a coroutine on a ticker), never in a fight, at login and at each level.
local _, NS = ...
local G = NS.Game
local PT = {}
NS.Pantry = PT

NS.Store.KINDS.pantry = 'character'   -- {items = {{item, count, maxEach, quest, title, level}}, goldHour, why, at}

PT.AHEAD = 3                -- levels over his band's top (QUEST-11, his "3 levels worth")
PT.SLICE = 60               -- quests looked at a tick (ours)
PT.TICK = 0.1
PT.QUEST_CLASS = 12         -- QuestieDB's item class for a quest item (never bought)

local function store() return NS.store end

-- QUEST-11b: the gold a minute his best measured Make Money spot pays (copper); nil with none measured.
function PT.goldMinute()
    local FG = NS.Farming
    if not (FG and FG.spots) then return nil end
    local ok, spots = pcall(FG.spots)
    local best
    for _, s in ipairs(ok and spots or {}) do
        if s.measured and (s.perHour or 0) > 0 and (not best or s.perHour > best) then best = s.perHour end
    end
    return best and best / 60 or nil
end

-- QUEST-11a: how many of an item a quest asks for: a log of it on any of his characters, else QuestieDB's text.
function PT.count(q, item)
    local s = store()
    local name = NS.QData.item(item)
    name = name and name.n and name.n:lower()
    for _, char in ipairs(s and s:view():keys('quests') or {}) do
        local log = s:get('quests', char)
        for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
            if tonumber(e.id) == q.id then
                for _, o in ipairs(e.objs or {}) do
                    if name and tostring(o.name or ''):lower() == name and tonumber(o.need) then return tonumber(o.need) end
                end
            end
        end
    end
    return q.ic and tonumber(q.ic[item]) or nil
end

function PT.weigh()
    local QD, R = NS.QData, NS.QuestRoute
    local D = NS.QuestieData
    local yield = coroutine.yield
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local gm = PT.goldMinute()
    if not gm then
        store():setLoose('pantry', G.charKey(), {items = {}, why = 'no Make Money spot measured yet', at = G.now()})
        return
    end
    local who = NS.Find.who()
    local later = {}
    for k, v in pairs(who) do later[k] = v end
    local top = level + (R and R.ABOVE_MAX or 0)
    later.level = top + PT.AHEAD
    local perKill = (R and R.killSecs and R.killSecs(0, false) or 35) / 60       -- minutes a kill at his own pace
    local out, n = {}, 0
    for id in pairs(D and D.quests or {}) do
        n = n + 1
        if n % PT.SLICE == 0 then yield() end
        local q = QD.quest(id)
        if q and q.l and q.l > top and q.l <= top + PT.AHEAD and type(q.i) == 'table' and not QD.dungeonOf(q.id)
            and QD.available(q, later) then
            for _, it in ipairs(q.i) do
                local item = QD.item(it)
                local count = item and item.c ~= PT.QUEST_CLASS and PT.count(q, it)
                if count and count > 0 then
                    local worth = math.floor((R and R.ITEM_KILLS or 1.5) * perKill * gm)
                    out[#out + 1] = {item = it, count = count, maxEach = worth, quest = q.id, title = q.n, level = q.l}
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.item < b.item end)
    -- QUEST-11c (11-27): the same worth an item for the quests already in his log (Rules/Mail.lua MAIL-05c)
    local itemWorth = math.floor((R and R.ITEM_KILLS or 1.5) * perKill * gm)
    store():setLoose('pantry', G.charKey(), {items = out, goldHour = math.floor(gm * 60), itemWorth = itemWorth, at = G.now()})
end

PT.state = {}
function PT.soon()
    local st = PT.state
    if st.co or not (NS.QData and NS.QData.loaded() and NS.Find and NS.Find.who and store()) then return end
    st.co = coroutine.create(PT.weigh)
    local function step()
        if not st.co then return end
        if G.call('InCombatLockdown') then return end
        local ok, err = coroutine.resume(st.co)
        if not ok then st.co, st.err = nil, tostring(err); return end
        if coroutine.status(st.co) == 'dead' then st.co = nil end
    end
    if C_Timer and C_Timer.NewTicker then
        local t
        t = C_Timer.NewTicker(PT.TICK, function() step(); if not st.co and t then t:Cancel() end end)
    else
        while st.co do step() end
    end
end

function PT.debug()
    local p = store() and store():get('pantry', G.charKey())
    return {pantry = p, err = PT.state.err}
end

G.on('PLAYER_LOGIN', function() if C_Timer and C_Timer.After then C_Timer.After(20, PT.soon) else PT.soon() end end)
G.on('PLAYER_LEVEL_UP', function() if C_Timer and C_Timer.After then C_Timer.After(10, PT.soon) else PT.soon() end end)
