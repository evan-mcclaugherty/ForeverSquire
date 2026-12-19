-- Quest rows (RULES.md QUEST-06a, QUEST-06b; 11-24: "2. looks fantastic. 3. yes. 4. go"): each quest in the playing
-- character's log, located from the quest data (Core/QuestData.lua QD.locate) and made one row of the To do:
--   * not done: its first open objective that has a spot, "Kill Defias Pillager 3/8", "Collect Murloc Eye 1/3", at the
--     nearest of its spots (the errands pick it as he moves: place.alts);
--   * every objective done (or none to do): "Turn in Westfall Stew · Salma Saldean", at the NPC or object that takes it,
--     where he has seen that NPC himself first (Find's sightings), else QuestieDB's spot.
-- Out of town they lead the To do and the arrow; in a town only a turn-in on this map shows (one of its stops). An
-- objective with no spot shows greyed ("drops from many mobs", "where: unknown") and never leads the arrow.
local _, NS = ...
local U = NS.U
local Q = {}
NS.QuestRows = Q
NS.Store.KINDS.questFails = 'character'    -- QUEST-25a: {[quest id] = {n fails, at, failedNow, giveUp}} (Game/Readers.lua)
NS.Store.KINDS.questRewards = 'character'  -- QUEST-08: each quest's rewards read, its pick and slots (Game/QuestRewards.lua)
NS.Store.KINDS.partner = 'character'       -- QUEST-13a: what his partner's copy told (Game/Partner.lua)
NS.Store.KINDS.partnerPlan = 'character'   -- QUEST-13b..e: the comparison: {name, gap, mode, shared, solo, share, theirs, adventure}
NS.Store.KINDS.questTrip = 'character'     -- QUEST-26a/c: {back = {level, at, target = {name, map, x, y, train}}} or {town = {level, at, name}}
Q.GIVE_UP_AT = 2                            -- QUEST-25a: fails before giving it up is offered (his: "after 2 fails")
Q.TRIP_KEEP = 3 * 3600                      -- QUEST-10g: seconds a dungeon trip leads at most (Game/DungeonRun.lua's)
-- QUEST-26k: a quest of his log picked up on the way, its work saved for the next trip (the route's own list for the
-- level of the trip it weighed last).
function Q.savedForNextTrip(ctx, id)
    local l = ctx:fact('questLater', ctx.char)
    if type(l) ~= 'table' then return false end
    local lv = l[tonumber(id) or -1]
    if not lv then return false end
    local r = ctx:fact('questRoute', ctx.char)
    local trip = type(r) == 'table' and r.trip
    return type(trip) == 'table' and tonumber(trip.level) == tonumber(lv)
end
Q.QUEST_WORK = {['quest-obj'] = true, ['quest-turnin'] = true, ['quest-pickup'] = true, ['quest-go'] = true}   -- QUEST-13b

function Q.npcPlace(ctx)
    return function(npc)
        local seen = ctx:ref('seen.npcs', npc)
        if type(seen) == 'table' and seen.map and seen.x and seen.y then
            return {map = seen.map, x = seen.x, y = seen.y}, seen.name
        end
        local r = NS.QuestieData and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
        if r and r[4] and r[5] and r[6] then return {map = r[4], x = r[5] / 100, y = r[6] / 100}, r[1] end
    end
end

-- "Kill Defias Pillager 3/8", "Collect Murloc Eye 1/3"; another kind as the game words it.
function Q.objectiveText(o)
    local name = o.target or o.name or '?'
    local count = (o.have and o.need) and (' ' .. o.have .. '/' .. o.need) or ''
    if o.kind == 'monster' then return 'Kill ' .. name .. count end
    if o.kind == 'item' then return 'Collect ' .. name .. count end
    return tostring(o.raw or o.name or name)
end

-- QUEST-06h (11-24: "Turn in Camping 101: First Aid" led him to Michelle Belle with the quest not finished): ready to turn
-- in only when the game says the quest is complete (its log reads it for every quest)
local function allDone(lq)
    return lq.complete == true
end
-- QUEST-06h: an objective "Raise your first aid skill to 20" counts his skill as the game reports it ("First Aid 14/20").
Q.SKILL_OBJ = '^[Rr]aise your (.-) skill to (%d+)'
function Q.skillObjectives(L, skills)
    for _, o in ipairs(L and L.objectives or {}) do
        local name, target = tostring(o.name or ''):match(Q.SKILL_OBJ)
        if name and target then
            local rank
            for k, v in pairs(type(skills) == 'table' and skills or {}) do
                if tostring(k):lower() == name:lower() and type(v) == 'table' then rank, name = tonumber(v.rank), k end
            end
            o.skill, o.need = name, tonumber(target)
            o.have = rank or 0
            o.done = (rank or 0) >= tonumber(target)
            o.name = name:sub(1, 1):upper() .. name:sub(2)
        end
    end
end
-- The quest data asks for something the game's log did not list (a read that came back empty): wait for the next.
local function unread(lq, L)
    if #(lq.objs or {}) > 0 or lq.complete then return false end
    if not L.known then return true end                         -- a quest the data lacks, its log empty: nothing to go on
    local q = NS.QData.quest(lq.id)
    return q ~= nil and (q.k or q.o or q.i or q.kc or q.tr) ~= nil
end
-- Spots on the map he is on first (the errands then pick the nearest; the row's own place is already in his zone).
local function nearFirst(spots, here)
    if not here then return spots end
    local out, rest = {}, {}
    for _, s in ipairs(spots) do
        if s.map == here then out[#out + 1] = s else rest[#rest + 1] = s end
    end
    for _, s in ipairs(rest) do out[#out + 1] = s end
    return out
end
-- The place's name: the mob or object at the spot (an item's dropper), else the target.
local function placeOf(name, spots)
    local s = spots[1]
    return {name = s.name or name, map = s.map, x = s.x, y = s.y, alts = #spots > 1 and spots or nil}
end

-- QUEST-18b: the quest's objectives for the panel's card: {name, have, need, done}.
function Q.objectives(L)
    local out = {}
    for _, o in ipairs(L.objectives or {}) do
        local name = tostring(o.target or o.name or '?'):gsub('%s+slain$', '')
        out[#out + 1] = {name = name, have = o.have, need = o.need, done = o.done or nil}
    end
    return out
end

-- The rows for one quest of the log; out = list the rule turns into reminders.
-- QUEST-06l (11-24, The Third Fleet's mead greyed "where: unknown"): the vendors of his side that sell an item objective,
-- as spots {map, x, y, name = the vendor}; side 'A' or 'H' (nil: any).
local function norm(x)
    x = tostring(x or ''):lower():gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (x:gsub('^%s+', ''):gsub('%s+$', ''))
end
function Q.vendorSpots(qid, o, side)
    local QD = NS.QData
    local q = QD.quest(tonumber(qid))
    local D = NS.QuestieData
    if not (q and D and D.npcs) then return nil end
    local want = norm(o.target or o.name)
    local out = {}
    for _, it in ipairs(q.i or {}) do
        local item = QD.item(it)
        local n = item and norm(item.n) or ''
        if item and item.v and (#q.i == 1 or (n ~= '' and (n == want or want:find(n, 1, true) or n:find(want, 1, true)))) then
            for _, v in ipairs(item.v) do
                local row = D.npcs[v]
                if row and row[4] and (not side or tostring(row[3]):find(side, 1, true)) then
                    out[#out + 1] = {map = row[4], x = row[5] / 100, y = row[6] / 100, n = 1, name = row[1]}
                end
            end
        end
    end
    return out
end

-- QUEST-08: the reward a turn-in takes, in words: " · its reward: Tunneler's Boots, an upgrade" / "..., to sell".
function Q.rewardText(rewards, qid)
    local r = type(rewards) == 'table' and (rewards[tonumber(qid)] or rewards[tostring(qid)]) or nil
    local pick = type(r) == 'table' and r.pick or nil
    if type(pick) ~= 'table' or not pick.name then return nil end
    return ' · its reward: ' .. tostring(pick.name) .. (pick.how == 'upgrade' and ', an upgrade' or ', to sell')
end

-- anyMap (JOURNEY-02a): the plan's turn-in, a row in a town too wherever it is.
function Q.rows(lq, L, inTown, here, side, anyMap)
    if unread(lq, L) then return nil end
    local id = tostring(lq.id)
    if allDone(lq) then
        local spots = L.turnIn
        local who = L.turnInName
        local text = 'Turn in ' .. tostring(lq.title) .. (who and (' · ' .. who) or '')
        if #spots > 0 then
            if inTown and not anyMap then
                local mine = {}
                for _, s in ipairs(spots) do if here and s.map == here then mine[#mine + 1] = s end end
                if #mine == 0 then return nil end
                spots = mine
            end
            return {id = 'quest:' .. id, kind = 'quest-turnin', text = text, place = placeOf(who or lq.title, spots)}
        end
        if inTown then return nil end
        return {id = 'quest:' .. id, kind = 'quest-turnin', text = text, grey = 'where: unknown'}
    end
    -- QUEST-27c (11-27: Gathering Materials showed its Linen Cloth "on your way" and never its Charged Rift Gems): an
    -- objective with a place that is no background one comes first
    local open, first, bgOpen
    for _, o in ipairs(L.objectives) do
        if not o.done then
            first = first or o
            if #o.spots > 0 then
                local bg = not o.skill and (o.ckind == 'monster' or o.ckind == 'item') and NS.QData.background(o.spots)
                if not bg then open = o; break end
                bgOpen = bgOpen or o
            end
        end
    end
    open = open or bgOpen
    -- QUEST-06h: every objective reads done yet the game says the quest is not: its first objective, as the game words it
    open = open or first or L.objectives[1]
    if not open then return nil end
    local row = {id = 'quest:' .. id, kind = 'quest-obj', text = Q.objectiveText(open),
        prog = (open.have and open.need and open.need > 0) and {open.have, open.need} or nil,
        objIds = (open.ckind == 'monster' or open.ckind == 'item') and open.ids or nil}           -- JOURNEY-15: marked
    -- QUEST-27 (11-25: "kill snow leapards if you see them on your way"): spawns spread wide: on the way, no stop
    if not open.skill and (open.ckind == 'monster' or open.ckind == 'item') and NS.QData.background(open.spots or {}) then
        row.background = {ids = open.ids, spots = open.spots, name = open.target or open.name,
            item = open.ckind == 'item' or nil}
    end
    -- QUEST-06i: in a town an objective waits for the field, unless it is the one he is working on (Core/Errands.lua)
    if inTown then row.townWait = true end
    if open.skill then                                                      -- a skill to raise: his crafting, no place
        row.text = 'Raise ' .. tostring(open.name) .. ' to ' .. tostring(open.need) .. ' (' .. tostring(open.have) .. '/'
            .. tostring(open.need) .. ')'
        row.grey = 'Raise it by crafting ' .. tostring(open.name) .. ' (the Professions tab)'
        return row
    end
    if not first and open.done then row.grey = 'The game says it is not finished yet' end
    local buy = (#(open.spots or {}) == 0 and open.kind == 'item') and Q.vendorSpots(lq.id, open, side) or nil
    if buy and #buy > 0 then                                                 -- QUEST-06l
        row.text = 'Buy ' .. tostring(open.target or open.name) .. ((open.have and open.need) and (' ' .. open.have .. '/'
            .. open.need) or '')
        local near = nearFirst(buy, here)
        row.place = placeOf(near[1].name, near)
    elseif #(open.spots or {}) > 0 then
        row.place = placeOf(open.target or open.name, nearFirst(open.spots, here))
    else
        -- QUEST-10d (11-24, his saved log: "Kill Gnoam Sprecklesprocket" placed on the Deadmines' own map at no
        -- coordinates): out of a dungeon, an objective met only inside it is no trip
        local dn = Q.dungeonOf(lq.id)
        row.grey = (dn and ('In ' .. dn .. ': on the run')) or (open.many and 'drops from many mobs') or 'where: unknown'
    end
    return row
end

-- QUEST-10a: the dungeon a quest is of: the journal's, else QuestieDB's.
function Q.dungeonOf(qid)
    local dn = NS.DData and NS.DData.ofQuest(qid)
    if dn then return dn end
    return NS.QData and (NS.QData.dungeonOf(tonumber(qid))) or nil
end

-- QUEST-10e (QUEST-10: "inside, the objectives in the order the dungeon is walked"): inside the dungeon, every objective
-- left of a quest of it is its own row, in the run's order: an ordinary mob's first ("on the way"), then each at its boss.
function Q.insideRows(lq, L, order)
    local q = NS.QData.quest(tonumber(lq.id))
    local out = {}
    for i, o in ipairs(L.objectives or {}) do
        if not o.done then
            local b = NS.DData.bossOf(order, q, o)
            out[#out + 1] = {id = 'quest:' .. tostring(lq.id) .. ':' .. i, kind = 'quest-obj',
                text = Q.objectiveText(o) .. (b and (' · ' .. b.name .. ', boss ' .. b.n .. ' of ' .. b.of) or ' · on the way'),
                seq = (b and b.n or 0) * 100 + i,
                prog = (o.have and o.need and o.need > 0) and {o.have, o.need} or nil}
        end
    end
    return out
end

-- QUEST-27b: whether any other objective of his on this map (not a background one, not over his level) or a pickup the
-- route takes here is left: then a background objective stays on the way.
function Q.otherWorkHere(ctx, log, skipId, here, npcPlace)
    local QD = NS.QData
    local rt = ctx:mine('questRoute')
    if type(rt) == 'table' and rt.map == here and #(rt.take or {}) > 0 then return true end
    local myLevel = ctx:level()
    for _, lq in ipairs(log.quests or {}) do
        if lq.id and lq.id ~= skipId and not lq.failed and not lq.complete
            and not (tonumber(lq.level) and myLevel and tonumber(lq.level) > myLevel) then
            local L = QD.locate(lq, npcPlace)
            for _, o in ipairs(L.objectives or {}) do
                if not o.done and not o.skill then
                    for _, s in ipairs(o.spots or {}) do
                        if s.map == here and not QD.background(o.spots) then return true end
                    end
                end
            end
        end
    end
    return false
end

-- JOURNEY-01a: whether the plan has reached a quest's objective step: true when every step before it is done or crossed,
-- false before, nil when the plan has no such step.
function Q.planReached(lplan, q, log)
    local inLog = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) then inLog[tonumber(e.id)] = e end end
    local done = NS.QuestsDone and NS.QuestsDone.set and NS.QuestsDone.set() or {}
    local crossed = type(lplan.crossed) == 'table' and lplan.crossed or {}
    local key = 'obj:' .. tostring(q)
    local all = true
    for _, st in ipairs(lplan.steps or {}) do
        if st.k == key then return all end
        local sq = tonumber(st.q)
        local e = sq and inLog[sq]
        local finished = crossed[st.k] or not sq or done[sq]
            or (st.kind == 'pick' and e) or (st.kind == 'obj' and e and e.complete)
        if not finished then all = false end
    end
    return nil
end

-- JOURNEY-01..03: the level plan standing for this character's level (Game/LevelPlan.lua), or nil.
function Q.planOf(ctx)
    local p = ctx:mine('levelPlan')
    if type(p) ~= 'table' or tonumber(p.level) ~= ctx:level() or type(p.steps) ~= 'table' then return nil end
    local LP = NS.LevelPlan
    if ctx.current and LP and LP.applies and not LP.applies() then return nil end
    return p
end

NS.Rules.add{id = 'QUEST-06b', title = 'Your quests, located', wants = function(ctx)
    local QD = NS.QData
    if not (ctx.current and QD and QD.loaded()) then return end
    local log = ctx:mine('quests')
    if type(log) ~= 'table' then return end
    local lplan = Q.planOf(ctx)                                                                -- JOURNEY-01
    -- JOURNEY-02a (11-27, Thelsamar: the plan's next step, a turn-in at Lakeshire, had no row in the town): the plan's
    -- turn-ins still to do are rows wherever he stands
    local planTurn = {}
    local inLogIds = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) then inLogIds[tonumber(e.id)] = true end end
    for _, st in ipairs(lplan and lplan.steps or {}) do
        local cx = type(lplan.crossed) == 'table' and lplan.crossed[st.k]
        local q = tonumber(st.q)
        if st.kind == 'turn' and q and (not cx or (inLogIds[q] and cx ~= 'failed' and cx ~= 'dropped'))   -- JOURNEY-02c, 15
                and not (type(lplan.dropped) == 'table' and lplan.dropped[q]) then planTurn[q] = true end
    end
    local inTown = ctx:inTown()
    local here = ctx:where().map
    local npcPlace = Q.npcPlace(ctx)
    -- QUEST-13b..e (11-24: "we just want to play together but don't know what to do"): partner mode, applied to every row
    -- of this rule: the one ahead waits while the other catches up; together, a quest in both logs is marked and leads,
    -- one she cannot take comes after
    local pp = ctx:mine('partnerPlan')
    pp = type(pp) == 'table' and pp.name and pp or nil
    local together = pp ~= nil and pp.mode == 'together'
    local pname = pp and tostring(pp.name) or nil
    local gapText = pp and string.format('%.1f', math.abs(tonumber(pp.gap) or 0)) or nil
    local partnerWait = (pp and pp.mode == 'ahead') and ('Waits: ' .. pname .. ' catches up (' .. gapText .. ' levels)') or nil
    local function inSet(set, id) return type(set) == 'table' and id ~= nil and (set[id] or set[tostring(id)]) and true or false end
    -- QUEST-26c (11-24: "when i get into a city after a level i just want to do city things"): the town first
    local qtrip0 = ctx:mine('questTrip')
    local townFirst = type(qtrip0) == 'table' and type(qtrip0.town) == 'table' and ctx:inTown() and qtrip0.town or nil
    local resting = type(qtrip0) == 'table' and type(qtrip0.rest) == 'table' and qtrip0.rest or nil          -- QUEST-26e
    local function remind(r)
        if partnerWait and Q.QUEST_WORK[r.kind] and not r.grey then r.grey = partnerWait end               -- QUEST-13b
        if resting and Q.QUEST_WORK[r.kind] and r.kind ~= 'quest-turnin' and not r.grey and not r.timerEnds then
            r.grey = 'Done questing: press Done Questing to go back out'                                   -- QUEST-26e
        end
        if townFirst and Q.QUEST_WORK[r.kind] and r.kind ~= 'quest-turnin' and not r.grey and not r.timerEnds then
            r.grey = 'After your town errands (level ' .. tostring(townFirst.level) .. ')'                  -- QUEST-26c
        end
        if together and r.quest and (r.kind == 'quest-obj' or r.kind == 'quest-turnin') then                -- QUEST-13c
            local id = tonumber(r.quest)
            if inSet(pp.shared, id) then
                r.text = tostring(r.text) .. ' · with ' .. pname
            elseif inSet(pp.solo, id) and r.tier == 'must' and not r.urgent and not r.timerEnds then
                r.tier = 'ahead'
            end
        end
        ctx:remind(r)
    end
    local ident = ctx:mine('identity')
    local side = type(ident) == 'table' and (ident.faction == 'Alliance' and 'A' or (ident.faction == 'Horde' and 'H')) or nil
    -- QUEST-07a: the route's pickups on this map, those not in his log yet
    local route = ctx:mine('questRoute')
    -- QUEST-15, QUEST-15a: the quests to let go, one row each
    -- QUEST-15c (11-24: "my quest log is full and addon is unaware of it": "Pick up Tramping Paws" led at 40/40, the
    -- abandons behind it): with his log full, the pickups wait and the abandons lead
    local full = type(route) == 'table' and route.logMax and (route.logCount or 0) >= route.logMax
    local inLogNow = {}                                                     -- QUEST-15d: only what is in his log
    for _, lq in ipairs(log.quests or {}) do if tonumber(lq.id) then inLogNow[tonumber(lq.id)] = true end end
    for _, d in ipairs(type(route) == 'table' and route.drop or {}) do
      if inLogNow[tonumber(d.id) or -1] then
        remind{id = 'quest-drop:' .. tostring(d.id), kind = 'quest-abandon', where = 'any', tier = full and 'must' or 'ahead',
            text = 'Abandon ' .. tostring(d.title) .. ': ' .. tostring(d.why), quest = d.id, questTitle = d.title,
            why = 'The route lets it go: ' .. tostring(d.why)}
      end
    end
    -- QUEST-07g: where to quest next, when the best other map's hour beats this one's (after the town's errands)
    local nx = ctx:mine('questNext')
    local best = type(nx) == 'table' and type(nx.maps) == 'table' and nx.maps[1] or nil
    local adv = together and type(pp.adventure) == 'table' and pp.adventure.map and pp.adventure or nil
    if adv and adv.map ~= here and (adv.perHour or 0) > (tonumber(adv.here) or 0) * 1.15 then            -- QUEST-13e
        local who = adv.giver ~= '' and adv.giver or adv.name
        remind{id = 'partner-adventure', kind = 'quest-go', where = 'field', tier = 'ahead', anywhere = true,
            text = 'Adventure with ' .. pname .. ': ' .. tostring(adv.name) .. ' · ' .. tostring(adv.quests) .. ' quests for you both'
                .. (adv.new and ', new to you both' or ''),
            place = {name = who, map = adv.map, x = adv.x, y = adv.y},
            why = 'Weighed for you both: about ' .. tostring(adv.perHour) .. ' XP an hour there, the trip counted, against '
                .. tostring(adv.here or 0) .. ' here'}
    end
    -- QUEST-13b: where the two stand
    if pp then
        local text = (pp.mode == 'far' and ('Too far apart to quest together: ' .. gapText .. ' levels from ' .. pname))
            or (pp.mode == 'behind' and ('Catch up: ' .. gapText .. ' levels behind ' .. pname))
            or (pp.mode == 'ahead' and (pname .. ' is catching up: ' .. gapText .. ' levels behind you'))
            or nil
        if text then
            remind{id = 'partner-note', kind = 'partner', where = 'any', tier = 'ahead', text = text,
                why = pp.mode == 'ahead' and 'Your quests wait until you are less than a level apart (your other errands go on)'
                    or (pp.mode == 'behind' and 'Your route as when alone until you are less than a level apart')
                    or 'Five levels or more: each goes on alone'}
        end
    end
    -- QUEST-13d: sharing, both ways
    if together then
        for _, sh in ipairs(pp.share or {}) do
            remind{id = 'partner-share:' .. tostring(sh.id), kind = 'quest-share', where = 'any', tier = 'must',
                text = 'Share ' .. tostring(sh.title) .. ' with ' .. pname, quest = sh.id, questTitle = sh.title,
                why = pname .. ' can take it too: shared, you do it together'}
        end
        for _, th in ipairs(pp.theirs or {}) do
            if not inLogNow[th.id] and type(th.place) == 'table' and th.place.map then
                local place, who = nil, th.giver
                if th.npc then local p2, n2 = npcPlace(th.npc); place, who = p2, n2 or who end
                place = place or th.place
                remind{id = 'partner-pick:' .. tostring(th.id), kind = 'quest-pickup', where = 'field', tier = 'must',
                    anywhere = true, text = 'Pick up ' .. tostring(th.title) .. ' · ' .. tostring(who or '?') .. ' (' .. pname .. ' has it)',
                    place = {name = who, map = place.map, x = place.x, y = place.y}, quest = th.id, questTitle = th.title,
                    giverNpc = th.npc,
                    grey = full and ('Your quest log is full (' .. tostring(route.logCount) .. '/' .. tostring(route.logMax)
                        .. '): let one go first') or nil,
                    why = pname .. ' has it: taken at once if shared, else at its giver (right-click if they are not here or have no such quest)'}
            end
        end
    end
    local leads = best and best.place and (best.perHour or 0) > (tonumber(nx.here) or 0) * 1.15 and best.map ~= here and not adv
        and not lplan                                                                          -- JOURNEY-01: the plan's
    -- QUEST-17h: Forever's new content never played, named when no map leads (story mode and Auto)
    local nm = type(nx) == 'table' and type(nx.newMap) == 'table' and nx.newMap or nil
    local qmode = type(route) == 'table' and route.mode or 'auto'
    if not leads and not adv and not lplan and nm and nm.place and nm.map ~= here and qmode ~= 'speed' then
        remind{id = 'quest-new', kind = 'quest-go', where = 'field', tier = 'ahead', anywhere = true,
            text = 'New in Forever: ' .. tostring(nm.name) .. ' · ' .. tostring(nm.new) .. ' quests never played',
            place = {name = nm.giver, map = nm.place.map, x = nm.place.x, y = nm.place.y},
            why = 'Forever\'s own quests none of your characters has played, open to you at your level (QUEST-17h)'}
    end
    if leads then   -- QUEST-07g
        local function commas(v)
            local s = tostring(math.floor(v or 0))
            local k
            repeat s, k = s:gsub('^(%d+)(%d%d%d)', '%1,%2') until k == 0
            return s
        end
        remind{id = 'quest-next', kind = 'quest-go', where = 'field', tier = 'ahead', anywhere = true,   -- a journey (PROF-09a)
            text = 'Quest in ' .. tostring(best.name) .. ': ' .. tostring(best.quests) .. ' quest' .. (best.quests == 1 and '' or 's')
                .. ', about ' .. commas(best.perHour) .. ' XP an hour'
                .. ((tonumber(best.new) or 0) > 0 and (', ' .. best.new .. ' new in Forever') or ''),   -- QUEST-17h
            place = {name = best.giver, map = best.place.map, x = best.place.x, y = best.place.y},
            why = 'Its best hour of quests, the trip there counted (' .. tostring(best.trip) .. ' min'
                .. (best.guessed and ', guessed' or '') .. '), beats this map\'s ' .. commas(nx.here) .. ' XP an hour'}
    end
    -- QUEST-09: a dungeon whose quests he carries all of: a note (it never takes the button)
    for _, d in ipairs(type(route) == 'table' and route.ready or {}) do
        remind{id = 'dungeon-ready:' .. tostring(d.area), kind = 'dungeon-ready', where = 'any', tier = 'ahead',
            text = tostring(d.name) .. (d.second and ' is ready for a second run: ' or ' is ready: ')                -- QUEST-10f
                .. tostring(d.carried) .. ' quests in your log, best at ' .. tostring(d.best),
            why = 'Every quest for it you can carry now is in your log (QUEST-09); no rush, it waits for you'}
    end
    -- QUEST-10c: Go, read before the route's pickups (they wait behind it; read after them, it never held them back)
    local go = ctx:mine('dungeonGo')
    go = type(go) == 'table' and go.name and go or nil
    local goChain = {}
    for id in pairs(go and go.chain or {}) do goChain[tonumber(id) or id] = true end
    -- QUEST-10g (11-24: "once we got close to the dungeon it wanted me to go quest and pointed to my duskwood quests"): the
    -- dungeon he is on his way to, until he is inside it; the other quests' rows wait behind it
    local trip = ctx:mine('dungeonTrip')
    trip = type(trip) == 'table' and trip.name and ctx.now - (tonumber(trip.at) or 0) <= Q.TRIP_KEEP
        and not ctx:where().instance and trip or nil
    local tripEnt = trip and NS.DData and NS.DData.entrance(trip.name) or nil
    if not tripEnt then trip = nil end
    local function tripAhead(id) return trip ~= nil and Q.dungeonOf(id) ~= tripEnt.name end
    -- QUEST-26a: back to town after his level: quest work waits behind it, turn-ins on the way still lead
    local qtrip = ctx:mine('questTrip')
    local back = type(qtrip) == 'table' and type(qtrip.back) == 'table' and qtrip.back.target and qtrip.back or nil
    if back and ctx:where().instance then back = nil end
    -- QUEST-29 (11-27: "they need to be picked up as soon as the class can get them"; "1. yes"): every class quest the
    -- game offers him now, wherever its giver stands, a pickup row of its own (the route's own on this map aside)
    do
        local takes = {}
        if type(route) == 'table' and route.map == here then
            for _, r in ipairs(route.take or {}) do takes[r.id] = true end
        end
        local who = NS.Find and NS.Find.who and NS.Find.who() or nil
        local inLogC = {}
        for _, lq in ipairs(log.quests or {}) do if tonumber(lq.id) then inLogC[tonumber(lq.id)] = true end end
        -- his class and race must be known: an unknown one would let every class's quest through
        local known = who and who.classId and who.raceId
        local A, Pos = NS.Arrow, NS.Pos
        local me = Pos and Pos.read and Pos.read() or nil
        -- QUEST-21, QUEST-22 (11-27, "Speak with Belann" sent again after his "Not here": "i had to keep clicking the
        -- \"not here\" button it didn't work"): a quest its giver did not offer him (until his next level) is left out; a
        -- giver marked not here is passed, and with every giver marked the row stays, greyed
        local offered = ctx:mine('notOffered')
        local myLevel = ctx:level() or 0
        local planQ = {}                                                                   -- JOURNEY-01
        for _, st in ipairs(lplan and lplan.steps or {}) do planQ[tonumber(st.q) or -1] = true end
        for _, id in ipairs(known and QD.classQuests() or {}) do
            local q = not inLogC[id] and not takes[id] and not planQ[id] and QD.quest(id) or nil   -- JOURNEY-01: the plan's
            local no = q and type(offered) == 'table' and offered[id]
            if no and not (type(no) == 'table' and no.lvl and myLevel > no.lvl) then q = nil end
            if q and QD.available(q, who) then
                -- the nearest of its givers (one quest may have several)
                local giver, row, bestD
                local marked, markedRow
                for _, npc in ipairs(q.sn or {}) do
                    local r0 = NS.QuestieData and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
                    if type(r0) == 'table' and r0[4] and r0[5] and r0[6] and U.notHereLive(ctx.view:get('notHere', npc), ctx.now) then
                        marked, markedRow = marked or npc, markedRow or r0
                    elseif type(r0) == 'table' and r0[4] and r0[5] and r0[6] then
                        local loc = A and A.locate and A.locate({map = r0[4], x = r0[5] / 100, y = r0[6] / 100})
                        local d = (me and loc and Pos.distance and Pos.distance(me, loc)) or 1e9
                        if not bestD or d < bestD then giver, row, bestD = npc, r0, d end
                    end
                end
                local notHere = false
                if type(row) ~= 'table' and marked then giver, row, notHere = marked, markedRow, true end
                if type(row) == 'table' then
                    remind{id = 'class-pick:' .. tostring(id), kind = 'quest-pickup', where = 'field', tier = 'must',
                        grey = (notHere and 'Not here: marked (right-click if they come back)')                 -- QUEST-22c
                            or (full and ('Your quest log is full (' .. tostring(route.logCount) .. '/' .. tostring(route.logMax)
                            .. '): let one go first')) or nil,                                          -- QUEST-15c
                        text = 'Pick up ' .. tostring(q.n) .. ' · ' .. tostring(row[1]) .. ' (class quest)',
                        place = {name = row[1], map = row[4], x = row[5] / 100, y = row[6] / 100}, quest = id,
                        giverNpc = giver, questTitle = q.n, classQuest = true,
                        why = 'A class quest: picked up as soon as it is offered and done first'}
                end
            end
        end
    end
    -- JOURNEY-01 (11-27: "plan at least for a WHOLE level"): the plan's pickups, on any map, in its order
    if lplan then
        local done = NS.QuestsDone and NS.QuestsDone.set and NS.QuestsDone.set() or {}
        local crossed = type(lplan.crossed) == 'table' and lplan.crossed or {}
        for i, st in ipairs(lplan.steps) do
            local q = tonumber(st.q)
            if st.kind == 'pick' and q and not inLogNow[q] and not done[q] and not crossed[st.k] and st.map then
                remind{id = 'plan-pick:' .. tostring(q), kind = 'quest-pickup', where = 'field', tier = 'must', anywhere = true,
                    grey = full and ('Your quest log is full (' .. tostring(route.logCount) .. '/' .. tostring(route.logMax)
                        .. '): let one go first') or nil,                                          -- QUEST-15c
                    text = 'Pick up ' .. tostring(st.title) .. ' · ' .. tostring(st.giver or '?')
                        .. (QD.isClass(q) and ' (class quest)' or '')
                        .. (st.ahead and (' (for level ' .. tostring(st.ahead) .. ')') or ''),            -- JOURNEY-11
                    place = {name = st.giver, map = st.map, x = st.x, y = st.y}, quest = q, giverNpc = st.npc,
                    classQuest = QD.isClass(q) or nil, questTitle = st.title,
                    why = 'Step ' .. i .. ' of your level ' .. tostring(lplan.level) .. ' plan'
                        .. ' (right-click if they are not here or have no such quest)'}
            end
        end
    end
    if type(route) == 'table' and route.map == here and not lplan then
        local inLog = {}
        for _, lq in ipairs(log.quests or {}) do if tonumber(lq.id) then inLog[tonumber(lq.id)] = true end end
        for _, r in ipairs(route.take or {}) do
            -- QUEST-22c (11-27): a giver marked not here since the route was made is never a pickup row
            if not inLog[r.id] and type(r.place) == 'table' and r.place.map
                    and not (r.npc and U.notHereLive(ctx.view:get('notHere', tonumber(r.npc)), ctx.now)) then
                remind{id = 'quest-pick:' .. tostring(r.id), kind = 'quest-pickup', where = 'field',
                    tier = ((go and not goChain[r.id]) or tripAhead(r.id) or back) and 'ahead' or 'must',   -- QUEST-10c, 10g, 26a
                    grey = full and ('Your quest log is full (' .. tostring(route.logCount) .. '/' .. tostring(route.logMax)
                        .. '): let one go first') or nil,                                          -- QUEST-15c
                    text = 'Pick up ' .. tostring(r.title) .. ' · ' .. tostring(r.giver) .. (r.elite and ' (elite)' or ''),   -- QUEST-02
                    place = {name = r.giver, map = r.place.map, x = r.place.x, y = r.place.y}, quest = r.id,
                    giverNpc = r.npc,                                                  -- ROUTE-14c: the mark over the giver
                    giverObj = r.obj,                                                  -- QUEST-07i: an object to click
                    questTitle = r.title, why = tostring(r.why) .. ': ' .. tostring(r.xp) .. ' XP in about ' .. tostring(r.mins)
                        .. ' min' .. ((r.kxp or 0) > 0 and (' (' .. tostring(r.qxp) .. ' for the quest, ' .. tostring(r.kxp)
                        .. ' from its kills)') or '') .. ' (right-click if they are not here or have no such quest)'}
            end
        end
    end
    -- QUEST-10c (11-23: "select the dungeon and just hit 'go'"): Go's pickups lead; the rest of his quest work comes after
    if go then
        for _, pk in ipairs(go.picks or {}) do
            if not inLogNow[pk.id] then
                local place, who = nil, pk.giver
                if pk.npc then
                    local p2, n2 = npcPlace(pk.npc)
                    place, who = p2, n2 or who
                end
                place = place or pk.place
                if place and place.map then
                    remind{id = 'dungeon-pick:' .. tostring(pk.id), kind = 'quest-pickup', where = 'field', tier = 'must',
                        anywhere = true,                                                 -- a journey (PROF-09a)
                        grey = full and ('Your quest log is full (' .. tostring(route.logCount) .. '/'
                            .. tostring(route.logMax) .. '): let one go first') or nil,                    -- QUEST-15c
                        text = 'Pick up ' .. tostring(pk.title) .. ' · ' .. tostring(who or '?') .. ' (' .. go.name .. ')',
                        place = {name = who, map = place.map, x = place.x, y = place.y}, quest = pk.id,
                        giverNpc = pk.npc, questTitle = pk.title,                        -- ROUTE-14c: the mark over the giver
                        why = 'Go: ' .. go.name .. (pk.forTitle and (': the step open now before ' .. tostring(pk.forTitle)
                            .. (pk.n and (' (step ' .. pk.n .. ' of ' .. pk.of .. ')') or '')) or ': one of its quests')
                            .. ' (right-click if they are not here or have no such quest)'}
                end
            end
        end
        for _, w in ipairs(go.waits or {}) do
            remind{id = 'dungeon-wait:' .. tostring(w.id), kind = 'dungeon-ready', where = 'any', tier = 'ahead',
                text = tostring(w.title) .. ': from level ' .. tostring(w.level) .. ' (' .. go.name .. ')',
                why = 'Go: ' .. go.name .. (w.forTitle and (': a step before ' .. tostring(w.forTitle)) or '')
                    .. '; it waits for your level'}
        end
    end
    -- QUEST-10g: once Go's pickups are done, the dungeon's entrance leads (never greyed for a partner: they go together)
    if trip and not (go and #(go.picks or {}) > 0) then
        ctx:remind{id = 'dungeon-trip', kind = 'quest-go', where = 'field', tier = 'must', anywhere = true,
            text = 'Go to ' .. tostring(tripEnt.name),
            place = {name = tostring(tripEnt.name), map = tripEnt.map, x = tripEnt.x, y = tripEnt.y},
            why = 'The dungeon you picked: ' .. tostring(tripEnt.how or 'its entrance') .. '. Your other quests wait behind it '
                .. 'until you are inside (Go to a Dungeon on the companion\'s side stops it)'}
    end
    local function goAhead(id) return (go ~= nil and not goChain[tonumber(id) or -1]) or tripAhead(id) or back ~= nil end
    if back then                                                                                    -- QUEST-26a
        local tg = back.target
        ctx:remind{id = 'level-back', kind = 'quest-go', where = 'field', tier = 'must', anywhere = true,
            text = (back.done and ((back.night and 'Done for the night: ' or 'Done questing: ') .. tostring(tg.name))    -- QUEST-26e
                or ('Back to town: ' .. tostring(tg.name) .. ((back.why and (' · ' .. tostring(back.why)))           -- QUEST-26f
                or (tg.train and (' · train your level ' .. tostring(back.level) .. ' spells') or ' · sell, bank, craft, repair')))),
            place = {name = tostring(tg.name), map = tg.map, x = tg.x, y = tg.y},
            why = 'Level ' .. tostring(back.level) .. ': this trip is done. ' .. (tg.train and 'New spells to train, then '
                or '') .. 'empty the bags, the house, crafts and repairs; turn-ins on the way still count'}
    end
    -- QUEST-26g: done for the night, the town's errands done: the inn to log out at, rested
    if resting and resting.night and resting.inn then
        ctx:remind{id = 'night-inn', kind = 'goto', where = 'field', tier = 'must', anywhere = true, giverNpc = resting.inn.npc,
            text = 'Log out at ' .. tostring(resting.inn.name) .. ' (rested)',
            place = {name = resting.inn.name, map = resting.inn.map, x = resting.inn.x, y = resting.inn.y},
            why = 'Done for the night: logging out at an inn rests this character'}
    end
    -- QUEST-26: short of the next level with every quest: the kills that make it up, a note
    local lt = type(route) == 'table' and type(route.trip) == 'table' and route.trip or nil
    if lt and not back and (lt.kills or 0) > 0 then
        ctx:remind{id = 'level-kills', kind = 'partner', where = 'field', tier = 'ahead',
            text = 'About ' .. lt.kills .. ' more kills reach level ' .. tostring(lt.level) .. ' before your last turn-in',
            why = 'Your quests cover all but ' .. tostring(lt.short) .. ' XP of the next level'}
    end
    -- QUEST-10e: inside the dungeon, its quests' objectives in the run's order
    local inside = {}
    local dh = ctx:where().instance and ctx:mine('dungeonHere')
    for _, n in ipairs(type(dh) == 'table' and dh.names or {}) do inside[n] = true end
    -- QUEST-25a: a failed quest, abandoned: taken again at its giver; after Q.GIVE_UP_AT fails, giving it up is offered
    local fails = ctx:mine('questFails')
    for id, fe in pairs(type(fails) == 'table' and fails or {}) do
        id = tonumber(id)
        local q = id and QD.quest(id)
        if q and type(fe) == 'table' and (fe.n or 0) > 0 and not fe.giveUp then
            if not inLogNow[id] then
                local place, who
                for _, npc in ipairs(q.sn or {}) do
                    place, who = npcPlace(npc)
                    if place then
                        remind{id = 'quest-retry:' .. id, kind = 'quest-pickup', where = 'field', tier = 'must', anywhere = true,
                            text = 'Take ' .. tostring(q.n) .. ' again · ' .. tostring(who or '?'), quest = id, questTitle = q.n,
                            place = {name = who, map = place.map, x = place.x, y = place.y}, giverNpc = npc,     -- ROUTE-14c
                            grey = full and ('Your quest log is full (' .. tostring(route.logCount) .. '/' .. tostring(route.logMax)
                                .. '): let one go first') or nil,
                            why = tostring(q.n) .. ' failed ' .. fe.n .. (fe.n == 1 and ' time' or ' times') .. ': take it again'
                                .. ' (right-click if they are not here or have no such quest)'}
                        break
                    end
                end
            end
            if fe.n >= Q.GIVE_UP_AT then
                remind{id = 'quest-giveup:' .. id, kind = 'quest-giveup', where = 'any', tier = 'ahead', quest = id,
                    questTitle = q.n, text = 'Give up ' .. tostring(q.n) .. '? It failed ' .. fe.n .. ' times',
                    why = 'A click gives it up: never offered again (its retry row ends, the route skips it)'}
            end
        end
    end
    local rewards = ctx:mine('questRewards')                                -- QUEST-08: the turn-in names its reward
    local walks = ctx.view:get('dungeonWalk', 'account')
    local skills = ctx:mine('skills')
    for _, lq in ipairs(log.quests or {}) do
        local dn = lq.id and next(inside) ~= nil and Q.dungeonOf(lq.id) or nil
        if lq.id and not lq.failed and dn and inside[dn] and not lq.complete then
            local L = QD.locate(lq, npcPlace)
            local walked = type(walks) == 'table' and type(walks[dn]) == 'table' and walks[dn].order or nil
            for _, r in ipairs(Q.insideRows(lq, L, NS.DData.runOrder(dn, walked))) do
                remind{id = r.id, kind = r.kind, where = 'field', tier = 'must', text = r.text, prog = r.prog,
                    inside = dn, wantN = r.seq, quest = lq.id, questTitle = lq.title,
                    why = tostring(lq.title) .. ': in the run\'s order (' .. (walked and 'as you met the bosses last time'
                        or 'the journal\'s') .. '); no arrow inside'}
            end
        elseif lq.id and lq.failed then
            -- QUEST-25a ("a timed quest that fails should be abandoned and pointed back to the quest giver for a retry"):
            -- abandoned first, then taken again at its giver (the retry row below)
            local fe = type(fails) == 'table' and fails[tonumber(lq.id)] or nil
            local gaveUp = type(fe) == 'table' and fe.giveUp
            remind{id = 'quest-failed:' .. tostring(lq.id), kind = 'quest-abandon', where = 'any', tier = 'must',
                text = 'Abandon ' .. tostring(lq.title) .. (gaveUp and ': you gave it up' or ': it failed, then take it again'),
                quest = lq.id, questTitle = lq.title,
                why = tostring(lq.title) .. ' failed' .. ((type(fe) == 'table' and (fe.n or 0) > 1) and (' (' .. fe.n .. ' times)') or '')
                    .. (gaveUp and '; given up' or ': abandoned, then taken again from its giver')}
        elseif lq.id and not lq.failed then
            NS.Planner.deepTick()  -- OTHER-14 (11-27): a pause a quest
            local L = QD.locate(lq, npcPlace)                                  -- QUEST-06a
            Q.skillObjectives(L, skills)                                       -- QUEST-06h
            -- QUEST-06j (11-24: "you have me doing VERY HIGH level quests of which i have no chance of doing"): a quest
            -- in his log over his level waits until he is its level (its turn-in does not)
            local myLevel = ctx:level()
            local overLevel = tonumber(lq.level) and myLevel and tonumber(lq.level) > myLevel and not lq.complete
            local r = Q.rows(lq, L, inTown, here, side, planTurn[tonumber(lq.id) or -1])      -- JOURNEY-02a
            -- JOURNEY-15 (11-27: "Do this quest in the background"): put in the background by him, the plan moves on
            local userBg = lplan and type(lplan.bg) == 'table' and lplan.bg[tonumber(lq.id) or -1]
            if r and r.kind == 'quest-obj' and userBg then
                r.grey = 'In the background: ' .. tostring(r.text) .. ' as you pass by (right-click: back in the plan)'
                r.userBg = true
            end
            -- QUEST-27, QUEST-27b: a background objective is greyed and placeless while any other work of his is left
            -- here; with only turn-ins left it leads to where most of them spawn
            if r and r.background and not r.grey then
                local d0 = NS.QData.densest(r.background.spots)                                  -- its own map (11-25)
                -- JOURNEY-01a: with a plan holding its objective step, that step's turn decides
                local reached = lplan and Q.planReached(lplan, lq.id, log)
                if reached == nil then reached = not Q.otherWorkHere(ctx, log, lq.id, d0 and d0.map or here, npcPlace) end
                if not reached then
                    -- QUEST-27 (11-27, was "kill Linen Cloth"): an item names the mob where most of it drops
                    local mob = d0 and d0.name
                    r.grey = r.background.item
                        and ('On your way: loot ' .. tostring(r.background.name) .. ' as you meet '
                            .. tostring(mob or 'what drops it') .. ' (they spawn all over)')
                        or ('On your way: kill ' .. tostring(r.background.name) .. ' as you meet them (they spawn all over)')
                    r.place = nil
                else
                    local d = NS.QData.densest(r.background.spots)
                    if d then r.place = placeOf(r.background.name, {d}) end
                end
            end
            if r and r.kind == 'quest-obj' and overLevel and not r.grey then
                r.grey = 'Level ' .. tostring(lq.level) .. ': it waits until you are ' .. tostring(lq.level)
            end
            -- QUEST-26k (11-27: "2. yes"): picked up on the way for the next trip: its work waits
            if r and (r.kind == 'quest-obj' or r.kind == 'quest-turnin') and not r.grey and not lplan
                    and Q.savedForNextTrip(ctx, lq.id) then
                r.grey = 'Saved for your next trip: picked up on the way'
            end
            if r and r.kind == 'quest-turnin' and not r.grey then                  -- QUEST-22: its NPC marked not here
                local q = QD.quest(lq.id)
                local npc = q and q.fn and q.fn[1]
                local nh = npc and ctx.view:get('notHere', npc)
                if U.notHereLive(nh, ctx.now) then r.grey = 'Not here now: marked so' end           -- QUEST-22c
            end
            if r then
                local qd = QD.quest(lq.id)
                local objLines = {}
                for _, o in ipairs(L.objectives or {}) do
                    objLines[#objLines + 1] = tostring(o.raw or o.name) .. ((o.have and o.need) and (' (' .. o.have .. '/'
                        .. o.need .. ')') or '') .. (o.done and ' - done' or '')
                end
                -- QUEST-25 ("timed quests must display the timer, and must immediately be turned in when objectives
                -- complete"): its clock on the row; first in a town too; done, its turn-in leads at once
                local tm = type(lq.timer) == 'table' and tonumber(lq.timer.ends) or nil
                if tm and tm <= ctx.now then tm = nil end
                remind{id = r.id, kind = r.kind, where = 'field', text = r.text, place = r.place,
                    classQuest = (qd and (qd.c or 0) ~= 0) or nil,                                 -- QUEST-29
                    tier = (((r.kind == 'quest-obj' and goAhead(lq.id)) or (r.kind == 'quest-turnin' and tripAhead(lq.id)))
                        and not tm) and 'ahead' or 'must',                                                    -- QUEST-10c, 10g
                    timerEnds = tm, anywhere = tm and true or nil,
                    urgent = (tm and r.kind == 'quest-turnin' and not r.grey) and true or nil,
                    giverNpc = r.kind == 'quest-turnin' and qd and qd.fn and qd.fn[1] or nil,          -- ROUTE-14c
                    townWait = (not tm) and r.townWait or nil,                                         -- QUEST-06i
                    objText = #objLines > 0 and table.concat(objLines, '; ') or nil,                -- QUEST-06h: in full
                    grey = r.grey, quest = lq.id, questTitle = lq.title,
                    why = tostring(lq.title) .. (#objLines > 0 and (': ' .. table.concat(objLines, '; ')) or '')
                        .. ((r.kind == 'quest-turnin' and Q.rewardText(rewards, lq.id)) or '')                     -- QUEST-08
                        .. (r.kind == 'quest-turnin' and ' (right-click if they are not here)' or ''),
                    objs = Q.objectives(L), prog = r.prog,
                    bgMobs = (r.background and r.background.ids) or (r.userBg and r.objIds) or nil,     -- QUEST-27, JOURNEY-15
                    bgText = (r.background or r.userBg) and ('On your way: ' .. tostring(r.text)) or nil,
                    useItem = lq.useItem, srcItem = (QD.quest(lq.id) or {}).src}                       -- QUEST-06e
            end
        end
    end
end}

-- QUEST-12a: the session's end: when what is left covers no more than the trip to its inn (or no pick fits), end there.
NS.Rules.add{id = 'QUEST-12a', title = 'End the session at an inn', wants = function(ctx)
    if not ctx.current then return end
    local rt = ctx:mine('questRoute')
    local s = type(rt) == 'table' and rt.session or nil
    if not (s and s.inn and s.inn.place) then return end
    if (s.left or 0) > (s.innMin or 0) + 2 and #(rt.take or {}) > 0 then return end
    ctx:remind{id = 'session-end', kind = 'goto', where = 'field', tier = 'must', anywhere = true,
        giverNpc = s.inn.npc,                                                                        -- ROUTE-14d
        text = 'End your session at ' .. tostring(s.inn.name) .. ' (rested)',
        place = {name = s.inn.name, map = s.inn.place.map, x = s.inn.place.x, y = s.inn.place.y},
        why = 'Your ' .. tostring(s.minutes) .. ' minutes: ' .. math.max(0, s.left or 0) .. ' left, the inn about '
            .. tostring(s.innMin) .. ' min away. Logging out there rests this character.'}
end}

-- QUEST-11 (11-23: "quests that you can just buy the required items from the Auction House"): the pantry's wants, in
-- the bank at the lowest tier, each with its most a piece (Game/Pantry.lua weighs them). Its own rule: no quest log needed.
NS.Rules.add{id = 'QUEST-11', title = 'The quest pantry', wants = function(ctx)
    local p = ctx:mine('pantry')
    for _, e in ipairs(type(p) == 'table' and p.items or {}) do
        ctx:want{item = tostring(e.item), count = e.count, where = 'bank', tier = 'ahead', maxEach = e.maxEach,
            why = 'For ' .. tostring(e.title) .. ' (level ' .. tostring(e.level) .. '): laid up, at most '
                .. NS.U.money(e.maxEach) .. ' each (the farming it saves)'}
    end
end}

-- QUEST-24: where to set the hearthstone, when the best inn saves enough over his own (Game/Hearth.lua weighs it). Its own
-- rule: it needs no quest log.
NS.Rules.add{id = 'QUEST-24', title = 'Where to set the hearthstone', wants = function(ctx)
    if not ctx.current then return end
    local hb = ctx:mine('hearthBest')
    if type(hb) == 'table' and hb.best and hb.best.place and (hb.gain or 0) >= 2 then
        local b = hb.best
        ctx:remind{id = 'hearth-bind', kind = 'goto', where = 'field', tier = 'ahead', anywhere = true,
            giverNpc = b.npc,                                                                        -- ROUTE-14d
            text = 'Set your hearthstone at ' .. tostring(b.name) .. (b.zone and (' · ' .. tostring(b.zone)) or '')
                .. ' (saves about ' .. tostring(b.saves) .. ' min a trip)',
            place = {name = b.name, map = b.place.map, x = b.place.x, y = b.place.y},
            why = 'Between ' .. tostring(hb.fieldName or 'where you quest') .. ' and ' .. tostring(hb.townName or 'town')
                .. ', a hearth there saves about ' .. tostring(b.saves) .. ' min a trip; yours (' .. tostring(hb.bind or '?')
                .. ') saves ' .. tostring(hb.bindSaves or 0) .. '. Talk to the innkeeper and make it your home.'}
    end
end}
