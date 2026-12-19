-- Dungeon: the dungeon module's data side (RULES.md QUEST-10a..f; 11-23: "pick up all dungeon quests, the
-- prerequisites, how to do them in order, minimal distance so that we can be prepared for ALL dungeons. this is a
-- SEPARATE module just for dungeons where you select the dungeon and just hit 'go'").
--   * QUEST-10a: Forever's dungeon journal (Data/DungeonData.lua, built by build_dungeondata.py) with QuestieDB's quests
--     (Core/QuestData.lua): what is open to him and where its giver stands stay QuestieDB's.
--   * QUEST-10b: each quest of a dungeon and where it stands for him (DD.state), the board's dungeons (DD.board).
--   * QUEST-10c: what Go gathers (DD.gather): the quests open now, the step open now of each that waits on earlier
--     steps, and what waits for a level.
--   * QUEST-10e: the run's order (DD.runOrder) and the boss an objective is met at (DD.bossOf).
-- Pure: it reads the data and what it is given (who = QD.available's, with side and class), never the game.
local _, NS = ...
local DD = {}
NS.DData = DD

-- The module's facts (written by Game/DungeonRun.lua, read by the rules, Rules/Quest.lua).
NS.Store.KINDS.dungeonGo = 'character'     -- QUEST-10c: {name, at, picks, waits, chain}
NS.Store.KINDS.dungeonHere = 'character'   -- QUEST-10e: {names = {journal names}, id (instance id), zone, at}
NS.Store.KINDS.dungeonRuns = 'character'   -- QUEST-10f: {[name] = {n, start, inside, leftAt, walk = {boss names}}}
NS.Store.KINDS.dungeonWalk = '"account"'   -- QUEST-10e: {[name] = {order = {boss names}, at}}
NS.Store.KINDS.dungeonTrip = 'character'   -- QUEST-10g: {name, at}: the dungeon he is on his way to

DD.AHEAD = 10            -- QUEST-10b: levels over him a dungeon may start and still be listed (QUEST-07e's reach)
DD.DEPTH = 12            -- steps back a chain is followed, at most
-- QUEST-10b: an entrance on a capital's map is that side's (Stormwind, Ironforge, Darnassus; Orgrimmar, Undercity,
-- Thunder Bluff).
DD.CAPITALS = {[1453] = 'A', [1455] = 'A', [1457] = 'A', [1454] = 'H', [1458] = 'H', [1456] = 'H'}

local function data() return NS.DungeonData end
local function QD() return NS.QData end

function DD.loaded() local d = data(); return d ~= nil and d.dungeons ~= nil end

-- The dungeons in the journal's order: {name, lo, hi, loc, area, map, ent, bosses, quests}.
function DD.list()
    local d = data()
    if not d then return {} end
    if DD._list then return DD._list end
    local out = {}
    for _, name in ipairs(d.order or {}) do
        local r = d.dungeons[name]
        if r then r.name = name; out[#out + 1] = r end
    end
    DD._list = out
    return out
end
function DD.get(name)
    local d = data()
    local r = d and d.dungeons and d.dungeons[name]
    if r then r.name = name end
    return r
end

-- Indexes: quest -> dungeon names; QuestieDB area -> journal names (the Scarlet wings share one).
function DD.index()
    if DD._index then return DD._index end
    local byQuest, byArea = {}, {}
    for _, d in ipairs(DD.list()) do
        for _, q in ipairs(d.quests or {}) do
            byQuest[q.id] = byQuest[q.id] or {}
            table.insert(byQuest[q.id], d.name)
        end
        if d.area then
            byArea[d.area] = byArea[d.area] or {}
            table.insert(byArea[d.area], d.name)
        end
    end
    local Q = NS.QuestieData
    for area, names in pairs(byArea) do
        if #names == 1 then
            for _, id in ipairs(Q and Q.dungeonQuests and Q.dungeonQuests[area] or {}) do
                byQuest[id] = byQuest[id] or {}
                local has = false
                for _, n in ipairs(byQuest[id]) do if n == names[1] then has = true end end
                if not has then table.insert(byQuest[id], names[1]) end
            end
        end
    end
    DD._index = {byQuest = byQuest, byArea = byArea}
    return DD._index
end
function DD.forget() DD._list, DD._index = nil, nil end

-- QUEST-10a: a dungeon's quests: the journal's with QuestieDB's (when its area is this dungeon's alone).
function DD.questIds(name)
    local d = DD.get(name)
    if not d then return {} end
    local out, seen = {}, {}
    for _, q in ipairs(d.quests or {}) do if not seen[q.id] then seen[q.id] = true; out[#out + 1] = q.id end end
    local names = d.area and DD.index().byArea[d.area]
    local Q = NS.QuestieData
    if names and #names == 1 then
        for _, id in ipairs(Q and Q.dungeonQuests and Q.dungeonQuests[d.area] or {}) do
            if not seen[id] then seen[id] = true; out[#out + 1] = id end
        end
    end
    return out
end
-- QUEST-10g, UI-44c (11-24: "make sure the find dungeon takes me to the actual dungeon"): a dungeon's entrance from the
-- journal (DATA-20), by its name, else its plain name ("Stratholme" finds "Stratholme: Living", "Deadmines" "The
-- Deadmines"): {map, x, y (0-1), how (the journal's words), name (the journal's)}, or nil.
local function plainName(n) return (tostring(n):gsub(':.*$', ''):gsub('^The ', ''):gsub('^Lower ', ''):gsub('^Upper ', '')) end
function DD.entrance(name)
    if not name then return nil end
    local d = DD.get(name)
    if not (d and d.ent) then
        d = nil
        local want = plainName(name)
        for _, e in ipairs(DD.list()) do
            if e.ent and plainName(e.name) == want then d = e; break end
        end
    end
    local ent = d and d.ent
    if not (ent and ent[1] and ent[2] and ent[3]) then return nil end
    return {map = ent[1], x = ent[2] / 100, y = ent[3] / 100, how = ent[4], name = d.name}
end

-- The dungeon a quest is of (its first, by the journal's order), or nil.
function DD.ofQuest(qid)
    local names = DD.index().byQuest[tonumber(qid) or -1]
    return names and names[1] or nil
end
function DD.journalQuest(name, qid)
    local d = DD.get(name)
    for _, q in ipairs(d and d.quests or {}) do if q.id == qid then return q end end
end

-- QUEST-10b: a dungeon is his side's unless its entrance is on the other side's capital, or its quests are all the
-- other side's.
function DD.isSide(d, side)
    if not side then return true end
    local cap = d.ent and DD.CAPITALS[d.ent[1]]
    if cap and cap ~= side then return false end
    local any, mine = false, false
    for _, q in ipairs(d.quests or {}) do
        any = true
        if not q.side or q.side == side then mine = true end
    end
    return mine or not any
end

---------------------------------------------------------------------------------------------------
-- Where a quest's giver stands, outside the dungeon: {npc, name, place = {map, x, y (0-1)}}; nil when every giver is
-- inside it (no place outside, or the instance's own map) or none is known.
local function outside(d, map, x, y)
    if not (map and x and y) or x < 0 or y < 0 then return false end
    if d and d.map and map == d.map then return false end
    return true
end
function DD.giver(d, q)
    local Q = NS.QuestieData
    for _, npc in ipairs(q.sn or {}) do
        local row = Q and Q.npcs and Q.npcs[npc]
        if row and outside(d, row[4], row[5], row[6]) then
            return {npc = npc, name = row[1], place = {map = row[4], x = row[5] / 100, y = row[6] / 100}}
        end
    end
    local st = data() and data().starts and data().starts[q.id]
    if st and outside(d, st[1], st[2], st[3]) and #(q.sn or {}) > 0 then
        return {npc = q.sn[1], place = {map = st[1], x = st[2] / 100, y = st[3] / 100}}
    end
    return nil
end

-- QUEST-10h: a journal guide chain (how to complete a quest, not quests before it) is never among the chains: the build
-- (build_dungeondata.py) leaves it out.
-- A quest's earlier steps, in groups: every id of a group is "any one of these" (QuestieDB's p1, sw); the journal's
-- "required to unlock" list and QuestieDB's pg are all of them, one group each.
local function groups(q)
    local out = {}
    local chain = data() and data().chains and data().chains[q.id]
    for _, id in ipairs(chain or {}) do out[#out + 1] = {id} end
    for _, id in ipairs(q.pg or {}) do out[#out + 1] = {id} end
    if q.p1 and #q.p1 > 0 then out[#out + 1] = q.p1 end
    if q.sw and #q.sw > 0 then out[#out + 1] = q.sw end
    return out
end
local function chainPos(qid, step)
    local chain = data() and data().chains and data().chains[qid]
    for i, id in ipairs(chain or {}) do if id == step then return i, #chain end end
end
-- QUEST-10b/c: the step of a quest's earlier steps that is next for him: {kind = 'log' (in his log), 'pick' (open
-- now), 'level' (from level N), 'closed' (why), id, level, why}; nil when none is missing.
function DD.nextStep(qid, who, depth, seen)
    local Q = QD()
    depth, seen = depth or 0, seen or {}
    if depth > DD.DEPTH or seen[qid] then return nil end
    seen[qid] = true
    local q = Q.quest(qid)
    if not q then return nil end
    local done, inLog = who.done or {}, who.inLog or {}
    for _, g in ipairs(groups(q)) do
        local met = false
        for _, id in ipairs(g) do if done[id] then met = true end end
        if not met then
            for _, id in ipairs(g) do if inLog[id] then return {kind = 'log', id = id} end end
            local firstWhy
            for _, id in ipairs(g) do
                local sq = Q.quest(id)
                if sq then
                    local ok, why = Q.available(sq, who)
                    -- a step an item starts (The Unsent Letter, from VanCleef) is no pickup
                    if ok then return {kind = (#(sq.sn or {}) == 0 and #(sq.si or {}) > 0) and 'item' or 'pick', id = id} end
                    firstWhy = firstWhy or why
                end
            end
            for _, id in ipairs(g) do
                local sq = Q.quest(id)
                if sq then
                    local _, why = Q.available(sq, who)
                    why = tostring(why or '')
                    local lvl = tonumber(why:match('^from level (%d+)'))
                    if lvl then return {kind = 'level', id = id, level = lvl} end
                    if why:find('earlier step', 1, true) or why:find('offered once', 1, true) then
                        local s = DD.nextStep(id, who, depth + 1, seen)
                        if s then return s end
                    end
                end
            end
            return {kind = 'closed', id = g[1], why = firstWhy or 'not in the quest data'}
        end
    end
    return nil
end

local function title(id)
    local q = QD().quest(id)
    return q and q.n or ('quest ' .. tostring(id))
end
DD.title = title

-- QUEST-10b: where one quest of a dungeon stands for him. who = QD.available's who with side and class (the client's
-- class tag, "PALADIN"); log = {[id] = his log's entry}. Returns nil when the quest is never his (the other side,
-- another class, his race), else {id, title, level, need, kind, text, giver, step}:
--   done; log (in his log); pick (open now, giver); step (an earlier step first: step = {id, title, kind, n, of,
--   giver, level}); level (from level N); inside (given inside the dungeon); item (an item starts it); closed (why);
--   unknown (not in QuestieDB: the journal's words only).
-- QUEST-10a: the journal's class-only quest: one class ("PALADIN") or a list ({"WARRIOR", "PALADIN"}, DATA-20).
function DD.forClass(cls, class)
    if type(cls) == 'table' then
        for _, c in ipairs(cls) do if c == class then return true end end
        return false
    end
    return cls == class
end

function DD.state(d, qid, who, log)
    local Q = QD()
    local jq = DD.journalQuest(d.name, qid)
    if jq and jq.side and who.side and jq.side ~= who.side then return nil end
    if jq and jq.cls and who.class and not DD.forClass(jq.cls, who.class) then return nil end
    local q = Q.quest(qid)
    if q and not Q.fits(qid, who.raceId, who.classId) then return nil end
    local e = {id = qid, title = q and q.n or (jq and jq.name) or title(qid), level = (q and q.l) or (jq and jq.l),
        need = (jq and jq.r) or (q and q.r)}
    local done, inLog = who.done or {}, who.inLog or {}
    if done[qid] then e.kind, e.text = 'done', 'done'; return e end
    if inLog[qid] then
        local lq = log and log[qid]
        e.kind = 'log'
        e.complete = lq and lq.complete or nil
        e.text = lq and lq.complete and 'in your log: ready to turn in' or 'in your log'
        return e
    end
    if not q then
        e.kind, e.text = 'unknown', 'the journal says: ' .. tostring(jq and jq.pick or 'no giver known')
        return e
    end
    if (q.si and #q.si > 0 and #(q.sn or {}) == 0) or (jq and jq.item and #(q.sn or {}) == 0) then
        e.kind, e.text = 'item', 'from an item' .. (jq and jq.item and (': ' .. jq.item) or '')
        return e
    end
    local ok, why = Q.available(q, who)
    why = tostring(why or '')
    local giver = DD.giver(d, q)
    if ok then
        if not giver then e.kind, e.text = 'inside', 'picked up inside'; return e end
        e.kind, e.giver, e.text = 'pick', giver, 'pick up · ' .. tostring(giver.name or (jq and jq.pick) or '?')
        return e
    end
    local lvl = tonumber(why:match('^from level (%d+)'))
    if lvl then e.kind, e.need, e.text = 'level', lvl, 'from level ' .. lvl; return e end
    if why:find('earlier step', 1, true) or why:find('offered once', 1, true) then
        local s = DD.nextStep(qid, who)
        if s and s.kind ~= 'closed' then
            local n, of = chainPos(qid, s.id)
            local sq = Q.quest(s.id)
            e.kind = 'step'
            e.step = {id = s.id, title = title(s.id), kind = s.kind, n = n, of = of, level = s.level,
                giver = s.kind == 'pick' and sq and DD.giver(nil, sq) or nil}
            e.text = (s.kind == 'log' and 'first finish ' or (s.kind == 'level' and 'first, from level ' .. tostring(s.level)
                .. ': ' or (s.kind == 'item' and 'first ' or 'first pick up '))) .. e.step.title
                .. (s.kind == 'item' and ' (from an item)' or '') .. (n and (' (step ' .. n .. ' of ' .. of .. ')') or '')
            return e
        end
        e.kind, e.text = 'closed', 'closed: ' .. tostring(s and s.why or why)
        return e
    end
    e.kind, e.text = 'closed', 'closed: ' .. why
    return e
end

-- QUEST-10b: the board: each dungeon of his side in reach, with its quests' states and how far along it is.
function DD.board(who, log, runs)
    local out = {}
    local level = who.level or 1
    for _, d in ipairs(DD.list()) do
        if DD.isSide(d, who.side) and (d.lo or 0) <= level + DD.AHEAD then
            local states, carried, open, left, done = {}, 0, 0, 0, 0
            local best = 0
            for _, id in ipairs(DD.questIds(d.name)) do
                local s = DD.state(d, id, who, log)
                if s then
                    states[#states + 1] = s
                    if s.kind == 'done' then done = done + 1
                    elseif s.kind == 'log' then carried = carried + 1
                    elseif s.kind == 'pick' or s.kind == 'step' or s.kind == 'level' then open = open + 1 end
                    if s.kind ~= 'done' and s.kind ~= 'closed' then
                        left = left + 1
                        best = math.max(best, s.level or 0)                       -- the highest of its quests'
                    end
                end
            end
            local outgrown = d.hi and level > d.hi
            if not outgrown or left > 0 then
                local r = type(runs) == 'table' and runs[d.name] or nil
                local status
                if left == 0 then status = done > 0 and 'all done' or 'no quests for you'
                elseif carried > 0 and open == 0 then status = 'ready'
                elseif carried + open == 0 then status = 'its quests start inside'
                else status = carried .. ' of ' .. (carried + open) .. ' in your log' end
                out[#out + 1] = {d = d, name = d.name, states = states, carried = carried, open = open, left = left,
                    done = done, best = best > 0 and best or d.hi, status = status, runs = r and r.n or 0,
                    outgrown = outgrown or nil}
            end
        end
    end
    return out
end

-- QUEST-10c: what Go gathers in a dungeon now: picks {{id, title, npc, giver, place, forId, forTitle, n, of}} (its
-- quests open now and the steps open now), waits {{id, title, level, forTitle}} (from a level), chain {[id] = true}
-- (the steps in his log and the dungeon's quests: never let go, they lead).
function DD.gather(name, who, log)
    local d = DD.get(name)
    local out = {name = name, picks = {}, waits = {}, chain = {}}
    if not d then return out end
    local seen = {}
    for _, id in ipairs(DD.questIds(name)) do
        local s = DD.state(d, id, who, log)
        if s then
            if s.kind == 'log' then out.chain[id] = true end
            if s.kind == 'pick' and not seen[id] then
                seen[id] = true
                out.picks[#out.picks + 1] = {id = id, title = s.title, npc = s.giver.npc, giver = s.giver.name,
                    place = s.giver.place, level = s.level}
            elseif s.kind == 'step' then
                local st = s.step
                if st.kind == 'log' then out.chain[st.id] = true
                elseif st.kind == 'pick' and st.giver and not seen[st.id] then
                    seen[st.id] = true
                    out.picks[#out.picks + 1] = {id = st.id, title = st.title, npc = st.giver.npc, giver = st.giver.name,
                        place = st.giver.place, forId = id, forTitle = s.title, n = st.n, of = st.of}
                elseif st.kind == 'level' and not seen[st.id] then
                    seen[st.id] = true
                    out.waits[#out.waits + 1] = {id = st.id, title = st.title, level = st.level, forTitle = s.title}
                end
            elseif s.kind == 'level' and not seen[id] then
                seen[id] = true
                out.waits[#out.waits + 1] = {id = id, title = s.title, level = s.need}
            end
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- QUEST-10e: the run's order: the bosses as he met them on his last run there (walked = {names}), those not met then
-- after them in the journal's order. Returns {{name, npc, rare, n}}.
function DD.runOrder(name, walked)
    local d = DD.get(name)
    if not d then return {} end
    local out, used = {}, {}
    local byName = {}
    for _, b in ipairs(d.bosses or {}) do
        byName[b[1]] = b
        for _, a in ipairs(b[4] or {}) do byName[a] = b end
    end
    for _, w in ipairs(type(walked) == 'table' and walked or {}) do
        local b = byName[w]
        if b and not used[b[1]] then used[b[1]] = true; out[#out + 1] = b end
    end
    for _, b in ipairs(d.bosses or {}) do
        if not used[b[1]] then used[b[1]] = true; out[#out + 1] = b end
    end
    local list = {}
    for i, b in ipairs(out) do list[i] = {name = b[1], npc = b[2], rare = b[3] or nil, n = i} end
    return list
end
-- The boss a kill line names, of these dungeons (its name or an alias), or nil.
function DD.bossNamed(names, killed)
    for _, name in ipairs(names or {}) do
        local d = DD.get(name)
        for _, b in ipairs(d and d.bosses or {}) do
            if b[1] == killed then return name, b[1] end
            for _, a in ipairs(b[4] or {}) do if a == killed then return name, b[1] end end
        end
    end
end

local function norm(s)
    s = tostring(s or ''):lower():gsub('%s+slain$', ''):gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end
-- The mobs an objective of a quest is met at (QuestieDB): a kill's mob, an item's droppers.
function DD.objectiveMobs(q, o)
    local Q = QD()
    local want, set = norm(o and (o.name or o.raw)), {}
    local function nameOk(n) local m = norm(n); return m ~= '' and (m == want or want:find(m, 1, true) or m:find(want, 1, true)) end
    if o.kind == 'monster' or o.kind == 'event' then
        for _, m in ipairs(q.k or {}) do
            local mob = Q.mob(m)
            if mob and nameOk(mob.n) then set[m] = true end
        end
        for _, kc in ipairs(q.kc or {}) do
            local credit = Q.mob(kc[1])
            if credit and nameOk(credit.n) then for _, m in ipairs(kc[2] or {}) do set[m] = true end end
        end
        if next(set) == nil and #(q.k or {}) == 1 then set[q.k[1]] = true end
    elseif o.kind == 'item' then
        for _, it in ipairs(q.i or {}) do
            local item = Q.item(it)
            if item and nameOk(item.n) then for _, m in ipairs(item.nd or {}) do set[m] = true end end
        end
        if next(set) == nil and #(q.i or {}) == 1 then
            local item = Q.item(q.i[1])
            for _, m in ipairs(item and item.nd or {}) do set[m] = true end
        end
    end
    return set
end
-- QUEST-10e: where in the run an objective is met: its boss ({name, n, of}) or nil "on the way" (an ordinary mob gives
-- it, or nothing says).
function DD.bossOf(order, q, o)
    local set = q and DD.objectiveMobs(q, o) or {}
    local Q = QD()
    local trash = false
    for m in pairs(set) do
        local isBoss = false
        for _, b in ipairs(order) do if b.npc == m then isBoss = true end end
        if not isBoss then
            local mob = Q.mob(m)
            if not (mob and Q.RARE and Q.RARE[mob.rk]) then trash = true end
        end
    end
    if trash then return nil end
    local want = norm(o and (o.name or o.raw))
    for _, b in ipairs(order) do
        if set[b.npc] or (want ~= '' and want:find(norm(b.name), 1, true)) then return {name = b.name, n = b.n, of = #order} end
    end
    return nil
end
