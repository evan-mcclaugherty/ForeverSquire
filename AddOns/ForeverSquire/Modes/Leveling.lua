-- ForeverSquire mode: Leveling (squire/spec/leveling.md).
-- Follows the journey the desktop app compiled (Data/Journey.lua): zone visits, each a list of steps in order. It plans
-- nothing in the game: it marks steps done from what Quests and Travel say happened, shows the next ones, wants the
-- journey's quests taken at their givers, and asks the app for the next journey through a Sync. The journey is set in
-- stone (JOURNEY-02): moving, a town, loot or a new errand never change it. Around the steps (11-29):
--   * QUEST-20a: the quest whose objective leads is the game's tracked quest, none of ours at a pickup or turn-in;
--   * QUEST-20b: an objective's arrow sweeps its spawn spots on his map, 40 yd reached each;
--   * QUEST-20c: of the mobs that drop it (or give its kill), only the ones at most a level over him lead;
--   * QUEST-27, JOURNEY-01a: a background objective's row is greyed "On your way" until the plan reaches its step;
--   * QUEST-01a: what the journey's next quests need (their items, the item that starts one) is kept;
--   * QUEST-14a: a profession quest of his is wanted at any giver; QUEST-28a: a quest whose kills pay him nothing is
--     offered to let go (through Quests' own rows, the `letGo` ask);
--   * JOURNEY-01b: each level's plan is logged against the minutes it took;
--   * JOURNEY-13: the flight map's prices and the teleport runes' prices are kept for the compiler.
-- Nothing here sends him to a town (11-29: "never send him to a city"): a town's needs are other modules' own.
local _, FS = ...
local L = FS.module('Leveling', {
    job = 'Reach the next level fastest by following the journey the app compiled.',
    saved = {version = 1, limit = 200000},
    mode = {shows = {now = true, steps = true, soon = 'town', way = 'near', someday = 'idle'}, side = true},   -- MODE-01
    settings = {
        {key = 'showSteps', default = 3, min = 1, max = 8, step = 1, words = 'Journey steps shown at a time'},
    },
})
L.SWEEP_REACH = 40            -- QUEST-20b: yd from a spawn spot that count as reached (ours)
L.SWEEP_SPOTS = 80            -- QUEST-20b: spots of an objective swept, the most spawns first (40 until QUEST-20d)
L.AREA_LINK = 150             -- QUEST-20d: yd between two spawn spots of one area (ours)
L.AREA_WALK = 400             -- QUEST-20d: an area this many yd off counted half its spawns (ours; not since QUEST-20g)
L.AREA_TRIED = 3600           -- QUEST-20f: an area he moved on from is passed over this long (s; Not here's hour)
L.WIDE_UP = 2                 -- QUEST-20f: every fitting area passed, mobs starting at most this many levels over him (ours)
L.CAMP_MIN = 3                -- QUEST-20f1: an area of this many spawns together is a camp, the game's blue zone (ours)
L.PIN_YD = 200                -- QUEST-20e: yd from the game's own marker of a quest within which an area of it leads (ours)
L.PIN_KEEP = 30               -- QUEST-20e: s the game's marker of a quest is kept before it is read again (ours)
L.FIT_UP = 1                  -- QUEST-20c: of an objective's mobs, the ones at most this many levels over him lead (ours)
L.WAY_ROWS = 8                -- QUEST-27, UI-67b: "On your way" rows past the next steps, in their own section (ours)
L.GREY_UNDER = 5              -- QUEST-28: a kill pays him only when the mob is at most 5 levels under him
L.LOG_KEEP = 10               -- JOURNEY-01b: the last levels kept (ArthasForever2's LP.LOG_KEEP)
L.PRICES_DELAY = 0.5          -- Q-EVT-13: the flight map is read a beat after it opens

local KIND_WORDS = {pick = 'Pick up', turn = 'Turn in', learn = 'Learn the flight path'}
-- JOURNEY-30 (11-30 later: "put the level of the quest in the row just like logs do it [16]"): a quest's title with its
-- level in front, as the game's quest log shows it (the quest data's level, else the log's)
function L.titled(q, title, lvl)
    local l = tonumber(lvl)
    if not l then
        local qd = q and FS.ask('Quest data', 'quest', q)
        l = type(qd) == 'table' and tonumber(qd.l) or nil
    end
    return (l and l > 0) and ('[' .. l .. '] ' .. tostring(title)) or tostring(title)
end
local steps, journey, stamp            -- this character's journey, flattened: {{visit, n, kind, q, ...}}
local visited = {}                     -- QUEST-20b: [quest:objective:map] = {[spot] = true}, this session
local aim                              -- QUEST-20b: the spot the leading objective points at now
local partyAim                         -- QUEST-20d: Party's leading objective's spot (its own list, the same sweep)
local tracked                          -- QUEST-20a: the quest we made the game's tracked quest

local function mine() return L:charSaved() end
local function account() return L:saved() end
local function round(x) return math.floor((x or 0) + 0.5) end

-- This character's journey from the app's file, flattened once per stamp; each step's planned second from the start.
local function load()
    local all = type(FS.journeys) == 'table' and FS.journeys or {}
    local j = all[FS.game.me()]
    if type(j) ~= 'table' then journey, steps, stamp = nil, nil, nil; return nil end
    if j.stamp == stamp and steps then return steps end
    journey, stamp, steps = j, j.stamp, {}
    local start = 0
    for v, visit in ipairs(j.visits or {}) do
        local last = 0
        for _, st in ipairs(visit.steps or {}) do
            local s = {}
            for k, val in pairs(st) do s[k] = val end
            s.visit, s.zone = v, visit.zone
            s.lvlIn, s.lvlOut, s.vmins = visit.lvlIn, visit.lvlOut, visit.mins                 -- JOURNEY-35
            s.n = #steps + 1
            s.at = start + (tonumber(st.t) or 0)
            last = math.max(last, tonumber(st.t) or 0)
            steps[#steps + 1] = s
        end
        start = start + math.max(last, (tonumber(visit.mins) or 0) * 60)
    end
    return steps
end
L.load = load

-- JOURNEY-02: a step that cannot be done (the quest lost) is crossed off; the rest stays. A travel step once passed
-- stays passed.
local function crossed()
    local s = mine()
    if not s then return {} end
    if s.crossedFor ~= stamp then s.crossed, s.passed, s.crossedFor = {}, {}, stamp end
    s.crossed = s.crossed or {}
    return s.crossed
end
local function passed()
    crossed()
    local s = mine()
    if not s then return {} end
    s.passed = s.passed or {}
    return s.passed
end

local function inLog(q) return FS.ask('Quests', 'inLog', q) == true end
local function done(q) return FS.ask('Quests', 'done', q) == true end

-- OTHER-11i (12-01): what every step reads of the quests (the crossed off, the finished, his log), read once for a whole
-- pass over the steps instead of three asks a step (74 steps: ~370 asks each time the next steps were worked out)
function L.passCtx()
    local c = {crossed = crossed(), done = FS.ask('Quests', 'doneSet') or {}, log = {},
               here = FS.ask('Travel', 'here') or {},
               level = tonumber((FS.ask('Characters', 'me') or {}).level)}             -- OTHER-11k: once a pass
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do if tonumber(e.id) then c.log[tonumber(e.id)] = e end end
    return c
end
-- QUEST-42: whether a quest is a battleground's (read once a quest)
local pvpQuest = {}
function L.isPvp(q)
    local v = pvpQuest[q]
    if v == nil then v = FS.ask('Quest data', 'isPvp', q) == true; pvpQuest[q] = v end
    return v
end
function L.stepDone(s, c)
    if s.kind == 'learn' then return s.node ~= nil and FS.ask('Travel', 'knows', s.node) == true end
    if s.kind == 'travel' then
        local p = passed()
        if p[s.n] then return true end
        local here = c and c.here or FS.ask('Travel', 'here') or {}
        local nxt = steps and steps[s.n + 1]
        local yes = (s.toMap ~= nil and here.map == s.toMap) or (nxt ~= nil and nxt.kind ~= 'travel' and L.stepDone(nxt, c))
        if yes then p[s.n] = true end
        return yes and true or false
    end
    local q = tonumber(s.q)
    if not q then return false end
    if (c and c.crossed or crossed())[q] then return true end
    -- QUEST-41a: a quest teaching a secondary profession he lacks (a plan made before the rule): none of its steps
    if s.title and tostring(s.title):find('^Camping 101') and FS.ask('Quests', 'teachesNotHis', q) then return true end
    if L.isPvp(q) then return true end                       -- QUEST-42: a battleground's quest (a plan made before)
    if c then if c.done[q] then return true end elseif done(q) then return true end
    if L.greyNow(q, c and c.level) then return true end  -- QUEST-28c: its kills pay him nothing at his level now
    local held
    if c then held = c.log[q] ~= nil else held = inLog(q) end
    if s.kind == 'pick' and s.startItem and not held then                      -- QUEST-36: looted, BAG-06 starts it
        return (tonumber(FS.ask('Characters', 'count', tonumber(s.startItem) or s.startItem, 'bags')) or 0) > 0
    end
    if s.kind == 'pick' then return held end
    if s.kind == 'obj' then return held and FS.ask('Quests', 'objectiveDone', q, s.what, s.oi) == true end
    return false                                        -- a turn-in: done only when the game lists it finished
end

-- QUEST-22c, QUEST-21, QUEST-15c (Services/Quests.lua): what the marks and the log say of a step: 'pass' (left out while
-- it stands), or the words it waits on, greyed in place (a marked giver, a full log). A held pickup is not counted among
-- the steps shown, and its quest's later steps wait behind it.
-- QUEST-29k (12-07, "from now on just work in class quests as picking them up. i'll do them on my own"): a class quest's
-- step of the plan (one made before 12-07 carries its work and its turn-in, and its pickups anywhere) is left out: the
-- class quest is his to do from its own row (L.classRows); only a pickup the plan makes on its way (JOURNEY-24's "for
-- later") stays
local classMemo = {}
local function classStep(s)
    local q = tonumber(s.q)
    if not q or s.kind == 'travel' or (s.kind == 'pick' and s.pickOnly) then return false end
    local c = classMemo[q]
    if c == nil then
        local d = FS.ask('Quest data', 'quest', q)
        c = d ~= nil and (tonumber(d.c) or 0) > 0 and not d.sk
        classMemo[q] = c
    end
    return c
end
L.classStep = classStep
-- QUEST-36a: the loot step of an item a random drop (more than five kinds of mob drop it) is passed over in a plan made
-- before: no place to go for it; looted, BAG-06b's Start quest starts it
local randomMemo = {}
local function randomDrop(s)
    local q = tonumber(s.q)
    if not q or s.kind ~= 'pick' or not s.startItem then return false end
    local v = randomMemo[q]
    if v == nil then v = FS.ask('Quest data', 'randomDrop', q) == true; randomMemo[q] = v end
    return v
end
L.randomDrop = randomDrop
local function hold(s)
    if classStep(s) then return 'pass' end                                                       -- QUEST-29k
    if randomDrop(s) then return 'pass' end                                                      -- QUEST-36a
    local off, drop = L.putOff(s)                                                                -- JOURNEY-30a
    if drop then return 'pass' end
    if off then return off end
    if s.kind == 'obj' or s.kind == 'travel' then return nil end
    if s.kind == 'pick' and L.chainShut(s.q) then return 'pass' end                              -- QUEST-28d
    return FS.ask('Quests', 'stepHold', s.kind, s.q, s.npc)
end
-- OTHER-11w (12-02, "continue": each 25 yd the steps were walked again from the journey's first, every step already done
-- asked once more whether it was done or held, ~4.7 ms in his game): a step's done and held are kept while nothing that
-- moves them is said (L.NEXT_SAID less where he stands; L.NEXT_KEEP seconds at most, never for a press); a travel step,
-- done by the map he is on, is asked each time
local STATUS_SAID = {}
local statusMemo, statusSig, statusAt, statusStamp = {}, nil, nil, nil
local function statusFresh()
    local t, sig = FS.game.now(), FS.busSig(STATUS_SAID)
    if statusStamp ~= stamp or statusSig ~= sig or not statusAt or t - statusAt >= L.NEXT_KEEP or (FS.acting or 0) > 0 then
        statusMemo, statusSig, statusAt, statusStamp = {}, sig, t, stamp
    end
end
local function doneOf(s, c)
    if s.kind == 'travel' then return L.stepDone(s, c) end
    statusFresh()
    local e = statusMemo[s]
    if not e then e = {}; statusMemo[s] = e end
    if e.done == nil then e.done = L.stepDone(s, c) and true or false end
    return e.done
end
local function holdOf(s)
    if s.kind == 'travel' or s.kind == 'obj' then return hold(s) end
    statusFresh()
    local e = statusMemo[s]
    if not e then e = {}; statusMemo[s] = e end
    if e.hold == nil then e.hold = hold(s) or false end
    return e.hold or nil
end
------------------------------------------------------------------------- JOURNEY-08h: a dungeon he picked, alone
-- JOURNEY-08h (12-11, Brightwell in Stormwind beside Wilder Thistlenettle, The Deadmines picked from the menu: "put it in
-- dungeon mode for deadmines and its just doing nothing. i'm standing next to the quest giver that gives 2 deadmines
-- quests"; the pick was only UI-55b's pin on its entrance): alone, a dungeon he picks is a trip as JOURNEY-08a's is for
-- two: the earlier steps in his log ready to turn in (JOURNEY-08e), the steps of a started chain he holds (08f), and its
-- pickups on the way (08d: a giver in the dungeon's zone or at most 3 minutes out of the straight way from where he
-- picked it; a started chain's anywhere), nearest next from there (taken as he talks to the giver), then its entrance.
-- Its rows come first, the To do, the HUD and the pin with them; it ends at the entrance, with Stop, or after 3 hours.
L.TRIP_KEEP = 2
local tripMemo, tripIds = nil, {}
local function zoneOf(map)
    local names = FS.ask('Quest data', 'mapNames')
    return (names and names[map]) or (FS.game.mapName and FS.game.mapName(map)) or nil
end
local function tripDoWords(id, title)
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if tonumber(e.id) == tonumber(id) then
            for _, o in ipairs(e.objs or {}) do
                if not o.done and o.name and o.name ~= '' then
                    local count = (tonumber(o.need) or 0) > 1 and (' ' .. (tonumber(o.have) or 0) .. '/' .. o.need) or ''
                    return tostring(o.name) .. count .. ' · ' .. tostring(e.title or title)
                end
            end
            break
        end
    end
    return 'Do ' .. tostring(title)
end
-- JOURNEY-08n: where his trip stands: 'pre' (its quests, then its entrance), 'in' (in the dungeon: the run's own rows
-- lead, QUEST-10e), 'dead' (out of it after the run, dead or a ghost: back to his body first), 'after' (its turn-ins)
function L.tripPhase(h, d)
    if not h.ran then return 'pre' end
    for _, n in ipairs(FS.ask('Dungeons', 'here') or {}) do if n == d then return 'in' end end
    if FS.game.dead() then return 'dead' end
    return 'after'
end
-- JOURNEY-08n (12-16, Brightwell, Excavation Site: Wetlands: "what we need to do for "go to dungeon" is then after the
-- dungeon turn in all the quests"): after the run, each quest of it ready, "Turn in X · NPC, zone (Excavation Site:
-- Wetlands)", nearest next by travel minutes from its entrance (JOURNEY-08i's), wherever its giver is; a quest of it not
-- finished in the run greyed after them, kept for another run
function L.afterRows(d)
    local a = FS.ask('Dungeons', 'afterRun', d) or {}
    local ent = FS.ask('Dungeons', 'entrance', d)
    local here = FS.ask('Travel', 'here') or {}
    local start = ent or ((here.map and here.x) and {map = here.map, x = here.x, y = here.y}) or nil
    local list = {}
    for _, tk in ipairs(a.turns or {}) do
        if tk.place then list[#list + 1] = {id = tk.id, pk = tk, place = tk.place, turn = true} end
    end
    local ordered = (#list > 1 and start) and FS.ask('Party', 'goOrder', list, start, true) or list
    local why = 'After the run of ' .. d .. ' (JOURNEY-08n): each quest of it ready is turned in, nearest next from its '
        .. 'entrance; then the trip ends'
    local rows = {}
    for _, x in ipairs(ordered) do
        local pk, pl = x.pk, x.pk.place or {}
        local z = pl.map and pl.map ~= here.map and zoneOf(pl.map)
        local step = FS.ask('Dungeons', 'stepWords', pk, d) or ''
        rows[#rows + 1] = {key = 'dturn' .. pk.id, q = pk.id, look = 'turn', place = pk.place,
                           words = 'Turn in ' .. L.titled(pk.id, pk.title) .. ' · ' .. tostring(pk.giver or pl.name or '?')
                               .. (z and (', ' .. z) or '') .. step,
                           why = why .. string.format('\n%s, %s (%.0f, %.0f)', tostring(pk.giver or '?'),
                                                      zoneOf(pl.map) or ('map ' .. tostring(pl.map)), pl.x or 0, pl.y or 0)}
    end
    for _, lf in ipairs(a.left or {}) do
        rows[#rows + 1] = {key = 'dleft' .. lf.id, q = lf.id, look = 'obj', leftTitle = lf.title,
                           words = lf.inside and ('Turn in ' .. L.titled(lf.id, lf.title) .. ' · inside ' .. d)
                               or (tripDoWords(lf.id, lf.title) .. ' · not finished in the run'),
                           wait = lf.inside and ('Its giver is inside ' .. d .. ': another run') or ('In ' .. d .. ': another run'),
                           why = 'Not finished in the run (JOURNEY-08n): it stays in your log for another run of ' .. d}
    end
    return rows
end
function L.tripRows()
    local h = FS.ask('Director', 'pin')
    if type(h) ~= 'table' or h.kind ~= 'dungeon' then tripMemo, tripIds = nil, {}; return {} end
    statusFresh()
    local t = FS.game.now()
    local d = tostring(h.dungeon or h.words or '')
    local phase = L.tripPhase(h, d)                                                              -- JOURNEY-08n
    if tripMemo and tripMemo.sig == statusSig and tripMemo.pin == h.at and tripMemo.phase == phase
            and t - tripMemo.t < L.TRIP_KEEP then
        return tripMemo.rows
    end
    if phase ~= 'pre' then
        local rows = phase == 'after' and L.afterRows(d) or {}
        tripIds = {}
        tripMemo = {sig = statusSig, pin = h.at, t = t, rows = rows, phase = phase}
        return rows
    end
    local g = FS.ask('Dungeons', 'gather', d) or {}
    local ent = FS.ask('Dungeons', 'entrance', d)
    local here = FS.ask('Travel', 'here') or {}
    local start = h.from or (here.map and here.x and {map = here.map, x = here.x, y = here.y}) or ent   -- a pick made before
    local why = 'You picked ' .. d .. ' (JOURNEY-08h): its quests first, then the dungeon'
    local list, skipped, seen = {}, {}, {}
    -- JOURNEY-08o (12-17, Brightwell on the boat to Southshore for City of Dalaran: "wait a i minute i'm on a BOAT to
    -- dalaran and the quests start in stormwind!?"; 12-16: "you have the dungeon journal, it lists ALL quests, why didnt'
    -- we get them all?"): every pickup of the dungeon he picked, wherever its giver is, nearest next by travel minutes
    -- (JOURNEY-08i's); none is left out as off the way (was JOURNEY-08d's 3 minutes)
    local function onWay() return true end
    for _, tk in ipairs(g.turns or {}) do
        if tk.place and not seen['t' .. tk.id] and onWay(tk) then
            seen['t' .. tk.id] = true
            list[#list + 1] = {id = tk.id, pk = tk, place = tk.place, turn = true}
        end
    end
    for _, dk in ipairs(g.doing or {}) do
        if not seen['d' .. dk.id] then
            seen['d' .. dk.id] = true
            list[#list + 1] = {id = dk.id, pk = dk, place = dk.place, doing = true}
        end
    end
    for _, pk in ipairs(g.picks or {}) do
        if pk.place and not seen['p' .. pk.id] and onWay(pk) then
            seen['p' .. pk.id] = true
            list[#list + 1] = {id = pk.id, pk = pk, place = pk.place}
        end
    end
    local leftOut = #skipped > 0 and ('\nLeft out, out of the way (JOURNEY-08d): ' .. table.concat(skipped, ', ')) or ''
    local hereMap = (FS.ask('Travel', 'here') or {}).map
    local rows, ids = {}, {}
    local ordered = (#list > 1 and start) and FS.ask('Party', 'goOrder', list, start, true) or list     -- JOURNEY-08i
    for _, x in ipairs(ordered) do
        local pk = x.pk
        local step = FS.ask('Dungeons', 'stepWords', pk, d) or ''                                  -- JOURNEY-08l
        local pl = pk.place or {}
        local z = pl.map and pl.map ~= hereMap and zoneOf(pl.map)
        local at = tostring(pk.giver or pl.name or '?') .. (z and (', ' .. z) or '')
        if x.doing and pk.inside then                                                              -- JOURNEY-08l, QUEST-10d
            rows[#rows + 1] = {key = 'ddo' .. pk.id, q = pk.id, look = 'obj', words = tripDoWords(pk.id, pk.title) .. step,
                               wait = 'In ' .. d .. ': on the run',
                               why = why .. '; a step of ' .. tostring(pk.forTitle) .. ' you hold, done inside ' .. d
                                   .. ' (QUEST-10d): it waits for the run, never a walk to its giver (JOURNEY-08l)'}
        elseif x.doing then
            rows[#rows + 1] = {key = 'ddo' .. pk.id, q = pk.id, look = 'obj', words = tripDoWords(pk.id, pk.title) .. step,
                               place = pk.place, why = why .. '; a step of ' .. tostring(pk.forTitle) .. ' you hold (JOURNEY-08f)',
                               wait = not pk.place and "No spot is known for it: where the game's quest marker shows it" or nil}
        elseif x.turn then
            rows[#rows + 1] = {key = 'dturn' .. pk.id, q = pk.id, look = 'turn', place = pk.place,
                               words = 'Turn in ' .. L.titled(pk.id, pk.title) .. ' · ' .. at .. step,
                               why = why .. '; it opens ' .. tostring(pk.forTitle) .. ' (JOURNEY-08e)'}
        else
            ids[tonumber(pk.id)] = true
            rows[#rows + 1] = {key = 'dpick' .. pk.id, q = pk.id, look = 'pick', place = pk.place,
                               words = 'Pick up ' .. L.titled(pk.id, pk.title) .. ' · ' .. at .. step,
                               why = why .. '; taken as you talk to ' .. tostring(pk.giver or 'its giver') .. leftOut}
        end
    end
    local open = false
    for _, r in ipairs(rows) do if not r.wait then open = true; break end end
    if ent and not open then                                     -- its entrance once nothing of it is left (as JOURNEY-08a's)
        local words = 'Go to ' .. d
        local entZone = zoneOf(ent.map)
        local entPlace = {map = ent.map, x = ent.x, y = ent.y, name = d .. ' entrance'}
        local wl = FS.ask('Way in', 'lead', {dungeon = d}, entPlace, words) or {}                      -- ROUTE-25c
        local later = #(g.waits or {})
        rows[#rows + 1] = {key = 'dgo', words = wl.words or words, place = wl.place or entPlace, way = wl.way,
                           why = 'Every quest of it you can pick up now is in your log'
                               .. ' (JOURNEY-08h)' .. (later > 0 and ('; ' .. later .. ' more open later (a level, or an earlier quest first)') or '')
                               .. string.format('\nThe entrance: %s (%.0f, %.0f)%s', entZone or ('map ' .. tostring(ent.map)),
                                                ent.x or 0, ent.y or 0, ent.how and ('. ' .. tostring(ent.how)) or '')
                               .. leftOut .. (wl.why or '')}
    end
    tripIds = ids
    tripMemo = {sig = statusSig, pin = h.at, t = t, rows = rows, phase = phase}
    return rows
end
-- The first trip row he can do (the To do leads it, JOURNEY-08h), for the HUD and the quest item
function L.tripFirst()
    for _, r in ipairs(L.tripRows()) do if not r.wait then return r end end
    return nil
end
-- DUNGEON-08a, 08b (12-17: "it needs to just STAY in dungeon mode when i'm IN the dungeon and not show my other quests
-- from leveling"): the dungeon the list belongs to: the one he is in (picked or not: its run's rows, QUEST-10e), else the
-- one he picked, in every part of its trip (its quests, the run, dead after it, its turn-ins); nil: the journey's
function L.insideName()
    local here = FS.ask('Dungeons', 'here')
    return type(here) == 'table' and here[1] or nil
end
function L.dungeonHolds()
    local inside = L.insideName()
    if inside then return inside, 'in' end
    local h = FS.ask('Director', 'pin')
    if type(h) == 'table' and h.kind == 'dungeon' then
        local d = tostring(h.dungeon or h.words or '')
        return d, L.tripPhase(h, d)
    end
    return nil
end
-- DUNGEON-08a: inside, the run's first row for the HUD (no place: the game gives none inside, Q-MAP-01)
function L.runHud()
    local r = (FS.ask('Dungeons', 'runList') or {})[1]
    if not r then return nil end
    local line1, line2 = tostring(r.words), nil
    local a, b = line1:match('^(.-) \194\183 (.+)$')
    if a then line1, line2 = a, b end
    return {kind = 'obj', q = r.q, line1 = line1, line2 = line2}
end
L:answer('tripWants', function(id) return tripIds[tonumber(id) or -1] == true end)
L:answer('runHud', function() return L.runHud() end)                                      -- DUNGEON-08a
L:answer('dungeonHolds', function() return L.dungeonHolds() end)                          -- DUNGEON-08a
-- JOURNEY-30a (12-10, Brightwell at 22 put Blackrock Bounty off to 25 as too hard: the To do moved on, to a level-10
-- turn-in in Darnassus, while the HUD, his pin and the beacon still led the Blackrock Champions: "i made it to be level 25
-- but my hud still says to go to the blackrock champions"): his picks on the plan (Director's) hold its steps here too, so
-- the HUD, the pin, the quest item and the steps the To do lists follow them: a dropped quest's steps are left out
-- (JOURNEY-15), and a quest put off as too hard, till his level reaches the one he picked (JOURNEY-30), or an objective
-- put in the background (JOURNEY-15) is greyed in place and passed, the plan's next steps coming in after it. Returns the
-- greyed row's words, or (nil, true) for a dropped quest.
local editsMemo, editsLevel
local function editsNow()
    statusFresh()
    if editsMemo == nil or editsMemo.sig ~= statusSig then
        local e = FS.ask('Director', 'planEdits')
        editsMemo = {sig = statusSig, e = type(e) == 'table' and e.mode == 'Leveling' and e or nil}
        editsLevel = tonumber((FS.ask('Characters', 'me') or {}).level) or 0
    end
    return editsMemo.e
end
local function editOf(t, q) return type(t) == 'table' and (t[q] or t[tostring(q)]) or nil end
function L.putOff(s)
    local q = tonumber(s.q)
    if not q then return nil end
    local e = editsNow()
    if not e then return nil end
    if editOf(e.dropped, q) then return nil, true end
    local n = tonumber(editOf(e.tooHard, q))
    if n and editsLevel < n then return 'Too hard for now: back in your plan at level ' .. n end
    if s.kind == 'obj' and editOf(e.background, q) then return 'In the background: do it as you pass by; the plan moves on' end
    return nil
end
-- JOURNEY-30c: a quest out of the plan by his own pick: dropped (JOURNEY-15), or put off as too hard while he is under
-- the level he picked (JOURNEY-30). An objective in the background is still done as he passes by: not out.
function L.setAside(q)
    q = tonumber(q)
    local e = q and editsNow()
    if not e then return false end
    if editOf(e.dropped, q) then return true end
    local n = tonumber(editOf(e.tooHard, q))
    return n ~= nil and editsLevel < n
end
-- QUEST-06t2 (12-15, Grimsby walking out of the Wetlands he had just skipped, "Use Goaz Stone" on the Quick button at
-- Dun Modr for Gleaning Our Future, a level-32 quest of elites the new plan left out: "still getting this stone thing on
-- the 2nd todo"): a quest of his log his plan leaves out by his own pick keeps no item on the Quick button: set aside
-- (JOURNEY-30c), or every place of its objectives in a zone he skipped (JOURNEY-33a) while the plan has no objective of
-- it. Leveling's and Party's plans only.
function L.itemAside(q)
    q = tonumber(q)
    if not q then return false end
    local mode = FS.ask('Director', 'mode')
    if mode ~= 'Leveling' and mode ~= 'Party' then return false end
    if L.setAside(q) then return true end
    local skips = L.skips()
    if not next(skips) then return false end
    for _, s in ipairs(load() or {}) do
        if s.kind == 'obj' and tonumber(s.q) == q then return false end                 -- the plan still does it
    end
    local any = false
    for _, o in ipairs(FS.ask('Quest data', 'objectives', q) or {}) do
        for _, p in ipairs(o.spots or {}) do
            any = true
            if not skips[tonumber(p.map)] then return false end
        end
    end
    return any
end
-- QUEST-28d (12-09, Brightwell at Alba Fairmoon in Sentinel Hill, the To do's "Pick up [15] Moonbrook Espionage · Alba
-- Fairmoon" while she offered only The State of the Mines: "quest not here"; The State of the Mines, its kills paying him
-- nothing at 18, out of the plan by QUEST-28c and out of his log): a pickup of the plan whose quest needs an earlier one
-- first (the quest data's p1, any one of them; pg, every one) that is neither done nor a quest the plan still does (a
-- step of it not done, its own pickup not shut this way) is left out with its later steps: the game offers it only once
-- that earlier quest is turned in, which QUEST-28c (in his log or not), a cross-off (JOURNEY-02) or his let-go
-- (QUEST-28a) took out of the plan. A quest he holds or finished is never shut. Worked out once while nothing that moves the steps is said (OTHER-11w's
-- signal, a press apart: a press that moves them says so), L.NEXT_KEEP seconds at most.
-- JOURNEY-30c (12-15, Grimsby at 28 in the Wetlands put Death to the Dragonmaw off to 30: the To do led him 1387 yd to
-- Howin Kindfeather to "Pick up [34] Stopping the Cycle", which the game gives only after Death to the Dragonmaw is
-- turned in: "somethiung went wrong with this quest line"; the game's own line, on a share of it: "You must complete all
-- of the prerequisite quests first"): an earlier quest he set aside (L.setAside: put off as too hard, or dropped) is no
-- quest the plan still does: the pickup that needs it is left out with its later steps, and back with it.
local needsOf = {}             -- the quest data's earlier quests of a quest, read once (it never changes): {p1, pg} or false
local shutStamp, shutSig, shutAt, shutAhead, shutCtx, shutMemo
local function needOf(q)
    local need = needsOf[q]
    if need == nil then
        local d = FS.ask('Quest data', 'quest', q)
        local p1, pg = d and d.p1 or {}, d and d.pg or {}
        need = (#p1 > 0 or #pg > 0) and {p1 = p1, pg = pg} or false
        needsOf[q] = need
    end
    return need
end
local function shut(q)
    local v = shutMemo[q]
    if v ~= nil then return v end
    local c = shutCtx
    if c.log[q] or c.done[q] then shutMemo[q] = false; return false end
    local need = needOf(q)
    if not need then shutMemo[q] = false; return false end
    shutMemo[q] = false                                                 -- a loop in the quest data shuts nothing
    local function open(p)
        p = tonumber(p)
        return not p or c.done[p] or (shutAhead[p] and not shut(p)) or false
    end
    v = false
    if #need.p1 > 0 then
        v = true
        for _, p in ipairs(need.p1) do if open(p) then v = false; break end end
    end
    if not v then for _, p in ipairs(need.pg) do if not open(p) then v = true; break end end end
    shutMemo[q] = v
    return v
end
function L.chainShut(q)
    q = tonumber(q)
    if not q or not needOf(q) then return false end
    local t, sig = FS.game.now(), FS.busSig(STATUS_SAID)
    if shutStamp ~= stamp or shutSig ~= sig or not shutAt or t - shutAt >= L.NEXT_KEEP then
        shutStamp, shutSig, shutAt = stamp, sig, t
        shutAhead, shutMemo, shutCtx = {}, {}, L.passCtx()
        for _, s in ipairs(load() or {}) do
            local sq = tonumber(s.q)
            if sq and s.kind ~= 'travel' and not doneOf(s, shutCtx) and not L.setAside(sq) then   -- JOURNEY-30c
                shutAhead[sq] = true
            end
        end
    end
    return shut(q)
end
local function waiting(s, words)
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    c.wait = words
    return c
end

-- The steps not done, in order, at most n.
-- QUEST-32a (11-30: "sitting here next to 3 finished quests, literally standing next to a turn in, and the route has me
-- walking 1200 yards again": the plan put The Ties That Bind's turn-in at Elegael Thornpaw after a trip south, and he
-- finished it early): a turn-in of the plan whose quest is finished, its NPC within L.LOOSE_NEAR yards, comes first,
-- wherever the plan put it.
local function finished(q, c)
    local e
    if c then e = q and c.log[q] else e = q and FS.ask('Quests', 'quest', q) end
    if not e then return false end
    if e.complete then return true end
    if #(e.objs or {}) == 0 then return false end
    for _, o in ipairs(e.objs) do if not o.done then return false end end
    return true
end
-- JOURNEY-30b (12-01, Farstride at Lakeshire: "i'm surrounded by quests and you aren't having me pick them up. instead just
-- f***ing flyiong to stormwind"; JOURNEY-30's "his zone's quests are picked up when he stands by their giver ... also the
-- ones the plan does later"): a pickup of the plan on his map whose giver stands within L.PICK_BESIDE yards (JOURNEY-24's
-- clump), offered to him now (QUEST-07e) and not held (QUEST-21, 21d, 22c, a full log), comes first too, wherever the plan
-- put it.
L.PICK_BESIDE = 100
-- JOURNEY-37a (12-09, Brightwell at Jern Hornhelm in Thelsamar, Ironband's Excavation's window open, the To do's "Pick up
-- Excavation Progress Report · Prospector Ironband" 871 yd east: "you're telling me to pick something up but nothing auto
-- accepts this quest"): a breadcrumb the plan does not carry (the quest data's bf; a class quest's apart, QUEST-29) whose
-- giver stands within L.PICK_BESIDE yards of him and is a stop of the plan on his map not done yet, and whose turn-in NPC
-- is another stop of that same visit not done yet, offered to him now (QUEST-07e) and not held (QUEST-21, 21d, 22c, a
-- full log), is a pickup beside him as JOURNEY-30b's: first, auto accept takes it (QUEST-06t), and its turn-in leads at
-- the stop the plan makes at its NPC (QUEST-32's). JOURNEY-37's "free XP with no extra walking": he stands at one end,
-- the path stops at the other.
local crumbSteps = {}
local function crumbStep(q, d, g, to, n)
    local s = crumbSteps[q]
    if not (s and s.npc == g.id and s.toNpc == to.id and s.n == n) then
        -- n: the plan's step at its giver (the zone and levels it is in, JOURNEY-35); its row's key is its own
        s = {kind = 'pick', q = q, title = d.n, who = g.name, npc = g.id, map = g.map, x = g.x, y = g.y,
             n = n, crumb = true, toNpc = to.id, toWho = to.name, zone = (steps and steps[n] or {}).zone}
        crumbSteps[q] = s
    end
    return s
end
L.crumbSteps = crumbSteps
local function freeCrumbs(out, c, stops, beside, carried)
    for npc, n in pairs(beside) do
        local g = FS.ask('Quest data', 'npc', npc)
        for _, id in ipairs(g and g.map and g.x and g.starts or {}) do
            local q = tonumber(id)
            local d = q and not carried[q] and not c.log[q] and not c.done[q] and not c.crossed[q]
                and FS.ask('Quest data', 'quest', q)
            local bf = d and tonumber(d.bf)
            if bf and (tonumber(d.c) or 0) == 0 and not c.log[bf] and not c.done[bf] and not L.isPvp(q) then
                local to
                for _, e in ipairs(d.fn or FS.ask('Quest data', 'endersOf', q) or {}) do
                    e = tonumber(e)
                    if e and e ~= npc and stops[e] then
                        for v in pairs(stops[e]) do if stops[npc][v] then to = e end end
                    end
                    if to then break end
                end
                local tn = to and FS.ask('Quest data', 'npc', to)
                if tn and FS.ask('Quests', 'offeredNow', q) == true then
                    local s = crumbStep(q, d, g, tn, n)
                    if not holdOf(s) then out[#out + 1] = s end
                end
            end
        end
    end
end
-- JOURNEY-20f (12-13, Grimsby at 21 in Redridge, his Shadowhide Pendants done in the east: led 960 yd back to Lakeshire
-- to turn in Solomon's Law, then straight back east to Lieutenant Fangore beside where he had been: "you had me run all
-- the way to turn in, now i have to run all the way back to where i just was to complete fangore's paw"; the plan, made
-- at 17, put the east's level-20 work after the town's level-19 turn-ins): when the step the To do leads to next is more
-- than L.AHEAD_YARDS away (or on another map), a later objective of the plan, of a quest in his log, on his map within
-- L.AHEAD_YARDS, whose level in the plan he has reached, comes first: the nearest.
L.AHEAD_YARDS = 400
-- JOURNEY-20i (12-16, Brightwell at 25 among the Defias Night Blades of a farm in western Duskwood, 6 of Silvia's Sword's
-- 7 slain, led 735 yd north to Abercrombie for Juice Delivery; the plan's place for the Night Blades was the camp 520 yd
-- east): an objective is as near as the nearest spawn of its mobs on his map (the quest data's spots he can fight,
-- QUEST-20c), the plan's own place among them. Each spawn's world place is worked out once a list.
local nearMemo = setmetatable({}, {__mode = 'k'})
local function nearestYards(s, hc, hx, hy)
    local best = FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y})
    if not hx or not L.sweepSpots then return best end
    local list = L.sweepSpots(s) or {}
    local pts = nearMemo[list]
    if not pts then
        pts = {}
        for i, p in ipairs(list) do
            local pc, wx, wy = FS.game.toWorld(p.map, p.x, p.y)
            pts[i] = {pc, wx, wy}
        end
        nearMemo[list] = pts
    end
    for _, p in ipairs(pts) do
        if p[2] and p[1] == hc then
            local dx, dy = p[2] - hx, p[3] - hy
            local d = math.sqrt(dx * dx + dy * dy)
            if not best or d < best then best = d end
        end
    end
    return best
end
function L.aheadHere(c, early)
    local here = c.here or {}
    local lvl = c.level
    if not (here.map and lvl) then return nil end
    local hc, hx, hy
    if here.x and here.y then hc, hx, hy = FS.game.toWorld(here.map, here.x, here.y, true) end
    local skip = {}
    for _, s in ipairs(early or {}) do skip[s] = true end
    local first, best, bestYd = false, nil, nil
    for _, s in ipairs(L.ordered()) do
        if not skip[s] and not doneOf(s, c) then
            if not first then
                if not holdOf(s) then
                    first = true
                    local yd = tonumber(s.map) == here.map and s.x and FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y}) or nil
                    if yd and yd <= L.AHEAD_YARDS then return nil end
                end
            elseif s.kind == 'obj' and tonumber(s.map) == here.map and s.x and (tonumber(s.lvl) or math.huge) <= lvl then
                local q = tonumber(s.q)
                if q and c.log[q] and not finished(q, c) and not holdOf(s) then
                    local yd = nearestYards(s, hc, hx, hy)                                  -- JOURNEY-20i
                    if yd and yd <= L.AHEAD_YARDS and (not bestYd or yd < bestYd) then best, bestYd = s, yd end
                end
            end
        end
    end
    L.aheadStep = best                                                                -- its row's why
    return best
end
function L.readyHere(c)
    c = c or L.passCtx()
    local out, seen = {}, {}
    local here = c.here or {}
    local stops, beside, carried, yd = {}, {}, {}, {}                                             -- JOURNEY-37a
    for _, s in ipairs(load() or {}) do
        local q = tonumber(s.q)
        local npc = tonumber(s.npc)
        if q then carried[q] = true end
        if npc and (s.kind == 'pick' or s.kind == 'turn') and here.map and here.map == s.map and s.x
                and not doneOf(s, c) and not L.chainShut(q) then                            -- JOURNEY-37a, QUEST-28d
            stops[npc] = stops[npc] or {}
            stops[npc][s.visit or 0] = true
            if yd[npc] == nil then yd[npc] = FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y}) or false end
            if yd[npc] and yd[npc] <= L.PICK_BESIDE and not beside[npc] then beside[npc] = s.n end
        end
        if s.kind == 'turn' and s.map and s.x and not classStep(s) and not doneOf(s, c) and finished(q, c) then
            local d = FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y})
            if d and d <= L.LOOSE_NEAR then out[#out + 1] = s end
        elseif s.kind == 'pick' and q and not seen[q] and s.map and s.x and here.map == s.map
                and not doneOf(s, c) then
            seen[q] = true
            local d = FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y})
            if d and d <= L.PICK_BESIDE and not holdOf(s) and FS.ask('Quests', 'offeredNow', q) == true then
                out[#out + 1] = s
            end
        -- JOURNEY-16a (12-08, Thumpwell in Darkshire beside Felicia Maline: "why didn't have you hae me pick up the unkown
        -- flight path in duskwood ?": the plan put its step 29th, by Madame Eva, where it added the least walk, after
        -- four stops in Darkshire): a flight path step of the plan whose flight master stands within ROUTE-16's yards
        -- (Travel's flightYards, 500) comes first too, wherever the plan put it: learned on the way in
        elseif s.kind == 'learn' and s.node and s.map and s.x and here.map == s.map and not doneOf(s, c) then
            local d = FS.ask('Travel', 'yards', {map = s.map, x = s.x, y = s.y})
            local reach = tonumber(FS.setting('Travel', 'flightYards')) or 500
            if d and d <= reach and not holdOf(s) then out[#out + 1] = s end
        end
    end
    if next(beside) then freeCrumbs(out, c, stops, beside, carried) end                         -- JOURNEY-37a
    local ahead = L.aheadHere(c, out)                                                           -- JOURNEY-20f
    if ahead then out[#out + 1] = ahead end
    return out
end

-- JOURNEY-12b (12-01, the plan's level-18 part ended on "Turn in Messenger to Stormwind" in the middle of Lakeshire's
-- quests): a step of a visit in another zone (a turn-in in Stormwind) waits until the visit's own zone has no step left
-- after it, unless one of them needs it first (its own quest's, or a pickup that waits on its turn-in). The order the
-- To do walks, worked out once a plan.
local orderedFor, orderedOut
function L.ordered()
    local list = load() or {}
    if orderedFor == stamp and orderedOut then return orderedOut end
    local out = {}
    local visits = journey and journey.visits or {}
    local i = 1
    while i <= #list do
        local v = list[i].visit
        local run = {}
        while i <= #list and list[i].visit == v do run[#run + 1] = list[i]; i = i + 1 end
        local vmap = visits[v] and tonumber(visits[v].map)
        local keep, moved = {}, {}
        for k = #run, 1, -1 do
            local s = run[k]
            local away = vmap and tonumber(s.map) and tonumber(s.map) ~= vmap and not s.bg
                and (s.kind == 'pick' or s.kind == 'obj' or s.kind == 'turn')
            local later = false
            if away then
                for _, t in ipairs(keep) do
                    if tonumber(t.map) == vmap and not t.bg then later = true end
                    if L.needs(t, s) then away = false; break end
                end
            end
            if away and later then table.insert(moved, 1, s) else table.insert(keep, 1, s) end
        end
        for _, s in ipairs(keep) do out[#out + 1] = s end
        for _, s in ipairs(moved) do out[#out + 1] = s end
    end
    orderedFor, orderedOut = stamp, out
    return out
end
-- Whether step t needs step s before it: its own quest's earlier step, or a pickup waiting on s's turn-in (JOURNEY-28).
function L.needs(t, s)
    local sq, tq = tonumber(s.q), tonumber(t.q)
    if not (sq and tq) then return false end
    if sq == tq then return true end
    if s.kind ~= 'turn' or t.kind ~= 'pick' then return false end
    local d = FS.ask('Quest data', 'quest', tq)
    for _, k in ipairs({'p1', 'pg'}) do
        for _, p in ipairs(d and d[k] or {}) do if tonumber(p) == sq then return true end end
    end
    return false
end
-- OTHER-11i (12-01, the field hitch every ~4 s while moving: Leveling's steps, 13 ms in his game, worked out for the
-- To do's list, Travel, Quests and the HUD each): once a moment for a count, shared (the frame, until anything is said
-- on the bus, as Kit's class quests), and forgotten when the journey changes
-- OTHER-11k (12-01, his Duskwood ride: a 60-100 ms hitch every 25 yd, the steps worked out again for each asker, 22 KB
-- of throwaway each, as any event at all, a cast or a power tick, let the moment's answer go): kept until something that
-- moves the steps is said (his log, his finished quests, a giver's mark, his level, the journey, where he stands each
-- 25 yd, a new zone), for a press, or after L.NEXT_KEEP seconds
L.NEXT_KEEP = 10
L.NEXT_SAID = {'Quests.logChanged', 'Quests.accepted', 'Quests.removed', 'Quests.turnedIn', 'Quests.doneChanged',
               'Quests.objectiveDone', 'Quests.complete', 'Quests.marks', 'Characters.levelUp', 'Travel.changed',
               'Travel.town', 'Travel.flying', 'Leveling.steps', 'Director.mode',
               'Party.friendShort', 'Travel.learned', 'Director.planEdited'}               -- QUEST-40j, JOURNEY-16a, 30a
for _, e in ipairs(L.NEXT_SAID) do if e ~= 'Travel.changed' then STATUS_SAID[#STATUS_SAID + 1] = e end end   -- OTHER-11w
local nextMemo, nextAt, nextStamp, nextSig = {}, nil, nil, nil
local nextBase, nextBaseN = nil, 0
L.forgetNext = function() nextMemo, nextBase, nextBaseN = {}, nil, 0 end
-- The first n of a longer pass, as a pass for n gives them: a greyed pickup counts among the greyed, any other row among
-- the shown (OTHER-11k: one pass serves the To do's three rows, the HUD's one and the quest item's one)
local function firstOf(base, n)
    local out, shown, greyed = {}, 0, 0
    for _, s in ipairs(base) do
        if s.greyed then
            if greyed < n then out[#out + 1] = s; greyed = greyed + 1 end
        else
            out[#out + 1] = s
            shown = shown + 1
            if shown >= n then break end
        end
    end
    return out
end
-- OTHER-11w: where he stands moves the steps only through what is beside him (QUEST-32a's turn-ins and pickups, readyHere)
-- and the map a travel step is done on; a step out there with both the same keeps the steps worked out
local MOVED_SAID = {'Travel.changed'}
local nextMoved, nextReady
local function readyKey()
    local c = L.passCtx()
    local parts = {tostring((c.here or {}).map)}
    for _, s in ipairs(L.readyHere(c)) do parts[#parts + 1] = tostring(s.n) end
    return table.concat(parts, ',')
end
function L.next(n)
    n = n or 1
    local t, sig, moved = FS.game.now(), FS.busSig(STATUS_SAID), FS.busSig(MOVED_SAID)
    local reset = nextStamp ~= stamp or nextSig ~= sig or not nextAt or t - nextAt >= L.NEXT_KEEP or (FS.acting or 0) > 0
    local key
    if not reset and moved ~= nextMoved then
        key = readyKey()
        if key ~= nextReady then reset = true end
    end
    nextMoved = moved
    if reset then
        nextMemo, nextAt, nextStamp, nextSig, nextBase, nextBaseN = {}, t, stamp, sig, nil, 0
        nextReady = key or readyKey()                -- what is beside him as these steps are worked out
    end
    local m = nextMemo[n]
    if m then return m end
    if nextBase and n <= nextBaseN then
        m = firstOf(nextBase, n)
    else
        local k = math.max(n, tonumber(L:setting('showSteps')) or 3)
        local base = L.nextNow(k)
        nextBase, nextBaseN, nextMemo[k] = base, k, base
        m = k == n and base or firstOf(base, n)
    end
    nextMemo[n] = m
    return m
end
function L.nextNow(n)
    local out, shown, greyed, held = {}, 0, 0, {}
    local early = {}
    local c = L.passCtx()
    for _, s in ipairs(L.readyHere(c)) do                                                   -- QUEST-32a
        if shown < n then out[#out + 1] = s; shown = shown + 1 end
        early[s] = true
    end
    if shown >= n then return out end
    for _, s in ipairs(L.ordered()) do                                                     -- JOURNEY-12b
        if not early[s] and not doneOf(s, c) then
            local q = tonumber(s.q)
            local h = holdOf(s)
            if s.kind == 'pick' and h and q then held[q] = true end
            if h == 'pass' or (s.kind ~= 'pick' and q and held[q] and not c.log[q]) then
                -- left out while it stands
            elseif h and (s.kind == 'pick' or L.putOff(s)) then                             -- JOURNEY-30a: passed too
                if greyed < n then
                    local w = waiting(s, h)
                    w.greyed = true                                                       -- OTHER-11k: firstOf's
                    out[#out + 1] = w
                    greyed = greyed + 1
                end
            else
                out[#out + 1] = h and waiting(s, h) or s
                shown = shown + 1
                if shown >= n then break end
            end
        end
    end
    return out
end

local function norm(x)
    x = tostring(x or ''):lower():gsub('%s+slain$', ''):gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (x:gsub('^%s+', ''):gsub('%s+$', ''))
end
local function progressOf(s)                                                  -- QUEST-06u: its own objective
    if tostring(s.what or '') == '' then return nil end
    local o = FS.ask('Quests', 'objectiveOf', s.q, s.what, s.oi)
    if o and o.have and o.need then return string.format('%d/%d', o.have, o.need) end
    return nil
end
-- JOURNEY-34e, QUEST-40n (12-05: "when questing with willla and we're on the same quest i also need to know how many SHE
-- has left to gather/kill/whatever"): after his count, hers as her copy told it (" \194\183 Lenna 6/10"); alone, nothing
local function hersOf(s)
    local h = FS.ask('Party', 'partnerCount', s)
    return h and (' \194\183 ' .. h) or ''
end
L.hersOf = hersOf

-------------------------------------------------------------------------------------------- QUEST-20b: the sweep
local spotsMemo = {}
-- QUEST-20c (12-04, Thumpwell at 13 at the Gold Coast Quarry: Murloc Gills led to 25.6, 47.0, where Murloc Hunters of 16-17
-- spawn, while Raiders and Coastrunners of 11 to 13 drop the gills on the north coast: "you have me on the coast killing
-- murlocs that are about 4-5 levels above me"): of the mobs that drop an objective's item (or give its kill), the ones
-- more than L.FIT_UP levels over him, by name: {[name] = true}; none when every one fits. The easiest of them always
-- fits (the fight the plan counts, JOURNEY-11).
function L.overHim(o, level)
    local ids = o and o.ids or {}
    if not level or (o.kind ~= 'item' and o.kind ~= 'monster') or #ids < 2 then return nil end
    local hi = {}
    for _, id in ipairs(ids) do
        local m = FS.ask('Quest data', 'mob', id)
        local l = m and tonumber(m.l2 or m.l1)
        if l and m.n then hi[m.n] = math.max(hi[m.n] or 0, l) end
    end
    local low
    for _, l in pairs(hi) do if not low or l < low then low = l end end
    if not low then return nil end
    local cap = math.max(level + L.FIT_UP, low)
    local out, any = {}, false
    for n, l in pairs(hi) do if l > cap then out[n], any = true, true end end
    return any and out or nil
end
-- An objective's spawn spots on the step's map, the most spawns first (the quest data's); QUEST-20c: only the mobs he
-- can fight (all of them when none of those spawns on that map).
-- QUEST-20f: `wide`, the mobs whose lowest level is at most L.WIDE_UP over him (what "Try the next area" goes on to).
local sweepSpots
function L.sweepSpots(s, wide) return sweepSpots(s, wide) end                        -- JOURNEY-20i, above
local function overWide(o, level)
    if not level then return nil end
    local out, any = {}, false
    for _, id in ipairs(o and o.ids or {}) do
        local m = FS.ask('Quest data', 'mob', id)
        local l = m and tonumber(m.l1 or m.l2)
        if l and m.n and l > level + L.WIDE_UP then out[m.n], any = true, true end
    end
    return any and out or nil
end
sweepSpots = function(s, wide)
    local key = tostring(s.q) .. ':' .. tostring(s.what) .. ':' .. tostring(s.map)
    local level = tonumber((FS.ask('Characters', 'me') or {}).level)
    local mkey = key .. ':' .. tostring(level) .. (wide and ':wide' or '')
    local v = spotsMemo[mkey]
    if v then return v, key end
    v = {}
    local want = norm(s.what)
    local list = FS.ask('Quest data', 'objectives', s.q) or {}
    if s.startItem then                                                       -- QUEST-36: the item that starts it
        local si = FS.ask('Quest data', 'startItem', s.q)
        list = si and {si} or {}
    end
    for _, o in ipairs(list) do
        if o.name == s.what or (want ~= '' and norm(o.name) == want) then
            local over = (wide and overWide or L.overHim)(o, level)           -- QUEST-20c; 20f: wide
            for pass = 1, 2 do
                for _, p in ipairs(o.spots or {}) do
                    if p.map == s.map and #v < L.SWEEP_SPOTS and (pass == 2 or not (over and p.name and over[p.name])) then
                        v[#v + 1] = {map = p.map, x = p.x, y = p.y, name = p.name, n = p.n}
                    end
                end
                if #v > 0 or not over then break end
            end
            break
        end
    end
    spotsMemo[mkey] = v
    return v, key
end
local function spotKey(p) return string.format('%.1f:%.1f', p.x or 0, p.y or 0) end
-- QUEST-20d (12-07, Party in Loch Modan at 31, 38, among the Forest Lurkers of its western hills: "don't you have access to the atual quest mobs location ? i'm in the biggest zone of the quest blue area and you keep telling me to go to an area where there are little to no spiders for quest Thelsamar Blood Sausages"):
-- the objective's spots on his map make areas, spots within L.AREA_LINK yd of one another one area. QUEST-20e: its
-- weight is its busiest spot's, the spawns within L.AREA_LINK yd of one spot of it (the app's DENSE_YD; was: all its
-- spawns, so a chain of lone wanderers across half a zone outweighed the camp). Worked out once a list (the world yards
-- of each spot kept with it).
local areasMemo = setmetatable({}, {__mode = 'k'})
local function areasOf(list)
    local v = areasMemo[list]
    if v then return v end
    local pts = {}
    for i, p in ipairs(list) do
        local c, wx, wy = FS.game.toWorld(p.map, p.x, p.y)
        pts[i] = {c = c, x = wx, y = wy}
    end
    local root = {}
    for i = 1, #list do root[i] = i end
    local function find(i)
        while root[i] ~= i do root[i] = root[root[i]]; i = root[i] end
        return i
    end
    local link2 = L.AREA_LINK * L.AREA_LINK
    for i = 1, #list do
        local a = pts[i]
        if a.x then
            for j = i + 1, #list do
                local b = pts[j]
                if b.x and a.c == b.c then
                    local dx, dy = a.x - b.x, a.y - b.y
                    if dx * dx + dy * dy <= link2 then root[find(i)] = find(j) end
                end
            end
        end
    end
    v = {areas = {}, pts = pts}
    local byRoot = {}
    for i, p in ipairs(list) do
        local r = find(i)
        local ar = byRoot[r]
        if not ar then
            ar = {spots = {}, n = 0}
            byRoot[r] = ar
            v.areas[#v.areas + 1] = ar
        end
        ar.spots[#ar.spots + 1] = i
    end
    for _, ar in ipairs(v.areas) do                                                  -- QUEST-20e: its busiest spot's
        for _, i in ipairs(ar.spots) do
            local a, w = pts[i], 0
            for _, j in ipairs(ar.spots) do
                local b = pts[j]
                local dx, dy = a.x and b.x and a.x - b.x, a.x and b.x and a.y - b.y
                if i == j or (dx and dx * dx + dy * dy <= link2) then w = w + (tonumber(list[j].n) or 1) end
            end
            if w > ar.n then ar.n = w end
        end
    end
    areasMemo[list] = v
    return v
end
-- QUEST-20e (12-14, Wetlands at Raptor Ridge, Digging Through the Ooze: Sida's Bag led to a lone Monstrous Ooze 168 yd
-- off while the game's own area for the quest is Ironbeard's Tomb, 1,000 yd west: "Sida's Bag is no where near where you
-- are having me go, look at the map. why is this"): where the game itself marks a quest of his log (its pin,
-- Game.questPlace), in world yards {c, x, y}; read at most once in L.PIN_KEEP s a quest; nil when the game marks none.
local pinMemo = {}
function L.gamePin(q)
    local id = tonumber(q)
    if not id then return nil end
    local t = FS.game.now()
    local m = pinMemo[id]
    if not (m and t - m.at < L.PIN_KEEP) then
        local p = FS.game.questPlace(id)
        local c, wx, wy
        if p and p.from == 'pin' and p.map and p.x and p.y then c, wx, wy = FS.game.toWorld(p.map, p.x, p.y) end
        m = {at = t, pin = wx and {c = c, x = wx, y = wy} or false}
        pinMemo[id] = m
    end
    return m.pin or nil
end
local function byPin(pin, c, x, y)
    if not (pin and x and c == pin.c) then return false end
    local dx, dy = x - pin.x, y - pin.y
    return dx * dx + dy * dy <= L.PIN_YD * L.PIN_YD
end
-- QUEST-20b: of the objective's spots on his map, the nearest he has not reached yet. QUEST-20d: only in the area that pays
-- most for the walk (its spawns, an area L.AREA_WALK yd off counting half), so the one he stands in keeps him unless a far
-- richer one is near; once every spot of it is reached they count again: the sweep never leaves it for a thin spot.
-- QUEST-20e: when the game marks the quest on that map, only the areas with a spot within L.PIN_YD yd of its marker.
-- QUEST-20f (12-18, Brightwell in Stranglethorn for Singing Crystal Shards: "you have me going to a very small area out of
-- many to kill the basilisks. there aren't many here. i need a way to say like, "Try next mob area""): an area he moved
-- on from (the row's right-click, "Try the next area") is passed over for L.AREA_TRIED s, the game's marker too once
-- every area by it is passed; all passed, they count again. The 4th answer: the area's key, the 5th: its spots' count.
local function areaKeyOf(list, ar) return spotKey(list[ar.spots[1]]) end
function L.triedAreas(key)
    local all = mine().triedAreas
    local t = key and type(all) == 'table' and all[key]
    if type(t) ~= 'table' then return {} end
    local now, out = FS.game.time(), {}
    for k, at in pairs(t) do
        if tonumber(at) and now - at < L.AREA_TRIED then out[k] = true else t[k] = nil end
    end
    if not next(t) then all[key] = nil end
    return out
end
function L.spotOf(s)
    local own = {map = s.map, x = s.x, y = s.y}
    local list, key = sweepSpots(s)
    if #list == 0 then return own, nil, nil end
    local here = FS.ask('Travel', 'here') or {}
    if not here.wx then return own, nil, nil end
    local seen = visited[key] or {}
    visited[key] = seen
    local pin = L.gamePin(s.q)                                                         -- QUEST-20e: the game's own area
    local tried = L.triedAreas(key)                                                    -- QUEST-20f
    local function view(lst)                     -- a list's areas, each spot's yards from him, and the area to lead to
        local A = areasOf(lst)
        local dist, marked = {}, nil
        for i, q in ipairs(A.pts) do
            if q.x and q.c == here.continent then
                local dx, dy = q.x - here.wx, q.y - here.wy
                dist[i] = math.sqrt(dx * dx + dy * dy)
            end
        end
        if pin then
            for _, ar in ipairs(A.areas) do
                for _, i in ipairs(ar.spots) do
                    local q = A.pts[i]
                    if byPin(pin, q.c, q.x, q.y) then marked = marked or {}; marked[ar] = true; break end
                end
            end
        end
        local function choose(skipTried, byMarker, camps)
            local area, best, count = nil, nil, 0
            for _, ar in ipairs(A.areas) do
                local d
                for _, i in ipairs(ar.spots) do if dist[i] and (not d or dist[i] < d) then d = dist[i] end end
                if d then count = count + 1 end
                if d and (not byMarker or not marked or marked[ar]) and not (skipTried and tried[areaKeyOf(lst, ar)])
                        and not (camps and ar.n < L.CAMP_MIN) then
                    -- QUEST-20g: the biggest first, however far (was QUEST-20d's: an area L.AREA_WALK yd off counted
                    -- half); the game's own marker only breaks a tie (was QUEST-20e's: only the areas by it)
                    local score = ar.n + ((marked and marked[ar]) and 0.5 or 0) - d / 1e7
                    if not best or score > best then area, best = ar, score end
                end
            end
            return area, count
        end
        return dist, choose
    end
    local dist, choose = view(list)
    -- QUEST-20f1 (12-18: "next area isn't like a few yards away ... next area means like next blue zone"): once he has
    -- moved on from one, only camps lead (L.CAMP_MIN spawns together), never a lone spawn by the way
    local pressed = next(tried) ~= nil
    local area, count = choose(true, false, pressed)                                 -- QUEST-20g: every area weighed
    if not area and pressed then                           -- QUEST-20f: every fitting camp passed: the next mobs up
        local wide = sweepSpots(s, true)
        if #wide > #list then
            local dist2, choose2 = view(wide)
            local a2, c2 = choose2(true, false, true)
            if a2 then list, dist, area, count = wide, dist2, a2, c2 end
        end
    end
    if not area then area = choose(false, false) end                                 -- every one passed: again
    if not area then return own, nil, nil end       -- not on its map yet: the step's own spot leads there
    local open = false
    for _, i in ipairs(area.spots) do if not seen[spotKey(list[i])] then open = true; break end end
    if not open then for _, i in ipairs(area.spots) do seen[spotKey(list[i])] = nil end end
    local pick, pd
    for _, i in ipairs(area.spots) do
        if not seen[spotKey(list[i])] and dist[i] and (not pd or dist[i] < pd) then pick, pd = list[i], dist[i] end
    end
    if not pick then return own, nil, nil end
    return pick, key, spotKey(pick), areaKeyOf(list, area), count, area, list
end
-- QUEST-20f: the objective a row of his (Leveling's or Party's) leads to, as a step the sweep reads; nil for any other
local function objOfRow(row)
    if type(row) ~= 'table' or (row.owner ~= 'Leveling' and row.owner ~= 'Party') then return nil end
    local q = FS.ask(row.owner, 'questOf', row.key)
    if type(q) ~= 'table' or q.kind ~= 'obj' or not (tonumber(q.quest) and q.what and q.map) then return nil end
    return {q = tonumber(q.quest), what = q.what, map = q.map, x = q.x, y = q.y, kind = 'obj', title = q.title}
end
function L.rowMenu(row)
    local s = objOfRow(row)
    if not s then return nil end
    local _, key, _, ak = L.spotOf(s)
    local camps = 0                                                                   -- QUEST-20f1: the next mobs up too
    for _, ar in ipairs(areasOf(sweepSpots(s, true)).areas) do if ar.n >= L.CAMP_MIN then camps = camps + 1 end end
    if not (key and ak and camps >= 2) then return nil end                          -- one camp only: nothing to try
    return {title = {tostring(s.title or s.what), tostring(s.what)},
            items = {{words = 'Try the next area', id = 'nextArea'}}}
end
L:answer('rowMenu', function(row) return L.rowMenu(row) end)
-- The names of the mobs in an area with their levels, the most spawns first ("Crystal Spine Basilisk 34-35")
local function areaMobs(s, list, area)
    local lv = {}
    for _, o in ipairs(FS.ask('Quest data', 'objectives', s.q) or {}) do
        if o.name == s.what then
            for _, id in ipairs(o.ids or {}) do
                local m = FS.ask('Quest data', 'mob', id)
                if m and m.n and m.l1 then
                    lv[m.n] = (m.l2 and m.l2 ~= m.l1) and (m.l1 .. '-' .. m.l2) or tostring(m.l1)
                end
            end
        end
    end
    local n, order = {}, {}
    for _, i in ipairs(area.spots) do
        local p = list[i]
        if p.name then
            if not n[p.name] then order[#order + 1] = p.name end
            n[p.name] = (n[p.name] or 0) + (tonumber(p.n) or 1)
        end
    end
    table.sort(order, function(a, b) return n[a] > n[b] end)
    for i, name in ipairs(order) do order[i] = lv[name] and (name .. ' ' .. lv[name]) or name end
    return table.concat(order, ', ', 1, math.min(#order, 2))
end
function L.nextArea(row)
    local s = objOfRow(row)
    if not s then return false end
    local _, key, _, ak = L.spotOf(s)
    if not (key and ak) then return false end
    local all = mine()
    all.triedAreas = type(all.triedAreas) == 'table' and all.triedAreas or {}
    all.triedAreas[key] = type(all.triedAreas[key]) == 'table' and all.triedAreas[key] or {}
    all.triedAreas[key][ak] = FS.game.time()
    local p, _, _, ak2 = L.spotOf(s)
    local again = ak2 == ak or L.triedAreas(key)[ak2]
    if again then                                                        -- every area passed: they count again
        all.triedAreas[key] = nil
        p, _, _, ak2 = L.spotOf(s)
    end
    aim, partyAim = nil, nil
    L:announce('steps', 'aim')
    local _, _, _, _, _, area, list = L.spotOf(s)
    local d = FS.ask('Travel', 'yards', {map = p.map, x = p.x, y = p.y})
    local mobs = area and areaMobs(s, list, area) or ''
    local where = (mobs ~= '' and (', ' .. mobs) or '') .. (d and string.format(', %d yd away', math.floor(d + 0.5)) or '')
    if again then
        FS.game.say(string.format('%s: every area tried, back to the first%s (QUEST-20f).', tostring(s.what), where))
    else
        FS.game.say(string.format('%s: next area%s. The one you left is passed over for %d minutes; right-click the '
            .. 'row again for another (QUEST-20f).', tostring(s.what), where, L.AREA_TRIED / 60))
    end
    return true
end
L:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by == 'Leveling' and choice == 'nextArea' then L.nextArea({owner = owner, key = key}) end
end)
-- QUEST-20d: Party's leading objective sweeps the same way (was: the plan's one spot, Thelsamar Blood Sausages' Spider
-- Ichor at a square of two Forest Lurkers 293 yd off); nil clears it
function L.sweepPlace(s)
    if not s then partyAim = nil; return nil end
    local p, key, sk = L.spotOf(s)
    local place = {map = p.map, x = p.x, y = p.y, name = p.name or s.what}
    partyAim = key and {key = key, spot = sk, place = place, n = s.n} or nil
    return place
end
L:answer('sweepPlace', L.sweepPlace)
L:answer('objectivePlace', function(id, o) return L.objectivePlace(id, o) end)   -- QUEST-30c: Party's too

------------------------------------------------------------------------------------------------------ the rows
-- JOURNEY-13a (11-29: "i hearthed back to ironforge and the companion is stuck on taking a boat to the wetlands, it still
-- thinks i'm in like rutherin village or something instead of iron forge where all i have to do is fly to the
-- wetlands"): a travel leg is the way from where the plan expected him. Once its destination is nearer than the leg's
-- start (a hearth, a teleport; a start on another continent has no time from here), it is "Travel to <zone>" and leads
-- to the plan's first step there: the trip finds the way from where he is.
-- JOURNEY-13b (12-01, his "Fly to Lakeshire, Redridge · Dungar Longdrink": "i don't even [have] a flight path
-- lakeshire"; the plan had flown him in on the path it learns there): a flight leg to a flight path he has not learned
-- (his flight map read) is "Travel to <zone>" the same way, from where he is.
function L.flightUnknown(s)
    return s.kind == 'travel' and s.how == 'flight' and s.dest ~= nil and FS.ask('Travel', 'mapRead') == true
        and FS.ask('Travel', 'knows', s.dest) == false
end
-- JOURNEY-13c (12-02, Darkshire: "my hearth is in iron forge why is it having me fly there", the leg to the Wetlands a
-- flight to Ironforge): at the leg's start, his Hearthstone ready and bound nearer the plan's first step there than he is
-- (Trips' hearthHelps), the leg is "Travel to <zone>" the same way: the trip works out the way from here and its
-- Hearthstone step takes the To do ("Use your Hearthstone", ROUTE-05a). Party's legs go the same way (one list or the
-- other).
-- JOURNEY-13e (12-13, Party: "Fly to Thelsamar, Loch Modan, on to Wetlands · Dungar Longdrink" while he stood in
-- Ironforge, his Hearthstone back to Stormwind the way to it: "LIKE TELLing me to go to loch modan, then wetlands is
-- outrageous. its completely out of the way"; "take us TO the questing location without the stops ... just get us to
-- the destination"): a flight leg lands at a flight point of its own zone he knows (the one nearest the plan's first
-- step there) when the plan's lands outside it; and off the leg's start map it is flown from the flight master on the
-- map he stands on that flies there ("Fly to Menethil Harbor, Wetlands · Gryth Thurden"), never back to the plan's
-- start. The leg as he flies it now, a copy; nil when the plan's stands.
local function firstThere(s, list)
    local from = (list[s.n] == s or (list[s.n] and list[s.n].n == s.n)) and s.n or 0
    for i = from + 1, #list do
        local t = list[i]
        if t and t.kind ~= 'travel' and t.map == s.toMap and t.x then return {map = t.map, x = t.x, y = t.y} end
    end
end
function L.legHere(s, list)
    if not (s and s.kind == 'travel' and s.how == 'flight' and s.dest and s.toMap) or s.fromHere ~= nil then return nil end
    local here = FS.ask('Travel', 'here') or {}
    if not here.map or here.map == s.toMap then return nil end
    local land = s.dest
    local own = FS.ask('Travel', 'zoneFlights', s.toMap, firstThere(s, list or {})) or {}
    local inZone = false
    for _, z in ipairs(own) do if z.node == s.dest then inZone = true end end
    if not inZone and own[1] then land = own[1].node end
    local fm = here.map ~= s.map and FS.ask('Travel', 'flightMasterTo', land) or nil
    if not fm then
        if land == s.dest or not FS.ask('Travel', 'flies', s.node, land) then return nil end
    end
    local t = {}
    for k, v in pairs(s) do t[k] = v end
    t.dest, t.fromHere = land, fm and true or false
    if fm then t.map, t.x, t.y, t.who, t.npc, t.node = fm.map, fm.x, fm.y, fm.name, fm.npc, fm.node end
    return t
end
L:answer('legHere', function(s, list) return L.legHere(s, list) end)
function L.rerouteIn(s, list)
    if s.kind ~= 'travel' or s.how == 'teleport' or not (s.map and s.x and s.toMap) then return nil end
    list = list or {}
    s = L.legHere(s, list) or s                                                             -- JOURNEY-13e
    local dest
    local from = (list[s.n] == s or (list[s.n] and list[s.n].n == s.n)) and s.n or 0
    for i = from + 1, #list do
        local t = list[i]
        if t and t.kind ~= 'travel' and t.map == s.toMap and t.x then
            dest = {map = t.map, x = t.x, y = t.y, name = s.to}
            break
        end
    end
    if not dest then return nil end
    local here = FS.ask('Travel', 'here') or {}
    local unknown = L.flightUnknown(s)
    -- JOURNEY-13c, 13h (12-17, Brightwell in Darnassus, his Hearthstone set in Darkshire: "just told me to take a boat to
    -- duskwood which doesn't exist.. and my hearth is literally in duskwood"; the leg's start the Auberdine dock): his
    -- Hearthstone is weighed wherever he is short of the leg's zone, not only at its start; across the sea, where our
    -- minutes have no time from here, the plan's own time for the leg (its secs) stands for the way
    if not unknown and here.map ~= s.toMap then
        local saves, bindName = FS.ask('Trips', 'hearthHelps', dest, tonumber(s.secs) and s.secs / 60 or nil)
        if saves then return dest, nil, 'hearth', bindName end
    end
    if here.map == s.map and not unknown then return nil end
    local toDest = FS.ask('Travel', 'minutes', dest)
    if unknown then return dest, toDest, 'unknown' end
    local toStart = FS.ask('Travel', 'minutes', {map = s.map, x = s.x, y = s.y})
    if toDest and (not toStart or toDest < toStart) then return dest, toDest end
    return nil
end
function L.rerouted(s) return L.rerouteIn(s, load()) end
L:answer('rerouteIn', function(s, list) return L.rerouteIn(s, list) end)
-- What a rerouted leg's why adds (JOURNEY-13a/b/c).
function L.rerouteWhy(s, reason, bindName)
    if reason == 'hearth' then
        return ' · your Hearthstone' .. (bindName and (' (' .. tostring(bindName) .. ')') or '') .. ' is the quicker start, so '
            .. 'the way is worked out from here to the plan\'s first step there (JOURNEY-13c)'
    end
    if reason == 'unknown' then
        return ' · you have not learned the flight path at ' .. tostring(s.dest) .. ' yet, so the way is worked out from '
            .. 'where you are to the plan\'s first step there (JOURNEY-13b)'
    end
    return ' · the plan\'s way there was from where you were; from here the way is worked out to the plan\'s first step '
        .. 'there (JOURNEY-13a)'
end
L:answer('rerouteWhy', function(s, reason, bindName) return L.rerouteWhy(s, reason, bindName) end)

-- JOURNEY-35 (12-02: "like whats the END goal here. will you have it tell me a short summary of where the actual
-- destination is and where we'll be questing? because i can't see it anywhere on my map or anything"): the journey's
-- where, from the step he is on: its zone ("to Wetlands" on the way there) with the levels planned in it, for the
-- Journey head; and every zone still ahead in order, with levels and minutes, for its tooltip. Party's the same way.
function L.whereIn(list, lead)
    if not (list and lead) then return nil end
    local zones, seen = {}, {}
    for i = lead.n or 1, #list do
        local s = list[i]
        local z = s and ((s.kind == 'travel' and s.to) or s.zone)
        if z and not seen[z] then
            seen[z] = true
            zones[#zones + 1] = {zone = z, lvlIn = s.lvlIn, lvlOut = s.lvlOut, mins = s.vmins}
        end
    end
    local z1 = zones[1]
    if not z1 then return nil end
    local function levels(z)
        if not z.lvlOut then return '' end
        if z.lvlIn and z.lvlIn ~= z.lvlOut then return ' · levels ' .. z.lvlIn .. '-' .. z.lvlOut end
        return ' · level ' .. z.lvlOut
    end
    local lines = {}
    for i, z in ipairs(zones) do
        local m = tonumber(z.mins)
        lines[#lines + 1] = (i == 1 and (lead.kind == 'travel' and 'Next: ' or 'Now: ') or 'Then: ') .. z.zone .. levels(z)
            .. ((m and m > 0) and (' · about ' .. (m >= 90 and (math.floor(m / 60 + 0.5) .. ' h') or (math.floor(m + 0.5) .. ' min'))) or '')
    end
    local head = (lead.kind == 'travel' and 'to ' or '') .. z1.zone .. levels(z1)
    return {head = head, lines = lines}
end
L:answer('whereIn', function(list, lead) return L.whereIn(list, lead) end)
L:answer('where', function()
    -- JOURNEY-08j: his dungeon trip, never the journey; DUNGEON-08a: in every part of it, and in any dungeon he is in
    local d, phase = L.dungeonHolds()
    if d then
        local now = (phase == 'in' and ' · the run (QUEST-10e)') or (phase == 'dead' and ' · back to your body, then its turn-ins')
            or (phase == 'after' and ' · after the run: its turn-ins (JOURNEY-08n)') or ' · its quests first, then its entrance (JOURNEY-08h)'
        return {label = 'DUNGEON', head = d, lines = {'Now: ' .. d .. now}}
    end
    local list = load()
    return list and L.whereIn(list, L.lead()) or nil
end)
-- JOURNEY-35: a flight that lands short of the zone says the zone too ("Fly to Ironforge, Dun Morogh, on to Wetlands")
function L.flightWords(s)
    local dest = tostring(s.dest or s.to)
    local on = (s.dest and s.to and not dest:find(tostring(s.to), 1, true)) and (', on to ' .. tostring(s.to)) or ''
    return 'Fly to ' .. dest .. on .. (s.who and s.who ~= '' and (' · ' .. tostring(s.who)) or '')
end
L:answer('flightWords', function(s) return L.flightWords(s) end)
-- JOURNEY-13h (12-17: "just told me to take a boat to duskwood which doesn't exist"): a boat leg says where the boat lands
-- and the zone on ("Take the boat to Menethil Harbor, on to Duskwood"): the app's boat runs between the Auberdine dock
-- (Darkshore) and Menethil Harbor (Wetlands), the leg starting at one of them
L.BOAT_LANDS = {[1439] = 'Menethil Harbor', [1437] = 'Auberdine'}
L.BOAT_LAND_MAP = {[1439] = 1437, [1437] = 1439}
function L.boatWords(s)
    local land = L.BOAT_LANDS[tonumber(s.map) or -1]
    if not land then return 'Take the boat, on to ' .. tostring(s.to) end
    if L.BOAT_LAND_MAP[tonumber(s.map)] == tonumber(s.toMap) then return 'Take the boat to ' .. land .. ', ' .. tostring(s.to) end
    return 'Take the boat to ' .. land .. ', on to ' .. tostring(s.to)
end
L:answer('boatWords', function(s) return L.boatWords(s) end)
local function travelWords(s)
    if s.how == 'flight' then return L.flightWords(s) end
    if s.how == 'boat' then return L.boatWords(s) end
    if s.how == 'teleport' then return 'Cast ' .. tostring(s.spellName) .. ' · for ' .. tostring(s.to) end
    return 'Travel to ' .. tostring(s.to)
end
-- UI-56e (12-08, Thumpwell at Sentinel Hill on "Travel to Duskwood": "there's no direction or waypoint for me to go to on my
-- hud, it just says "travel to duskwood""): a travel step he is on is the HUD's too (it gave the HUD nothing): its first
-- line the To do's words, its second the trip's leg under way ("Fly to Stormwind · Thor"), its arc that leg's place; with
-- no leg of ours under way, the place the row leads to (the zone's first stop when rerouted, JOURNEY-13a; else the step's
-- own). A spell's teleport has no place: its words only. Party's travel steps the same (`owner` its rows', `list` its).
function L.hudTravel(s, list, owner)
    s = L.legHere(s, list) or s                                                            -- JOURNEY-13e
    local line1, p = travelWords(s), nil
    if s.how ~= 'teleport' then
        local dest = L.rerouteIn(s, list)
        if dest then
            line1, p = 'Travel to ' .. tostring(s.to), dest
        elseif s.map and s.x and s.y then
            p = {map = s.map, x = s.x, y = s.y}
        end
    end
    local way = p and FS.ask('Trips', 'way')
    local leg = type(way) == 'table' and not way.spf and way.id == (tostring(owner or 'Leveling') .. ':step' .. tostring(s.n))
        and type(way.place) == 'table' and way.place.map and way.place.x and way.place.y and way or nil
    if leg then p = leg.place end
    local w2 = leg and leg.words and tostring(leg.words) or nil
    return {kind = 'travel', line1 = line1, line2 = (w2 and w2 ~= line1) and w2 or nil,
            spots = p and {{map = p.map, x = p.x, y = p.y, n = 1}} or nil, map = p and p.map, x = p and p.x, y = p and p.y}
end
L:answer('hudTravel', function(s, list, owner) return L.hudTravel(s, list, owner) end)
-- QUEST-27, UI-67b (12-02: "make it clear what i'm supposed to kill on my way"): in the On your way section, what to do
-- with its count and its quest: "Kill Nightbane Dark Runner 3/12 · [29] Worgen in the Woods", "Loot Fine Crab Chunks 2/6
-- from Reef Crawler · ...", "Use Sealed Crate as you pass · ...".
local function wayLong(s)
    local p = progressOf(s)
    local count = p and (' ' .. p) or ''
    local title = s.q and L.titled(s.q, s.title) or tostring(s.title)
    if s.okind == 'item' then
        local from = (s.mobName and s.mobName ~= '' and s.mobName) or s.nearName                    -- UI-67d
        return 'Loot ' .. tostring(s.what) .. count .. (from and (' from ' .. from) or '') .. ' · ' .. title
    end
    if s.okind == 'object' then return 'Use ' .. tostring(s.what) .. count .. ' as you pass · ' .. title end
    return 'Kill ' .. tostring(s.what) .. count .. ' · ' .. title
end
-- UI-67c (12-05: "i love the design of this but its too much information. just put like the name of what to kill and
-- the number of what me and lenna have killed. don't need to see the quest level or name. so like, 'Stonetusk Boar
-- · Lenna 0/6'"): what to kill (the mob an item drops from, else the thing itself), his count, then hers:
-- "Stonetusk Boar 1/6 · Lenna 0/6"; the long words (what to loot or use, and its quest) are the row's hover.
local function wayWords(s)
    local p = progressOf(s)
    local name = s.nearName                                                                   -- UI-67d
        or ((s.okind == 'item' and s.mobName and s.mobName ~= '') and s.mobName or tostring(s.what))
    return name .. (p and (' ' .. p) or '') .. hersOf(s)                                    -- QUEST-40n: hers
end
L.wayWords, L.wayLong = wayWords, wayLong

-- QUEST-06w (12-03, The Great Outdoors led as "Basic Campfire 0/1", Camping 101: Cooking as "Talk to Gremlock Pilsnor":
-- "for quests like these the todo doesn't tell me anything but the quest does. put what the quest wants somewhere so i
-- actually know what it is i'm supposed to do"): an objective the quest data names other than any of the game's own (its
-- log's "Gain the Boosted Rest buff", "Learn cooking from Gremlock Pilsnor in Kharanos") is said in the game's words:
-- the objectives still open, with a count when it is more than one. Nothing when the data's name is one of the game's.
function L.gameWords(s)
    local e = s.q and FS.ask('Quests', 'quest', s.q)
    local objs = e and e.objs
    if type(objs) ~= 'table' or #objs == 0 then return nil end
    local want = norm(s.what)
    for _, o in ipairs(objs) do if want ~= '' and norm(o.name) == want then return nil end end
    local open = {}
    for _, o in ipairs(objs) do
        if not o.done and not o.optional and o.name and o.name ~= '' then
            open[#open + 1] = tostring(o.name) .. ((o.need and o.need > 1 and o.have) and string.format(' %d/%d', o.have, o.need) or '')
        end
    end
    if #open == 0 then return nil end
    return table.concat(open, ', ')
end
-- QUEST-06w: the quest's own words for what it wants, from his log ("Speak with Gremlock Pilsnor in Kharanos to learn to
-- become a cook."), for the row's tooltip.
function L.goalOf(q)
    local e = q and FS.ask('Quests', 'quest', q)
    return e and e.goal or nil
end

local function wordsOf(s)
    local title = s.q and L.titled(s.q, s.title) or tostring(s.title)                            -- JOURNEY-30
    -- JOURNEY-38a (12-13, Look To The Stars' Bronze Tube): an item a vendor sells is bought from him, the vendor window
    -- buys it (the quest's want, QUEST-11c): "Buy Bronze Tube 0/1 from Herble Baubbletump · Look to the Stars"
    if s.kind == 'obj' and s.okind == 'buy' then
        local p = progressOf(s)
        return 'Buy ' .. tostring(s.what) .. (p and (' ' .. p) or '') .. hersOf(s)
            .. ((s.mobName and s.mobName ~= '') and (' from ' .. s.mobName) or '') .. ' · ' .. title
    end
    local said = s.kind == 'obj' and L.gameWords(s)                                              -- QUEST-06w
    if said then
        if s.okind == 'talk' and s.what and not said:lower():find(tostring(s.what):lower(), 1, true) then
            said = 'Talk to ' .. tostring(s.what) .. ': ' .. said
        end
        return said .. ' · ' .. title
    end
    -- JOURNEY-22: an NPC he talks to for the quest ("recruit the Windshapers": Ayessa Dawnsinger)
    if s.kind == 'obj' and s.okind == 'talk' then return 'Talk to ' .. tostring(s.what) .. ' · ' .. title end
    if s.kind == 'obj' then
        local p = progressOf(s)
        return (s.what and s.what ~= '' and s.what or s.title) .. (p and (' ' .. p) or '') .. hersOf(s) .. ' · ' .. title
    end
    if s.kind == 'learn' then return KIND_WORDS.learn .. ' · ' .. tostring(s.who or s.node) end
    if s.kind == 'travel' then return travelWords(s) end
    -- QUEST-36: a quest an item starts: loot it from what drops it ("Loot Ira's Dagger from Lost Stalker")
    if s.kind == 'pick' and s.startItem then
        return 'Loot ' .. tostring(s.what) .. ((s.mobName and s.mobName ~= '') and (' from ' .. s.mobName) or '')
            .. ' · starts ' .. title
    end
    -- JOURNEY-24: a clump's quest picked up now and done when a later visit passes it
    if s.kind == 'pick' and s.pickOnly then return KIND_WORDS.pick .. ' ' .. title .. ' · for later' end
    return tostring(KIND_WORDS[s.kind] or s.kind) .. ' ' .. title .. ((s.kind == 'pick' and s.elite) and ' (elite)' or '')
        .. (s.who and s.who ~= '' and (' · ' .. s.who) or '')
end

-- What a step is besides its place: a story's (QUEST-17), Forever's new (QUEST-17g), a profession's (QUEST-14a), an
-- elite's (QUEST-02), a dungeon's pickup (JOURNEY-01), a travel leg (JOURNEY-13).
local function whyMore(s)
    if s.story then return ' · the story of ' .. s.story .. ' (QUEST-17)' end
    if s.new then return ' · Forever new, never played (QUEST-17g)' end
    if s.prof then return ' · profession quest: ' .. s.prof .. ' (QUEST-14a)' end
    if s.elite then return ' · an elite: priced on your own elite kills, three times a kill until they are measured (QUEST-02)' end
    if s.dungeon and s.dungeon ~= true then return ' · for ' .. tostring(s.dungeon) .. ', gathered on the way (JOURNEY-01)' end
    if s.kind == 'travel' and s.secs then return ' · about ' .. math.max(1, round(s.secs / 60)) .. ' min (JOURNEY-13)' end
    return ''
end

-- QUEST-30a (11-30: "you have to raise your skinning level to 20 before you can turn this in": Camping 101: Skinning,
-- whose objective QuestieDB names as its skinning trainer): an objective the game's log words "Raise your X skill to N"
-- is the log's: its row names the skill, its target and where it stands, points nowhere, and waits (it rises as he goes)
-- while the next step leads; its turn-in waits for it too.
local function titled(w) return (tostring(w):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)) end
function L.skillGoal(s)
    if s.kind ~= 'obj' and s.kind ~= 'turn' then return nil end
    local e = FS.ask('Quests', 'quest', s.q)
    for _, o in ipairs(e and e.objs or {}) do
        local skill, n = tostring(o.name or ''):match('^[Rr]aise your (.-) skill to (%d+)')
        if skill then
            local name, target = titled(skill), tonumber(n)
            local now = FS.ask('Characters', 'skill', name) or 0
            if now < target then return name, target, now end
        end
    end
    return nil
end
local function rowOf(s, first)
    s = L.legHere(s, load()) or s                                                          -- JOURNEY-13e
    local total = #(steps or {})
    local j = journey or {}
    local place, act
    local dest, reason                                                                     -- JOURNEY-13a, 13b
    local bindName
    if s.kind == 'travel' and s.how ~= 'teleport' then local d, _, r, b = L.rerouted(s); dest, reason, bindName = d, r, b end
    if (s.kind == 'obj' or s.startItem) and first then
        local p, key, sk = L.spotOf(s)                        -- QUEST-20b; QUEST-36: the spawns of what drops it
        place = {map = p.map, x = p.x, y = p.y, name = p.name or s.what}
        aim = key and {key = key, spot = sk, place = place, n = s.n} or nil
    elseif s.kind == 'travel' and s.how == 'teleport' then
        act = s.spellName and {type = 'spell', spell = s.spellName} or nil
    elseif dest then                                                           -- JOURNEY-13a
        place = dest
    elseif s.map and s.x then
        local name = (s.kind ~= 'obj' and s.who ~= '' and s.who) or s.what
        place = {map = s.map, x = s.x, y = s.y, name = name, npc = s.npc}
    end
    -- ROUTE-25: a step he marked the way in to leads to its entrance while he is outdoors
    local wayIn
    if place and not dest and (s.kind == 'obj' or s.kind == 'pick' or s.kind == 'turn') then
        local e = FS.ask('Way in', 'entrance', {q = s.q, kind = s.kind, what = s.what}, place)
        if e then place, wayIn = e, e end
    end
    local rerouted = dest ~= nil
    local words = rerouted and ('Travel to ' .. tostring(s.to)) or wordsOf(s)
    if wayIn then words = FS.ask('Way in', 'words', words) or words end
    local row = {key = s.crumb and ('crumb' .. tostring(s.q)) or ('step' .. s.n), words = words,
                 why = (s.crumb and string.format('A breadcrumb beside you: its turn-in, %s, is a stop the plan makes '
                     .. 'anyway, so it is free XP with no extra walking (JOURNEY-37a)', tostring(s.toWho))       -- JOURNEY-37a
                     or string.format('%s, step %d of %d · level %s to %s', tostring(s.zone or '?'), s.n, total,
                                     tostring(j.from and j.from.level or '?'), tostring(j.to or '?')) .. whyMore(s)
                         .. (L.aheadStep == s and string.format(' · beside you while the next stop is over %d yd away, '
                             .. 'so it comes first (JOURNEY-20f)', L.AHEAD_YARDS) or ''))
                     .. (rerouted and L.rerouteWhy(s, reason, bindName) or '')
                     .. (wayIn and (FS.ask('Way in', 'why', wayIn) or '') or ''),
                 place = place, act = act, minutes = s.mins, wait = s.wait,
                 look = (s.kind == 'travel' and 'learn') or s.kind,            -- its icon
                 goal = (s.kind == 'obj' or s.kind == 'turn') and L.goalOf(s.q) or nil,      -- QUEST-06w
                 storyOf = (s.kind == 'obj' or s.kind == 'turn') and tonumber(s.q) or nil,   -- QUEST-06x
                 flyTo = (s.kind == 'travel' and s.how == 'flight' and not rerouted) and s.dest or nil}   -- ROUTE-23a
    local skill, target, now = L.skillGoal(s)                                               -- QUEST-30a
    if skill then
        if s.kind == 'obj' then
            row.words = string.format('Raise %s to %d (now %d) · %s', skill, target, now, tostring(s.title))
            row.place, row.act = nil, nil
        end
        row.wait = string.format('%s rises as you use it: %d of %d (QUEST-30a)', skill, now, target)
        return row
    end
    -- QUEST-27, JOURNEY-01a: a background objective before the plan reaches its step stays greyed, no place, no mark
    if s.bg and not first then
        row.words, row.place, row.section = wayWords(s), nil, 'way'                        -- UI-67b, 67c
        -- UI-67e (12-07: "'on your way' says stuff in westfall?"): On your way only on its map; elsewhere a greyed step
        -- of the plan, in its own words
        if s.map and s.map ~= (FS.ask('Travel', 'here') or {}).map then row.words, row.section = wayLong(s), nil end
        row.why = wayLong(s) .. '. ' .. tostring(row.why)
        row.wait = row.wait or ('The plan reaches it at step ' .. s.n .. '; until then do it as you pass (QUEST-27)')
    end
    return row
end

-- UI-67d (12-05, Level a friend with Lenna in the Maclures' field, both picking Duskweed Petals for An Enticing Offer, its
-- step planned after Goldtooth's: "we are picking up these flowers and need 18, it doesn't show this quest anywhere in our
-- tracker? or to even find or loot them?"): an objective step of the plan further on than the rows shown, of a quest in
-- his log and not done, whose spawns (the quest data's) are within L.LOOSE_NEAR yards of him is a row of On your way while
-- he is there, first, named by what he meets there: "Overgrown Duskweed 12/18 · Lenna 15/18".
L.NEAR_KEEP = 2
L.NEAR_KINDS = {monster = true, item = true, object = true}
local objSpots, nearMemo = {}, {}
local function nearKey(s) return tostring(s.q) .. ':' .. tostring(tonumber(s.oi) or s.what) end
local function spotsOf(s)
    local key = nearKey(s)
    local list = objSpots[key]
    if list == nil then
        local obs = FS.ask('Quest data', 'objectives', tonumber(s.q)) or {}
        local o = tonumber(s.oi) and obs[tonumber(s.oi)] or nil
        if not o then
            local want = tostring(s.what or ''):lower()
            for _, x in ipairs(obs) do
                local n = tostring(x.name or ''):lower()
                if want ~= '' and n ~= '' and (n == want or n:find(want, 1, true) or want:find(n, 1, true)) then o = x; break end
            end
        end
        list = (o and o.spots and #o.spots > 0) and o.spots or false
        objSpots[key] = list
    end
    return list or nil
end
-- The spawn of a step's objective nearest him within L.LOOSE_NEAR yards ({map, x, y, name}), else nil
function L.nearSpot(s)
    if type(s) ~= 'table' or not tonumber(s.q) or not L.NEAR_KINDS[s.okind or 'monster'] then return nil end
    local here = FS.ask('Travel', 'here')
    if not (here and here.map) or here.instance then return nil end
    local key, t = nearKey(s), FS.game.now()
    local m = nearMemo[key]
    if m and m.map == here.map and t - m.at < L.NEAR_KEEP then return m.spot or nil end
    local best, bestYd
    for _, sp in ipairs(spotsOf(s) or {}) do
        if sp.map == here.map then
            local yd = FS.ask('Travel', 'yards', sp)
            if yd and yd <= L.LOOSE_NEAR and (not bestYd or yd < bestYd) then best, bestYd = sp, yd end
        end
    end
    nearMemo[key] = {at = t, map = here.map, spot = best or false}
    return best
end
L:answer('nearSpot', function(s) return L.nearSpot(s) end)

-- QUEST-27: the background objectives of quests in his log whose step is further on than the rows shown; UI-67d: first,
-- the objectives further on whose spawns are where he stands (a copy of the step, its nearName the spawn's).
-- OTHER-11ab (12-05, "stuttter, its bad in the big city": as he walked Stormwind this was looked at every 2 s, 8 ms in his game,
-- each objective of the plan asking his log and whether it was done again): one read of his log for the pass, and each
-- step's done as the steps keep it (OTHER-11w: until his log, his finished quests or the like are said, 10 s at most)
function L.onTheWay(shown)
    local out, near, seen, twice = {}, {}, {}, {}
    for _, s in ipairs(shown or {}) do seen[s.n] = true; twice[nearKey(s)] = true end
    local c = L.passCtx()
    local hereMap = (FS.ask('Travel', 'here') or {}).map
    for _, s in ipairs(load() or {}) do
        if not seen[s.n] and s.kind == 'obj' and c.log[tonumber(s.q)] ~= nil and not doneOf(s, c) then
            if s.bg and not (s.map == nil or s.map == hereMap) then
                -- UI-67e (12-07, Party in Loch Modan: "'on your way' says stuff in westfall?"): a background objective is
                -- on his way only on the map he stands on; another map's waits for the plan to get there
            elseif s.bg then
                out[#out + 1] = s
            elseif not twice[nearKey(s)] then
                local sp = L.nearSpot(s)
                if sp then
                    twice[nearKey(s)] = true
                    local c = {}
                    for k, v in pairs(s) do c[k] = v end
                    c.near, c.nearName = true, sp.name
                    near[#near + 1] = c
                end
            end
        end
    end
    for _, s in ipairs(out) do near[#near + 1] = s end
    while #near > L.WAY_ROWS do table.remove(near) end
    return near
end

-- QUEST-32 (11-30: "right next to a quest turn after you had me turn one in about 5 seconds before this and it isn't
-- having me turn in the one right next to it": Stolen Supplies, Forever's own, QuestieDB has none of it, so the plan
-- never carried it): a quest of his log ready to turn in that no step of the plan carries is a row of its own at the
-- place the game's own quest marker puts its turn-in, first while it is within L.LOOSE_NEAR yards, after the plan's
-- steps otherwise; greyed with no place when the game places it nowhere.
L.LOOSE_NEAR = 150
L.LOOSE_KEEP = 10
local looseAt, looseOut = -1e9, nil
local offersAt, offersOut = -1e9, nil
-- QUEST-32b (12-02, The Legend of Stalvan's next part taken at Moonbrook's Old Footlocker, its turn-in at Clerk Daltry in
-- Darkshire: "right now i dn't have a direction or something to know where this is supposed to be turned in. and honestly,
-- flying frm westfall to darkshire is the fastest, why isn't it have me doing that"): a turn-in the plan does not carry
-- goes to the quest data's own NPC for it (of his side, the nearest), the game's marker only when the data has none
-- QUEST-07o (12-10, "darkmoon fair is here just not in gold shire"): a Darkmoon Faire quest's turn-in leads only once one
-- of the Faire's people was seen within the hour: to its NPC's spot in the zone it was seen in, else to where he saw them;
-- unseen, it has no place ('faire') and waits, never the game's marker, never the data's one spot.
function L.enderPlace(id)
    local side = FS.game.side and FS.game.side() or nil
    local best, bestYd
    local faire = FS.ask('Quest data', 'isFaire', id) and true or false
    local seen = faire and FS.ask('Quests', 'faireSeen') or nil
    if faire and not seen then return nil, 'faire' end
    for _, npc in ipairs(FS.ask('Quest data', 'endersOf', id) or {}) do
        local n = FS.ask('Quest data', 'npc', npc)
        if n and seen and n.map ~= seen.map then n = nil end                             -- QUEST-07o: not where it is
        if n and n.map and n.x and n.y and (not n.side or not side or n.side == side or n.side == 'AH') then
            local yd = FS.ask('Travel', 'yards', n)
            if not best or (yd and (not bestYd or yd < bestYd)) then best, bestYd = n, yd end
        end
    end
    if not best and seen then                                                               -- QUEST-07o: where he saw them
        local who = FS.ask('Quest data', 'npc', (FS.ask('Quest data', 'endersOf', id) or {})[1])
        return {map = seen.map, x = seen.x, y = seen.y, npc = who and tonumber(who.id), who = who and who.name, from = 'seen'}
    end
    if not best then return nil end
    return {map = best.map, x = best.x, y = best.y, npc = tonumber(best.id), who = best.name, from = 'data'}
end
-- QUEST-33a (12-02, Goldshire's inn: The Legend of Stalvan's next part, its letter in the Storage Chest upstairs: "the
-- guide was not aware of that at all"): a quest in his log the plan does not carry whose earlier part it does
function L.chainOf(id, carried)
    local q = FS.ask('Quest data', 'quest', id)
    for _, pre in ipairs(q and q.p1 or {}) do if carried[tonumber(pre)] then return true end end
    return false
end
-- Where the quest data puts an objective of it (the one not done, by its name, else any): the nearest spot on his side.
-- QUEST-20e: of the spots within L.PIN_YD yd of the game's own marker for the quest when it gives one there.
function L.objectivePlace(id, o)
    local want = o and tostring(o.name or ''):lower():gsub(':.*$', '') or ''
    local pin = L.gamePin(id)
    local best, bestYd, any, marked, markedYd
    for _, ob in ipairs(FS.ask('Quest data', 'objectives', id) or {}) do
        local name = tostring(ob.name or ''):lower()
        local fits = want == '' or name == '' or name:find(want, 1, true) or want:find(name, 1, true)
        for _, sp in ipairs(ob.spots or {}) do
            if sp.map and sp.x and sp.y then
                local yd = FS.ask('Travel', 'yards', sp)
                if fits and (not best or (yd and (not bestYd or yd < bestYd))) then best, bestYd = sp, yd end
                if fits and pin and byPin(pin, FS.game.toWorld(sp.map, sp.x, sp.y))
                        and (not marked or (yd and (not markedYd or yd < markedYd))) then marked, markedYd = sp, yd end
                any = any or sp
            end
        end
    end
    best = marked or best or any
    return best and {map = best.map, x = best.x, y = best.y, from = 'data'} or nil
end
function L.loose()
    local t = FS.game.now()
    if looseOut and t - looseAt < L.LOOSE_KEEP then return looseOut end
    local carried = {}
    for _, s in ipairs(load() or {}) do if s.q then carried[tonumber(s.q)] = true end end
    local out = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        local ready = e.complete
        if not ready and #(e.objs or {}) > 0 then
            ready = true
            for _, o in ipairs(e.objs) do if not o.done then ready = false end end
        end
        if id and ready and not e.failed and not carried[id] and not L.classRowOf(e) then               -- QUEST-29k
            local p, none = L.enderPlace(id)
            if not p and none ~= 'faire' then p = FS.game.questPlace(id) end              -- QUEST-32b; QUEST-07o: never
            out[#out + 1] = {id = id, title = L.titled(id, e.title, e.level), place = p and {map = p.map, x = p.x, y = p.y,
                                                                       name = 'Turn in ' .. tostring(e.title), npc = p.npc} or nil,
                             from = p and p.from or nil, who = p and p.who or nil, faire = none == 'faire' or nil}
        elseif id and not ready and not e.failed and not carried[id] and not FS.ask('Quests', 'isClassQuest', e)
                and (not FS.ask('Quest data', 'quest', id) or L.chainOf(id, carried)) then
            -- QUEST-33 (11-30): one the quest data lacks, not done yet: its objective where the game's marker puts it
            -- QUEST-33a (12-02): the next part of a chain the plan carries, taken after it was made: its objective where the
            -- quest data puts it (the game's marker when it has none)
            local o
            for _, x in ipairs(e.objs or {}) do if not x.done then o = x; break end end
            local count = o and o.need and o.need > 1 and string.format(' %d/%d', o.have or 0, o.need) or ''
            local words = (o and (tostring(o.name) .. count .. ' · ') or '') .. L.titled(id, e.title, e.level)
            local p = L.objectivePlace(id, o) or FS.game.questPlace(id)
            out[#out + 1] = {id = id, title = e.title, words = words, obj = true, what = o and o.name,      -- ROUTE-25b
                             place = p and {map = p.map, x = p.x, y = p.y, name = words} or nil, from = p and p.from or nil}
        end
    end
    looseAt, looseOut = t, out
    return out
end
L:listen('Quests.logChanged', function() looseOut = nil; offersOut = nil end)
L:listen('Quests.faireSeen', function() looseOut = nil; L:announce('steps') end)             -- QUEST-07o
-- QUEST-34: the quests a remembered NPC within L.LOOSE_NEAR yards offers that the quest data lacks (so the plan cannot),
-- not done, not in his log, its level (when the game said it) at most his + 2: "Pick up X · NPC", first.
L.OFFER_ABOVE = 2
function L.offers()
    local t = FS.game.now()
    if offersOut and t - offersAt < L.LOOSE_KEEP then return offersOut end
    local out = {}
    local here = FS.ask('Travel', 'here')
    local level = tonumber((FS.ask('Characters', 'me') or {}).level) or 1
    for npc, g in pairs(FS.ask('Quests', 'givers') or {}) do
        if here and g.map == here.map and g.x then
            local p = {map = g.map, x = g.x, y = g.y, name = g.name, npc = tonumber(npc)}
            local d = FS.ask('Travel', 'yards', p)
            if d and d <= L.LOOSE_NEAR then
                for qid, q in pairs(g.quests or {}) do
                    local id = tonumber(qid)
                    if id and not FS.ask('Quest data', 'quest', id) and not done(id) and not inLog(id)
                            and not crossed()[id] and (not q.level or q.level <= level + L.OFFER_ABOVE) then
                        out[#out + 1] = {id = id, title = q.title or ('a quest of ' .. tostring(g.name)), place = p,
                                         who = g.name, d = d}
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.id < b.id end)
    offersAt, offersOut = t, out
    return out
end
-- QUEST-32c (12-03, Thumpwell's Bring Back the Mug at Nori Pridedrift, ~370 yd off, the plan's next step The Perfect Stout
-- 1020 yd north in Kharanos: "why aren't you having me turn in "Bring Back the Mug" quest before i leave the little
-- starting area? you were going to have me leave about 800 yards north when this quest turn in was close by."): a
-- turn-in the plan does not carry leads while it is nearer to him than the step the plan leads with (a leg to another
-- continent: always), as one within L.LOOSE_NEAR does.
-- QUEST-32e (12-08, Party landing at Refuge Pointe: "its telling me to go 4.6k yards right when i landed": the plan led
-- "Travel to Wetlands" from Dungar Longdrink in Stormwind, so Pilot Stonegear in Dun Morogh counted as nearer): a travel
-- step he is past the start of is as far as where it takes him from here (JOURNEY-13a's reroute)
function L.travelPoint(s, list)
    if s and s.kind == 'travel' then
        local dest = L.rerouteIn(s, list or load())
        if dest then return dest end
        return L.legHere(s, list or load()) or s                                          -- JOURNEY-13e
    end
    return s
end
L:answer('travelPoint', function(s, list) return L.travelPoint(s, list) end)
function L.leadYards(s)
    if not s then return nil end
    local p = L.travelPoint(s)                                                                   -- QUEST-32e
    local d = (p.map and p.x) and FS.ask('Travel', 'yards', {map = p.map, x = p.x, y = p.y}) or nil
    if not d and s.kind == 'travel' then return math.huge end
    return d
end
-- QUEST-32g (12-15, Ironforge, the HUD saying "Turn in Songblade Search · Walk to Wetlands" while the companion said
-- Duskwood: "pointing me in one direction going to wetlands and the companion saying duskwood? ... where am i supposed to
-- be questing?"): a turn-in the plan lacks leads over a nearer step (QUEST-32c) only in the zone he stands in; one in
-- another zone waits under the plan's steps (no detour across a flight, 12-13), unless within 150 yd (QUEST-32)
local function inZoneHere(place)
    local here = FS.ask('Travel', 'here') or {}
    local m = tonumber(place and place.map)
    if not m then return false end
    if m == tonumber(here.map) or m == tonumber(here.zmap) then return true end
    local z = zoneOf(m)
    return z ~= nil and here.zone ~= nil and z == here.zone
end
function L.looseLeads(x, leadD)
    local d = x.place and FS.ask('Travel', 'yards', x.place)
    if d == nil then return false, d end
    if d <= L.LOOSE_NEAR then return true, d end
    return (not x.obj and leadD ~= nil and d < leadD and inZoneHere(x.place)) and true or false, d
end
-- QUEST-32g: the loose quests that lead, nearest first, and the rest in log order
function L.looseSplit(leadD)
    local lead, later = {}, {}
    for _, x in ipairs(L.loose()) do
        local ok, d = L.looseLeads(x, leadD)
        if ok then lead[#lead + 1] = {x = x, d = d} else later[#later + 1] = x end
    end
    table.sort(lead, function(a, b) if a.d ~= b.d then return a.d < b.d end return tonumber(a.x.id) < tonumber(b.x.id) end)
    for i, e in ipairs(lead) do lead[i] = e.x end
    return lead, later
end
-- ROUTE-25b: a loose quest's step, through the way in he marked ({place, words, why, way})
local function looseWay(x, words)
    return FS.ask('Way in', 'lead', {q = x.id, kind = x.obj and 'obj' or 'turn', what = x.what, title = x.title, who = x.who},
                  x.place, words) or {}
end
local function looseRow(x)
    if x.obj then                                                                          -- QUEST-33
        local w = looseWay(x, x.words)
        return {key = 'loose' .. x.id, words = w.words or x.words, place = w.place or x.place, look = 'obj', way = w.way,
                goal = L.goalOf(x.id), storyOf = tonumber(x.id),                               -- QUEST-06w, 06x
                why = "The plan does not carry it (the next part of a chain it does, or the quest data has none of it), so it "
                    .. "goes where the quest data, else the game's own quest marker, puts its objective (QUEST-33, 33a)"
                    .. (w.why or ''),
                wait = not x.place and "Where the game's quest marker shows it: it places it nowhere now" or nil}
    end
    local words = 'Turn in ' .. tostring(x.title) .. (x.who and (' · ' .. tostring(x.who)) or '')
    local w = looseWay(x, words)
    return {key = 'loose' .. x.id, words = w.words or words, way = w.way,
            place = w.place or x.place, look = 'turn', goal = L.goalOf(x.id), storyOf = tonumber(x.id),     -- QUEST-06w, 06x
            why = 'Ready to turn in; the plan does not carry it (made before, or the quest data lacks it), so it goes '
                .. "where the quest data, else the game's own quest marker, puts its turn-in, first while it is nearer than "
                .. "the plan's next step (QUEST-32, 32b, 32c)" .. (w.why or ''),
            wait = x.faire and ("The Darkmoon Faire moves between Goldshire and Mulgore: this leads once you have seen "
                                .. "who takes it at the Faire, for an hour (QUEST-07o)")
                or (not x.place and "Turn it in where the game's ? marks it: it places it nowhere now") or nil}
end

-- QUEST-29k (12-07, a level 1 character's level 4 class quest leading everything: "from now on just work in class quests as picking them up. i'll do them on my own. give me a special \"Class Quest\" row that when i'm ready or want to i can finish the quest or something? or when i click on it then it takes me on the journey to complete it. these class quests are getting in the way of everything."): each
-- class quest in his log is a Class Quest row of its own: its objective, then its turn-in (QUEST-29d's places), with
-- what it gives under it (QUEST-29g). It is quiet: it never takes the To do by itself, only once he clicks it (his pick),
-- and then the To do takes him through it (trips as far as it needs) until it is turned in or he picks another row or
-- Stop; its turn-in, its objectives done and its NPC within L.LOOSE_NEAR yd, leads as he passes, as any turn-in beside
-- him does (QUEST-32). One his rules skip (QUEST-29g) or he said he is not doing (QUEST-29j) has no row. Was (QUEST-29c, 11-30): the only quest the
-- To do led while it was open, the plan's steps waiting.
-- QUEST-29d (12-03, Thumpwell's Muren Stormpike, the game's marker east in Dun Morogh: "i ran all the way east trying to find
-- this waypoint and it turns out its in iron forge. and the quest says where its located"): its turn-in at the quest
-- data's NPC for it, its objective at the data's spot (QUEST-32b, 33a); the game's own marker only where the data has
-- none (Forever's own class quests). The HUD and the item button name it while the To do leads with it.
local classAt, classOut = -1e9, {}
-- QUEST-29g, 29j: one his rules skip (green pieces only, or one he is not doing) has no Class Quest row: done, it is
-- a turn-in like any other (QUEST-32)
function L.classRowOf(e)
    return not e.failed and FS.ask('Quests', 'isClassQuest', e) and FS.ask('Class kit', 'worth', e.id) ~= 'skip'
end
L:listen('Quests.logChanged', function() classAt = -1e9 end)
L:listen('Class kit.declined', function() classAt = -1e9 end)                                      -- QUEST-29j
function L.classRows()
    local t = FS.game.now()
    if t - classAt < 2 then return classOut end
    classAt, classOut = t, L.classRowsNow()
    return classOut
end
-- The class quest the To do leads with: the one he picked, else one whose turn-in is beside him
function L.classQuest()
    local rows = L.classRows()
    if #rows == 0 then return nil end
    local pick = FS.ask('Director', 'pickId')
    for _, r in ipairs(rows) do if pick == 'Leveling:' .. r.key then return r end end
    for _, r in ipairs(rows) do if not r.quiet then return r end end
    return nil
end
function L.classRowsNow()
    local out = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if L.classRowOf(e) then
            local ready = e.complete
            if not ready and #(e.objs or {}) > 0 then
                ready = true
                for _, o in ipairs(e.objs) do if not o.done then ready = false end end
            end
            local words, p, o
            local title = L.titled(e.id, e.title, e.level)                                    -- JOURNEY-30
            if ready then
                p = L.enderPlace(e.id)                                                        -- QUEST-29d
                local who = p and p.who
                words = 'Turn in ' .. title .. ((who and who ~= e.title) and (' · ' .. tostring(who)) or '')
            else
                for _, x in ipairs(e.objs or {}) do if not x.done then o = x; break end end
                local count = o and o.need and o.need > 1 and string.format(' %d/%d', o.have or 0, o.need) or ''
                words = (o and (tostring(o.name) .. count .. ' · ') or '') .. title
                p = L.objectivePlace(e.id, o)                                                 -- QUEST-29d
            end
            p = p or FS.game.questPlace(e.id)
            local place = p and {map = p.map, x = p.x, y = p.y, name = words, npc = p.npc} or nil
            local w = FS.ask('Way in', 'lead', {q = e.id, kind = ready and 'turn' or 'obj', what = (not ready and o) and o.name
                                                or nil, title = e.title, who = p and p.who}, place, words) or {}   -- ROUTE-25b
            local d = ready and place and FS.ask('Travel', 'yards', place)
            local passing = d ~= nil and d ~= false and d <= L.LOOSE_NEAR
            out[#out + 1] = {key = 'class' .. e.id, q = e.id, words = w.words or words, look = ready and 'turn' or 'obj',
                    place = w.place or place, way = w.way,
                    goal = L.goalOf(e.id), storyOf = e.id,                                    -- QUEST-06w, 06x
                    tag = 'CLASS QUEST', sub = FS.ask('Class kit', 'rewardWords', e.id),      -- QUEST-29g
                    quiet = (not passing) or nil,                                             -- QUEST-29k
                    why = (passing and 'A class quest done, its turn-in beside you: turned in as you pass (QUEST-29k)'
                           or 'A class quest: yours to do when you like. Click it and the To do takes you through it: '
                               .. 'its objectives, then its turn-in (QUEST-29k)')
                        .. ((p and p.from == 'data') and ", at the quest data's place for it (QUEST-29d)" or '')
                        .. (w.why or '')}
        end
    end
    return out
end

-- QUEST-25 (11-24: "Key thing here, timed quests must display the timer, and must immediately be turned in when
-- objectives complete"; 12-03, Thumpwell's Scalding Mornbrew Delivery, 4 min 18 s on the game's timer while the To do led
-- trogg kills: "you should be aware of timed quests and that they take a priority first"): a timed quest in his log
-- leads the To do, in a town too: its objective, then (its objectives done, or none to do: a delivery) its turn-in at the
-- quest data's NPC for it (else the game's marker), taking the button from a row he picked; its rows say the time left,
-- drawn again each L.TIMED_TICK seconds while one runs. QUEST-25a: one the game marks failed is abandoned (Quests' row)
-- and taken again at its giver ("Take X again"), the plan's own pickup when it carries one.
L.TIMED_TICK = 5
-- QUEST-25b (12-07, A Hunter's Boast at 11:35 on the To do: "you need to make timer quests actually stick out in a visibe
-- way i had no ideja its was timed it looks like regular text"): a timed row is labelled TIMED, in orange (red in its last
-- L.TIMED_RED seconds), and the To do's edge pulses while it leads
L.TIMED_RED = 120
function L.clock(secs)
    secs = math.max(0, math.floor((tonumber(secs) or 0) + 0.5))
    return string.format('%d:%02d left', math.floor(secs / 60), secs % 60)
end
local function readyOf(e)
    if e.complete then return true end
    for _, o in ipairs(e.objs or {}) do if not o.done then return false end end
    return true                                                  -- none to do (a delivery): its turn-in
end
-- The quest data's giver of a quest (of his side, the nearest): {map, x, y, npc, who}.
function L.giverPlace(id)
    local q = FS.ask('Quest data', 'quest', id)
    local side = FS.game.side and FS.game.side() or nil
    local best, bestYd
    for _, npc in ipairs(q and q.sn or {}) do
        local n = FS.ask('Quest data', 'npc', npc)
        if n and n.map and n.x and n.y and (not n.side or not side or n.side == side or n.side == 'AH') then
            local yd = FS.ask('Travel', 'yards', n)
            if not best or (yd and (not bestYd or yd < bestYd)) then best, bestYd = n, yd end
        end
    end
    if not best then return nil end
    return {map = best.map, x = best.x, y = best.y, npc = tonumber(best.id), who = best.name}
end
function L.timedRows()
    local out = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        local left = id and not e.failed and FS.ask('Quests', 'timeLeft', id)
        if left then
            local title = L.titled(id, e.title, e.level)
            local clock = L.clock(left)
            local words, p, look
            if readyOf(e) then
                p = L.enderPlace(id) or FS.game.questPlace(id)
                words = 'Turn in ' .. title .. ((p and p.who) and (' · ' .. tostring(p.who)) or '') .. ' · ' .. clock
                look = 'turn'
            else
                local o
                for _, x in ipairs(e.objs or {}) do if not x.done then o = x; break end end
                local count = o and o.need and o.need > 1 and string.format(' %d/%d', o.have or 0, o.need) or ''
                words = (o and (tostring(o.name) .. count .. ' · ') or '') .. title .. ' · ' .. clock
                p = L.objectivePlace(id, o) or FS.game.questPlace(id)
                look = 'obj'
            end
            out[#out + 1] = {key = 'timed' .. id, q = id, words = words, look = look, timed = true,
                             timeLeft = left, tag = 'TIMED', alert = 'pulse',                     -- QUEST-25b
                             tagColor = left <= L.TIMED_RED and 'ff3326' or 'ff8c1a',
                             place = p and {map = p.map, x = p.x, y = p.y, name = words, npc = p.npc} or nil,
                             goal = L.goalOf(id), storyOf = id,                               -- QUEST-06w, 06x
                             why = 'A timed quest, ' .. clock .. ' on its timer: it comes first (QUEST-25)',
                             wait = not p and "Where the game's quest marker shows it: it places it nowhere now" or nil}
        end
    end
    for _, r in ipairs(L.retryRows()) do if not r.later then out[#out + 1] = r end end
    return out
end
-- QUEST-25a: one whose time ran out, abandoned: taken again at its giver (the plan's own pickup when it carries one).
-- QUEST-25c (12-08, Party in Stormwind for Wetlands: "you told me to get on the deeprun tram and you told lenna to go to
-- arathi highlands???": "Take MacKreel's Moonshine again · Foggy MacKreel", 2656 yd off in Arathi, took the To do and
-- the trip from the journey): it leads only while its giver is within the flight path's reach of him (Travel's
-- flightYards, JOURNEY-16a's 500 yd); farther, it waits greyed at the list's end (later = true), naming where.
function L.retryRows()
    local out = {}
    local carried = {}
    for _, s in ipairs(load() or {}) do if s.kind == 'pick' and s.q then carried[tonumber(s.q)] = true end end
    local reach = tonumber(FS.setting('Travel', 'flightYards')) or 500
    for id, r in pairs(FS.ask('Quests', 'retries') or {}) do
        if not carried[id] then
            local p = L.giverPlace(id)
            local words = 'Take ' .. tostring(r.title) .. ' again' .. ((p and p.who) and (' · ' .. tostring(p.who)) or '')
            local d = p and FS.ask('Travel', 'yards', p)
            local far = p ~= nil and not (d and d <= reach)
            local where = p and FS.game.mapName and FS.game.mapName(p.map) or nil
            out[#out + 1] = {key = 'retry' .. id, q = id, words = words, look = 'pick', later = far or nil,
                             place = p and {map = p.map, x = p.x, y = p.y, name = words, npc = p.npc} or nil,
                             why = string.format('Its time ran out (%d %s): taken again at its giver (QUEST-25a)', r.fails,
                                                 r.fails == 1 and 'time' or 'times'),
                             wait = (not p and 'The quest data names no giver for it')
                                 or (far and string.format('%s%s%s: taken again when your way passes within %d yd (QUEST-25c)',
                                     tostring(p.who or 'Its giver'), where and (' in ' .. where) or '',
                                     d and string.format(', %d yd', math.floor(d + 0.5)) or '', reach))
                                 or nil}
        end
    end
    table.sort(out, function(a, b) return a.q < b.q end)
    return out
end
L:answer('timedRows', function() return L.timedRows() end)
-- QUEST-25c: the retries waiting for his way to pass their givers, for the end of the list
function L.laterRows()
    local out = {}
    for _, r in ipairs(L.retryRows()) do if r.later then out[#out + 1] = r end end
    return out
end
L:answer('laterRows', function() return L.laterRows() end)
-- QUEST-25: while a timed quest runs its rows are drawn again each L.TIMED_TICK seconds; the moment its objectives are
-- done its turn-in takes the button ('Leveling.lead', the Director's pick)
local timedTicker, timedReady = nil, {}
function L.timedCheck()
    local open = false
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and tonumber(e.timer) and not e.failed then
            open = true
            if readyOf(e) then
                if not timedReady[id] then timedReady[id] = true; L:announce('lead', 'timed' .. id) end
            else
                timedReady[id] = nil
            end
        end
    end
    if open and not timedTicker then
        timedTicker = L:every(L.TIMED_TICK, function() L:announce('steps'); L:announce('timed') end, 'timed quest')
    elseif not open and timedTicker then
        timedTicker.stop()
        timedTicker = nil
    end
end
L:listen('Quests.logChanged', function() L.timedCheck() end)
L:listen('Core.ready', function() L.timedCheck() end)

-- The Director's list: the next steps not done, the first the To do button's; then what is done on the way.
L:answer('steps', function()
    local out = {}
    aim = nil
    local timed = L.timedRows()                                                        -- QUEST-25: first of all
    for _, r in ipairs(timed) do out[#out + 1] = r end
    -- DUNGEON-08a, 08b: in a dungeon, picked or not, the list is its run's (the Dungeons' rows, QUEST-10e), never the
    -- journey's; dead after the run, back to his body first
    local held, phase = L.dungeonHolds()
    if phase == 'in' then
        if #(FS.ask('Dungeons', 'runList') or {}) == 0 then
            out[#out + 1] = {key = 'inDungeon', words = 'In ' .. held .. ': no quest of it left to do here', look = 'obj',
                             wait = 'Nothing of it in your log to do in the run',
                             why = 'In a dungeon the list is only its own (DUNGEON-08b): out again, its turn-ins lead'}
        end
        return out
    end
    if phase == 'dead' then
        out[#out + 1] = {key = 'bodyFirst', words = 'Back to your body first: then the turn-ins of ' .. held, look = 'obj',
                         wait = 'Dead after the run of ' .. held,
                         why = 'After the run its turn-ins lead (JOURNEY-08n); the list stays the dungeon\'s (DUNGEON-08a)'}
        return out
    end
    local trip = L.tripRows()
    for _, r in ipairs(trip) do                                                          -- JOURNEY-08h: then his trip
        local c = {}
        for k, v in pairs(r) do if k ~= 'q' then c[k] = v end end
        out[#out + 1] = c
    end
    -- JOURNEY-08j (12-14: "we only want to see dungeon stuff when going to a dungeon"): a dungeon he picked, its rows are
    -- the list (a timed quest's stay first); the journey's steps, offers and class quests come back once the trip ends
    -- (DUNGEON-08a: while the trip stands, whatever rows it has)
    if #trip > 0 or held then return out end
    -- QUEST-29k: his Class Quest rows: one beside him (its turn-in) first; the quiet ones after the plan's steps
    local quietClass = {}
    for _, cq in ipairs(L.classRows()) do
        local r = {}
        for k, v in pairs(cq) do if k ~= 'q' then r[k] = v end end
        if r.quiet then quietClass[#quietClass + 1] = r else out[#out + 1] = r end
    end
    local f = L.failed()
    if f and f.app ~= 'old' then                                                  -- JOURNEY-01c
        out[#out + 1] = {key = 'noJourney', words = 'No journey: the app could not plan it', look = 'learn',
                 why = 'The app said: ' .. f.why .. '. It is asked again when the app updates (JOURNEY-01c)',
                 wait = 'The app said: ' .. f.why}
        for _, r in ipairs(quietClass) do out[#out + 1] = r end                                 -- QUEST-29k: still his
        for _, r in ipairs(L.laterRows()) do out[#out + 1] = r end                              -- QUEST-25c
        return out
    end
    local nxt = L.next(L:setting('showSteps'))
    local first = #out == 0
    local later = {}
    for _, x in ipairs(L.offers()) do                                                          -- QUEST-34
        local words = 'Pick up ' .. L.titled(x.id, x.title) .. ' · ' .. tostring(x.who)
        local w = FS.ask('Way in', 'lead', {q = x.id, kind = 'pick', title = x.title, who = x.who}, x.place, words) or {}
        out[#out + 1] = {key = 'offer' .. x.id, words = w.words or words,
                         place = w.place or x.place, look = 'pick', way = w.way,                        -- ROUTE-25b
                         why = 'Offered here before (the quest data does not know it), so it is picked up as you pass '
                             .. '(QUEST-34)' .. (w.why or '')}
        first = false
    end
    local leadD
    for _, s in ipairs(nxt) do if not s.wait then leadD = L.leadYards(s); break end end         -- QUEST-32c
    local leading, rest = L.looseSplit(leadD)                                                  -- QUEST-32, 32g
    for _, x in ipairs(leading) do out[#out + 1] = looseRow(x); first = false end
    for _, x in ipairs(rest) do later[#later + 1] = x end
    for _, s in ipairs(nxt) do
        local waits = s.wait or L.skillGoal(s)                                               -- QUEST-30a
        out[#out + 1] = rowOf(s, first and not waits)
        if not waits then first = false end
    end
    for _, x in ipairs(later) do out[#out + 1] = looseRow(x) end
    for _, r in ipairs(quietClass) do out[#out + 1] = r end                                     -- QUEST-29k
    for _, s in ipairs(L.onTheWay(nxt)) do
        local r = rowOf(s, false)
        r.key = 'way' .. s.n
        if s.near then                                                                         -- UI-67d
            r.words, r.place, r.section = wayWords(s), nil, 'way'
            r.why = wayLong(s) .. '. Its spawns are within ' .. L.LOOSE_NEAR .. ' yd of you (UI-67d). ' .. tostring(r.why)
            r.wait = r.wait or ('Here now: the plan reaches it at step ' .. s.n .. '; done as you meet them (UI-67d)')
        end
        out[#out + 1] = r
    end
    for _, r in ipairs(L.laterRows()) do out[#out + 1] = r end                                  -- QUEST-25c
    return out
end)
-- UI-56d (12-02, his screenshot: the To do led "Turn in [26] The Night Watch" while the HUD named the greyed "Pick up An
-- Unfortunate End" above it): the step he is on is the first he can do, a greyed one (its giver marked, his log full) passed
-- JOURNEY-30a (12-10, Brightwell in Lakeshire: "Turn in [15] Dry Times", waiting on its objectives, was the one step
-- looked at, so the HUD named nothing while the To do led Blackrock Champion): the steps the To do lists are looked at,
-- a waiting one passed as a greyed one is
function L.lead()
    for _, s in ipairs(L.next(L.LEAD_LOOK)) do if not s.wait then return s end end
    return nil
end
L.LEAD_LOOK = 3
L:answer('nextStep', function() local s = L.lead(); return s and rowOf(s, true) end)
-- QUEST-24d (12-17, Brightwell in Darnassus on the boat leg to Duskwood: "Set your hearthstone at Innkeeper Shaussiy",
-- Auberdine's): where he quests, for the Hearthstone's weighing, is the plan's first step from the lead that is no
-- travel leg (a leg's start is a dock or a flight master, never where he quests)
L:answer('questPlace', function()
    local lead, list = L.lead(), load()
    local from = lead and tonumber(lead.n)
    if not (from and list) then return nil end
    for i = from, #list do
        local s = list[i]
        if s and s.kind ~= 'travel' and s.map and s.x then return {map = s.map, x = s.x, y = s.y} end
    end
    return nil
end)
-- QUEST-06s: the quest and kind of the step he is on (an objective's item button follows it)
-- QUEST-32c: the turn-in the plan does not carry that leads the To do now, else nothing
function L.looseFirst()
    local leadD = L.leadYards(L.lead())
    return (L.looseSplit(leadD))[1]                                                            -- QUEST-32g: nearest
end
-- UI-56g (12-10, Bumblewit at Dungar Longdrink: the To do led his pick "Turn in [18] Return to Verner", a flight to Lakeshire,
-- while the HUD named the plan's next step: "why does companion say fly to southshore and then the flight map says
-- redrigde?"): a row of ours he picked leads the To do (UI-25), so the HUD and the quest's item button follow it too.
-- Returns the picked loose quest (QUEST-32, 33) or the picked step, else nothing.
function L.picked()
    local lead = FS.ask('Director', 'leading')
    if type(lead) ~= 'table' or not lead.picked or lead.owner ~= 'Leveling' then return nil end
    local key = tostring(lead.key or '')
    local li = tonumber(key:match('^loose(%d+)$'))
    if li then for _, x in ipairs(L.loose()) do if tonumber(x.id) == li then return x, nil end end end
    local si = tonumber(key:match('^step(%d+)$'))
    local s = si and (load() or {})[si]
    if s then return nil, s end
    return nil
end
L:answer('current', function()
    local tq = L.timedRows()[1]                                                        -- QUEST-25
    if tq then return tonumber(tq.q), tq.look == 'turn' and 'turn' or 'obj' end
    local held, phase = L.dungeonHolds()                                               -- DUNGEON-08a
    if phase == 'in' then
        local rq = tonumber(FS.ask('Dungeons', 'runQuest'))
        if rq then return rq, 'obj' end
        return nil
    end
    local tr = L.tripFirst()                                                           -- JOURNEY-08h: as the To do
    if tr then return tonumber(tr.q), tr.look end
    if held then return nil end                                                        -- DUNGEON-08a: never the journey's
    local cq = L.classQuest()                                       -- QUEST-29k, 29d: as the To do leads (his pick)
    if cq then return tonumber(cq.q), cq.look == 'turn' and 'turn' or 'obj' end
    local px, ps = L.picked()                                                          -- UI-56g
    local lx = px or (not ps and L.looseFirst())                                       -- QUEST-32c: as the To do
    if lx then return tonumber(lx.id), lx.obj and 'obj' or 'turn' end
    local s = ps or L.lead()                                                           -- UI-56d
    if s then return tonumber(s.q), s.kind end
end)
-- FARM-49 (11-30: "on my HUD the information we have for the 1 quest we are working on. i don't want to see the other
-- ones"): the step he is on for the HUD: its two lines (the objective and its count, the quest; or the pickup or turn-in
-- and who) and, for an objective, its spawn spots on the step's map with how many spawn at each.
L:answer('hudQuest', function()
    local tq = L.timedRows()[1]                                                        -- QUEST-25: the timed one first
    if tq then
        local p = tq.place
        return {kind = tq.look == 'turn' and 'turn' or tq.look, q = tq.q, line1 = tq.words, line2 = nil,
                spots = p and {{map = p.map, x = p.x, y = p.y, n = 1}} or nil, map = p and p.map, x = p and p.x, y = p and p.y}
    end
    local held, phase = L.dungeonHolds()                                               -- DUNGEON-08a
    if phase == 'in' then return L.runHud() end
    local tr = L.tripFirst()                                                           -- JOURNEY-08h: as the To do
    if tr then
        local p = tr.place
        local line1, line2 = tostring(tr.words), nil
        local a, b = line1:match('^(.-) \194\183 (.+)$')
        if a then line1, line2 = a, b end
        return {kind = tr.look or 'obj', q = tr.q, line1 = line1, line2 = line2,
                spots = p and {{map = p.map, x = p.x, y = p.y, n = 1}} or nil, map = p and p.map, x = p and p.x, y = p and p.y}
    end
    if held then return nil end                                                        -- DUNGEON-08a: never the journey's
    local cq = L.classQuest()                          -- QUEST-29d: the class quest the To do leads with (QUEST-29k)
    if cq then
        local p = cq.place
        return {kind = cq.look == 'turn' and 'turn' or 'obj', q = cq.q, line1 = cq.words, line2 = nil,
                spots = p and {{map = p.map, x = p.x, y = p.y, n = 1}} or nil, map = p and p.map, x = p and p.x, y = p and p.y}
    end
-- QUEST-29e (12-04, Thumpwell in Kharanos: "i see the warrior class quest but i click on a row to do it and nothing
-- happens": the To do led "Pick up Beat Bartleby · Bartleby", our pin on the Deeprun Tram, while the HUD named
-- Restabilization Cog 0/8 and a click had nothing to do so far off): the class quest to pick up the To do leads with
    -- (Class kit's row, JOURNEY-19f) is the HUD's too (QUEST-29d), its second line and arc the trip's leg there
    local lead = FS.ask('Director', 'leading')
    if type(lead) == 'table' and lead.owner == 'Class kit' and lead.place and lead.place.map then
        local way = FS.ask('Trips', 'way')
        local leg = type(way) == 'table' and way.id == lead.id and way.place and way.place.map and way or nil
        local p = leg and leg.place or lead.place
        local cq = FS.ask('Class kit', 'questOf', lead.key) or {}
        local entrance = tostring(lead.words):sub(1, 10) == 'Entrance: '                    -- ROUTE-25b: its way in leads
        local line1 = cq.title and ('Pick up ' .. tostring(cq.title)) or tostring(lead.words)
        if entrance and line1:sub(1, 10) ~= 'Entrance: ' then line1 = 'Entrance: ' .. line1 end
        return {kind = 'pick', q = cq.quest, line1 = line1,
                line2 = leg and tostring(leg.words) or tostring(cq.who or lead.place.name or ''),
                spots = {{map = p.map, x = p.x, y = p.y, n = 1}}, map = p.map, x = p.x, y = p.y}
    end
    local px, ps = L.picked()                                                          -- UI-56g: his pick first
    local lx = px or (not ps and L.looseFirst())  -- QUEST-32c: the HUD names what the To do leads with, never the plan's
    if lx then
        local line1 = lx.obj and lx.words or ('Turn in ' .. tostring(lx.title))
        local w = looseWay(lx, line1)                                                          -- ROUTE-25b
        local p = w.place or lx.place
        line1 = w.words or line1
        return {kind = lx.obj and 'obj' or 'turn', q = lx.id, line1 = line1, line2 = (not lx.obj and lx.who) or nil,
                spots = p and {{map = p.map, x = p.x, y = p.y, n = 1}} or nil, map = p and p.map, x = p and p.x, y = p and p.y}
    end
    local s = ps or L.lead()                                                           -- UI-56d, 56g
    if not s or s.kind == 'learn' then return nil end
    if s.kind == 'travel' then return L.hudTravel(s, load(), 'Leveling') end                     -- UI-56e
    if s.kind == 'obj' then
        local p = progressOf(s)
        local what = (s.what and s.what ~= '' and s.what) or s.title
        local line1 = L.gameWords(s) or (tostring(what) .. (p and (' ' .. p) or '') .. hersOf(s))   -- QUEST-06w, 40n
        local spots = sweepSpots(s)
        local e = FS.ask('Way in', 'entrance', {q = s.q, kind = 'obj', what = s.what}, (L.spotOf(s)))   -- ROUTE-25
        if e then spots, line1 = {{map = e.map, x = e.x, y = e.y, n = 1}}, FS.ask('Way in', 'words', line1) or line1 end
        return {kind = 'obj', q = s.q, line1 = line1, line2 = tostring(s.title),
                spots = spots, map = s.map, x = s.x, y = s.y}
    end
    local words = s.kind == 'pick' and 'Pick up ' or 'Turn in '
    -- UI-56d (12-02, "only problem is when it says to turn in i have no indication of where that turn in is": with the
    -- compass gone, UI-56c, a quest giver far off had nothing pointing at it): its NPC's place is the HUD's arc, as an
    -- objective's spawn spots are, with the yards; the rim lights when he is there
    local spots = (s.map and s.x and s.y) and {{map = s.map, x = s.x, y = s.y, n = 1}} or nil
    local line1 = words .. L.titled(s.q, s.title)
    local e = spots and FS.ask('Way in', 'entrance', {q = s.q, kind = s.kind}, spots[1])               -- ROUTE-25
    if e then spots, line1 = {{map = e.map, x = e.x, y = e.y, n = 1}}, FS.ask('Way in', 'words', line1) or line1 end
    return {kind = s.kind, q = s.q, line1 = line1, line2 = (s.who and s.who ~= '') and s.who or nil,
            spots = spots, map = s.map, x = s.x, y = s.y}
end)
L:answer('journey', function() load(); return journey end)
L:answer('enderPlace', function(id) return L.enderPlace(tonumber(id)) end)            -- QUEST-32b's NPC, for Party's
-- QUEST-22a, 22b: the quest a step's row sends him to, for Quests (the absent check, the right-click menu).
L:answer('questOf', function(key)
    local n = tonumber(tostring(key or ''):match('^step(%d+)$'))
    local s = n and (load() or {})[n]
    local cq = not s and tonumber(tostring(key or ''):match('^crumb(%d+)$'))                     -- JOURNEY-37a
    if cq then s = crumbSteps[cq] end
    if not s then return nil end
    return {quest = tonumber(s.q), kind = s.kind, npc = tonumber(s.npc), title = s.title, who = s.who,
            what = s.what, map = s.map, x = s.x, y = s.y}                                   -- ROUTE-25: its place
end)

----------------------------------------------------------------------------------------------- the quests wanted
-- QUEST-14a: a quest that needs a profession of his (QuestieDB's skill, his rank at it), never over his level; a
-- specialization (exclusive to a quest of the same profession by another name, open to his race and class) is his choice.
function L.professionOf(id)
    local q = FS.ask('Quest data', 'quest', id)
    local sk = q and q.sk
    if type(sk) ~= 'table' then return nil end
    local name = FS.ask('Quest data', 'skillName', sk[1])
    local rank = name and FS.ask('Characters', 'skill', name)
    if not rank or rank <= 0 or rank < (sk[2] or 0) then return nil end
    local me = FS.ask('Characters', 'me') or {}
    if (q.l or 0) > (me.level or 0) then return nil end
    for _, other in ipairs(q.ex or {}) do
        local o = FS.ask('Quest data', 'quest', other)
        if o and type(o.sk) == 'table' and o.sk[1] == sk[1] and o.n ~= q.n
                and FS.ask('Quest data', 'fits', other, me.raceId, me.classId) then
            return nil, 'specialization', name
        end
    end
    return name
end

-- QUEST-06d, QUEST-06t (12-01, his: "not every quest giver you should be auto accepting. only auto accepting the quests
-- that are in our journey at that time. if i don't have a yellow todo, then don't auto pick up quests"; was JOURNEY-11's
-- every pickup of the whole plan, later ones too, and QUEST-14a's profession quests at any giver): a quest is taken by
-- itself only when a pickup row of it is on the To do now (the journey's steps shown, QUEST-34's offers), or it is one of
-- the pickups the plan makes at that same stop (a clump's: shown one by one as each is taken).
L.STOP_AHEAD = 12                 -- steps looked past the shown ones for the rest of a stop's pickups (ours)
-- OTHER-11u (12-02): asked for each quest in his log as the quests to let go are weighed; worked out once a frame
local picksMemo = {}
function L.picksShown()
    local t = FS.game.now()
    if picksMemo.at == t and picksMemo.set then return picksMemo.set end
    local set = {}
    picksMemo = {at = t, set = set}
    local shown = L.next(L:setting('showSteps'))
    local npcs = {}
    for _, s in ipairs(shown) do
        if s.kind == 'pick' and tonumber(s.q) and not s.wait then set[tonumber(s.q)] = true end
        if tonumber(s.npc) then npcs[tonumber(s.npc)] = true end
    end
    local last = shown[#shown]
    if last and tonumber(last.npc) and npcs[tonumber(last.npc)] then        -- the stop goes on past the shown rows
        local more = L.next(L:setting('showSteps') + L.STOP_AHEAD)
        for i = #shown + 1, #more do
            local s = more[i]
            if not (tonumber(s.npc) and npcs[tonumber(s.npc)]) then break end
            if s.kind == 'pick' and tonumber(s.q) and not s.wait then set[tonumber(s.q)] = true end
        end
    end
    for _, x in ipairs(L.offers()) do set[x.id] = true end                                    -- QUEST-34
    for id in pairs(FS.ask('Quests', 'retries') or {}) do set[tonumber(id)] = true end      -- QUEST-25a: taken again
    for _, s in ipairs(L.readyHere()) do                                       -- JOURNEY-30b: the pickups beside him, all
        if s.kind == 'pick' and tonumber(s.q) then set[tonumber(s.q)] = true end
    end
    return set
end
L:answer('wantsQuest', function(id)
    id = tonumber(id)
    if not id or crossed()[id] then return false end
    if tripIds[id] then return true end                                                  -- JOURNEY-08h: his trip's
    -- JOURNEY-17c (11-30: "in a starting zone, i want to do ALL the quests"; QuestieDB lacks some of Zephras Isle's, as
    -- 92514): in a starting zone the journey names, every quest an NPC offers him is taken
    load()
    local here = FS.ask('Travel', 'here')
    for _, m in ipairs(journey and journey.startMaps or {}) do
        if here and tonumber(here.map) == tonumber(m) then return true end
    end
    return L.picksShown()[id] == true
end)

-- QUEST-01a, BAG-34: what a quest the journey will pick up asks for (its objectives' items, the item that starts it, an
-- item it must be offered with) is kept wherever it is, named for that quest, until the quest is in his log (BAG-05's
-- then) or done. For any character whose journey the app planned.
L:answer('claims', function(key)
    key = key or FS.game.me()
    local j = type(FS.journeys) == 'table' and FS.journeys[key] or nil
    if type(j) ~= 'table' then return {} end
    local doneSet = FS.ask('Quests', 'doneSet', key) or {}
    local here = key == FS.game.me()
    local out, seen = {}, {}
    for _, visit in ipairs(j.visits or {}) do
        for _, s in ipairs(visit.steps or {}) do
            local q = tonumber(s.q)
            if s.kind == 'pick' and q and not seen[q] and not doneSet[q] and not (here and inLog(q)) then
                seen[q] = true
                local d = FS.ask('Quest data', 'quest', q)
                local why = 'For ' .. tostring(s.title) .. ', a quest your journey picks up (QUEST-01a)'
                -- BAG-05c (12-01: "you only need to keep the amount the quest is asking for"): an item it asks him to
                -- collect, only as many as it asks for when that is known (the rest goes its way); else all of it
                for _, item in ipairs(d and d.i or {}) do
                    local n = FS.ask('Quests', 'countFor', q, item)
                    if n and n > 0 then
                        out[#out + 1] = {item = item, where = 'any', count = n, only = true, quests = {[q] = n},
                                         never = {'sell', 'mail', 'bank', 'destroy', 'disenchant'},
                                         why = string.format('For %s, a quest your journey picks up: it asks for %d (QUEST-01a)',
                                             tostring(s.title), n)}
                    else
                        out[#out + 1] = {item = item, where = 'any', why = why,
                                         never = {'sell', 'mail', 'bank', 'destroy', 'disenchant'}}
                    end
                end
                for _, list in ipairs({d and d.si or {}, d and d.rs or {}}) do
                    for _, item in ipairs(list) do
                        out[#out + 1] = {item = item, where = 'any', why = why,
                                         never = {'sell', 'mail', 'bank', 'destroy', 'disenchant'}}
                    end
                end
            end
        end
    end
    return out
end)

-- QUEST-28: whether a kill of a mob this level pays him: his own kills measured at his level and that gap say so (the
-- pace log), else at most 5 levels under him.
function L.pays(mobLevel, level, elite)
    mobLevel, level = tonumber(mobLevel), tonumber(level)
    if not (mobLevel and level) then return true end
    if FS.ask('Pace', 'paysAt', level, mobLevel - level, elite) == true then return true end
    return level - mobLevel <= L.GREY_UNDER
end
-- QUEST-28b (11-30: "you are having me abandon Among the Faithful, a level 8 quest, this is not correct. as well as
-- looking at mobs we have to look at the level of the quest itself so we don't abandon quests by mistake": its "kill" is
-- a level-1 Wardrobe it has him look in): a mob more than 5 levels under the quest's own level is no fight of it (a
-- thing to look at, talk to or click), so it never makes the quest one whose kills pay nothing.
function L.isFight(questLevel, mobLevel)
    questLevel, mobLevel = tonumber(questLevel), tonumber(mobLevel)
    if not (questLevel and mobLevel) then return true end
    return questLevel - mobLevel <= L.GREY_UNDER
end
-- QUEST-28a: a quest whose kills pay him nothing at a level (the lowest level of a mob to kill, for an item every mob
-- that drops it; the objectives not done only), never one done or ready to turn in, a profession or class quest: its
-- objective {name, low}, else nil. `e`: its log entry, if he holds it.
function L.greyOf(id, level, e)
    local q = FS.ask('Quest data', 'quest', id)
    if not q or q.sk or (q.c or 0) ~= 0 then return nil end
    if e then
        if e.complete or e.failed then return nil end
        if #(e.objs or {}) > 0 then
            local ready = true
            for _, o in ipairs(e.objs) do if not o.done then ready = false end end
            if ready then return nil end
        end
    end
    for _, o in ipairs(FS.ask('Quest data', 'objectives', id) or {}) do
        local low = o.lvlMin or o.lvl
        if (o.kind == 'monster' or o.kind == 'item') and not o.objects and low and L.isFight(q.l, low)
                and not (e and FS.ask('Quests', 'objectiveDone', id, o.name) == true) and not L.pays(low, level, o.elite) then
            return {name = o.name, low = low}
        end
    end
    return nil
end
-- QUEST-28c (12-01: Hogger, planned at 16 from an older save, picked up at 17 and at once offered to abandon): a quest
-- of the plan whose kills pay him nothing at his level now is left out of it (its steps count as done), just as Quests
-- offers to let it go once he holds it. Weighed once a quest and level (again when his log changes).
local greyMemo = {}
L:listen('Quests.logChanged', function() greyMemo = {} end)
-- QUEST-28e (12-09, The State of the Mines out at 18, its Kobold Diggers paying nothing, and Moonbrook Espionage and
-- Explosive Consultation with it: "are the follow ups apropriate level and experience for us? then yes we keep it and do
-- it and pick it up"): a quest whose kills pay him nothing is kept, in the plan (QUEST-28c) and in his log (QUEST-28a),
-- when a next step of it is one of the right level and experience for him: not done, offered within L.OPENS_ABOVE
-- levels, at most L.OPENS_BELOW levels under him, its kills paying him; a dungeon's or a class quest never counts
-- (JOURNEY-01e, QUEST-29k). Its own next steps only (the quest data's next in its chain, and the quests of the plan that
-- need it first, QUEST-28d's): a chain of quests paying nothing to reach one far down never counts (Kobold Camp Cleanup
-- at 9). The app plans by the same test (forever/squire_journey.py, opens_for_me).
L.OPENS_BELOW = 5          -- QUEST-15a: "at most i would do is 5 levels below where i am"
L.OPENS_ABOVE = 3          -- a next step he can take within 3 levels (JOURNEY-34a's)
local opensRev, opensStamp
local function nextSteps(id)
    if opensStamp ~= stamp or not opensRev then
        opensRev, opensStamp = {}, stamp
        for _, s in ipairs(load() or {}) do
            local q = tonumber(s.q)
            local need = q and needOf(q)
            if need then
                for _, list in ipairs({need.p1, need.pg}) do
                    for _, pre in ipairs(list) do
                        pre = tonumber(pre)
                        if pre then opensRev[pre] = opensRev[pre] or {}; opensRev[pre][q] = true end
                    end
                end
            end
        end
    end
    local out = {}
    for q in pairs(opensRev[id] or {}) do out[q] = true end
    local d = FS.ask('Quest data', 'quest', id)
    local nx = d and d.nx
    for _, q in ipairs(type(nx) == 'table' and nx or {nx}) do
        q = tonumber(q)
        if q then out[q] = true end
    end
    return out
end
function L.opens(id, level)
    id, level = tonumber(id), tonumber(level)
    if not (id and level) then return false end
    for f in pairs(nextSteps(id)) do
        local e = not done(f) and not L.isPvp(f) and FS.ask('Quest data', 'quest', f)
        if e then
            local el = (tonumber(e.l) or 0) > 0 and tonumber(e.l) or level
            if (tonumber(e.c) or 0) == 0 and not FS.ask('Quest data', 'dungeonOf', f)
                    and (tonumber(e.r) or 0) <= level + L.OPENS_ABOVE and level - el <= L.OPENS_BELOW
                    and not L.greyOf(f, level) then
                return true
            end
        end
    end
    return false
end
function L.greyNow(id, level)
    id = tonumber(id)
    level = level or tonumber((FS.ask('Characters', 'me') or {}).level)      -- OTHER-11k: a pass gives it
    if not (id and level) then return nil end
    local byLevel = greyMemo[level]
    if not byLevel then byLevel = {}; greyMemo[level] = byLevel end
    local v = byLevel[id]
    if v == nil then
        v = L.greyOf(id, level, FS.ask('Quests', 'quest', id)) or false
        if v and L.opens(id, level) then v = false end                      -- QUEST-28e: kept for what it opens
        byLevel[id] = v
    end
    return v or nil
end
-- QUEST-28a: the quests in his log whose kills pay him nothing. Each {id, title, why}: Quests offers them to let go on
-- its own rows, his press decides.
function L.letGo()
    local me = FS.ask('Characters', 'me') or {}
    local level = tonumber(me.level)
    local out = {}
    if not level then return out end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local g = L.greyOf(e.id, level, e)
        if g and not L.opens(e.id, level) then                                 -- QUEST-28e: kept for what it opens
            out[#out + 1] = {id = e.id, title = e.title,
                why = string.format('its kills pay you nothing: %s (level %d; your kills pay from level %d)',
                                    tostring(g.name), g.low, level - L.GREY_UNDER)}
        end
    end
    return out
end
L:answer('letGo', L.letGo)
L:answer('opens', function(id, level) return L.opens(id, level) end)                    -- QUEST-15j

------------------------------------------------------------------------------------- QUEST-20a: the tracked quest
-- While the lead is a quest's objective of the journey, that quest is the game's tracked quest (its own area and
-- marker show), unless a trip of ours is running (Shortest Path would start a journey of its own to it); at a pickup,
-- a turn-in or anything else, the game tracks no quest of ours.
function L.untrack()
    if not tracked then return end
    if FS.game.trackedQuest() == tracked then FS.game.trackQuest(0) end
    tracked = nil
end
-- QUEST-20a retired (11-30: "get rid of the wow blue quest area stuff since we are doing our own"): the addon never
-- makes a quest the game's tracked one (its blue area and marker); one it made before goes back.
function L.track()
    if true then return L.untrack() end
    local want
    if FS.ask('Director', 'mode') == 'Leveling' and not FS.ask('Trips', 'trip') then
        local r = FS.ask('Director', 'leading')
        local n = r and r.owner == 'Leveling' and tonumber(tostring(r.key or ''):match('^step(%d+)$'))
        local s = n and steps and steps[n]
        if s and s.kind == 'obj' and inLog(tonumber(s.q)) then want = tonumber(s.q) end
    end
    if not want then return L.untrack() end
    if FS.game.trackedQuest() ~= want then FS.game.trackQuest(want) end
    tracked = want
end

------------------------------------------------------------------------------------------- JOURNEY-01b: the plan log
-- The planned minutes and the steps of one level of the journey: from its first step at that level (the journey's
-- start for the level it began at) to its last.
function L.levelPlan(level)
    local first, last
    local nDone, nCross, total = 0, 0, 0
    for _, s in ipairs(load() or {}) do
        if tonumber(s.lvl) == level then
            first, last = first or s.at, s.at
            total = total + 1
            if s.q and crossed()[tonumber(s.q)] then nCross = nCross + 1
            elseif L.stepDone(s) then nDone = nDone + 1 end
        end
    end
    if not first then return nil end
    if journey and journey.from and journey.from.level == level then first = 0 end
    return {planned = round(((last or 0) - first) / 60), done = nDone, crossed = nCross, total = total}
end
-- A level's start: its played seconds, kept once a level (the first journey loaded mid-level starts it then).
local function levelStart()
    local s = mine()
    local me = FS.ask('Characters', 'me') or {}
    if not (s and me.level) then return nil end
    if type(s.levelStart) ~= 'table' or s.levelStart.level ~= me.level then
        s.levelStart = {level = me.level, played = FS.ask('Pace', 'played') or 0, at = FS.game.time(), stamp = stamp}
    end
    return s.levelStart
end
-- At a level up: the level just left against what the plan said, the last L.LOG_KEEP kept.
function L.logLevel(newLevel)
    local s = mine()
    local st = s and s.levelStart
    if not (st and st.level and newLevel and newLevel > st.level) then levelStart(); return end
    load()
    local p = L.levelPlan(st.level) or {}
    s.planLog = type(s.planLog) == 'table' and s.planLog or {}
    table.insert(s.planLog, {level = st.level, took = round(((FS.ask('Pace', 'played') or 0) - (st.played or 0)) / 60),
                             planned = p.planned, done = p.done, crossed = p.crossed, total = p.total, stamp = stamp,
                             at = FS.game.time()})
    while #s.planLog > L.LOG_KEEP do table.remove(s.planLog, 1) end
    s.levelStart = nil
    levelStart()
end
-- "Level 20: planned 79 min, took 52; 9 done, 2 crossed off of 12", the newest first.
function L.logLines()
    local out = {}
    local log = (mine() or {}).planLog or {}
    for i = #log, 1, -1 do
        local e = log[i]
        out[#out + 1] = string.format('Level %d: planned %s min, took %d; %d done, %d crossed off of %d', e.level or 0,
            e.planned and tostring(e.planned) or '?', e.took or 0, e.done or 0, e.crossed or 0, e.total or 0)
    end
    return out
end
L:answer('planLog', L.logLines)

------------------------------------------------------------------------------- JOURNEY-13: prices for the compiler
-- The flight map's prices from where he stands to each flight he can take ('From>To' = copper), for every character.
function L.notePrices()
    local t = FS.game.taxiPrices()
    if not (t and t.current) then return end
    local a = account()
    a.flightCosts = type(a.flightCosts) == 'table' and a.flightCosts or {}
    for to, copper in pairs(t.prices or {}) do
        if tonumber(copper) and copper > 0 then a.flightCosts[t.current .. '>' .. to] = copper end
    end
end
-- A teleport's rune: its vendor's price, for each teleport he knows.
function L.noteRunes()
    local a = account()
    a.runes = type(a.runes) == 'table' and a.runes or {}
    local book = FS.ask('Characters', 'spells') or {}
    for _, id in pairs(book.ids or {}) do
        local t = FS.ask('Route data', 'teleport', id)
        local rune = t and t.reagent
        if rune then
            local p = FS.ask('World', 'vendorPrice', rune)
            if p and p.unit then a.runes[rune] = p.unit end
        end
    end
end

------------------------------------------------------------------------------------------------- the next journey
-- A new journey is asked when there is none, when every step is done, when only L.FEW_STEPS are left, or when he has
-- reached the last level it was made for. One ask a level (and journey), so a missing app never loops.
-- JOURNEY-10a (11-30 later: "so do we really need to sync after every level then if we have the whole plan?"; his pick:
-- only when needed): a level up alone asks nothing; the plan reaches up to five levels ahead and follows its zone's
-- chains, and the quests a new level opens are picked up as he passes their givers (QUEST-32, 34).
L.FEW_STEPS = 3
L.LEFT_LOOK = 12              -- JOURNEY-10c: the steps looked at for the doable ones left
function L.needsJourney()
    local me = FS.ask('Characters', 'me') or {}
    local level = me.level
    if not load() then return true, 'no journey for this character yet' end
    local to = tonumber(journey.to)
    if level and to and level >= to then return true, 'the plan reached level ' .. to end
    -- JOURNEY-30: a quest he put off as too hard reached its level after this plan was made: a plan with it
    local from = tonumber(type(journey.from) == 'table' and journey.from.level) or 0
    for id, n in pairs(FS.ask('Director', 'hardBack') or {}) do
        if tonumber(n) and tonumber(n) > from then return true, 'quest ' .. tostring(id) .. ' is back at level ' .. n end
    end
    -- JOURNEY-33b: a zone he put off as too hard reached its level after this plan was made: a plan with it
    L.skips()
    local sb = mine()
    local back = sb and type(sb.zoneBack) == 'table' and sb.zoneBack or nil
    for map, b in pairs(back or {}) do
        local til = type(b) == 'table' and tonumber(b.til)
        if til and til > from then return true, tostring(b.zone or 'a zone') .. ' is back at level ' .. til end
        if not til or til + 5 < (tonumber(level) or 0) then back[map] = nil end
    end
    local aside, asideKey = L.asideWhy()                                          -- JOURNEY-30d
    if aside then return true, aside, asideKey end
    -- JOURNEY-18a (12-01: "i was not in elywnn forest when that plan was made"; "the desktop app always thinks i'm one
    -- level lower"): a plan made from an older save than the game had when it came in (the app's own button plans from
    -- his last /reload) is judged once, at its first load: made at a lower level than his, or from another zone
    local stale = L.staleWhy()
    if stale then return true, stale end
    local old = L.routeOld(journey, mine())                                      -- JOURNEY-10e
    if old then return true, old end
    -- JOURNEY-33: the zone he picked to finish opens more at a level this plan ends before (Duskwood's Mor'Ladim at 28)
    local fz = L.focusOpens(level)
    if fz then return true, fz end
    -- JOURNEY-10b (12-02, his plan from level 20 in Duskwood still leading at 23 in Westfall, its last step done and no
    -- new one asked: "we need warnings that the plan is running out and that we need to do a New leveling path from here
    -- on the big todo button"): only the steps he can do count; a greyed one (its giver marked not here, his log full)
    -- is no step left
    -- JOURNEY-10c (12-02, "i'm stuck in a loop constantly sync 1 of 2 and 2 of 2 for a new leveling route": the next
    -- four steps held one greyed, so every new plan read as "3 steps left" and asked again): the doable steps are
    -- counted over a longer look, and a plan that came in short is the app's best from here, asked again only once a
    -- step of it is done
    local left = 0
    for _, s in ipairs(L.next(L.LEFT_LOOK)) do
        if not s.wait then left = left + 1 end
        if left > L.FEW_STEPS then break end
    end
    local me2 = mine()
    if me2 then
        if me2.leftStamp ~= stamp then me2.leftStamp, me2.leftFirst = stamp, left end
        if left >= (tonumber(me2.leftFirst) or 0) then return false end
    end
    if left == 0 then return true, 'every step of the plan is done' end
    if left <= L.FEW_STEPS and #(steps or {}) > 2 * L.FEW_STEPS then
        return true, string.format('the plan is running out: %d %s left', left, left == 1 and 'step' or 'steps')
    end
    return false
end
-- JOURNEY-30d (12-15, Grimsby at 28 in the Wetlands, Death to the Dragonmaw and Forced Disarmament put off to 30 on a
-- plan made at 28 that counted on them: "i'm running out of quests i can do solo in wetlands i've said i couldn't do the
-- quests here by right clicking... when is it going to move me out of wetlands"; and at the Intrepid Strongbox Key of
-- Lifting the Curse, which that plan had at 29: "i'm literlally right next to a qeust and it has NO IDEA"): a quest he
-- sets aside after the plan was made (a step of it not done that the plan does under the level he picked, or any step
-- of a quest he dropped) makes the plan one his levels no longer follow: a new one is asked from where he stands, which
-- leaves the quest out (JOURNEY-30) and fills his levels from what is left. Once a quest and its mark: a plan that comes
-- in still holding it is the app's best, never asked again for it.
function L.asideWhy()
    local e, s0 = editsNow(), mine()
    if not (e and s0) then return nil end
    local asked = type(s0.asideAsked) == 'table' and s0.asideAsked or {}
    local c
    for _, s in ipairs(load() or {}) do
        local q = tonumber(s.q)
        if q and s.kind ~= 'travel' then
            local n = tonumber(editOf(e.tooHard, q))
            local mark = (editOf(e.dropped, q) and 'drop') or (n and editsLevel < n and (tonumber(s.lvl) or 0) < n and n)
            local key = mark and (q .. ':' .. tostring(mark)) or nil
            local a = key and asked[key]
            if key and (a == nil or a == tostring(stamp)) then          -- asked for an older plan: the app's best
                c = c or L.passCtx()
                if not doneOf(s, c) then
                    local t = tostring(s.title or ('quest ' .. q))
                    return mark == 'drop' and ('you dropped ' .. t .. ' after this plan was made')
                        or ('you put ' .. t .. ' off as too hard after this plan was made'), key
                end
            end
        end
    end
    return nil
end
L.FRESH_SAVE = 900            -- JOURNEY-18b: s between the save the app read and its plan for the save to be a Sync's
-- JOURNEY-10e (12-11, after Lenna's Stranglethorn Vale walk was smoothed, JOURNEY-20e: "ok but then does that mean all our
-- journeys are old"; "yes"): a plan carries the app's route rules (forever/squire_journey.py ROUTE_RULES); one made under
-- older ones (none: before 12-11) is asked again from where he stands, once: a plan that comes in still older (an app
-- not updated) is kept, never asked again for these rules. A plan of no place (a test's, an app's of before 12-01) is not
-- judged. The plan for two asks the same (Party.lua P.check). 2 (12-13): JOURNEY-38a, 20g, quest items bought.
L.ROUTE = 4
L.ROUTE_WHY = "it was made before the planner's latest route fixes"
function L.routeOld(j, s)
    if type(j) ~= 'table' or type(j.from) ~= 'table' or not j.from.map or type(s) ~= 'table' then return nil end
    if (tonumber(j.route) or 0) >= L.ROUTE then return nil end
    local a = s.routeAsk
    if type(a) == 'table' and tonumber(a.route) == L.ROUTE and a.stamp ~= tostring(j.stamp) then return nil end
    return L.ROUTE_WHY
end
function L.routeAsked(j, s)
    if type(j) == 'table' and type(s) == 'table' then s.routeAsk = {route = L.ROUTE, stamp = tostring(j.stamp)} end
end
L:answer('routeOld', function(j, s) return L.routeOld(j, s) end)
L:answer('routeAsked', function(j, s) L.routeAsked(j, s); return true end)
function L.staleWhy()
    local s = mine()
    local f = type(journey) == 'table' and type(journey.from) == 'table' and journey.from or nil
    if not (s and f and f.map and stamp) then return nil end                     -- an older app's plan: not judged
    -- JOURNEY-18b (12-02, "i'm stuck in a loop constantly sync 1 of 2 and 2 of 2": Sync 1 in Dun Morogh, Sync 2 in
    -- Ironforge, every plan "from another zone"): a plan the app made from a save written just before it (a Sync's) is
    -- from where he asked; only an older save is judged by its zone
    local key = tostring(stamp) .. '|b'
    if s.judged ~= key then
        s.judged, s.stale = key, nil
        local me = FS.ask('Characters', 'me') or {}
        local here = FS.ask('Travel', 'here') or {}
        local where = tostring(f.zone or ('map ' .. tostring(f.map)))
        local fresh = tonumber(f.at) and tonumber(stamp) and tonumber(stamp) - tonumber(f.at) < L.FRESH_SAVE
        if tonumber(me.level) and tonumber(f.level) and tonumber(me.level) > tonumber(f.level) then
            s.stale = string.format('it was made from an older save (level %s, %s); you are level %s', tostring(f.level), where,
                tostring(me.level))
        elseif not fresh and here.map and tonumber(f.map) ~= tonumber(here.map) and tonumber(f.map) ~= tonumber(here.zmap)
                and not here.instance then
            s.stale = string.format('it was made from an older save (level %s, %s); you are in %s', tostring(f.level), where,
                tostring(here.zone or 'another zone'))
        end
        if s.stale then FS.game.say('This leveling path starts where you were, not where you are: ' .. s.stale
            .. '. A new one is asked from here: press the Quick button (Sync) to send it.') end
    end
    return s.stale
end
-- JOURNEY-33 (12-02: "i'd like to finish all of duskwood which includes killing Mor'Ladim"): the zone he picked to
-- finish, kept on this character (the app reads it for his plan and for the plan for two): {map, zone}.
function L.focus()
    local s = mine()
    local f = s and s.focus
    return type(f) == 'table' and tonumber(f.map) and f or nil
end
function L.setFocus(map, zone)
    local s = mine()
    if not s then return end
    if map then
        s.focus = {map = tonumber(map), zone = zone}
        FS.game.say('Finishing ' .. tostring(zone or 'this zone') .. ': every quest there is planned first, and the plan '
            .. 'comes back when a level opens more. Menu > Stop finishing ' .. tostring(zone or 'it') .. ' ends it.')
    else
        local was = s.focus
        s.focus = nil
        if was then FS.game.say('No longer finishing ' .. tostring(was.zone or 'that zone') .. '.') end
    end
    L:announce('focus')
end
-- The words a new plan is asked with once his level reaches what the plan said the zone opens at; nil otherwise.
function L.focusOpens(level, j)
    j = j or journey
    local f, mineF = type(j) == 'table' and j.focus, L.focus()
    local at = type(f) == 'table' and tonumber(f.next)
    if not (at and mineF and tonumber(f.map) == mineF.map and tonumber(level) and tonumber(level) >= at) then return nil end
    return tostring(f.zone or mineF.zone or 'your zone') .. ' opens more at level ' .. at
end
L:answer('focus', function() return L.focus() end)
L:answer('setFocus', function(map, zone) L.setFocus(map, zone); return true end)
L:answer('focusOpens', function(level, j) return L.focusOpens(level, j) end)
-- JOURNEY-33a (12-13, the Wetlands at 33 with Lenna: "we are stuck with you sending us to wetlands why do we not have
-- OPTIONS, there is nothing in wetlands"): a zone he picks to skip (the companion's Menu in Leveling or Party: "Skip this
-- zone: Wetlands", the zone he stands in) is no visit of his plan nor of the plan for two (either one's pick), and no
-- quest with a step there is planned; "Stop skipping Wetlands" takes it back. Each asks a new plan from where he stands.
-- Kept on this character: {[map] = zone} (a mark of before 12-16, till he takes it back) or {[map] = {zone, til}}.
-- JOURNEY-33b (12-16, Brightwell at 26 in Duskwood, its last quests 28 and 30: "change 'skip this zone' for 'come back to
-- this zone, too hard' and ask when i want to come back and give me an option for the level of the quests on average i
-- have to comple for the REST of the zone, not just the quests i have"): the Menu's "Come back to this zone, too hard:
-- Duskwood..." asks the level to come back at, as Too hard for now does for a quest (JOURNEY-30): his next three levels,
-- and the level the rest of the zone's quests average for him (Quest data's zoneLeft), marked so; the zone is skipped
-- (JOURNEY-33a) till that level. At it the mark goes, a chat line says the zone is back, and a new plan is asked (its
-- level reached after the plan was made, `zoneBack`). "Ready now: Duskwood" takes it back sooner.
function L.skipTil(v) return type(v) == 'table' and tonumber(v.til) or nil end
function L.skipName(v)
    if type(v) == 'table' then return tostring(v.zone or 'this zone') end
    return tostring(v or 'this zone')
end
function L.skips()
    local s = mine()
    local z = s and type(s.skipZones) == 'table' and s.skipZones or nil
    if not z then return {} end
    local lvl
    for map, v in pairs(z) do
        local til = L.skipTil(v)
        if til then
            lvl = lvl or tonumber((FS.ask('Characters', 'me') or {}).level) or 0
            if lvl >= til then                                                  -- JOURNEY-33b: back at its level
                z[map] = nil
                s.zoneBack = type(s.zoneBack) == 'table' and s.zoneBack or {}
                s.zoneBack[map] = {zone = L.skipName(v), til = til}
                FS.game.say(L.skipName(v) .. ', put off as too hard, is back in your plan at level ' .. til .. ' (JOURNEY-33b).')
                L:announce('focus')
            end
        end
    end
    return z
end
function L.setSkip(map, zone, on, til)
    local s = mine()
    map = tonumber(map)
    if not (s and map) then return end
    s.skipZones = type(s.skipZones) == 'table' and s.skipZones or {}
    local name = tostring(zone or (s.skipZones[map] and L.skipName(s.skipZones[map])) or 'this zone')
    til = tonumber(til)
    if on then
        s.skipZones[map] = til and {zone = name, til = til} or name
        if type(s.zoneBack) == 'table' then s.zoneBack[map] = nil end
        local f = L.focus()
        if f and f.map == map then s.focus = nil end                       -- no longer one to finish
        if til then
            FS.game.say('Too hard for now: ' .. name .. ' waits until level ' .. til .. '; no plan sends you there before '
                .. 'it (JOURNEY-33b). Menu > Ready now: ' .. name .. ' takes it back.')
        else
            FS.game.say('Skipping ' .. name .. ': no plan sends you there. Menu > Ready now: ' .. name .. ' takes it back.')
        end
    elseif s.skipZones[map] then
        s.skipZones[map] = nil
        FS.game.say(name .. ' is back in your plan.')
    end
    L:announce('focus')
end
-- JOURNEY-33b: the levels the Menu offers for a zone: {title = {lines}, levels = {{level, words}}}: his next three, then
-- the rest of the zone's level on average when higher (else the fourth), the average marked wherever it falls.
function L.zoneLevels(map, zone)
    local me = FS.ask('Characters', 'me') or {}
    local lvl = tonumber(me.level) or 1
    local who = FS.ask('Quests', 'whoNow')
    local edits = FS.ask('Director', 'planEdits')
    if type(who) == 'table' then
        local w = {}
        for k, v in pairs(who) do w[k] = v end
        w.dropped = type(edits) == 'table' and type(edits.dropped) == 'table' and edits.dropped or {}
        who = w
    end
    local left = type(who) == 'table' and FS.ask('Quest data', 'zoneLeft', map, who) or nil
    local avg = type(left) == 'table' and tonumber(left.avg) or nil
    local name = tostring(zone or 'this zone')
    local out = {}
    for n = lvl + 1, lvl + 3 do out[#out + 1] = n end
    out[#out + 1] = (avg and avg > lvl + 3) and avg or (lvl + 4)
    local levels = {}
    for _, n in ipairs(out) do
        levels[#levels + 1] = {level = n, words = 'Level ' .. n .. (n == avg and (' (the rest of ' .. name .. ', on average)') or '')}
    end
    local title = {'Come back to ' .. name .. ' at'}
    if left then
        title[2] = string.format('The rest of %s: %d %s, level %d on average (%d to %d)', name, left.n,
            left.n == 1 and 'quest' or 'quests', avg, left.lo, left.hi)
    else
        title[2] = 'No quest of ' .. name .. ' is left for you in the quest data'
    end
    return {title = title, levels = levels, left = left}
end
L:answer('skips', function() return L.skips() end)
L:answer('itemAside', function(q) return L.itemAside(q) end)                       -- QUEST-06t2
L:answer('setSkip', function(map, zone, on, til) L.setSkip(map, zone, on, til); return true end)
L:answer('zoneLevels', function(map, zone) return L.zoneLevels(map, zone) end)    -- JOURNEY-33b

-- JOURNEY-18a (12-01: "what we need to do is trigger a new levelling path from the ADDON in game that gives it my current
-- level and location"; "then it builds the new leveling path... and then i reload to get it"): asked from the companion's
-- menu; the Sync's first reload hands the app his level and place as they are now, the second brings the plan in.
function L.newPath()
    local s = mine()
    if not s then return end
    local me = FS.ask('Characters', 'me') or {}
    s.askedFor, s.askedWhy = tostring(me.level) .. '|asked|' .. tostring(FS.game.time()), 'you asked, from where you stand'
    s.askedAuto = nil                                                  -- JOURNEY-10c: his own ask is never taken back
    pcall(L.noteRunes)
    s.askedId = FS.link.request('journey', 'plan your leveling path from where you stand', 'Leveling', true)  -- QUEST-13y
    FS.game.say('A new leveling path from here: press the Quick button (Sync 1 of 2) to send your level and place to the app, '
        .. 'then Sync 2 of 2 once it has made it.')
end
L:answer('newPath', function() L.newPath(); return true end)

-- JOURNEY-01c (11-30: "there is nothing todo at level 2 in leveling mode": the app's answer was an error, unseen, and
-- the one ask a level was spent): the app's error is a row of its own, and the journey is asked again once the app is
-- a new version (an ask from before this read, its answer unknown, counts as failed).
function L.failed()
    local s = mine()
    if not s or load() then return nil end
    local a = s.askedId and FS.ask('Desktop link', 'answer', s.askedId)
    if type(a) == 'table' and a.error then return {why = tostring(a.error), app = a.app or 'old'} end
    if s.askedFor and not s.askedId then return {why = 'asked before the app said why', app = 'old'} end
    return nil
end
local function appVersion() return type(FS.fromApp) == 'table' and FS.fromApp.app or nil end
function L.check()
    if FS.ask('Director', 'mode') ~= 'Leveling' then return end
    local want, why, aside = L.needsJourney()
    if not want then
        -- JOURNEY-10c: a "running out" ask of ours, no longer wanted (a plan came in, or the count was wrong), is
        -- taken back so the Sync goes away; his own ask (Menu > New leveling path) stays
        local s = mine()
        local w = tostring(s and s.askedWhy or '')
        if s and s.askedId and (s.askedAuto or w:find('^the plan is running out') or w:find('^it was made from an older save')) then
            FS.link.withdraw(s.askedId)
            s.askedAuto = nil
        end
        return
    end
    local s = mine()
    local me = FS.ask('Characters', 'me') or {}
    local key = tostring(me.level) .. '|' .. tostring(stamp) .. (aside and ('|' .. aside) or '')
    local f = L.failed()
    local again = f and appVersion() and appVersion() ~= f.app
    if s.askedFor == key and not again then return end
    s.askedFor, s.askedWhy = key, why
    if aside then                                                                 -- JOURNEY-30d: once a quest and mark
        s.asideAsked = type(s.asideAsked) == 'table' and s.asideAsked or {}
        s.asideAsked[aside] = tostring(stamp)
    end
    if why == L.ROUTE_WHY then L.routeAsked(journey, s) end                     -- JOURNEY-10e: once
    pcall(L.noteRunes)                                   -- JOURNEY-13: the runes' prices go with the ask
    -- JOURNEY-10b: the To do leads with it (the Sync, its first row) and says why; a chat line once
    s.askedId = FS.link.request('journey', 'make a new leveling path from here (' .. why .. ')', 'Leveling')
    s.askedAuto = (why:find('^the plan is running out') or why:find('^it was made from an older save')
        or why == 'every step of the plan is done' or why == L.ROUTE_WHY or aside) and true or nil
    FS.game.say('New leveling path from here: ' .. why .. '. Press the Quick button (Sync 1 of 2) to send your level and place '
        .. 'to the app, then Sync 2 of 2 once it has made it.')
end

L:answer('debug', function()
    load()
    local nxt = L.next(1)[1]
    local a = account() or {}
    local priced = 0
    for _ in pairs(a.flightCosts or {}) do priced = priced + 1 end
    return {stamp = stamp, steps = steps and #steps or 0, next = nxt and (nxt.n .. ' ' .. nxt.kind .. ' ' .. tostring(nxt.title)),
            from = journey and journey.from, to = journey and journey.to, asked = (mine() or {}).askedFor,
            askedWhy = (mine() or {}).askedWhy, askedId = (mine() or {}).askedId, failed = L.failed(), tracked = tracked, aim = aim and (aim.key .. ' ' .. aim.spot) or nil,
            planLog = L.logLines(), pricesRecorded = priced, runes = a.runes,
            travel = journey and journey.travel, pace = journey and journey.pace, dungeon = journey and journey.dungeon,
            stories = journey and journey.stories, skipped = journey and journey.skipped and #journey.skipped or 0}
end)

------------------------------------------------------------------------------------------------------------ events
-- A quest lost (abandoned, failed away) crosses its steps off; what the game said changes which steps are done, and the
-- Director asks for the steps again when the list is built.
local function changed()
    L:announce('steps')
    L.check()
end
L:listen('Quests.removed', function(id)
    -- QUEST-25a: a timed quest whose time ran out is taken again, never crossed off (given up, it is)
    if not done(id) and not FS.ask('Quests', 'retry', id) then crossed()[tonumber(id)] = true end
    changed()
end)
L:listen('Quests.gaveUp', function(id) crossed()[tonumber(id)] = true; changed() end)
for _, e in ipairs({'Quests.logChanged', 'Quests.turnedIn', 'Quests.doneChanged', 'Director.mode', 'Core.ready',
                    'Quests.marks', 'Party.friendShort',                          -- QUEST-40j: her counts hold his turn-ins
                    'Travel.learned',                                    -- JOURNEY-16a: a flight path step done at once
                    'Director.planEdited'}) do                           -- JOURNEY-30d: his Too hard asks a new plan
    L:listen(e, changed)
end
-- A travel step is done on its map: a new zone is looked at once Travel has read where he is.
L:listen('ZONE_CHANGED_NEW_AREA', function() L:after(1, changed, 'new zone') end)
-- QUEST-36: a loot step for an item that starts a quest is done once the item is in the bags; the bags are looked at
-- only while such a step is among the next ones, and the steps move on only when that item's count says so
local lootSeen
L:listen('Characters.bags', function()
    local want
    for _, st in ipairs(L.next(3)) do if st.startItem then want = st; break end end
    if not want then lootSeen = nil; return end
    local n = tonumber(FS.ask('Characters', 'count', tonumber(want.startItem) or want.startItem, 'bags')) or 0
    local k = tostring(want.startItem) .. ':' .. (n > 0 and '1' or '0')
    if k ~= lootSeen then
        local first = lootSeen == nil
        lootSeen = k
        if not first or n > 0 then changed() end
    end
end)
L:listen('Characters.levelUp', function(level)
    pcall(L.logLevel, tonumber(level))                   -- JOURNEY-01b
    changed()
end)
L:listen('Core.ready', function() levelStart() end)
L:listen('TAXIMAP_OPENED', function()
    changed()
    L:after(L.PRICES_DELAY, L.notePrices, 'flight prices')    -- JOURNEY-13
end)
L:listen('Director.list', L.track)                         -- QUEST-20a
L:listen('Trips.started', L.track)
L:listen('Trips.ended', L.track)
-- QUEST-20b: within 40 yd of the spot the leading objective points at, it counts as reached and the next leads.
-- ROUTE-25: indoors or out, a mark made or removed: where the steps lead changes
L:listen('Way in.changed', function() classAt = -1e9; L:announce('steps', 'aim') end)     -- ROUTE-25b: the class row too
L:listen('Travel.moved', function()
    for _, which in ipairs({'aim', 'party'}) do                                       -- QUEST-20d: Party's too
        local a = which == 'aim' and aim or partyAim
        local d = a and FS.ask('Travel', 'yards', a.place)
        if d and d <= L.SWEEP_REACH then
            visited[a.key] = visited[a.key] or {}
            visited[a.key][a.spot] = true
            if which == 'aim' then aim = nil else partyAim = nil end
            L:announce('steps', 'aim')      -- OTHER-11u: only where a step points moved (the quests on the way did not)
        end
    end
end)
-- UI-67d: as he walks, his list is drawn again when the objectives whose spawns are where he stands change (looked at
-- every L.NEAR_KEEP seconds while he moves; nothing drawn while they stay the same)
local nearSig, nearAt = '', -1e9
L:listen('Travel.moved', function()
    if FS.ask('Director', 'mode') ~= 'Leveling' then return end
    local t = FS.game.now()
    if t - nearAt < L.NEAR_KEEP then return end
    nearAt = t
    local keys = {}
    for _, s in ipairs(L.onTheWay(L.next(L:setting('showSteps')))) do if s.near then keys[#keys + 1] = tostring(s.n) end end
    local sig = table.concat(keys, ',')
    if sig ~= nearSig then nearSig = sig; L:announce('steps') end
end)
L.def.off = function() L.untrack() end
