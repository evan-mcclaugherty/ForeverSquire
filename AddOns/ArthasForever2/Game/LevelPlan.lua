-- LevelPlan: the main vein (RULES.md JOURNEY-01, JOURNEY-02; 11-27: "this should be the main vein of what we are doing,
-- just getting to the next level, planning, next level, planning ... THAT is first"; "the questing system should queue
-- up quests in the best, shortest, quickest path, high experience per time and that path should not change, it should
-- be sort of set in stone"; "its like infinite, the plan just only gets re journey'd when the person hits another level").
--   * A level's plan is made once, when the level starts (or when there is none): his log's quests and the class quests
--     offered to him, then the best quests anywhere by experience a minute on what each adds to the loop (QuestTour),
--     until the level's experience is covered with a margin. Its steps (each quest's pickup, objectives, turn-in) keep
--     the loop's order, zone by zone.
--   * It is set in stone: the To do follows it (Core/Errands.lua's main vein). It is made again only at the next level,
--     on his Replan, or when he left it and says so ("Replan from here?"). A step that cannot be done is crossed off;
--     short of the level's experience, more is added at the end.
--   * The fact `levelPlan` (per character): {level, made, why, need, planned, steps, crossed, picked, appended}.
local _, NS = ...
local G, U = NS.Game, NS.U
local LP = {}
NS.LevelPlan = LP

NS.Store.KINDS.levelPlan = 'character'
NS.Store.KINDS.levelPlanLog = 'character'   -- JOURNEY-01b: the last levels' plans against their real minutes
NS.Store.KINDS.planDropped = 'character'    -- JOURNEY-15: {[quest] = when}: quests he dropped, left out of his next plans
LP.LOG_KEEP = 10

LP.MARGIN = 1.15            -- the plan covers the level's experience and this much more (ours, adjustable)
LP.LOG_BONUS = 1.25         -- a quest already in his log weighs this much more (its pickup done; JOURNEY-01 "his log's first")
LP.CANDIDATES = 100         -- the best quests by their own rate tried in the loop (ours; 80 for one level)
LP.ROUNDS = 70              -- picks a plan at most (ours; 40 for one level)
LP.LEVELS = 2               -- JOURNEY-10: levels a plan covers (his "8. yes")
LP.AHEAD = 2                -- JOURNEY-11: levels over him a quest of the plan may be (his "7. 2")
LP.ZONE_GAIN = 1.25         -- JOURNEY-12: another zone comes in when it pays this much more (his "9. yes")
LP.ZONE_LOOK = 6            -- JOURNEY-12: a zone weighed on its best quest and its next best up to this many (ours)
LP.HUB_YARDS = 60           -- JOURNEY-11, JOURNEY-12: one hub (QUEST-26j's R.HUB_YARDS)
LP.SLICE = 2                -- quests priced between yields (ours; 11-27, "its jittery now": was 6 a tick)
LP.GIVER_SLICE = 4          -- givers' quests priced between yields (ours)
LP.TICK = 0.05
-- OTHER-14 (11-27: "i'm also having a lot of game stutter, its jittery now"): a plan's build works in slices up to this
-- much time a tick, more while he waits on his Replan (ours)
LP.BUDGET_MS = 3
LP.HURRY_MS = 10
LP.OFF_MIN = 10             -- JOURNEY-02: minutes off the plan before it asks (a setting later, JOURNEY-09)
LP.PROGRESS = 100           -- yd closer to the step that count as going there (ours)
LP.QUIET = 1800             -- seconds "Keep the plan" quiets the question (ours)
LP.LOOK_AHEAD = 3           -- the next steps whose maps count as on the plan (ours)
LP.DING_WAIT = 4            -- seconds after a level before its plan is made (the log and the bar settle)
LP.FAR_STEP = 900           -- seconds a step on another continent is weighed (QuestTour's FAR_CONTINENT)

local function store() return NS.store end
local function me() return G.charKey() end
local function level() return tonumber(G.call('UnitLevel', 'player')) or 1 end
local function QR() return NS.QuestRoute end

---------------------------------------------------------------------------------------------------
-- Whether the main vein applies to the character playing: below the top level, in leveling mode (PROF-72's switch,
-- Rules/Push.lua), never while questing together (QUEST-13l: the adventure leads; JOURNEY-08 is its own step).
function LP.applies()
    if level() >= 60 or not store() then return false end
    -- JOURNEY-06, JOURNEY-07: while Crafting Mode stands the crafter levels its craft and every other character helps it
    if NS.CraftMode and NS.CraftMode.active and NS.CraftMode.active() then return false end
    local TG = NS.Together
    if TG and TG.active and TG.active() then return false end
    local Push = NS.Push
    if Push and Push.levelingOf then
        local ok, on = pcall(Push.levelingOf, store():view(G.now()), me())
        if ok then return on and true or false end
    end
    return true
end

-- The plan standing for this level, or nil.
function LP.get()
    if not LP.applies() then return nil end
    local p = store():get('levelPlan', me())
    if type(p) ~= 'table' or tonumber(p.level) ~= level() or type(p.steps) ~= 'table' then return nil end
    -- JOURNEY-01a: a plan made before its background objectives had their own step is put right once
    if not p.bgPlaced then
        p.bgPlaced = true
        pcall(LP.putRight, p)
        store():set('levelPlan', me(), p)
    end
    return p
end

-- The experience still needed for the next level.
function LP.need()
    local cur, max = tonumber(G.call('UnitXP', 'player')) or 0, tonumber(G.call('UnitXPMax', 'player')) or 0
    return math.max(0, max - cur)
end
-- JOURNEY-10: the bar of the level after his next (as the client gave it on any of his characters, else his bar now);
-- none past the top level.
function LP.nextBar(lvl)
    lvl = tonumber(lvl) or level()
    if lvl + 1 >= 60 then return 0 end
    local P = NS.Pace
    local b = P and P.levelXp and P.levelXp(lvl + 1)
    return tonumber(b) or tonumber(G.call('UnitXPMax', 'player')) or 0
end
-- What the plan covers from here: his next level, and the one after (JOURNEY-10).
function LP.needAll(lvl)
    lvl = tonumber(lvl) or level()
    local n = LP.need()
    if LP.LEVELS >= 2 then n = n + LP.nextBar(lvl) end
    return n
end

---------------------------------------------------------------------------------------------------
-- What a step's state is now: 'done', 'crossed' (with why) or 'todo'. log: {[id] = entry}; done: QuestsDone's set.
function LP.stepState(p, s, log, done)
    if s.kind == 'learn' then return LP.learnState(p, s) end                                   -- JOURNEY-16
    local q = tonumber(s.q)
    if not q then return 'crossed', 'no quest' end
    if done[q] then return 'done' end
    if type(p.dropped) == 'table' and p.dropped[q] then return 'crossed', 'dropped' end                -- JOURNEY-15
    local cx = type(p.crossed) == 'table' and p.crossed[s.k]
    -- JOURNEY-02c (11-27: The Coastal Menace crossed off as not offered, then taken and done 50 steps on): back once the
    -- quest is in his log (a failed or dropped one stays crossed)
    if cx and not (log[q] and cx ~= 'failed' and cx ~= 'dropped') then return 'crossed', cx end
    local lq = log[q]
    -- JOURNEY-15: in the background by his choice: its objectives and its turn-in wait until its work is done
    if lq and not lq.complete and not lq.failed and (s.kind == 'obj' or s.kind == 'turn') and type(p.bg) == 'table' and p.bg[q] then
        return 'background'
    end
    if s.kind == 'pick' then
        if lq then return 'done' end
        local nh = s.npc and store():get('notHere', tonumber(s.npc))
        if U.notHereLive(nh, G.now()) then return 'crossed', 'not here' end
        if NS.QuestNotes and NS.QuestNotes.isNotOffered and NS.QuestNotes.isNotOffered(q) then return 'crossed', 'not offered' end
        return 'todo'
    end
    -- objectives and the turn-in: the quest must be in his log
    if not lq then
        if type(p.picked) == 'table' and p.picked[q] then return 'crossed', 'let go' end
        -- its pickup is a step still to come: waits behind it
        for _, o in ipairs(p.steps) do
            if o.kind == 'pick' and tonumber(o.q) == q then return 'todo' end
        end
        return 'crossed', 'not in your log'
    end
    if lq.failed then return 'crossed', 'failed' end
    if s.kind == 'obj' then
        if lq.complete then return 'done' end
        local ql = tonumber(lq.level)
        if ql and ql > level() then return 'waits', 'level ' .. ql end                       -- QUEST-06j, JOURNEY-11
        return 'todo'
    end
    if s.kind == 'turn' then
        local q2 = NS.QData and NS.QData.quest(q)
        local npc = q2 and q2.fn and q2.fn[1]
        local nh = npc and store():get('notHere', npc)
        if U.notHereLive(nh, G.now()) then return 'todo', 'not here now' end
        return 'todo'
    end
    return 'todo'
end

-- JOURNEY-16: a flight path step: done once learned, crossed off when its flight master is marked not here.
function LP.learnState(p, s)
    local f = store():get('flights', me())
    if type(f) == 'table' and type(f.known) == 'table' and f.known[s.node] then return 'done' end
    local cx = type(p.crossed) == 'table' and p.crossed[s.k]
    if cx then return 'crossed', cx end
    local nh = s.npc and store():get('notHere', tonumber(s.npc))
    if U.notHereLive(nh, G.now()) then return 'crossed', 'not here' end
    return 'todo'
end

local function logSet()
    local log = store():get('quests', me())
    local out = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        if tonumber(e.id) then out[tonumber(e.id)] = e end
    end
    return out, log
end
local function doneSet() return NS.QuestsDone and NS.QuestsDone.set and NS.QuestsDone.set() or {} end

-- The steps as they stand: {{s, state, why, n}}, the first to do, and the counts. Notes a quest picked up (so letting
-- it go later crosses its steps) and keeps the crossings (a crossed step stays crossed: the plan never reorders).
function LP.status(p)
    p = p or LP.get()
    if not p then return nil end
    local log = logSet()
    local done = doneSet()
    local out, first, nDone, nCross, xpLeft = {}, nil, 0, 0, 0
    local changed = false
    p.picked = type(p.picked) == 'table' and p.picked or {}
    p.crossed = type(p.crossed) == 'table' and p.crossed or {}
    for _, s in ipairs(p.steps) do
        local q = tonumber(s.q)
        if q and log[q] and not p.picked[q] then p.picked[q] = true; changed = true end
    end
    -- JOURNEY-15: a quest he put in the background, its work done: its turn-in goes where it adds the least walk
    for q in pairs(type(p.bg) == 'table' and p.bg or {}) do
        local lq = log[tonumber(q) or -1]
        p.bgTurned = type(p.bgTurned) == 'table' and p.bgTurned or {}
        if lq and lq.complete and not p.bgTurned[q] then
            p.bgTurned[q] = true
            pcall(LP.placeTurn, p, tonumber(q), log, done)
            changed = true
        end
    end
    for i, s in ipairs(p.steps) do
        local st, why = LP.stepState(p, s, log, done)
        if st == 'crossed' and not p.crossed[s.k] then p.crossed[s.k] = why or 'crossed'; changed = true end
        if st ~= 'crossed' and p.crossed[s.k] then p.crossed[s.k] = nil; changed = true end           -- JOURNEY-02c
        out[i] = {s = s, state = st, why = why, n = i}
        if st == 'done' then nDone = nDone + 1
        elseif st == 'crossed' then nCross = nCross + 1
        elseif st == 'background' or st == 'waits' then                                  -- JOURNEY-15, 11: never the next
            if s.kind == 'turn' then xpLeft = xpLeft + (tonumber(s.xp) or 0) end
        else
            if not first then first = out[i] end
            if s.kind == 'turn' then xpLeft = xpLeft + (tonumber(s.xp) or 0) end
        end
    end
    -- a quest crossed at one step is crossed at all its steps still to do
    for _, e in ipairs(out) do
        if e.state == 'crossed' and tonumber(e.s.q) then
            for _, o in ipairs(out) do
                if o.state == 'todo' and tonumber(o.s.q) == tonumber(e.s.q) and e.why ~= 'not here now' then
                    o.state, o.why = 'crossed', e.why
                    if not p.crossed[o.s.k] then p.crossed[o.s.k] = e.why; changed = true end
                    nCross = nCross + 1
                    if o.s.kind == 'turn' then xpLeft = xpLeft - (tonumber(o.s.xp) or 0) end
                end
            end
        end
    end
    first = nil
    for _, e in ipairs(out) do if e.state == 'todo' then first = e; break end end
    if changed then store():set('levelPlan', me(), p) end
    return {steps = out, first = first, done = nDone, crossed = nCross, total = #p.steps, xpLeft = math.max(0, xpLeft)}
end

-- JOURNEY-01a: a plan made before background objectives had their step, put right once (LP.get): the steps done or
-- crossed stay where they are and the new steps go after them.
function LP.putRight(p)
    local log, done = logSet(), doneSet()
    local doneK = {}
    for _, s in ipairs(p.steps) do
        local st = LP.stepState(p, s, log, done)
        if st ~= 'todo' then doneK[s.k] = true end
    end
    LP.placeBackground(p.steps, doneK)
    return p
end

-- JOURNEY-01b (11-27): the plan of a level just left, against the minutes the level took: kept, the last LP.LOG_KEEP.
function LP.logLevel(old, lvl)
    if type(old) ~= 'table' or type(old.steps) ~= 'table' or not tonumber(old.level) or tonumber(old.level) >= lvl then
        return
    end
    local st = LP.status(old) or {}
    local start = tonumber(old.startedAt or old.made) or G.now()
    local log = store():get('levelPlanLog', me())
    log = type(log) == 'table' and U.copy(log) or {}
    log[#log + 1] = {level = tonumber(old.level), took = math.floor((G.now() - start) / 60 + 0.5),
        planned = tonumber(old.firstMins1 or old.mins1 or old.firstMins or old.mins) or 0,                -- JOURNEY-10
        xp = tonumber(old.firstPlanned or old.planned) or 0,
        need = tonumber(old.need) or 0, done = st.done or 0, crossed = st.crossed or 0, total = st.total or #old.steps,
        replans = tonumber(old.replans) or 0, at = G.now()}
    while #log > LP.LOG_KEEP do table.remove(log, 1) end
    store():set('levelPlanLog', me(), log)
end
-- The log's lines: "Level 20: planned 79 min, took 52; 9 done, 2 crossed off of 12".
function LP.logLines()
    local log = store() and store():get('levelPlanLog', me())
    local out = {}
    for i = #(type(log) == 'table' and log or {}), 1, -1 do
        local e = log[i]
        out[#out + 1] = string.format('Level %d: planned %d min, took %d; %d done, %d crossed off of %d%s', e.level or 0,
            e.planned or 0, e.took or 0, e.done or 0, e.crossed or 0, e.total or 0,
            (e.replans or 0) > 0 and string.format(' (%d replans)', e.replans) or '')
    end
    return out
end

-- QUEST-07k's shape for the errands: {['pick:Q'] = rank, ...} for the steps still to do, in the plan's order.
function LP.order()
    local p = LP.get()
    if not p then return nil end
    local st = LP.status(p)
    if not st then return nil end
    local out, rank = {}, 0
    for _, e in ipairs(st.steps) do
        if e.state == 'todo' then
            rank = rank + 1
            if not out[e.s.k] then out[e.s.k] = rank end
        end
    end
    return out
end

-- The header's words and the counts (the game's font has no arrow): "Level 20 to 21 · step 4 of 31".
function LP.info()
    local p = LP.get()
    if not p then return nil end
    local st = LP.status(p)
    if not st then return nil end
    local at = st.first and st.first.n or st.total
    return {level = p.level, step = at, of = st.total, done = st.done, crossed = st.crossed, xpLeft = st.xpLeft,
        need = LP.need(), first = st.first and st.first.s or nil,
        header = string.format('Level %d to %d \194\183 step %d of %d', p.level, p.level + (tonumber(p.levels) or 1), at,
            st.total)}
end

---------------------------------------------------------------------------------------------------
-- Making the plan.

-- JOURNEY-12: the zone a quest's work is in: its objectives' map, else its turn-in's, else its pickup's.
function LP.zoneOf(stops, place)
    local function mapOf(kind)
        for _, st in ipairs(stops or {}) do
            if st.kind == kind then
                for _, sp in ipairs(st.spots or {}) do if sp.map then return sp.map end end
            end
        end
    end
    return mapOf('obj') or mapOf('turn') or mapOf('pick') or (place and place.map)
end

-- The candidates: {q, title, xp, mins, stops, lvl, zone, log = true|nil, class = true|nil, npc, giver, place, rate}, and
-- the quests ahead (JOURNEY-11: over the level the plan reaches, a pickup alone: {q, title, lvl, npc, giver, place, rate}).
function LP.candidates(lvl, here, yield)
    local QD, R = NS.QData, QR()
    local out, seen, ahead = {}, {}, {}
    local log = store():get('quests', me())
    local fails = store():get('questFails', me())
    local dropped = store():get('planDropped', me())                                      -- JOURNEY-15
    dropped = type(dropped) == 'table' and dropped or {}
    local function gaveUp(id)
        local fe = type(fails) == 'table' and fails[id] or nil
        return (type(fe) == 'table' and fe.giveUp) or dropped[id] ~= nil or dropped[tostring(id)] ~= nil
    end
    local reach = lvl + LP.LEVELS - 1                         -- the level the plan reaches (JOURNEY-10, JOURNEY-11)
    -- his log's quests (JOURNEY-01: his log's first); one over the level the plan reaches waits for the next plan
    for _, lq in ipairs(type(log) == 'table' and log.quests or {}) do
        local id = tonumber(lq.id)
        local q = id and QD.quest(id)
        if q and not lq.failed and not QD.dungeonOf(id) and (q.l or lvl) <= reach and not gaveUp(id)
                and not R.greyKills(q, lvl, lq) then
            local mins, _, _, _, turnXp, killXp = R.estimate(q, here, lvl)
            local xp = (turnXp or 0) + (lq.complete and 0 or (killXp or 0) * R.left(lq))
            local stops = R.stopsOf(q, nil, lvl, lq)
            if xp > 0 and #stops > 0 then
                seen[id] = true
                out[#out + 1] = {q = id, title = q.n, xp = xp, qxp = turnXp or 0, mins = math.max(0.5, mins * R.left(lq)),
                    stops = stops, log = true, class = QD.isClass(id) or nil, lvl = q.l, zone = LP.zoneOf(stops)}
            end
        end
        if yield then yield() end
    end
    -- the givers anywhere (their quests open to him now: Game/Find.lua's opener; a giver marked not here passed)
    local givers = NS.Find.giversElsewhere(nil, yield)
    local news = {}
    for gi, g in ipairs(givers) do
        if yield and gi % LP.GIVER_SLICE == 0 then yield() end
        for _, q in ipairs(g.quests or {}) do
            local id = tonumber(q.id)
            -- JOURNEY-11 (11-27: "do you think we should pick quests up that are like 1 to 2 levels ahead of us"; "7. 2"):
            -- up to LP.AHEAD levels over him, the game offering it now (Find's opener: its required level met)
            if id and not seen[id] and not QD.dungeonOf(id) and lvl - (q.l or lvl) < R.GREY_GAP
                    and (q.l or lvl) - lvl <= LP.AHEAD and not gaveUp(id) and not R.greyKills(q, lvl) then
                local mins, xp, _, _, turnXp = R.estimate(q, g.place, lvl)
                if xp > 0 then
                    seen[id] = true
                    local c = {q = id, title = q.n, xp = xp, qxp = turnXp or 0, mins = math.max(0.5, mins),
                        npc = g.npc, giver = g.name, place = g.place, class = QD.isClass(id) or nil, rate = xp / math.max(0.5, mins),
                        lvl = q.l}
                    if (q.l or lvl) > reach then ahead[#ahead + 1] = c else news[#news + 1] = c end
                end
            end
        end
    end
    table.sort(news, function(a, b)
        if (a.class and 1 or 0) ~= (b.class and 1 or 0) then return a.class ~= nil end
        return a.rate > b.rate
    end)
    for i = 1, math.min(#news, LP.CANDIDATES) do
        local c = news[i]
        c.stops = R.stopsOf(QD.quest(c.q), c.place, lvl)
        c.zone = LP.zoneOf(c.stops, c.place)
        if #c.stops > 0 then out[#out + 1] = c end
        if yield and i % LP.SLICE == 0 then yield() end
    end
    return out, ahead
end

-- JOURNEY-12 (11-27: "you have me traveling most of the level across like 3 different zones"; "9. yes"): the next quest
-- of the plan. evals: {{c, i, add (seconds it adds), rate}}; held: the zones the plan holds. The best quest of those
-- zones, unless another zone's hour (its best quest with the trip there, and its next best up to LP.ZONE_LOOK on their own
-- minutes) pays LP.ZONE_GAIN times more: then that zone's best quest. nil when nothing pays the floor.
function LP.zonePick(evals, held, floor)
    local bestIn, zones, keys = nil, {}, {}
    for _, e in ipairs(evals) do
        local z = e.c.zone
        if z == nil or held[z] then
            if e.rate >= floor and (not bestIn or e.rate > bestIn.rate) then bestIn = e end
        else
            if not zones[z] then zones[z] = {}; keys[#keys + 1] = z end
            table.insert(zones[z], e)
        end
    end
    table.sort(keys)
    local bestOut, outRate
    for _, z in ipairs(keys) do
        local list = zones[z]
        table.sort(list, function(a, b) if a.rate ~= b.rate then return a.rate > b.rate end return a.c.q < b.c.q end)
        local first = list[1]
        local x, m, n = first.c.xp, math.max(0.5, first.add / 60), 1
        for k = 2, #list do
            if n >= LP.ZONE_LOOK then break end
            local e = list[k]
            local own = e.c.xp / math.max(0.5, e.c.mins)
            if own >= floor then x, m, n = x + e.c.xp, m + math.max(0.5, e.c.mins), n + 1 end
        end
        local rate = x / m
        if rate >= floor and (not outRate or rate > outRate) then bestOut, outRate = first, rate end
    end
    if bestIn and not (bestOut and outRate >= bestIn.rate * LP.ZONE_GAIN) then return bestIn end
    return bestOut
end

local function near(a, b, yards)
    if a == b then return true end
    if not (a and b and a.wx and b.wx) or (a.continent and b.continent and a.continent ~= b.continent) then return false end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return dx * dx + dy * dy <= yards * yards
end
-- JOURNEY-12: each hub stood at once: a pickup goes to the loop's first stay at its giver, a turn-in to the first stay
-- at its NPC after its objectives. How many moved.
function LP.hubMerge(tour)
    local nodes = tour.nodes
    local moved, i = 0, 3
    while i <= #nodes do
        local nd = nodes[i]
        local to
        if nd.kind == 'pick' or nd.kind == 'turn' then
            local lo = 1
            if nd.kind == 'turn' then
                for x = 2, i - 1 do if nodes[x].q == nd.q then lo = x end end
            end
            for x = lo, i - 2 do
                if near(nodes[x].pt, nd.pt, LP.HUB_YARDS) then to = x; break end
            end
        end
        if to then
            table.remove(nodes, i)
            table.insert(nodes, to + 1, nd)
            moved = moved + 1
        end
        i = i + 1
    end
    return moved
end

-- JOURNEY-11: where the plan reaches his next level (the turn-in of a quest he can do now that crosses need1, counting
-- those quests only), and each quest over his level's gate there: {[q] = index} (past the end when the plan never
-- reaches it).
function LP.gates(nodes, byQ, lvl, need1)
    local cum, b = 0, nil
    for i = 2, #nodes do
        local nd = nodes[i]
        local c = nd.kind == 'turn' and byQ[nd.q]
        if c and (tonumber(c.lvl) or lvl) <= lvl then
            cum = cum + (c.xp or 0)
            if not b and cum >= need1 then b = i end
        end
    end
    local out = {}
    for q, c in pairs(byQ) do
        if not c.pickOnly and (tonumber(c.lvl) or lvl) > lvl then out[q] = b or (#nodes + 1) end
    end
    return out, b
end
-- Whether every objective of a quest over his level comes after its gate.
function LP.gateOk(nodes, byQ, lvl, need1)
    local gate = LP.gates(nodes, byQ, lvl, need1)
    for i, nd in ipairs(nodes) do
        if nd.kind == 'obj' and gate[nd.q] and i <= gate[nd.q] then return false end
    end
    return true
end
-- A quest over his level whose objectives came before its gate: they and its turn-in go after it; with no place after
-- it (the plan never reaches its level) it is a pickup alone (keep[q] = 'pick'). The experience let go.
function LP.applyGates(tour, byQ, lvl, need1, keep)
    local T = NS.QuestTour
    local lost = 0
    local gate = LP.gates(tour.nodes, byQ, lvl, need1)
    local qs = {}
    for q in pairs(gate) do qs[#qs + 1] = q end
    table.sort(qs)
    for _, q in ipairs(qs) do
        local g = gate[q]
        local idx, bad = {}, false
        for i, nd in ipairs(tour.nodes) do
            if nd.q == q and (nd.kind == 'obj' or nd.kind == 'turn') then
                idx[#idx + 1] = i
                if nd.kind == 'obj' and i <= g then bad = true end
            end
        end
        if bad and #idx > 0 then
            if not T.reinsert(tour, idx, g) then
                keep[q] = 'pick'
                lost = lost + (byQ[q].xp or 0)
                byQ[q].pickOnly = true
            end
            gate = LP.gates(tour.nodes, byQ, lvl, need1)
        end
    end
    return lost
end

-- JOURNEY-11: after the steps moved for their background objectives and the log's room, an objective of a quest over
-- his level still before the turn-in that reaches his next level goes (with its turn-in) right after that turn-in.
function LP.gateSteps(steps, need1)
    local function splitOf()
        local cum = 0
        for i, st in ipairs(steps) do
            if st.kind == 'turn' and not st.lv then
                cum = cum + (tonumber(st.xp) or 0)
                if cum >= need1 then return i end
            end
        end
    end
    -- a turn-in moved past the point moves the point too: looked at again after each move
    local moved, guard = 0, 0
    while guard < 200 do
        guard = guard + 1
        local split = splitOf()
        if not split then return moved end
        local at
        for i = 1, split do
            if steps[i].kind == 'obj' and steps[i].lv then at = i; break end
        end
        if not at then return moved end
        local q, out = steps[at].q, {}
        for x = #steps, at, -1 do
            if steps[x].q == q and (steps[x].kind == 'obj' or steps[x].kind == 'turn') and x <= split then
                table.insert(out, 1, table.remove(steps, x))
                split = split - 1
            end
        end
        for x, m in ipairs(out) do table.insert(steps, split + x, m) end
        moved = moved + 1
    end
    return moved
end

-- JOURNEY-16 (11-27: "and that if there is a flight path nearby we don't know that we go and get it?"; "2. yes. 3. yes."):
-- a flight path he has not learned becomes a step: within LP.FLIGHT_NEAR of the route (a step there, or the walk between
-- two steps on one map), where it adds the least; further off, when knowing it saves more time on the plan's later legs
-- than the trip there costs, where that gains the most (one at a time, the best first, up to LP.FLIGHT_MAX). How many.
LP.FLIGHT_NEAR = 500        -- yd (ROUTE-16's T.FLIGHT_TRIP; his "3. yes")
LP.FLIGHT_TALK = 10         -- s with the flight master (ours)
LP.FLIGHT_MAX = 4           -- flight path steps a plan at most (ours)
local function segDist(p, a, b)
    local dx, dy = b.wx - a.wx, b.wy - a.wy
    local l2 = dx * dx + dy * dy
    local t = l2 > 0 and math.max(0, math.min(1, ((p.wx - a.wx) * dx + (p.wy - a.wy) * dy) / l2)) or 0
    local x, y = a.wx + t * dx - p.wx, a.wy + t * dy - p.wy
    return math.sqrt(x * x + y * y)
end
function LP.flightSteps(steps, start, yield)
    local TV, T = NS.Travel, NS.QuestTour
    if not (TV and TV.unlearned and T and start and #steps > 0) then return 0 end
    local list = TV.unlearned(yield)
    if #list == 0 then return 0 end
    local extra, added = {}, 0
    local function pts()
        local o = {start}
        for i, st in ipairs(steps) do o[i + 1] = T.point(st) or false end
        return o
    end
    local function leg(net, a, b)
        if not (a and b) or a == b then return 0 end
        local plain = T.plainSecs(a, b)
        local t = net and a.wx and b.wx and TV.legNet(net, a, b, plain)
        return (t and t < plain) and t or plain
    end
    local function detour(net, o, k, P)
        local a, b = o[k - 1], o[k]
        if not a then return nil end
        return leg(net, a, P) + (b and (leg(net, P, b) - leg(net, a, b)) or 0) + LP.FLIGHT_TALK
    end
    local function put(f, k)                                       -- before o[k], so before steps[k - 1]
        table.insert(steps, k - 1, {k = 'learn:' .. f.name, kind = 'learn', node = f.name, title = 'the flight path \194\183 '
            .. f.name, map = f.place.map, x = f.place.x, y = f.place.y, npc = f.npc, giver = f.who})
        extra[f.name] = true
        added = added + 1
    end
    -- on the way
    local base = TV.net()
    local rest = {}
    for _, f in ipairs(list) do
        local P = f.pt
        local o = pts()
        local best, bestK
        for k = 2, #o + 1 do
            local a, b = o[k - 1], o[k]
            local nearby = false
            if a and a.wx and a.continent == P.continent and segDist(P, a, a) <= LP.FLIGHT_NEAR then nearby = true end
            if b and b.wx and b.continent == P.continent and segDist(P, b, b) <= LP.FLIGHT_NEAR then nearby = true end
            if a and b and a.wx and b.wx and a.map == b.map and a.map ~= nil and a.continent == P.continent
                    and segDist(P, a, b) <= LP.FLIGHT_NEAR then nearby = true end
            if nearby then
                local d = detour(base, o, k, P)
                if d and (not best or d < best) then best, bestK = d, k end
            end
        end
        if bestK and added < LP.FLIGHT_MAX then put(f, bestK) else rest[#rest + 1] = f end
        if yield then yield() end
    end
    -- worth a trip: what knowing it saves on the legs after it, against the trip there
    local onCont = {}
    for _, pt in ipairs(pts()) do if pt and pt.continent then onCont[pt.continent] = true end end
    while added < LP.FLIGHT_MAX and #rest > 0 do
        base = TV.netWith(extra) or base
        local o = pts()
        local baseLeg = {}
        for j = 1, #o - 1 do baseLeg[j] = leg(base, o[j], o[j + 1]) end
        local bestGain, bestF, bestK, bestI
        for i, f in ipairs(rest) do
            if onCont[f.pt.continent] then
                local ex = {}
                for n in pairs(extra) do ex[n] = true end
                ex[f.name] = true
                local with = TV.netWith(ex)
                if with then
                    -- suffix[j]: what it saves on the legs from o[j] on (leg j: o[j] to o[j + 1])
                    local suffix = {[#o] = 0}
                    for j = #o - 1, 1, -1 do
                        suffix[j] = suffix[j + 1] + math.max(0, baseLeg[j] - leg(with, o[j], o[j + 1]))
                    end
                    for k = 2, #o + 1 do
                        local d = detour(base, o, k, f.pt)
                        local saved = suffix[k] or 0              -- learned before o[k]: the legs from o[k] on
                        if d and saved - d > 0 and (not bestGain or saved - d > bestGain) then
                            bestGain, bestF, bestK, bestI = saved - d, f, k, i
                        end
                    end
                end
            end
            if yield then yield() end
        end
        if not bestF then break end
        table.remove(rest, bestI)
        put(bestF, bestK)
    end
    return added
end

-- JOURNEY-11: a pickup alone for each quest ahead whose giver stands where the plan stands anyway (LP.HUB_YARDS of a
-- step), right after that step, while his log keeps room for it to the plan's end. How many.
function LP.aheadPicks(steps, ahead, logMax, logNow)
    local T = NS.QuestTour
    if not (T and #ahead > 0 and #steps > 0) then return 0 end
    table.sort(ahead, function(a, b) if (a.rate or 0) ~= (b.rate or 0) then return (a.rate or 0) > (b.rate or 0) end return a.q < b.q end)
    local pts = {}
    for i, st in ipairs(steps) do pts[i] = T.point(st) or false end
    local added = 0
    for _, c in ipairs(ahead) do
        local gp = c.place and T.point(c.place)
        local at
        for i, pt in ipairs(pts) do
            if gp and pt and near(pt, gp, LP.HUB_YARDS) then at = i; break end
        end
        if at then
            local open, most = logNow, 0
            for i, st in ipairs(steps) do
                if st.kind == 'pick' then open = open + 1 elseif st.kind == 'turn' then open = open - 1 end
                if i >= at and open > most then most = open end
            end
            if most + 1 <= logMax then
                table.insert(steps, at + 1, {k = 'pick:' .. c.q, kind = 'pick', q = c.q, title = c.title, map = c.place.map,
                    x = c.place.x, y = c.place.y, npc = c.npc, giver = c.giver, ahead = c.lvl})
                table.insert(pts, at + 1, gp)
                added = added + 1
            end
        end
    end
    return added
end

-- JOURNEY-01a: where most of a quest's background objective spawns (QUEST-27a, QUEST-27b), and what it is; nil when it has
-- none (or, in his log, it is complete or that objective done).
function LP.backgroundSpot(q, lq)
    local QD = NS.QData
    if not (QD and q) then return nil end
    if lq then
        if lq.complete then return nil end
        local L = QD.locate(lq, NS.Find and NS.Find.npcPlace)
        for _, o in ipairs(L.objectives or {}) do
            if not o.done and not o.skill and QD.background(o.spots or {}) then return QD.densest(o.spots), o.name end
        end
        return nil
    end
    local quest = QD.quest(q)
    if not quest then return nil end
    for _, c in ipairs(QD.candidates(quest)) do
        if QD.background(c.spots or {}) then return QD.densest(c.spots), c.name end
    end
    return nil
end

-- JOURNEY-01a: each quest of the steps with a background objective gets its objective step where most of them spawn,
-- after the steps of its first stay on that map after its pickup, and its turn-in after that step (a turn-in later in
-- the plan stays where it is). The other steps keep their order. doneK ({[step key] = true}, a plan under way): the new
-- step goes after the last of those, and with its map's stay over, at the end.
function LP.placeBackground(steps, doneK)
    local log = {}
    local lg = store() and store():get('quests', me())
    for _, e in ipairs(type(lg) == 'table' and lg.quests or {}) do if tonumber(e.id) then log[tonumber(e.id)] = e end end
    local quests, seen = {}, {}
    for _, st in ipairs(steps) do
        local q = tonumber(st.q)
        if q and not seen[q] and (st.kind == 'turn' or st.kind == 'obj') then seen[q] = true; quests[#quests + 1] = q end
    end
    for _, q in ipairs(quests) do
        local d = LP.backgroundSpot(q, log[q])
        if d and d.map and d.x and d.y then
            local kPick, kObj, kTurn = 'pick:' .. q, 'obj:' .. q, 'turn:' .. q
            local iPick, iObj, iTurn, title, lv
            for i, st in ipairs(steps) do
                if st.k == kPick then iPick = i elseif st.k == kObj then iObj = i elseif st.k == kTurn then iTurn = i end
                if tonumber(st.q) == q then title, lv = title or st.title, lv or st.lv end
            end
            local function skip(i) return i == iObj or i == iTurn end
            local after = math.max(iPick or 0, iObj or 0)
            local progress = 0                                      -- the last step done of the others
            for i, st in ipairs(steps) do
                if doneK and doneK[st.k] and tonumber(st.q) ~= q then progress = i end
            end
            if progress > after then after = progress end
            local onMap = after > 0 and steps[after].map == d.map
            local i = after + 1
            if not onMap then                                      -- its first stay on that map after the pickup
                while i <= #steps and (skip(i) or steps[i].map ~= d.map) do i = i + 1 end
                if i <= #steps then after, onMap = i, true; i = i + 1 end
            end
            if onMap then
                while i <= #steps and (skip(i) or steps[i].map == d.map) do
                    if not skip(i) then after = i end
                    i = i + 1
                end
            elseif iTurn and iTurn > progress then
                after = iTurn                                        -- never on that map: where its turn-in was
            else
                after = #steps                                       -- its turn-in passed: at the end
            end
            local obj = iObj and steps[iObj]
                or {k = kObj, kind = 'obj', q = q, title = title, map = d.map, x = d.x, y = d.y, background = true, lv = lv}
            local moveTurn = iTurn and iTurn <= after
            local out = {}
            local function put()
                out[#out + 1] = obj
                if moveTurn then out[#out + 1] = steps[iTurn] end
            end
            if after == 0 then put() end
            for j, st in ipairs(steps) do
                if not (j == iObj or (moveTurn and j == iTurn)) then out[#out + 1] = st end
                if j == after then put() end
            end
            for j = #steps, 1, -1 do steps[j] = nil end
            for j, st in ipairs(out) do steps[j] = st end
        end
    end
    return steps
end

-- The plan from where he stands: the steps in order and the experience they hold. need: what it covers (JOURNEY-10:
-- two levels); need1: his next level's part (the gate of the quests over his level, JOURNEY-11).
function LP.make(lvl, here, need, yield, exclude, startPt, need1)
    local T, R = NS.QuestTour, QR()
    if NS.Travel and NS.Travel.fresh then NS.Travel.fresh() end                              -- JOURNEY-13
    local tour = T.new(startPt or here)
    if not tour then return nil, 'where you stand is not known' end
    local cands, ahead = LP.candidates(lvl, here, yield)
    local Pace = NS.Pace and NS.Pace.db and NS.Pace.db()
    local logMax = Pace and Pace.logMax or 25
    local logNow = 0
    local log = store():get('quests', me())
    for _ in ipairs(type(log) == 'table' and log.quests or {}) do logNow = logNow + 1 end
    local rates = {}
    for _, c in ipairs(cands) do rates[#rates + 1] = c.xp / math.max(0.5, c.mins) end
    table.sort(rates)
    local median = #rates > 0 and rates[math.floor((#rates + 1) / 2)] or 0
    local floor = (R.SHARE or 0.5) * median
    local keep, xp, picks, planned = {}, 0, 0, {}
    local pts = {}
    local held = {}                                                                          -- JOURNEY-12
    if tour.nodes[1].pt.map then held[tour.nodes[1].pt.map] = true end
    local function prep(c)
        if not pts[c] then pts[c] = T.prepare(c.stops, tour.nodes[1].pt) end
        return pts[c]
    end
    local function take(c)
        local st = prep(c)
        if not (st and #st > 0) then return false end
        if not T.add(tour, st) then return false end
        keep[c.q] = true
        planned[#planned + 1] = c
        xp = xp + c.xp
        if not c.log then picks = picks + 1 end
        if c.zone then held[c.zone] = true end
        for _, nd in ipairs(tour.nodes) do if nd.q == c.q and nd.pt.map then held[nd.pt.map] = true end end
        return true
    end
    -- the class quests offered to him first (QUEST-29: picked up as soon as offered), then the rest by rate in the loop
    for _, c in ipairs(cands) do
        if c.class and not (exclude and exclude[c.q]) then take(c) end
    end
    local left = {}
    for _, c in ipairs(cands) do
        if not keep[c.q] and not (exclude and exclude[c.q]) then left[#left + 1] = c end
    end
    -- JOURNEY-11 (QUEST-06j: an objective over his level waits until he is its level): his next level is made of quests
    -- he can do now first; the quests over his level come in once those cover it
    local n1 = tonumber(need1) or need
    local function low(c) return (tonumber(c.lvl) or lvl) <= lvl end
    local xpLow = 0
    for _, c in ipairs(planned) do if low(c) then xpLow = xpLow + c.xp end end
    local lowOnly = true
    local rounds = 0
    while (xp < need * LP.MARGIN or xpLow < n1 * LP.MARGIN) and #left > 0 and rounds < LP.ROUNDS do
        rounds = rounds + 1
        if lowOnly and xpLow >= n1 * LP.MARGIN then lowOnly = false end
        local evals = {}
        for i, c in ipairs(left) do
            if (not lowOnly or low(c)) and (c.log or picks < math.max(0, logMax - logNow) + #planned) then
                local st = prep(c)
                local add = st and #st > 0 and T.plan(tour, st)
                if add then
                    evals[#evals + 1] = {c = c, i = i, add = add,
                        rate = c.xp / math.max(0.5, add / 60) * (c.log and LP.LOG_BONUS or 1)}
                end
            end
            if yield and i % LP.SLICE == 0 then yield() end
        end
        local best = LP.zonePick(evals, held, floor)                                          -- JOURNEY-12
        if not best then
            if not lowOnly then break end
            lowOnly = false                                    -- none left he can do now: the rest after his level
        else
            table.remove(left, best.i)
            take(best.c)
            if low(best.c) then xpLow = xpLow + best.c.xp end
        end
    end
    local byQ = {}
    for _, c in ipairs(planned) do byQ[c.q] = c end
    -- JOURNEY-12: each hub stood at once; JOURNEY-11: a quest over his level does its work once the plan reaches it;
    -- JOURNEY-14: then the whole route rearranged
    local hubs = LP.hubMerge(tour)
    xp = xp - LP.applyGates(tour, byQ, lvl, n1, keep)
    if yield then yield() end
    local improved = T.improve(tour, function(nodes) return LP.gateOk(nodes, byQ, lvl, n1) end, yield)
    -- the steps in the loop's order, each quest's first place of each kind
    local legs = T.walk(tour, keep)
    local steps, seenK, mins = {}, {}, 0
    local cum, mins1 = 0, nil
    for _, l in ipairs(legs) do
        local k = tostring(l.kind) .. ':' .. tostring(l.q)
        local c = byQ[l.q]
        mins = mins + (l.secs or 0) / 60
        if c and not seenK[k] and l.b then
            seenK[k] = true
            steps[#steps + 1] = {k = k, kind = l.kind, q = l.q, title = c.title, map = l.b.map, x = l.b.x, y = l.b.y,
                npc = l.kind == 'pick' and c.npc or nil, giver = l.kind == 'pick' and c.giver or nil,
                xp = l.kind == 'turn' and math.floor(c.xp + 0.5) or nil,
                lv = ((tonumber(c.lvl) or lvl) > lvl and not c.pickOnly) and c.lvl or nil}     -- JOURNEY-11
            if c.pickOnly then steps[#steps].xp, steps[#steps].ahead = nil, c.lvl end        -- JOURNEY-11
            if l.kind == 'turn' then
                mins = mins + (c.mins or 0)                                                   -- its work, at its turn-in
                if (tonumber(c.lvl) or lvl) <= lvl then cum = cum + c.xp end
                if not mins1 and cum >= n1 then mins1 = mins end
            end
        end
    end
    LP.placeBackground(steps)                                                            -- JOURNEY-01a
    LP.keepLogRoom(steps, logMax, logNow)
    LP.gateSteps(steps, n1)                                                              -- JOURNEY-11
    local aheadN = LP.aheadPicks(steps, ahead or {}, logMax, logNow)                     -- JOURNEY-11
    local okF, flights = pcall(LP.flightSteps, steps, tour.nodes[1].pt, yield)             -- JOURNEY-16
    flights = okF and flights or 0
    local stays, last = 0, nil
    for _, st in ipairs(steps) do if st.map ~= last then stays, last = stays + 1, st.map end end
    return {steps = steps, planned = math.floor(xp + 0.5), mins = math.floor(mins + 0.5), median = math.floor(median + 0.5),
        mins1 = math.floor((mins1 or mins) + 0.5), improved = improved, hubs = hubs, ahead = aheadN, stays = stays,
        flights = flights}
end

-- The log's room along the way: a pickup that would overfill his log waits until the next turn-in has made room (its
-- quest's other steps after it). The order is otherwise kept.
function LP.keepLogRoom(steps, logMax, logNow)
    local guard = 0
    local i, open = 1, logNow
    while i <= #steps and guard < 500 do
        guard = guard + 1
        local s = steps[i]
        if s.kind == 'pick' and open >= logMax then
            local j
            for x = i + 1, #steps do if steps[x].kind == 'turn' then j = x; break end end
            if not j then break end
            local moved = {}
            for x = #steps, i, -1 do
                if x ~= j and x < j and steps[x].q == s.q then table.insert(moved, 1, table.remove(steps, x)); j = j - 1 end
            end
            for x, m in ipairs(moved) do table.insert(steps, j + x, m) end
        else
            if s.kind == 'pick' then open = open + 1 elseif s.kind == 'turn' then open = open - 1 end
            i = i + 1
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Building in the background (the candidates are every giver of the world): one at a time.
LP.state = {co = nil}
-- One tick of the build: slices until LP.BUDGET_MS (LP.HURRY_MS on his Replan) is spent or it is done.
function LP.stepOnce()
    local st = LP.state
    if not st.co then return end
    if G.call('InCombatLockdown') then return end
    local clock = rawget(_G, 'debugprofilestop')
    local start = clock and clock() or 0
    local budget = st.why == 'replan' and LP.HURRY_MS or LP.BUDGET_MS
    repeat
        local ok, err = coroutine.resume(st.co)
        if not ok then st.co, st.err = nil, tostring(err); G.trace('levelPlan failed', st.err) end
        if st.co and coroutine.status(st.co) == 'dead' then
            st.co, st.why = nil, nil
            if st.pending then local f, w = st.pending, st.pendingWhy; st.pending, st.pendingWhy = nil, nil; LP.run(f, w) end
            pcall(LP.refresh)
            return
        end
    until not st.co or not clock or clock() - start >= budget
end
function LP.run(fn, why)
    local st = LP.state
    if st.co then st.pending, st.pendingWhy = fn, why; return end
    st.co, st.why = coroutine.create(fn), why
    pcall(LP.refresh)
    if C_Timer and C_Timer.NewTicker then
        local t
        t = C_Timer.NewTicker(LP.TICK, function()
            LP.stepOnce()
            if not st.co and t then t:Cancel() end
        end)
    else
        while st.co do LP.stepOnce() end
    end
end
-- The companion shows the build's words at once (and drops them when done).
function LP.refresh()
    if NS.Companion and NS.Companion.refresh then NS.Companion.refresh() end
end
-- 11-27 ("nothing happens when i hit it. would be nice to have the button text change to \"Replanning\" or something
-- with the waiting thing"): while his Replan builds, or a level has no plan yet, the big button's greyed words.
function LP.busyText()
    local st = LP.state
    if not st.co then return nil end
    if st.why == 'replan' or st.why == 'off' then return 'Replanning...' end
    if st.why == 'level' or st.why == 'new' then
        local p = store() and store():get('levelPlan', me())
        if not (type(p) == 'table' and tonumber(p.level) == level()) then return 'Planning level ' .. level() .. '...' end
    end
    return nil
end

-- JOURNEY-01: a new plan for this level. why: 'level', 'new', 'replan', 'off'.
function LP.build(why)
    if not LP.applies() then return false end
    local QD = NS.QData
    if not (QD and QD.loaded() and NS.Find and NS.Find.giversElsewhere and NS.QuestTour and QR()) then return false end
    local whyNow = why or 'new'
    LP.run(function()
        local here = NS.Pos and NS.Pos.read() or {}
        if here.instance or not here.map then return end
        local lvl, need1 = level(), LP.need()
        local need = LP.needAll(lvl)                                                          -- JOURNEY-10
        local made = LP.make(lvl, here, need, coroutine.yield, nil, nil, need1)
        if not made then return end
        local old = store():get('levelPlan', me())
        pcall(LP.logLevel, old, lvl)                                                       -- JOURNEY-01b
        local same = type(old) == 'table' and tonumber(old.level) == lvl
        local p = {level = lvl, made = G.now(), why = why or 'new', need = math.floor(need), planned = made.planned,
            mins = made.mins, steps = made.steps, crossed = {}, picked = {}, median = made.median, bgPlaced = true,
            startedAt = same and (old.startedAt or old.made) or G.now(), firstMins = same and (old.firstMins or old.mins) or made.mins,
            firstPlanned = same and (old.firstPlanned or old.planned) or made.planned,
            replans = same and ((old.replans or 0) + 1) or 0,
            levels = LP.LEVELS, need1 = math.floor(need1), mins1 = made.mins1,                   -- JOURNEY-10
            firstMins1 = same and (old.firstMins1 or old.mins1) or made.mins1,
            improved = made.improved, hubs = made.hubs, ahead = made.ahead, stays = made.stays, flights = made.flights}
        store():set('levelPlan', me(), p)
        LP.off = nil
        local say = G.say                        -- a chat line: he sees it
        pcall(say, string.format('%s level %d to %d plan: %d steps, about %d min (%d to level %d), %s XP (you need %s).',
            whyNow == 'replan' and 'Replanned:' or 'New', lvl, lvl + LP.LEVELS, #made.steps, made.mins, made.mins1, lvl + 1,
            tostring(made.planned), tostring(math.floor(need))))
        if NS.Sched and NS.Sched.errands then pcall(NS.Sched.errands) end
    end, whyNow)
    return true
end

-- JOURNEY-02: short of the level's experience (steps crossed off), more is added at the end, from the last step's place.
function LP.topUp()
    local p = LP.get()
    if not p then return end
    local st = LP.status(p)
    local need = (tonumber(p.levels) or 1) >= 2 and LP.needAll(p.level) or LP.need()            -- JOURNEY-10
    if not st or st.xpLeft >= need or (p.appendedAt and G.now() - p.appendedAt < 300) then return end
    p.appendedAt = G.now()
    store():set('levelPlan', me(), p)
    LP.run(function()
        local last = p.steps[#p.steps]
        local here = NS.Pos and NS.Pos.read() or {}
        local from = last and {map = last.map, x = last.x, y = last.y} or here
        local exclude = {}
        for _, s in ipairs(p.steps) do exclude[tonumber(s.q) or -1] = true end
        local made = LP.make(level(), here, math.max(0, need - st.xpLeft), coroutine.yield, exclude, from)
        local cur = LP.get()
        if not (made and cur and cur.made == p.made) then return end
        for _, s in ipairs(made.steps) do cur.steps[#cur.steps + 1] = s end
        cur.planned = (tonumber(cur.planned) or 0) + made.planned
        cur.appended = (tonumber(cur.appended) or 0) + #made.steps
        store():set('levelPlan', me(), cur)
        if #made.steps > 0 then
            local say = G.say                        -- a chat line: he sees it
            pcall(say, string.format('Plan: %d steps added at the end (some were crossed off).', #made.steps))
        end
    end)
end

---------------------------------------------------------------------------------------------------
-- JOURNEY-02: off the plan for LP.OFF_MIN minutes (not on the map of the step to do nor the next few, not getting closer
-- to it) asks "Replan from here?". Sampled once a minute; never in a fight, an instance or the air.
LP.samples = {}
function LP.offMin()
    local s = store() and store():get('settings', 'account')
    return (type(s) == 'table' and tonumber(s.replanAfter)) or LP.OFF_MIN                   -- JOURNEY-09: a setting
end
function LP.offTick()
    local info = LP.info()
    if not (info and info.first) then LP.samples = {}; return end
    if LP.quietUntil and G.now() < LP.quietUntil then return end
    local here = NS.Pos and NS.Pos.read() or {}
    if G.flying() then LP.samples = {}; return end
    local p = LP.get()
    local st = LP.status(p)
    local maps = {}
    local k = 0
    for _, e in ipairs(st.steps) do
        if e.state == 'todo' then
            maps[e.s.map] = true
            k = k + 1
            if k > LP.LOOK_AHEAD then break end
        end
    end
    local onMap = here.map ~= nil and maps[here.map] == true
    local loc = NS.Arrow and NS.Arrow.locate
    local d = loc and NS.Pos.distance(here, loc({map = info.first.map, x = info.first.x, y = info.first.y})) or nil
    if onMap then LP.samples = {}; return end
    table.insert(LP.samples, {t = G.now(), d = d, inst = here.instance})
    local mins = LP.offMin()
    while #LP.samples > mins + 2 do table.remove(LP.samples, 1) end
    local first = LP.samples[1]
    if not first or G.now() - first.t < mins * 60 then return end
    if first.d and d and d < first.d - LP.PROGRESS then return end                    -- on his way to it
    if here.instance or G.inCombat() then return end                                  -- asked once he is out
    LP.samples = {}
    LP.ask()
end
function LP.ask()
    local keep = function() LP.quietUntil = G.now() + LP.QUIET end
    local replan = function() LP.build('off') end
    if NS.Choice and NS.Choice.ask then
        NS.Choice.ask('Off the plan', 'You have been away from your level plan for ' .. LP.offMin() .. ' minutes. Make a new '
            .. 'plan from here?', {'Keep the plan', keep}, {'Replan from here', replan})
    end
end

---------------------------------------------------------------------------------------------------
-- When a plan is made: none for this level (at login, after a level, when leveling mode comes on), and his Replan.
LP.dingAt = nil
function LP.tick()
    if not LP.applies() then return end
    if LP.state.co then return end
    local p = store():get('levelPlan', me())
    local stale = type(p) ~= 'table' or tonumber(p.level) ~= level()
    if stale then
        if LP.dingAt and G.now() - LP.dingAt < LP.DING_WAIT then return end
        LP.build((type(p) == 'table' and tonumber(p.level) and tonumber(p.level) < level()) and 'level' or 'new')
        return
    end
    pcall(LP.topUp)
end
function LP.replan()
    if not LP.applies() then
        local say = G.say                        -- a chat line: he sees it
        pcall(say, 'No level plan: leveling mode is off (or you are questing together).')
        return
    end
    local say = G.say                            -- a chat line: he sees it
    if LP.state.co then pcall(say, 'Replanning: the plan being made finishes first.')
    else pcall(say, 'Replanning from where you stand...') end
    LP.build('replan')
end
G.on('PLAYER_LEVEL_UP', function() LP.dingAt = G.now() end)
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(5, function() pcall(LP.tick) end)
    C_Timer.NewTicker(60, function() pcall(LP.offTick) end)
end

---------------------------------------------------------------------------------------------------
-- JOURNEY-15 (11-27: "there has to be OPTIONS on the row(s) i'm currently on for like \"Do this quest in the background\"
-- so i can move on to the next row or something"; "10. all three"): a quest row's menu.
local function say(text) local s = G.say; pcall(s, text) end      -- a chat line: he sees it
-- The plan when it holds this quest, and its title.
function LP.inPlan(q)
    q = tonumber(q)
    local p = q and LP.get()
    if not p then return nil end
    for _, st in ipairs(p.steps) do if tonumber(st.q) == q then return p, st.title end end
    return nil
end
function LP.hasStep(k)
    local p = LP.get()
    for _, st in ipairs(p and p.steps or {}) do if st.k == k then return true end end
    return false
end
function LP.isBackground(q)
    local p = LP.get()
    return p ~= nil and type(p.bg) == 'table' and p.bg[tonumber(q)] == true
end
-- In the background (on) or back in the plan.
function LP.background(q, on)
    q = tonumber(q)
    local p, title = LP.inPlan(q)
    if not p then return false end
    p.bg = type(p.bg) == 'table' and p.bg or {}
    p.bgTurned = type(p.bgTurned) == 'table' and p.bgTurned or {}
    p.bg[q] = on and true or nil
    p.bgTurned[q] = nil
    store():set('levelPlan', me(), p)
    say(on and ('In the background: ' .. tostring(title) .. '. The plan moves on; its turn-in comes back once it is done.')
        or ('Back in the plan: ' .. tostring(title) .. '.'))
    return true
end
-- Later: the step, with its quest's steps after it, to the end of this zone's stay (already the last there: after the
-- next stay).
function LP.later(k)
    local p = LP.get()
    if not p then return false end
    local steps, i = p.steps, nil
    for x, st in ipairs(steps) do if st.k == k then i = x; break end end
    if not i or not steps[i + 1] then return false end
    local m = steps[i].map
    local q = tonumber(steps[i].q)
    local j = i
    while steps[j + 1] and steps[j + 1].map == m do j = j + 1 end
    -- nothing of another quest after it in this stay: after the next stay
    local others = false
    for x = i + 1, j do if not q or tonumber(steps[x].q) ~= q then others = true end end
    if not others then
        if not steps[j + 1] then return false end
        local m2 = steps[j + 1].map
        j = j + 1
        while steps[j + 1] and steps[j + 1].map == m2 do j = j + 1 end
    end
    local moved, isMoved = {}, {}
    for x = i, j do
        if x == i or (q and tonumber(steps[x].q) == q) then moved[#moved + 1] = steps[x]; isMoved[steps[x]] = true end
    end
    local out = {}
    for x, st in ipairs(steps) do
        if not isMoved[st] then out[#out + 1] = st end
        if x == j then for _, mv in ipairs(moved) do out[#out + 1] = mv end end
    end
    p.steps = out
    p.later = (tonumber(p.later) or 0) + 1
    store():set('levelPlan', me(), p)
    say('Later: ' .. tostring(steps[i].title) .. ' moved after this stay.')
    return true
end
-- Drop: crossed off this plan and left out of the next ones.
function LP.drop(q)
    q = tonumber(q)
    local p, title = LP.inPlan(q)
    if not p then return false end
    p.dropped = type(p.dropped) == 'table' and p.dropped or {}
    p.crossed = type(p.crossed) == 'table' and p.crossed or {}
    p.dropped[q] = true
    for _, st in ipairs(p.steps) do if tonumber(st.q) == q then p.crossed[st.k] = 'dropped' end end
    store():set('levelPlan', me(), p)
    local d = store():get('planDropped', me())
    d = type(d) == 'table' and U.copy(d) or {}
    d[q] = G.now()
    store():set('planDropped', me(), d)
    say('Dropped from the plan: ' .. tostring(title) .. '.')
    return true
end
-- A quest put in the background, its work done: its turn-in to where it adds the least walk among the steps still to
-- do (from where he stands).
function LP.placeTurn(p, q, log, done)
    local T = NS.QuestTour
    local ti
    for i, st in ipairs(p.steps) do if st.k == 'turn:' .. q then ti = i end end
    if not (ti and T) then return false end
    local turn = table.remove(p.steps, ti)
    local tp = T.point(turn)
    local here = NS.Pos and NS.Pos.read() or {}
    local hp = here.wx and here or (NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(here)) or here
    local function d(a, b)
        if not (a and b and a.wx and b.wx) then return 1e6 end
        if a.continent and b.continent and a.continent ~= b.continent then return 1e6 end
        return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
    end
    local prev, best, at = hp, nil, #p.steps + 1
    for i, st in ipairs(p.steps) do
        if LP.stepState(p, st, log, done) == 'todo' then
            local sp = T.point(st)
            local add = d(prev, tp) + d(tp, sp) - d(prev, sp)
            if not best or add < best then best, at = add, i end
            prev = sp
        end
    end
    if not best or d(prev, tp) < best then at = #p.steps + 1 end
    table.insert(p.steps, at, turn)
    return true
end

-- For Send debug (Game/Debug.lua).
function LP.debug()
    local p = store() and store():get('levelPlan', me())
    if type(p) ~= 'table' then return {applies = LP.applies(), none = true, err = LP.state.err} end
    local st = (tonumber(p.level) == level()) and LP.status(p) or nil
    local out = {applies = LP.applies(), level = p.level, made = p.made, why = p.why, need = p.need, planned = p.planned,
        mins = p.mins, steps = #(p.steps or {}), appended = p.appended, err = LP.state.err, building = LP.state.co ~= nil,
        quietUntil = LP.quietUntil, off = #LP.samples, list = {}, log = LP.logLines(),
        levels = p.levels, need1 = p.need1, mins1 = p.mins1, improved = p.improved, hubs = p.hubs, ahead = p.ahead,
        stays = p.stays, later = p.later, flights = p.flights,
        travel = (function()                                                                 -- JOURNEY-13
            if not (NS.Travel and NS.Travel.debug) then return nil end
            local ok, t = pcall(NS.Travel.debug)
            return ok and t or nil
        end)()}
    for i, e in ipairs(st and st.steps or {}) do
        if i > 60 then break end
        out.list[i] = string.format('%d. %s %s (%s)%s', i, tostring(e.s.kind), tostring(e.s.title), e.state,
            e.why and (': ' .. tostring(e.why)) or '')
    end
    return out
end
