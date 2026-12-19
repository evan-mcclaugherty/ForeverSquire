-- ForeverSquire mode: Party (squire/spec/party.md; ArthasForever2's Game/Partner.lua, Game/Together.lua and
-- Game/PartyDungeon.lua: QUEST-13a..q, JOURNEY-08; the design he chose 11-28).
-- One journey for two at any level gap: quests the lower one can take, never above the higher one's level, highest
-- first, a quest both can take before one only the lower one can (the higher one helps on those, seeing them as its
-- "Help" rows). The app compiles it through a Sync that only the leading copy reloads for (the party leader's, QUEST-13i); the other copy gets its steps over the party link. Until it is there, the leader's own journey leads,
-- skipping the quests the partner cannot take.
-- Party takes over from the mode he was in when his partner's copy is heard in his party; End (his own mode picked, or
-- /fsparty end) gives that mode back, Resume (Party picked, or /fsparty resume) returns, and leaving the party gives it
-- back. In a town only what leaving needs shows (QUEST-13l): the Director's Now needs and the leaving kit, a bank drop-off
-- when the bags are nearly full, the shares and hand-ins between them; the journey leads at once, no meeting in town: they
-- meet at its first step (QUEST-13m2; was QUEST-13m's meeting spot, the flight master). A dungeon waiting for both comes first
-- (JOURNEY-08). Everything else of his waits on one line, "Your own: N for later".
local _, FS = ...
-- QUEST-13l, QUEST-13s (11-29: "it was trying to have her buy fishing equipment which in party mode should probably not
-- happen right?"): leaving town together only the fight kit is bought; what is neither the fight kit nor the adventure
-- waits for after the party: its rows, its vendor buys, its bank takes and its house searches (the Director's hides).
local HIDES = {Fishing = true, Crafting = true, Pace = true, ['Job board'] = true, Tailoring = true, Enchanting = true,
               ['Crafts to sell'] = true, ["Merchant's Favor"] = true, Flips = true, Library = true}
local P = FS.module('Party', {
    job = 'Play together: one journey for two, leave town together, meet, then go; a dungeon waiting for both first.',
    saved = {version = 1, limit = 100000},
    mode = {shows = {now = true, steps = true, kit = true}, hides = HIDES},
    settings = {
        {key = 'bagsLow', default = 6, min = 0, max = 30, step = 1,
         words = 'Free bag slots under which a bank drop-off is part of leaving town'},
        {key = 'meetYards', default = 20, min = 5, max = 80, step = 5, words = 'Yards that count as at the meeting spot'},
        {key = 'showSteps', default = 4, min = 1, max = 8, step = 1, words = 'Journey steps shown at a time'},
        {key = 'dungeonGap', default = 3, min = 0, max = 10, step = 1,
         words = "Levels over you a waiting dungeon's best quest may be"},
    },
})
P.SHARES = 3                 -- QUEST-13d: share rows shown at a time (ours)
P.PICKS = 2                  -- QUEST-13d: her quests to pick up shown at a time (ours)

local KIND_WORDS = {pick = 'Pick up', turn = 'Turn in', learn = 'Learn the flight path'}
local others = {left = 0, next = nil, waiting = 0}     -- the Director's last list, but ours: what leaving still needs
local lastInfo, lastPicks = nil, {}
local lastTrip = nil                     -- JOURNEY-08j: the rows of the dungeon picked for both, as last listed
local flatMemo

local function mine() return P:charSaved() end
local function me() return FS.game.me() end
local function partner() return FS.ask('Party link', 'partner') end
local function first(name) return (tostring(name or 'your partner'):match('^(%S+)')) end
local function controls() return FS.ask('Director', 'mode') == 'Party' end
local function plain(n) return n and (tostring(n):gsub('%-.*$', '')) or nil end
local function sameName(a, b)
    a, b = plain(a), plain(b)
    if not (a and b) then return false end
    return a == b or a:match('^(%S+)') == b or b:match('^(%S+)') == a
end
local function inTown()
    local t = FS.ask('Travel', 'inTown')
    if t ~= nil then return t end
    return FS.game.resting()
end
local mapNames
local function zoneOf(map)
    mapNames = mapNames or FS.ask('Quest data', 'mapNames') or {}
    return map and mapNames[map] or (map and ('map ' .. map)) or '?'
end

------------------------------------------------------------------------------------------------------------ who
local function myWho()
    local c = FS.ask('Characters', 'me') or {}
    local inLog, log = {}, {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and not e.failed then inLog[id] = true; log[id] = {complete = e.complete and true or nil} end
    end
    return {level = c.level or 1, xp = c.xp, xpMax = c.xpMax, raceId = c.raceId, classId = c.classId, class = c.class,
            side = c.side or FS.game.side(), done = FS.ask('Quests', 'doneSet') or {}, inLog = inLog, log = log, key = me(),
            name = FS.game.name(), ras = FS.ask('Quests', 'hisRaces')}                          -- JOURNEY-17d
end
-- Whether a character can take a quest: in its log, or offered to it now (QUEST-07e, Quest data's every rule).
local function canTake(qid, who)
    qid = tonumber(qid)
    if not (qid and who) then return false end
    if who.inLog and who.inLog[qid] then return true end
    local w = {level = who.level, raceId = who.raceId, classId = who.classId, done = who.done or {}, inLog = {},
               skill = who.skill, rep = who.rep, knows = who.knows, ras = who.ras}
    return FS.ask('Quest data', 'offeredTo', qid, w) == true
end
P.canTake = canTake
-- JOURNEY-36a (12-03, Ironforge: "this is the 2nd time in party mode where you are telling us to pick up camping 101
-- quests, that is not supposed to be in party mode": his Camping 101: First Aid and Fishing were offered to Lenna): a
-- profession quest (the quest data asks a skill, or an objective raises one) is each one's own, for playing alone:
-- never shared, never a pickup because the other has it, never taken by itself for the other
local function profQuest(id, e)
    local q = FS.ask('Quest data', 'quest', tonumber(id))
    if type(q) == 'table' and q.sk ~= nil then return true end
    for _, o in ipairs(type(e) == 'table' and e.objs or {}) do
        if tostring(o.name or ''):match('^[Rr]aise your .- skill to %d+') then return true end
    end
    return false
end
P.profQuest = profQuest
local function standing(w) return (w.level or 1) + (w.xp or 0) / math.max(1, w.xpMax or 1) end

function P.pairKey(a, b)
    a, b = tostring(a), tostring(b)
    if b < a then a, b = b, a end
    return a .. ' + ' .. b
end

----------------------------------------------------------------------------------------------- end and resume
local function ended(p)
    local e = (mine() or {}).ended
    return type(e) == 'table' and p ~= nil and sameName(e.name, p.name)
end
-- Party takes over when his partner is with him and he has not ended it for this partner.
function P.take()
    local p = partner()
    if not p or ended(p) or controls() then return end
    FS.game.say('Party with ' .. tostring(p.name) .. ': your journey together leads. The Party button ends it (MODE-03).')
    P:announce('takeOver')
end
function P.endIt(say)
    local p = partner()
    local s = mine()
    s.ended = {name = p and p.name or (s.ended and s.ended.name), at = FS.game.time()}
    s.went = nil
    if say then FS.game.say('Party ended: your own list is back. Mode › Party (or /fsparty resume) picks it up again.') end
    if controls() then P:announce('giveBack') end
end
function P.resume(say)
    local s = mine()
    s.ended = nil
    if say then FS.game.say('Party on again: your journey together.') end
    P.take()
end

------------------------------------------------------------------------------------------------- the journey
-- A journey step flattened: {n, kind, q, title, who, npc, what, map, x, y, node, zone, for = 'both'|'low'}.
local function fill(s)
    if s.q and not s.title then
        local q = FS.ask('Quest data', 'quest', s.q)
        s.title = q and q.n or ('quest ' .. s.q)
    end
    if s.npc and not s.who then
        local n = FS.ask('Quest data', 'npc', s.npc)
        s.who = n and n.name or nil
    end
    s.zone = s.zone or zoneOf(s.map)
    return s
end
local function flatten(visits)
    local out = {}
    for _, v in ipairs(visits or {}) do
        for _, st in ipairs(v.steps or {}) do
            local s = {}
            for k, val in pairs(st) do s[k] = val end
            s.zone = v.zone
            s.lvlIn, s.lvlOut, s.vmins = v.lvlIn, v.lvlOut, v.mins                              -- JOURNEY-35
            out[#out + 1] = s
        end
    end
    return out
end

-- OTHER-11ac (12-05, Brightwell and Lenna in Hall of Thanes, Party mode, 0.7.547: 145-160 ms stutters every few seconds, his saved slow frames each "Party | ask steps" 145-160 ms and 625 KB, "its so bad right now"): the journey's steps flattened and filled (their
-- quest's title, the giver's name, the zone) once for each journey (its source, stamp and size, the app's or his own
-- table), not again on every word of hers or line of his log
local baseMemo
local function baseOf(source, stamp, interim, src)
    local key = table.concat({tostring(source), tostring(stamp), tostring(interim), tostring(#src),
                              source ~= 'link' and tostring(src) or ''}, '|')
    if baseMemo and baseMemo.key == key then return baseMemo.raw, key end
    local raw
    if source == 'link' then
        raw = {}
        for i, s0 in ipairs(src) do
            local s = {}
            for k, v in pairs(s0) do s[k] = v end
            raw[i] = s
        end
    else
        raw = flatten(src)
    end
    for _, s in ipairs(raw) do fill(s) end
    baseMemo = {key = key, raw = raw}
    return raw, key
end
local built                   -- OTHER-11ac: the last journey made, {sig, j}

-- The journey the two follow now: {source, stamp, interim, low, high, to, steps}. The leader's: the app's journey for
-- two, else its own journey without the quests the partner cannot take. The other copy's: what the leader told,
-- filtered the same way by itself when it is the leader's own.
function P.journey()
    -- OTHER-11z: one To do asks it for each of its rows (questOf, ten in a list), so it is made once a frame; whatever
    -- changes it clears the memo (flatMemo = nil)
    if flatMemo and flatMemo.frame == FS.game.now() then return flatMemo.j end
    local p = partner()
    if not p then return nil end
    local leads = FS.ask('Party link', 'leads')
    local pw = FS.ask('Party link', 'who')
    local w = myWho()
    local pkey = p.key or p.name
    local src, interim, low, high, stamp, to, source
    if leads then
        local j2 = type(FS.journeys2) == 'table' and FS.journeys2[P.pairKey(me(), pkey)] or nil
        if type(j2) == 'table' then
            src, interim, low, high, stamp, to, source = j2.visits, false, j2.low, j2.high, j2.stamp, j2.to, 'app'
        else
            local own = type(FS.journeys) == 'table' and FS.journeys[me()] or nil
            if type(own) == 'table' then src, interim, stamp, to, source = own.visits, true, own.stamp, own.to, 'own' end
        end
    else
        local j = FS.ask('Party link', 'journey')
        if type(j) == 'table' and type(j.steps) == 'table' then
            src, interim, low, high, stamp, to, source = j.steps, j.interim, j.low, j.high, j.stamp, j.to, 'link'
        end
    end
    if not src then return nil end
    local memoKey = table.concat({tostring(p.name), tostring(source), tostring(stamp), tostring(interim), tostring(p.logAt),
                                  tostring(p.doneAt), tostring(p.level), #(FS.ask('Quests', 'log') or {})}, '|')
    if flatMemo and flatMemo.key == memoKey then flatMemo.frame = FS.game.now(); return flatMemo.j end
    local raw, baseKey = baseOf(source, stamp, interim, src)
    if not (low and high) then
        local mineHigher = standing(w) >= standing(pw or {})
        low, high = mineHigher and pkey or me(), mineHigher and me() or pkey
    end
    local iAmLow = sameName(low, me()) or low == me()
    local steps = {}
    -- until the journey for two is there: the leader skips what the partner cannot take, the other copy what it cannot
    -- take itself; a chain's next step counts as open once the journey has turned in the step before it
    local target = leads and pw or w
    local willDone = setmetatable({}, {__index = target and target.done or {}})
    local decided = {}
    local view = target and setmetatable({done = willDone}, {__index = target}) or nil
    local keeps, bits = {}, {}
    for i, s in ipairs(raw) do
        -- a quest step with no quest (a travel leg an older copy told as an objective) is nothing to do
        local keep = not ((s.kind == 'pick' or s.kind == 'turn' or s.kind == 'obj') and not tonumber(s.q))
        if interim and s.q and s.kind ~= 'learn' then
            local q = tonumber(s.q)
            if decided[q] == nil then
                -- a quest the journey never picks up (his own, carried) is the other's only once it is in its log too:
                -- shared, it joins
                if s.kind == 'pick' then decided[q] = view ~= nil and canTake(q, view) or false
                else decided[q] = target ~= nil and target.inLog ~= nil and target.inLog[q] == true end
            end
            keep = decided[q]
            if keep and s.kind == 'turn' then rawset(willDone, q, true) end
        end
        keeps[i] = keep and true or false
        bits[i] = keep and '1' or '0'
    end
    -- OTHER-11ac: the same steps kept, for the same two, the same lower one, the same journey: the last one made stands
    local sig = table.concat({baseKey, tostring(p.name), tostring(low), tostring(high), tostring(iAmLow), tostring(to),
                              table.concat(bits)}, '|')
    if built and built.sig == sig then
        flatMemo = {key = memoKey, j = built.j, frame = FS.game.now()}
        return built.j
    end
    for i, s0 in ipairs(raw) do
        if keeps[i] then
            local s = {}
            for k, v in pairs(s0) do s[k] = v end
            s['for'] = s['for'] or 'both'
            -- JOURNEY-34: the higher one's quests ('high') the lower one helps with, as the higher one helps with his
            s.help = ((s['for'] == 'low' and not iAmLow) or (s['for'] == 'high' and iAmLow)) or nil
            s.n = #steps + 1
            steps[#steps + 1] = s
        end
    end
    local j = {source = source, stamp = stamp, interim = interim, low = low, high = high, to = to, steps = steps,
               iAmLow = iAmLow}
    built = {sig = sig, j = j}
    flatMemo = {key = memoKey, j = j, frame = FS.game.now()}
    return j
end

-- Whether a step is done: his own by his log and finished quests (as Leveling reads them); a step he helps on by his
-- partner's (her log as her copy told it: o open, c complete).
local travelPassed = {}       -- [map .. ':' .. step] = true: a travel leg arrived (kept while the game runs)
-- OTHER-11ac: one read of his log and finished quests for a pass over the steps (P.next's, the way's), each step's done
-- and held reading them, not asking each a step (the turn-ins along the way walk every step: ~1,200 asks a walk)
function P.passOf()
    local log = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do if e.id ~= nil then log[e.id] = true end end
    return {log = log, done = FS.ask('Quests', 'doneSet') or {}}
end
-- QUEST-42: a battleground's quest in a plan made before: none of its steps (read once a quest)
local pvpQuest = {}
local function isPvp(q)
    local v = pvpQuest[q]
    if v == nil then v = FS.ask('Quest data', 'isPvp', q) == true; pvpQuest[q] = v end
    return v
end
function P.stepDone(s, pw, c)
    if s.kind == 'learn' then return s.node ~= nil and FS.ask('Travel', 'knows', s.node) == true end
    if s.kind == 'travel' then                                     -- JOURNEY-13: done on its map, and stays done
        local k = tostring(s.toMap) .. ':' .. tostring(s.n)
        if travelPassed[k] then return true end
        local here = FS.ask('Travel', 'here') or {}
        if s.toMap ~= nil and here.map == s.toMap then travelPassed[k] = true; return true end
        return false
    end
    local q = tonumber(s.q)
    if not q then return false end
    if isPvp(q) then return true end                                                                -- QUEST-42
    if s.help then
        if not pw then return false end
        if pw.done[q] then return true end
        if s.kind == 'pick' then return pw.inLog[q] == true end
        -- JOURNEY-34c (12-02: "its stuck on having me help lenna turn a quest in but she's already turned it in": her
        -- finished list never brought Silvia's Sword): her log, told at once, is the word: gone from it, it is done
        if s.kind == 'obj' then
            local oi = P.objIndex(s, q)                                                    -- JOURNEY-34d: hers done
            if oi and pw.objs and pw.objs[q] and pw.objs[q][oi] then return true end
            return not pw.inLog[q] or (pw.log[q] ~= nil and pw.log[q].complete == true)
        end
        if s.kind == 'turn' then return not pw.inLog[q] end
        return false
    end
    local mine = P.ownDone(s, q, c)
    -- JOURNEY-34b (12-02: "neither of our companion are n sync, she's on a completely different todo than i am": his copy
    -- had the Duskwood Missions picked up and went on to their kills, hers still had the pickups): a pickup or turn-in
    -- for both is done when both have done it, so the two copies stand on the same step (the kills count for each)
    if mine and s['for'] == 'both' and (s.kind == 'pick' or s.kind == 'turn') and not P.partnerDone(s, q, pw) then
        return false
    end
    return mine
end
-- JOURNEY-34d: an objective step's place in its quest's objectives (the quest data's order): the plan's own, else by
-- its name
local objNames = {}               -- quest id -> its objectives' names, read once
function P.objIndex(s, q)
    if tonumber(s.oi) and tonumber(s.oi) > 0 then return tonumber(s.oi) end
    local want = tostring(s.what or ''):lower()
    if want == '' then return nil end
    local names = objNames[q]
    if not names then
        names = {}
        for i, o in ipairs(FS.ask('Quest data', 'objectives', q) or {}) do names[i] = o.name or '' end
        objNames[q] = names
    end
    for i, name in ipairs(names) do
        local n = tostring(name or ''):lower()
        if n ~= '' and (n == want or n:find(want, 1, true) or want:find(n, 1, true)) then return i end
    end
    return nil
end
function P.ownDone(s, q, c)
    if c then
        if c.done[q] == true then return true end
    elseif FS.ask('Quests', 'done', q) == true then return true end
    local inLog
    if c then inLog = c.log[q] == true else inLog = FS.ask('Quests', 'inLog', q) == true end
    if s.kind == 'pick' and s.startItem and not inLog then                       -- QUEST-36: looted, BAG-06 starts it
        return (tonumber(FS.ask('Characters', 'count', tonumber(s.startItem) or s.startItem, 'bags')) or 0) > 0
    end
    if s.kind == 'pick' then return inLog end
    if s.kind == 'obj' then return inLog and FS.ask('Quests', 'objectiveDone', q, s.what) == true end
    return false
end
-- JOURNEY-34b: what the partner's copy told: a pickup done when it is in her log, finished, or not hers to take; a
-- turn-in when finished, or no longer in her log.
function P.partnerDone(s, q, pw)
    if not pw then return true end
    if pw.done and pw.done[q] then return true end
    if s.kind == 'pick' then return (pw.inLog and pw.inLog[q]) == true or not canTake(q, pw) end
    if s.kind == 'turn' then return not (pw.inLog and pw.inLog[q]) end
    return true
end

-- QUEST-22f (12-02, before his first party with Farstride: Party never read Quests' holds, so a giver he had marked not
-- here, Field Captain Palandar's sixteen Duskwood Missions, would have led both of them there): a pickup the game will not
-- offer, at a giver marked not here or with his log full, and a turn-in at an NPC marked not here, are passed over as
-- Leveling greys them (Quests' stepHold); `all` counts them anyway (every step done means done, never held: no Sync loop).
-- QUEST-30 (12-04, From the Ashes: "had us meet at captain stoutfist with no one having anything to turn in"; the quest
-- data has no objectives for it, so the plan put its turn-in right after the pickup): a turn-in is passed over while its
-- quest is unfinished in his log, and one for both (or his help with hers) while it is unfinished in hers (her copy's
-- word), so both copies go past it together and the meeting spot is the next step's (QUEST-30b).
local function unfinished(s, pw)
    local q = tonumber(s.q)
    if not q or s.kind ~= 'turn' then return false end
    if FS.ask('Quests', 'objectivesLeft', q) then return true end
    if (s['for'] == 'both' or s.help) and pw and pw.inLog and pw.inLog[q] then              -- hers: her log's word
        local l = pw.log and pw.log[q]
        return l ~= nil and l.complete ~= true
    end
    return false
end
local goneOf, favorOf, randomOf = {}, {}, {}   -- OTHER-11ac: the quest data's word on a quest, read once (it never changes)
local function dataSays(memo, what, q)
    local v = memo[q]
    if v == nil then v = FS.ask('Quest data', what, q) and true or false; memo[q] = v end
    return v
end
local function held(s, pw, c)
    local q = tonumber(s.q)                                                              -- DATA-24: a gone giver's
    local inLog = q and (c and c.log[q] == true or (not c and FS.ask('Quests', 'inLog', q)))
    if q and not inLog and dataSays(goneOf, 'gone', q) then return true end
    if q and not inLog and dataSays(favorOf, 'favorQuest', q) then return true end         -- JOURNEY-17f
    if q and not inLog and s.kind == 'pick' and s.startItem and dataSays(randomOf, 'randomDrop', q) then  -- QUEST-36a
        return true
    end
    if s.kind ~= 'pick' and s.kind ~= 'turn' then return false end
    if unfinished(s, pw) then return true end                                            -- QUEST-30
    local h = FS.ask('Quests', 'stepHold', s.kind, s.q, s.npc)
    if not h then return false end
    if s.kind == 'turn' then return h == FS.ask('Quests', 'notHereTurnWords') end
    return true
end
-- QUEST-21e (12-13, Menethil Harbor: "i just said on the companion here, but no such quest... which there wasn't... so
-- that means it should automatically remove the, "Turn in" for thee quest i never picked up": his "Here, but no such
-- quest" on Nek'rosh's Gambit at Captain Stoutfist, then "Turn in Nek'rosh's Gambit · Dragonmaw Catapult" led and "Pick
-- up Defeat Nek'rosh" after it): a quest whose pickup is held for him (not offered, under its level, its giver not here,
-- a full log...) and not in his log has none of its later steps on his list (an objective, the turn-in), as Leveling's
-- (QUEST-21d); and a pickup that needs such a quest first (the quest data's pg, or every one of its p1; QUEST-28d's way)
-- is held with it. A step he helps her with is hers, never held this way.
-- QUEST-21g (12-13, Wetlands: "THERE was nothing heree": Pick up Old Habits at the Tattered Spellbook in the Angerfang
-- Encampment, a book the game shows only once From the Ashes is turned in, From the Ashes still in his log): a pickup
-- waits while an earlier quest the quest data asks first is not done (its pg, every one; its p1, any one), the app's own
-- rule (prereq_ok), and its later steps with it (QUEST-21e's way); one whose turn-in leads before it, or complete in his
-- log (handed in first), counts as done. Read once a quest.
local needOf = {}
local function waitsEarlier(q, c, coming)
    local need = needOf[q]
    if need == nil then
        local d = FS.ask('Quest data', 'quest', q)
        local pg, p1 = d and d.pg or {}, d and d.p1 or {}
        need = (#pg > 0 or #p1 > 0) and {pg = pg, p1 = p1} or false
        needOf[q] = need
    end
    if not need then return false end
    local done = c and c.done or FS.ask('Quests', 'doneSet') or {}
    local function ok(p)
        p = tonumber(p) or -1
        return done[p] or coming[p] or (c and c.log[p] and not FS.ask('Quests', 'objectivesLeft', p))
    end
    for _, p in ipairs(need.pg) do if not ok(p) then return true end end
    if #need.p1 == 0 then return false end
    for _, p in ipairs(need.p1) do if ok(p) then return false end end
    return true
end
-- QUEST-30c (12-13, From the Ashes: "is this a drop from a mob i'm supposed to get?"; the quest data has no objectives
-- for it, so the plan had none and QUEST-30 only passed its turn-in over, leaving the four Attack Plans in the Angerfang
-- Encampment unsaid): a turn-in passed over for his objectives left, its quest with no objective step of the plan still
-- to do, leads to its first objective not done, where the quest data puts it, else the game's marker. Its row is the
-- turn-in's (same step number); once the objectives are done the turn-in leads again.
local function openObjective(s)
    local q = tonumber(s.q)
    if not (q and FS.ask('Quests', 'objectivesLeft', q)) then return nil end
    local o
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if tonumber(e.id) == q then
            for _, x in ipairs(e.objs or {}) do if not x.done then o = x; break end end
            break
        end
    end
    local pl = FS.ask('Leveling', 'objectivePlace', q, o) or FS.game.questPlace(q)
    return {kind = 'obj', q = s.q, n = s.n, title = s.title, zone = s.zone, ['for'] = s['for'], mins = s.mins,
            what = o and o.name or nil, map = pl and pl.map or nil, x = pl and pl.x or nil, y = pl and pl.y or nil,
            fromTurn = true}
end
-- QUEST-30c: the step a row (its step number) stands for: the plan's, or the objective leading in place of its turn-in
-- (a turn-in with his objectives left is never a row of its own)
function P.stepAt(j, n)
    local s = n and j and j.steps and j.steps[n]
    if s and s.kind == 'turn' and not s.help then return openObjective(s) or s end
    return s
end
function P.next(j, n, all)
    local out = {}
    if not j then return out end
    local pw = FS.ask('Party link', 'who')
    local c = P.passOf()                                                                 -- OTHER-11ac
    local passed, objOpen, coming = {}, {}, {}                                           -- QUEST-21e; 30c; 21g
    for _, s in ipairs(j.steps) do
        if not P.stepDone(s, pw, c) then
            local q = not all and not s.help and tonumber(s.q) or nil
            local inLog = q and c and c.log[q] == true
            if q and s.kind == 'obj' then objOpen[q] = true end
            if q and not inLog and ((s.kind ~= 'pick' and passed[q])
                                    or (s.kind == 'pick' and waitsEarlier(q, c, coming))) then  -- QUEST-21g
                if s.kind == 'pick' then passed[q] = true end                          -- left out with its quest's
            elseif all or not held(s, pw, c) then
                out[#out + 1] = s
                if s.kind == 'turn' and tonumber(s.q) then coming[tonumber(s.q)] = true end
                if #out >= (n or 1) then break end
            elseif q and s.kind == 'pick' and not inLog then
                passed[q] = true
            elseif q and s.kind == 'turn' and inLog and not objOpen[q] then                     -- QUEST-30c
                local o = openObjective(s)
                if o then
                    objOpen[q] = true
                    out[#out + 1] = o
                    if #out >= (n or 1) then break end
                end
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
end
-- 11-29 (his debug: "Party.lua:272: attempt to concatenate field '?' (a nil value)", Party stopped and the party
-- mode with it): a journey's travel leg (JOURNEY-13) is worded as Leveling words it, and no step's words can stop Party.
local function travelWords(s)
    if s.how == 'flight' then                                                                -- JOURNEY-35
        return FS.ask('Leveling', 'flightWords', s)
            or ('Fly to ' .. tostring(s.dest or s.to) .. (s.who and (' · ' .. tostring(s.who)) or ''))
    end
    if s.how == 'boat' then return FS.ask('Leveling', 'boatWords', s) or ('Take the boat, on to ' .. tostring(s.to)) end
    if s.how == 'teleport' then return 'Cast ' .. tostring(s.spellName) .. ' · for ' .. tostring(s.to) end
    return 'Travel to ' .. tostring(s.to)
end
-- JOURNEY-34e (12-02: "we have no way of knowing how many we have killed and how many we have left to kill ... whether
-- i'm helping lenna or she's helping me"): her count of an objective, as her copy told it ("6/10"), or nil
function P.partnerCount(s)
    local q = tonumber(s.q)
    local c = q and FS.ask('Party link', 'counts')
    local oi = c and c[q] and P.objIndex(s, q)
    local e = oi and c[q][oi]
    return e and (tostring(e.have) .. '/' .. tostring(e.need)) or nil
end
-- QUEST-40n (12-05: "when questing with willla and we're on the same quest i also need to know how many SHE has left to
-- gather/kill/whatever"): for Leveling's rows (Level a friend, or any party with her copy linked), "Lenna 6/10" of a
-- step's objective as her copy told it; nil when her log lacks the quest
P:answer('partnerCount', function(s)
    if type(s) ~= 'table' or not tonumber(s.q) then return nil end
    local c = P.partnerCount(s)
    local p = c and partner()
    return p and (first(p.name) .. ' ' .. c) or nil
end)
local function wordsOf(s)
    if s.kind == 'obj' then
        local mineC = not s.help and progressOf(s) or nil
        local theirs = P.partnerCount(s)
        local what = (s.what and s.what ~= '' and s.what) or s.title
        local count = s.help and theirs or mineC
        -- a quest for both: his count, then hers
        local p = partner()
        local hers = (not s.help and s['for'] == 'both' and theirs and p) and (' · ' .. first(p.name) .. ' ' .. theirs) or ''
        if s.okind == 'buy' then                                                 -- JOURNEY-38a: bought from a vendor
            return 'Buy ' .. tostring(what) .. (count and (' ' .. count) or '') .. hers
                .. ((s.mobName and s.mobName ~= '') and (' from ' .. s.mobName) or '') .. ' · ' .. tostring(s.title)
        end
        return tostring(what) .. (count and (' ' .. count) or '') .. hers .. ' · ' .. tostring(s.title)
    end
    if s.kind == 'learn' then return KIND_WORDS.learn .. ' · ' .. tostring(s.who or s.node) end
    if s.kind == 'travel' then return travelWords(s) end
    if s.kind == 'pick' and s.startItem then                                    -- QUEST-36: looted, it starts the quest
        return 'Loot ' .. tostring(s.what) .. ((s.mobName and s.mobName ~= '') and (' from ' .. s.mobName) or '')
            .. ' · starts ' .. tostring(s.title)
    end
    return tostring(KIND_WORDS[s.kind] or s.kind) .. ' ' .. tostring(s.title) .. (s.who and s.who ~= '' and (' · ' .. s.who) or '')
end
-- UI-67b (12-02, before his party with Lenna: "add a separate section ... On your way ... make it clear what i'm
-- supposed to kill on my way"): a background objective of a quest in his log (QUEST-27) that the journey reaches later is
-- a row of the On your way section, its count and its quest, done as they pass; never where the To do leads.
P.WAY_ROWS = 8
local function wayLong(s)
    local pr = progressOf(s)
    local count = pr and (' ' .. pr) or ''
    if s.okind == 'item' then
        local from = (s.mobName and s.mobName ~= '' and s.mobName) or s.nearName                    -- UI-67d
        return 'Loot ' .. tostring(s.what) .. count .. (from and (' from ' .. from) or '') .. ' · ' .. tostring(s.title)
    end
    if s.okind == 'object' then return 'Use ' .. tostring(s.what) .. count .. ' as you pass · ' .. tostring(s.title) end
    return 'Kill ' .. tostring(s.what) .. count .. ' · ' .. tostring(s.title)
end
-- UI-67c (12-05: "i love the design of this but its too much information. just put like the name of what to kill and
-- the number of what me and lenna have killed. don't need to see the quest level or name. so like, 'Stonetusk Boar
-- · Lenna 0/6'"): what to kill (the mob an item drops from, else the thing itself), his count, then hers:
-- "Stonetusk Boar 1/6 · Lenna 0/6"; the long words (what to loot or use, and its quest) are the row's hover.
local function wayWords(s)
    local pr = progressOf(s)
    local name = s.nearName                                                                   -- UI-67d
        or ((s.okind == 'item' and s.mobName and s.mobName ~= '') and s.mobName or tostring(s.what))
    local hc = P.partnerCount(s)
    local p = hc and partner()
    return name .. (pr and (' ' .. pr) or '') .. (p and (' \194\183 ' .. first(p.name) .. ' ' .. hc) or '')
end
-- UI-67d (12-05, with Lenna in the Maclures' field picking Duskweed Petals, An Enticing Offer's step planned after
-- Goldtooth's: "it doesn't show this quest anywhere in our tracker?"): first, an objective further on than the steps
-- shown whose spawns are within Leveling's L.LOOSE_NEAR yards of him, named by what he meets there.
-- OTHER-11ac (12-05, Brightwell and Lenna in Hall of Thanes, Party mode, 0.7.547: 145-160 ms stutters every few seconds, his saved slow frames each "Party | ask steps" 145-160 ms and 625 KB: looked at every 2 s as he walked, ~20 ms, 40 asks of his log a look): his log read
-- once a look
function P.wayRows(j, lead, shown)
    local out, near, seen, twice = {}, {}, {}, {}
    if not j then return out end
    local pw = FS.ask('Party link', 'who')
    local c = P.passOf()
    local hereMap = (FS.ask('Travel', 'here') or {}).map
    for _, s in ipairs(shown or {}) do
        seen[s] = true
        twice[tostring(s.q) .. ':' .. tostring(tonumber(s.oi) or s.what)] = true
    end
    for _, s in ipairs(j.steps) do
        if s.kind == 'obj' and not s.help and s ~= lead and c.log[tonumber(s.q) or -1]
                and not P.stepDone(s, pw, c) then
            local key = tostring(s.q) .. ':' .. tostring(tonumber(s.oi) or s.what)
            if s.bg and not (s.map == nil or s.map == hereMap) then
                -- UI-67e (12-07, Loch Modan: "'on your way' says stuff in westfall?"): a background objective is on his
                -- way only on the map he stands on; another map's waits for the journey to get there
            elseif s.bg then
                out[#out + 1] = {key = 'way' .. s.n, words = wayWords(s), section = 'way', look = 'obj',
                                 wait = 'The journey reaches it at step ' .. s.n .. '; until then do it as you pass (QUEST-27)',
                                 why = wayLong(s) .. '. On your way: done as you meet them, never a trip of its own '
                                     .. '(QUEST-27, UI-67b, 67c)'}
            elseif not seen[s] and not twice[key] then
                local sp = FS.ask('Leveling', 'nearSpot', s)
                if sp then
                    twice[key] = true
                    local c = {}
                    for k, v in pairs(s) do c[k] = v end
                    c.nearName = sp.name
                    near[#near + 1] = {key = 'way' .. s.n, words = wayWords(c), section = 'way', look = 'obj', near = true,
                                       wait = 'Here now: the journey reaches it at step ' .. s.n .. '; done as you meet them (UI-67d)',
                                       why = wayLong(c) .. '. On your way: its spawns are right here (UI-67d)'}
                end
            end
        end
    end
    for _, r in ipairs(out) do near[#near + 1] = r end
    while #near > P.WAY_ROWS do table.remove(near) end
    return near
end

local function stepRow(s, j, p, lead)
    if s.kind == 'travel' then s = FS.ask('Leveling', 'legHere', s, j.steps) or s end         -- JOURNEY-13e
    local name = first(p.name)
    local place = s.map and s.x and {map = s.map, x = s.x, y = s.y, name = (s.kind ~= 'obj' and s.who) or s.what, npc = s.npc}
    -- QUEST-20d (12-07: "don't you have access to the atual quest mobs location ? i'm in the biggest zone of the quest blue area and you keep telling me to go to an area where there are little to no spiders for quest Thelsamar Blood Sausages"): the leading objective sweeps its spawns
    -- as Leveling's does (QUEST-20b, 20c, 20d), in the area that pays most, never the plan's one spot
    if lead and s.kind == 'obj' and place then place = FS.ask('Leveling', 'sweepPlace', s) or place end
    -- JOURNEY-13a/b/c (12-02, Darkshire: "my hearth is in iron forge why is it having me fly there"): a travel leg goes
    -- as Leveling's does: from where he is when he is off its start (a hearth, a teleport), or by his Hearthstone when it
    -- starts the quicker way; "Travel to <zone>", led to the plan's first step there
    if s.kind == 'travel' and s.how ~= 'teleport' then
        local dest, _, reason, bindName = FS.ask('Leveling', 'rerouteIn', s, j.steps)
        if dest then
            return {key = 'step' .. s.n, words = 'Travel to ' .. tostring(s.to),
                    why = string.format('%s, step %d of %d · for you and %s · your journey together', tostring(s.zone or '?'),
                        s.n, #j.steps, name) .. (FS.ask('Leveling', 'rerouteWhy', s, reason, bindName) or ''),
                    place = dest, minutes = s.mins}
        end
    end
    local whose = s.help and (name .. "'s quest: you help")
        or ((s['for'] == 'low' or s['for'] == 'high') and 'yours: ' .. name .. ' helps') or ('for you and ' .. name)
    -- JOURNEY-34b: a step for both this copy has done, the partner not yet: his help with hers
    local q = tonumber(s.q)
    local waitsHer = not s.help and s['for'] == 'both' and q and (s.kind == 'pick' or s.kind == 'turn') and P.ownDone(s, q)
    if waitsHer then whose = name .. ' still to do it: you help' end
    local words = ((s.help or waitsHer) and ('Help ' .. name .. ': ') or '') .. wordsOf(s)
    local why = string.format('%s, step %d of %d · %s · %s', tostring(s.zone or '?'), s.n, #j.steps, whose,
                j.interim and "the leader's own journey until the app has planned yours" or 'your journey together')
    -- ROUTE-25: a step he marked the way in to leads to its entrance while he is outdoors
    local e = place and (s.kind == 'obj' or s.kind == 'pick' or s.kind == 'turn')
        and FS.ask('Way in', 'entrance', {q = s.q, kind = s.kind, what = s.what}, place)
    if e then
        place, words, why = e, FS.ask('Way in', 'words', words) or words, why .. (FS.ask('Way in', 'why', e) or '')
    end
    return {key = 'step' .. s.n, words = words, why = why, place = place, minutes = s.mins,
            flyTo = (s.kind == 'travel' and s.how == 'flight') and s.dest or nil}         -- ROUTE-23a: its node glows
end

-------------------------------------------------------------------------------------------- the Sync (the leader)
-- The journey for two is asked of the app when there is none for the two, when the lower one has reached the level it
-- was planned past, or when every step is done; once for each, so a missing app never loops. Only the leading copy asks.
function P.check()
    if not controls() or P.friendRole() then return end                     -- QUEST-40: no plan for two
    local p = partner()
    if not (p and p.logAt and p.doneAt) then return end                -- her log and finished quests heard first
    if not FS.ask('Party link', 'leads') then return end
    local pkey = p.key or p.name
    local key = P.pairKey(me(), pkey)
    local j2 = type(FS.journeys2) == 'table' and FS.journeys2[key] or nil
    local w, pw = myWho(), FS.ask('Party link', 'who') or {}
    local lowLevel = math.min(w.level or 1, pw.level or 1)
    local want, why
    -- JOURNEY-10d (12-02, his pick for his own plan, JOURNEY-10a: "so do we really need to sync after every level then if
    -- we have the whole plan?" - only when needed): the plan for two is asked again when the lower one reaches the last
    -- level it was made for, never at each level inside it
    if type(j2) ~= 'table' then want, why = true, 'no journey for you two yet'
    elseif tonumber(j2.to) and lowLevel >= tonumber(j2.to) then want, why = true, 'level ' .. lowLevel .. ' reached'
    elseif FS.ask('Leveling', 'focusOpens', lowLevel, j2) then                          -- JOURNEY-33
        want, why = true, FS.ask('Leveling', 'focusOpens', lowLevel, j2)
    elseif FS.ask('Leveling', 'routeOld', j2, mine()) then                              -- JOURNEY-10e: once
        want, why = true, FS.ask('Leveling', 'routeOld', j2, mine())
        FS.ask('Leveling', 'routeAsked', j2, mine())
    else
        local j = P.journey()
        if j and j.source == 'app' and #P.next(j, 1, true) == 0 then want, why = true, 'every step done' end
    end
    if not want then return end
    local s = mine()
    local ask = key .. '|' .. lowLevel .. '|' .. tostring(type(j2) == 'table' and j2.stamp or '-')
    if s.askedFor == ask then return end
    s.askedFor, s.askedWhy = ask, why
    FS.link.request('journey2', 'plan the journey for you and ' .. first(p.name) .. ' (' .. why .. ')', 'Party')
end

-- JOURNEY-10d: asked by hand (the companion's Menu, or /fsparty plan): a new plan for the two from where he stands. Only
-- the leading copy asks the app; the other is told so.
function P.newPath()
    local p = partner()
    if not (controls() and p) then FS.game.say('Party: no partner in your party.'); return end
    if not FS.ask('Party link', 'leads') then
        FS.game.say('Only the leading copy asks the app: ask from ' .. first(p.name) .. "'s game, its Menu.")
        return
    end
    local s = mine()
    s.askedFor, s.askedWhy = 'asked|' .. tostring(FS.game.time()), 'you asked, from where you stand'
    FS.link.request('journey2', 'plan the journey for you and ' .. first(p.name) .. ' (you asked, from where you stand)',
        'Party', true)                                                  -- QUEST-13y: its Sync over the shares
    FS.game.say('A new path for you and ' .. first(p.name) .. ' from here: press the Quick button (Sync 1 of 2), then Sync 2 of 2 '
        .. 'once the app has made it.')
end
P:answer('newPath', function() P.newPath(); return true end)

-- What the leader tells the other copy: the journey from its first step not done, at most what the link carries.
local function toSend(j)
    if not j then return nil end
    local pw = FS.ask('Party link', 'who')
    local out, started = {}, false
    local edits = FS.ask('Director', 'planEdits')
    local dropped = type(edits) == 'table' and edits.dropped or {}
    local leg                                                       -- JOURNEY-13g: the travel leg before the first told
    for _, s in ipairs(j.steps) do
        -- JOURNEY-13g (12-13, was: a travel leg never told, so her copy had no "Fly to Wetlands" in Ironforge): a travel
        -- leg is told with the steps it leads to, and each copy flies it from where it stands (JOURNEY-13e); one he is
        -- past still goes ahead of the first step told on its map. A quest he dropped is no step of hers (JOURNEY-15a)
        if s.kind == 'travel' then
            if started then
                out[#out + 1] = {kind = 'travel', how = s.how, to = s.to, toMap = s.toMap, map = s.map, x = s.x, y = s.y,
                                 npc = s.npc, who = s.who, dest = s.dest, node = s.node}
            else
                leg = s
            end
        elseif not dropped[tonumber(s.q) or -1] and (started or not P.stepDone(s, pw)) then
            if not started and leg and leg.toMap == s.map and leg.how ~= 'teleport' then
                out[#out + 1] = {kind = 'travel', how = leg.how, to = leg.to, toMap = leg.toMap, map = leg.map, x = leg.x,
                                 y = leg.y, npc = leg.npc, who = leg.who, dest = leg.dest, node = leg.node}
            end
            started = true
            out[#out + 1] = {kind = s.kind, q = s.q, npc = s.npc, map = s.map, x = s.x, y = s.y, what = s.what, node = s.node,
                             ['for'] = s['for'], startItem = s.startItem, mobName = s.mobName}       -- QUEST-36
        end
    end
    return {stamp = j.stamp, interim = j.interim, low = j.low, high = j.high, to = j.to, steps = out}
end
-- Told once for each journey (and again when the steps it keeps for the two change: her log or finished quests heard),
-- once her log and finished quests are heard, so it is filtered for her.
local told
local function tellJourney(force)
    if P.friendRole() or not FS.ask('Party link', 'leads') then return end   -- QUEST-40: no plan for two
    local p = partner()
    if not (p and p.logAt and p.doneAt) then return end
    local j = P.journey()
    if not (j and j.source ~= 'link') then return end
    local key = table.concat({tostring(p.name), tostring(j.source), tostring(j.stamp), tostring(j.interim), tostring(j.low),
                              tostring(j.high), #j.steps}, '|')
    if key == told and not force then return end
    told = key
    P:announce('journey', toSend(j), true)
end

------------------------------------------------------------------------------------------- leaving town, sharing
local shareState = {}        -- [quest id] = {kind, at}: the game's answer, this party's
-- QUEST-13d, 13p: a quest in his log she can take and has not is his to share (the game's own share; never one the game
-- says cannot be shared); a quest in her log he can take, with a giver to go to, is his to pick up (taken at once when
-- she shares it).
-- QUEST-13z (12-03, Party: "her todo button keeps saying a share quest because i'm not accepting it because i don't
-- have the pre requisites"; his game: "Lenna Bumblewit's attempt to share quest "Search for Incendicite" failed. You must
-- complete all of the prerequisite quests first.", our quest data giving that quest no earlier quest): a share the game
-- refused for want of earlier quests is kept refused (this character's, by partner and quest) until that one has
-- finished another quest; our quest data cannot say which (Forever's own), the game can.
local function refusedOf()
    local s = mine()
    if not s then return {} end
    s.refused = s.refused or {}
    return s.refused
end
local function countOf(set) local n = 0; for _ in pairs(set or {}) do n = n + 1 end return n end
function P.refusedKey(name, id) return tostring(tostring(name):match('^(%S+)')) .. '|' .. tostring(id) end
function P.stillRefused(name, id, done)
    local k = P.refusedKey(name, id)
    local r = refusedOf()[k]
    if not r then return false end
    if countOf(done) > (tonumber(r) or 0) then refusedOf()[k] = nil; return false end
    return true
end
function P.refuse(name, id, done) refusedOf()[P.refusedKey(name, id)] = countOf(done) end
function P.shares(p, pw, only)
    local out = {}
    if not pw then return out end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and not e.failed and not e.complete and not pw.inLog[id] and not pw.done[id] and (not only or only[id])
                and not profQuest(id, e)                                                              -- JOURNEY-36a
                and canTake(id, pw) and FS.game.questPushable(id) ~= false
                and (shareState[id] or not P.stillRefused(p and p.name or '?', id, pw.done)) then      -- QUEST-13z
            out[#out + 1] = {id = id, title = e.title}
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end
function P.herQuests(p, pw, w)
    local out = {}
    if not pw then return out end
    for id in pairs(pw.inLog) do
        if not w.inLog[id] and not w.done[id] and not profQuest(id) and canTake(id, w)                   -- JOURNEY-36a
                and not P.stillRefused('me', id, w.done) then                                               -- QUEST-13z
            local q = FS.ask('Quest data', 'quest', id)
            local giver
            for _, npc in ipairs(q and q.sn or {}) do
                local n = FS.ask('Quest data', 'npc', npc)
                if n and n.map and (n.x or -1) >= 0 then giver = n; break end
            end
            -- QUEST-13w (12-02, Darkshire: "IN THE PLAN YOU Have her hearth to iron forge and you tell me to meet her in
            -- duskwood": his Search for Incendicite sent her copy to Pilot Stonegear in Kharanos): "at a giver he can
            -- reach": only a giver in the town he is in; else it waits for a share
            local place = giver and {map = giver.map, x = giver.x, y = giver.y}
            if giver and FS.ask('Travel', 'near', place) then                   -- QUEST-13p: none without a giver
                out[#out + 1] = {id = id, title = q.n, giver = giver}
            end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

local function sideOk(side)
    local mySide = FS.game.side()
    return not side or side == 'AH' or tostring(side):find(mySide, 1, true) ~= nil
end
local function nearest(ids)
    local best, bd
    for _, id in ipairs(ids or {}) do
        local n = FS.ask('World', 'npc', id)
        if n and n.map and sideOk(n.side) then
            local place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id}
            local d = FS.ask('Travel', 'yards', place)
            if d and (not bd or d < bd) then best, bd = place, d end
        end
    end
    return best, bd
end

-- QUEST-13r (11-29: "she has to click them manually one by one and they don't show up on the todo, and they are not
-- disappearing from her rows once she does share them"): one share at a time, each on his press (the To do's too); the
-- game answers in its own words. Taken, already on it or already done: the row goes. Declined or not eligible: greyed
-- with the answer for the rest of this party. Busy, log full, too far: greyed, offered again after 2 minutes. No answer
-- in 15 seconds: offered again.
P.SHARE_WAIT = 15            -- seconds a share waits for the game's answer (ours)
P.SHARE_RETRY = 120          -- seconds a share the partner could not take just now waits (ours)
local SETTLED = {accepted = true, onQuest = true, done = true}
local LASTING = {declined = 'declined it', invalid = 'cannot take it (the game says so)', notInParty = 'is not in your party',
                 prereq = 'needs its earlier quests first (the game says so)',                          -- QUEST-13z
                 refused = 'cannot take it (the game says so)'}
local AGAIN = {busy = 'is busy', logFull = "'s quest log is full", tooFar = 'is too far away', dead = 'is dead'}
local KEPT = {prereq = true}         -- QUEST-13z: kept past this party (the rest for this party, QUEST-13r)
local sharing                -- {id, at}: the share sent, its answer awaited
function P.shareHold(id, name)
    local t = FS.game.time()
    if sharing and sharing.id == id then
        if t - sharing.at < P.SHARE_WAIT then return 'wait', 'Shared: waiting for ' .. name .. "'s answer (QUEST-13r)" end
        sharing = nil
    end
    local s = shareState[id]
    if not s then return nil end
    if SETTLED[s.kind] then return 'gone' end
    if LASTING[s.kind] then return 'wait', name .. ' ' .. LASTING[s.kind] .. ' (QUEST-13r)' end
    if AGAIN[s.kind] and t - s.at < P.SHARE_RETRY then
        local words = AGAIN[s.kind]
        return 'wait', name .. (words:sub(1, 1) == "'" and '' or ' ') .. words .. ': offered again in a moment (QUEST-13r)'
    end
    shareState[id] = nil
    return nil
end
P:answer('shareState', function(id) local s = shareState[tonumber(id) or -1]; return s and s.kind or nil end)

-- QUEST-13l: what leaving town needs of Party's own: a bank drop-off when the bags are nearly full, the shares and her
-- quests to pick up, and his hand-ins here.
function P.leaving(p, pw, w, skip)
    local rows = {}
    skip = skip or {}
    local name = first(p.name)
    local size = 0                                                   -- his bags read at all (a free count of 0 else)
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do if type(c) == 'table' then size = size + (c.size or 0) end end
    local free = size > 0 and FS.ask('Characters', 'free') or nil
    local bank = free and free < P:setting('bagsLow') and nearest(FS.ask('World', 'places', 'bank'))
    if bank and not FS.ask('Travel', 'near', bank) then bank = nil end        -- QUEST-13w: only a bank in this town
    if bank then
        rows[#rows + 1] = {key = 'bank', words = 'Bank drop-off: ' .. free .. ' free bag slots' .. (bank and (' · ' .. bank.name) or ''),
                           why = 'Fewer than ' .. P:setting('bagsLow') .. ' free bag slots: what waits in the bank goes there before you leave (QUEST-13l)',
                           place = bank}
    end
    local shown = 0
    for _, sh in ipairs(P.shares(p, pw)) do
        if shown >= P.SHARES then break end
        local how, waitWords = P.shareHold(sh.id, name)                          -- QUEST-13r
        if not skip[sh.id] and how ~= 'gone' then
            shown = shown + 1
            rows[#rows + 1] = {key = 'share' .. sh.id, words = 'Share ' .. tostring(sh.title) .. ' with ' .. name,
                               why = name .. ' can take it and has not (QUEST-13d); the game shares it on your press',
                               wait = how == 'wait' and waitWords or nil,
                               button = true}                -- QUEST-13r: the To do's, one press a share, over the rest
        end
    end
    local picked = 0
    for _, q in ipairs(P.herQuests(p, pw, w)) do
        if picked >= P.PICKS then break end
        -- QUEST-15f, 15c, 22f (12-03: "i picked it up but my quest log was full and the addon wasn't aware of it": The
        -- Color of Blood led at 40/40): Leveling's holds, his log full the first: greyed, never a walk the game refuses
        local hold = FS.ask('Quests', 'stepHold', 'pick', q.id, q.giver.id)
        if hold ~= 'pass' then
            picked = picked + 1
            rows[#rows + 1] = {key = 'pick' .. q.id, words = 'Pick up ' .. tostring(q.title) .. ' · ' .. tostring(q.giver.name)
                                   .. ' (' .. name .. ' has it)',
                               why = 'In ' .. name .. "'s log and open to you (QUEST-13d); taken at once if " .. name .. ' shares it',
                               wait = hold,
                               place = {map = q.giver.map, x = q.giver.x, y = q.giver.y, name = q.giver.name, npc = q.giver.id}}
        end
    end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do                     -- his hand-ins in this town
        if e.complete and not e.failed then
            local q = FS.ask('Quest data', 'quest', e.id)
            local fin = q and q.fn and q.fn[1] and FS.ask('Quest data', 'npc', q.fn[1])
            local place = fin and fin.map and {map = fin.map, x = fin.x, y = fin.y, name = fin.name, npc = fin.id}
            if place and FS.ask('Travel', 'near', place) then
                rows[#rows + 1] = {key = 'turn' .. e.id, words = 'Turn in ' .. tostring(e.title) .. ' · ' .. tostring(fin.name),
                                   why = 'A hand-in here before you leave (QUEST-13l)', place = place}
            end
        end
    end
    return rows
end

-- QUEST-32d (12-03, "3. yes" to "Do you want Party mode to show your ready turn-ins along the way, the ones near where
-- the plan takes you two?"): a quest in his log ready to turn in that the plan for two does not carry for him, its
-- turn-in (the quest data's NPC, QUEST-32b) adding at most P.ALONG_MIN minutes to the walk between two of the plan's
-- steps (from where he stands to the first, or one step to the next: JOURNEY-01e's 3 minutes), is "Turn in X · NPC"
-- before the step it fits ahead of; a hand-in in this town stays QUEST-13l's.
P.ALONG_MIN = 3
P.ALONG_KEEP = 10
P.ALONG_STEPS = 200
-- OTHER-11aj (12-08, Loch Modan with Lenna: ~65 ms every 10 s and on each log message of hers, the walk below's P.next(j,
-- 200) and a travel point for each step): where the next steps go is worked out again only for a new journey, a change
-- of his finished objectives or log, her finished quests, or after P.ALONG_BASE seconds; each look in between fits the
-- ready turn-ins to it from where he stands
P.ALONG_BASE = 60
local alongAt, alongOut, alongJ = -1e9, nil, nil
local alongBase                  -- {j, key, at, pts = {where he stands (each look), the next steps' points...}}
local enderAt = {}               -- a quest's turn-in: {p = the quest data's place, n = its world point} or false
-- OTHER-11ac: the journey made again only when its steps changed (P.journey keeps the last), so what clears its memo
-- clears the turn-ins along it too: weighed again at once, as when every clear made a new journey
local function forgetJourney() flatMemo = nil; alongJ = nil end
P:listen('Quests.logChanged', function() alongOut = nil end)
local function worldOf(pl)
    if not (pl and pl.map and pl.x and pl.y) then return nil end
    local c, x, y = FS.game.toWorld(pl.map, pl.x, pl.y)
    if x then return {c = c, x = x, y = y} end
end
local function gap(a, b)
    if a and b and a.c == b.c then return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end
end
local function readyOf(e)
    if e.complete then return true end
    if #(e.objs or {}) == 0 then return false end
    for _, o in ipairs(e.objs) do if not o.done then return false end end
    return true
end
-- Each {id, title, who, place, before (the index of the step it goes ahead of, in P.next's order), minutes}.
function P.along(j)
    local t = FS.game.now()
    if alongOut and alongJ == j and t - alongAt < P.ALONG_KEEP then return alongOut end
    local out = {}
    alongAt, alongJ, alongOut = t, j, out
    if not j then return out end
    local b = alongBase
    local carried = b and b.j == j and b.carried
    if not carried then
        carried = {}
        for _, s in ipairs(j.steps or {}) do if tonumber(s.q) and not s.help then carried[tonumber(s.q)] = true end end
    end
    local ready, objs = {}, 0
    local log = FS.ask('Quests', 'log') or {}
    for _, e in ipairs(log) do
        local id = tonumber(e.id)
        for _, o in ipairs(e.objs or {}) do if o.done then objs = objs + 1 end end
        if id and not e.failed and not carried[id] and readyOf(e) then ready[#ready + 1] = e end
    end
    if #ready == 0 then return out end
    local p0 = partner()
    local key = #log .. ':' .. objs .. ':' .. tostring(p0 and p0.doneAt)                     -- OTHER-11aj
    if not (b and b.j == j and b.key == key and t - b.at < P.ALONG_BASE) then
        b = {j = j, key = key, at = t, carried = carried, pts = {false}, trav = {}}
        for _, s in ipairs(P.next(j, P.ALONG_STEPS)) do                      -- QUEST-32e: a travel step, where it goes
            b.pts[#b.pts + 1] = worldOf(FS.ask('Leveling', 'travelPoint', s, j.steps) or s) or false
            b.trav[#b.pts] = s.kind == 'travel' or nil                                         -- QUEST-32f
        end
        alongBase, enderAt = b, {}
    end
    local here = FS.ask('Travel', 'here') or {}
    local pts = b.pts
    pts[1] = here.wx and {c = here.continent, x = here.wx, y = here.wy} or false
    for _, e in ipairs(ready) do
        local id = tonumber(e.id)
        local en = enderAt[id]
        if en == nil then
            local ep = FS.ask('Leveling', 'enderPlace', e.id)
            en = ep and {p = ep, n = worldOf(ep)} or false
            enderAt[id] = en
        end
        local p = en and en.p
        local n = en and en.n
        local best, before
        for k = 2, #pts do
            -- QUEST-32f (12-13, "you had us both fly to ironforge because i think i had to turn one quest in in dun
            -- morough ... it was 180 experience. are you joking?": The Day After at Ozzie Togglevolt in Kharanos, "about 1
            -- min out of the way, before Travel to Wetlands", by the straight line from Stormwind to the Wetlands): beside
            -- a travel step (a flight, a boat, the way into a zone) there is no walk, so no turn-in fits there
            local walked = not (b.trav[k] or b.trav[k - 1])
            local a, b = pts[k - 1], walked and pts[k] or nil
            local ab = a and b and gap(a, b)
            local an, nb = a and n and gap(a, n), b and n and gap(n, b)
            if ab and an and nb and (not best or an + nb - ab < best) then best, before = an + nb - ab, k - 1 end
        end
        local mins = best and FS.ask('Travel', 'walkMinutes', best)
        if mins and mins <= P.ALONG_MIN then
            out[#out + 1] = {id = tonumber(e.id), title = e.title, who = p.who, before = before, minutes = mins,
                             place = {map = p.map, x = p.x, y = p.y, name = p.who, npc = p.npc}}
        end
    end
    table.sort(out, function(a, b) if a.before ~= b.before then return a.before < b.before end return a.id < b.id end)
    return out
end
function P.alongRow(a, steps)
    local hold = FS.ask('Quests', 'stepHold', 'turn', a.id, a.place.npc)
    if hold == 'pass' then return nil end
    local nxt = steps[a.before]
    local ahead = nxt and (nxt.title or nxt.what or nxt.to)
    return {key = 'along' .. a.id, words = 'Turn in ' .. tostring(a.title) .. ' · ' .. tostring(a.who),
            why = string.format('Ready to turn in; the plan for two does not carry it, and %s is about %d min out of the way%s '
                                .. '(QUEST-32d)', tostring(a.who), math.max(1, math.floor(a.minutes + 0.5)),
                                ahead and (', before ' .. tostring(ahead)) or ''),
            wait = hold, place = a.place}
end

-------------------------------------------------------------------------------------- a dungeon picked for both
-- JOURNEY-08a (12-03: "we are high enough level for some dungeons but haven't picked up the quest, that would be fun in
-- party mode together. what do i click on that starts us off on the path to get all the dungeon quests for a specific
-- dungeon, then takes us to the dungeon? and our companion ui's would sync together?"; QUEST-10c's Go, JOURNEY-08): in
-- Party, the Companion's "Go to a dungeon..." picks it for both copies (told over the party link): its shares, then
-- every pickup either one lacks, in one order both copies share (nearest next, from where the pick was made; a trip
-- wherever it is: his pick, never JOURNEY-01f's map-only), each "Pick up" for whoever lacks it and "Help Lenna: pick
-- up" for the other, then its entrance together. Inside it, after P.GO_FOR, or with "Stop going to X", it ends.
P.GO_FOR = 3 * 3600          -- QUEST-10g: 3 hours
-- JOURNEY-08m: its 3 hours count from the last time one of its quests was worked (P.goWorked), never while they are;
-- when it ends by the clock, the chat says so
function P.goSaved()
    local s = mine()
    local g = s and s.go
    if type(g) ~= 'table' or not g.name then return nil end
    if FS.game.time() - math.max(tonumber(g.at) or 0, tonumber(g.last) or 0) > P.GO_FOR then
        s.go = nil
        FS.game.say(string.format('Going to %s together ended: 3 hours with none of its quests worked on. The Dungeon '
                                  .. 'button picks it again (JOURNEY-08m).', tostring(g.name)))
        return nil
    end
    return g
end
-- JOURNEY-08n: the trip goes on through the run (was: it ended as they went in): in the dungeon, and dead after it, it is
-- quiet (the run's rows lead, then the way back to his body); out of it again its turn-ins lead (P.afterRows)
local function inGoDungeon(g)
    for _, n in ipairs(FS.ask('Dungeons', 'here') or {}) do if n == g.name then return true end end
    return false
end
function P.go()
    local g = P.goSaved()
    if g and g.ran and (inGoDungeon(g) or FS.game.dead()) then return nil end
    return g
end
-- DUNGEON-08a, 08b (12-17: "it needs to just STAY in dungeon mode when i'm IN the dungeon and not show my other quests
-- from leveling"): the dungeon the list belongs to: the one he is in (picked or not: its run's rows), else the one
-- picked for both, in every part of its trip; 'in', 'dead' (after the run) or 'go' (its quests, its turn-ins); nil: the
-- journey's
function P.dungeonHolds()
    local here = FS.ask('Dungeons', 'here')
    if type(here) == 'table' and here[1] then return here[1], 'in' end
    local g = P.goSaved()
    if not g then return nil end
    if g.ran and FS.game.dead() then return g.name, 'dead' end
    return g.name, 'go'
end
function P.goWorked(id)
    id = tonumber(id)
    local g = id and P.goSaved()
    if not g then return end
    if (type(g.ids) == 'table' and g.ids[id]) or FS.ask('Dungeons', 'ofQuest', id) == g.name then g.last = FS.game.time() end
end
for _, ev in ipairs({'accepted', 'turnedIn', 'objectiveDone', 'complete', 'progress'}) do
    P:listen('Quests.' .. ev, function(id) P.goWorked(id) end)
end
local goMemo = {}
-- JOURNEY-08i: travel minutes between two places (Travel's: the walk, or a flight he knows), nil when unknown
local function tripMinutes(a, b) return a and b and FS.ask('Travel', 'minutesBetween', a, b) or nil end
function P.setGo(g, told)
    local s = mine()
    if not s then return end
    s.go = g or nil
    goMemo = {}
    if not told then FS.ask('Party link', 'sendGo', g or false) end
end
-- One order for both copies: nearest next by the straight yards (another continent last), from where the pick was made.
-- JOURNEY-08i: a trip of his alone (byTime), nearest next by travel minutes (a flight he knows counts), the yards where
-- none are known: from Stormwind, Ironforge's givers before Kharanos'.
-- JOURNEY-08k (12-14, Idlewood and Lenna at Ozzie Togglevolt in Kharanos, Gnomeregan picked: "its having us pick up a
-- quest we just picked up, Gnogaine"): the order kept is of each stop as it is now (its quest, a pickup, a turn-in or a
-- step in progress, whose it is), so a pickup made is never handed back from the order kept (was: keyed by its quest
-- alone, the old "Pick up Gnogaine" came back for the step he held)
local function goKid(x)
    return tostring(x.id) .. (x.turn and 't' or x.doing and 'd' or 'p') .. (x.me and 'm' or '') .. (x.her and 'h' or '')
end
function P.goOrder(list, start, byTime)
    local key, byKid, twice = {}, {}, false
    for _, x in ipairs(list) do
        local k = goKid(x)
        if byKid[k] then twice = true end
        key[#key + 1], byKid[k] = k, x
    end
    key = table.concat(key, ',') .. '|' .. tostring(start and start.map) .. ':' .. tostring(start and start.x)
        .. (byTime and '|t' or '')
    local kept = not twice and goMemo[key]
    if kept then
        local out = {}
        for _, k in ipairs(kept) do out[#out + 1] = byKid[k] end
        return out
    end
    local left, out, at = {}, {}, start
    for _, x in ipairs(list) do left[#left + 1] = x end
    table.sort(left, function(a, b) return a.id < b.id end)
    while #left > 0 do
        local bi, bc
        for i, x in ipairs(left) do
            local c = 1e9
            if at and at.map and x.place then
                local m = byTime and tripMinutes(at, x.place)
                local yd = not m and FS.ask('Travel', 'apart', at, x.place)
                c = m or (yd and (byTime and 1e6 + yd or yd)) or 1e9          -- no minutes known: after those known
            end
            if not bc or c < bc then bi, bc = i, c end
        end
        local x = table.remove(left, bi)
        out[#out + 1] = x
        at = x.place or at
    end
    if not twice then
        local kids = {}
        for _, x in ipairs(out) do kids[#kids + 1] = goKid(x) end
        goMemo[key] = kids
    end
    return out
end
local function zoneName(map)
    local names = FS.ask('Quest data', 'mapNames')
    return (names and names[map]) or (FS.game.mapName and FS.game.mapName(map)) or nil
end
-- JOURNEY-08d (12-04, "yes" to: "leave both out. A dungeon trip should only take pickups in the dungeon's zone and in
-- towns on the way": Songblade Search and Fallen in the Fen, two trips to Lakeshire for Excavation Site: Wetlands): a
-- pickup is the trip's when its giver is in the dungeon's zone, or at most P.ALONG_MIN minutes out of the straight way
-- from where the trip was picked to its entrance; with no entrance known, every one.
-- JOURNEY-08i (12-14, Idlewood picking Gnomeregan in Stormwind: "dungeon journal says there are NINE quests ... is it going
-- to have me pick up all the quests?"; Save Techbot's Brain!, Essential Artificials and Data Rescue at their givers in
-- Ironforge were left out as off the way, while the way from Stormwind to Gnomeregan goes through Ironforge): the way is
-- measured in travel minutes (Travel's minutesBetween: the walk, or a flight he knows, whichever is quicker), so a town
-- the trip flies through is a town on the way; the straight yards only when no minutes are known.
function P.onTheWay(place, ent, start)
    if not ent then return true end
    if not (place and place.map) then return false end
    if place.map == ent.map then return true end
    local mab, man, mnb = tripMinutes(start, ent), tripMinutes(start, place), tripMinutes(place, ent)
    if mab and man and mnb then return man + mnb - mab <= P.ALONG_MIN end
    local a, b, n = worldOf(start), worldOf(ent), worldOf(place)
    local ab, an, nb = gap(a, b), gap(a, n), gap(n, b)
    if not (ab and an and nb) then return false end
    local mins = FS.ask('Travel', 'walkMinutes', an + nb - ab)
    return mins ~= nil and mins <= P.ALONG_MIN
end
-- JOURNEY-08f: a step he holds, as the journey words an objective: what is left of it and its count, then the quest
function P.doWords(id, title)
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
-- JOURNEY-08n: after the run, for both: his turn-ins and hers ("Help Lenna: turn in X · NPC" for one only she has
-- ready: he goes with her, as JOURNEY-08e's), one order from its entrance, wherever the givers are; a quest of his not
-- finished in the run greyed after them. With no turn-in left for either the trip ends on this copy (each copy its own,
-- nothing told: her copy ends hers when hers are done) and the chat says so; a quest not finished keeps it while he is
-- within P.AFTER_AWAY yards of the entrance (back in, maybe).
P.AFTER_AWAY = 100
function P.goDone(g, left)
    local s = mine()
    if not (s and s.go == g) then return end
    s.go, goMemo = nil, {}
    s.goEnded = {name = g.name, at = FS.game.time()}                                       -- JOURNEY-08g
    if g.auto and #left == 0 and not g.turnsShown then                                     -- DUNGEON-08b
        FS.game.say(string.format('Out of %s: none of its quests to turn in. Dungeon mode off (DUNGEON-08b).', tostring(g.name)))
        return
    end
    FS.game.say(#left == 0
        and string.format('Going to %s together done: every quest of it is turned in (JOURNEY-08n).', tostring(g.name))
        or string.format('Going to %s together done: what was ready is turned in. Not finished in the run, kept in your '
                         .. 'log for another run: %s (JOURNEY-08n).', tostring(g.name), table.concat(left, ', ')))
end
function P.afterRows(p, pw, w, g)
    local name = first(p.name)
    local d = g.name
    local mineA = FS.ask('Dungeons', 'afterRun', d, w) or {}
    local hers = FS.ask('Dungeons', 'afterRun', d, pw) or {}
    local ent = FS.ask('Dungeons', 'entrance', d)
    local why = 'After the run of ' .. d .. ' (JOURNEY-08n): each quest of it ready is turned in, yours and ' .. name
        .. "'s, nearest next from its entrance; then the trip ends"
    local byId, list = {}, {}
    for _, side in ipairs({{mineA.turns, 'me'}, {hers.turns, 'her'}}) do
        for _, tk in ipairs(side[1] or {}) do
            local x = byId[tk.id]
            if x then x[side[2]] = true
            elseif tk.place then
                x = {id = tk.id, pk = tk, place = tk.place, turn = true}
                x[side[2]] = true
                byId[tk.id], list[#list + 1] = x, x
            end
        end
    end
    local hereMap = (FS.ask('Travel', 'here') or {}).map
    local rows = {}
    if #list > 0 then g.turnsShown = true end                                              -- DUNGEON-08b: its end's words
    for _, x in ipairs(P.goOrder(list, ent or {map = g.map, x = g.x, y = g.y})) do
        local pk = x.pk
        local pl = pk.place or {}
        local zone = pl.map and zoneName(pl.map)
        local at = tostring(pk.giver or pl.name or '?') .. ((zone and pl.map ~= hereMap) and (', ' .. zone) or '')
        local step = FS.ask('Dungeons', 'stepWords', pk, d) or ''
        local spot = string.format('%s, %s (%.0f, %.0f)', tostring(pk.giver or '?'), zone or ('map ' .. tostring(pl.map)),
                                   pl.x or 0, pl.y or 0)
        if x.me then
            rows[#rows + 1] = {key = 'dturn' .. pk.id, words = 'Turn in ' .. tostring(pk.title) .. ' · ' .. at .. step,
                               why = why .. (x.her and ('; ' .. name .. ' turns it in too') or '') .. '\n' .. spot,
                               place = pk.place}
        else
            rows[#rows + 1] = {key = 'dturnh' .. pk.id, words = 'Help ' .. name .. ': turn in ' .. tostring(pk.title) .. ' · ' .. at .. step,
                               why = 'Only ' .. name .. ' has it ready to turn in: you go with her (JOURNEY-08n, 08e)\n' .. spot,
                               place = pk.place}
        end
    end
    local left = {}
    for _, lf in ipairs(mineA.left or {}) do
        left[#left + 1] = tostring(lf.title)
        rows[#rows + 1] = {key = 'dleft' .. lf.id,
                           words = lf.inside and ('Turn in ' .. tostring(lf.title) .. ' · inside ' .. d)
                               or (P.doWords(lf.id, lf.title) .. ' · not finished in the run'),
                           why = 'Not finished in the run (JOURNEY-08n): it stays in your log for another run of ' .. d,
                           wait = lf.inside and ('Its giver is inside ' .. d .. ': another run') or ('In ' .. d .. ': another run')}
    end
    if #list == 0 then
        local yd = ent and FS.ask('Travel', 'yards', {map = ent.map, x = ent.x, y = ent.y}) or nil
        if #left == 0 or not (yd and yd < P.AFTER_AWAY) then
            P.goDone(g, left)
            return {}, nil
        end
    end
    return rows, {name = d, mine = #rows, picked = true}
end
function P.goRows(p, pw, w, g)
    if g.ran then return P.afterRows(p, pw, w, g) end                                     -- JOURNEY-08n
    local name = first(p.name)
    local d = g.name
    local why = 'You picked ' .. d .. ' for you both (JOURNEY-08a): its quests first, then the dungeon'
    local rows = {}
    local mineG = FS.ask('Dungeons', 'gather', d, w) or {}
    local hers = FS.ask('Dungeons', 'gather', d, pw) or {}
    local ids = {}                               -- its quests, and the earlier steps of them she can pick up now
    for _, id in ipairs(FS.ask('Dungeons', 'questIds', d) or {}) do ids[id] = true end
    for _, pk in ipairs(hers.picks or {}) do ids[pk.id] = true end
    local sharing = {}
    for _, sh in ipairs(P.shares(p, pw, ids)) do
        local how, waitWords = P.shareHold(sh.id, name)                          -- QUEST-13r
        if how ~= 'gone' then
            sharing[sh.id] = true
            rows[#rows + 1] = {key = 'dshare' .. sh.id, words = 'Share ' .. tostring(sh.title) .. ' with ' .. name .. ' (' .. d .. ')',
                               why = why, wait = how == 'wait' and waitWords or nil, button = true}       -- QUEST-13r
        end
    end
    -- the other side of a share: one open in the other one's log that the game lets share is taken when it comes, never
    -- a walk to its giver (the other copy shows its "Share" row)
    local taking = {}
    for _, pk in ipairs(mineG.picks or {}) do
        local e = pw.inLog[pk.id] and (pw.log or {})[pk.id] or nil
        if e and not e.complete and not e.noShare then
            taking[pk.id] = true
            lastPicks[pk.id] = true
            rows[#rows + 1] = {key = 'dtake' .. pk.id, words = 'Take ' .. tostring(pk.title) .. ' when ' .. name .. ' shares it (' .. d .. ')',
                               why = why .. '; taken at once when it comes', wait = name .. ' shares it'}
        end
    end
    local byId, list = {}, {}
    local ent = FS.ask('Dungeons', 'entrance', d)
    local start = {map = g.map, x = g.x, y = g.y}
    local skipped = {}
    -- JOURNEY-08o (12-17: "i'm on a BOAT to dalaran and the quests start in stormwind!?"): every pickup of the dungeon
    -- picked, wherever its giver is, in the one order both copies share (was JOURNEY-08d: only those on the way)
    local function onWay() return true end
    for _, pk in ipairs(mineG.picks or {}) do
        if pk.place and not taking[pk.id] and onWay(pk) then
            byId[pk.id] = {id = pk.id, pk = pk, place = pk.place, me = true}
            list[#list + 1] = byId[pk.id]
        end
    end
    for _, pk in ipairs(hers.picks or {}) do
        if byId[pk.id] then byId[pk.id].her = true
        elseif pk.place and not sharing[pk.id] and onWay(pk) then
            byId[pk.id] = {id = pk.id, pk = pk, place = pk.place, her = true}
            list[#list + 1] = byId[pk.id]
        end
    end
    -- JOURNEY-08e: an earlier step ready to turn in is a stop of the trip as a pickup is (the next part is picked up then)
    local turnId = {}
    for _, side in ipairs({{mineG.turns, 'me'}, {hers.turns, 'her'}}) do
        for _, tk in ipairs(side[1] or {}) do
            local x = turnId[tk.id]
            if x then x[side[2]] = true
            elseif tk.place and onWay(tk) then
                x = {id = tk.id, pk = tk, place = tk.place, turn = true}
                x[side[2]] = true
                turnId[tk.id] = x
                list[#list + 1] = x
            end
        end
    end
    -- JOURNEY-08f: a step of a started chain in the log, not done yet, is a stop of the trip (its objective's spot)
    local doId = {}
    for _, side in ipairs({{mineG.doing, 'me'}, {hers.doing, 'her'}}) do
        for _, dk in ipairs(side[1] or {}) do
            local x = doId[dk.id]
            if x then x[side[2]] = true
            else
                x = {id = dk.id, pk = dk, place = dk.place, doing = true}
                x[side[2]] = true
                doId[dk.id] = x
                list[#list + 1] = x
            end
        end
    end
    local leftOut = #skipped > 0 and ('\nLeft out, out of the way (JOURNEY-08d): ' .. table.concat(skipped, ', ')) or ''
    -- JOURNEY-08b (12-03, Moonglade, his druid teleported there for Seeking Caitlin in Astranaar: "all lenna's says is
    -- 'help corwin' find the quest.... doesn't tell her anything about where she's headed, where to meet up or anything?
    -- and she can't help me get that quest because i teleported to moonglade. you need to give lenna instructions on
    -- where to go"): a pickup only the other one needs is a note of where the other one is going, never a walk of
    -- hers; with nothing left of her own she goes to the entrance and they meet there.
    -- ROUTE-20o ("where is that?"): every giver off the map he stands on is named with his zone, his spot in the why
    local hereMap = (FS.ask('Travel', 'here') or {}).map
    local own, others = 0, {}
    g.ids = type(g.ids) == 'table' and g.ids or {}                                       -- JOURNEY-08m
    for _, x in ipairs(list) do if tonumber(x.id) then g.ids[tonumber(x.id)] = true end end
    for _, x in ipairs(P.goOrder(list, {map = g.map, x = g.x, y = g.y})) do
        local pk = x.pk
        local step = FS.ask('Dungeons', 'stepWords', pk, d) or ''                               -- JOURNEY-08l
        local pl = pk.place or {}
        local zone = pl.map and zoneName(pl.map)
        local who0 = pk.giver or pl.name
        local at = tostring(who0 or '?') .. ((zone and (pl.map ~= hereMap or not x.me)) and (', ' .. zone) or '')
        local spot = pl.map and string.format('%s, %s (%.0f, %.0f)', tostring(who0 or '?'), zone or ('map ' .. tostring(pl.map)),
                                              pl.x or 0, pl.y or 0) or 'No spot known for it'
        if x.doing and pk.inside then                                                      -- JOURNEY-08l, QUEST-10d
            rows[#rows + 1] = {key = 'ddo' .. pk.id, words = P.doWords(pk.id, pk.title) .. step,
                               why = why .. '; a step of ' .. tostring(pk.forTitle) .. (x.me and ' you hold' or (' ' .. name .. ' holds'))
                                   .. ', done inside ' .. d .. ' (QUEST-10d): it waits for the run, never a walk to its giver (JOURNEY-08l)',
                               wait = 'In ' .. d .. ': on the run'}
        elseif x.doing then                                                                -- JOURNEY-08f
            if x.me then
                own = own + 1
                rows[#rows + 1] = {key = 'ddo' .. pk.id, words = P.doWords(pk.id, pk.title) .. step,
                                   why = why .. '; a step of ' .. tostring(pk.forTitle) .. ' you hold (JOURNEY-08f)'
                                       .. (x.her and ('; ' .. name .. ' does it too') or '') .. '\n' .. spot .. leftOut,
                                   place = pk.place}
            else
                others[#others + 1] = {title = pk.title, at = at}
                rows[#rows + 1] = {key = 'ddoh' .. pk.id, words = name .. ' does ' .. tostring(pk.title) .. ' · ' .. at,
                                   why = 'Only ' .. name .. ' holds it for ' .. tostring(pk.forTitle) .. ': you go on with your own, then meet at its entrance (JOURNEY-08b, 08f)\n' .. spot,
                                   wait = name .. "'s step"}
            end
        elseif x.turn then                                                                 -- JOURNEY-08e
            if x.me then
                own = own + 1
                local r = P.turnRow(pk, why, nil)
                r.words = 'Turn in ' .. tostring(pk.title) .. ' · ' .. at .. step
                r.why = r.why .. (x.her and ('; ' .. name .. ' turns it in too') or '') .. '\n' .. spot .. leftOut
                rows[#rows + 1] = r
            else
                others[#others + 1] = {title = pk.title, at = at}
                rows[#rows + 1] = {key = 'dturnh' .. pk.id, words = name .. ' turns in ' .. tostring(pk.title) .. ' · ' .. at,
                                   why = 'Only ' .. name .. ' has it to turn in for ' .. tostring(pk.forTitle) .. ': you go on with your own, then meet at its entrance (JOURNEY-08b, 08e)\n' .. spot,
                                   wait = name .. "'s turn-in"}
            end
        elseif x.me then
            own = own + 1
            lastPicks[pk.id] = true
            rows[#rows + 1] = {key = 'dpick' .. pk.id, words = 'Pick up ' .. tostring(pk.title) .. ' · ' .. at .. step,
                               why = why .. (x.her and ('; ' .. name .. ' picks it up too') or '') .. '\n' .. spot .. leftOut,
                               place = pk.place}
        else
            others[#others + 1] = {title = pk.title, at = at}
            rows[#rows + 1] = {key = 'dhelp' .. pk.id, words = name .. ' picks up ' .. tostring(pk.title) .. ' · ' .. at,
                               why = 'Only ' .. name .. ' needs it for ' .. d .. ': you go on with your own, then meet at its entrance (JOURNEY-08b)\n' .. spot,
                               wait = name .. "'s pickup"}
        end
    end
    if own == 0 then
        local later = #(mineG.waits or {}) + #(hers.waits or {})
        local entZone = ent and zoneName(ent.map)
        local where = ent and string.format('\nThe entrance: %s (%.0f, %.0f)%s', entZone or ('map ' .. tostring(ent.map)), ent.x, ent.y,
                                            ent.how and ('. ' .. tostring(ent.how)) or '') or ''
        local waitFor = #others > 0 or next(taking) ~= nil
        local words, why0
        if waitFor then
            words = 'Meet ' .. name .. ' at ' .. (d:match('^The ') and d or ('the ' .. d)) .. ' entrance'
                .. ((entZone and not d:find(entZone, 1, true)) and (', ' .. entZone) or '')
            why0 = #others > 0 and (name .. ' still picks up ' .. tostring(others[1].title) .. ' (' .. others[1].at .. ')'
                       .. (#others > 1 and (' and ' .. (#others - 1) .. ' more') or '') .. ': you go ahead and wait there (JOURNEY-08b)')
                   or (name .. ' shares the rest with you there (JOURNEY-08b)')
        else
            words = 'Go to ' .. d .. ' together with ' .. name
            why0 = 'Every quest of it you two can pick up now is in your logs (JOURNEY-08a)'
        end
        local entPlace = ent and {map = ent.map, x = ent.x, y = ent.y, name = d .. ' entrance'} or nil
        local wl = entPlace and FS.ask('Way in', 'lead', {dungeon = d}, entPlace, words) or {}     -- ROUTE-25c
        rows[#rows + 1] = {key = 'dgo', words = wl.words or words,
                           why = why0 .. (later > 0 and ('; ' .. later .. ' more open later (a level, or an earlier quest first)') or '') .. where .. leftOut .. (wl.why or ''),
                           place = wl.place or entPlace, way = wl.way,
                           wait = not ent and ('No entrance is known for ' .. d) or nil}
    end
    return rows, {name = d, mine = #rows, picked = true}
end

------------------------------------------------------------------------------------------- a dungeon for both
-- JOURNEY-08 (11-27): a dungeon waiting for him (one of its quests in his log, the lowest first, its best quest at most a
-- few levels over him) that his partner has quests of too leads: the shares first, what he lacks (its quests and their
-- earlier steps) next, his help with what she lacks, then the dungeon itself, until they are inside it.
-- JOURNEY-08e: an earlier step of a dungeon's quest, in the log ready to turn in, is turned in first: "Turn in X · NPC
-- (step n of m for Y)", or "Help Lenna: turn in X · NPC" when only she has it ready (he goes with her)
function P.turnRow(tk, why, helps)
    local step = tk.forTitle and FS.ask('Dungeons', 'stepWords', tk) or ''                    -- JOURNEY-08l
    if helps then
        return {key = 'dturnh' .. tk.id, words = 'Help ' .. helps .. ': turn in ' .. tostring(tk.title) .. ' · ' .. tostring(tk.giver or '?'),
                why = helps .. ' turns it in for ' .. tostring(tk.forTitle) .. ': you go with her (JOURNEY-08e)', place = tk.place}
    end
    return {key = 'dturn' .. tk.id, words = 'Turn in ' .. tostring(tk.title) .. ' · ' .. tostring(tk.giver or '?') .. step,
            why = why .. '; it opens ' .. tostring(tk.forTitle) .. ' (JOURNEY-08e)', place = tk.place}
end
function P.dungeon(p, pw, w)
    local g = P.go()                                                                     -- JOURNEY-08a: his pick first
    if g then return {name = g.name, picked = true}, FS.ask('Dungeons', 'gather', g.name, pw) or {} end
    local s = mine()
    s.dungeons = s.dungeons or {}
    local done = s.dungeons[tostring(p.name)] or {}
    local gap = P:setting('dungeonGap')
    -- JOURNEY-01g (12-04, Wetlands: "its having us go to the excavation site when we still have the dungeon quest chain
    -- Horrors in the Highland to turn in": Blackfathom Deeps, the lowest waiting, was theirs, its rows all in Ashenvale, so
    -- Excavation Site: Wetlands, its entrance where they stood, never led): the one whose entrance is on the map he
    -- stands on first, then the lowest
    local here = (FS.ask('Travel', 'here') or {}).map
    local firstD, firstH
    for _, d in ipairs(FS.ask('Dungeons', 'waiting', w) or {}) do
        if not done[d.name] and (d.best or 0) <= (w.level or 1) + gap then
            local ent = here and FS.ask('Dungeons', 'entrance', d.name)
            if not firstD or (ent and ent.map == here) then
                local hers = FS.ask('Dungeons', 'gather', d.name, pw) or {}
                local herCarried = #(hers.log or {})
                if herCarried > 0 or #(hers.picks or {}) > 0 or #(hers.turns or {}) > 0 then
                    if ent and ent.map == here then return d, hers end
                    firstD, firstH = firstD or d, firstH or hers
                end
            end
        end
    end
    return firstD, firstH
end
function P.dungeonRows(p, pw, w)
    local d, hers = P.dungeon(p, pw, w)
    lastPicks = {}
    if not d then return {}, nil end
    if d.picked then return P.goRows(p, pw, w, P.go()) end                              -- JOURNEY-08a: anywhere
    -- JOURNEY-01f (12-02, Lenna's copy sent them both toward Wailing Caverns' Nalpak in the Barrens from Duskwood; his
    -- word of the same day, JOURNEY-01e: "keep dungeon quests separate ... travel for like 20 minutes just to pick up a
    -- dungeon quest is entirely not worth it"): a dungeon waiting for both is a row only where it is: its rows on the map
    -- he stands on, never a trip of its own
    local rows, info = P.dungeonRowsAll(p, pw, w, d, hers)
    local here = FS.ask('Travel', 'here') or {}
    local out = {}
    for _, r in ipairs(rows or {}) do
        if not r.place or r.place.map == here.map then out[#out + 1] = r end
    end
    return out, info
end
function P.dungeonRowsAll(p, pw, w, d, hers)
    local s = mine()
    local name = first(p.name)
    s.dungeonSaid = s.dungeonSaid or {}
    if s.dungeonSaid[d.name] ~= tostring(p.name) then
        s.dungeonSaid[d.name] = tostring(p.name)
        FS.game.say(string.format('Together with %s: %s waits for you both. Its shares and what you lack first, then the run.',
            tostring(p.name), d.name))
    end
    local why = d.name .. ' waits for you both (JOURNEY-08): its shares and what each lacks first, then the run'
    local rows = {}
    local ids = {}
    for _, id in ipairs(FS.ask('Dungeons', 'questIds', d.name) or {}) do ids[id] = true end
    for _, sh in ipairs(P.shares(p, pw, ids)) do
        local how, waitWords = P.shareHold(sh.id, name)                          -- QUEST-13r
        if how ~= 'gone' then
            rows[#rows + 1] = {key = 'dshare' .. sh.id, words = 'Share ' .. tostring(sh.title) .. ' with ' .. name .. ' (' .. d.name .. ')',
                               why = why, wait = how == 'wait' and waitWords or nil, button = true}       -- QUEST-13r
        end
    end
    local mineG = FS.ask('Dungeons', 'gather', d.name, w) or {}
    local myTurns = {}
    for _, tk in ipairs(mineG.turns or {}) do                                              -- JOURNEY-08e
        myTurns[tk.id] = true
        rows[#rows + 1] = P.turnRow(tk, why, nil)
    end
    for _, tk in ipairs(hers.turns or {}) do
        if not myTurns[tk.id] then rows[#rows + 1] = P.turnRow(tk, why, name) end
    end
    for _, pk in ipairs(mineG.picks or {}) do
        lastPicks[pk.id] = true
        rows[#rows + 1] = {key = 'dpick' .. pk.id,
            words = 'Pick up ' .. tostring(pk.title) .. ' · ' .. tostring(pk.giver or '?')
                .. (FS.ask('Dungeons', 'stepWords', pk, d.name) or ''),                                  -- JOURNEY-08l
            why = why, place = pk.place}
    end
    local mineLeft = #rows
    for _, pk in ipairs(hers.picks or {}) do
        if not lastPicks[pk.id] then
            rows[#rows + 1] = {key = 'dhelp' .. pk.id, words = 'Help ' .. name .. ': pick up ' .. tostring(pk.title) .. ' · ' .. tostring(pk.giver or '?'),
                               why = name .. ' lacks it for ' .. d.name .. ' and cannot have it shared: you go with her', place = pk.place}
        end
    end
    if #rows == 0 then
        local ent = FS.ask('Dungeons', 'entrance', d.name)
        for _, n in ipairs(FS.ask('Dungeons', 'here') or {}) do
            if n == d.name or (ent and n == ent.name) then return {}, nil end           -- inside: the run is his own
        end
        if ent then
            local entPlace = {map = ent.map, x = ent.x, y = ent.y, name = d.name .. ' entrance'}
            local words = 'Go to ' .. d.name .. ' together with ' .. name
            local wl = FS.ask('Way in', 'lead', {dungeon = d.name}, entPlace, words) or {}          -- ROUTE-25c
            rows[#rows + 1] = {key = 'dgo', words = wl.words or words,
                               why = 'Everything you two can gather for it is in your logs (JOURNEY-08)' .. (wl.why or ''),
                               place = wl.place or entPlace, way = wl.way}
        end
    end
    return rows, {name = d.name, mine = mineLeft}
end

--------------------------------------------------------------------------------------------------------- the list
------------------------------------------------------------------------------------------------ level a friend
-- QUEST-40 (12-04: "i'm going to have lenna just follow me around in party to level us both up at the same time... so
-- there needs to be a way to NOT be in party mode... when in a parrty so i can just follow the leveling route by myself";
-- "maybe we just call this mode something like level a friend mode"): Level a friend, picked on one copy (the
-- companion's Menu, or /fsparty friend), makes that one the leader and the partner's copy the follower. The leader's own
-- leveling path leads his list (Party gives way, as End does) with the shares and the follow on top (QUEST-40b, 40c);
-- the follower's Party list is Following (QUEST-40d). Each keeps its role (saved) while the two are in one party;
-- picking Party on the leader's copy, his own mode on the follower's, or Level a friend again on either ends it on both.
P.FRIEND_NEAR = 60           -- QUEST-40d: yards within which a turn-in or a pickup of hers shows (ours)
P.FOLLOW_ASKED = 5           -- QUEST-40c: seconds his "follow me" stays greyed for her copy's answer (ours)
P.FOLLOW_CHECK = 1.5         -- QUEST-40c: seconds after a follow tried for the game to say it began (ours)
local following = false      -- her copy: the game says she follows (AUTOFOLLOW_BEGIN to _END)
local herFollow, askedAt     -- his copy: her copy's last word ('following', 'stopped', 'blocked'), and his last ask
local friendKeys = {}        -- his copy: the needs raised for Level a friend
function P.friendRole()
    local f = (mine() or {}).friend
    local p = partner()
    if type(f) ~= 'table' or not p or not sameName(f.name, p.name) then return nil end
    return f.role
end
local function tellFriend(what, arg) FS.ask('Party link', 'sendFriend', what, arg) end
local function refresh() P:announce('steps'); P.friendRows(); P.friendButton() end

-- QUEST-40b, 40c: the leader's rows, on his own path's list: how the follower is doing (a line), each quest he holds that
-- the follower can take and has not (QUEST-13d's shares: the To do's, one press a share), and "<name>: follow me" on
-- the Quick button while the follower's copy says it is not following.
-- QUEST-40l (12-05: her copy was a build behind his while they tried his newest, and nothing on screen said so): each
-- copy's hello carries its build; the copy behind is named on his status line and on her button's strip.
function P.olderBuild(a, b)
    if type(a) ~= 'string' or type(b) ~= 'string' then return false end
    local x, y = {}, {}
    for n in a:gmatch('%d+') do x[#x + 1] = tonumber(n) end
    for n in b:gmatch('%d+') do y[#y + 1] = tonumber(n) end
    if #x == 0 or #y == 0 then return false end
    for i = 1, math.max(#x, #y) do
        local m, n = x[i] or 0, y[i] or 0
        if m ~= n then return m < n end
    end
    return false
end

function P.friendRows()
    local keep = {}
    local p = partner()
    if P.friendRole() == 'lead' and p then
        local name = first(p.name)
        local pw = FS.ask('Party link', 'who')
        local _, apart = FS.ask('Party link', 'partnerAt')
        local st = herFollow == 'following' and (name .. ' follows you')
            or (name .. ' is not following' .. (apart and string.format(' · %d yd', math.floor(apart / 10 + 0.5) * 10) or ''))
        local mine = FS.game.version()
        local behind = P.olderBuild(p.build, mine) and p.build or nil                    -- QUEST-40l
        keep.friend = {words = 'Level a friend: ' .. st .. (behind and (' · ' .. name .. "'s copy is " .. behind) or ''),
                       urgency = 'now', wait = 'The party line', button = true,
                       why = behind and (name .. "'s copy runs " .. behind .. ', yours ' .. tostring(mine) .. ': ' .. name
                           .. "'s app updates itself within minutes, then a /reload in " .. name .. "'s game loads it (QUEST-40l)")
                           or ('You lead on your own leveling path; ' .. name .. "'s copy follows you (QUEST-40)")}
        local shown = 0
        for _, sh in ipairs(P.shares(p, pw)) do
            if shown >= P.SHARES then break end
            local how, waitWords = P.shareHold(sh.id, name)                          -- QUEST-13r
            if how ~= 'gone' then
                shown = shown + 1
                keep['share' .. sh.id] = {words = 'Share ' .. tostring(sh.title) .. ' with ' .. name, urgency = 'now',
                    button = true, wait = how == 'wait' and waitWords or nil,
                    why = name .. ' can take it and has not: the game shares it on your press, and ' .. name
                        .. "'s copy accepts it (QUEST-40b)"}
            end
        end
        for key, n in pairs(P.helpRows(name)) do keep[key] = n end                    -- QUEST-40j
        if herFollow ~= 'following' then
            local asked = askedAt and FS.game.now() - askedAt < P.FOLLOW_ASKED
            keep.follow = {words = name .. ': follow me', urgency = 'now', quick = true,
                wait = asked and ('Asked ' .. name .. "'s copy (QUEST-40c)") or nil,
                why = herFollow == 'blocked'
                    and (name .. "'s game starts following only on " .. name .. "'s own press: your press puts Follow on "
                         .. name .. "'s To do (QUEST-40c)")
                    or (name .. "'s copy follows you on your press (QUEST-40c)")}
        end
    elseif p and P.friendRole() == nil then
        for key, n in pairs(P.helpRows(first(p.name))) do keep[key] = n end          -- QUEST-40v: any party with her copy
    end
    for key in pairs(friendKeys) do if not keep[key] then P:drop(key) end end
    friendKeys = {}
    for key, n in pairs(keep) do P:need(key, n); friendKeys[key] = true end
end

-- QUEST-40j (12-04: "you are telling me to go turn in a quest but will still has 1 more red bandana to get"): a quest
-- the follower holds whose objectives her copy counts short (JOURNEY-34e's counts) is not handed in on his side yet:
-- his turn-in waits in place, saying what she still needs (Quests' step hold), his talk to its NPC leaves it in his log
-- (Quests' auto turn-in), and "Help Lenna: Red Burlap Bandana 11/12" leads his list, at the place his path had for it.
-- Each objective she is short, in the quest's order: {"Red Burlap Bandana 11/12", ...}; nothing when she is not.
-- QUEST-40v (12-05, "party mode not working quite well, both on handful of oats, i got mine lenna hasn't yet. but its having me turn mine in when she's not done"; his debug: a Menu click had ended Level a friend 45 s before his eighth oats, and
-- the hold was Level a friend's only): the hold is the party's. In any party with the partner's copy each copy waits for
-- the other (whoever finishes first); only Level a friend's follower does not, her turn-ins going in with his (QUEST-08d).
function P.holdsForPartner()
    local role = P.friendRole()
    if role then return role == 'lead' end
    return partner() ~= nil
end
function P.friendShort(q)
    q = tonumber(q)
    if not q then return nil end
    -- OTHER-11ac: her counts first (a few quests of hers), whether he holds for her after (each a turn-in step's ask)
    local c = FS.ask('Party link', 'counts')
    local qc = type(c) == 'table' and c[q] or nil
    if type(qc) ~= 'table' then return nil end
    if not P.holdsForPartner() then return nil end
    local objs = FS.ask('Quest data', 'objectives', q) or {}
    local left = {}
    for i, e in pairs(qc) do
        local have, need = tonumber(e.have), tonumber(e.need)
        if have and need and have < need then
            local o = objs[tonumber(i)]
            left[#left + 1] = {i = tonumber(i) or 0,
                               words = string.format('%s %d/%d', tostring(o and o.name or ('objective ' .. tostring(i))), have, need)}
        end
    end
    if #left == 0 then return nil end
    table.sort(left, function(a, b) return a.i < b.i end)
    local out = {}
    for _, l in ipairs(left) do out[#out + 1] = l.words end
    return out
end
P:answer('friendShort', function(q)
    local left = P.friendShort(q)
    local p = left and partner()
    return left and (first(p and p.name) .. ' still needs ' .. table.concat(left, ', ') .. ' (QUEST-40j)') or nil
end)
-- Where his path sent him for it: its objective's spot, else nothing.
local function objectivePlace(q)
    local j = FS.ask('Leveling', 'journey')
    for _, s in ipairs(type(j) == 'table' and j.steps or {}) do
        if s.kind == 'obj' and tonumber(s.q) == q and s.map and s.x then
            return {map = s.map, x = s.x, y = s.y, name = s.what}
        end
    end
    return nil
end
local shortSig = ''
-- His rows for what she is short on a quest they both hold that his side has finished.
function P.helpRows(name)
    local out, sig = {}, {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local q = tonumber(e.id)
        local left = q and e.complete and not e.failed and P.friendShort(q)
        if left then
            sig[#sig + 1] = q .. ':' .. table.concat(left, ',')
            out['help' .. q] = {words = 'Help ' .. name .. ': ' .. table.concat(left, ', ') .. ' · ' .. tostring(e.title),
                urgency = 'now', button = true, place = objectivePlace(q),
                why = 'Your side is finished; ' .. name .. "'s is not, so your turn-in waits for " .. name .. ' (QUEST-40j)'}
        end
    end
    table.sort(sig)
    local s = table.concat(sig, ';')
    if s ~= shortSig then
        shortSig = s
        P:after(0, function() P:announce('friendShort') end, 'her short')     -- his path's turn-ins weighed again
    end
    return out
end

-- QUEST-40a: his pick: he leads, the partner's copy follows.
function P.lead()
    local p = partner()
    if not p then
        FS.game.say('Level a friend: no partner with ForeverSquire in your party yet.')
        return
    end
    local s = mine()
    local t = FS.game.time()
    s.friend = {role = 'lead', name = p.name, at = t}
    s.ended, s.went = {name = p.name, at = t}, nil                       -- Party gives way: his own path leads
    -- QUEST-40x (12-07, found by the tests: "Sync 1 of 2: reload so the app can plan the journey for you and Lenna" held
    -- his Quick button over "Lenna: follow me"): Level a friend makes no plan for two, so a Sync for one asked in Party
    -- is taken back; Party asks again after its end if it still needs one
    if FS.link.withdrawKind('journey2') > 0 then s.askedFor, s.askedWhy = nil, nil end
    herFollow, askedAt = nil, FS.game.now()
    if controls() then P:announce('giveBack') end
    tellFriend('lead')
    tellFriend('follow')
    local name = first(p.name)
    FS.game.say(string.format('Level a friend with %s: your own leveling path leads and %s follows you. A quest you pick '
        .. 'up that %s can take is a Share row on your To do, accepted on %s\'s side by itself; "%s: follow me" is on your '
        .. 'Quick button whenever %s is not following. Menu > End Level a friend stops it.', name, name, name, name, name, name))
    P:after(P.FOLLOW_ASKED + 0.1, P.friendRows, 'follow asked')
    refresh()
end
-- Its end, on either copy (told to the other unless the other said it).
function P.endFriend(tell, by)
    local s = mine()
    if not (s and type(s.friend) == 'table') then return end
    local role = s.friend.role
    s.friend = nil
    herFollow, askedAt = nil, nil
    if tell then tellFriend('end') end
    FS.game.say('Level a friend ended' .. (by and (' by ' .. by) or '') .. (role == 'lead'
        and ': your own path goes on. The Party button picks your journey together up again.'
        or ': your party list is back.'))
    refresh()
end
function P.toggleFriend()
    if P.friendRole() then P.endFriend(true) else P.lead() end
end
P:answer('friend', function() return P.friendRole() end)

-- QUEST-40c: her copy, told to follow: the game's FollowUnit is tried at once; when Forever wants her own press for it
-- (blocked, kept for the account) her To do's top row is "Follow <name>" (its /follow) and his copy is told so.
function P.followNow()
    local p = partner()
    local unit = FS.ask('Party link', 'partnerUnit')
    if not (p and unit) or P.friendRole() ~= 'follow' then return end
    if following then tellFriend('following'); return end
    local q = P:saved()
    if not (q and q.followClick) then
        local called, blocked = FS.game.follow(unit)
        if blocked and q then q.followClick = FS.game.time() end
        if called and not blocked then
            P:after(P.FOLLOW_CHECK, function()
                if not following and P.friendRole() == 'follow' then tellFriend('stopped'); refresh() end
            end, 'follow check')
            return
        end
    end
    tellFriend('blocked')
    FS.game.say(first(p.name) .. ' asks you to follow: press To do (your game starts following only on your own press).')
    refresh()
end

-- QUEST-40d: the follower's list: the line, "Follow <name>" while not following (the To do's /follow), a quest of hers
-- ready to hand in whose NPC is right here (talking to it hands it in, QUEST-08d), and a quest he holds that she can
-- take whose giver is right here (taken at once when he shares it); her own errands wait ("Your own: N for later").
function P.followRows(p)
    local name = first(p.name)
    local pw = FS.ask('Party link', 'who')
    local w = myWho()
    local _, apart = FS.ask('Party link', 'partnerAt')
    local unit = FS.ask('Party link', 'partnerUnit')
    local out = {{key = 'line', wait = 'The party line',
                  words = (following and 'Following ' or 'Level a friend with ') .. tostring(p.name) .. ' ('
                      .. tostring(p.level or '?') .. ')'
                      .. ((not following and apart) and (' · ' .. math.floor(apart + 0.5) .. ' yd') or ''),
                  why = name .. ' leads on ' .. name .. "'s own path; you follow (QUEST-40)"}}
    out[#out + 1] = P.flyRow(name)                                                   -- QUEST-40g: his flight first
    if not following and unit then
        out[#out + 1] = {key = 'follow', words = 'Follow ' .. name, act = FS.game.followMacro(unit), button = true,
                         why = name .. ' leads (QUEST-40d): your press starts following'}
    end
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        if e.complete and not e.failed then
            local q = FS.ask('Quest data', 'quest', e.id)
            local fin = q and q.fn and q.fn[1] and FS.ask('Quest data', 'npc', q.fn[1])
            local place = fin and fin.map and {map = fin.map, x = fin.x, y = fin.y, name = fin.name, npc = fin.id}
            local d = place and FS.ask('Travel', 'yards', place)
            if d and d <= P.FRIEND_NEAR then
                out[#out + 1] = {key = 'turn' .. e.id, words = 'Turn in ' .. tostring(e.title) .. ' · ' .. tostring(fin.name),
                                 why = 'Ready, and its NPC is right here: talking to ' .. tostring(fin.name)
                                     .. ' hands it in (QUEST-40d)', place = place}
            end
        end
    end
    local picked = 0
    for _, q in ipairs(P.herQuests(p, pw, w)) do
        if picked >= P.PICKS then break end
        local place = {map = q.giver.map, x = q.giver.x, y = q.giver.y, name = q.giver.name, npc = q.giver.id}
        local d = FS.ask('Travel', 'yards', place)
        local hold = d and d <= P.FRIEND_NEAR and FS.ask('Quests', 'stepHold', 'pick', q.id, q.giver.id)
        if d and d <= P.FRIEND_NEAR and hold ~= 'pass' then
            picked = picked + 1
            out[#out + 1] = {key = 'pick' .. q.id, words = 'Pick up ' .. tostring(q.title) .. ' · ' .. tostring(q.giver.name)
                                 .. ' (' .. name .. ' has it)', wait = hold or nil, place = place,
                             why = 'In ' .. name .. "'s log and open to you; taken at once if " .. name .. ' shares it (QUEST-40d)'}
        end
    end
    if others.waiting > 0 then
        out[#out + 1] = {key = 'later', words = 'Your own: ' .. others.waiting .. ' for later',
                         wait = 'After Level a friend: its end (the Menu) brings them back',
                         why = 'Your own errands, kept for after Level a friend'}
    end
    lastInfo = {phase = 'follow', ready = true, left = 0}
    return out
end

-- QUEST-40e (12-04: "create a ONE button masterpiece ok so i can just reach over to her mouse and not move it and click
-- it... when wilbut gets (or leader) gets in a fight... target wilbuts target... then the next button is just my main
-- smite spell or something"): the follower's own big button, left where her cursor rests. Its left click is one macro:
-- the leader's target, when it is a live foe, targeted and hit with her class's spell from range (its opener first on a
-- new target, once she knows one); else his target when it is a corpse (for her loot click, QUEST-40f), and follow the
-- leader. Its right click follows (with a flight waiting, QUEST-40g: targets the flight master). Its middle click goes
-- through to the game as Interact with Target (QUEST-40f). Armed out of a fight only, from her own spell book (again
-- at SPELLS_CHANGED); the macro's own conditions choose inside a fight, so nothing changes then (Q-SEC-13).
-- QUEST-40h (12-04: "another button for healing alone? left click heals me, right click heals herself?"): her heals on a
-- second button under it: left heals the leader, right heals her (her class's best heal she knows).
-- QUEST-40m (12-05: "as we train and learn new spells can you fit these into damaging rotations and healing rotations?
-- like we just got power word shield is that added in? left click on the healing button could be bubble first then next
-- could be healing spells"): a spell that cools down cast whenever it is ready (burst: its own line ahead of the
-- sequence, passed over by the game while it cools down), a shield before the heal, and a channelled hit no click cuts
-- short.
-- QUEST-40r (12-05, "will has decided to go PURELY power healing at any level, any reason, questing, dungeoning, anything. We need to best possible priest healer talent build you can come up with", TRAIN-19g): the heal button grows with the healing build: Renew once after the
-- shield (its first talents, Improved Renew), Greater Heal ahead of Heal once known (Divine Fury speeds both).
-- QUEST-40s (12-05, her debug: every press tried Mind Blast first, and while it cooled down the game refused it and the
-- rest of the press never went: no Shadow Word: Pain, no Smite; his words: "the fight button isn't working. and honestly
-- i just want her DoT and her wand on my target"): a priest's big button puts Shadow Word: Pain on his target once (again
-- on a new target or after the fight), then her wand (`wand`: its spell, cast with ! so a press while it shoots never
-- stops it); without a wand worn, Smite. Replaces QUEST-40m's Mind Blast and Mind Flay on her button.
-- QUEST-40w (12-07, of Lenna Tidwell, a paladin: "i'm just thinking Seal of righteousness and a judgement? she has click
-- to move on so can you at least get her to move to the enemy?"): a paladin's big button (`melee`) targets his foe,
-- starts her attack and casts Seal of Righteousness, then Judgement, as a sequence: the game moves on to Judgement only
-- once it goes (in its reach, off its cooldown), then, once she knows it, Holy Strike (12-07: "holy smite after
-- judgment? what;would you do?": Forever's instant strike), then seals again (again on a new target or after the
-- fight). The strike sits in the sequence, never on a line of its own: a refused line stops her whole press (QUEST-40p,
-- QUEST-40s). A macro
-- cannot walk her (the game gives no macro or button an Interact), so her middle click does: the game's Interact with
-- Target (QUEST-40f), with click-to-move on, runs her to her target and hits it; the button says so while his foe is
-- there. Her heal is Holy Light (QUEST-40h: her class's best heal).
P.FRIEND_SPELLS = {     -- by class, best first: the hit from range, its opener on a new target, a heal over time, a heal (ours)
    PRIEST = {hit = {'Smite'}, open = {'Shadow Word: Pain'}, wand = 'Shoot',
              shield = {'Power Word: Shield'}, hot = {'Renew'}, heal = {'Greater Heal', 'Heal', 'Lesser Heal'}},
    DRUID = {hit = {'Wrath'}, open = {'Moonfire'}, heal = {'Healing Touch'}},
    SHAMAN = {hit = {'Lightning Bolt'}, heal = {'Healing Wave'}},
    MAGE = {hit = {'Frostbolt', 'Fireball'}},
    WARLOCK = {hit = {'Shadow Bolt'}, open = {'Corruption', 'Immolate'}},
    PALADIN = {hit = {'Judgement'}, open = {'Seal of Righteousness'}, strike = {'Holy Strike'}, melee = true,  -- QUEST-40w
               heal = {'Holy Light'}},
}
P.FRIEND_HITS = 5       -- QUEST-40e: hits after the opener before the sequence opens again (ours)
P.FRIEND_CHANNELS = {['Mind Flay'] = true}     -- QUEST-40m: hits the game channels (a click while one runs waits)
-- QUEST-40f: her game set for following, and put back as it was after: click-to-move (Interact walks her to her
-- target), auto loot (opening a corpse takes it all) and, QUEST-40i (12-04: "she does loot it from further away. build
-- it."), the game's own pick of what to interact with when she has no target reaching 60 yd (his account's), so her
-- middle click alone walks her to a corpse farther off and loots it.
-- QUEST-40k (12-05: "your character has to be basically facing the loot for it to soft target it"): its arc as his
-- account has it (2), so a corpse beside or behind her is picked too.
P.FRIEND_CVARS = {autoInteract = '1', autoLootDefault = '1', SoftTargetInteractRange = '60', SoftTargetInteractArc = '2'}
local function sameSetting(a, b)
    local x, y = tonumber(a), tonumber(b)
    if x and y then return x == y end
    return a == b
end
P.FLY_FOR = 600         -- QUEST-40g: seconds his flight waits on her list (ours)
local function firstKnown(list, known)
    for _, s in ipairs(list or {}) do if known[s] then return s end end
    return nil
end
-- Her class's spells she knows: {hit, open, burst, shield, hot, heal, wand}, each nil when none; `wand`: one is worn
-- (QUEST-40s: then the hit is the wand's spell, and s.wand is true).
function P.friendSpells(class, known, wand)
    local t = P.FRIEND_SPELLS[class or ''] or {}
    known = known or {}
    local s = {hit = firstKnown(t.hit, known), open = firstKnown(t.open, known), burst = firstKnown(t.burst, known),
               shield = firstKnown(t.shield, known), hot = firstKnown(t.hot, known), heal = firstKnown(t.heal, known),
               melee = t.melee or nil, strike = firstKnown(t.strike, known)}                      -- QUEST-40w
    if wand and t.wand and known[t.wand] then s.hit, s.wand = t.wand, true end
    return s
end
-- The big button's action for the leader's unit and those spells; `master`: the flight master's name while his flight
-- waits (QUEST-40g).
function P.friendAction(unit, s, master)
    if not unit then return nil end
    local foe = '[@' .. unit .. 'target,harm,nodead]'
    local at = P.FRIEND_CHANNELS[s.hit or ''] and ('[@' .. unit .. 'target,harm,nodead,nochanneling]') or foe
    local lines = {'/target ' .. foe}
    if s.burst then lines[#lines + 1] = '/cast ' .. at .. ' ' .. s.burst end                   -- QUEST-40m
    if s.melee then                                                        -- QUEST-40w: her attack, the seal, its judgement
        lines[#lines + 1] = '/startattack ' .. foe
        if s.open and s.hit then
            lines[#lines + 1] = '/castsequence ' .. foe .. ' reset=target/combat ' .. s.open .. ', ' .. s.hit
                .. (s.strike and (', ' .. s.strike) or '')
        elseif s.open then
            lines[#lines + 1] = '/castsequence ' .. foe .. ' reset=target/combat ' .. s.open .. ', null'
        end
    elseif s.wand then                                                     -- QUEST-40s: the DoT once a target, the wand
        if s.open then lines[#lines + 1] = '/castsequence ' .. foe .. ' reset=target/combat ' .. s.open .. ', null' end
        lines[#lines + 1] = '/cast ' .. foe .. ' !' .. s.hit
    elseif s.hit and s.open then
        local seq = {s.open}
        for _ = 1, P.FRIEND_HITS do seq[#seq + 1] = s.hit end
        lines[#lines + 1] = '/castsequence ' .. at .. ' reset=target/combat ' .. table.concat(seq, ', ')
    elseif s.hit then
        lines[#lines + 1] = '/cast ' .. at .. ' ' .. s.hit
    else
        lines[#lines + 1] = '/startattack ' .. foe
    end
    lines[#lines + 1] = '/stopmacro ' .. foe
    lines[#lines + 1] = '/target [@' .. unit .. 'target,dead]'
    lines[#lines + 1] = '/follow ' .. unit
    return {id = 'Party:friendButton', type = 'macro', macrotext = table.concat(lines, '\n'),
            macrotext2 = master and ('/target ' .. master) or ('/follow ' .. unit)}
end
-- QUEST-40h: the heal button's action, nothing without a heal. QUEST-40p (12-05: "healing isn't working after bubble
-- corwin"; QUEST-40m had the shield on a line over the heal, and the game passed over neither: a click tried the shield,
-- refused under Weakened Soul, and the heal never went): his words, "bubble first then next could be healing spells", as
-- a sequence: the first click shields, the next P.HEALS_AFTER heal (the game moves on only when a cast goes, each at
-- least a global cooldown apart, so the shield comes round again only after its 15 s of Weakened Soul), and after
-- P.HEAL_RESET seconds without a click it starts with the shield again. His and hers are sequences of their own (a
-- second longer reset on hers, so the game keeps two). QUEST-40r: Renew once known goes after the shield.
-- QUEST-40u (12-05, "lets just make a grid for the party members, including lennas, colored by CLASS, with their NAME IN CAPS in contrast, easily readable against the class colored buttons. each button does the same thing.... bubble.... renew.... heal....."; QUEST-40t's one button, which healed whoever his target hit, "probably not gonna work
-- since its not aware of anyones health"): her heals as a grid, a tile a party member (the leader first, the others as
-- the game numbers them, her last), each its own sequence on that one, left or right click alike: the shield, Renew, then
-- the heal (P.HEALS_AFTER). The game keeps a sequence by its words, so each tile has its own reset (P.HEAL_RESET on, a
-- second apart): a tile comes round to the shield again only after that long without a click, when the Weakened Soul of
-- its last shield is gone (a refused shield would hold its sequence up, QUEST-40p). Replaces QUEST-40h and QUEST-40t.
P.HEALS_AFTER = 10
P.HEAL_RESET = 15
P.HEAL_TILES = 5        -- a party's five
function P.healUnits(lead)
    local units = {lead}
    for _, r in ipairs((FS.game.roster())) do
        if r.unit ~= lead and #units < P.HEAL_TILES - 1 then units[#units + 1] = r.unit end
    end
    units[#units + 1] = 'player'
    return units
end
function P.healTile(unit, s, i)
    if not (unit and s.heal) then return nil end
    local at = unit == 'player' and '[@player]' or ('[@' .. unit .. ',help,nodead]')
    local seq = {}
    if s.shield then seq[#seq + 1] = s.shield end
    if s.hot then seq[#seq + 1] = s.hot end
    local text
    if #seq == 0 then
        text = '/cast ' .. at .. ' ' .. s.heal
    else
        for _ = 1, P.HEALS_AFTER do seq[#seq + 1] = s.heal end
        text = '/castsequence ' .. at .. ' reset=' .. (P.HEAL_RESET + i - 1) .. ' ' .. table.concat(seq, ', ')
    end
    return {id = 'Party:friendHeal' .. i, type = 'macro', macrotext = text, macrotext2 = text}
end
local function armIf(name, a)
    local now = FS.game.armed(name)
    if a == nil then
        if now then FS.game.disarm(name) end
        return
    end
    if not (now and now.macrotext == a.macrotext and now.macrotext2 == a.macrotext2) then FS.game.arm(name, a) end
end

-- QUEST-40f: her game set while she follows (the loot click, click-to-move, auto loot), each old setting kept for her
-- character and put back when she no longer follows. Never in a fight: tried again after it.
local gamePending = false
-- QUEST-40o (12-05, her debug: her game put the arc and the range back each time, and her copy set them again after
-- every fight; a game setting changed by an addon can make the game's own controller bar run as addon code and be
-- blocked, SetPreferredGamepadInteractTarget, as her blocks show): each is set once while she follows; one her game puts
-- back is left as her game keeps it until she follows again (Send debug: Party cvarsNotKept).
local cvarSet, cvarNotKept = {}, {}
local function cvarWanted(k, v)
    local was = FS.game.cvarText(k)
    if was == nil or sameSetting(was, v) or cvarNotKept[k] then return false end
    if cvarSet[k] then cvarNotKept[k] = was; return false end
    return true
end
function P.friendGame(on)
    local s = mine()
    if not s then return end
    local need = FS.game.lootClickOn() ~= (on and FS.game.hasInteractKey())
    if on then
        for k, v in pairs(P.FRIEND_CVARS) do if cvarWanted(k, v) then need = true end end
    elseif type(s.friendCVars) == 'table' then
        need = true
    end
    if not need then gamePending = false; return end
    if FS.game.inCombat() then gamePending = true; return end
    gamePending = false
    FS.game.lootClick(on)
    -- QUEST-40q (12-05: "ohhhhh she's back in gamepad mode"; her debug: the left click looted on 12-04 23:29 to 12-05 00:28
    -- with her game in mouse and keyboard style, its loot pick on for any input; from 13:56 in gamepad style it was for the
    -- controller only and never picked a corpse, and no loot was armed): said once a session as she starts following
    if on and FS.game.gamepad() and not P.gamepadSaid then
        P.gamepadSaid = true
        FS.game.say("Your game is in gamepad mode: there the left click can't loot for you. Switch the gamepad off in the "
            .. "game's options to loot by click again (QUEST-40q).")
    end
    if on then
        s.friendCVars = s.friendCVars or {}
        for k, v in pairs(P.FRIEND_CVARS) do
            if cvarWanted(k, v) then
                if s.friendCVars[k] == nil then s.friendCVars[k] = FS.game.cvarText(k) end
                FS.game.setCVarText(k, v)
                cvarSet[k] = true
            end
        end
    elseif type(s.friendCVars) == 'table' then
        for k, was in pairs(s.friendCVars) do FS.game.setCVarText(k, was) end
        s.friendCVars = nil
        cvarSet, cvarNotKept = {}, {}
    end
end
P:listen('PLAYER_REGEN_ENABLED', function() if gamePending then P.friendButton() end end)

-- QUEST-40g: his flight, told by his copy: {name, at}; her flight master, where it waits.
local flyTo
local function flightWaits()
    if flyTo and FS.game.now() - flyTo.at > P.FLY_FOR then flyTo = nil end
    return flyTo
end
local function flightMaster() return (nearest(FS.ask('World', 'places', 'flight'))) end

local spellsKnown       -- her spell book's names, read again at SPELLS_CHANGED
local shownView         -- the buttons' last view told (a key of its fields)
function P.friendButton()
    local p = partner()
    local unit = FS.ask('Party link', 'partnerUnit')
    local view
    local follows = P.friendRole() == 'follow' and p and unit
    if follows then
        spellsKnown = spellsKnown or FS.game.spellBook().known
        local s = P.friendSpells((FS.game.player() or {}).class, spellsKnown, FS.game.hasWand())     -- QUEST-40s
        local f = flightWaits()
        local master = f and flightMaster()
        armIf('Friend', P.friendAction(unit, s, master and master.name))
        local tiles = s.heal and P.healUnits(unit) or {}                                       -- QUEST-40u: the grid
        for i = 1, P.HEAL_TILES do armIf('Friend heal ' .. i, tiles[i] and P.healTile(tiles[i], s, i) or nil) end
        local mine = FS.game.version()
        view = {unit = unit, leader = first(p.name), hit = s.hit, open = s.open, heal = s.heal, following = following,
                burst = s.burst, shield = s.shield, hot = s.hot, wand = s.wand,  -- QUEST-40m, QUEST-40r, QUEST-40s
                melee = s.melee, strike = s.strike,                                                     -- QUEST-40w
                tiles = #tiles > 0 and tiles or nil,                                                    -- QUEST-40u
                fly = f and f.name or nil, master = master and master.name or nil, loot = FS.game.hasInteractKey(),
                mine = mine, behind = P.olderBuild(mine, p.build) and p.build or nil}           -- QUEST-40l
    else
        armIf('Friend', nil)
        for i = 1, P.HEAL_TILES do armIf('Friend heal ' .. i, nil) end                         -- QUEST-40u
    end
    P.friendGame(follows and true or false)
    local key = view and table.concat({view.unit, view.leader, view.hit or '', view.open or '', view.heal or '',
                                       tostring(view.following), view.fly or '', view.master or '', tostring(view.loot),
                                       tostring(view.mine), view.behind or '', view.burst or '', view.shield or '',
                                       view.hot or '', tostring(view.wand), table.concat(view.tiles or {}, ','),
                                       tostring(view.melee), view.strike or ''},
                                      '|') or ''
    if key == shownView then return end
    shownView = key
    P:announce('friendButton', view)
end
P:answer('friendButton', function() return P.friendRole() == 'follow' end)
P:listen('SPELLS_CHANGED', function()
    spellsKnown = nil
    if P.friendRole() == 'follow' then P.friendButton() end
end)
P:listen('Characters.equipped', function()                                           -- QUEST-40s: a wand put on or off
    if P.friendRole() == 'follow' then P.friendButton() end
end)
P:listen('GROUP_ROSTER_UPDATE', function()                                  -- QUEST-40u: one joins or leaves: the grid
    if P.friendRole() == 'follow' then P.friendButton() end
end)
-- QUEST-40m: her casts and the game's refusals while she follows, the last 20, for Send debug (whether a shield the game
-- refuses lets the heal on the line under it go)
P.CASTS_KEPT = 20
P.casts = {}
local function logCast(what, text)
    if P.friendRole() ~= 'follow' then return end
    local l = P.casts
    l[#l + 1] = string.format('%.1f %s %s%s', FS.game.now() or 0, what, tostring(text), FS.game.inCombat() and ' (fight)' or '')
    while #l > P.CASTS_KEPT do table.remove(l, 1) end
end
P:listen('UNIT_SPELLCAST_SENT', function(unit, _, _, spell)
    if unit == 'player' then logCast('cast', FS.game.spellName(spell) or spell) end
end)
P:listen('UNIT_SPELLCAST_FAILED', function(unit, _, spell)
    if unit == 'player' then logCast('failed', FS.game.spellName(spell) or spell) end
end)
P:listen('UI_ERROR_MESSAGE', function(_, text) logCast('refused', text) end)
-- QUEST-40t (his "keeps track of the Weakened Soul timer 15 seconds until next bubble and who she cast it on"): her last
-- shield, whom and when: the game names the cast's target as it is sent, and the shield counts once the cast goes.
P.WEAK_SOUL = 15        -- seconds before the same one can be shielded again (his number)
local shieldSent
local function isShield(name)
    for _, s in ipairs((P.FRIEND_SPELLS[(FS.game.player() or {}).class or ''] or {}).shield or {}) do
        if s == name then return true end
    end
    return false
end
P:listen('UNIT_SPELLCAST_SENT', function(unit, target, guid, spell)
    if unit ~= 'player' or not isShield(FS.game.spellName(spell) or spell) then return end
    local who = type(target) == 'string' and target ~= '' and target:match('^[^%-]+') or nil
    shieldSent = {guid = guid, name = who, at = FS.game.now()}
end)
P:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, guid, spell)
    if unit ~= 'player' or not shieldSent then return end
    if guid == shieldSent.guid or (guid == nil and isShield(FS.game.spellName(spell) or spell)) then
        P.shieldMark = {name = shieldSent.name, at = FS.game.now()}
        shieldSent = nil
    end
end)
P:answer('shieldOn', function()
    local m = P.shieldMark
    if not m then return nil end
    local left = P.WEAK_SOUL - (FS.game.now() - m.at)
    if left <= 0 then return nil end
    return {name = m.name, left = left}
end)

-- QUEST-40g (12-04: "yeah talking flights together would be great"; the idea offered: "when you take a flight, her To
-- do leads with 'Fly to Menethil' at the flight master"): the leader's flight, told to the follower's copy. Her list
-- leads with "Fly to <it>" (its node glows on her flight map, ROUTE-23a; the To do's press targets the flight master);
-- her big button's right click targets the flight master too, so her middle click (Interact) opens his map. When her
-- flight map opens, that flight is taken for her (as ROUTE-17: never with Shift held, in the gamepad style or in a
-- fight, and only with the auto flight on). It waits 10 minutes, or until she flies.
function P.flyRow(name)
    local f = flightWaits()
    if not f then return nil end
    local m = flightMaster()
    return {key = 'fly', words = 'Fly to ' .. tostring(f.name) .. ' · ' .. name .. ' flew there', button = true,
            place = m, flyTo = f.name, act = (m and m.name) and {type = 'macro', macrotext = '/target ' .. m.name} or nil,
            why = name .. ' took this flight: talk to ' .. tostring(m and m.name or 'the flight master')
                .. ' (your middle click on your big button, after its right click) and it is taken for you (QUEST-40g)'}
end
local function plainNode(n) return tostring(n or ''):lower():gsub('%s+', ' '):match('^%s*(.-)%s*$') end
function P.takeHisFlight()
    local f = flightWaits()
    if not f or P.friendRole() ~= 'follow' then return nil end
    if FS.game.shiftDown() or FS.game.inCombat() or FS.game.gamepad() or FS.setting('Trips', 'flights') == false then
        return nil
    end
    local want = plainNode(f.name)
    local town = want:match('^([^,]+)')
    local pick
    for _, n in ipairs(FS.game.taxiMapNodes()) do
        if n.type == 'REACHABLE' and n.name then
            local have = plainNode(n.name)
            if have == want then pick = n; break end
            if not pick and town and have:match('^([^,]+)') == town then pick = n end
        end
    end
    if not pick then
        FS.game.say(tostring(f.name) .. ' is not on your flight map yet: follow ' .. first((partner() or {}).name)
            .. ' there another way.')
        return nil
    end
    FS.game.takeTaxi(pick.slot)
    return pick.slot
end
P:listen('TAXIMAP_OPENED', function() if flightWaits() then P:after(0.6, P.takeHisFlight, 'his flight') end end)
P:listen('Travel.flightTaken', function(name)
    local role = P.friendRole()
    if role == 'lead' then tellFriend('fly', name)
    elseif role == 'follow' and flyTo then flyTo = nil; refresh() end
end)

-- OTHER-11ai (12-08, Thumpwell leading Lenna in Stonetalon, 0.7.597: "MAJOR STutter issues man i thought we fixed these";
-- his slow frames: 60-105 ms on every 25 yd step, the To do, the Companion and the HUD's marks all drawn again, as this
-- line's yards were new on each step of his): the yards apart are those of the last drawing for P.SPOT_REDRAW seconds
-- (as her spots, OTHER-11z), at once when she comes within or leaves the meeting yards (QUEST-13m) or the line lost them
local lineApart, lineApartAt, lineNear
local function heldApart(apart)
    if not apart then lineApart = nil; return nil end
    local t, near = FS.game.now(), apart <= P:setting('meetYards')
    if lineApart and near == lineNear and t - lineApartAt < P.SPOT_REDRAW - 1 then return lineApart end
    lineApart, lineApartAt, lineNear = apart, t, near
    return apart
end
local function partnerLine(p)
    local name = first(p.name)
    local r = type(p.ready) == 'table' and p.ready or nil
    local _, apart = FS.ask('Party link', 'partnerAt')
    apart = heldApart(apart)                                                                -- OTHER-11ai
    local where
    if r and r.atMeet then where = 'at the meeting spot'
    elseif r and not r.ready then where = tostring(r.left or 0) .. ' left' .. ((r.next and r.next ~= '') and (' (' .. r.next .. ')') or '')
    elseif r then where = 'ready' end
    if apart and not (r and r.atMeet) then where = (where and (where .. ' · ') or '') .. math.floor(apart + 0.5) .. ' yd' end
    return {key = 'line', words = 'Party with ' .. tostring(p.name) .. ' (' .. tostring(p.level or '?') .. ')'
                .. (where and (' · ' .. name .. ': ' .. where) or ''),
            why = 'Your partner, as the party link last heard (QUEST-13m)', wait = 'The party line'}
end

function P.rows()
    local p = partner()
    if not p then
        lastInfo = nil
        return {{key = 'alone', words = 'Party: no partner in your party yet',
                 wait = "Party waits for your partner's copy of ForeverSquire in your party",
                 why = 'Party mode needs your partner in your party, with ForeverSquire on'}}
    end
    if P.friendRole() == 'follow' then return P.followRows(p) end            -- QUEST-40d
    local s = mine()
    local pw = FS.ask('Party link', 'who')
    local w = myWho()
    local name = first(p.name)
    local out = {partnerLine(p)}
    for _, r in ipairs(FS.ask('Leveling', 'timedRows') or {}) do out[#out + 1] = r end       -- QUEST-25: first, in town too
    -- DUNGEON-08a, 08b: in a dungeon, picked or not, the list is its run's (QUEST-10e), never the journey's; dead after the
    -- run of the one picked for both, back to his body first
    local held, hphase = P.dungeonHolds()
    if hphase == 'in' or hphase == 'dead' then
        lastTrip = nil
        lastInfo = {phase = 'out', left = 0, ready = true}
        if hphase == 'dead' then
            out[#out + 1] = {key = 'bodyFirst', words = 'Back to your body first: then the turn-ins of ' .. held,
                             wait = 'Dead after the run of ' .. held,
                             why = 'After the run its turn-ins lead (JOURNEY-08n); the list stays the dungeon\'s (DUNGEON-08a)'}
        elseif #(FS.ask('Dungeons', 'runList') or {}) == 0 then
            out[#out + 1] = {key = 'inDungeon', words = 'In ' .. held .. ': no quest of it left to do here',
                             wait = 'Nothing of it in your log to do in the run',
                             why = 'In a dungeon the list is only its own (DUNGEON-08b): out again, its turn-ins lead'}
        end
        return out
    end
    local j = P.journey()
    local steps = P.next(j, P:setting('showSteps'))
    local drows = P.dungeonRows(p, pw, w)
    -- JOURNEY-08j (12-14, Idlewood and Lenna in Kharanos, Gnomeregan picked: "IF WE ARE going to a dungeon then get rid of
    -- the JOURNEY to Stranglethorn stuff. we only want to see dungeon stuff when going to a dungeon. and i had to click
    -- manually on the Pick up Gnogaine"): a dungeon picked for both (JOURNEY-08a), its rows are the list: no journey
    -- steps, no hand-ins or shares of the journey, nothing for later; the partner line and a timed quest's rows stay.
    -- So the To do is the trip's (a row of the journey he clicked before is gone from the list).
    lastTrip = nil
    if P.go() and #drows > 0 then
        for _, r in ipairs(drows) do out[#out + 1] = r end
        lastTrip = drows
        lastInfo = {phase = inTown() and 'go' or 'out', left = 0, ready = true}
        return out
    end
    local dshared = {}
    local handIns = {}                                                     -- QUEST-13l's, never QUEST-32d's too
    local doing = {}                                                       -- JOURNEY-08f: the trip's, never twice
    for _, r in ipairs(drows) do
        local id = tonumber(r.key:match('^dshare(%d+)$')); if id then dshared[id] = true end
        local tid = tonumber(r.key:match('^dturnh?(%d+)$')); if tid then handIns[tid] = true end            -- JOURNEY-08e's
        local did = tonumber(r.key:match('^ddo(%d+)$')); if did then doing[did] = true end
    end
    local town = inTown()
    local info = {phase = 'out'}
    FS.ask('Leveling', 'sweepPlace', nil)                                -- QUEST-20d: set again by its leading objective
    local function add(list) for _, r in ipairs(list) do out[#out + 1] = r end end
    local function addSteps()
        add(drows)
        local along = {}
        for _, a in ipairs(P.along(j)) do
            if not handIns[a.id] and a.before <= #steps then                  -- QUEST-32d: as its step comes in view
                along[a.before] = along[a.before] or {}
                table.insert(along[a.before], a)
            end
        end
        for i, st in ipairs(steps) do
            for _, a in ipairs(along[i] or {}) do
                local r = P.alongRow(a, steps)
                if r then out[#out + 1] = r end
            end
            if (i == 1 or not st.bg) and not (st.kind == 'obj' and doing[tonumber(st.q) or -1]) then   -- JOURNEY-08f
                out[#out + 1] = stepRow(st, j, p, i == 1)                                        -- UI-67b: the rest below
            end
        end
        add(P.wayRows(j, steps[1], steps))                                                    -- UI-67d: the shown
        if not j then
            local leads = FS.ask('Party link', 'leads')
            out[#out + 1] = {key = 'waitJourney', words = leads and 'The app plans your journey together'
                                 or ('Waiting for ' .. name .. "'s copy: it plans your journey together"),
                             wait = leads and 'The Sync on your list brings it in' or ('It comes over the party link from ' .. name),
                             why = 'One journey for two, compiled by the app on the copy of the party leader (QUEST-13i)'}
        end
    end
    if town then
        local leaving = P.leaving(p, pw, w)
        add(leaving)
        for _, r in ipairs(leaving) do local id = tonumber(r.key:match('^turn(%d+)$')); if id then handIns[id] = true end end
        local left, nextWords = others.left, others.next
        for _, r in ipairs(leaving) do
            if not r.wait then left = left + 1; nextWords = nextWords or r.words end
        end
        info.left, info.next = left, nextWords
        -- JOURNEY-19j (12-07, Party in Thelsamar, the To do greyed "Your errands first: 3 left (the button below)": "errrands
        -- should never hold up the main todo button for questing in any mode"): the leaving errands (QUEST-13l) never hold
        -- the journey: they stay on the Quick button and in the Errands section, the partner line still says how many each
        -- has left (was: QUEST-13m's "his leaving done", the phase 'ready' with no journey row at all)
        -- QUEST-13m2 (12-13, Idlewood in Ironforge, "Meet Lenna at Dungar Longdrink" for a journey to the Wetlands: "this says
        -- nothing about where to go or what to do. if anything the meeting point should be where something actually
        -- happens, like meeting at the quest mobs, or meeting at a quest pickup we each have to get on our own"): no
        -- meeting in town (was QUEST-13m's flight master or first stop, QUEST-13m1 when the partner was away): the
        -- journey's first step leads each one from where they stand, and they meet there, at the work. A dungeon picked
        -- for both: its own rows lead, and they meet at its entrance (JOURNEY-08b, 08c)
        info.phase = 'go'
        local before = #out
        addSteps()
        local r1 = out[before + 1]
        if r1 and r1.key ~= 'waitJourney' and not P.go() then
            r1.why = 'No meeting in town: you each go here, and meet ' .. name .. ' at it (QUEST-13m2)\n' .. tostring(r1.why)
        end
        info.ready = left == 0
    else
        info.left, info.ready = 0, true
        for _, r in ipairs(P.leaving(p, pw, w, dshared)) do              -- what passes between them, out there too
            if r.key:find('^share') or r.key:find('^pick') or r.key:find('^turn') then out[#out + 1] = r end
            local id = tonumber(r.key:match('^turn(%d+)$'))
            if id then handIns[id] = true end
        end
        addSteps()
    end
    if others.waiting > 0 then                                             -- QUEST-13l: his own errands wait
        out[#out + 1] = {key = 'later', words = 'Your own: ' .. others.waiting .. ' for later',
                         wait = 'After the party: the Party button ends it (MODE-03), and picks it up again',
                         why = 'Your own errands, kept for after the party'}
    end
    for _, r in ipairs(FS.ask('Leveling', 'laterRows') or {}) do out[#out + 1] = r end       -- QUEST-25c: at the end
    lastInfo = info
    return out
end

------------------------------------------------------------------------------------------------------------- asks
P:answer('steps', function() return P.rows() end)
-- QUEST-25: Leveling's timed rows are Party's first ones: drawn again on its tick, its turn-in taking the button
P:listen('Leveling.timed', function() P:announce('steps') end)
P:listen('Leveling.lead', function(key) P:announce('lead', key) end)
P:listen('Leveling.steps', function(why) if why == 'aim' then P:announce('steps') end end)    -- QUEST-20d: its next spot
-- JOURNEY-19c (12-02: "the hud is pointing completely in the opposite direction too": it showed his own leveling plan's
-- step): in a party the HUD and the quest item button follow the party's step
local function partyLead()
    if not controls() or P.friendRole() then return nil end                 -- QUEST-40d: no journey to lead
    if P.go() or P.dungeonHolds() then return nil end            -- JOURNEY-08j, DUNGEON-08a: no journey step leads
    return P.next(P.journey(), 1)[1]
end
-- JOURNEY-19e (12-03, Duskwood: "no matter what i click hud stays on loot iras dagger": his Later on that step moved the
-- To do and the pin to "Turn in Deliver the Thread · Abercrombie", the HUD kept the journey's first step): the party's
-- step the To do leads (his Later, his pick) is the HUD's and the quest item button's; with none of Party's steps
-- leading, the journey's first (JOURNEY-19c)
local function ledStep()
    if not controls() then return nil end
    local r = FS.ask('Director', 'leading')
    local n = r and r.owner == 'Party' and tonumber(tostring(r.key or ''):match('^step(%d+)$'))
    local s = n and P.stepAt(P.journey(), n)                                              -- QUEST-30c
    if s then return s end
    return partyLead()
end
-- JOURNEY-35: the journey's where for the Journey head (Leveling's words)
P:answer('where', function()
    -- JOURNEY-08j: "DUNGEON · Gnomeregan", never the journey; DUNGEON-08a: in every part of its trip, and in any dungeon
    local d, phase = nil, nil
    if controls() and not P.friendRole() then d, phase = P.dungeonHolds() end
    if d then
        local g = P.goSaved()
        local now = (phase == 'in' and ' · the run (QUEST-10e)') or (phase == 'dead' and ' · back to your body, then its turn-ins')
            or ((g and g.ran) and ' · after the run: its turn-ins (JOURNEY-08n)') or ' · its quests first, then its entrance (JOURNEY-08a)'
        return {label = 'DUNGEON', head = tostring(d), lines = {'Now: ' .. tostring(d) .. now}}
    end
    local j = controls() and not P.friendRole() and P.journey()
    local s = j and P.next(j, 1)[1]
    return s and FS.ask('Leveling', 'whereIn', j.steps, s) or nil
end)
P:answer('current', function()
    local _, hphase = P.dungeonHolds()
    if controls() and hphase == 'in' then                         -- DUNGEON-08a: inside, the run's quest (QUEST-10j)
        local rq = tonumber(FS.ask('Dungeons', 'runQuest'))
        if rq then return rq, 'obj' end
        return nil
    end
    if controls() and (P.go() or hphase) then                     -- JOURNEY-08j: the trip's stop the To do leads
        local t = P.townLead()
        local q = t and tonumber(tostring(t.key):match('^%a+(%d+)$'))
        if q then return q, P.townKind(t.key) end
        return nil
    end
    local s = ledStep()                                                                    -- JOURNEY-19e
    if s then return tonumber(s.q), s.kind end
end)
-- JOURNEY-19d (12-03, Party in Lakeshire: "its confusing because my HUD is pointing somewhere else than what my todo
-- is telling me": the To do led "Turn in Messenger to Stormwind · Magistrate Solomon", 170 yd, the HUD the path's
-- Stolen Weapon 860 yd off): a town row of the party's leading the To do (a hand-in here, her quest
-- to pick up, the bank, the meeting spot) is the HUD's too, as Leveling's (QUEST-32c); a share is a press, no walk:
-- the next town row he walks to.
local TOWN_ROWS = {turn = 'turn', pick = 'pick', bank = 'bank', meet = 'meet', along = 'turn',   -- QUEST-32d's too
                   dpick = 'pick', dhelp = 'pick', dgo = 'go', dturn = 'turn', dturnh = 'turn',   -- JOURNEY-08a's, 08e's
                   ddo = 'obj'}                                                                    -- JOURNEY-08f's, 08j
local function townKind(key)
    local k = tostring(key or ''):match('^(%a+)')
    return k and TOWN_ROWS[k] or nil
end
P.townKind = townKind
function P.townLead()
    if not controls() then return nil end
    local r = FS.ask('Director', 'leading')
    if not (r and r.owner == 'Party') then return nil end
    if r.place and townKind(r.key) then return r end
    if P.go() or P.dungeonHolds() then                 -- JOURNEY-08j: the trip's first stop, never the journey's step
        for _, x in ipairs(lastTrip or {}) do
            if x.place and not x.wait and townKind(x.key) then return x end
        end
        return nil
    end
    local p = tostring(r.key or ''):find('^share') and partner()
    if not p then return nil end
    for _, x in ipairs(P.leaving(p, FS.ask('Party link', 'who'), myWho())) do
        if x.place and not x.wait and townKind(x.key) then return x end
    end
    return nil
end
P:answer('hudQuest', function()
    local _, hphase = P.dungeonHolds()
    if controls() and hphase == 'in' then return FS.ask('Leveling', 'runHud') end          -- DUNGEON-08a
    local t = P.townLead()
    if t then
        local kind, pl = townKind(t.key), t.place
        local q = tonumber(tostring(t.key):match('^%a+(%d+)$'))
        local words = tostring(t.words or '')
        local line1 = words:match('^(.-) · ') or words
        local line2 = (pl.name and not line1:find(tostring(pl.name), 1, true)) and tostring(pl.name) or nil
        local spots = (pl.map and pl.x and pl.y) and {{map = pl.map, x = pl.x, y = pl.y, n = 1}} or nil
        local e = spots and q and FS.ask('Way in', 'entrance', {q = q, kind = kind}, spots[1])            -- ROUTE-25
        if e then spots, line1 = {{map = e.map, x = e.x, y = e.y, n = 1}}, FS.ask('Way in', 'words', line1) or line1 end
        return {kind = kind, q = q, line1 = line1, line2 = line2, spots = spots, map = pl.map, x = pl.x, y = pl.y}
    end
    local s = ledStep()                                                                    -- JOURNEY-19e
    if s and s.kind == 'travel' then                                                                       -- UI-56e
        local j = P.journey()
        return FS.ask('Leveling', 'hudTravel', s, j and j.steps or {}, 'Party')
    end
    if not s or s.kind == 'learn' or not tonumber(s.q) then return nil end
    local p = partner()
    local help = (s.help and p) and ('Help ' .. first(p.name) .. ': ') or ''
    local spots = (s.map and s.x and s.y) and {{map = s.map, x = s.x, y = s.y, n = 1}} or nil
    local e = spots and FS.ask('Way in', 'entrance', {q = s.q, kind = s.kind, what = s.what}, spots[1])     -- ROUTE-25
    if e then
        spots = {{map = e.map, x = e.x, y = e.y, n = 1}}
        help = (FS.ask('Way in', 'words', '') or '') .. help
    end
    if s.kind == 'obj' then
        local pr = (s.help and P.partnerCount(s)) or (not s.help and progressOf(s)) or nil          -- JOURNEY-34e
        local what = (s.what and s.what ~= '' and s.what) or s.title
        return {kind = 'obj', q = s.q, line1 = help .. tostring(what) .. (pr and (' ' .. pr) or ''),
                line2 = tostring(s.title or ''), spots = spots, map = s.map, x = s.x, y = s.y}
    end
    if s.kind == 'pick' and s.startItem then
        return {kind = 'pick', q = s.q, line1 = help .. 'Loot ' .. tostring(s.what), line2 = s.mobName, spots = spots,
                map = s.map, x = s.x, y = s.y}
    end
    return {kind = s.kind, q = s.q, line1 = help .. (s.kind == 'pick' and 'Pick up ' or 'Turn in ') .. tostring(s.title or s.what or ''),
            line2 = s.who, spots = spots, map = s.map, x = s.x, y = s.y}
end)
-- JOURNEY-15a (12-02: in a party, a step row had no Drop, no Not here: Party never said which quest a row is): the quest a
-- step's row is, for the Director's and Quests' right-click menus
P:answer('questOf', function(key)
    local n = tonumber(tostring(key or ''):match('^step(%d+)$'))
    local s = n and P.stepAt(P.journey(), n)                                                -- QUEST-30c
    if not (s and tonumber(s.q)) then return nil end
    return {quest = tonumber(s.q), kind = s.kind, npc = tonumber(s.npc), title = s.title or s.what, who = s.who,
            what = s.what, map = s.map, x = s.x, y = s.y}                                   -- ROUTE-25: its place
end)
P:listen('Way in.changed', function() P:announce('steps') end)                         -- ROUTE-25
P:answer('journey', function() return P.journey() end)
P:answer('dungeonHolds', function()                                                       -- DUNGEON-08a
    if not controls() or P.friendRole() then return nil end
    return P.dungeonHolds()
end)
-- QUEST-15h: the dungeons the party is going to: the one waiting for both (JOURNEY-08) and any whose quest the plan for
-- two carries ({[name] = true}); nothing while Party is not in control
P:answer('dungeonsTaken', function()
    if not controls() then return nil end
    local set = {}
    local g = P.go()                                    -- QUEST-15l: the one picked for both, whatever the link last told
    if g and g.name then set[g.name] = true end
    local p, pw = partner(), FS.ask('Party link', 'who')
    local d = (p and pw) and P.dungeon(p, pw, myWho())
    if d and d.name then set[d.name] = true end
    local j = P.journey()
    for _, s in ipairs(j and j.steps or {}) do
        local id = tonumber(s.q)
        local n = id and (FS.ask('Dungeons', 'ofQuest', id) or FS.ask('Quest data', 'dungeonOf', id))
        if n then set[n] = true end
    end
    return set
end)
-- His quests to take: the journey's pickups that are his, a quest in her log he can take (QUEST-13d), the waiting
-- dungeon's pickups (JOURNEY-08); only while Party is in control.
P:answer('wantsQuest', function(id)
    id = tonumber(id)
    if not (id and controls() and partner()) then return false end
    local j = P.journey()
    for _, s in ipairs(j and j.steps or {}) do
        if tonumber(s.q) == id and not s.help and (s.kind == 'pick' or FS.ask('Quests', 'inLog', id)) then
            return true                                       -- QUEST-15e: a step of the plan for two is kept
        end
    end
    local pw = FS.ask('Party link', 'who')
    if pw and pw.inLog[id] and not profQuest(id) and canTake(id, myWho()) then return true end      -- JOURNEY-36a
    return lastPicks[id] == true
end)
P:answer('phase', function() return lastInfo and lastInfo.phase end)
P:answer('debug', function()
    local s = mine() or {}
    local j = P.journey()
    local nxt = P.next(j, 1)[1]
    local leads, why = FS.ask('Party link', 'leads')
    return {controls = controls(), partner = partner() and partner().name, ended = s.ended, leads = leads, leadsWhy = why,
            phase = lastInfo and lastInfo.phase, left = lastInfo and lastInfo.left, later = others.waiting,
            journey = j and {source = j.source, stamp = j.stamp, interim = j.interim, steps = #j.steps, low = j.low, high = j.high},
            next = nxt and (nxt.n .. ' ' .. nxt.kind .. ' ' .. tostring(nxt.title)), asked = s.askedFor, askedWhy = s.askedWhy,
            refused = s.refused, shareTexts = FS.game.shareTexts().names,                         -- QUEST-13z
            casts = #P.casts > 0 and P.casts or nil,                                                   -- QUEST-40m
            cvarsNotKept = next(cvarNotKept) and cvarNotKept or nil}                                   -- QUEST-40o
end)

------------------------------------------------------------------------------------------------------------ events
local function changed()
    P:announce('steps')
    P.check()
    P.friendRows()                                                          -- QUEST-40b
end
-- UI-67d: as he walks, his list is drawn again when the objectives whose spawns are where he stands change (looked at
-- every 2 s while he moves, Leveling's L.NEAR_KEEP; nothing drawn while they stay the same)
P.NEAR_LOOK = 2
local nearSig, nearAt = '', -1e9
P:listen('Travel.moved', function()
    if not controls() or P.friendRole() == 'follow' then return end
    local t = FS.game.now()
    if t - nearAt < P.NEAR_LOOK then return end
    nearAt = t
    local j = P.journey()
    if not j then return end
    local steps = P.next(j, P:setting('showSteps'))
    local keys = {}
    for _, r in ipairs(P.wayRows(j, steps[1], steps)) do if r.near then keys[#keys + 1] = r.key end end
    local sig = table.concat(keys, ',')
    if sig ~= nearSig then nearSig = sig; changed() end
end)
-- The Director's list: what leaving still needs of the others (a Now need or the leaving kit not greyed), and how many
-- of his own wait. Then his readiness goes to his partner's copy, and the leader's journey too.
P:listen('Director.list', function(rows, waiting)
    local left, nextWords = 0, nil
    for _, r in ipairs(rows or {}) do
        if r.owner ~= 'Party' and r.kind ~= 'step' and not r.wait then
            left = left + 1
            nextWords = nextWords or r.words
        end
    end
    local wait = 0
    for _, n in pairs(waiting or {}) do wait = wait + (tonumber(n) or 0) end
    if left ~= others.left or wait ~= others.waiting or nextWords ~= others.next then
        others = {left = left, next = nextWords, waiting = wait}
        if controls() then P:announce('steps') end
    end
    if controls() and lastInfo then P:announce('ready', lastInfo) end
    if controls() then tellJourney(false) end
end)
P:listen('Director.pressed', function(owner, key)
    if owner ~= 'Party' then return end
    if key == 'follow' and P.friendRole() == 'lead' then                     -- QUEST-40c: "follow me"
        local p = partner()
        askedAt = FS.game.now()
        tellFriend('follow')
        FS.game.say('Asked ' .. first(p and p.name) .. ' to follow you.')
        P:after(P.FOLLOW_ASKED + 0.1, P.friendRows, 'follow asked')
        P.friendRows()
        return
    end
    local id = tonumber(tostring(key):match('^d?share(%d+)$'))
    if id then
        local p = partner()
        if FS.game.questPushable(id) == false then                               -- QUEST-13p
            FS.game.say('The game will not share this quest.')
            return
        end
        FS.game.shareQuest(id)
        local e = FS.ask('Quests', 'quest', id)
        FS.game.say('Shared ' .. tostring(e and e.title or id) .. ' with ' .. tostring(p and p.name or 'your partner'))
        sharing = {id = id, at = FS.game.time()}                              -- QUEST-13r: its answer awaited
        P:after(P.SHARE_WAIT + 1, changed, 'share answer')
        changed()
    end
end)
-- QUEST-13r: the game's answer to the share sent (its own words, Game.shareAnswer); a moment past the 2 minutes of a busy
-- partner, the row is offered again.
local function shareAnswered(...)
    if not sharing then return end
    local msg
    for i = 1, select('#', ...) do
        local v = select(i, ...)
        if type(v) == 'string' then msg = v; break end
    end
    local p = partner()
    if not (msg and p and msg:find(first(p.name), 1, true)) then return end    -- QUEST-13z: only an answer naming her
    local kind = FS.game.shareAnswer(msg)
    if not kind then return end
    shareState[sharing.id] = {kind = kind, at = FS.game.time()}
    if KEPT[kind] then P.refuse(p.name, sharing.id, (FS.ask('Party link', 'who') or {}).done) end   -- QUEST-13z
    sharing = nil
    if AGAIN[kind] then P:after(P.SHARE_RETRY + 1, changed, 'share again') end
    changed()
end
for _, ev in ipairs({'CHAT_MSG_SYSTEM', 'UI_INFO_MESSAGE', 'UI_ERROR_MESSAGE'}) do P:listen(ev, shareAnswered) end
-- QUEST-13z: a share of hers his game refused: kept so her quest is no row of his to pick up, and her copy told
local function refusedToMe(...)
    local p = partner()
    if not p then return end
    local msg
    for i = 1, select('#', ...) do
        local v = select(i, ...)
        if type(v) == 'string' then msg = v; break end
    end
    if not (msg and msg:find(first(p.name), 1, true)) then return end
    local kind, who, title = FS.game.shareRefusedToMe(msg)
    if not (kind and sameName(who, p.name)) then return end
    local pw = FS.ask('Party link', 'who') or {}
    for id in pairs(pw.inLog or {}) do
        local q = FS.ask('Quest data', 'quest', id)
        if q and q.n == title and KEPT[kind] then P.refuse('me', id, FS.ask('Quests', 'doneSet') or {}) end
    end
    if FS.ask('Party link', 'inParty', p.name) then FS.ask('Party link', 'sendRefused', title, kind) end
    changed()
end
for _, ev in ipairs({'CHAT_MSG_SYSTEM', 'UI_INFO_MESSAGE', 'UI_ERROR_MESSAGE'}) do P:listen(ev, refusedToMe) end
-- QUEST-13z: his partner's game refused a share of his (her copy says so): settled as if his own game had answered
P:listen('Party link.shareRefused', function(title, kind)
    local p = partner()
    if not (p and title) then return end
    kind = kind or 'refused'
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and e.title == title then
            shareState[id] = {kind = kind, at = FS.game.time()}
            if KEPT[kind] then P.refuse(p.name, id, (FS.ask('Party link', 'who') or {}).done) end
            if sharing and sharing.id == id then sharing = nil end
        end
    end
    changed()
end)
P:listen('Party link.left', function() shareState, sharing = {}, nil end)      -- a new party: every share offered again
P:listen('Director.mode', function(name)
    local p = partner()
    local role = P.friendRole()                                             -- QUEST-40: Party picked by the leader, or
    if (role == 'lead' and name == 'Party') or (role == 'follow' and name ~= 'Party') then      -- her own mode: it ends
        P.endFriend(true)
    end
    if name == 'Party' then
        if (mine() or {}).ended then mine().ended = nil end                   -- Resume: Party picked again
    elseif p and not ended(p) then
        local s = mine()
        s.ended, s.went = {name = p.name, at = FS.game.time()}, nil           -- End: his own mode picked
    end
    changed()
end)
-- JOURNEY-08a: the Companion's "Go to a dungeon..." (or its "Stop going to X") in Party, for both copies.
P:answer('takesDungeon', function() return controls() and partner() ~= nil end)
-- JOURNEY-08h: the trip's way and order, for a dungeon he picked alone (Leveling's rows)
P:answer('onTheWay', function(place, ent, start) return P.onTheWay(place, ent, start) end)
P:answer('goOrder', function(list, start, byTime) return P.goOrder(list, start, byTime) end)
P:answer('go', function() if controls() then return P.goSaved() end end)                  -- JOURNEY-08n: in the run too
P:listen('Companion.dungeon', function(r)
    if not (controls() and partner()) then return end
    if type(r) == 'table' then
        local name = r.name or r.words
        local here = FS.ask('Travel', 'here') or {}
        P.setGo({name = name, map = here.map, x = here.x, y = here.y, at = FS.game.time(), by = FS.game.me()})
        FS.game.say(string.format('Going to %s with %s: its quests first, for both of you, then the dungeon. The Dungeon button stops it.',
            tostring(name), first(partner().name)))
    elseif P.go() then
        local g = P.go()
        P.setGo(nil)
        FS.game.say('No more trip to ' .. tostring(g.name) .. ' for you two.')
    end
    changed()
end)
P:listen('Party link.go', function(g, sender)
    local cur = P.goSaved()                                                               -- JOURNEY-08n: in the run too
    if type(g) == 'table' and g.name then
        -- JOURNEY-08g (12-06, inside The Deadmines: the trip's "Pick up The Defias Brotherhood · The Defias Traitor,
        -- Westfall" back on his list): his copy asks her copy for everything after a loading screen, and hers told its
        -- own pick again; a pick he already reached the dungeon of (made before he went in) never starts the trip again
        local s = mine()
        local ended = s and s.goEnded
        local pickedAt = FS.game.time() - (tonumber(g.age) or 0)
        local inside = false
        for _, n in ipairs(FS.ask('Dungeons', 'here') or {}) do if n == g.name then inside = true end end
        if inside or (type(ended) == 'table' and ended.name == g.name and pickedAt <= (tonumber(ended.at) or 0) + 5) then
            changed()
            return
        end
        if not (cur and cur.name == g.name) then
            P.setGo({name = g.name, map = g.map, x = g.x, y = g.y, at = FS.game.time() - (tonumber(g.age) or 0), by = sender}, true)
            FS.game.say(string.format('%s picked %s for you both: its quests first, then the dungeon.', tostring(sender), g.name))
        end
    elseif cur then
        P.setGo(nil, true)
        FS.game.say(tostring(sender) .. ' stopped the trip to ' .. tostring(cur.name) .. '.')
    end
    changed()
end)
-- In the dungeon that waited for both: done for this party (the run is his own time).
P:listen('Dungeons.entered', function(name)
    local g = P.goSaved()
    if g and (name == g.name or inGoDungeon(g)) then                                     -- JOURNEY-08n: its run (was: its end)
        if P.friendRole() == 'follow' then                     -- QUEST-40d: a copy that follows has no rows of its own
            P.setGo(nil, true)
            local s0 = mine()
            if s0 then s0.goEnded = {name = g.name, at = FS.game.time()} end              -- JOURNEY-08g
        else
            g.ran = g.ran or FS.game.time()
            g.last = FS.game.time()
        end
    end
    -- DUNGEON-08b: going in with none picked for both picks it here, in its run already, so out again its turn-ins
    -- lead; each copy its own (never told: her copy picks it as she goes in)
    if not g and name and controls() and partner() and not P.friendRole() and FS.ask('Dungeons', 'entrance', name) then
        local t = FS.game.time()
        P.setGo({name = name, at = t, ran = t, last = t, by = FS.game.me(), auto = true}, true)
        FS.game.say(string.format('In %s: Dungeon mode on for you both. Its run leads; out again, its turn-ins. The '
                                  .. 'Dungeon button stops it.', tostring(name)))
    end
    local p = partner()
    if not (p and name) then return end
    local s = mine()
    s.dungeons = s.dungeons or {}
    s.dungeons[tostring(p.name)] = s.dungeons[tostring(p.name)] or {}
    s.dungeons[tostring(p.name)][name] = true
end)
P:listen('Party link.joined', function()
    local s = mine()
    if s.ended and not ended(partner()) then s.ended = nil end            -- a new partner: a new party
    P.take()
    tellJourney(true)
    changed()
end)
P:listen('Party link.asked', function() tellJourney(true) end)
P:listen('Party link.left', function()
    local s = mine()
    s.went = nil
    forgetJourney()                                                         -- OTHER-11ac
    if controls() then P:announce('giveBack') end                          -- leaving the party gives the mode back
    changed()
end)
-- OTHER-11z (12-05, Brightwell in Elwynn, Party mode with Lenna: "massively long persistent stutter in game"; his debug:
-- ~65 ms nearly every second, each one a spot of hers): her copy tells her spot once a second while she moves (Q-MAP-12)
-- and each one made his whole To do again. A spot alone redraws it (the party line's yards) at most every P.SPOT_REDRAW
-- seconds, the last spot when the time is up, and at once when she comes within or leaves the meeting yards (QUEST-13m).
P.SPOT_REDRAW = 10
local spotAt, spotNear, spotLater = -1e9, nil, false
local heard
local function nearNow()
    local _, apart = FS.ask('Party link', 'partnerAt')
    return apart ~= nil and apart <= P:setting('meetYards')
end
local function spotDraws()
    local near, t = nearNow(), FS.game.now()
    if near == spotNear and t - spotAt < P.SPOT_REDRAW then
        if not spotLater then
            spotLater = true
            P:after(spotAt + P.SPOT_REDRAW - t, function()
                spotLater = false
                spotAt, spotNear = FS.game.now(), nearNow()
                heard('P')
            end, 'spot')
        end
        return false
    end
    spotAt, spotNear = t, near
    return true
end
P:listen('Party link.heard', function(kind)
    if kind == 'P' and not spotDraws() then return end                              -- OTHER-11z
    heard(kind)
end)
heard = function(kind)
    if kind == 'H' then P.take() end
    if kind == 'P' or kind == 'H' or kind == 'O' or kind == 'L' then P.friendRows() end   -- QUEST-40b, 40j: her counts too
    if kind == 'H' and P.friendRole() == 'follow' then P.friendButton() end          -- QUEST-40l: his build on her strip
    if kind == 'L' or kind == 'D' or kind == 'H' then forgetJourney() end
    if kind == 'P' then                                  -- OTHER-11aj: her spot alone draws his list again (the party
        if controls() then P:announce('redraw'); P.check() end   -- line), the party's steps stand (no HUD quest again)
    else
        changed()
    end
end
P:listen('Party link.journey', function() forgetJourney(); changed() end)
P:listen('Travel.changed', function(town)
    if town == false then mine().went = nil end
end)
-- OTHER-11ai: the To do is made again on each 25 yd step by itself (the Director's own Travel.changed); the party's steps
-- are told changed when he comes into or leaves a town (was: each step too, the HUD's quest worked out again each time,
-- ~6 ms in his game), as Leveling's are only when where a step points moved (OTHER-11u)
P:listen('Travel.town', function() if controls() then P:announce('steps') end end)
for _, e in ipairs({'Quests.logChanged', 'Quests.turnedIn', 'Quests.doneChanged', 'Characters.levelUp', 'Characters.bags',
                    'TAXIMAP_OPENED', 'Dungeons.entered', 'Dungeons.left', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do
    P:listen(e, function()
        if e:find('^Quests%.') or e == 'Characters.levelUp' then forgetJourney() end     -- what each can take changed
        if controls() then changed() else P.friendRows() end                             -- QUEST-40b: his shares
    end)
end
P:listen('Core.ready', function()
    P.take()
    changed()
    if P.friendRole() == 'lead' then tellFriend('ask') end                  -- QUEST-40c: following, still?
    P.friendButton()                                                        -- QUEST-40e: hers, from a reload too
end)

-- QUEST-40: the partner's copy's word.
P:listen('Party link.friend', function(what, sender, arg)
    local p = partner()
    if not (p and sameName(p.name, sender)) then return end
    local role = P.friendRole()
    local s = mine()
    if what == 'lead' then
        if role ~= 'follow' then
            FS.game.say(string.format('Level a friend: you follow %s. %s\'s shares are accepted by themselves, and a quest '
                .. 'of yours is handed in by itself when you talk to its NPC.', tostring(p.name), first(p.name)))
        end
        s.friend = {role = 'follow', name = p.name, at = FS.game.time()}
        s.ended = nil                                                       -- Party leads her list, as Following
        if not controls() then P:announce('takeOver') end
        refresh()
    elseif what == 'end' then
        if role then P.endFriend(false, first(p.name)) end
    elseif what == 'follow' then
        P.followNow()
    elseif what == 'fly' then                                               -- QUEST-40g
        if role == 'follow' and arg then
            flyTo = {name = arg, at = FS.game.now()}
            FS.game.say(first(p.name) .. ' flew to ' .. arg .. ': your To do leads you to the flight master.')
            refresh()
        end
    elseif what == 'ask' then
        if role == 'follow' then tellFriend(following and 'following' or 'stopped') end
    elseif role == 'lead' and (what == 'following' or what == 'stopped' or what == 'blocked') then
        herFollow = what
        if what == 'following' then askedAt = nil end
        P.friendRows()
    end
end)
-- QUEST-40c: the game's own word on following, told to the leader's copy.
P:listen('AUTOFOLLOW_BEGIN', function()
    following = true
    if P.friendRole() == 'follow' then tellFriend('following'); refresh() end
end)
P:listen('AUTOFOLLOW_END', function()
    following = false
    if P.friendRole() == 'follow' then tellFriend('stopped'); refresh() end
end)
P:listen('Companion.friend', function() P.toggleFriend() end)
P:listen('Party link.joined', function()                                     -- a new party: the follower told again
    if P.friendRole() == 'lead' then tellFriend('lead'); tellFriend('follow') end
    P.friendRows()
    P.friendButton()
end)
P:listen('Party link.left', function() herFollow, askedAt = nil, nil; P.friendRows(); P.friendButton() end)

-- /fsparty end | resume: End gives his own mode back, Resume picks the party up again.
P:slash('fsparty', function(msg)
    local word = tostring(msg or ''):lower():match('^%s*(%S*)')
    if word == 'end' then P.endIt(true)
    elseif word == 'resume' then P.resume(true)
    elseif word == 'plan' then P.newPath()                                             -- JOURNEY-10d
    elseif word == 'friend' then P.toggleFriend()                                       -- QUEST-40a
    else
        local p = partner()
        FS.game.say(p and ('Party with ' .. tostring(p.name) .. (ended(p) and ' (ended)' or '') .. ': /fsparty end, /fsparty resume, /fsparty plan, /fsparty friend')
            or 'Party: no partner in your party. /fsparty end, /fsparty resume')
    end
end)

-- The Companion's waiting line: Party's own row says it ("Your own: N for later"), so the Companion shows none.
P:answer('waitingWords', function() return false end)

-- Find (the blueprint's '"Your partner" and "Party member" in Find: Party'; UI-14d, UI-44c): 'partner' (or 'your
-- partner') is the partner the party link knows, else the first of his party; 'party member' (or 'party', 'group') each
-- of his party; a member's name that one. Where each stands: the game's own map spot for the unit, else what the partner's
-- copy told (Party link partnerAt); where the game hides it (inside a dungeon) the result says so. Find follows them as
-- they move (follow = true).
P.FIND_PARTNER = {partner = true, ['your partner'] = true}
P.FIND_PARTY = {party = true, ['party member'] = true, ['party members'] = true, group = true}
P:answer('find', function(words)
    local roster = FS.game.roster() or {}
    if #roster == 0 then return nil end
    local p = partner()
    local function result(m, label)
        local place = FS.game.unitPlace(m.unit)
        if p and sameName(p.name, m.name) and not (place and place.map) then place = FS.ask('Party link', 'partnerAt') end
        local r = {kind = 'party', name = m.name, follow = true, from = 'party', look = 'partner',
                   words = tostring(m.name) .. ' (' .. label .. (m.level and (', level ' .. m.level) or '') .. ')',
                   nowhere = 'the game does not say where they are here (inside a dungeon, or too far away).'}
        if place and place.map and place.x then r.place = {map = place.map, x = place.x, y = place.y, name = m.name} end
        return r
    end
    if P.FIND_PARTNER[words] then
        for _, m in ipairs(roster) do
            if p and sameName(p.name, m.name) then return {result(m, 'your partner')} end
        end
        return {result(roster[1], 'your partner')}
    end
    local out = {}
    for _, m in ipairs(roster) do
        local lname = tostring(m.name):lower()
        if P.FIND_PARTY[words] or lname:find(words, 1, true) == 1 or lname:find(' ' .. words, 1, true) then
            out[#out + 1] = result(m, (p and sameName(p.name, m.name)) and 'your partner' or 'your party')
        end
    end
    return out
end)
