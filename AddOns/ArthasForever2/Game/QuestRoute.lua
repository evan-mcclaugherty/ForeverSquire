-- QUEST-01: this router (with Rules/Quest.lua, Game/QuestTalk.lua and the companion) replaces RestedXP; its bag keep is the route's (QUEST-01a, Game/Hold.lua).
-- QuestRoute: the router, step one (RULES.md QUEST-07a..07c, QUEST-17d; 11-24: "go" for Q3). The quests he can take now
-- from the givers on the map he is on (Find's list, QUEST-06f) are weighed by their experience a minute (QUEST-07b):
--   experience  QuestieDB's, times what turn-ins paid at that level gap (the pace log; QUEST-07b), plus its kills' (QUEST-07h);
--   minutes     the walk giver -> objectives -> turn-in at R.RUN yd/s, the kills at his own seconds a kill and recovery
--               at that level gap (the pace log; else R.KILL and R.REST), an item at R.ITEM_KILLS kills, an object at
--               R.OBJECT s; counts not read yet R.KILLS or R.ITEMS; an elite's kill R.ELITE times until his elites are known.
-- The route takes (QUEST-07c) a quest at half the middle rate or better, in story mode every step of a story no
-- character has finished (story mode), and every dungeon quest; the rest are skipped with their reason. The
-- result is the fact 'questRoute' (this character): the rule turns its picks into "Pick up" rows (Rules/Quest.lua) and
-- QuestTalk accepts them. Worked out on a new map, a new level, a change of the log or of the quests done; never in
-- combat. Its numbers and reasons are in Send debug.
local _, NS = ...
local G = NS.Game
local R = {}
NS.QuestRoute = R
NS.Store.KINDS.questRoute = 'character'
NS.Store.KINDS.questLater = 'character'   -- QUEST-26k: {[quest id] = the trip's level}: picked up on the way, its work saved
NS.Store.KINDS.questNext = 'character'
NS.Store.KINDS.questSession = 'character'  -- QUEST-12a: {start (server seconds), minutes}     -- QUEST-07g: {at, level, from, here = his map's hour, maps = {best first}}

R.RUN = 7                   -- yd a second (ours)
R.KILL, R.REST = 25, 10     -- seconds a kill and after it, until the pace log knows (ours)
R.ITEM_KILLS = 1.5          -- kills an item asked for (ours)
R.OBJECT = 10               -- seconds an object (ours)
R.KILLS, R.ITEMS = 8, 6     -- an objective's count before it is read (ours)
R.ELITE = 3                 -- an elite's kill, times (ours)
R.SHARE = 0.5               -- of the middle rate (ours)
R.FAR_MAP = 180             -- seconds for a place on another map when Shortest Path has no time for it (ours)
-- QUEST-07b (11-24, his Stormwind report: "Business in Auberdine" and "Tinkmaster Overspark" picked up in the city for
-- their few minutes, their turn-ins in Darkshore and Ironforge never counted): a place on another map costs the trip there
local function trip(p)
    local s = NS.Route and NS.Route.seconds and p and p.map and NS.Route.seconds({map = p.map, x = p.x, y = p.y})
    return (type(s) == 'number' and s > 0) and s or R.FAR_MAP
end
R.DELAY = 2
R.KEEP = 40                 -- quests kept a list (ours)
R.MODES = {'auto', 'story', 'speed'}

function R.mode(char)
    local s = NS.store and NS.store:get('settings', char or G.charKey())
    local m = type(s) == 'table' and s.questMode or nil
    return (m == 'story' or m == 'speed') and m or 'auto'
end
function R.cycleMode()
    local cur = R.mode()
    local nextMode = cur == 'auto' and 'story' or (cur == 'story' and 'speed' or 'auto')
    if NS.UI and NS.UI.setSetting then NS.UI.setSetting(G.charKey(), 'questMode', nextMode ~= 'auto' and nextMode or nil) end
    R.soon(0.1)
    return nextMode
end

local cache = {}
local function loc(p)
    if not (p and p.map and p.x and p.y) then return nil end
    local k = tostring(p.map) .. ':' .. tostring(p.x) .. ':' .. tostring(p.y)
    local v = cache[k]
    if v == nil then
        local w = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate({map = p.map, x = p.x, y = p.y})
        v = (w and w.wx) and w or false
        cache[k] = v
    end
    return v or nil
end
local function yards(a, b)
    local A, B = loc(a), loc(b)
    if not (A and B and NS.Pos) then return nil end
    return NS.Pos.distance(A, B)
end
local function nearest(from, spots)
    local best, bd
    for _, s in ipairs(spots or {}) do
        local d = yards(from, s)
        if d and (not bd or d < bd) then best, bd = s, d end
    end
    return best, bd
end

-- QUEST-13g: the two play together (QUEST-13b) and his partner is in his party now.
function R.partnered()
    local st = NS.store
    if not st then return false end
    local me = G.charKey()
    local pp, p = st:get('partnerPlan', me), st:get('partner', me)
    if not (type(pp) == 'table' and pp.mode == 'together' and type(p) == 'table' and p.name) then return false end
    return (NS.Partner and NS.Partner.inParty and NS.Partner.inParty(p.name)) and true or false
end

-- Seconds a kill (and its recovery) at a level gap: his own, else ours; QUEST-13g: partnered, the two's own once
-- measured.
function R.killSecs(gap, elite, party)
    local P = NS.Pace
    local p = P and P.paceAt and ((party and P.paceAt(gap, elite, true)) or P.paceAt(gap, elite))
    if p then return p.secsPerKill + p.restPerKill end
    return (R.KILL + R.REST) * (elite and R.ELITE or 1)
end

-- {mins, xp (the turn-in's and the kills'), elite, kills, the turn-in's xp, the kills' xp} for a quest from its giver's place.
-- QUEST-07h: each kill pays what his own kills paid at his level against a mob that level (a monster objective's own
-- level and elite, else the quest's), the rested bonus out; none until measured.
function R.estimate(q, giver, level)
    local QD = NS.QData
    local P = NS.Pace
    local secs, walk, at, kills, killXp = 0, 0, giver, 0, 0
    local elite = QD.elite(q.id) and true or false
    local gap = (q.l or level) - level
    local party = R.partnered()                                                    -- QUEST-13g
    local function perKill(g, e)
        if not (P and P.killXpAt) then return 0 end
        return (party and P.killXpAt(level, g, e, true)) or P.killXpAt(level, g, e) or 0
    end
    for _, c in ipairs(QD.candidates(q)) do
        local s, d = nearest(at, c.spots)
        if d then walk, at = walk + d, s else secs = secs + trip(c.spots and c.spots[1]); at = c.spots and c.spots[1] or at end
        if c.kind == 'monster' then
            local g, e = c.lvl and (c.lvl - level) or gap, c.elite or elite
            secs, kills = secs + R.KILLS * R.killSecs(g, e, party), kills + R.KILLS
            killXp = killXp + R.KILLS * perKill(g, e)
        elseif c.kind == 'item' then
            secs, kills = secs + R.ITEMS * R.ITEM_KILLS * R.killSecs(gap, elite, party), kills + R.ITEMS * R.ITEM_KILLS
            killXp = killXp + R.ITEMS * R.ITEM_KILLS * perKill(gap, elite)
        elseif c.kind == 'object' then secs = secs + R.ITEMS * R.OBJECT end
    end
    local fin
    local npc = q.fn and q.fn[1]
    if npc and NS.Find and NS.Find.npcPlace then fin = NS.Find.npcPlace(npc) end
    local d = fin and yards(at, fin)
    if d then walk = walk + d elseif fin then secs = secs + trip(fin) end
    secs = secs + walk / R.RUN
    local gapUnder = level - (q.l or level)
    local factor = 1
    if P and P.factorAt and gapUnder > 0 then factor = P.factorAt(gapUnder) or 0 end  -- QUEST-07b: never assumed full
    local base = tonumber(q.x) or 0
    if base <= 0 then                                -- QuestieDB has none: what a turn-in of it paid, on any character
        base, factor = P and P.questXp and P.questXp(q.id) or 0, 1
    end
    local qxp, kxp = math.floor(base * factor + 0.5), math.floor(killXp + 0.5)
    return math.max(0.5, secs / 60), qxp + kxp, elite, kills, qxp, kxp
end

-- QUEST-28 (11-25: "i only get experience for kills 5 levels below me, so only level 9 and up"): whether a kill of a mob
-- this level pays him experience: his own kills measured at his level and that gap say so; else at most R.GREY_UNDER under.
R.GREY_UNDER = 5
function R.paysXp(mobLevel, level, elite)
    mobLevel = tonumber(mobLevel)
    if not (mobLevel and level) then return true end
    local P = NS.Pace
    local t = P and P.killTable and P.killTable()
    local e = t and t[level .. '|' .. (mobLevel - level) .. '|' .. (elite and 'e' or 'n')]
    if type(e) == 'table' and (e.k or 0) >= (P.PACE_MIN or 1) then return (e.x or 0) > 0 end
    return level - mobLevel <= R.GREY_UNDER
end
-- QUEST-28: the first objective of a quest whose kills pay him nothing ({name, lvl}), else nil. lq: his log's entry
-- (only the objectives not done count).
function R.greyKills(q, level, lq)
    local QD = NS.QData
    if not (q and level) then return nil end
    local list
    if lq then
        list = {}
        for _, o in ipairs(QD.locate(lq, NS.Find and NS.Find.npcPlace).objectives or {}) do
            if not o.done then list[#list + 1] = {kind = o.ckind, name = o.target or o.name, lvlMax = o.lvlMax, lvlMin = o.lvlMin} end
        end
    else
        list = QD.candidates(q)
    end
    for _, c in ipairs(list) do
        -- (11-25: "minimmum low end level should be max 5 levels below me so i get credit for every kill"): its lowest level
        local low = c.lvlMin or c.lvlMax
        if (c.kind == 'monster' or c.kind == 'item') and low and not c.objects and not R.paysXp(low, level, c.elite) then
            return {name = c.name, lvl = low}
        end
    end
    return nil
end

-- QUEST-07j: the work an objective takes (seconds): kills at his pace, an item's kills, an object's clicks.
function R.workSecs(kind, count, gap, elite, party)
    if kind == 'monster' then return count * R.killSecs(gap, elite, party) end
    if kind == 'item' then return count * R.ITEM_KILLS * R.killSecs(gap, elite, party) end
    if kind == 'object' then return count * R.OBJECT end
    return 0
end
-- QUEST-07j: a quest's stops for the loop, in order: its pickup at `giver` (none for one in his log), each objective
-- left (its spots and the work), its turn-in. lq: his log's entry (its objectives' counts), else a quest to take.
function R.stopsOf(q, giver, level, lq)
    local QD = NS.QData
    local stops = {}
    local elite = QD.elite(q.id) and true or false
    local gap = (q.l or level) - level
    local party = R.partnered()
    local npcPlace = NS.Find and NS.Find.npcPlace
    if giver and giver.map then stops[#stops + 1] = {kind = 'pick', q = q.id, spots = {giver}, work = 0} end
    local L = QD.locate(lq or {id = q.id, objs = {}}, npcPlace)
    if lq then
        for _, o in ipairs(L.objectives or {}) do
            if not o.done then
                local left = math.max(1, (tonumber(o.need) or 1) - (tonumber(o.have) or 0))
                local bg = QD.background(o.spots or {})                                         -- QUEST-27a: no stop
                stops[#stops + 1] = {kind = 'obj', q = q.id, spots = (not bg) and o.spots or {},
                    work = R.workSecs(o.kind, left, gap, elite, party)}
            end
        end
    else
        for _, c in ipairs(QD.candidates(q)) do
            local count = (c.kind == 'monster' and R.KILLS) or ((c.kind == 'item' or c.kind == 'object') and R.ITEMS) or 0
            stops[#stops + 1] = {kind = 'obj', q = q.id, spots = (not QD.background(c.spots or {})) and c.spots or {},   -- QUEST-27a
                work = R.workSecs(c.kind, count, c.lvl and (c.lvl - level) or gap, c.elite or elite, party)}
        end
    end
    if #(L.turnIn or {}) > 0 then stops[#stops + 1] = {kind = 'turn', q = q.id, spots = L.turnIn, work = 0} end
    return stops
end

local function doneByAnyone()
    local out = {}
    for _, rec in pairs(NS.QuestsDone and NS.QuestsDone.all() or {}) do
        for _, id in ipairs(type(rec) == 'table' and type(rec.ids) == 'table' and rec.ids or {}) do out[id] = true end
    end
    return out
end

-- QUEST-09, QUEST-09a: a dungeon is ready when every one of its quests he can gather now is in his log (at least one): open to
-- him now (race, class, level, its earlier steps done, as Find's list) and given by an NPC outside the dungeon; a quest
-- given inside it, or by an item, is no part of the gathering. "Best at" is the highest level of the quests he carries.
function R.gatherable(q, who, dungeonMap)
    local QD = NS.QData
    local w = {}
    for k, v in pairs(who or {}) do w[k] = v end
    w.inLog = {}                                                   -- carried ones are counted apart
    if (q.l or 0) > (w.level or 1) + 10 or not QD.available(q, w) then return false end      -- QUEST-07e
    for _, npc in ipairs(q.sn or {}) do
        local row = NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
        if row and row[4] and row[4] ~= dungeonMap then return true end
    end
    return false
end
-- QUEST-09b (11-24: "we were told to go to deadmines and we missed most of the defias brotherhood quests, that was not
-- 'ready'"): its quests' chains count, as on the Dungeons tab (Core/Dungeon.lua DD.state): a quest whose earlier step is
-- open now or in his log is still to gather. One pass gives the ready dungeons and the steps (and QuestieDB's breadcrumbs
-- to open dungeon quests) the route takes whatever they pay: {ready, steps = {[quest] = {dungeon, forTitle, n, of,
-- breadcrumb}}}. A dungeon quest grey to him, or past QUEST-07e's reach, holds nothing back.
function R.dungeonPass(level, done, inLog, who)
    local QD, DD = NS.QData, NS.DData
    local out = {ready = {}, steps = {}, waiting = {}}
    if not (QD and DD and DD.loaded()) then return out end
    who = who or (NS.DungeonRun and NS.DungeonRun.who and NS.DungeonRun.who())
        or (NS.Find and NS.Find.who and NS.Find.who()) or {level = level}
    who.level, who.done, who.inLog = level, done, inLog
    who.side = who.side or (NS.Find and NS.Find.side and NS.Find.side()) or nil
    local runs = NS.store and NS.store:get('dungeonRuns', G.charKey())
    for _, d in ipairs(DD.list()) do                                        -- QUEST-10a: the journal's, QuestieDB's with them
        if DD.isSide(d, who.side) then
            local carried, missing, best = 0, 0, 0
            for _, id in ipairs(DD.questIds(d.name)) do
                local q = QD.quest(id)
                local s = q and DD.state(d, id, who, nil)
                local inReach = q and (q.l or 0) <= level + 10 and level - (q.l or level) < R.GREY_GAP
                if s and s.kind == 'log' then
                    carried, best = carried + 1, math.max(best, q.l or 0)
                elseif s and inReach and s.kind == 'pick' then
                    missing = missing + 1
                    for _, b in ipairs(q.bc or {}) do                                   -- its breadcrumb, open now
                        local bq = QD.quest(b)
                        if bq and not done[b] and not inLog[b] and not out.steps[b] and QD.available(bq, who) then
                            out.steps[b] = {dungeon = d.name, forTitle = s.title, breadcrumb = true}
                        end
                    end
                elseif s and inReach and s.kind == 'step' and (s.step.kind == 'pick' or s.step.kind == 'log') then
                    missing = missing + 1
                    out.steps[s.step.id] = out.steps[s.step.id]
                        or {dungeon = d.name, forTitle = s.title, n = s.step.n, of = s.step.of}
                end
            end
            -- JOURNEY-08: a dungeon waiting: one of its quests in his log, what is still missing to fetch first
            if carried > 0 then
                out.waiting[#out.waiting + 1] = {name = d.name, carried = carried, missing = missing, best = best}
            end
            if carried > 0 and missing == 0 then
                local r = type(runs) == 'table' and runs[d.name] or nil
                out.ready[#out.ready + 1] = {area = d.area or d.name, name = d.name, carried = carried, best = best,
                    second = (type(r) == 'table' and (r.n or 0) > 0 and not r.inside) or nil}        -- QUEST-10f
            end
        end
    end
    table.sort(out.ready, function(a, b) if a.best ~= b.best then return a.best < b.best end return a.name < b.name end)
    return out
end
function R.dungeonsReady(level, done, inLog, who) return R.dungeonPass(level, done, inLog, who).ready end
-- The notice: once a dungeon becomes ready for this character, a line in chat (no sound: only the AFK alarm makes one; kept, so a reload never
-- says it again; said again only after it was not ready a while).
function R.announce(ready)
    if type(ArthasForever2DB) ~= 'table' then return end
    ArthasForever2DB.dungeonReadySaid = type(ArthasForever2DB.dungeonReadySaid) == 'table' and ArthasForever2DB.dungeonReadySaid or {}
    local said = ArthasForever2DB.dungeonReadySaid[G.charKey()] or {}
    local now = {}
    for _, d in ipairs(ready) do
        now[d.area] = true
        if not said[d.area] then
            G.say(tostring(d.name) .. ' is ready: all ' .. d.carried .. ' of its quests you can carry are in your log. Best at '
                .. d.best .. '.')
        end
    end
    ArthasForever2DB.dungeonReadySaid[G.charKey()] = now
end

-- QUEST-15, QUEST-15a: the quests in his log to let go: far below him, and, when the log cannot hold the route's picks,
-- ones the route would not take itself (under its bar, QUEST-07c), least worth a minute first, while a pick needing the
-- room is worth more. A quest in his log is priced on what is left of it. Never one ready to turn in, a story step, a
-- dungeon or a class quest.
-- QUEST-07c, QUEST-15a (11-24: "at most i would do is 5 levels below where i am"; "i want to do MY level quests or
-- lower"): the band the route picks from, and past which a quest in his log goes (was: 10 under, no top)
R.BELOW_MAX = 5             -- levels under him a quest may be
R.ABOVE_MAX = 0             -- levels over him a quest may be (dungeon quests apart: QUEST-09)
R.GREY_GAP = R.BELOW_MAX + 1
function R.left(e)                                                  -- the share of a quest still to do, by its counts
    local have, need = 0, 0
    for _, o in ipairs(type(e) == 'table' and e.objs or {}) do
        local n = tonumber(o.need) or 1
        need = need + n
        have = have + math.min(n, o.done and n or tonumber(o.have) or 0)
    end
    if need == 0 then return 1 end
    return math.max(0.1, (need - have) / need)
end
function R.drops(level, here, take, logMax, median)
    local QD = NS.QData
    local log = NS.store:get('quests', G.charKey())
    local go = NS.store:get('dungeonGo', G.charKey())
    local goChain = {}
    for id in pairs(type(go) == 'table' and go.chain or {}) do goChain[tonumber(id) or id] = true end
    local goals = R.repGoals()                                                     -- QUEST-14b
    local list, keep = {}, 0
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        keep = keep + 1
        local q = tonumber(e.id) and QD.quest(tonumber(e.id))
        local objsDone, skillObj = #(e.objs or {}) > 0, false
        for _, o in ipairs(e.objs or {}) do
            if not o.done and not (o.have and o.need and o.have >= o.need) then objsDone = false end
            if tostring(o.name or o.raw or ''):match('^[Rr]aise your .- skill to %d+') then skillObj = true end
        end
        -- QUEST-28a (11-25: "i really don't want to do quests where the actual killing itself of the quest rewards no
        -- experience"): one in his log whose kills pay nothing is offered to let go, a story step or a dungeon's too
        local grey = q and not (e.complete or objsDone or skillObj or (q.sk and q.sk ~= '') or (q.c or 0) ~= 0
            or R.repOf(q, goals) ~= nil) and R.greyKills(q, level, e) or nil
        local protected = not q or e.complete or objsDone or skillObj or (q.sk and q.sk ~= '')
            or (q.c or 0) ~= 0 or QD.dungeonOf(q.id) ~= nil or #QD.storiesOf(q.id) > 0
            or (NS.DData and NS.DData.ofQuest(q.id) ~= nil) or goChain[q.id]                     -- QUEST-10c
            or (R.lastSteps and R.lastSteps[q.id] ~= nil)                                       -- QUEST-09b
            or R.repOf(q, goals) ~= nil                                                       -- QUEST-14b
        if grey then
            list[#list + 1] = {id = q.id, title = q.n or e.title, lvl = q.l, rate = 0, grey = grey}
        elseif not protected then
            local mins, xp = R.estimate(q, here, level)
            mins = math.max(0.5, mins * R.left(e))
            list[#list + 1] = {id = q.id, title = q.n or e.title, lvl = q.l, rate = math.floor(xp / mins + 0.5)}
        end
    end
    local out, gone = {}, {}
    for _, d in ipairs(list) do
        if d.grey then                                                                            -- QUEST-28a
            d.why = 'its kills pay you nothing: ' .. tostring(d.grey.name) .. ' (level ' .. tostring(d.grey.lvl) .. ')'
            out[#out + 1] = d
            gone[d.id] = true
        elseif d.lvl and level - d.lvl >= R.GREY_GAP then
            d.why = 'you are ' .. (level - d.lvl) .. ' levels above it'
            out[#out + 1] = d
            gone[d.id] = true
        end
    end
    local picks = {}
    for _, t in ipairs(take or {}) do picks[#picks + 1] = t end
    local room = (tonumber(logMax) or 0) - (keep - #out)
    if tonumber(logMax) and #picks > room then
        table.sort(list, function(a, b) return a.rate < b.rate end)
        table.sort(picks, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
        local bar, p = R.SHARE * (tonumber(median) or 0), 1
        for _, d in ipairs(list) do
            if #picks <= room or not picks[p] then break end
            if not gone[d.id] and d.rate < bar and d.rate < (picks[p].rate or 0) then
                d.why = 'room in your log for ' .. tostring(picks[p].title) .. ' (' .. tostring(picks[p].rate)
                    .. ' XP a minute against ' .. d.rate .. ')'
                out[#out + 1] = d
                gone[d.id] = true
                room, p = room + 1, p + 1
            end
        end
    end
    return out
end

-- QUEST-17b, QUEST-17e: in story mode (Auto: a story no character has finished), side quests join the route only while
-- his projected level at the finale stays inside his full-experience window (Pace.fullWindow: measured, 0 before);
-- the side quests worth the least a minute go first, to a later trip. The projection: the experience of the route's
-- picks (dungeon quests apart: done later), his log's quests and the story's steps still to do, each quest's own and its
-- kills' (QUEST-07h: Pace.killXpAt, at his level), over each level's bar as the client gave it
-- (a level no character has seen counts the nearest lower one's, ours: never short of the finale).
function R.killXp(byGap, gap)
    if byGap[gap] then return byGap[gap] end
    local best, bd
    for g, x in pairs(byGap) do
        local dd = math.abs(g - gap)
        if not bd or dd < bd then best, bd = x, dd end
    end
    return best or 0
end
-- QUEST-26j (11-26: "had me run all the way back to pick up a quest i could have picked up when i was just here"): the
-- spots this trip stands at anyway: where he is, the givers of the picks it keeps, the hand-ins of his log's quests.
R.HUB_YARDS = 60
local function giverSpot(npc)
    local n = NS.QuestieData and NS.QuestieData.npcs and NS.QuestieData.npcs[npc]
    if type(n) ~= 'table' or not (n[4] and n[5] and n[6]) then return nil end
    return {map = n[4], x = n[5] / 100, y = n[6] / 100}
end
function R.hubSpots(here, logQuests, places)
    local A = NS.Arrow
    local out = {}
    local function add(p)
        if p and p.map and p.x and p.y then out[#out + 1] = (A and A.locate and A.locate(p)) or p end
    end
    if here and here.wx then out[#out + 1] = here end
    for _, p in ipairs(places or {}) do add(p) end
    local QD = NS.QData
    for _, lq in ipairs(logQuests or {}) do
        local q = QD and QD.quest(tonumber(lq.id) or -1)
        for _, npc in ipairs(q and q.fn or {}) do add(giverSpot(npc)) end
    end
    return out
end
function R.atHub(place, spots)
    if not (place and place.map and place.x) then return false end
    local A = NS.Arrow
    local p = (A and A.locate and A.locate(place)) or place
    for _, s in ipairs(spots or {}) do
        local d = NS.Pos.distance(p, s)
        if d and d <= R.HUB_YARDS then return true end
    end
    return false
end

-- QUEST-26k: the quests picked up on the way for this trip's level, their work saved: {[id] = true}; a list kept for
-- another level is over (he reached it, or the trip changed).
function R.laterFor(target)
    local l = NS.store:get('questLater', G.charKey())
    local out = {}
    for id, lv in pairs(type(l) == 'table' and l or {}) do
        if tonumber(lv) == tonumber(target) then out[tonumber(id)] = true end
    end
    return out
end
-- Kept: this trip's pick-only quests, and those saved before for the same level still in his log; written only when it
-- changes (a write re-plans).
function R.saveLater(take, target, log)
    local inLog = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do inLog[tonumber(e.id) or -1] = true end
    local new, n = {}, 0
    for _, t in ipairs(take) do if t.pickOnly and t.id then new[t.id] = target; n = n + 1 end end
    for id in pairs(R.laterFor(target)) do if inLog[id] and not new[id] then new[id] = target; n = n + 1 end end
    local old = NS.store:get('questLater', G.charKey())
    local same = type(old) == 'table'
    if same then
        for k, v in pairs(old) do if new[tonumber(k)] ~= v then same = false end end
        for k, v in pairs(new) do if old[k] ~= v then same = false end end
    else
        same = n == 0
    end
    if not same then NS.store:set('questLater', G.charKey(), n > 0 and new or {}) end
end

-- QUEST-26 (11-24: "i think we should 'quest until the next level'"; "5. yes ... include all turn ins"): out questing
-- alone, the picks are cut to what, with his log's quests at his level, covers the experience to the next level; short
-- of it with all of them, the kills that make it up. QUEST-26b: partnered, never cut. Nil when it does not apply.
function R.levelTrip(take, skip, level, here)
    if R.partnered() then return nil end                                                    -- QUEST-26b
    local qt = NS.store:get('questTrip', G.charKey())
    if type(qt) == 'table' and qt.back then return {back = qt.back.level} end              -- QUEST-26a: on the way back
    local QD = NS.QData
    if type(qt) == 'table' and (qt.rest or qt.ding or qt.ask) then return nil end         -- QUEST-26d, 26e
    local cur = tonumber(G.call('UnitXP', 'player')) or 0
    local max = tonumber(G.call('UnitXPMax', 'player')) or 0
    if max <= 0 then return nil end
    local need = math.max(0, max - cur)
    -- QUEST-26d: on to his next spell level, each level's bar between as the client gave it on any character
    local target = level + 1
    local nxt = R.nextSpellLevel(level)
    if nxt and nxt > level + 1 then
        for l = level + 1, nxt - 1 do
            local bar = NS.Pace and NS.Pace.levelXp and NS.Pace.levelXp(l)
            if not bar then break end
            need, target = need + bar, l + 1
        end
    end
    local logXp = 0
    local log = NS.store:get('quests', G.charKey())
    local saved = R.laterFor(target)                                                         -- QUEST-26k
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        local q = tonumber(e.id) and QD.quest(tonumber(e.id))
        if q and not e.failed and not QD.dungeonOf(q.id) and (q.l or level) <= level and not saved[q.id] then
            local _, _, _, _, turnXp, killXp = R.estimate(q, here, level)
            logXp = logXp + (turnXp or 0) + (e.complete and 0 or (killXp or 0) * R.left(e))
        end
    end
    local have, kept, cut = logXp, {}, 0
    table.sort(take, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
    -- QUEST-26j: the spots the trip stands at anyway (the unsized picks' givers count from the start)
    local places = {}
    for _, t in ipairs(take) do if t.why ~= 'worth it' then places[#places + 1] = t.place end end
    local hub = R.hubSpots(here, type(log) == 'table' and log.quests or {}, places)
    for _, t in ipairs(take) do
        local sized = t.why == 'worth it'                       -- the others are taken as before (dungeon, story, ...)
        local atHub = sized and have >= need and R.atHub(t.place, hub)
        if not sized or have < need or atHub then
            kept[#kept + 1] = t
            if sized and not atHub then have = have + (t.proj or t.xp or 0) end
            -- QUEST-26k (11-27: "2. yes"): picked up on the way only; its work waits for the next trip
            if atHub then t.why, t.pickOnly = 'picked up on the way (its giver is where this trip goes anyway); its work waits for your next trip', true end
            if t.place then hub[#hub + 1] = (NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(t.place)) or t.place end
        else
            t.why = 'for your next level (this trip is level ' .. target .. ')'
            skip[#skip + 1] = t
            cut = cut + 1
        end
    end
    for i = #take, 1, -1 do take[i] = nil end
    for i, t in ipairs(kept) do take[i] = t end
    R.saveLater(take, target, log)                                                            -- QUEST-26k
    local short = math.max(0, need - have)
    local per = short > 0 and NS.Pace and NS.Pace.killXpAt and NS.Pace.killXpAt(level, 0, false) or nil
    return {level = target, spells = (nxt == target) or nil, need = math.floor(need), logXp = math.floor(logXp),
        have = math.floor(have), cut = cut,
        short = math.floor(short), kills = (per and per > 0) and math.ceil(short / per) or nil}
end

-- QUEST-26a: his level up out questing alone: back to town. The city is worked out once the plan has been built after
-- the level (TRAIN-01 says whether spells are due), and the trip ends once he is in it.
R.BACK_NEAR = 600            -- yards from the city's place within which, in a town, he is back (ours)
R.CITY_SPAN = 1500           -- yards: a class trainer and an auction house this near are one city (ours)
-- QUEST-26d (11-25: "for non spell learning levels, can you just ask me or give me the option to stop questing"): a
-- level up is weighed once the plan has been built after it (TRAIN-01 says whether spells are due at the new level).
function R.levelUp(level)
    if R.partnered() or not NS.store then return end                                        -- QUEST-26b
    NS.store:set('questTrip', G.charKey(), {ding = {level = tonumber(level), at = G.now()}})
end
R.DING_WAIT = 3              -- seconds after a level for the plan to be built again (ours)
R.ASK_SECONDS = 30           -- QUEST-26h: no answer keeps him questing (ours)
R.BAGS_FULL = 0.9            -- QUEST-26f: share of his ordinary bag slots in use (ours)
R.REPAIR_LOW = 0.2           -- QUEST-26f: his worst piece's durability (ours)
R.TURNINS_TOWN = 3           -- QUEST-26f: turn-ins waiting in one town (ours)
-- QUEST-26f: what calls him back to town now, in words ({} when nothing does).
function R.needsTown()
    local out = {}
    local st, char = NS.store, G.charKey()
    local view = NS.planView or (st and st:view())
    if not view then return out end
    local bags = view:get('bags', char)
    if type(bags) == 'table' and NS.Errands and NS.Errands.freeSlots then
        local total = 0
        for _, c in pairs(bags) do
            if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then total = total + (tonumber(c.size) or 0) end
        end
        local free = NS.Errands.freeSlots(view, char)
        if total > 0 and free ~= math.huge and (total - free) / total >= R.BAGS_FULL then
            out[#out + 1] = string.format('bags %d%% full', math.floor((total - free) / total * 100 + 0.5))
        end
    end
    local worst
    for _, e in pairs(view:get('equipped', char) or {}) do
        if type(e) == 'table' and e.durMax and e.durMax > 0 and e.dur then
            local p = e.dur / e.durMax
            if not worst or p < worst then worst = p end
        end
    end
    if worst and worst <= R.REPAIR_LOW then out[#out + 1] = string.format('gear at %d%%', math.floor(worst * 100 + 0.5)) end
    local byTown = {}
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if r.kind == 'quest-turnin' and not r.grey and r.place and NS.Pos and NS.Pos.town then
            local ok, town = pcall(NS.Pos.town, NS.Arrow.locate(r.place))
            if ok and town then byTown[town] = (byTown[town] or 0) + 1 end
        end
    end
    for town, n in pairs(byTown) do
        if n >= R.TURNINS_TOWN then out[#out + 1] = n .. ' turn-ins waiting in ' .. tostring(town); break end
    end
    return out
end
-- QUEST-26d: the next level his class trainer's list teaches at, over `level` (nil: not known).
function R.nextSpellLevel(level)
    local rec = NS.store and NS.store:get('trainRecord', G.charKey())
    local c = type(rec) == 'table' and rec.class or nil
    local best
    for _, list in ipairs({c and c.services or {}, c and c.ahead or {}}) do
        for _, s in ipairs(list) do
            local l = tonumber(s.level) or 0
            if l > level and s.category ~= 'used' and (not best or l < best) then best = l end
        end
    end
    return best
end
-- QUEST-26e, QUEST-26g (11-25: "Done Questing"): his press: back to town and done; pressed again, out questing again.
function R.doneQuesting(night)
    if not NS.store then return nil end
    local char = G.charKey()
    local qt = NS.store:get('questTrip', char)
    local done = type(qt) == 'table' and (qt.rest or (qt.back and qt.back.done) or (qt.town and qt.town.done))
    if done then
        NS.store:forget('questTrip', char)
        G.say('Questing again: your quests lead.')
        R.soon(0.1)
        return false
    end
    local level = tonumber(G.call('UnitLevel', 'player')) or 0
    NS.store:set('questTrip', char, {back = {level = level, at = G.now(), done = true, night = night and true or nil}})
    G.say(night and 'Done for the night: back to town, its errands, then an inn to log out rested.'
        or 'Done questing: back to town for its errands; your quests wait until you press Done Questing again.')
    R.soon(0.1)
    return true
end
function R.doneState()
    local qt = NS.store and NS.store:get('questTrip', G.charKey())
    if type(qt) ~= 'table' then return nil end
    if qt.rest then return 'rest' end
    if (qt.back and qt.back.done) or (qt.town and qt.town.done) then return 'going' end
    return nil
end
local function placeOf(c, train)
    local p = c and c.place
    if not (p and p.map and p.x and p.y) then return nil end
    return {name = tostring(p.zone or c.name or 'town'), map = p.map, x = p.x, y = p.y, train = train or nil}
end
function R.backTarget()
    local qt = NS.store and NS.store:get('questTrip', G.charKey())
    local back = type(qt) == 'table' and qt.back
    local F = NS.Find
    if not (back and F and NS.plan) then return nil end
    local train = false
    for _, r in ipairs(NS.plan.reminders or {}) do if r.id == 'train-class' then train = true end end
    local target
    if train then
        local houses = F.list('house')
        for _, c in ipairs(F.list('class')) do
            for _, h in ipairs(houses) do
                local d = c.place and h.place and NS.Pos.distance(NS.Arrow.locate(c.place), NS.Arrow.locate(h.place))
                if d and d <= R.CITY_SPAN then target = placeOf(c, true); break end
            end
            if target then break end
        end
        target = target or placeOf(F.list('class')[1], true)
    end
    target = target or placeOf(F.nearest('house'))
    local old = back.target
    if target and not (old and old.map == target.map and old.x == target.x and old.y == target.y and old.train == target.train) then
        local nb = NS.U.copy(back)
        nb.target = target
        NS.store:set('questTrip', G.charKey(), {back = nb})
    end
    return target
end
-- QUEST-26c: whether the town's own stops are all done (a numbered stop not greyed is left).
function R.townDone(e)
    for _, r in ipairs(e and e.rows or {}) do if r.n and not r.grey then return false end end
    return true
end
function R.backTick()
    local qt = NS.store and NS.store:get('questTrip', G.charKey())
    if type(qt) ~= 'table' then return end
    if R.partnered() then NS.store:forget('questTrip', G.charKey()); return end            -- QUEST-26b
    local e = NS.errands
    local char = G.charKey()
    -- QUEST-26d, 26f, 26h: a level up, once the plan has been built after it: a need, else his answer
    -- QUEST-26i (11-25: "i've changed my mind on the madatory level for spells.. since we have the button to just be
    -- done lets just use that whenever we want"): spells due no longer send him back; the question names them
    -- JOURNEY-01, JOURNEY-04 (11-27: "Lets not making anything Mandatory anymore like training"): with a level plan the
    -- level up makes the next plan; no trip back and no question (training is a side vein he starts himself)
    if qt.ding and NS.LevelPlan and NS.LevelPlan.applies and NS.LevelPlan.applies() then
        NS.store:forget('questTrip', char)
        return
    end
    if qt.ding then
        local d = qt.ding
        if not NS.plan or G.now() - (d.at or 0) < R.DING_WAIT then return end
        local spells = false
        for _, r in ipairs(NS.plan.reminders or {}) do
            if r.id == 'train-class' and (tonumber(r.level) or 0) >= (d.level or 0) then spells = true end
        end
        local needs = R.needsTown()
        if #needs > 0 then
            NS.store:set('questTrip', char, {back = {level = d.level, at = d.at, why = table.concat(needs, ', ')}})
            G.say('Level ' .. tostring(d.level) .. ': back to town (' .. table.concat(needs, ', ') .. ').')
            return
        end
        local nxt = R.nextSpellLevel(d.level)
        NS.store:set('questTrip', char, {ask = {level = d.level, at = G.now()}})
        local keep = function()
            local q2 = NS.store:get('questTrip', char)
            if type(q2) == 'table' and q2.ask then NS.store:forget('questTrip', char) end
            R.soon(0.1)
        end
        local town = function()
            NS.store:set('questTrip', char, {back = {level = d.level, at = G.now(), why = 'your choice'}})
            R.soon(0.1)
        end
        if NS.Choice and NS.Choice.ask then
            local text = spells and ('New spells to train at level ' .. tostring(d.level) .. '. Keep questing, or head to town to train them?')
                or ('Nothing to train at level ' .. tostring(d.level) .. '. Keep questing'
                .. (nxt and (' to level ' .. nxt .. ' (your next spells)') or '') .. ', or head to town?')
            NS.Choice.ask('Level ' .. tostring(d.level), text, {'Keep questing', keep}, {'Head to town', town}, R.ASK_SECONDS)
        else
            keep()
        end
        return
    end
    if qt.ask then                                                                         -- QUEST-26h: waiting
        if not (NS.Choice and NS.Choice.shown and NS.Choice.shown()) then NS.store:forget('questTrip', char) end
        return
    end
    if qt.rest then return end                                                             -- QUEST-26e: until pressed
    -- QUEST-26c (11-24: "when i get into a city after a level i just want to do city things"): the town first
    if qt.town then
        if not (e and e.inTown) then NS.store:forget('questTrip', G.charKey()); return end
        if R.townDone(e) then
            if qt.town.done then                                                           -- QUEST-26e, 26g
                local inn = qt.town.night and NS.Find and NS.Find.nearest and NS.Find.nearest('inn') or nil
                NS.store:set('questTrip', char, {rest = {at = G.now(), name = qt.town.name, night = qt.town.night,
                    inn = inn and inn.place and {name = inn.name, npc = inn.npc, map = inn.place.map, x = inn.place.x, y = inn.place.y} or nil}})
                G.say(qt.town.night and 'Town errands done: log out at the inn to rest.'
                    or 'Town errands done. Your quests wait until you press Done Questing again.')
                return
            end
            NS.store:forget('questTrip', G.charKey())
            G.say('Town errands done: out to quest to level ' .. tostring((qt.town.level or 0) + 1) .. '.')
        end
        return
    end
    local back = qt.back
    if not back then return end
    local t = back.target
    if e and e.inTown and NS.Pos then
        local here = NS.Pos.read()
        local d = t and NS.Pos.distance(here, NS.Arrow.locate({map = t.map, x = t.x, y = t.y}))
        local capital = NS.Pos.CAPITALS and here.map and NS.Pos.CAPITALS[here.map]
        if (d and d <= R.BACK_NEAR) or capital then
            local name = capital or (t and t.name) or 'town'
            NS.store:set('questTrip', G.charKey(), {town = {level = back.level, at = G.now(), name = name,
                done = back.done, night = back.night}})
            G.say('Back in ' .. tostring(name) .. ': the town first, then out to level ' .. tostring((back.level or 0) + 1) .. '.')
        end
    end
end
G.on('PLAYER_LEVEL_UP', function(_, level) pcall(R.levelUp, level) end)
NS.commands = NS.commands or {}
NS.commands.done = function(arg) R.doneQuesting(tostring(arg or ''):lower():find('night') ~= nil) end   -- QUEST-26e, 26g
if NS.Sched and NS.Sched.onPlan then NS.Sched.onPlan(function() pcall(R.backTarget) end) end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(3, function() pcall(R.backTick) end) end

function R.levelAfter(level, cur, xp)
    local P = NS.Pace
    local lvl, c = level, cur or 0
    local known = tonumber(G.call('UnitXPMax', 'player'))
    local n = 0
    while xp > 0 and n < 80 do
        n = n + 1
        local need = P and P.levelXp and P.levelXp(lvl)
        if need then known = need else need = known end
        if not need or need <= 0 then break end
        if c + xp >= need then xp, c, lvl = xp - (need - c), 0, lvl + 1 else c, xp = c + xp, 0 end
    end
    return lvl
end
function R.guard(take, skip, level, mode, doneAny, inLog, here, byGap)
    if mode == 'speed' then return nil end
    local QD, P = NS.QData, NS.Pace
    local mine = NS.QuestsDone and NS.QuestsDone.set() or {}
    local finales = {}
    -- QUEST-17f (11-24, his debug: Sathrah's Sacrifice, Darnassus, level 12, guarded at 22 in Stormwind from his log): only
    -- a story of the map he is on, whose finale he has not outgrown already
    local function onThisMap(st)
        local z = QD.zone(st.zone)
        return z ~= nil and here ~= nil and z.map == here.map
    end
    local function addStories(qid, anyMap)
        for _, st in ipairs(QD.storiesOf(qid)) do
            if not mine[st.finale] and not (mode == 'auto' and doneAny[st.finale]) and (anyMap or onThisMap(st)) then
                finales[st.finale] = st
            end
        end
    end
    for _, r in ipairs(take) do if r.why == 'story step' then addStories(r.id, true) end end      -- picked on this map
    for id in pairs(inLog) do addStories(id, false) end
    local window = P and P.fullWindow and P.fullWindow() or 0
    local tight, limit
    for f, st in pairs(finales) do
        local q = QD.quest(f)
        if q and q.l and level <= q.l + window and (not limit or q.l + window < limit) then tight, limit = st, q.l + window end
    end
    if not tight then return nil end
    local function proj(q, from)
        local _, xp = R.estimate(q, from, level)                         -- the turn-in's and the kills' (QUEST-07h)
        return xp
    end
    local counted, xp = {}, 0
    local function add(id, amount)
        if counted[id] or id == tight.finale then return end
        counted[id] = true
        xp = xp + (amount or 0)
    end
    for _, r in ipairs(take) do if not tostring(r.why):find('^dungeon') then add(r.id, r.proj or r.xp) end end
    for id in pairs(inLog) do
        local q = not QD.dungeonOf(id) and QD.quest(id)
        if q then add(id, proj(q, here)) end
    end
    for _, s in ipairs(tight.steps or {}) do
        local q = not mine[s] and QD.quest(s)
        if q then add(s, proj(q, here)) end
    end
    local cur = tonumber(G.call('UnitXP', 'player')) or 0
    local sides = {}
    for _, r in ipairs(take) do if r.why == 'worth it' then sides[#sides + 1] = r end end
    table.sort(sides, function(a, b) return a.rate < b.rate end)
    local out = {}
    for _, r in ipairs(sides) do
        if R.levelAfter(level, cur, xp) <= limit then break end
        xp = xp - (r.proj or r.xp or 0)
        out[r.id] = true
    end
    local fq = QD.quest(tight.finale)
    local g = {finale = tight.finale, title = fq.n, level = fq.l, limit = limit, window = window,
        projected = R.levelAfter(level, cur, xp), held = 0}
    if next(out) == nil then return g end
    local why = 'would outgrow ' .. tostring(fq.n) .. ' (level ' .. tostring(fq.l) .. ') before it'
    for i = #take, 1, -1 do
        if out[take[i].id] then
            local r = table.remove(take, i)
            r.why = why
            skip[#skip + 1] = r
            g.held = g.held + 1
        end
    end
    return g
end

-- QUEST-12a: "I have N minutes". What is left of the session, in minutes; nil with none.
function R.sessionLeft()
    local s = NS.store and NS.store:get('questSession', G.charKey())
    if type(s) ~= 'table' or not (s.start and s.minutes) then return nil end
    return s.minutes - (G.now() - s.start) / 60, s.minutes
end
-- The innkeeper of his side nearest a place (straight line): {npc, name, place}, and its trip from `from` in minutes
-- (Shortest Path's time from where he stands when it is his own spot, else walking at R.RUN yd a second).
function R.innNear(p, fromHere)
    local D = NS.QuestieData
    local bit = D and D.flags and D.flags.INNKEEPER
    local side = NS.Find and NS.Find.side and NS.Find.side()
    local locate = NS.Arrow and NS.Arrow.locate or function(x) return x end
    local at = locate(p)
    local best, bd
    for npc, q in pairs(D and D.npcs or {}) do
        if type(q) == 'table' and q[4] and bit and q[7] and math.floor(q[7] / bit) % 2 == 1
            and (not side or tostring(q[3]):find(side, 1, true)) then
            local place = {map = q[4], x = q[5] / 100, y = q[6] / 100}
            local d = NS.Pos.distance(at, locate(place))
            if d and (not bd or d < bd) then best, bd = {npc = npc, name = q[1], place = place}, d end
        end
    end
    if not best then return nil, 0 end
    local secs = fromHere and NS.Route and NS.Route.seconds and NS.Route.seconds(best.place)
    if type(secs) ~= 'number' then secs = (bd or 0) / R.RUN end
    return best, secs / 60
end
-- QUEST-12a: the best picks by experience a minute that fit, with the trip to the inn nearest the last of them; the rest
-- are skipped "past your session". Returns the session's state for the rule's end row and the Quests tab.
function R.cutToSession(take, skip, here)
    local left, minutes = R.sessionLeft()
    if not left then return nil end
    table.sort(take, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
    local kept, used, last = {}, 0, nil
    for _, t in ipairs(take) do
        local _, innMin = R.innNear(t.place or here, false)
        if used + (t.mins or 0) + innMin <= left then
            kept[#kept + 1] = t
            used, last = used + (t.mins or 0), t
        else
            t.why = 'past your session (' .. math.max(0, math.floor(left + 0.5)) .. ' min left)'
            skip[#skip + 1] = t
        end
    end
    for i = #take, 1, -1 do take[i] = nil end
    for i, t in ipairs(kept) do take[i] = t end
    local inn, innMin = R.innNear(last and last.place or here, last == nil)
    return {left = math.floor(left + 0.5), minutes = minutes, used = math.floor(used + 0.5),
        inn = inn and {npc = inn.npc, name = inn.name, place = inn.place} or nil, innMin = math.floor(innMin + 0.5)}
end
function R.startSession(minutes)
    if not NS.store then return end
    if not minutes then NS.store:forget('questSession', G.charKey()) else
        NS.store:set('questSession', G.charKey(), {start = G.now(), minutes = minutes})
    end
    R.soon(0.5)
end

-- QUEST-14a: a quest needing a profession of his: the profession's name, or nil. A specialization (exclusive to a
-- quest of the same profession by another name that is open to his race and class: Gnome or Goblin Engineering)
-- answers nil, 'specialization'; Forever's race variants of one quest ("Camping 101: Alchemy") are no choice.
function R.professionOf(q)
    local QD = NS.QData
    if type(q) ~= 'table' or type(q.sk) ~= 'table' then return nil end
    local name = QD.SKILL_NAMES[q.sk[1]]
    if not name then return nil end
    local skills = NS.store and NS.store:get('skills', G.charKey()) or {}
    local s = type(skills) == 'table' and skills[name]
    local rank = type(s) == 'table' and tonumber(s.rank or s[1]) or 0
    if rank <= 0 or rank < (q.sk[2] or 0) then return nil end
    local _, _, raceId = G.call('UnitRace', 'player')
    local _, _, classId = G.call('UnitClass', 'player')
    for _, other in ipairs(q.ex or {}) do
        local o = QD.quest(other)
        if o and type(o.sk) == 'table' and o.sk[1] == q.sk[1] and o.n ~= q.n and QD.fits(other, raceId, classId) then
            return nil, 'specialization', name
        end
    end
    return name
end
-- QUEST-14b: the factions his professions' recipe books ask a standing of that he has not: {[faction id] = {name, rank,
-- recipe, prof}}, for the recipes he has not learned (PROF-60b's guide prices).
function R.repGoals()
    local out = {}
    local RT, GD = NS.Routes, NS.GuideData
    if not (RT and RT.recipes and GD and GD.prices) then return out end
    local me = G.charKey()
    local skills = NS.store:get('skills', me) or {}
    local reps = NS.store:get('reps', me) or {}
    local known = NS.store:get('recipes', me) or {}
    for prof, sk in pairs(type(skills) == 'table' and skills or {}) do
        if type(sk) == 'table' and (tonumber(sk.rank) or 0) > 0 then
            local have = {}
            for _, r in pairs(type(known[prof]) == 'table' and known[prof] or {}) do
                if type(r) == 'table' and r.name then have[tostring(r.name):lower()] = true end
            end
            for _, r in ipairs(RT.recipes(prof)) do
                local price = r.source == 'book' and r.book and GD.prices[r.book]
                local f, rank = type(price) == 'table' and tonumber(price[3]), type(price) == 'table' and tonumber(price[4])
                if f and not have[tostring(r.name):lower()] then
                    local st = tonumber(type(reps) == 'table' and reps[tostring(f)] or nil)
                    if (not st or st < (rank or 0) + 1) and not out[f] then
                        local fname = G.call('GetFactionInfoByID', f)
                        out[f] = {name = type(fname) == 'string' and fname or ('faction ' .. f), rank = rank, recipe = r.name, prof = prof}
                    end
                end
            end
        end
    end
    return out
end
function R.repOf(q, goals)
    for _, rw in ipairs(type(q) == 'table' and q.rw or {}) do
        local g = goals[tonumber(rw[1]) or -1]
        if g and (tonumber(rw[2]) or 0) > 0 then return g end
    end
    return nil
end

function R.compute()
    local QD = NS.QData
    if not (QD and QD.loaded() and NS.Find and NS.Find.questsHere and NS.store) then return nil end
    local here = NS.Pos and NS.Pos.read() or {}
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local rated, rates = {}, {}
    local byGap = {}
    -- QUEST-12c: while rested, a quest's kills count their rested share too, never past his pool
    local pool = tonumber(G.call('GetXPExhaustion')) or 0
    local rf = pool > 0 and NS.Pace and NS.Pace.restedFactor and NS.Pace.restedFactor() or nil
    local fails = NS.store:get('questFails', G.charKey())                   -- QUEST-25a: one he gave up is never picked
    local log0 = NS.store:get('quests', G.charKey())                         -- QUEST-07j: his log, the loop's start
    for _, e in ipairs(NS.Find.questsHere()) do
        local q = e.quest
        local fe = type(fails) == 'table' and fails[q.id] or nil
        if not (type(fe) == 'table' and fe.giveUp) then
        local mins, xp, elite, kills, qxp, kxp = R.estimate(q, e.place, level)
        local rested = (rf and (kxp or 0) > 0) and math.floor(math.min(pool, kxp * (rf - 1)) + 0.5) or 0
        xp = xp + rested
        local rate = math.floor(xp / mins + 0.5)
        rated[#rated + 1] = {id = q.id, title = q.n, lvl = q.l, npc = e.npc, obj = e.obj, giver = e.name, xp = xp, qxp = qxp, kxp = kxp,
            rested = rested > 0 and rested or nil,
            proj = xp,
            mins = math.floor(mins * 10 + 0.5) / 10, rate = rate, elite = elite or nil,
            place = {map = e.place.map, x = e.place.x, y = e.place.y}}
        if rate > 0 then rates[#rates + 1] = rate end
        end
    end
    -- QUEST-07j (11-25: "time to run, get there, get back?"): the loop: his log's quests in it first, then each quest
    -- priced by what it adds to it (the detours and the work), its experience a minute on those minutes
    local T = NS.QuestTour
    local t0 = G.call('debugprofilestop')
    local tour = T and T.new(here) or nil
    local logQ, stopsBy = {}, {}
    if tour then
        for _, lq in ipairs(type(log0) == 'table' and log0.quests or {}) do
            local q = QD.quest(tonumber(lq.id) or -1)
            local st = q and T.prepare(R.stopsOf(q, nil, level, lq), tour.nodes[1].pt)
            if st and #st > 0 and T.add(tour, st) then logQ[q.id] = true end
        end
        rates = {}
        for _, r in ipairs(rated) do
            local q = QD.quest(r.id)
            local st = q and T.prepare(R.stopsOf(q, r.place, level), nil)
            local add = st and #st > 0 and T.plan(tour, st)
            if add then
                stopsBy[r.id] = st
                local m = math.max(0.5, add / 60)
                r.mins, r.rate, r.loop = math.floor(m * 10 + 0.5) / 10, math.floor(r.xp / m + 0.5), true
            end
            if r.rate > 0 then rates[#rates + 1] = r.rate end
        end
    end
    table.sort(rates)
    local median = #rates > 0 and rates[math.floor((#rates + 1) / 2)] or 0
    local mode = R.mode()
    local done = doneByAnyone()
    -- QUEST-17g (11-25: "no special treatment other than when the time is right and appropriate for my level"): his
    -- full-experience window
    local fullWin = NS.Pace and NS.Pace.fullWindow and NS.Pace.fullWindow() or 0
    local take, skip = {}, {}
    local goals = R.repGoals()                                                     -- QUEST-14b
    -- QUEST-13c: questing together, only what his partner can take too
    local PN = NS.Partner
    local pplan = NS.store:get('partnerPlan', G.charKey())
    local pwho = PN and type(pplan) == 'table' and pplan.mode == 'together' and PN.who() or nil
    -- QUEST-09b: the dungeons' chain steps and breadcrumbs to gather, and the ready ones, in one pass
    local inLog = {}
    local log = NS.store:get('quests', G.charKey())
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do if tonumber(e.id) then inLog[tonumber(e.id)] = true end end
    local pass = R.dungeonPass(level, NS.QuestsDone and NS.QuestsDone.set() or {}, inLog)
    local _, _, myClass = G.call('UnitClass', 'player')                                          -- QUEST-29
    R.lastSteps = pass.steps
    for _, r in ipairs(rated) do
        local dungeon = QD.dungeonOf(r.id)
        local partnerNo = pwho ~= nil and not PN.canTake(QD.quest(r.id), pwho)
        local prof, special, specialProf = R.professionOf(QD.quest(r.id))                 -- QUEST-14a
        local repGoal = R.repOf(QD.quest(r.id), goals)                                     -- QUEST-14b
        local craftGoal = prof ~= nil or repGoal ~= nil
        local under = level - (r.lvl or level)
        local storyStep, openStory = false, false
        for _, st in ipairs(QD.storiesOf(r.id)) do
            storyStep = true
            if not done[st.finale] then openStory = true end
        end
        local why
        -- QUEST-28 (11-25: "i really don't want to do quests where the actual killing itself of the quest rewards no
        -- experience"): kills that pay nothing: never taken, whatever else would take it (another goal apart)
        local grey = not craftGoal and R.greyKills(QD.quest(r.id), level) or nil
        -- QUEST-07c (11-24: seven level-7 quests picked up at 22, then offered for abandoning): never one he would let go,
        -- nor one over his level (a dungeon's apart: it is done later, in the dungeon)
        local over = -under
        local dstep = pass.steps[r.id]                                                 -- QUEST-09b
        if myClass and QD.isClass(r.id) then why = 'class quest: done first'              -- QUEST-29: his class known
        elseif grey then why = nil                                                                    -- QUEST-28
        elseif dstep and not partnerNo and over <= R.ABOVE_MAX then                       -- never over his level (QUEST-07c)
            why = (dstep.breadcrumb and 'dungeon breadcrumb: ' or 'dungeon chain: ') .. tostring(dstep.dungeon)
                .. (dstep.n and (', step ' .. dstep.n .. ' of ' .. tostring(dstep.of)) or '') .. ' for ' .. tostring(dstep.forTitle)
        elseif under >= R.GREY_GAP and not craftGoal then why = nil                       -- QUEST-14a/b: another goal
        elseif partnerNo then why = nil                                                  -- QUEST-13c
        elseif special then why = nil                                                    -- QUEST-14a: his choice
        elseif over > R.ABOVE_MAX and not dungeon then why = nil
        elseif dungeon then why = 'dungeon quest: ' .. dungeon
        elseif prof then why = 'profession quest: ' .. prof                             -- QUEST-14a
        elseif repGoal then why = 'reputation: ' .. tostring(repGoal.name) .. ', for ' .. tostring(repGoal.recipe)   -- QUEST-14b
        elseif storyStep and (mode == 'story' or (mode == 'auto' and openStory)) then why = 'story step'
        elseif mode ~= 'speed' and QD.isNew(r.id) and not done[r.id] and under <= fullWin then          -- QUEST-17, QUEST-17g
            why = 'Forever new, never played'
        elseif r.rate > 0 and r.rate >= R.SHARE * median then why = 'worth it' end      -- nothing a minute is never worth it
        if why then
            r.why = why
            if #take < R.KEEP then take[#take + 1] = r end
        else
            r.why = (grey and ('its kills pay you nothing: ' .. tostring(grey.name) .. ' (level ' .. tostring(grey.lvl)
                    .. '; your kills pay from level ' .. tostring(level - R.GREY_UNDER) .. ')'))                -- QUEST-28
                or (under >= R.GREY_GAP and ('you are ' .. under .. ' levels above it'))
                or (partnerNo and (tostring(pplan.name) .. " can't take it"))
                or (special and ('a specialization (' .. tostring(specialProf) .. '): your choice'))
                or ((over > R.ABOVE_MAX and not dungeon) and ('level ' .. tostring(r.lvl) .. ': over your level, for later'))
                or (r.xp <= 0 and 'no experience known for it at your level (QuestieDB has none, or your turn-ins never measured it)')
                or ('under half the middle rate (' .. median .. ' XP a minute)')
            r.underHalf = (r.why:find('^under half') ~= nil) or nil                       -- QUEST-07j: on the way, maybe
            if #skip < R.KEEP then skip[#skip + 1] = r end
        end
    end
    table.sort(take, function(a, b) return a.rate > b.rate end)
    table.sort(skip, function(a, b) return a.rate > b.rate end)
    if tour then
        -- QUEST-07j: the loop takes them best first, each costing what it adds now; then one under half the middle rate
        -- alone whose camp the loop now passes is taken when what it adds there pays
        for _, r in ipairs(take) do
            local add = stopsBy[r.id] and T.add(tour, stopsBy[r.id])
            if add then
                local m = math.max(0.5, add / 60)
                r.mins, r.rate = math.floor(m * 10 + 0.5) / 10, math.floor(r.xp / m + 0.5)
            end
        end
        for i = #skip, 1, -1 do
            local r = skip[i]
            local st = r.underHalf and stopsBy[r.id]
            local add = st and #take < R.KEEP and T.plan(tour, st)
            if add then
                local m = math.max(0.5, add / 60)
                local rate = math.floor(r.xp / m + 0.5)
                if rate > 0 and rate >= R.SHARE * median then
                    T.add(tour, st)
                    r.mins, r.rate, r.underHalf = math.floor(m * 10 + 0.5) / 10, rate, nil
                    r.why = 'on the way: the loop passes its camp'
                    table.remove(skip, i)
                    take[#take + 1] = r
                end
            end
        end
        table.sort(take, function(a, b) return a.rate > b.rate end)
    end
    local guard = R.guard(take, skip, level, mode, done, inLog, here, byGap)                     -- QUEST-17b
    local session = R.cutToSession(take, skip, here)                                             -- QUEST-12a
    local trip = R.levelTrip(take, skip, level, here)                                            -- QUEST-26
    table.sort(skip, function(a, b) return a.rate > b.rate end)
    local ready = pass.ready                                                                     -- QUEST-09, 09b
    pcall(R.announce, ready)
    local P = NS.Pace and NS.Pace.db and NS.Pace.db()
    local drop = R.drops(level, here, take, P and P.logMax, median)                                      -- QUEST-15a
    local logCount = #(type(log) == 'table' and log.quests or {})
    -- QUEST-07k, QUEST-07l: the loop's order for the To do, its first legs for Send debug, its legs asked of Shortest Path
    local order, loopInfo
    if tour then
        local keep = {}
        local saved = R.laterFor(trip and trip.level)                                         -- QUEST-26k
        for q in pairs(logQ) do if not saved[q] then keep[q] = true end end
        for _, r in ipairs(take) do keep[r.id] = r.pickOnly and 'pick' or true end
        -- QUEST-07m: the last weighing's order kept, unless this one is a minute quicker
        local prev = NS.store:get('questRoute', G.charKey())
        if type(prev) == 'table' and prev.map == here.map and type(prev.order) == 'table' then
            pcall(T.keepOrder, tour, prev.order, T.KEEP)
        end
        order = T.order(tour, keep)
        -- QUEST-29: the class quests' stops lead the loop, in their own order
        for k, rank in pairs(order) do
            local qid = tonumber(tostring(k):match(':(%d+)$'))
            if qid and QD.isClass(qid) then order[k] = rank - 100000 end
        end
        local legs, total = T.walk(tour, keep)
        loopInfo = {stops = #legs, mins = math.floor(total / 60 + 0.5), legs = {}}
        for i = 1, math.min(T.SHOW_LEGS, #legs) do
            local l = legs[i]
            local q = QD.quest(l.q)
            loopInfo.legs[i] = {kind = l.kind, q = l.q, title = q and q.n or tostring(l.q), secs = l.secs}
        end
        local t1 = G.call('debugprofilestop')
        if t0 and t1 then loopInfo.ms = math.floor(t1 - t0 + 0.5) end
        local ok, n = pcall(T.askLegs, tour, keep)
        loopInfo.asked = ok and n or 0
    end
    local out = {map = here.map, level = level, mode = mode, median = median, take = take, skip = skip, ready = ready, drop = drop,
        waiting = pass.waiting,                                                                     -- JOURNEY-08
        guard = guard, session = session, trip = trip, logCount = logCount, logMax = P and P.logMax or nil,
        order = order, loop = loopInfo}
    -- QUEST-07n (11-26: "have you been checking our own stutter logs": 27 of 103 builds were this, its numbers alone
    -- changed): kept, and the plan built again, only when what it decides changes
    local sig = R.decisionSig(out)
    if sig ~= R.lastSig or NS.store:get('questRoute', G.charKey()) == nil then
        NS.store:set('questRoute', G.charKey(), out)
        R.lastSig = sig
    end
    R.last = out
    return out
end

-- QUEST-07n: what the weighing decides, as words: its numbers (rates, minutes, experience, the loop's timings) left out.
R.VOLATILE = {rate = true, mins = true, xp = true, qxp = true, kxp = true, proj = true, rested = true, median = true,
    loop = true, ms = true, asked = true, secs = true, legs = true}
local function stable(v, depth)
    if type(v) ~= 'table' then return tostring(v) end
    if depth > 4 then return '{}' end
    local keys = {}
    for k in pairs(v) do if not R.VOLATILE[k] then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. '=' .. stable(v[k], depth + 1) end
    return '{' .. table.concat(out, ',') .. '}'
end
function R.decisionSig(out)
    local take = {}
    for _, t in ipairs(out.take or {}) do take[#take + 1] = tostring(t.id) .. ':' .. tostring(t.why) end
    table.sort(take)
    local skip = {}
    for _, t in ipairs(out.skip or {}) do skip[#skip + 1] = tostring(t.id) .. ':' .. tostring(t.why) end
    table.sort(skip)
    return table.concat({tostring(out.map), tostring(out.level), tostring(out.mode), table.concat(take, ','),
        table.concat(skip, ','), stable(out.drop, 0), stable(out.order, 0), stable(out.ready, 0), stable(out.guard, 0),
        stable(out.session, 0), stable(out.trip, 0), tostring(out.logCount), tostring(out.logMax)}, '|')
end

---------------------------------------------------------------------------------------------------
-- QUEST-07g: where to quest next. Every other map weighed as this one, a little at a time (a coroutine resumed on a
-- ticker, never in a fight); the five best kept in the 'questNext' fact.
R.NEXT_HOUR = 60            -- minutes of a map's best quests that make its hour (ours)
R.NEXT_KEEP = 5             -- maps kept (ours)
R.NEW_MIN = 3               -- QUEST-17h: never-played new quests that make a map worth naming (ours)
R.FAR_CONTINENT = 900       -- seconds to a map on another continent while Shortest Path has no time for it (ours)
R.NEXT_SLICE = 10           -- quests priced a tick (ours)
R.NEXT_TICK = 0.1
R.NEXT_AGAIN = 20           -- seconds: one more weighing once Shortest Path has had time to answer the trips (ours)
R.NEXT_MARGIN = 1.15        -- another map leads only when its hour beats his own by this much (ours)

-- A list's hour: its quests by experience a minute until they fill R.NEXT_HOUR, plus `tripMin`.
function R.hourOf(list, tripMin)
    table.sort(list, function(a, b) return (a.rate or 0) > (b.rate or 0) end)
    local xp, mins, k = 0, 0, 0
    for _, e in ipairs(list) do
        if mins >= R.NEXT_HOUR then break end
        if (e.xp or 0) > 0 then xp, mins, k = xp + e.xp, mins + (e.mins or 0), k + 1 end
    end
    -- (11-24: one half-minute quest and a 3-minute trip read "21,429 XP an hour": an hour there holds only what is there)
    local total = math.max(mins + (tripMin or 0), R.NEXT_HOUR)
    return {quests = k, xp = xp, mins = math.floor(mins + 0.5), perHour = math.floor(xp / total * 60 + 0.5)}
end

function R.weighMaps()
    local QD, Pos = NS.QData, NS.Pos
    local here = Pos and Pos.read() or {}
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local yield = coroutine.yield
    local givers = NS.Find.giversElsewhere(nil, yield)            -- his own map too, weighed the same way
    local byMap, n = {}, 0
    local doneAny = doneByAnyone()                                -- QUEST-17h: Forever's new quests none has played
    local newBy, newGiver = {}, {}
    for _, g in ipairs(givers) do
        for _, q in ipairs(g.quests) do
            if not QD.dungeonOf(q.id) and level - (q.l or level) < R.GREY_GAP and (q.l or level) - level <= R.ABOVE_MAX then
                n = n + 1
                if n % R.NEXT_SLICE == 0 then yield() end
                if QD.isNew(q.id) and not doneAny[q.id] then
                    newBy[g.map] = (newBy[g.map] or 0) + 1
                    newGiver[g.map] = newGiver[g.map] or g
                end
                local mins, xp = R.estimate(q, g.place, level)
                if xp > 0 then
                    local m = byMap[g.map] or {list = {}}
                    m.list[#m.list + 1] = {id = q.id, title = q.n, mins = mins, xp = xp, rate = xp / mins, giver = g.name,
                        place = g.place}
                    byMap[g.map] = m
                end
            end
        end
    end
    -- his own map: also the quests in his log whose work is there, priced on what is left of them (QUEST-07g)
    local log = NS.store:get('quests', G.charKey())
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        local q = tonumber(e.id) and QD.quest(tonumber(e.id))
        if q and not QD.dungeonOf(q.id) then
            local onMap = false
            for _, c in ipairs(QD.candidates(q)) do
                for _, sp in ipairs(c.spots or {}) do if sp.map == here.map then onMap = true end end
            end
            if onMap or e.complete then
                local mins, xp = R.estimate(q, here, level)
                mins = math.max(0.5, mins * R.left(e))
                if xp > 0 then
                    local m = byMap[here.map] or {list = {}}
                    m.list[#m.list + 1] = {id = q.id, title = q.n, mins = mins, xp = xp, rate = xp / mins, giver = e.title, place = here}
                    byMap[here.map] = m
                end
            end
        end
    end
    local mineHour = byMap[here.map] and R.hourOf(byMap[here.map].list, 0).perHour or 0
    byMap[here.map] = nil
    local locate = NS.Arrow and NS.Arrow.locate or function(p) return p end
    local me = locate(here)
    local out, guessed = {}, false
    for map, m in pairs(byMap) do
        local h = R.hourOf(m.list, 0)
        local best, bestD
        for i = 1, h.quests do
            local p = m.list[i].place
            local d = Pos.distance(me, locate(p))
            if d and (not bestD or d < bestD) then best, bestD = m.list[i], d end
        end
        best = best or m.list[1]
        local secs = NS.Route and NS.Route.seconds and NS.Route.seconds({map = best.place.map, x = best.place.x, y = best.place.y})
        local fell = not (type(secs) == 'number' and secs > 0)
        if fell then
            local bl = locate(best.place)
            secs = (bl.continent and me.continent and bl.continent ~= me.continent) and R.FAR_CONTINENT or R.FAR_MAP
            guessed = true
        end
        h = R.hourOf(m.list, secs / 60)
        local info = G.call('C_Map.GetMapInfo', map)
        out[#out + 1] = {map = map, name = type(info) == 'table' and info.name or ('map ' .. tostring(map)), quests = h.quests,
            xp = h.xp, mins = h.mins, trip = math.floor(secs / 60 + 0.5), guessed = fell or nil, perHour = h.perHour,
            giver = best.giver, place = {map = best.place.map, x = best.place.x, y = best.place.y}, new = newBy[map]}
    end
    table.sort(out, function(a, b) return a.perHour > b.perHour end)
    for i = #out, R.NEXT_KEEP + 1, -1 do out[i] = nil end
    -- QUEST-17h: the map with the most of Forever's new quests none of his characters has played
    local newMap
    for map, k in pairs(newBy) do
        if map ~= here.map and k >= R.NEW_MIN and (not newMap or k > newMap.new) then
            local g = newGiver[map]
            local info = G.call('C_Map.GetMapInfo', map)
            newMap = {map = map, new = k, name = type(info) == 'table' and info.name or ('map ' .. tostring(map)), giver = g.name,
                place = {map = g.place.map, x = g.place.x, y = g.place.y}}
        end
    end
    NS.store:setLoose('questNext', G.charKey(), {at = G.now(), level = level, from = here.map, here = mineHour, maps = out,
        newMap = newMap})
    return guessed
end

R.nextState = {key = nil, again = 0}
function R.nextSoon()
    local st = R.nextState
    if st.co then return end
    -- OTHER-14 (11-27): with a level plan no "Quest in X" row reads it (QUEST-07g): other maps are not weighed
    if NS.LevelPlan and NS.LevelPlan.get and NS.LevelPlan.get() then return end
    local here = NS.Pos and NS.Pos.read() or {}
    local done = NS.QuestsDone and NS.QuestsDone.set() or {}
    local nd = 0
    for _ in pairs(done) do nd = nd + 1 end
    local key = tostring(G.call('UnitLevel', 'player')) .. '|' .. tostring(here.map) .. '|' .. nd
    if key == st.key then return end
    st.key, st.again = key, 0
    R.startWeigh()
end
function R.startWeigh()
    local st = R.nextState
    if st.co or not (NS.Find and NS.Find.giversElsewhere and NS.QData and NS.QData.loaded()) then return end
    st.co = coroutine.create(R.weighMaps)
    local function step()
        if not st.co then return end
        if G.call('InCombatLockdown') then return end                               -- never in a fight
        local ok, res = coroutine.resume(st.co)
        if not ok then st.co, st.err = nil, tostring(res); return end
        if coroutine.status(st.co) == 'dead' then
            st.co = nil
            if res == true and st.again < 1 and C_Timer and C_Timer.After then     -- trips guessed: once more, answered
                st.again = st.again + 1
                C_Timer.After(R.NEXT_AGAIN, function() R.startWeigh() end)
            end
        end
    end
    if C_Timer and C_Timer.NewTicker then
        local t
        t = C_Timer.NewTicker(R.NEXT_TICK, function()
            step()
            if not st.co and t then t:Cancel() end
        end)
    else
        while st.co do step() end
    end
end

-- OTHER-14 (11-27, StutterAlert: "its mostly right when i loot"): the route is weighed in one go (about 20 ms and 5 MB);
-- while his log holds the same quests (only their counts moved: a kill, a loot) it is weighed again at most every
-- R.LOG_GAP seconds, the last change caught then. A quest taken, turned in or let go, a new map or level: at once.
R.LOG_GAP = 60
function R.logSig()
    local log = NS.store and NS.store:get('quests', G.charKey())
    local ids = {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        ids[#ids + 1] = tostring(e.id) .. (e.complete and '+' or '') .. (e.failed and '!' or '')
    end
    table.sort(ids)
    local here = NS.Pos and NS.Pos.read() or {}
    return table.concat(ids, ',') .. '|' .. tostring(G.call('UnitLevel', 'player')) .. '|' .. tostring(here.map)
end
function R.soon(delay)
    if R.pending then return end
    R.pending = true
    local function run()
        R.pending = false
        if G.call('InCombatLockdown') then R.afterFight = true; return end
        R.afterFight = false
        local sig = R.logSig()
        local now = G.now()
        if sig == R.lastLogSig and R.lastRun and now - R.lastRun < R.LOG_GAP then
            if not R.trailing and C_Timer and C_Timer.After then
                R.trailing = true
                C_Timer.After(R.LOG_GAP - (now - R.lastRun) + 0.1, function() R.trailing = false; R.soon(0) end)
            end
            return
        end
        R.lastLogSig = sig
        -- QUEST-15d: when it was last weighed, and its last error, for Send debug
        local ok, err = pcall(R.compute)
        R.lastRun = G.now()
        if not ok then R.lastErr = {at = G.now(), err = tostring(err)} end
        pcall(R.nextSoon)                                                          -- QUEST-07g
        if NS.DungeonRun then pcall(NS.DungeonRun.refresh) end                     -- QUEST-10c
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay or R.DELAY, run) else run() end
end
-- QUEST-07a: the route takes this quest (QuestTalk accepts it).
function R.takes(qid)
    qid = tonumber(qid)
    if NS.DungeonRun and NS.DungeonRun.takes(qid) then return true end         -- QUEST-10c: Go's pickups
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    for _, e in ipairs(type(r) == 'table' and r.take or {}) do if e.id == qid then return true end end
    return false
end
-- QUEST-06r (11-26: "why didn't it pick up both at the same time"): one the route left for his next level, taken at its
-- giver while the log has room (2 free; ours), so he never walks back for it.
R.LOG_SPARE = 2
local function nextLevelSkip(e)
    return type(e) == 'table' and tostring(e.why or ''):find('^for your next level') ~= nil
end
local function logRoom(r)
    local n, max = tonumber(r.logCount), tonumber(r.logMax)
    return not (n and max) or n <= max - R.LOG_SPARE
end
function R.savedForNext(qid)
    qid = tonumber(qid)
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    if type(r) ~= 'table' or not logRoom(r) then return false end
    for _, e in ipairs(r.skip or {}) do if e.id == qid and nextLevelSkip(e) then return true end end
    return false
end
function R.savedForNextTitle(title)
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    if type(r) ~= 'table' or not logRoom(r) then return false end
    local key = NS.U.titleKey(title)
    for _, e in ipairs(r.skip or {}) do
        if key and nextLevelSkip(e) and NS.U.titleKey(e.title) == key then return true end
    end
    return false
end
function R.takesTitle(title)
    if NS.DungeonRun and NS.DungeonRun.takesTitle(title) then return true end   -- QUEST-10c
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    local key = NS.U.titleKey(title)                                                   -- QUEST-21a
    for _, e in ipairs(type(r) == 'table' and r.take or {}) do if key and NS.U.titleKey(e.title) == key then return true end end
    return false
end
function R.debug()
    local r = NS.store and NS.store:get('questRoute', G.charKey())
    if type(r) ~= 'table' then return r end
    local out = {}
    for k, v in pairs(r) do out[k] = v end
    out.next = NS.store:get('questNext', G.charKey())                          -- QUEST-07g
    out.lastRun, out.lastErr = R.lastRun, R.lastErr                             -- QUEST-15d
    out.nextErr = R.nextState and R.nextState.err or nil
    return out
end

for _, e in ipairs({'ZONE_CHANGED_NEW_AREA', 'ZONE_CHANGED', 'PLAYER_LEVEL_UP', 'QUEST_ACCEPTED', 'QUEST_TURNED_IN', 'QUEST_REMOVED',
        'QUEST_LOG_UPDATE'}) do                                             -- QUEST-15d: the route follows his log
    G.on(e, function() R.soon() end)
end
G.on('PLAYER_LOGIN', function() R.soon(5) end)
G.on('PLAYER_REGEN_ENABLED', function() if R.afterFight then R.soon(1) end end)
