-- ForeverSquire service: Dungeons (squire/spec/party.md; ArthasForever2's Core/Dungeon.lua, Game/DungeonRun.lua,
-- Game/Dungeons.lua and Game/QuestRoute.lua's dungeon pass: QUEST-09, 09a, 09b, 10a-10h, JOURNEY-08).
-- Forever's dungeons for any character (his own, or his partner's as the party link tells it): each dungeon's quests and
-- where each stands (QUEST-10b), what can be gathered for it now (QUEST-10c), which are ready (QUEST-09a) and which wait
-- for him (JOURNEY-08). Inside one, the next objective in the order the dungeon is walked (QUEST-10e) and the runs made
-- (QUEST-10f). The journal (Dungeon data) gives the dungeons and their quests; QuestieDB (Quest data) stays the source of
-- who gives a quest, where they stand and whether a quest is open to a character (QUEST-07e). Reads only, never the game.
local _, FS = ...
local D = FS.module('Dungeons', {
    job = "Forever's dungeons for each character: their quests and where each stands, which are ready, the one you are in.",
    saved = {version = 1, limit = 100000},
})
D.AHEAD = 10                 -- QUEST-10b: levels over him a dungeon may start and still be listed (QUEST-07e's reach)
D.REACH = 10                 -- QUEST-09: a dungeon quest this many levels over him is still gathered
D.GREY_GAP = 6               -- QUEST-07c, 15a: a quest 6 levels under him is grey and holds nothing back
D.DEPTH = 12                 -- steps back a chain is followed, at most
D.RUN_GAP = 3600             -- QUEST-10f: an hour out of a dungeon makes the next entry a new run (ours)
-- QUEST-10b: an entrance on a capital's map is that side's.
D.CAPITALS = {[1453] = 'A', [1455] = 'A', [1457] = 'A', [1454] = 'H', [1458] = 'H', [1456] = 'H'}

local function journal(name) return FS.ask('Dungeon data', 'dungeon', name) end
local function names() return FS.ask('Dungeon data', 'names') or {} end
local function quest(id) return FS.ask('Quest data', 'quest', id) end
local function mine() return D:charSaved() end

------------------------------------------------------------------------------------------------------------ who
-- A character as Quest data's offeredTo reads one, with its side, class tag and log: {level, raceId, classId, class,
-- side, done = set, inLog = set, log = {[id] = {complete}}}. This one: the character playing.
function D.me()
    local c = FS.ask('Characters', 'me') or {}
    local inLog, log = {}, {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and not e.failed then inLog[id] = true; log[id] = {complete = e.complete and true or nil, objs = e.objs} end
    end
    return {level = c.level or 1, raceId = c.raceId, classId = c.classId, class = c.class, side = c.side or FS.game.side(),
            done = FS.ask('Quests', 'doneSet') or {}, inLog = inLog, log = log, key = FS.game.me(),
            ras = FS.ask('Quests', 'hisRaces')}                                                 -- JOURNEY-17d
end

local function offered(q, who)
    local w = {}
    for k, v in pairs(who or {}) do w[k] = v end
    w.inLog = {}                                                   -- carried ones are counted apart
    return FS.ask('Quest data', 'offeredTo', q, w)
end

------------------------------------------------------------------------------------------------------- the journal
-- QUEST-10a: a dungeon's quests, the journal's (Forever's own list, with the level each needs, its side and class).
-- JOURNEY-08c (12-03, Astranaar: "dungeon journal shows this as a breadcrumb quest completely OPTIONAL. can we NOT do
-- the OPTIONAL QUESTS PLEASE?!!": Seeking Caitlin sent him from Moonglade to Astranaar for Excavation Site: Wetlands):
-- the journal's breadcrumbs are no quest of its dungeon's here
function D.questIds(name)
    local d = journal(name)
    local out, seen = {}, {}
    for _, q in ipairs(d and d.quests or {}) do
        if q.id and not q.crumb and not seen[q.id] then seen[q.id] = true; out[#out + 1] = q.id end
    end
    return out
end
local function journalQuest(name, qid)
    local d = journal(name)
    for _, q in ipairs(d and d.quests or {}) do if q.id == qid then return q end end
end
-- The dungeon a quest is of (its first, by the journal's order), or nil.
local byQuest
function D.ofQuest(qid)
    qid = tonumber(qid)
    if not byQuest then
        byQuest = {}
        for _, name in ipairs(names()) do
            for _, id in ipairs(D.questIds(name)) do byQuest[id] = byQuest[id] or name end
        end
    end
    return qid and byQuest[qid] or nil
end

-- QUEST-10g, UI-44c: a dungeon's entrance, the journal's, by its name or its plain name ("Stratholme" finds "Stratholme:
-- Living"): {map, x, y (percent), how, name}.
local function plainName(n) return (tostring(n):gsub(':.*$', ''):gsub('^The ', ''):gsub('^Lower ', ''):gsub('^Upper ', '')) end
function D.entrance(name)
    if not name then return nil end
    local d, found = journal(name), name
    if not (d and d.ent) then
        d = nil
        local want = plainName(name)
        for _, n in ipairs(names()) do
            local e = journal(n)
            if e and e.ent and plainName(n) == want then d, found = e, n; break end
        end
    end
    local ent = d and d.ent
    if not (ent and ent[1] and ent[2] and ent[3]) then return nil end
    return {map = ent[1], x = ent[2], y = ent[3], how = ent[4], name = found}
end

-- QUEST-10b: a dungeon is his side's unless its entrance is in the other side's capital, or its quests are all the other
-- side's.
function D.isSide(d, side)
    if not side then return true end
    local cap = d.ent and D.CAPITALS[d.ent[1]]
    if cap and cap ~= side then return false end
    local any, ours = false, false
    for _, q in ipairs(d.quests or {}) do
        any = true
        if not q.side or q.side == side then ours = true end
    end
    return ours or not any
end

-- QUEST-10a: the journal's class-only quest: one class tag ("PALADIN") or a list.
local function forClass(cls, class)
    if type(cls) == 'table' then
        for _, c in ipairs(cls) do if c == class then return true end end
        return false
    end
    return cls == class
end

-- Where a quest's giver stands outside the dungeon: {npc, name, place = {map, x, y (percent), name, npc}}; nothing when
-- every giver is inside it (no place outside, or the instance's own map) or none is known.
-- QUEST-10k (12-17): a dungeon's maps are its own and each named after it ("Blackrock Depths Shadowforge City", "Dire
-- Maul Gordok Commons"): Mistress Nagmara and Lokhtos Darkbargainer stand inside Blackrock Depths
function D.ofMap(d, map)
    if not (d and d.map and map) then return false end
    if map == d.map then return true end
    local names = FS.ask('Quest data', 'mapNames') or {}
    local own, n = names[d.map], names[map]
    return (own and n and n:sub(1, #own + 1) == own .. ' ') and true or false
end
local function outside(d, map, x, y)
    if not (map and x and y) or x < 0 or y < 0 then return false end
    if D.ofMap(d, map) then return false end
    return true
end
-- QUEST-10k (12-17, every dungeon checked after "what can i expect from ALL THE OTHER DUNGEONS?"): a giver or ender
-- Forever added that QuestieDB has no NPC for (Archmage Timear and Archmage Lan'dalock by the Violet Hold in Dalaran,
-- the Ursolan bears in Azshara, Melanie Sable in Farholde Keep) is the journal's: its name the words before the first
-- comma of its pick or turn ("Archmage Lan'dalock, at the Violet Hold entrance in Dalaran, ..."), its place the
-- journal's start for the quest, or the zone and spot its words end with ("..., Riverglades (66.2, 83.2)").
local function journalOf(qid)
    local name = D.ofQuest(qid)
    return name and journalQuest(name, tonumber(qid)) or nil
end
local function journalWho(text)
    local who = tostring(text or ''):match('^([^,:(]+)')
    who = who and who:gsub('%s+$', '')
    return (who and who ~= '') and who or nil
end
local zoneIds
local function journalSpot(text)
    text = tostring(text or '')
    if text:lower():find('inside', 1, true) then return nil end
    local x, y = text:match('%((%-?[%d.]+),%s*(%-?[%d.]+)%)%s*$')
    x, y = tonumber(x), tonumber(y)
    if not (x and y) then return nil end
    if not zoneIds then
        zoneIds = {}
        for id, n in pairs(FS.ask('Quest data', 'mapNames') or {}) do
            if not zoneIds[n] or id < zoneIds[n] then zoneIds[n] = id end
        end
    end
    local before = text:gsub('%s*%([^()]*%)%s*$', '')
    local zone = before:match('([^,]+)$')
    zone = zone and zone:gsub('^%s+', ''):gsub('%s+$', '')
    local map = zone and zoneIds[zone]
    return map and {map = map, x = x, y = y} or nil
end
function D.giver(d, q)
    for _, id in ipairs(q.sn or {}) do
        local n = FS.ask('Quest data', 'npc', id)
        if n and outside(d, n.map, n.x, n.y) then
            return {npc = id, name = n.name, place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id}}
        end
    end
    local st = FS.ask('Dungeon data', 'start', q.id)
    if st and outside(d, st[1], st[2], st[3]) and #(q.sn or {}) > 0 then
        local jq = journalOf(q.id)                                                              -- QUEST-10k
        local who = jq and journalWho(jq.pick)
        return {npc = q.sn[1], name = who, place = {map = st[1], x = st[2], y = st[3], npc = q.sn[1], name = who}}
    end
    return nil
end
-- JOURNEY-08e (12-04, Wetlands: "its having us go to the excavation site when we still have the dungeon quest chain
-- Horrors in the Highland to turn in. the 3rd part which is Blisters on the Land"): where an earlier step is turned in,
-- the quest data's NPC for it (QuestieDB's fn); QUEST-10k: else the journal's, never one it says is inside
function D.ender(q)
    for _, id in ipairs(q and q.fn or {}) do
        local n = FS.ask('Quest data', 'npc', id)
        if n and n.map and n.x and n.y then
            return {npc = id, name = n.name, place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id}}
        end
    end
    local jq = q and journalOf(q.id)
    if not jq or tostring(jq.turn or ''):lower():find('inside', 1, true) then return nil end
    local who = journalWho(jq.turn)
    local sp = journalSpot(jq.turn)
    if not sp then
        -- the one who gave it takes it back: the journal's start for it, else its giver's NPC (Franclorn Forgewright)
        local same = who and who == journalWho(jq.pick)
        for _, f in ipairs(q.fn or {}) do for _, g in ipairs(q.sn or {}) do if f == g then same = true end end end
        if same then
            local st = FS.ask('Dungeon data', 'start', q.id)
            if st and st[1] and st[2] and st[3] then
                sp = {map = st[1], x = st[2], y = st[3]}
            else
                for _, id in ipairs(q.sn or {}) do
                    local n = FS.ask('Quest data', 'npc', id)
                    if n and n.map and n.x and n.y then sp = {map = n.map, x = n.x, y = n.y}; who = who or n.name; break end
                end
            end
        end
    end
    if not sp then return nil end
    local npc = q.fn and q.fn[1]
    return {npc = npc, name = who, place = {map = sp.map, x = sp.x, y = sp.y, name = who, npc = npc}}
end

-- QUEST-10h: a quest's earlier steps, in groups: every id of a group is "any one of these" (QuestieDB's p1, sw); the
-- journal's "required to unlock" list and QuestieDB's pg are all of them, one group each.
local function groups(q)
    local out = {}
    for _, id in ipairs(FS.ask('Dungeon data', 'chain', q.id) or {}) do out[#out + 1] = {id} end
    for _, id in ipairs(q.pg or {}) do out[#out + 1] = {id} end
    if q.p1 and #q.p1 > 0 then out[#out + 1] = q.p1 end
    if q.sw and #q.sw > 0 then out[#out + 1] = q.sw end
    return out
end
local function chainPos(qid, step)
    local chain = FS.ask('Dungeon data', 'chain', qid)
    for i, id in ipairs(chain or {}) do if id == step then return i, #chain end end
end
local function title(id)
    local q = quest(id)
    return q and q.n or ('quest ' .. tostring(id))
end

-- QUEST-10b/c: the step of a quest's earlier steps that is next for him: {kind = 'log' (in his log), 'pick' (open now),
-- 'item' (an item starts it), 'level' (from level N), 'closed' (why), id, level}; nil when none is missing.
function D.nextStep(qid, who, depth, seen)
    depth, seen = depth or 0, seen or {}
    if depth > D.DEPTH or seen[qid] then return nil end
    seen[qid] = true
    local q = quest(qid)
    if not q then return nil end
    local done, inLog = who.done or {}, who.inLog or {}
    for _, g in ipairs(groups(q)) do
        local met = false
        for _, id in ipairs(g) do if done[id] then met = true end end
        if not met then
            for _, id in ipairs(g) do if inLog[id] then return {kind = 'log', id = id} end end
            local firstWhy
            for _, id in ipairs(g) do
                local sq = quest(id)
                if sq then
                    local ok, why = offered(sq, who)
                    -- a step an item starts (The Unsent Letter, from VanCleef) is no pickup
                    if ok then return {kind = (#(sq.sn or {}) == 0 and #(sq.si or {}) > 0) and 'item' or 'pick', id = id} end
                    firstWhy = firstWhy or why
                end
            end
            for _, id in ipairs(g) do
                local sq = quest(id)
                if sq then
                    local _, why = offered(sq, who)
                    why = tostring(why or '')
                    local lvl = tonumber(why:match('^from level (%d+)'))
                    if lvl then return {kind = 'level', id = id, level = lvl} end
                    if why:find('earlier step', 1, true) or why:find('offered once', 1, true) then
                        local s = D.nextStep(id, who, depth + 1, seen)
                        if s then return s end
                    end
                end
            end
            return {kind = 'closed', id = g[1], why = firstWhy or 'not in the quest data'}
        end
    end
    return nil
end

-- QUEST-10b: where one quest of a dungeon stands for a character; nil when it is never his (the other side, another
-- class, his race). {id, title, level, need, kind, text, giver, step, complete}: done; log; pick (open now, a giver
-- outside); step (an earlier step first); level (from level N); inside (given inside); item (an item starts it); closed;
-- unknown (not in QuestieDB).
function D.questState(d, qid, who)
    local jq = journalQuest(d.name, qid)
    if jq and jq.side and who.side and jq.side ~= who.side then return nil end
    if jq and jq.cls and who.class and not forClass(jq.cls, who.class) then return nil end
    local q = quest(qid)
    if q and not FS.ask('Quest data', 'fits', qid, who.raceId, who.classId) then return nil end
    local e = {id = qid, title = q and q.n or (jq and jq.name) or title(qid), level = (q and q.l) or (jq and jq.l),
               need = (jq and jq.r) or (q and q.r)}
    local done, inLog = who.done or {}, who.inLog or {}
    if done[qid] then e.kind, e.text = 'done', 'done'; return e end
    if inLog[qid] then
        local lq = who.log and who.log[qid]
        e.kind = 'log'
        e.complete = lq and lq.complete or nil
        e.text = e.complete and 'in the log: ready to turn in' or 'in the log'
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
    local ok, why = offered(q, who)
    why = tostring(why or '')
    local giver = D.giver(d, q)
    if ok then
        if not giver then e.kind, e.text = 'inside', 'picked up inside'; return e end
        e.kind, e.giver, e.text = 'pick', giver, 'pick up · ' .. tostring(giver.name or (jq and jq.pick) or '?')
        return e
    end
    local lvl = tonumber(why:match('^from level (%d+)'))
    if lvl then e.kind, e.need, e.text = 'level', lvl, 'from level ' .. lvl; return e end
    if why:find('earlier step', 1, true) or why:find('offered once', 1, true) then
        local s = D.nextStep(qid, who)
        if s and s.kind ~= 'closed' then
            local n, of = chainPos(qid, s.id)
            local sq = quest(s.id)
            e.kind = 'step'
            local ready = s.kind == 'log' and who.log and who.log[s.id] and who.log[s.id].complete or nil   -- JOURNEY-08e
            e.step = {id = s.id, title = title(s.id), kind = s.kind, n = n, of = of, level = s.level,
                      giver = s.kind == 'pick' and sq and D.giver(nil, sq) or nil,
                      complete = ready, ender = ready and sq and D.ender(sq) or nil}
            e.text = (ready and 'first turn in ' or s.kind == 'log' and 'first finish ' or (s.kind == 'level' and 'first, from level ' .. tostring(s.level)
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

-- DUNGEON-07 (12-17: "redo the go to dungeon menu to show dungeon names as green as soon as i'm high enough level to do
-- ALL the quests, and i want you to put the level of the highest level quest i need to be for it on the end. like "City of
-- Dalaran - 30""): the level a quest needs, the highest of its own (the quest data's or the journal's) and of each earlier
-- step it needs first and not done (of steps "any one of", the lowest of those that are his); 0 when in the log or done.
function D.questNeed(qid, who, depth, path)
    depth, path = depth or 0, path or {}
    local done, inLog = who.done or {}, who.inLog or {}
    if depth > D.DEPTH or path[qid] or done[qid] or inLog[qid] then return 0 end
    path[qid] = true
    local q, jq = quest(qid), journalOf(qid)
    local need = math.max(tonumber(q and q.r) or 0, tonumber(jq and jq.r) or 0)
    for _, g in ipairs(q and groups(q) or {}) do
        local met, best = false, nil
        for _, id in ipairs(g) do if done[id] or inLog[id] then met = true end end
        if not met then
            for _, id in ipairs(g) do
                if quest(id) and FS.ask('Quest data', 'fits', id, who.raceId, who.classId) ~= false then
                    local n = D.questNeed(id, who, depth + 1, path)
                    best = best and math.min(best, n) or n
                end
            end
            need = math.max(need, best or 0)
        end
    end
    path[qid] = nil
    return need
end
-- DUNGEON-07: for one dungeon and him: need (the level all its quests left for him need), top (the quest needing it),
-- left (its quests his and not done), mine (its quests his at all: his side, class and race).
function D.needs(name, who)
    local d = journal(name)
    local out = {need = 0, left = 0, mine = 0}
    if not d then return out end
    d = {name = name, map = d.map, quests = d.quests}
    for _, id in ipairs(D.questIds(name)) do
        local s = D.questState(d, id, who)
        if s then
            out.mine = out.mine + 1
            if s.kind ~= 'done' and s.kind ~= 'closed' then
                out.left = out.left + 1
                local n = D.questNeed(id, who)
                if n > out.need then out.need, out.top = n, s.title end
            end
        end
    end
    return out
end

local function dungeon(name)
    local d = journal(name)
    if not d then return nil end
    local out = {}
    for k, v in pairs(d) do out[k] = v end                     -- the plug's table is never written to
    out.name = name
    return out
end
D.dungeon = dungeon

-- QUEST-10b: the board: each dungeon of his side in reach, with its quests' states and how far along it is.
function D.board(who)
    local out = {}
    local level = who.level or 1
    local runs = who.key == FS.game.me() and (mine() or {}).runs or nil
    for _, name in ipairs(names()) do
        local d = dungeon(name)
        if d and D.isSide(d, who.side) and (d.lo or 0) <= level + D.AHEAD then
            local states, carried, open, left, done, best = {}, 0, 0, 0, 0, 0
            for _, id in ipairs(D.questIds(name)) do
                local s = D.questState(d, id, who)
                if s then
                    states[#states + 1] = s
                    if s.kind == 'done' then done = done + 1
                    elseif s.kind == 'log' then carried = carried + 1
                    elseif s.kind == 'pick' or s.kind == 'step' or s.kind == 'level' then open = open + 1 end
                    if s.kind ~= 'done' and s.kind ~= 'closed' then
                        left = left + 1
                        best = math.max(best, s.level or 0)                -- the highest of its quests'
                    end
                end
            end
            local outgrown = d.hi and level > d.hi
            if not outgrown or left > 0 then
                local r = runs and runs[name]
                local status
                if left == 0 then status = done > 0 and 'all done' or 'no quests for you'
                elseif carried > 0 and open == 0 then status = 'ready'
                elseif carried + open == 0 then status = 'its quests start inside'
                else status = carried .. ' of ' .. (carried + open) .. ' in the log' end
                out[#out + 1] = {name = name, lo = d.lo, hi = d.hi, states = states, carried = carried, open = open, left = left,
                                 done = done, best = best > 0 and best or d.hi, status = status,
                                 runs = type(r) == 'table' and r.n or 0, outgrown = outgrown or nil}
            end
        end
    end
    return out
end

-- JOURNEY-08f (12-06, The Deadmines picked: "why aren't we doing the defias brotherhood quests for deadmines when i have
-- chosen deadmines as the dungeon": its step 1, talk to Wiley in Lakeshire, sat in his log done, its turn-in left out as
-- off the way, JOURNEY-08d): a dungeon quest whose chain is started (a step of the journal's chain for it finished or in
-- the log) has its steps on the trip wherever they are.
local function started(qid, who)
    local done, inLog = who.done or {}, who.inLog or {}
    for _, id in ipairs(FS.ask('Dungeon data', 'chain', qid) or {}) do
        if done[id] or inLog[id] then return true end
    end
    return false
end
-- JOURNEY-08f: where a step in the log is done: its first objective's spot (the quest data's), else its giver's (an
-- escort starts there)
-- JOURNEY-08j: the first spot of its objectives in the quest data, nil when it has none
function D.objectiveSpot(qid)
    for _, o in ipairs(FS.ask('Quest data', 'objectives', qid) or {}) do
        local sp = o.spots and o.spots[1]
        if sp then return {map = sp.map, x = sp.x, y = sp.y, name = sp.name or o.name} end
    end
    return nil
end
function D.workPlace(qid)
    local sp = D.objectiveSpot(qid)
    if sp then return sp end
    local q = quest(qid)
    for _, id in ipairs(q and q.sn or {}) do
        local n = FS.ask('Quest data', 'npc', id)
        if n and n.map and n.x and n.y then return {map = n.map, x = n.x, y = n.y, name = n.name, npc = id} end
    end
    return nil
end

-- QUEST-10c: what can be gathered for a dungeon now: picks {{id, title, npc, giver, place, forId, forTitle, n, of}} (its
-- quests open now and the steps open now), waits {{id, title, level, forTitle}} (from a level), chain {[id] = true};
-- JOURNEY-08e: turns, the earlier steps in the log ready to turn in, as picks are (the NPC they are turned in at).
-- JOURNEY-08f: doing, the earlier steps in the log not done yet {{id, title, place, forId, forTitle, n, of}}; a pick or
-- a turn of a started chain is marked started (never left out as off the way).
-- JOURNEY-08l (12-16, the same): a step's place in its chain, " (step 3 of 3 for Horrors in the Highland)"; a chain of one
-- earlier quest, or one whose place the journal's chain does not give (QuestieDB's earlier step alone), is " (first, for
-- Highland Hides)", never "step 1 of 1" or "step ? of ?"; a quest of the dungeon itself " (Excavation Site: Wetlands)".
function D.stepWords(pk, d)
    if type(pk) ~= 'table' or not pk.forTitle then return ' (' .. tostring(d) .. ')' end
    local n, of = tonumber(pk.n), tonumber(pk.of)
    if n and of and of > 1 then return ' (step ' .. n .. ' of ' .. of .. ' for ' .. tostring(pk.forTitle) .. ')' end
    return ' (first, for ' .. tostring(pk.forTitle) .. ')'
end
function D.gather(name, who)
    local d = dungeon(name)
    local out = {name = name, picks = {}, waits = {}, chain = {}, log = {}, turns = {}, doing = {}}
    if not d then return out end
    local seen, own = {}, {}
    for _, id in ipairs(D.questIds(name)) do own[id] = true end
    for _, id in ipairs(D.questIds(name)) do
        local s = D.questState(d, id, who)
        if s then
            if s.kind == 'log' then out.chain[id] = true; out.log[#out.log + 1] = {id = id, title = s.title} end
            if s.kind == 'pick' and not seen[id] then
                seen[id] = true
                out.picks[#out.picks + 1] = {id = id, title = s.title, npc = s.giver.npc, giver = s.giver.name,
                                             place = s.giver.place, level = s.level}
            elseif s.kind == 'step' then
                local st = s.step
                -- JOURNEY-08f: a step two of its quests share (the journal puts the whole Defias Brotherhood chain before
                -- Red Silk Bandanas too) is named for the quest the chain is named for
                local again = seen['e' .. st.id]
                if again and s.title == st.title then again.forId, again.forTitle = id, s.title end
                if st.kind == 'log' then
                    out.chain[st.id] = true
                    if st.complete and st.ender and not seen['t' .. st.id] then                      -- JOURNEY-08e
                        seen['t' .. st.id] = true
                        out.turns[#out.turns + 1] = {id = st.id, title = st.title, npc = st.ender.npc, giver = st.ender.name,
                                                     place = st.ender.place, forId = id, forTitle = s.title, n = st.n, of = st.of,
                                                     started = true}                                     -- JOURNEY-08f
                        seen['e' .. st.id] = out.turns[#out.turns]
                    elseif not st.complete and not seen['d' .. st.id] then                           -- JOURNEY-08f
                        seen['d' .. st.id] = true
                        -- JOURNEY-08l (12-16, Brightwell in Menethil Harbor: "Learn what happened to Ardin Grassman ·
                        -- Lost in the Thicket Things" pointed at Caitlin Grassman, who gave it, 0 yd away: "what is
                        -- happening here these quests don't make any sense"): a step that is one of this dungeon's own
                        -- quests, done inside it (the journal never says outside, the quest data has no spot for it), is
                        -- on the run (QUEST-10d): no place, never its giver's
                        local jq = own[st.id] and journalQuest(name, st.id)
                        local inside = (own[st.id] and not (jq and jq.out) and not D.objectiveSpot(st.id)) or nil
                        out.doing[#out.doing + 1] = {id = st.id, title = st.title, place = (not inside) and D.workPlace(st.id) or nil,
                                                     inside = inside, forId = id,
                                                     forTitle = s.title, n = st.n, of = st.of, started = true}
                        seen['e' .. st.id] = out.doing[#out.doing]
                    end
                elseif st.kind == 'pick' and st.giver and not seen[st.id] then
                    seen[st.id] = true
                    out.picks[#out.picks + 1] = {id = st.id, title = st.title, npc = st.giver.npc, giver = st.giver.name,
                                                 place = st.giver.place, forId = id, forTitle = s.title, n = st.n, of = st.of,
                                                 started = started(id, who) or nil}                     -- JOURNEY-08f
                    seen['e' .. st.id] = out.picks[#out.picks]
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
-- JOURNEY-08n (12-16, Brightwell, Excavation Site: Wetlands: "what we need to do for "go to dungeon" is then after the
-- dungeon turn in all the quests"): after the run, what of the dungeon is left in his log. turns {{id, title, npc, giver,
-- place}}: each quest of it ready to turn in at a giver outside it (the quest data's ender, wherever he stands: Menethil,
-- Ironforge, Redridge), and each earlier step of one ready (JOURNEY-08e); left {{id, title, inside}}: a quest of it not
-- finished in the run, or finished with its giver inside the dungeon (inside), kept in his log for another run.
function D.afterRun(name, who)
    local d = dungeon(name)
    local out = {name = name, turns = {}, left = {}}
    if not d then return out end
    local log, inLog, seen = who.log or {}, who.inLog or {}, {}
    for _, id in ipairs(D.questIds(name)) do
        if inLog[id] and not seen[id] then
            seen[id] = true
            local q, e = quest(id), log[id]
            local ender = q and D.ender(q)
            if ender and D.ofMap(d, ender.place.map) then ender = nil end           -- its giver inside the instance (QUEST-10k)
            local t = (q and q.n) or title(id)
            if e and e.complete and ender then
                out.turns[#out.turns + 1] = {id = id, title = t, npc = ender.npc, giver = ender.name, place = ender.place}
            else
                out.left[#out.left + 1] = {id = id, title = t, inside = (e and e.complete) and true or nil}
            end
        end
    end
    for _, tk in ipairs(D.gather(name, who).turns or {}) do                                -- JOURNEY-08e
        if not seen[tk.id] then seen[tk.id] = true; out.turns[#out.turns + 1] = tk end
    end
    return out
end

-- QUEST-09, 09a, 09b, JOURNEY-08: one pass over the dungeons for a character: the ready ones (every quest it can gather
-- now is in its log, at least one; best at the highest of their levels) and the waiting ones (one of its quests in the
-- log; how many are still to fetch). A quest grey to it, or past QUEST-09's reach, holds nothing back.
local passCache = {}
local function signature(who)
    local n, ids = 0, {}
    for _ in pairs(who.done or {}) do n = n + 1 end
    for id in pairs(who.inLog or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    return table.concat({tostring(who.key), tostring(who.level), n, table.concat(ids, ',')}, '|')
end
function D.pass(who)
    local sig = signature(who)
    local c = passCache[tostring(who.key)]
    if c and c.sig == sig then return c.out end
    local out = {ready = {}, waiting = {}}
    local level = who.level or 1
    local runs = who.key == FS.game.me() and (mine() or {}).runs or nil
    for _, name in ipairs(names()) do
        local d = dungeon(name)
        if d and D.isSide(d, who.side) then
            local carried, missing, best, ids = 0, 0, 0, {}
            for _, id in ipairs(D.questIds(name)) do
                local q = quest(id)
                local s = q and D.questState(d, id, who)
                local inReach = q and (q.l or 0) <= level + D.REACH and level - (q.l or level) < D.GREY_GAP
                if s and s.kind == 'log' then
                    carried, best = carried + 1, math.max(best, q.l or 0)
                    ids[#ids + 1] = id
                elseif s and inReach and (s.kind == 'pick' or (s.kind == 'step' and (s.step.kind == 'pick' or s.step.kind == 'log'))) then
                    missing = missing + 1
                end
            end
            if carried > 0 then
                out.waiting[#out.waiting + 1] = {name = name, carried = carried, missing = missing, best = best,
                                                 lo = d.lo, hi = d.hi}
            end
            if carried > 0 and missing == 0 then
                local r = runs and runs[name]
                out.ready[#out.ready + 1] = {name = name, carried = carried, best = best, lo = d.lo, hi = d.hi, ids = ids,
                    second = (type(r) == 'table' and (r.n or 0) > 0 and not r.inside) or nil}       -- QUEST-10f
            end
        end
    end
    local function order(a, b) if a.best ~= b.best then return a.best < b.best end return a.name < b.name end
    table.sort(out.ready, order)
    table.sort(out.waiting, order)
    passCache[tostring(who.key)] = {sig = sig, out = out}
    return out
end

---------------------------------------------------------------------------------------------- the ready notice
-- QUEST-09a: a dungeon ready is said once in chat (no sound: only the AFK alarm sounds) and noted on the To do, a note that
-- never takes the button. In a party with his partner (the party link), the party is right for it only when it is ready
-- for her too (her log as her copy told it); until then the party's own dungeon rows (JOURNEY-08) fetch what is missing.
local readyShown = {}
function D.notice()
    local s = mine()
    if not s then return end
    s.said = s.said or {}
    local me = D.me()
    local partner = FS.ask('Party link', 'who')
    -- JOURNEY-01 (11-29: "i want to do these with lenna mostly in partner mode"): the partner last met is named alone
    if partner and partner.name then s.lastPartner = tostring(partner.name):match('^(%S+)') end
    local theirs = {}
    if partner then for _, d in ipairs(D.pass(partner).ready) do theirs[d.name] = d end end
    local now = {}
    for _, d0 in ipairs(D.pass(me).ready) do
        -- QUEST-15k (12-11, "Hall of Thanes is ready for a second run" beside "Abandon The Restless Dead"): the quests his
        -- Quick button offers to let go (QUEST-15j) are not carried for it; none left, it is not ready
        local d = d0
        local kept, best = 0, 0
        for _, id in ipairs(d0.ids or {}) do
            if not FS.ask('Quests', 'lettingGo', id) then
                kept = kept + 1
                local q = quest(id)
                best = math.max(best, q and q.l or 0)
            end
        end
        if kept < d0.carried then
            d = kept > 0 and {name = d0.name, carried = kept, best = best, lo = d0.lo, hi = d0.hi, second = d0.second} or nil
        end
        if d and (not partner or theirs[d.name]) then
            now[d.name] = true
            local who = partner and (' for you and ' .. tostring(partner.name):match('^(%S+)')) or ''
            if not partner and s.lastPartner then who = ', best with ' .. s.lastPartner end
            local words = d.name .. (d.second and ' is ready for a second run' or ' is ready') .. who .. ': ' .. d.carried
                .. (d.carried == 1 and ' quest' or ' quests') .. ' in your log, best at ' .. d.best
            if not s.said[d.name] then
                s.said[d.name] = FS.game.time()
                FS.game.say(words .. '.')
            end
            local ent = D.entrance(d.name)
            local entPlace = ent and {map = ent.map, x = ent.x, y = ent.y, name = d.name .. ' entrance'} or nil
            local wl = entPlace and FS.ask('Way in', 'lead', {dungeon = d.name}, entPlace, words) or {}   -- ROUTE-25c: its menu
            D:need('ready:' .. d.name, {words = words, urgency = 'way', near = true,
                why = 'Every quest for it you can carry now is in your log (QUEST-09a); no rush, it waits for you',
                wait = 'A note: run it when you like, best near the top of its levels (QUEST-09)',
                place = entPlace, way = wl.way})
        end
    end
    for name in pairs(readyShown) do if not now[name] then D:drop('ready:' .. name) end end
    for name in pairs(s.said) do if not now[name] then s.said[name] = nil end end       -- said again once it was not ready
    readyShown = now
end

------------------------------------------------------------------------------------------------- inside a dungeon
-- QUEST-10e: the dungeon he is in (the journal's names for the game's instance id, else its name), each boss's kill
-- there kept in the order met: the run's, and the account's last order for that dungeon.
function D.namesFor(id, zone)
    local out = {}
    local byId = id and FS.ask('Dungeon data', 'byInstance', id)
    for _, n in ipairs(names()) do
        if byId and (n == byId or n:find('^' .. byId:gsub('%p', '%%%0') .. ':')) then out[#out + 1] = n end
    end
    if #out == 0 and zone and zone ~= '' then
        for _, n in ipairs(names()) do
            local bare = n:gsub('^Lower ', ''):gsub('^Upper ', ''):gsub(':.*$', '')
            if n == zone or bare == zone then out[#out + 1] = n end
        end
    end
    return out
end

function D.where()
    local s = mine()
    if not s then return end
    local inst = FS.game.instance()
    s.runs = s.runs or {}
    local now = FS.game.time()
    if inst and (inst.kind == 'party' or inst.kind == 'raid') then
        local list = D.namesFor(inst.id, inst.name)
        if #list == 0 then s.here = nil; D.runRow(); return end
        local was = s.here
        s.here = {names = list, id = inst.id, zone = inst.name, at = (type(was) == 'table' and was.at) or now}
        for _, n in ipairs(list) do
            local r = type(s.runs[n]) == 'table' and s.runs[n] or {n = 0}
            if not r.inside and (not r.leftAt or now - r.leftAt > D.RUN_GAP or (r.n or 0) == 0) then  -- QUEST-10f
                r.n, r.start, r.walk = (r.n or 0) + 1, now, {}
            end
            r.inside = true
            s.runs[n] = r
        end
        if not was then D:announce('entered', list[1]) end
    elseif s.here then
        local left = s.here.names and s.here.names[1]
        s.here = nil
        for _, r in pairs(s.runs) do if type(r) == 'table' and r.inside then r.inside, r.leftAt = nil, now end end
        D:announce('left', left)
    end
    D.runRow()
end

local function norm(x)
    x = tostring(x or ''):lower():gsub('%s+slain$', ''):gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (x:gsub('^%s+', ''):gsub('%s+$', ''))
end
-- The boss a kill line names, of these dungeons (its name or an alias).
local function bossNamed(list, killed)
    for _, name in ipairs(list or {}) do
        local d = journal(name)
        for _, b in ipairs(d and d.bosses or {}) do
            if b[1] == killed then return name, b[1] end
            for _, a in ipairs(b[4] or {}) do if a == killed then return name, b[1] end end
        end
    end
end
-- The game's kill line, "%s dies, you gain %d experience." (COMBATLOG_XPGAIN_FIRSTPERSON).
local function killed(text)
    if type(text) ~= 'string' then return nil end
    local mid = FS.game.killLineMiddle()
    local at = mid ~= '' and text:find(mid, 1, true)
    if not at or at <= 1 then return nil end
    return text:sub(1, at - 1)
end
function D.kill(text)
    local s = mine()
    local here = s and s.here
    local who = killed(text)
    if not (type(here) == 'table' and who) then return end
    local name, boss = bossNamed(here.names, who)
    if not name then return end
    local r = s.runs[name] or {n = 1}
    r.walk = type(r.walk) == 'table' and r.walk or {}
    for _, b in ipairs(r.walk) do if b == boss then return end end
    r.walk[#r.walk + 1] = boss
    s.runs[name] = r
    if #r.walk >= 2 then
        local acct = D:saved()
        acct.walk = acct.walk or {}
        local order = {}
        for i, b in ipairs(r.walk) do order[i] = b end
        acct.walk[name] = {order = order, at = FS.game.time()}
    end
    D.runRow()
end

-- QUEST-10e: the run's order: the bosses as he met them on his last run there, those not met then after them in the
-- journal's order: {{name, npc, rare, n}}.
function D.runOrder(name)
    local d = journal(name)
    if not d then return {} end
    local acct = D:saved() or {}
    local walked = acct.walk and acct.walk[name] and acct.walk[name].order or {}
    local out, used, byName = {}, {}, {}
    for _, b in ipairs(d.bosses or {}) do
        byName[b[1]] = b
        for _, a in ipairs(b[4] or {}) do byName[a] = b end
    end
    for _, w in ipairs(walked) do
        local b = byName[w]
        if b and not used[b[1]] then used[b[1]] = true; out[#out + 1] = b end
    end
    for _, b in ipairs(d.bosses or {}) do if not used[b[1]] then used[b[1]] = true; out[#out + 1] = b end end
    local list = {}
    for i, b in ipairs(out) do list[i] = {name = b[1], npc = b[2], rare = b[3] or nil, n = i} end
    return list
end

-- QUEST-10i: a creature named "[DNT] ..." (Destruction in Deadmines' "[DNT] Kill Credit: Place Explosives") is the game's
-- counter for an objective, never a mob he meets
local function counterOnly(m)
    local mob = FS.ask('Quest data', 'mob', m)
    return mob ~= nil and tostring(mob.n or ''):find('^%[DNT%]') ~= nil
end
-- The mobs an objective is met at (QuestieDB): a kill's mob, an item's droppers.
local function objectiveMobs(q, o)
    local want, set = norm(o and o.name), {}
    local function nameOk(n) local m = norm(n); return m ~= '' and (m == want or want:find(m, 1, true) or m:find(want, 1, true)) end
    for _, m in ipairs(q.k or {}) do
        local mob = FS.ask('Quest data', 'mob', m)
        if mob and nameOk(mob.n) then set[m] = true end
    end
    for _, kc in ipairs(q.kc or {}) do
        local credit = FS.ask('Quest data', 'mob', kc[1])
        if credit and nameOk(credit.n) then for _, m in ipairs(kc[2] or {}) do set[m] = true end end
    end
    for _, it in ipairs(q.i or {}) do
        local item = FS.ask('Quest data', 'item', it)
        if item and nameOk(item.n) then for _, m in ipairs(item.nd or {}) do set[m] = true end end
    end
    if next(set) == nil and #(q.k or {}) == 1 and #(q.i or {}) == 0 and not counterOnly(q.k[1]) then set[q.k[1]] = true end
    for m in pairs(set) do if counterOnly(m) then set[m] = nil end end                         -- QUEST-10i
    return set
end
-- QUEST-10e: the boss an objective is met at ({name, n, of}), or nil "on the way" (an ordinary mob gives it).
function D.bossOf(order, q, o)
    local set = q and objectiveMobs(q, o) or {}
    local trash = false
    for m in pairs(set) do
        local isBoss = false
        for _, b in ipairs(order) do if b.npc == m then isBoss = true end end
        if not isBoss then
            local mob = FS.ask('Quest data', 'mob', m)
            if not (mob and (mob.rk == 2 or mob.rk == 3 or mob.rk == 4)) then trash = true end
        end
    end
    if trash then return nil end
    local want = norm(o and o.name)
    for _, b in ipairs(order) do
        if set[b.npc] or (want ~= '' and want:find(norm(b.name), 1, true)) then return {name = b.name, n = b.n, of = #order} end
    end
    return nil
end

-- QUEST-10e: inside, the next objective left of his log's quests of this dungeon, in the order of the run: those an
-- ordinary mob gives first ("on the way"), then each at its boss. No place (the game gives none inside, Q-MAP-01).
-- QUEST-10i (12-06, just inside The Deadmines: "i'm in a dungeon why is this 2nd todo happening and todo????????": the
-- To do "On the way: Explosives placed 0/1 · Destruction in Deadmines"): a quest the journal says is done outside the
-- instance (Oh Brother..., Collecting Memories) is no row inside it; an objective no mob gives (placing the explosives
-- by the forge) is "Inside: ..." after the bosses' rows, never "on the way".
function D.runList()
    local s = mine()
    local here = s and s.here
    if type(here) ~= 'table' then return {} end
    local list = {}
    for _, name in ipairs(here.names or {}) do
        local order = D.runOrder(name)
        local ids = {}
        for _, id in ipairs(D.questIds(name)) do ids[id] = true end
        for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
            local q = ids[tonumber(e.id)] and quest(e.id)
            local jq = q and journalQuest(name, tonumber(e.id))
            if q and not e.complete and not (jq and jq.out) then                                 -- QUEST-10i
                for _, o in ipairs(e.objs or {}) do
                    if not o.done then
                        local b = D.bossOf(order, q, o)
                        local none = not b and next(objectiveMobs(q, o)) == nil                    -- QUEST-10i
                        local prog = (o.have and o.need) and (' ' .. o.have .. '/' .. o.need) or ''
                        list[#list + 1] = {n = b and b.n or (none and 1000 or 0), q = tonumber(e.id),
                            words = (b and ('Kill ' .. b.name .. ' · boss ' .. b.n .. ' of ' .. b.of)
                                or ((none and 'Inside: ' or 'On the way: ') .. tostring(o.name) .. prog)) .. ' · ' .. tostring(e.title),
                            dungeon = name}
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n < b.n end return a.words < b.words end)
    return list
end
D.runQuest = nil                       -- QUEST-10j: the quest of the run's row the To do leads, inside
function D.runRow()
    local list = D.runList()
    D.runQuest = list[1] and list[1].q or nil
    if #list == 0 then D:drop('run'); return end
    local rest = {}
    for i = 2, math.min(#list, 8) do rest[#rest + 1] = list[i].words end
    D:need('run', {words = list[1].words, urgency = 'now',
        why = 'In ' .. tostring(list[1].dungeon) .. ', in the order it is walked (QUEST-10e)'
            .. (#rest > 0 and (':\n' .. table.concat(rest, '\n')) or '')})
end

------------------------------------------------------------------------------------------------------------- asks
D:answer('me', D.me)
D:answer('board', function(who) return D.board(who or D.me()) end)
D:answer('pass', function(who) return D.pass(who or D.me()) end)
D:answer('waiting', function(who) return D.pass(who or D.me()).waiting end)
D:answer('ready', function(who) return D.pass(who or D.me()).ready end)
D:answer('gather', function(name, who) return D.gather(name, who or D.me()) end)
D:answer('stepWords', function(pk, d) return D.stepWords(pk, d) end)                     -- JOURNEY-08l
D:answer('afterRun', function(name, who) return D.afterRun(name, who or D.me()) end)     -- JOURNEY-08n
D:answer('needs', function(name, who) return D.needs(name, who or D.me()) end)             -- DUNGEON-07
D:answer('state', function(name, qid, who) local d = dungeon(name); return d and D.questState(d, tonumber(qid), who or D.me()) end)
D:answer('questIds', D.questIds)
D:answer('ofQuest', D.ofQuest)
D:answer('entrance', D.entrance)
D:answer('runOrder', D.runOrder)
D:answer('here', function() local s = mine(); return s and s.here and s.here.names or nil end)
D:answer('runQuest', function() return D.runQuest end)                                   -- QUEST-10j
D:answer('runList', function() return D.runList() end)                                   -- DUNGEON-08a: the run's rows
D:answer('runs', function() local s = mine(); return s and s.runs or {} end)
D:answer('debug', function()
    local s = mine() or {}
    local me = D.me()
    local p = D.pass(me)
    local ready, waiting = {}, {}
    for _, d in ipairs(p.ready) do ready[#ready + 1] = d.name .. ' (' .. d.carried .. ', best ' .. d.best .. ')' end
    for _, d in ipairs(p.waiting) do waiting[#waiting + 1] = d.name .. ' (' .. d.carried .. ' in, ' .. d.missing .. ' to fetch)' end
    return {here = s.here, runs = s.runs, ready = ready, waiting = waiting, said = s.said}
end)

----------------------------------------------------------------------------------------------------------- events
local queued = false
local function soon()
    if queued then return end
    queued = true
    D:task(function() queued = false; D.notice(); D.runRow() end, {label = 'dungeons'})
end
for _, e in ipairs({'Quests.logChanged', 'Quests.doneChanged', 'Quests.turnedIn', 'Characters.levelUp', 'Core.ready',
                   'Quests.dropsChanged'}) do                                                  -- QUEST-15k
    D:listen(e, soon)
end
D:listen('Party link.heard', function(kind) if kind == 'L' or kind == 'D' or kind == 'H' then soon() end end)
D:listen('Party link.left', soon)
D:listen('PLAYER_ENTERING_WORLD', D.where)                                                -- Q-MAP-02
D:listen('ZONE_CHANGED_NEW_AREA', D.where)
D:listen('CHAT_MSG_COMBAT_XP_GAIN', D.kill)

-- Find (the blueprint's "a dungeon or raid entrance: Dungeons, from the dungeon journal"; UI-44a, 44c): 'dungeons' (or
-- 'dungeon', 'raids', 'dungeons & raids', 'instances') lists every dungeon and raid of his side with an entrance the journal
-- knows, its level range and how it fits him: fits (his level in it), soon (3 levels or fewer above), higher, outgrown.
-- Each leads to its entrance; the journal's words on how to get in are its why. (A dungeon's own name is Dungeon data's.)
D.FIND_WORDS = {dungeon = true, dungeons = true, raid = true, raids = true, ['dungeons & raids'] = true,
                ['dungeons and raids'] = true, instance = true, instances = true}
D.YELLOW_LEVELS = 3          -- UI-44a: a little above him (ArthasForever2's)
function D.fit(d, level)
    if not (d.lo and level) then return nil end
    if level > (d.hi or d.lo) then return 'outgrown' end
    if level >= d.lo then return 'fits' end
    if d.lo - level <= D.YELLOW_LEVELS then return 'soon' end
    return 'higher'
end
D:answer('find', function(words)
    if not D.FIND_WORDS[words] then return nil end
    local who = D.me()
    local out = {}
    for _, name in ipairs(names()) do
        local d = dungeon(name)
        local ent = d and D.entrance(name)
        if d and ent and D.isSide(d, who.side) then
            local fit = D.fit(d, who.level)
            out[#out + 1] = {kind = 'dungeon', name = name, from = 'journal', lo = d.lo, hi = d.hi, fit = fit,
                             blo = d.blo or d.lo,                                                     -- DUNGEON-07
                             words = name .. ' (' .. tostring(d.lo) .. '-' .. tostring(d.hi) .. ')' .. (fit and (' · ' .. fit) or ''),
                             why = ent.how, place = {map = ent.map, x = ent.x, y = ent.y, name = name .. ' entrance'}}
        end
    end
    return out
end)
