-- ForeverSquire service: Quests (squire/spec/leveling.md).
-- The quest log, the quests each character finished, and the quest windows. It plans nothing: what to take comes from
-- the modules that answer `wantsQuest` (Leveling's journey now). Ported from ArthasForever2's Game/Readers.lua,
-- QuestsDone.lua and QuestTalk.lua (QUEST-05b, 06a, 06d, 06h, 06m, 06n, 06o, 06p, 06q, 08).
-- In charge of the log and the quests' items too: the "Not here" marks every pickup honours (QUEST-22, 22a..d; QUEST-21's
-- "no such quest"), letting quests go and the full log (QUEST-15, 15a..d), the items a quest needs, starts or uses
-- (BAG-05, BAG-06, QUEST-01, 01a, 06e), their leftovers (QUEST-16), and what the quests ask him to bring: made by his
-- recipes or bought when cheaper (PROF-22), mailed or bought under its worth (QUEST-11c), and laid up ahead (QUEST-11).
-- Ported from ArthasForever2's Game/QuestNotes.lua, Game/QuestRoute.lua R.drops, Game/QuestTalk.lua T.abandon,
-- Game/Pantry.lua, Rules/Quest.lua, Rules/Mail.lua MAIL-05c, Rules/Bag.lua BAG-05/BANK-23a and Rules/Prof.lua PROF-22.
local _, FS = ...
local Q = FS.module('Quests', {
    job = 'The quest log, the quests each character finished, and the quest windows: hand-ins, the quests wanted, rewards.',
    saved = {version = 1, limit = 600000},
    logs = {talk = 200, notes = 200},
    settings = {
        {key = 'autoTurnIn', default = true, words = 'Hand in a finished quest at its NPC by itself'},
        {key = 'autoAccept', default = true, words = 'Accept the quests your plan wants by itself'},
    },
})
Q.NEXT_WINDOW = 300          -- QUEST-06d: seconds after a turn-in its next step counts as "the next step" (ours)
Q.DONE_FOR = 15              -- QUEST-06q: seconds a take or hand-in counts for its window (ours)
Q.STUCK_AFTER = 3            -- QUEST-06p: seconds after our call before a window-less conversation counts as stuck (ours)
Q.DONE_DELAY = 3             -- QUEST-05b: seconds after login before the finished list is read (the game's can be late)
Q.LOG_DELAY = 2              -- seconds after entering the world before the log is read
Q.DAY, Q.WEEK = 86400, 7 * 86400   -- QUEST-22c: missed again within the week, until he sees it
-- QUEST-22g (12-02, the Night Watch Guards "at random locations": "Not here: shouldn't be for an entire day it should
-- probably just be for like an hour right?"): a first mark lasts an hour (was a day)
Q.NOT_HERE_KEEP = 3600
Q.ABSENT_NEAR = 15           -- QUEST-22a: yards from the giver's spot (ours)
Q.ABSENT_FOR = 10            -- QUEST-22a: seconds of nameplates showing, never that NPC's (ours)
Q.BELOW_MAX = 5              -- QUEST-15a: "at most i would do is 5 levels below where i am"
Q.ABANDON_CHECK = 2          -- QUEST-15b: seconds before the log says whether the client let it go
Q.START_FOR = 30             -- BAG-06: seconds after his "Start quest" press that the quest it shows is his (ours)
Q.USE_NEAR = 150             -- QUEST-06e: yards of an objective's spot that count as its area (ours; 11-30, was 80)
Q.AHEAD = 3                  -- QUEST-11: "3 levels worth" over his own level
Q.ITEM_KILLS = 1.5           -- QUEST-11b: an item saves one and a half kills at his own pace
Q.KILL_SECS = 35             -- QUEST-11b: ArthasForever2's seconds a kill until his own are measured
Q.SLICE = 40                 -- QUEST-11: quests weighed a frame (ours)
Q.CLASS_QUEST, Q.BIND_QUEST = 12, 4   -- an item's class (QuestieDB's and the client's) and bind type for a quest item
Q.HOUR = 3600                -- PROF-22: the house's own check counts for an hour (AH-30)
-- QuestieDB's skill ids, for whether a profession quest is open to him (the Quest data plug's own list).
Q.SKILLS = {[171] = 'Alchemy', [164] = 'Blacksmithing', [333] = 'Enchanting', [202] = 'Engineering', [182] = 'Herbalism',
    [165] = 'Leatherworking', [186] = 'Mining', [393] = 'Skinning', [197] = 'Tailoring', [185] = 'Cooking',
    [129] = 'First Aid', [356] = 'Fishing', [40] = 'Poisons', [633] = 'Lockpicking'}

local turnedAt = {}          -- [quest id] = when he turned it in (this session)
local doneSet                -- this character's finished quests as a set, made again when the list changes
local hisRaces               -- JOURNEY-17d: the race lists that are his after all, made again when those or the log change
local doneHere               -- QUEST-06q: {npc, at} what we took or handed in last
local callSeq = 0

local function norm(s)
    s = tostring(s or ''):lower():gsub('%s+slain$', ''):gsub('[^%w%s]', ''):gsub('%s+', ' ')
    return (s:gsub('^%s+', ''):gsub('%s+$', ''))
end
Q.norm = norm

----------------------------------------------------------------------------------------------------------- the log
local function mine() return Q:charSaved() end

local function readLog()
    local s = mine()
    if not s then return end
    local old = {}
    for _, e in ipairs(s.log or {}) do old[e.id] = e end
    local log = FS.game.questLog()
    s.log, s.logAt = log, FS.game.time()
    s.logMax = FS.game.questLogMax() or s.logMax                     -- QUEST-04e: the log's limit, as the client gives it
    for _, e in ipairs(log) do
        local was = old[e.id]
        if e.failed and not (was and was.failed) then                                           -- QUEST-25a: counted
            s.timed = s.timed or {}
            local t = s.timed[e.id] or {}
            t.fails, t.title = (t.fails or 0) + 1, e.title
            s.timed[e.id] = t
            Q.note('timed quest failed', {quest = e.id, title = e.title, fails = t.fails})
        end
        if was then
            for i, o in ipairs(e.objs) do
                local w = was.objs and was.objs[i]
                if o.done and not (w and w.done) then Q:announce('objectiveDone', e.id, o.name)
                elseif (tonumber(o.have) or 0) > (tonumber(w and w.have) or 0) then Q:announce('progress', e.id) end   -- JOURNEY-08m
            end
            if e.complete and not was.complete then Q:announce('complete', e.id) end
        end
    end
    hisRaces = nil
    Q.learn(log)                                                                                    -- QUEST-30d
    Q:announce('logChanged')
end

-- QUEST-30d (12-13, From the Ashes' four Attack Plans unknown to the plan: "you know all the quests, you know their pre
-- requisites, why didn't we know this for all quests in the game?"; the quest data has no objectives for 322 of Forever's
-- own 823 quests): a quest of his log whose objectives the quest data lacks is learned for the account as the log shows
-- it, while some are left: its objectives and the game's own marker for it. The app plans it by them (an objective step
-- there, its turn-in after, what needs it after that). Looked at again at most once a minute a quest.
Q.LEARN_EVERY = 60
local learnedAt = {}
local function tenth(v) return v and math.floor(v * 10 + 0.5) / 10 end
function Q.learn(log)
    local acct = Q:saved()
    if not acct then return end
    local t = FS.game.now()
    for _, e in ipairs(log or {}) do
        local id = tonumber(e.id)
        if id and not e.complete and not e.failed and #(e.objs or {}) > 0
                and (not learnedAt[id] or t - learnedAt[id] >= Q.LEARN_EVERY) then
            learnedAt[id] = t
            local data = FS.ask('Quest data', 'objectives', id)
            if not (data and #data > 0) and FS.ask('Quest data', 'quest', id) then
                local objs, open = {}, false
                for _, o in ipairs(e.objs) do
                    objs[#objs + 1] = {n = o.name, k = o.kind, need = o.need}
                    if not o.done then open = true end
                end
                if open then
                    acct.learned = acct.learned or {}
                    local was = acct.learned[id] or {}
                    local p = FS.game.questPlace(id)
                    acct.learned[id] = {objs = objs, map = p and p.map or was.map, x = p and tenth(p.x) or was.x,
                                        y = p and tenth(p.y) or was.y, at = FS.game.time()}
                end
            end
        end
    end
end
Q:answer('learned', function(id) local a = Q:saved(); return a and a.learned and a.learned[tonumber(id) or -1] end)

local queued = false
local function readSoon()
    if queued then return end
    queued = true
    Q:task(function() queued = false; readLog() end, {label = 'quest log', combat = true})
end

function Q.entry(id)
    id = tonumber(id)
    for _, e in ipairs((mine() or {}).log or {}) do if e.id == id then return e end end
    return nil
end

-- QUEST-25: a timed quest's seconds left now: the game's timer at the log's last read, less the time since; nil when the
-- game gives it no timer (or it failed).
function Q.timeLeft(id)
    local e = Q.entry(id)
    if not (e and tonumber(e.timer)) or e.failed then return nil end
    local s = mine() or {}
    return math.max(0, e.timer - math.max(0, FS.game.time() - (tonumber(s.logAt) or FS.game.time())))
end
-- QUEST-25a: a failed timed quest he may take again: failed (counted), not given up, not finished. {id = {title, fails}}
-- of those out of his log (the ones to take again).
function Q.retry(id)
    local t = ((mine() or {}).timed or {})[tonumber(id) or -1]
    return t ~= nil and (t.fails or 0) > 0 and not t.gaveUp and not Q.isDone(id)
end
function Q.retries()
    local out = {}
    for id, t in pairs((mine() or {}).timed or {}) do
        if Q.retry(id) and not Q.entry(id) then out[id] = {title = t.title, fails = t.fails} end
    end
    return out
end
Q.GIVE_UP_AFTER = 2         -- QUEST-25a: fails before a row offers to give it up
function Q.giveUp(id)
    id = tonumber(id)
    local s = mine()
    local t = s and s.timed and s.timed[id]
    if not t then return end
    t.gaveUp = true
    Q.note('timed quest given up', {quest = id, title = t.title})
    FS.game.say('Given up: ' .. tostring(t.title) .. ' is never offered again.')
    Q:announce('gaveUp', id)
    Q.weigh()
end

------------------------------------------------------------------------------------------------- finished quests
local function doneRec(key)
    local all = Q:charsSaved()
    local c = key and all and all[key] or mine()
    return c and c.done
end
function Q.doneSet(key)
    if key and key ~= FS.game.me() then
        local s = {}
        for _, id in ipairs((doneRec(key) or {}).ids or {}) do s[id] = true end
        return s
    end
    if doneSet then return doneSet end
    doneSet = {}
    for _, id in ipairs((doneRec() or {}).ids or {}) do doneSet[id] = true end
    return doneSet
end
function Q.isDone(id) return Q.doneSet()[tonumber(id) or -1] == true end

local function readDone()
    local ids
    if FS.ask('Quest data', 'stamp') then ids = FS.ask('Quest data', 'allIds') end
    local list, via = FS.game.questsCompleted(ids)
    if not list then return end                                   -- nothing answered: what was kept stands
    table.sort(list)
    local s = mine()
    s.done = {at = FS.game.time(), n = #list, ids = list, via = via}
    doneSet, hisRaces = nil, nil
    Q:announce('doneChanged')
end

local function addDone(id)
    id = tonumber(id)
    local s = mine()
    if not (id and s) then return end
    s.done = s.done or {at = FS.game.time(), n = 0, ids = {}}
    if Q.doneSet()[id] then return end
    table.insert(s.done.ids, id)
    s.done.n = #s.done.ids
    doneSet[id] = true
    hisRaces = nil
end

------------------------------------------------------------------------------------------------- what is wanted
-- QUEST-06d: a chain's next step is a quest whose earlier step he turned in just now (any one of p1, all of pg with one
-- of them just now, or the step naming it next). QUEST-06m: turned in just now counts before the game's list caught up.
local function justTurnedIn(id)
    local at = turnedAt[tonumber(id) or -1]
    return at ~= nil and FS.game.now() - at <= Q.NEXT_WINDOW
end
function Q.followUp(id)
    id = tonumber(id)
    local q = id and FS.ask('Quest data', 'quest', id)
    if not q or Q.isDone(id) then return false end
    for _, p in ipairs(q.p1 or {}) do if justTurnedIn(p) then return true end end
    if q.pg and #q.pg > 0 then
        local all, recent = true, false
        for _, p in ipairs(q.pg) do
            if not (Q.isDone(p) or justTurnedIn(p)) then all = false end
            if justTurnedIn(p) then recent = true end
        end
        if all and recent then return true end
    end
    for prev in pairs(turnedAt) do
        local e = justTurnedIn(prev) and FS.ask('Quest data', 'quest', prev)
        if e and tonumber(e.nx) == id then return true end
    end
    return false
end

-- BAG-06: his "Start quest" press: {at, quest (its id, or true when only the item's tooltip said it begins one)}.
local started
-- QUEST-41a (12-07, Corwin Grimsby at Kharanos led to "Learn cooking from Gremlock Pilsnor": "you're still having me learn cooking. we already settled this, no forced professsions"):
-- a quest that teaches a secondary profession he does not have is never taken by itself, whoever wants it (a starting
-- zone's every quest, JOURNEY-17c; a chain's next step, QUEST-06d), and in his log a row offers to let it go. Its
-- profession's name, or nil.
function Q.teachesNotHis(id)
    local sid = FS.ask('Quest data', 'teachesSecondary', id)
    local p = Q.SKILLS[tonumber(sid) or -1]
    if not p then return nil end
    local rank = FS.ask('Characters', 'skill', p)
    if (tonumber(rank) or 0) > 0 then return nil end
    return p
end

-- A quest some module wants taken, by id.
function Q.wanted(id)
    id = tonumber(id)
    if not id then return false end
    if Q.teachesNotHis(id) then return false end                                                    -- QUEST-41a
    if FS.ask('Quest data', 'isPvp', id) then return false end                                         -- QUEST-42
    if Q.followUp(id) then return true, 'the next step of a chain' end
    if started and FS.game.now() - started.at <= Q.START_FOR and (started.quest == true or started.quest == id) then
        return true, 'your Start quest press'                                                                -- BAG-06
    end
    for _, name in ipairs(FS.answering('wantsQuest')) do
        if FS.ask(name, 'wantsQuest', id) then return true, name end
    end
    return false
end

-- A quest offered by its title only (the greeting's list): among the quests this NPC gives, never the whole book.
local function wantedByTitle(title, npcId)
    local n = npcId and FS.ask('Quest data', 'npc', npcId)
    for _, id in ipairs(n and n.starts or {}) do
        local q = FS.ask('Quest data', 'quest', id)
        if q and norm(q.n) == norm(title) and Q.wanted(id) then return true end
    end
    return false
end

-- His log's quests that are done, by id and by title (QUEST-21a: titles compared plainly).
-- QUEST-40j: a quest Level a friend's follower is still short on (Party's words), never handed in by itself.
local function heldForFriend(id) return id and FS.ask('Party', 'friendShort', id) or nil end
local friendSaid = {}
local function sayHeld(id, title, words)
    local t = FS.game.now()
    if friendSaid[id] and t - friendSaid[id] < 60 then return end
    friendSaid[id] = t
    FS.game.say(tostring(title or id) .. ' stays in your log: ' .. tostring(words) .. '.')
end
local function doneInLog()
    local byId, byTitle = {}, {}
    for _, e in ipairs((mine() or {}).log or {}) do
        local done = e.complete
        if not done and #(e.objs or {}) > 0 then
            done = true
            for _, o in ipairs(e.objs) do if not o.done then done = false end end
        end
        local hers = done and heldForFriend(e.id)
        if hers then sayHeld(e.id, e.title, hers); done = false end               -- QUEST-40j
        if done then byId[e.id] = true; byTitle[norm(e.title)] = true end
    end
    return byId, byTitle
end

-------------------------------------------------------------------------------------------------- the windows
-- QUEST-06o: every step of a conversation, the game's and ours, for Send debug.
function Q.talk(what, detail)
    local st = FS.game.talkState()
    st.what, st.detail = tostring(what), detail ~= nil and tostring(detail):sub(1, 90) or nil
    st.at = FS.game.time()
    Q:log('talk', st)
end

-- QUEST-06p: three seconds after one of our quest calls, still talking with no window showing: closed, and said.
local function checkStuck(seq)
    if seq ~= callSeq then return end
    local st = FS.game.talkState()
    if not (st.talking and st.talking ~= '' and not st.quest and not st.gossip) then return end
    Q.talk('stuck: talking with no window open', st.talking)
    FS.game.endTalk()
    Q.talk('closed by the addon: it was stuck')
    FS.game.say(tostring(st.npc or st.target or 'That NPC') .. ' was stuck (talking, but no window opened): closed, so '
        .. 'you can talk to them again.')
end

local function did(what, detail)
    Q.talk('ours: ' .. what, detail)
    doneHere = {npc = (FS.game.npc()), at = FS.game.now()}
    callSeq = callSeq + 1
    local seq = callSeq
    Q:after(Q.STUCK_AFTER, function() checkStuck(seq) end, 'stuck check')
end

function Q.allowed()
    if FS.game.shiftDown() then return false, 'Shift held' end            -- he talks for himself then
    if FS.game.gamepad() then return false, 'gamepad style' end           -- OTHER-14f
    if FS.game.inCombat() then return false, 'in combat' end
    return true
end

-- QUEST-06q: once we took or handed in a quest here and nothing more is wanted, the window closes, unless the To do has
-- something else at this NPC (a shop, lessons, a flight).
local function wantsMoreHere(npc)
    local rows = FS.ask('Director', 'list')
    for _, r in ipairs(rows or {}) do
        if r.place and r.place.npc == npc and r.owner ~= 'Leveling' and not r.wait then return true end
    end
    return false
end
local function closeIfDone(kind)
    local d = doneHere
    if not d or FS.game.now() - d.at > Q.DONE_FOR then return false end
    local npc = FS.game.npc()
    if npc ~= d.npc or (npc and wantsMoreHere(npc)) then return false end
    doneHere = nil
    FS.game.closeQuestWindows(kind)
    Q.talk('closed: nothing more wanted here', npc)
    return true
end

-- QUEST-34 (11-30: "standing right next to 2 quests why is it not having me pick them up": Iaadaria Bitterwind and
-- Dondallion Whisperwind, Forever's own, the quest data has neither, and the game tells an addon nothing of a "!" until he
-- talks): every quest an NPC offers him is remembered for the account, the NPC where he stood, its title and level, so
-- whenever one of his characters is near it again the To do picks it up (Leveling's offers).
function Q.learnOffers(list)
    local npc, kind, name = FS.game.npc()
    local here = FS.ask('Travel', 'here')
    if not npc or kind ~= 'Creature' or not (here and here.map and here.x) then return end
    local s = Q:saved()
    if not s then return end
    s.givers = s.givers or {}
    local g = s.givers[tostring(npc)] or {quests = {}}
    g.name, g.map, g.x, g.y = name or g.name, here.map, here.x, here.y
    for _, q in ipairs(list or {}) do
        local id = tonumber(q.id)
        if id then
            local e = g.quests[tostring(id)] or {}
            e.title, e.level, e.at = q.title or e.title, tonumber(q.level) or e.level, FS.game.time()
            g.quests[tostring(id)] = e
        end
    end
    s.givers[tostring(npc)] = g
end
Q:answer('givers', function() local s = Q:saved(); return s and s.givers or {} end)

function Q.gossip()
    local active, avail = FS.game.gossipQuests()
    local offers = {}
    for _, a in ipairs(avail) do offers[#offers + 1] = {id = a.questID, title = a.title, level = a.questLevel} end
    if #offers > 0 then Q.learnOffers(offers) end                                          -- QUEST-34
    local ok, why = Q.allowed()
    if not ok then Q.talk('left alone', why); return nil end
    if Q:setting('autoTurnIn') then
        local byId = doneInLog()
        for _, a in ipairs(active) do
            local id = tonumber(a.questID)
            local hers = id and heldForFriend(id)                                          -- QUEST-40j
            if hers then
                sayHeld(id, a.title, hers)
                Q.talk('left for the follower', tostring(a.title or id))
            elseif id and (a.isComplete or byId[id]) then
                FS.game.selectGossipQuest(true, id)
                did('turn in', a.title or id)
                return 'active'
            end
        end
    end
    if Q:setting('autoAccept') then
        for _, a in ipairs(avail) do
            if Q.wanted(a.questID) then
                FS.game.selectGossipQuest(false, a.questID)
                did('pick up', a.title or a.questID)
                return 'available'
            end
        end
    end
    if closeIfDone('gossip') then return 'closed' end
    return nil
end

function Q.greeting()
    local ok, why = Q.allowed()
    if not ok then Q.talk('left alone', why); return nil end
    local active, avail = FS.game.greetingQuests()
    if Q:setting('autoTurnIn') then
        local _, byTitle = doneInLog()
        for i, title in pairs(active) do
            if byTitle[norm(title)] then
                FS.game.selectGreetingQuest(true, i)
                did('turn in', title)
                return 'active'
            end
        end
    end
    if Q:setting('autoAccept') then
        local npc = FS.game.npc()
        for i, title in pairs(avail) do
            if wantedByTitle(title, npc) then
                FS.game.selectGreetingQuest(false, i)
                did('pick up', title)
                return 'available'
            end
        end
    end
    if closeIfDone('greeting') then return 'closed' end
    return nil
end

-- A quest offered: taken only when it is wanted (QUEST-06d).
function Q.detail()
    local ok, why = Q.allowed()
    if not ok then Q.talk('left alone', why); return nil end
    if not Q:setting('autoAccept') then return nil end
    local id = FS.game.offeredQuest()
    local want, who = Q.wanted(id)
    if want then
        FS.game.acceptQuest()
        did('accept', tostring(id) .. ' for ' .. tostring(who))
        return 'accepted'
    end
    if id then Q.talk('left: nobody wants it', id) end
    return nil
end

function Q.progress()
    local ok = Q.allowed()
    if not ok or not Q:setting('autoTurnIn') then return nil end
    local hers = heldForFriend(FS.game.offeredQuest())                                   -- QUEST-40j: Continue is his
    if hers then
        sayHeld(FS.game.offeredQuest(), nil, hers)
        Q.talk('left for the follower', tostring(FS.game.offeredQuest()))
        return nil
    end
    if FS.game.questCompletable() then
        FS.game.completeQuest()
        did('complete', FS.game.offeredQuest())
        return 'completed'
    end
    return nil
end

-- QUEST-08: the biggest upgrade (a module that answers rewardGain: Gear, from step 10), else the most money.
function Q.pick(choices)
    local best, bestGain
    for _, c in ipairs(choices) do
        if c.gain and c.gain > 0 and (not bestGain or c.gain > bestGain) then best, bestGain = c.index, c.gain end
    end
    if best then return best, 'upgrade' end
    local most, mostSell
    for _, c in ipairs(choices) do
        if not mostSell or (c.sell or 0) > mostSell then most, mostSell = c.index, c.sell or 0 end
    end
    return most or 1, 'money'
end
-- QUEST-08c (12-03: "for the entry level quests where you get the rewards like to choose between professions like mining,
-- herbalism, etc.... let me pick those"): a reward that is a profession's: a profession's tool (the Mining Pick, the
-- Skinning Knife...), a recipe (the client's class 9), trade goods (class 7), a profession's bag (a container of a kind,
-- class 1 past 0), or one whose name names a profession. Returns the profession named (or true), or nothing.
Q.PROF_TOOLS = {[2901] = 'Mining', [7005] = 'Skinning', [6256] = 'Fishing', [5956] = 'Blacksmithing', [6219] = 'Engineering',
    [10498] = 'Engineering', [6218] = 'Enchanting', [6339] = 'Enchanting', [11130] = 'Enchanting', [11145] = 'Enchanting',
    [16207] = 'Enchanting', [9149] = 'Alchemy', [13503] = 'Alchemy'}
function Q.profItem(c, inf)
    local id = c.link and FS.game.itemId(c.link)
    if id and Q.PROF_TOOLS[id] then return Q.PROF_TOOLS[id] end
    local name = tostring(inf and inf.name or c.name or ''):lower()
    for skill, prof in pairs(Q.SKILLS) do
        if skill ~= 40 and skill ~= 633 and name ~= '' and name:find(prof:lower(), 1, true) then return prof end
    end
    if inf and (inf.classId == 9 or inf.classId == 7 or (inf.classId == 1 and (inf.subclassId or 0) > 0)) then return true end
    return nil
end
-- Each choice weighed: its gain on his weights (rewardGain) and what it sells for. Whether any is gear, or not loaded yet,
-- and whether any is a profession's (QUEST-08c).
function Q.weighRewards(choices)
    local gear, prof = false, false
    for _, c in ipairs(choices) do
        local inf = c.link and FS.game.itemInfo(c.link)
        if not inf or ((inf.classId == 2 or inf.classId == 4) and (inf.equipLoc or '') ~= '') then gear = true end
        c.prof = Q.profItem(c, inf)                                                       -- QUEST-08c
        if c.prof then prof = true end
        for _, name in ipairs(FS.answering('rewardGain')) do
            local g = c.link and FS.ask(name, 'rewardGain', c.link)
            if type(g) == 'number' and (not c.gain or g > c.gain) then c.gain = g end
        end
        -- QUEST-08a (11-30, "go"): a reward the client has not loaded yet sells for what the item list says (each read as
        -- 0 took the first choice)
        if c.sell == nil and c.link then
            local it = FS.ask('Item data', 'item', FS.game.itemId(c.link))
            c.sell = it and tonumber(it.sellPrice) or 0
        end
    end
    return gear, prof
end
-- QUEST-08c: among a profession's rewards, ours to mark: the tool of a profession he has and holds none of, else one for
-- a profession he has (its skill read), else nothing (the upgrade or the money, QUEST-08).
function Q.profPick(choices)
    local function has(p) return type(p) == 'string' and FS.ask('Characters', 'skill', p) ~= nil end
    for _, c in ipairs(choices) do
        local id = c.link and FS.game.itemId(c.link)
        if id and Q.PROF_TOOLS[id] and has(c.prof) and (FS.ask('Characters', 'count', id) or 0) < 1 then
            return c.index, 'profession', 'your ' .. c.prof .. ' needs it and you hold none'
        end
    end
    for _, c in ipairs(choices) do
        if has(c.prof) then return c.index, 'profession', 'it is for your ' .. c.prof end
    end
    return nil
end

-- QUEST-08d (12-04, after QUEST-08b's and 08c's day of waiting for his click: "i've been watching the loot rewards and
-- you do pick the right choice so please make turning in quests fully automatic again"): every turn-in is taken by
-- itself, the choice too: the tool of a profession he has and holds none of (QUEST-08c's pick), else the biggest upgrade
-- on his weights, else the one that sells for most (QUEST-08). A chat line names what was taken and why when there was
-- a choice, so he can keep an eye on it.
local function money(c) return FS.ask('House prices', 'money', c) or tostring(c) end
function Q.complete()
    local ok = Q.allowed()
    if not ok or not Q:setting('autoTurnIn') then return nil end
    local choices = FS.game.questChoices()
    if #choices <= 1 then
        FS.game.takeReward(#choices)
        did('reward', tostring(FS.game.offeredQuest()) .. (#choices == 1 and ' (its one item)' or ''))
        return #choices
    end
    Q.weighRewards(choices)
    local pick, how, profWhy = Q.profPick(choices)
    if not pick then pick, how = Q.pick(choices) end
    local c = choices[pick] or {}
    FS.game.takeReward(pick)
    did('reward', tostring(FS.game.offeredQuest()) .. ': choice ' .. pick .. ' (' .. how .. ')')
    local why = (how == 'profession' and profWhy) or (how == 'upgrade' and 'the biggest upgrade on your weights')
        or ('no upgrade among them; it sells for the most' .. ((c.sell or 0) > 0 and (' (' .. money(c.sell) .. ')') or ''))
    FS.game.say(string.format('Took %s: %s.', tostring(c.link or ('choice ' .. pick)), why))
    return pick, how
end

----------------------------------------------------------------------------------------------------- carried over
-- ArthasForever2's marks (docs/history/REBUILD-DATA.md), taken into this module's own once: the NPCs marked not here (the account's,
-- QUEST-22) and the quests a giver did not offer (each character's, QUEST-21). A store record is {at, src, v = {...}}.
local function carryMarks(m)
    local s = m:saved()
    local c = s.carried
    if type(c) ~= 'table' or s.carriedMarks then return end
    s.carriedMarks = true
    s.notHere = s.notHere or {}
    for k, r in pairs(type(c.notHere) == 'table' and c.notHere or {}) do
        local v = type(r) == 'table' and (type(r.v) == 'table' and r.v or r) or nil
        local npc = tonumber(k)
        if npc and v and tonumber(v.at) and not s.notHere[npc] then
            s.notHere[npc] = {at = tonumber(v.at), by = v.by, n = tonumber(v.n) or 1, keep = tonumber(v.keep), auto = v.auto or nil,
                              carried = true}
        end
    end
    local chars = m:charsSaved()
    for key, r in pairs(type(c.notOffered) == 'table' and c.notOffered or {}) do
        local v = type(r) == 'table' and (type(r.v) == 'table' and r.v or r) or nil
        if chars and type(v) == 'table' then
            chars[key] = chars[key] or {}
            local t = chars[key].notOffered or {}
            for qid, e in pairs(v) do
                qid = tonumber(qid)
                if qid and type(e) == 'table' and not t[qid] then t[qid] = {at = e.at, lvl = tonumber(e.lvl), npc = tonumber(e.npc)} end
            end
            chars[key].notOffered = t
        end
    end
end

Q.def.init = function(m)
    local b = m:imported()
    if b then
        local chars = m:charsSaved()
        for key, rec in pairs(b.questsDone or {}) do
            if chars and type(rec) == 'table' and type(rec.ids) == 'table' then
                chars[key] = chars[key] or {}
                if not chars[key].done then
                    local ids = {}
                    for _, id in pairs(rec.ids) do if tonumber(id) then ids[#ids + 1] = tonumber(id) end end
                    table.sort(ids)
                    chars[key].done = {at = rec.at, n = #ids, ids = ids, via = rec.via, carried = true}
                end
            end
        end
        m:saved().carried = {notHere = b.notHere, notOffered = b.notOffered, questLater = b.questLater, npcSeen = b.npcSeen}
        doneSet, hisRaces = nil, nil
    end
    carryMarks(m)
end

local function charRec(key)
    if not key or key == FS.game.me() then return mine() end
    local all = Q:charsSaved()
    return all and all[key]
end
local function money(c) return FS.ask('House prices', 'money', c) or tostring(c) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function held(item, where, key)
    return FS.ask('Characters', 'count', FS.game.itemId(item) or item, where, key) or 0
end
local function npcName(npc)
    local n = FS.ask('Quest data', 'npc', npc) or FS.ask('World', 'npc', npc)
    return n and n.name or ('NPC ' .. tostring(npc))
end

-- QUEST-23: what he met that the quest data did not say (a mark, a refusal), kept for Send debug and the quest notes.
function Q.note(kind, fields)
    local here = FS.ask('Travel', 'here') or {}
    local c = FS.ask('Characters', 'me') or {}
    local e = {kind = kind, at = FS.game.time(), char = FS.game.me(), level = c.level, map = here.map, x = here.x, y = here.y,
               zone = here.zone}
    for k, v in pairs(fields or {}) do e[k] = v end
    Q:log('notes', e)
    return e
end

------------------------------------------------------------------------------------------------- not here (QUEST-22)
-- QUEST-22, 22c (11-27: "i keep telling you they aren't here and you keep sending me"): an NPC marked not here, for every
-- character of the account: {at, by, n (missed within the week), keep (seconds), auto (QUEST-22a's)}. A mark lasts its
-- keep, a day; one missed a second time within the week is out until he sees it again (its nameplate near him).
local function marks()
    local s = Q:saved()
    s.notHere = s.notHere or {}
    return s.notHere
end
function Q.markLive(r, t)
    if type(r) ~= 'table' then return false end
    if (tonumber(r.n) or 1) >= 2 then return true end
    local keep = math.min(tonumber(r.keep) or Q.NOT_HERE_KEEP, Q.NOT_HERE_KEEP)       -- QUEST-22g: the day's marks too
    return ((t or FS.game.time()) - (tonumber(r.at) or 0)) <= keep
end
function Q.isNotHere(npc) return Q.markLive(marks()[tonumber(npc) or -1]) end
local function missedBefore(npc, t)
    local old = marks()[npc]
    if type(old) ~= 'table' or t - (tonumber(old.at) or 0) > Q.WEEK then return 0 end
    return tonumber(old.n) or 1
end

-- QUEST-22 (his click) and QUEST-22a (the absent check): the NPC is left out for every character on the account, said in
-- chat and noted; QUEST-22c: missed a second time within the week, until he sees it again.
function Q.markNotHere(npc, info)
    npc = tonumber(npc)
    if not npc then return false end
    info = info or {}
    local t = FS.game.time()
    local n = missedBefore(npc, t) + 1
    marks()[npc] = {at = t, by = FS.game.me(), n = n, keep = Q.NOT_HERE_KEEP, auto = info.auto or nil}
    Q.note('notHere', {npc = npc, quest = info.quest, title = info.title, auto = info.auto, n = n})
    local name = info.name or npcName(npc)
    local how = n >= 2 and 'until you see them again (missed twice)' or 'for an hour'
    if info.auto then
        FS.game.say(tostring(name) .. ' is not here: left out ' .. how .. '. Right-click their row if they come back.')
    else
        FS.game.say('Not here: ' .. tostring(name) .. ' is left out ' .. how .. ', and noted for the quest data. '
            .. 'Right-click the row if they come back.')
    end
    Q:announce('marks')
    return true, n
end
-- QUEST-22c: the mark comes off: his "They're back", or its nameplate seen near him (said once).
function Q.markBack(npc, seen, name)
    npc = tonumber(npc)
    if not (npc and marks()[npc]) then return false end
    marks()[npc] = nil
    Q.note('back', {npc = npc, seen = seen or nil})
    name = name or npcName(npc)
    if seen then FS.game.say(tostring(name) .. ' is here after all: their quests are on the list again.')
    else FS.game.say(tostring(name) .. ': marked here again; their quests are on the list.') end
    Q:announce('marks')
    return true
end

-- QUEST-21 (his menu's "Here, but no such quest", QUEST-22b): a quest its giver does not offer him is left out for this
-- character until his next level, and noted. ArthasForever2's own marks are carried.
-- QUEST-21g (12-13, Nek'rosh's Gambit marked not offered at Captain Stoutfist: the quest data asks War Banners and From
-- the Ashes first, From the Ashes still in his log): whether the earlier quests a quest needs are done (the quest data's
-- pg, every one; p1, any one); true when it needs none. Read once a quest (the data never changes).
local needsOf = {}
local function needOf(id)
    local need = needsOf[id]
    if need == nil then
        local d = FS.ask('Quest data', 'quest', id)
        local p1, pg = d and d.p1 or {}, d and d.pg or {}
        need = (#p1 > 0 or #pg > 0) and {p1 = p1, pg = pg} or false
        needsOf[id] = need
    end
    return need
end
function Q.prereqsDone(id, key)
    id = tonumber(id)
    local need = id and needOf(id)
    if not need then return true end
    local done = Q.doneSet(key)
    for _, p in ipairs(need.pg) do if not done[tonumber(p) or -1] then return false end end
    if #need.p1 == 0 then return true end
    for _, p in ipairs(need.p1) do if done[tonumber(p) or -1] then return true end end
    return false
end
-- QUEST-21g: a mark made while an earlier quest it needs was not done lapses once they are done: the game had not
-- offered it for that alone (a mark from before 12-13 goes when he turns in a quest it needs, below)
function Q.isNotOffered(id, key)
    local c = charRec(key)
    local e = c and c.notOffered and c.notOffered[tonumber(id) or -1]
    if not e then return false end
    if e.pre == false and Q.prereqsDone(id, key) then return false end
    local who = (key and FS.ask('Characters', 'char', key)) or FS.ask('Characters', 'me') or {}
    return not (who.level and e.lvl and who.level > e.lvl)                      -- a level later, asked again
end
function Q.markNotOffered(id, npc, by, offered)
    id = tonumber(id)
    local s = mine()
    if not (id and s) then return false end
    s.notOffered = s.notOffered or {}
    local c = FS.ask('Characters', 'me') or {}
    s.notOffered[id] = {at = FS.game.time(), lvl = c.level, npc = tonumber(npc), offered = offered,
                        pre = Q.prereqsDone(id)}                                                        -- QUEST-21g
    Q.note('notOffered', {quest = id, npc = tonumber(npc), by = by or 'click', offered = offered})
    Q:announce('marks')
    return true
end

-- QUEST-07e's check of a quest offered to him now, as the quest data keeps it (his level, race, class, earlier steps...).
-- JOURNEY-17d (the planner's; 12-01 in the addon too: "you didn't open this quest in my bags": the Glowing Shadowhide
-- Pendant's Theocritus' Retrieval, its race list the old Alliance races' and one more, Farstride Skyborne (race 95) with 66
-- quests of that very list finished or held): a race list the quest data says is not his, on a quest he finished or
-- holds, is his after all. {[race list] = true}.
function Q.hisRaces()
    if hisRaces then return hisRaces end
    local race = (FS.ask('Characters', 'me') or {}).raceId
    local set = {}
    if race then
        local function look(id)
            local q = FS.ask('Quest data', 'quest', id)
            if q and (tonumber(q.ra) or 0) ~= 0 and FS.ask('Quest data', 'fits', id, race, nil) == false then set[q.ra] = true end
        end
        for id in pairs(Q.doneSet()) do look(id) end
        for _, e in ipairs((mine() or {}).log or {}) do if tonumber(e.id) then look(tonumber(e.id)) end end
    end
    hisRaces = set
    return set
end
-- OTHER-11ai (12-08, Party in Stonetalon: a journey's walk asked it for each pickup, ~1.7 KB each): made once a frame,
-- again after anything is said, his finished quests or his log read anew; its askers only read it
local whoMade
local function hisSkill(id) local p = Q.SKILLS[id]; return p and (FS.ask('Characters', 'skill', p) or 0) or nil end
function Q.whoNow()
    local t, serial, done, log = FS.game.now(), FS.bus and FS.bus.serial, Q.doneSet(), (mine() or {}).log
    local w = whoMade
    if w and w.t == t and w.serial == serial and w.done == done and w.log == log then return w.who end
    local c = FS.ask('Characters', 'me') or {}
    local inLog = {}
    for _, e in ipairs(log or {}) do if tonumber(e.id) then inLog[tonumber(e.id)] = true end end
    local who = {level = c.level or 1, raceId = c.raceId, classId = c.classId, done = done, inLog = inLog,
                 ras = Q.hisRaces(),                                                             -- JOURNEY-17d
                 skill = hisSkill,
                 rep = Q.standing}                                                              -- QUEST-07e2
    whoMade = {t = t, serial = serial, done = done, log = log, who = who}
    return who
end

-- What the marks and his log say of a step that sends him to an NPC (QUEST-22c: every pickup honours the marks;
-- QUEST-21; QUEST-15c; JOURNEY-16): 'pass' (left out while it stands), the words it waits on (greyed in place, rows
-- never vanish on his click), or nothing.
Q.NOT_HERE = 'Not here: marked (right-click if they come back)'
Q.NOT_HERE_TURN = 'Not here now: marked so (right-click if they come back)'
-- QUEST-30 (11-29: "had me pick up qeusts and immeditely thought i could turn them in but i did not even complete the
-- quest"): a turn-in waits, greyed, while its quest is in his log unfinished (not complete, not every objective done),
-- naming what is left; the plan goes on past it. The plan cannot place what the quest data does not carry (Forever's own
-- quests: From the Ashes has no objectives in it; The Third Fleet's honeymead drops nowhere), so it put the turn-in
-- right after the pickup.
Q.LEFT_SHOWN = 2
function Q.objectivesLeft(quest)
    local e = Q.entry(quest)
    if not e or e.complete then return nil end
    local left, open = {}, false
    for _, o in ipairs(e.objs or {}) do
        if not o.done then
            open = true
            if o.kind ~= 'log' then
                left[#left + 1] = string.format('%s %d/%d', tostring(o.name), tonumber(o.have) or 0, tonumber(o.need) or 1)
            end
        end
    end
    if #(e.objs or {}) > 0 and not open then return nil end              -- every objective done: it can go in
    local words = 'Its objectives first'
    if #left > 0 then
        local shown = {}
        for i = 1, math.min(#left, Q.LEFT_SHOWN) do shown[i] = left[i] end
        words = words .. ': ' .. table.concat(shown, ', ') .. (#left > Q.LEFT_SHOWN and (' and ' .. (#left - Q.LEFT_SHOWN) .. ' more') or '')
    end
    return words .. ' (QUEST-30)'
end
-- QUEST-21d (12-01, his "Pick up [30] Gyrodrillmatic Excavationators" at 18: the game offers it from 20): a pickup
-- whose required level (the quest data's) is over his is left out until he reaches it, its later steps with it.
function Q.underLevel(quest)
    local q = FS.ask('Quest data', 'quest', quest)
    local r = q and tonumber(q.r)
    if not r then return false end
    local lvl = tonumber(FS.game.level()) or tonumber((FS.ask('Characters', 'me') or {}).level)
    return lvl ~= nil and lvl > 0 and r > lvl
end
-- QUEST-22h (12-03, Duskwood: "ira's dagger person was not here but the option when i right click in party mode is
-- 'not here' is gone"): a quest a mob's drop starts (QUEST-36: Ira's Dagger, from the Lost Stalker) has that mob for its
-- giver: its pickup row's right-click says "Not here" (QUEST-22's mark, an hour, QUEST-22g), and the mark holds the
-- pickup as a giver's does. Only an item one kind of mob drops; the mob's nameplate clears it (QUEST-22c). No offer on
-- the Quick button by itself (QUEST-22a): the loot step goes from spawn to spawn (QUEST-36).
local lootMobMemo = {}
function Q.lootMob(quest)
    quest = tonumber(quest)
    if not quest then return nil end
    local v = lootMobMemo[quest]
    if v == nil then
        v = false
        local q = FS.ask('Quest data', 'quest', quest)
        local it = type(q) == 'table' and (type(q.si) == 'table' and q.si[1] or q.src) or nil
        local d = tonumber(it) and FS.ask('Quest data', 'item', tonumber(it))
        local nd = type(d) == 'table' and d.nd
        if type(nd) == 'table' and #nd == 1 and tonumber(nd[1]) then
            local mb = FS.ask('Quest data', 'mob', tonumber(nd[1]))
            v = {id = tonumber(nd[1]), name = type(mb) == 'table' and mb.n or nil}
        end
        lootMobMemo[quest] = v
    end
    return v or nil
end
-- OTHER-11ac (12-05, Hall of Thanes: Party's turn-ins along the way ask this of every step of the journey): the quest
-- data's word on a quest read once (it never changes while the game runs)
local goneOf, favorOf = {}, {}
local function dataSays(memo, what, q)
    local v = memo[q]
    if v == nil then v = FS.ask('Quest data', what, q) and true or false; memo[q] = v end
    return v
end
function Q.stepHold(kind, quest, npc)
    quest, npc = tonumber(quest), tonumber(npc)
    if kind == 'pick' and quest and not npc then                                          -- QUEST-22h
        local lm = Q.lootMob(quest)
        if lm and Q.isNotHere(lm.id) then return Q.NOT_HERE end
    end
    if quest and not Q.entry(quest) and dataSays(goneOf, 'gone', quest) then return 'pass' end            -- DATA-24
    if quest and not Q.entry(quest) and dataSays(favorOf, 'favorQuest', quest) then return 'pass' end      -- JOURNEY-17f
    if kind == 'pick' then
        if quest and Q.isNotOffered(quest) then return 'pass' end
        -- QUEST-07e1: a plan's pickup closed to him for good since it was planned (its breadcrumb's quest taken)
        if quest and not Q.entry(quest) and FS.ask('Quest data', 'closedTo', quest, Q.whoNow()) then return 'pass' end
        if quest and Q.underLevel(quest) then return 'pass' end
        if npc and Q.isNotHere(npc) then return Q.NOT_HERE end
        return (Q.logFull())
    elseif kind == 'turn' then
        if npc and Q.isNotHere(npc) then return Q.NOT_HERE_TURN end
        local left = quest and Q.objectivesLeft(quest)
        if left then return left end
        local hers = heldForFriend(quest)                                                 -- QUEST-40j
        if hers then return hers end
    elseif kind == 'learn' then
        if npc and Q.isNotHere(npc) then return 'pass' end                      -- JOURNEY-16: crossed off while marked
    end
    return nil
end

-- QUEST-22a (11-24, his partner sent to Alonso twice in gamepad style, no right-click to make): standing within 15 yd of the
-- giver's spot of the quest row the way leads to, with nameplates showing other NPCs but never that one's for 10 s, it
-- is marked not here as his click would; never in a fight or on a flight. QUEST-22c: a marked NPC's nameplate clears it.
local plates = {}            -- nameplate unit -> the NPC id it shows (false: no NPC)
local absent                 -- the watch: {npc, since, sawAny, quest, title, name}
-- The quest a row sends him to (its owner answers `questOf (key)`: {quest, kind, npc, title, who}), for a pickup or a
-- turn-in with its NPC known.
function Q.questOfRow(row)
    if type(row) ~= 'table' or not row.owner then return nil end
    local q = FS.ask(row.owner, 'questOf', row.key)
    if type(q) ~= 'table' or not (q.kind == 'pick' or q.kind == 'turn') then return nil end
    if q.kind == 'pick' and not tonumber(q.npc) then                                      -- QUEST-22h: a mob's drop
        local lm = Q.lootMob(q.quest)
        if lm then q.npc, q.who, q.loot = lm.id, q.who or lm.name, true end
    end
    if not tonumber(q.npc) then return nil end
    return q
end
-- QUEST-22e (12-02, Watcher Dodds killed by the other side, "he'll be back soon": "no, just give me the option of saying
-- not here instead of the automatic one"): nothing is marked on its own; the Quick button offers "Not here: <name>", and
-- his press marks it as his right-click would. The offer goes when the NPC shows, he walks off, a fight starts or the way
-- leads elsewhere.
local asked                  -- the offer on the Quick button: {npc, quest, title, name}
local function dropAsk()
    if asked then asked = nil; Q:drop('notHere') end
end
function Q.absentCheck()
    if FS.game.inCombat() or FS.game.onTaxi() then absent = nil; dropAsk(); return end
    local lead = FS.ask('Director', 'leading')
    local q = lead and lead.place and not lead.wait and Q.questOfRow(lead)
    if q and q.loot then q = nil end                                     -- QUEST-22h: his right-click only
    local npc = q and tonumber(q.npc)
    local d = npc and FS.ask('Travel', 'yards', lead.place)
    if not (d and d <= Q.ABSENT_NEAR) or Q.isNotHere(npc) then absent = nil; dropAsk(); return end
    local any = false
    for _, id in pairs(plates) do
        any = true
        if id == npc then absent = nil; dropAsk(); return end                      -- there after all
    end
    if not (absent and absent.npc == npc) then
        dropAsk()
        absent = {npc = npc, since = FS.game.now(), sawAny = any, quest = tonumber(q.quest), title = q.title,
                  name = lead.place.name or q.who}
        Q:after(Q.ABSENT_FOR + 0.1, Q.absentCheck, 'not here watch')
        return
    end
    absent.sawAny = absent.sawAny or any
    if absent.sawAny and FS.game.now() - absent.since >= Q.ABSENT_FOR and not (asked and asked.npc == npc) then
        asked = {npc = absent.npc, quest = absent.quest, title = absent.title, name = absent.name}
        Q:need('notHere', {words = 'Not here: ' .. tostring(asked.name), quick = true, quickFirst = true, urgency = 'now',
                           why = tostring(asked.name) .. " is not showing at their spot. Press if they are gone: their "
                               .. "quests are left out for an hour (QUEST-22g). Nothing is marked until you press (QUEST-22e)"})
    end
end
function Q.pressNotHere()
    local a = asked
    if not a then return end
    dropAsk()
    absent = nil
    Q.markNotHere(a.npc, {quest = a.quest, title = a.title, name = a.name})
end
-- QUEST-07o: where one of the Darkmoon Faire's people was last seen (a nameplate), account-wide: the Faire is where it is
-- for all his characters. {npc, at, map, x, y}: his own spot then. Q.FAIRE_FRESH: a sighting counts for an hour (QUEST-07d).
Q.FAIRE_FRESH = 3600
function Q.faireSeen()
    local f = Q:saved().faire
    if type(f) ~= 'table' or not f.at or FS.game.time() - f.at > Q.FAIRE_FRESH then return nil end
    return f
end
Q:answer('faireSeen', function() return Q.faireSeen() end)
local function plateAdded(unit)
    local npc = FS.game.unitNpc(unit)
    plates[unit] = npc or false
    if npc and FS.ask('Quest data', 'faireNpc', npc) then                                  -- QUEST-07o
        local here = FS.ask('Travel', 'here')
        if here and here.map then
            local fresh = not Q.faireSeen()
            Q:saved().faire = {npc = npc, at = FS.game.time(), map = here.map, x = here.x, y = here.y}
            if fresh then Q:announce('faireSeen', npc) end                                  -- its turn-ins lead now
        end
    end
    if npc and Q.isNotHere(npc) then Q.markBack(npc, true, FS.game.plateName(unit))   -- QUEST-22c: he sees it
    elseif npc and marks()[npc] then marks()[npc] = nil end                       -- an old mark, gone quietly
    Q.absentCheck()
end

-- QUEST-22b, 22d: the menu his right-click opens on a quest's pickup or turn-in row (the Companion draws it): the quest
-- and its NPC on the title's two lines, then "Not here" (or "They're back") and, on a pickup, "Here, but no such quest".
function Q.rowMenu(row)
    local q = Q.questOfRow(row)
    if not q then return nil end
    local npc = tonumber(q.npc)
    local items = {Q.isNotHere(npc) and {words = "They're back", id = 'back'} or {words = 'Not here', id = 'notHere'}}
    if q.kind == 'pick' and tonumber(q.quest) and not q.loot then                           -- QUEST-22h: none for a drop
        items[#items + 1] = {words = 'Here, but no such quest', id = 'notOffered'}
    end
    return {title = {tostring(q.title or ('Quest ' .. tostring(q.quest))), tostring(q.who or npcName(npc))}, items = items}
end
function Q.menuPick(row, choice)
    local q = Q.questOfRow(row)
    if not q then return false end
    local npc = tonumber(q.npc)
    if choice == 'notHere' then
        return (Q.markNotHere(npc, {quest = tonumber(q.quest), title = q.title, name = q.who}))
    elseif choice == 'back' then
        return Q.markBack(npc, false, q.who)
    elseif choice == 'notOffered' and q.kind == 'pick' and Q.markNotOffered(q.quest, npc) then
        FS.game.say('Not offered: ' .. tostring(q.title) .. ' is left out for you until your next level, and noted for '
            .. 'the quest data.')
        return true
    end
    return false
end

------------------------------------------------------------------------------------------- the log's room (QUEST-15)
local refused = {}           -- QUEST-15b: quests the client would not let go, this session
local dropRows = {}          -- the abandon rows raised
local weighed = {}           -- QUEST-15d: {at, err, drops, waiting}, for Send debug
function Q.logMax() local s = mine(); return s and s.logMax end
-- QUEST-15c (11-24: "my quest log is full and addon is unaware of it"): his log at the client's limit: the pickups wait,
-- the quests to let go lead.
function Q.logFull()
    local n, max = #((mine() or {}).log or {}), Q.logMax()
    if max and max > 0 and n >= max then
        return string.format('Your quest log is full (%d/%d): let one go first', n, max), n, max
    end
    return nil
end
local function objectivesDone(e)
    if #(e.objs or {}) == 0 then return false end
    for _, o in ipairs(e.objs) do if not o.done then return false end end
    return true
end
local function raisesSkill(e)
    for _, o in ipairs(e.objs or {}) do
        if tostring(o.name or ''):match('^[Rr]aise your .- skill to %d+') then return true end
    end
    return false
end

-- The journey's steps in order, each with its visit (Leveling's journey, the app's).
local function journeySteps()
    local out = {}
    local j = FS.ask('Leveling', 'journey')
    for v, visit in ipairs(type(j) == 'table' and j.visits or {}) do
        for _, s in ipairs(visit.steps or {}) do out[#out + 1] = {s = s, visit = v} end
    end
    return out
end
-- QUEST-15h: a quest's dungeon by the journal's name (Dungeons), else the quest data's; the dungeons a plan goes to:
-- his own plan's quests' and the party's (the one waiting for both, the plan for two's quests')
function Q.dungeonName(id)
    return FS.ask('Dungeons', 'ofQuest', id) or (FS.ask('Quest data', 'dungeonOf', id))
end
function Q.dungeonsTaken(journeyQ)
    local set = {}
    for id in pairs(journeyQ or {}) do local n = Q.dungeonName(id); if n then set[n] = true end end
    for n in pairs(FS.ask('Party', 'dungeonsTaken') or {}) do set[n] = true end
    local h = FS.ask('Director', 'pin')                                   -- QUEST-15l: the one he picked alone (JOURNEY-08h)
    if type(h) == 'table' and h.kind == 'dungeon' and (h.dungeon or h.words) then set[tostring(h.dungeon or h.words)] = true end
    return set
end
-- QUEST-15l: a dungeon quest he took less than Q.JUST_TOOK seconds ago (Pace's record of when it came into his log)
Q.JUST_TOOK = 3600
function Q.justTook(id)
    local d = FS.ask('Pace', 'record')
    local r = type(d) == 'table' and type(d.quests) == 'table' and d.quests[tonumber(id)]
    local at = type(r) == 'table' and not r.ab and not r.ti and tonumber(r.accT)
    return at ~= nil and FS.game.time() - at < Q.JUST_TOOK
end
function Q.journeyQuests()
    local set = {}
    for _, e in ipairs(journeySteps()) do local id = tonumber(e.s.q); if id then set[id] = true end end
    return set
end

-- BAG-35: a quest that asks for a library book is the Library's (books are never in question).
local function bookQuest(q)
    for _, it in ipairs(type(q) == 'table' and q.i or {}) do
        if FS.ask('Library', 'isBook', it) then return true end
    end
    return false
end

-- QUEST-15a: what spares a quest in his log: ready to turn in or every objective done, a profession quest (it asks a
-- skill, or an objective raises one: "Camping 101: First Aid", 11-24), a class quest, a dungeon quest, a story step, the
-- journey's own, or one some module wants (a dungeon's Go, a partner's). Nothing: it may go.
-- dungeonOk (QUEST-15h): a dungeon quest is weighed as any other; storyOk (QUEST-15j): a story step too.
function Q.spared(e, q, journeyQ, dungeonOk, storyOk)
    if not q then return 'not in the quest data' end
    if e.complete or objectivesDone(e) then return 'ready to turn in' end
    if q.sk or raisesSkill(e) then return 'a profession quest' end
    if (q.c or 0) ~= 0 then return 'a class quest' end
    if not dungeonOk and FS.ask('Quest data', 'dungeonOf', e.id) then return 'a dungeon quest' end
    local st = not storyOk and FS.ask('Quest data', 'storiesOf', e.id)
    if type(st) == 'table' and #st > 0 then return 'a story step' end
    if journeyQ and journeyQ[e.id] then return 'on your journey' end
    if bookQuest(q) then return "a library book's quest" end
    for _, name in ipairs(FS.answering('wantsQuest')) do
        if FS.ask(name, 'wantsQuest', e.id) then return 'wanted by ' .. name end
    end
    return nil
end
-- The share of a quest still to do, by its counts (ArthasForever2's R.left): a quest in his log is priced on what is left.
local function leftOf(e)
    local have, need = 0, 0
    for _, o in ipairs(e.objs or {}) do
        local n = tonumber(o.need) or 1
        need = need + n
        have = have + math.min(n, o.done and n or tonumber(o.have) or 0)
    end
    if need == 0 then return 1 end
    return math.max(0.1, (need - have) / need)
end
-- The journey's pickups still to make in the visit of its next one (not in his log, not done, no mark on them), with
-- each quest's experience.
function Q.picksAhead()
    local out, visit = {}, nil
    for _, e in ipairs(journeySteps()) do
        local s, id = e.s, tonumber(e.s.q)
        if s.kind == 'pick' and id and not Q.isDone(id) and not Q.entry(id) and not Q.isNotOffered(id)
                and not Q.isNotHere(s.npc) then
            visit = visit or e.visit
            if e.visit ~= visit then break end
            local q = FS.ask('Quest data', 'quest', id)
            out[#out + 1] = {id = id, title = s.title or (q and q.n), xp = tonumber(q and q.x) or 0}
        end
    end
    return out
end

-- QUEST-15i (12-11, Brightwell in Duskwood at 21/40: "you having a quest i just got and picked up, relevant, in the zone
-- i'm in and you want me to abandom it to make room?"; Silvia's Sword let go for Worgen in the Woods, the 25 pickups of
-- the Darkshire visit counted as held all at once): the room the journey needs is its steps walked in order through the
-- visit of its next pickup, his log as it stands, each pickup taking a slot and each turn-in giving one back. The most
-- it holds at once, and that visit's pickups with their experience.
function Q.roomAhead()
    local held, n = {}, 0
    for _, e in ipairs((mine() or {}).log or {}) do held[e.id] = true; n = n + 1 end
    local peak, visit, picks = n, nil, {}
    for _, e in ipairs(journeySteps()) do
        if visit and e.visit ~= visit then break end
        local s, id = e.s, tonumber(e.s.q)
        if s.kind == 'pick' and id and not held[id] and not Q.isDone(id) and not Q.isNotOffered(id)
                and not Q.isNotHere(s.npc) then
            visit = visit or e.visit
            held[id], n = true, n + 1
            if n > peak then peak = n end
            local q = FS.ask('Quest data', 'quest', id)
            picks[#picks + 1] = {id = id, title = s.title or (q and q.n), xp = tonumber(q and q.x) or 0}
        elseif s.kind == 'turn' and id and held[id] then
            held[id], n = nil, n - 1
        end
    end
    return peak, picks
end

-- QUEST-15a: the quests to let go: one he is more than 5 levels above, and, when his log cannot hold the journey's next
-- pickups, ones the journey does not take, the least experience left first, while the pickup needing the room pays more
-- (no swapping a quest for one barely better). Each {id, title, why}.
function Q.drops()
    local c = FS.ask('Characters', 'me') or {}
    local level = tonumber(c.level)
    local log = (mine() or {}).log or {}
    local journeyQ = Q.journeyQuests()
    local out, list = {}, {}
    -- QUEST-15h (12-03, "4. yes" to "Should the drop suggestion be allowed to offer dungeon quests for dungeons the plan
    -- isn't taking you to?"): in a party, a dungeon quest of a dungeon neither plan goes to may be QUEST-15g's
    local party = FS.ask('Director', 'mode') == 'Party'
    local dungeonList, taken = {}, nil
    for _, e in ipairs(log) do
        local q = FS.ask('Quest data', 'quest', e.id)
        local notHis = not e.failed and Q.teachesNotHis(e.id)                                       -- QUEST-41a
        if party and not e.failed and Q.spared(e, q, journeyQ) == 'a dungeon quest' and not Q.spared(e, q, journeyQ, true) then
            taken = taken or Q.dungeonsTaken(journeyQ)
            local name = Q.dungeonName(e.id)
            if name and not taken[name] and not Q.justTook(e.id) then                                   -- QUEST-15l
                dungeonList[#dungeonList + 1] = {id = e.id, title = e.title, dungeon = name,
                                                 xp = math.floor((tonumber(q.x) or 0) * leftOf(e) + 0.5)}
            end
        end
        if e.failed then                                                -- QUEST-25a: its time ran out, whatever spares it
            local t = ((mine() or {}).timed or {})[e.id] or {}
            out[#out + 1] = {id = e.id, title = e.title, failed = true,
                             why = (t.fails or 1) >= Q.GIVE_UP_AFTER
                                 and string.format('its time ran out (%d times): take it again or give it up', t.fails)
                                 or 'its time ran out: take it again from its giver'}
        elseif notHis then
            out[#out + 1] = {id = e.id, title = e.title, short = 'it teaches ' .. notHis,
                             why = 'it teaches ' .. notHis .. ', a profession you have not taken (QUEST-41a)'}
        elseif FS.ask('Quest data', 'isPvp', e.id) then                                              -- QUEST-42
            out[#out + 1] = {id = e.id, title = e.title, short = 'a PvP quest',
                             why = "a PvP quest: a battleground's, never yours to do (QUEST-42)"}
        elseif not Q.spared(e, q, journeyQ) then
            local lvl = tonumber(e.level) or tonumber(q.l)
            if level and lvl and level - lvl > Q.BELOW_MAX then
                out[#out + 1] = {id = e.id, title = e.title, why = 'you are ' .. (level - lvl) .. ' levels above it'}
            else
                list[#list + 1] = {id = e.id, title = e.title, xp = math.floor((tonumber(q.x) or 0) * leftOf(e) + 0.5)}
            end
        else
            -- QUEST-15j (12-11: "i have so many quests in my logs that are so low level and are worthless, why not get rid
            -- of those?"): a dungeon quest or a story step he is more than 5 levels above goes as any other (QUEST-15a's
            -- line), unless something else spares it, its dungeon is one a plan or his trip goes to (JOURNEY-08, 08h), or
            -- it opens a next step at his level (QUEST-28e)
            local lvl = tonumber(e.level) or tonumber(q and q.l)
            if q and level and lvl and level - lvl > Q.BELOW_MAX and not Q.spared(e, q, journeyQ, true, true) then
                taken = taken or Q.dungeonsTaken(journeyQ)
                local name = Q.dungeonName(e.id)
                if not (name and (taken[name] or Q.justTook(e.id))) and not FS.ask('Leveling', 'opens', e.id, level) then   -- QUEST-15l
                    out[#out + 1] = {id = e.id, title = e.title,
                                     why = 'you are ' .. (level - lvl) .. ' levels above it'
                                         .. (name and (', a quest for ' .. tostring(name)) or ', a story step')}
                end
            end
        end
    end
    -- QUEST-28a (Leveling's `letGo`): a quest whose kills pay him nothing, a story step or a dungeon's too
    local listed = {}
    for _, d in ipairs(out) do listed[d.id] = true end
    -- QUEST-15e (12-02, Lenna's game: "you have her pick them up and then immediately get the todo for her to abandom
    -- them"): what the plan for two wants is never let go, its kills paying nothing or not (alone, QUEST-28a stands)
    local function wanted(id) return FS.ask('Party', 'wantsQuest', id) == true end
    -- QUEST-15l (12-14, Idlewood: "its having me abandon dungeon quests i just picked up, while going to a dungeon"): a
    -- quest of a dungeon he or the two of them go to (picked, JOURNEY-08a, 08h, or a plan's, QUEST-15h's), or one he took
    -- in the last hour, is never let go for its kills paying nothing either
    local function kept(id)
        local n = Q.dungeonName(id)
        if not n then return false end
        taken = taken or Q.dungeonsTaken(journeyQ)
        return taken[n] or Q.justTook(id)
    end
    for _, name in ipairs(FS.answering('letGo')) do
        for _, d in ipairs(FS.ask(name, 'letGo') or {}) do
            if d.id and not listed[d.id] and not wanted(d.id) and not kept(d.id) then listed[d.id] = true; out[#out + 1] = d end
        end
    end
    for i = #list, 1, -1 do if listed[list[i].id] then table.remove(list, i) end end
    local max = Q.logMax()
    local peak, picks = Q.roomAhead()                                                                 -- QUEST-15i
    local short = (max and max > 0) and (peak - #out - max) or 0
    if short > 0 then
        table.sort(list, function(a, b) if a.xp ~= b.xp then return a.xp < b.xp end return a.id < b.id end)
        table.sort(picks, function(a, b) if a.xp ~= b.xp then return a.xp > b.xp end return a.id < b.id end)
        local p = 1
        for _, d in ipairs(list) do
            if short <= 0 or not picks[p] then break end
            if d.xp < picks[p].xp then
                d.why = 'room in your log for ' .. tostring(picks[p].title) .. ' (' .. picks[p].xp .. ' XP against ' .. d.xp .. ')'
                out[#out + 1] = d
                short, p = short - 1, p + 1
            end
        end
    end
    -- QUEST-15g (12-03, his "yes" to "suggest a quest to drop when your log is full in a party? It can pick the lowest-XP
    -- quest the path for you two doesn't use"): in a party, his log full and nothing above freeing room, the quest of
    -- least experience left that nothing spares (the plan for two's own are spared, QUEST-15e) is offered to let go
    local pool = {}
    for _, d in ipairs(list) do pool[#pool + 1] = d end
    for _, d in ipairs(dungeonList) do if not listed[d.id] then pool[#pool + 1] = d end end                -- QUEST-15h
    if max and max > 0 and #log >= max and #out == 0 and #pool > 0 and party then
        table.sort(pool, function(a, b) if a.xp ~= b.xp then return a.xp < b.xp end return a.id < b.id end)
        local d = pool[1]
        local partner = FS.ask('Party link', 'partner')
        local who = partner and tostring(partner.name or ''):match('^(%S+)') or 'your partner'
        if d.dungeon then
            d.why = string.format('a quest for %s, and the plan for you and %s is not going there; it pays the least (%d XP)',
                                  tostring(d.dungeon), who, d.xp)
        else
            d.why = string.format('the plan for you and %s does not use it, and it pays the least (%d XP)', who, d.xp)
        end
        d.dungeon = nil
        out[#out + 1] = d
    end
    return out
end

-- QUEST-15, 15d: one row for each quest to let go while it is in his log (as last read), on the Quick button (a press
-- where he stands); weighed again whenever his log changes, never in a fight. With the log full they lead (Now).
function Q.weigh()
    if FS.game.inCombat() then weighed.waiting = true; return end
    weighed.waiting = nil
    local ok, drops = pcall(Q.drops)
    weighed.at = FS.game.time()
    if not ok then weighed.err = tostring(drops); return end
    weighed.drops = #drops
    local full = Q.logFull()
    local seen = {}
    for _, d in ipairs(drops) do
        local e = Q.entry(d.id)
        if e then
            local key = 'abandon:' .. d.id
            seen[key] = true
            local no = refused[d.id]
            -- QUEST-15k: on the Quick button the timed quest to take again first, then the lowest level
            local q = FS.ask('Quest data', 'quest', d.id)
            local lvl = tonumber(e.level) or tonumber(q and q.l) or 99
            Q:need(key, {
                words = no and ('Abandon ' .. tostring(d.title) .. ' in your quest log')
                    or ('Abandon ' .. tostring(d.title) .. ': ' .. (d.short or d.why)),
                why = no and 'The game would not let the addon abandon it (QUEST-15b): a press opens your quest log at it'
                    or d.failed and ('A timed quest whose time ran out is abandoned and taken again (QUEST-25a): ' .. d.why)
                    or ('The route lets it go (QUEST-15a): ' .. d.why .. (full and ('. ' .. full) or '')),
                urgency = (full or d.failed) and 'now' or 'soon', quick = true,
                quickOrder = d.failed and 0 or lvl})
        end
    end
    -- QUEST-25a: failed twice or more and out of his log: a row offers to give it up (never offered again)
    for id, r in pairs(Q.retries()) do
        if (r.fails or 0) >= Q.GIVE_UP_AFTER then
            local key = 'giveup:' .. id
            seen[key] = true
            Q:need(key, {words = 'Give up ' .. tostring(r.title) .. ': its time ran out ' .. r.fails .. ' times',
                         why = 'Pressed, it is never offered again; else take it again at its giver (QUEST-25a)',
                         urgency = 'soon'})
        end
    end
    local changed = false
    for key in pairs(dropRows) do if not seen[key] then Q:drop(key); changed = true end end
    for key in pairs(seen) do if not dropRows[key] then changed = true end end
    dropRows = seen
    if changed then Q:announce('dropsChanged') end                    -- QUEST-15k: Dungeons' ready note reads them
end

-- QUEST-15b: the row's press abandons it by the client's own calls; still in his log 2 s later, the client said no: the
-- row says so and its next press opens the quest log at it (never in the gamepad interface style, OTHER-14f).
function Q.abandon(id)
    id = tonumber(id)
    local e = id and Q.entry(id)
    if not (e and FS.game.questInLog(id)) then FS.game.say('That quest is not in your log any more.'); return 'nothing' end
    local title = tostring(e.title)
    if refused[id] then
        if FS.game.openQuestLogAt(id) then FS.game.say('Your quest log is open at ' .. title .. ': abandon it there.'); return 'shown' end
        FS.game.say('Abandon ' .. title .. ' in your quest log (in the gamepad style the addon opens no window).')
        return 'skip'
    end
    FS.game.abandonQuest(id)
    Q.note('abandon', {quest = id, title = e.title})
    Q:after(Q.ABANDON_CHECK, function()
        if FS.game.questInLog(id) then
            refused[id] = true
            Q.note('abandon refused', {quest = id})
            FS.game.say('The game would not let the addon abandon ' .. title .. ': press its row again to open your quest log at it.')
            Q.weigh()
        end
    end, 'abandon check')
    return 'acting'
end

---------------------------------------------------------------------------------------------------- the quests' items
-- A quest item: the client's (or the item list's) class Quest, or bound as one; else QuestieDB's class.
function Q.isQuestItem(item)
    local id = FS.game.itemId(item)
    local it = id and FS.ask('Item data', 'item', id)
    if it and (it.classId ~= nil or it.bind ~= nil) then return it.classId == Q.CLASS_QUEST or it.bind == Q.BIND_QUEST end
    local d = id and FS.ask('Quest data', 'item', id)
    return d ~= nil and d.c == Q.CLASS_QUEST
end

-- BAG-05a, QUEST-16 (ArthasForever2's R.questItemsFromData): the items the quests of a log use, from the quest data:
-- the item it hands him (src), the items it needs brought (rs) or asks for (i), the items that start it (si), and the
-- game's own item to use. Into {[item id] = the quest's title}; true when every quest of the log was known to the data.
local function usesOf(log, into)
    local all = true
    for _, e in ipairs(log or {}) do
        local q = FS.ask('Quest data', 'quest', e.id)
        local title = e.title or (q and q.n) or tostring(e.id)
        local function add(v) v = tonumber(v); if v and v > 0 and into[v] == nil then into[v] = title end end
        add(e.useItem)
        if q then
            add(q.src)
            for _, list in ipairs({q.rs or {}, q.i or {}, q.si or {}}) do for _, v in ipairs(list) do add(v) end end
        else
            all = false
        end
    end
    return into, all
end
-- Every character's log: what they use; whether his own log is all known (an unknown quest may need anything).
function Q.uses()
    local into = {}
    local _, known = usesOf((mine() or {}).log, into)
    for key, c in pairs(Q:charsSaved() or {}) do
        if key ~= FS.game.me() and type(c) == 'table' then usesOf(c.log, into) end
    end
    return into, known
end

-- A character's stacks in its bags or bank (as last seen), in slot order.
local function stacksIn(part, key)
    local out = {}
    for bag, c in pairs(FS.ask('Characters', part, key) or {}) do
        if type(c) == 'table' and type(c.items) == 'table' and tonumber(bag) then
            for slot, e in pairs(c.items) do
                out[#out + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1, bound = e.bound, link = e.link}
            end
        end
    end
    table.sort(out, function(a, b) if a.bag ~= b.bag then return a.bag < b.bag end return a.slot < b.slot end)
    return out
end

-- BAG-06: the quest an item starts: QuestieDB's, else true when the game said it begins one (its bag tooltip, read here
-- once a session, or ArthasForever2's carried flag).
local looked = {}            -- items whose bag tooltip was read this session
function Q.starts(item)
    local id = FS.game.itemId(item)
    if not id then return nil end
    local q = FS.ask('Quest data', 'startsFrom', id)
    if q then return tonumber(q) or q end
    local l = FS.ask('Item data', 'learned', tostring(item))
    local s = Q:saved()
    if (l and l.questStart) or (s.starters and s.starters[id]) then return true end
    return nil
end
-- BAG-06c (12-02, Grant's Shield from a Lost Knight: "its not having me start the quest from the item in my bags", a
-- shield whose tooltip says "This Item Begins a Quest", Forever's own, in no quest data): any item new to him that could
-- begin a quest (not grey junk, not a stack) has its tooltip read once; a quest item's always
function Q.mayStart(id)
    if Q.isQuestItem(id) then return true end
    local it = FS.ask('Item data', 'item', id)
    if not it then return false end
    return it.quality ~= 0 and (tonumber(it.stack) or 1) <= 1
end
local function readStarters()
    local s = Q:saved()
    local text = FS.game.questStartText()
    local found = false
    for _, b in ipairs(stacksIn('bags')) do
        local id = FS.game.itemId(b.item)
        if id and not looked[id] and not Q.starts(id) and Q.mayStart(id) then
            local lines = FS.game.slotLines(b.bag, b.slot)
            if lines then
                looked[id] = true
                for i, t in ipairs(lines) do
                    if i > 1 and t == text then s.starters = s.starters or {}; s.starters[id] = true; found = true end
                end
            end
        end
    end
    if found then Q:announce('starter') end                     -- BAG-06b: the bag plan asks the claims again
end
Q.unlooked = function(id) return id ~= nil and not looked[id] end
-- The quest a held starter still begins (one he has not done), or true when only the game's word says it begins one.
local function liveStart(item)
    local q = Q.starts(item)
    if q == true then return true end
    if q and not Q.isDone(q) then return q end
    return nil
end

-- BAG-05c (12-01: "you only need to keep the amount the quest is asking for"): how many of an item a quest in a log
-- asks for: its objective's count in that log (by the item's name), else Q.countFor's; nil when neither says.
local function logCount(e, q, item)
    local d = FS.ask('Quest data', 'item', item)
    local name = d and d.n and d.n:lower()
    for _, o in ipairs(e.objs or {}) do
        if name and tostring(o.name or ''):lower() == name and tonumber(o.need) then return tonumber(o.need) end
    end
    return q and Q.countFor(q, item) or nil
end
Q.logCount = logCount

-- QUEST-01a (11-24, RestedXP off): what a quest the journey will pick up asks for (its items to bring, the item that
-- starts it), by item id, with the quest's title.
Q.routeQuest = {}                         -- the route's quest each item was last read for (BAG-05c's count)
function Q.routeItems()
    local out = {}
    for _, e in ipairs(journeySteps()) do
        local id = tonumber(e.s.q)
        if e.s.kind == 'pick' and id and not Q.isDone(id) and not Q.entry(id) then
            local q = FS.ask('Quest data', 'quest', id)
            for _, list in ipairs({q and q.i or {}, q and q.si or {}}) do
                for _, it in ipairs(list) do
                    it = tonumber(it)
                    if it and out[it] == nil then out[it] = e.s.title or (q and q.n) or tostring(id); Q.routeQuest[it] = id end
                end
            end
        end
    end
    return out
end

-- The quests' claims, once a frame (Bags, Bank, Mail and Selling each ask).
local claimMemo = {}
local function claimsOf(key)
    local out = {}
    local function claim(item, why, count, never)
        out[#out + 1] = {item = item, count = count, where = 'bags', never = never or {'sell', 'mail', 'destroy', 'bank'}, why = why}
    end
    -- BAG-05, BAG-06: what the quests in the log need rides in the bags and is never sold, mailed, banked or destroyed:
    -- their items to collect, the item a quest gave him (QuestieDB's src), the items it needs brought (rs), the item that
    -- started it (an item that starts a quest in the log counts as its objective) and the item it gives him to use.
    -- BAG-05c (12-01): of an item to collect, only as many as the quests ask for (each quest's count, added up); one
    -- whose count no log or data gives is kept whole (never a guess)
    local c = charRec(key)
    local counted, order = {}, {}
    for _, e in ipairs(c and c.log or {}) do
        local q = FS.ask('Quest data', 'quest', e.id)
        local why = 'For the quest ' .. tostring(e.title) .. ' (BAG-05)'
        for _, item in ipairs(q and q.i or {}) do
            local id = tonumber(item)
            local n = id and logCount(e, q, id)
            if n and n > 0 then
                local b = counted[id]
                if not b then b = {quests = {}, titles = {}, n = 0}; counted[id] = b; order[#order + 1] = id end
                if not b.quests[e.id] then b.quests[e.id] = n; b.n = b.n + n; b.titles[#b.titles + 1] = tostring(e.title) end
            else
                claim(item, why)
            end
        end
        for _, list in ipairs({q and q.rs or {}, q and q.si or {}}) do
            for _, item in ipairs(list) do claim(item, why) end
        end
        if q and q.src then claim(q.src, why) end
        if e.useItem then claim(e.useItem, why) end
    end
    for _, id in ipairs(order) do
        local b = counted[id]
        out[#out + 1] = {item = id, count = b.n, only = true, quests = b.quests, where = 'bags',
                         never = {'sell', 'mail', 'destroy', 'bank'},
                         why = string.format('For the quest %s, which asks for %d (BAG-05)', table.concat(b.titles, ', '), b.n)}
    end
    if key and key ~= FS.game.me() then return out end
    -- BAG-06: an item that begins a quest he has not done: never sold, banked or destroyed
    for _, part in ipairs({'bags', 'bank'}) do
        for _, b in ipairs(stacksIn(part)) do
            local q = liveStart(b.item)
            if q then
                local qd = q ~= true and FS.ask('Quest data', 'quest', q)
                claim(b.item, 'Begins ' .. (qd and qd.n and ('the quest ' .. qd.n) or 'a quest') .. ' (BAG-06)', nil,
                      {'sell', 'bank', 'destroy'})
            end
        end
    end
    -- QUEST-01a: what a quest the journey will pick up asks for is kept in the bags until it is turned in; BAG-05c: only
    -- as many as it asks for, when that is known
    for item, title in pairs(Q.routeItems()) do
        local n = held(item, 'bags')
        if n > 0 then
            local q = FS.ask('Quest data', 'quest', Q.routeQuest[item])
            local want = q and Q.countFor(q, item)
            local why = 'A quest your journey picks up asks for it (' .. tostring(title) .. '): kept until it is turned in (QUEST-01a)'
            if want and want > 0 then
                out[#out + 1] = {item = item, count = want, only = true, quests = {[q.id] = want}, where = 'bags',
                                 never = {'sell', 'destroy'},
                                 why = string.format('A quest your journey picks up asks for %d (%s): kept until it is turned in (QUEST-01a)',
                                     want, tostring(title))}
            else
                claim(item, why, n, {'sell', 'destroy'})
            end
        end
    end
    return out
end
function Q.claims(key)
    key = key or FS.game.me()
    local t = FS.game.now()
    if claimMemo.at ~= t then claimMemo = {at = t} end
    local c = claimMemo[key]
    if not c then c = claimsOf(key); claimMemo[key] = c end
    return c
end

-- BAG-06 (the blueprint's "Who opens what in your bags": an item that begins a quest is Quests', "Start quest"): the
-- first starter in his bags whose quest is open to him now (or that only the game's word knows) is the Quick button's;
-- its press uses the item, and the quest it shows is taken (his press).
local startRow                -- {item, quest} of the row raised
local tried = {}              -- starters pressed this session whose quest the data does not know
-- BAG-06a (11-30: "didn't start the quest i just looted from this monster": the Ripped Missive, its quest open only once
-- Tears of the Lady, in his log, is done): a quest item in the bags whose quest is not offered yet only for its earlier
-- steps is a greyed row naming them ("Start quest: Ripped Missive" waiting "After Tears of the Lady"), so it is never
-- taken for forgotten; the Quick button's row comes once they are done.
local function earlierLeft(q)
    local d = q and FS.ask('Quest data', 'quest', q)
    if not d then return nil end
    local function name(pid)
        local pd = FS.ask('Quest data', 'quest', pid)
        return pd and pd.n or ('quest ' .. tostring(pid))
    end
    local left = {}
    for _, pid in ipairs(d.pg or {}) do if not Q.isDone(pid) then left[#left + 1] = name(pid) end end   -- every one
    if type(d.p1) == 'table' and #d.p1 > 0 then                                                         -- any one
        local any = false
        for _, pid in ipairs(d.p1) do if Q.isDone(pid) then any = true end end
        if not any then left[#left + 1] = name(d.p1[1]) end
    end
    return #left > 0 and left or nil
end
-- BAG-06d (12-02: "keeps asking me to start the grant's shield quest but i already have": Grant's Shield, a starter only
-- its tooltip names, its quest, 79362 "Grant's Shield", in no quest data and in his log): a starter the quest data does
-- not know is started once the client names its quest taken (Q-ITEM-17) or finished, or a quest of the item's name is in
-- his log.
-- BAG-06d (12-02, the same shield again: "Start quest: item 281147", Forever's item the item list lacks): a bag item's
-- name is its link's own ("[Grant's Shield]"), else the item data's
local function bagName(b)
    local n = type(b.link) == 'string' and b.link:match('|h%[(.-)%]|h') or nil
    if n and n ~= '' then return n end
    return nameOf(b.item)
end
Q.bagName = bagName
function Q.startedAlready(b)
    local qid, active = FS.game.slotQuest(b.bag, b.slot)
    if active then return true end
    if qid and (Q.entry(qid) or Q.isDone(qid)) then return true end
    local name = tostring(bagName(b)):lower()
    for _, e in ipairs((mine() or {}).log or {}) do
        if tostring(e.title or ''):lower() == name then return true end
    end
    return false
end
function Q.startRow()
    readStarters()
    local who
    local waiting
    for _, b in ipairs(stacksIn('bags')) do
        local id = FS.game.itemId(b.item)
        local q = liveStart(b.item)
        if q == true and Q.startedAlready(b) then q = nil end                        -- BAG-06d
        local open = q == true
        if q and q ~= true and not Q.entry(q) then
            who = who or Q.who()
            open = FS.ask('Quest data', 'offeredTo', q, who) == true
            local qd0 = not open and FS.ask('Quest data', 'quest', q)
            if qd0 and not waiting and not Q.isDone(q) and (who.level or 1) >= (tonumber(qd0.r) or 0)
                    and FS.ask('Quest data', 'fits', q, who.raceId, who.classId) ~= false then
                local left = earlierLeft(q)
                if left then waiting = {item = b.item, left = left, name = bagName(b)} end
            end
        end
        if q and open and not tried[id] then
            local qd = q ~= true and FS.ask('Quest data', 'quest', q)
            Q:need('start', {words = 'Start quest: ' .. bagName(b), quick = true, urgency = 'now',
                why = bagName(b) .. ' begins ' .. (qd and qd.n and ('"' .. qd.n .. '"') or 'a quest')
                    .. ': a press shows it and takes it (BAG-06)',
                act = {type = 'item', item = 'item:' .. tostring(id)}})          -- OTHER-19 (12-02): by its item, never a bag slot a clean-up can move another item into
            startRow = {item = id, quest = q}
            Q:drop('startWait')
            return
        end
    end
    startRow = nil
    Q:drop('start')
    if waiting then                                                                           -- BAG-06a
        Q:need('startWait', {words = 'Start quest: ' .. (waiting.name or nameOf(waiting.item)), urgency = 'soon',
            why = (waiting.name or nameOf(waiting.item)) .. ' begins a quest the game offers only after its earlier steps (BAG-06a)',
            wait = 'After ' .. table.concat(waiting.left, ', ')})
    else
        Q:drop('startWait')
    end
end

-- QUEST-01, QUEST-06e: a quest done with an item (the game's own item for it, else the one the quest gave him when the
-- game says it is used) has the Quick button use it while he is in the objective's area (80 yd of one of its spots on his
-- map: QuestieDB's, the journey's) and the item is in his bags: "Use Torch".
-- QUEST-06t1 (12-15, Grimsby at Dun Modr, "Use Goaz Stone" for Gleaning Our Future: "telling me to use the goaz stone
-- on a quest that was already completed"): only the places of objectives his log still lacks count (a heart he holds
-- keeps no stone at its place), each spot naming its objective for the row's why.
local spotCache = {}
local function objLeft(e, name, oi)
    if not e then return true end
    local o = Q.objectiveOf(e, name, oi)
    return not (o and (o.done or (tonumber(o.have) and tonumber(o.need) and tonumber(o.have) >= tonumber(o.need))))
end
local function spotsOn(qid, map, e)
    local doneKey = {}
    for i, o in ipairs(e and e.objs or {}) do if o.done then doneKey[#doneKey + 1] = i end end
    local k = tostring(qid) .. ':' .. tostring(map) .. ':' .. table.concat(doneKey, ',')
    if spotCache[k] then return spotCache[k] end
    local out = {}
    for i, o in ipairs(FS.ask('Quest data', 'objectives', qid) or {}) do
        if objLeft(e, o.name, i) then
            for _, s in ipairs(o.spots or {}) do
                if s.map == map then out[#out + 1] = {map = s.map, x = s.x, y = s.y, what = o.name, oi = i} end
            end
        end
    end
    for _, j in ipairs(journeySteps()) do
        local s = j.s
        if s.kind == 'obj' and tonumber(s.q) == qid and s.map == map and s.x and objLeft(e, s.what, s.oi) then
            out[#out + 1] = {map = s.map, x = s.x, y = s.y, what = s.what, oi = s.oi}
        end
    end
    spotCache[k] = out
    return out
end
function Q.useItemOf(e)
    local id = tonumber(e.useItem)
    if id then return id end
    local q = FS.ask('Quest data', 'quest', e.id)
    local src = q and tonumber(q.src)
    if src and FS.game.itemSpell(src) then return src end
    return nil
end
-- QUEST-06s (11-30: "if you get a quest item that can be actually used, we need to add a button with the item so i can
-- use it. for this butterfly quest": the Flutterfly Swatter, 80 yd of the dust's spots never reached): the item's button
-- also while the step he is on is that quest's objective, wherever he stands. Send debug says why it shows or not.
-- QUEST-29c: a class quest of his log: the game files it under his class's name (Forever's own are not in the quest
-- data), or the quest data gives it to some classes only.
function Q.isClassQuest(e)
    if type(e) ~= 'table' then return false end
    local cls = tostring((FS.ask('Characters', 'me') or {}).class or ''):upper()
    local zone = tostring(e.zone or ''):upper():gsub('%s', '')
    if cls ~= '' and zone == cls then return true end
    local q = FS.ask('Quest data', 'quest', e.id)
    return q ~= nil and (tonumber(q.c) or 0) > 0 and not q.sk
end
Q:answer('isClassQuest', Q.isClassQuest)
-- 11-30 again ("quest AGAIN says use an item that i received and is in my bags and you are NOT putting on my 2nd todo":
-- the Taming Rod): an open quest's item to use that he holds is always the Quick button's, wherever he stands: the
-- quest of the step he is on first, then a class quest, then the one whose objective is nearest.
Q.useWhy = nil
-- QUEST-06t (11-30 later, the Well Water Sample Kit 790 yd from the Jansen Stead well: "i'm not there yet, so don't put it
-- on the 2nd todo if i'm not at the correct location"; his newer word over 06s's "wherever he stands"): a quest's item is
-- the Quick button's only within Q.USE_NEAR yd of a spot of its objectives (the quest data's, his plan's); a quest whose
-- objectives have no known spot keeps it wherever he stands (nothing to judge by).
Q.USE_NEAR = 100
local function useDistance(qid, here, e)
    if not (here and here.map) then return nil, false end
    local any = false
    for i, o in ipairs(FS.ask('Quest data', 'objectives', qid) or {}) do
        if o.spots and #o.spots > 0 and objLeft(e, o.name, i) then any = true break end          -- QUEST-06t1
    end
    local near, at
    for _, p in ipairs(spotsOn(qid, here.map, e)) do
        any = true
        local d = FS.ask('Travel', 'yards', p)
        if d and (not near or d < near) then near, at = d, p end
    end
    return near, any, at
end
-- QUEST-06t1: the objective a quest's item is for, as his log counts it ("Heart of Modr 0/1"), for the row's why
local function useFor(e, at)
    local o = at and Q.objectiveOf(e, at.what, at.oi)
    if not o then
        for _, x in ipairs(e and e.objs or {}) do if not x.done then o = x break end end
    end
    if not (o and o.name) then return '' end
    return string.format('%s %d/%d · ', tostring(o.name), tonumber(o.have) or 0, tonumber(o.need) or 1)
end
-- OTHER-11o (12-02): the reasons a quest's item is not on the button are written only for Send debug (`explain`), not on
-- every 25 yd (OTHER-11a: the "why" lines only when read)
local NOWHY = setmetatable({}, {__newindex = function() end})
function Q.useRow(explain)
    local here = FS.ask('Travel', 'here')
    local stepQ = FS.ask(FS.ask('Director', 'mode') == 'Party' and 'Party' or 'Leveling', 'current')       -- JOURNEY-19c
    local why, best, bestId, bestRank = explain and {} or NOWHY, nil, nil, nil
    for _, e in ipairs((mine() or {}).log or {}) do
        local open = not (e.complete or objectivesDone(e))
        local id = open and Q.useItemOf(e)
        if open then
            if not id then
                if explain then why[#why + 1] = tostring(e.title) .. ': no item to use' end
            elseif held(id, 'bags') <= 0 then
                if explain then why[#why + 1] = tostring(e.title) .. ': ' .. nameOf(id) .. ' not in the bags' end
            elseif FS.ask('Leveling', 'itemAside', e.id) then                                       -- QUEST-06t2
                if explain then
                    why[#why + 1] = tostring(e.title) .. ': ' .. nameOf(id) .. ' kept off: your plan leaves this quest out '
                        .. '(too hard for now, dropped, or its zone skipped; QUEST-06t2)'
                end
            elseif (function()
                        -- QUEST-10j (12-06, just inside The Deadmines: "i'm in a dungeon why is this 2nd todo happening":
                        -- "Use Extra-Destructive Explosives" from the door, the forge somewhere inside): in a dungeon the
                        -- game gives no position, so a quest's item is the Quick button's only while the run's row the To
                        -- do leads is that quest's (QUEST-10e)
                        if not (here and here.map) and FS.ask('Dungeons', 'here') then
                            if tonumber(FS.ask('Dungeons', 'runQuest')) == tonumber(e.id) then return false end
                            if explain then
                                why[#why + 1] = string.format('%s: %s waits until the run reaches it (QUEST-10j)',
                                    tostring(e.title), nameOf(id))
                            end
                            return true
                        end
                        local near, any = useDistance(tonumber(e.id), here, e)
                        if any and not (near and near <= Q.USE_NEAR) then
                            if explain then
                                why[#why + 1] = string.format('%s: %s waits until you are at its place (%s, QUEST-06t)',
                                    tostring(e.title), nameOf(id), near and (math.floor(near) .. ' yd away') or 'not on this map')
                            end
                            return true
                        end
                        return false
                    end)() then
                -- QUEST-06t: not there yet
            else
                local rank
                if tonumber(stepQ) == tonumber(e.id) then rank = 0
                elseif Q.isClassQuest(e) then rank = 1
                else
                    local near
                    for _, p in ipairs(here and here.map and spotsOn(tonumber(e.id), here.map, e) or {}) do
                        local d = FS.ask('Travel', 'yards', p)
                        if d and (not near or d < near) then near = d end
                    end
                    rank = 2 + (near or 1e6) / 1e7
                end
                if not bestRank or rank < bestRank then best, bestId, bestRank = e, id, rank end
            end
        end
    end
    if best then
        if explain then Q.useWhy = {quest = best.title, item = bestId, shown = true, why = why} end
        -- QUEST-06y: at its place it goes before every other quick thing but QUEST-22e's "Not here" (quickFirst 2)
        local _, _, at = useDistance(tonumber(best.id), here, best)
        Q:need('use', {words = 'Use ' .. nameOf(bestId), quick = true, quickFirst = 2, urgency = 'now', item = bestId, alert = 'quest',
            why = tostring(best.title) .. ': ' .. useFor(best, at) .. 'still missing in your quest log; its item, on this button '
                .. 'while you are at its place (QUEST-01, QUEST-06e, 06t, 06t1)',
            act = {type = 'item', item = 'item:' .. bestId}})
        return
    end
    if explain then Q.useWhy = {shown = false, why = why} end
    Q:drop('use')
end

-- QUEST-16 (11-24: "it should be in charge of notifying me to delete them so they don't sit in my bags or bank"), built
-- on BANK-23a and BAG-05a: a quest item no quest in any of his characters' logs uses, with every quest of his own log
-- known to the quest data (an unknown one may need it), that starts no quest he has still to do, no quest the journey
-- picks up asks for, nothing else claims or stocks (`wants`, Bags' sum of every module's), not in his holding bin
-- (BAG-33), and no gear (the Gear module judges gear, BAG-29). A vendor buys it: sold (`sells`); else a Quick "Destroy".
local ctxMemo = {}
local function leftoverContext()
    local t = FS.game.now()
    if ctxMemo.at ~= t then
        local uses, known = Q.uses()
        ctxMemo = {at = t, uses = uses, known = known, route = Q.routeItems()}
    end
    return ctxMemo
end
function Q.leftover(item, wants, ctx)
    local id = FS.game.itemId(item)
    local it = id and FS.ask('Item data', 'item', id)
    if not it or not Q.isQuestItem(id) then return false end                         -- nothing on a guess (Q-ITEM-02)
    ctx = ctx or leftoverContext()
    if not ctx.known or ctx.uses[id] or ctx.route[id] then return false end
    if wants and (wants[tostring(item)] or wants[tostring(id)]) then return false end
    if liveStart(id) then return false end
    if FS.ask('Bags', 'binned', item) or FS.ask('Bags', 'isGear', item) then return false end
    return true, it
end
local destroyAt              -- the stack the Quick button's "Destroy X" is for
function Q.leftoverRow()
    local ctx = leftoverContext()
    if ctx.known then
        local wants = FS.ask('Bags', 'wants') or {}
        local parts = {'bags'}
        if FS.ask('Characters', 'bankOpen') then parts[2] = 'bank' end                 -- the bank's only while it is open
        for _, part in ipairs(parts) do
            for _, b in ipairs(stacksIn(part)) do
                local ok, it = Q.leftover(b.item, wants, ctx)
                if ok and (tonumber(it.sellPrice) or 0) <= 0 then
                    destroyAt = {bag = b.bag, slot = b.slot, item = b.item, count = b.count, name = it.name or nameOf(b.item)}
                    Q:need('destroy', {words = 'Destroy ' .. tostring(destroyAt.name) .. (b.count > 1 and (' x' .. b.count) or '')
                        .. (part == 'bank' and ' (in the bank)' or ''), quick = true, urgency = 'soon',
                        why = 'A quest item no quest in your log uses any more (the quest data knows every quest in it), and '
                            .. 'no vendor buys it (QUEST-16, BANK-23a)'})
                    return
                end
            end
        end
    end
    destroyAt = nil
    Q:drop('destroy')
end
-- His press: the stack read again where it was (never a remembered slot that moved, Q-BAG-06), destroyed in his click
-- (Q-SEC-08), never in a fight.
function Q.destroy()
    local d = destroyAt
    if not d or FS.game.inCombat() then return false end
    local s = FS.game.slotItem(d.bag, d.slot)
    if not (s and FS.game.itemId(s.item) == FS.game.itemId(d.item)) then return false end
    local wants = FS.ask('Bags', 'wants', nil, true) or {}           -- 11-29: kept by something since the row was shown
    if wants[tostring(d.item)] or wants[tostring(FS.game.itemId(d.item))] then return false end
    if FS.game.destroySlot(d.bag, d.slot) then
        FS.game.say('Destroyed ' .. tostring(d.name) .. ': no quest uses it any more (QUEST-16).')
        Q.note('destroyed', {item = d.item, count = d.count})
        return true
    end
    FS.game.say('The game would not destroy ' .. tostring(d.name) .. ': try again with a click.')
    return false
end

------------------------------------------------------------------------------------- what the quests ask him to bring
-- QUEST-11b: the gold a minute his best measured Make Money spot pays (copper); nothing with none measured.
function Q.goldMinute()
    local best
    for _, s in ipairs(FS.ask('Farming', 'spots') or {}) do
        local per = tonumber(s.perHour)
        if s.measured and not s.estimate and per and per > 0 and (not best or per > best) then best = per end
    end
    return best and best / 60 or nil
end
-- QUEST-07b, 11b: the minutes one item saves him: one and a half kills at his own pace (Pace's kill to kill).
function Q.itemMinutes()
    local c = tonumber(FS.ask('Pace', 'cycle'))
    return Q.ITEM_KILLS * ((c and c > 0) and c or Q.KILL_SECS) / 60
end
-- QUEST-11d (12-13, Look To The Stars: "simply get a bronze tube and turn it in for 2K experience"; the tube cost 6s at
-- the house, over the 5s that one and a half kills of his time were worth): a quest that asks only for things to bring
-- (no kill, nothing to use or loot for it, no quest item) is worth what it pays: its experience at his own rate (Pace),
-- in minutes, at his gold a minute (QUEST-11b's Make Money spot), shared over every unit it asks. Nothing without his
-- rate, his gold a minute or the quest's experience. `q` is the quest data's record; `gm` his gold a minute, given by
-- the caller: the pantry's weighing has it, the rest read the pantry's goldHour (OTHER-11al, 12-13: Q.goldMinute asks
-- Farming's spots, ~470 ms in his game, and the quest rows asked it at each change of his log: a 500 ms freeze each time)
function Q.paidWorth(q, gm)
    if type(q) ~= 'table' or not q.i or #q.i == 0 or (q.k and #q.k > 0) or (q.o and #q.o > 0) or (q.kc and #q.kc > 0)
            or q.tr then
        return nil
    end
    local xp, rate = tonumber(q.x), tonumber(FS.ask('Pace', 'rate'))
    gm = tonumber(gm)
    if not (xp and xp > 0 and rate and rate > 0 and gm) then return nil end
    local units = 0
    for _, it in ipairs(q.i) do
        if Q.isQuestItem(it) then return nil end
        units = units + math.max(1, Q.countFor(q, tonumber(it)) or 1)
    end
    return math.floor(xp / rate * 60 * gm / units)
end
-- QUEST-07e2: his standing with a faction (1 hated .. 8 exalted) as last read, or nil (QUEST-07e: checked where known).
function Q.standing(faction) return FS.ask('Characters', 'standing', faction) end
-- Who he is for QuestieDB's "offered to" (his professions at their ranks now), at a level.
function Q.who(level)
    local c = FS.ask('Characters', 'me') or {}
    local inLog = {}
    for _, e in ipairs((mine() or {}).log or {}) do inLog[e.id] = true end
    return {level = level or c.level or 1, raceId = c.raceId, classId = c.classId, done = Q.doneSet(), inLog = inLog,
            ras = Q.hisRaces(),                                                                  -- JOURNEY-17d
            skill = function(sid)
                local name = Q.SKILLS[tonumber(sid) or -1]
                if not name then return nil end
                return FS.ask('Characters', 'skill', name) or 0
            end,
            rep = Q.standing}                                                                   -- QUEST-07e2
end
-- QUEST-11a: how many of an item a quest asks for: what a log of it showed on any of his characters, else QuestieDB's
-- count for it ("Bring 10 Gold Dust"); with neither, nothing (never a guess).
function Q.countFor(q, item)
    local d = FS.ask('Quest data', 'item', item)
    local name = d and d.n and d.n:lower()
    for _, c in pairs(Q:charsSaved() or {}) do
        for _, e in ipairs(type(c) == 'table' and c.log or {}) do
            if e.id == q.id then
                for _, o in ipairs(e.objs or {}) do
                    if name and tostring(o.name or ''):lower() == name and tonumber(o.need) then return tonumber(o.need) end
                end
            end
        end
    end
    return q.ic and tonumber(q.ic[tonumber(item)]) or nil
end

-- QUEST-11, 11a (11-23: "hold in our bags like 3 levels worth of quest items"): the items to lay up for the quests up to
-- 3 levels over his level (QUEST-07c's band, his own level, plus 3) open to him then, not done, not in his log, no
-- dungeon's, each item one asks for that is no quest item, with QUEST-11b's most a piece. Weighed a slice a frame, never
-- in a fight, at login and at each level; nothing with no Make Money spot measured.
local pantryRun = false
function Q.weighPantry()
    local s, c = mine(), FS.ask('Characters', 'me') or {}
    if pantryRun or not (s and c.level) then return end
    local gm = Q.goldMinute()
    if not gm then
        s.pantry = {items = {}, why = 'no Make Money spot measured yet', at = FS.game.time()}
        return
    end
    local mins = Q.itemMinutes()
    local worth = math.floor(mins * gm)
    local top = c.level
    local ids = FS.ask('Quest data', 'withItemsAt', top + 1, top + Q.AHEAD) or {}
    local who = Q.who(top + Q.AHEAD)
    local out, i = {}, 0
    pantryRun = true
    Q:task(function()
        for _ = 1, Q.SLICE do
            i = i + 1
            local id = ids[i]
            if not id then
                table.sort(out, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.item < b.item end)
                s.pantry = {items = out, goldHour = math.floor(gm * 60), itemWorth = worth, minutes = mins, level = c.level,
                            at = FS.game.time()}
                pantryRun = false
                Q:announce('crafts')                                     -- the wants changed (Buying and Bags ask again)
                return nil
            end
            local q = FS.ask('Quest data', 'quest', id)
            if q and not FS.ask('Quest data', 'dungeonOf', id) and not bookQuest(q)
                    and FS.ask('Quest data', 'offeredTo', id, who) == true then
                local paid = Q.paidWorth(q, gm)                              -- QUEST-11d: what the quest pays
                for _, it in ipairs(q.i or {}) do
                    if not Q.isQuestItem(it) then
                        local n = Q.countFor(q, it)
                        if n and n > 0 then
                            out[#out + 1] = {item = tonumber(it), count = n, maxEach = math.max(worth, paid or 0),
                                             paid = (paid and paid > worth) or nil, quest = tonumber(id), title = q.n,
                                             level = q.l}
                        end
                    end
                end
            end
        end
        return true
    end, {label = 'quest pantry'})
end
-- The pantry by item (several quests asking for one add up), less the quests now taken or done.
function Q.pantryOf(key)
    local c = charRec(key)
    local p = c and c.pantry
    local by, out = {}, {}
    local mineNow = not key or key == FS.game.me()
    for _, e in ipairs(p and p.items or {}) do
        if not (mineNow and (Q.entry(e.quest) or Q.isDone(e.quest))) then
            local b = by[e.item]
            if not b then b = {item = e.item, count = 0, maxEach = e.maxEach, paid = e.paid, names = {}}; by[e.item] = b; out[#out + 1] = b end
            if e.maxEach and b.maxEach and e.maxEach < b.maxEach then b.maxEach, b.paid = e.maxEach, e.paid end   -- each quest's own
            b.count = b.count + e.count
            b.names[#b.names + 1] = tostring(e.title) .. ' (level ' .. tostring(e.level) .. ')'
        end
    end
    for _, b in ipairs(out) do b.titles = table.concat(b.names, ', ') end
    return out
end

-- What is on its way to a character by mail (Mail's letters sent, the job board's), counted as its own.
local function onTheWay(key, item)
    local n, id = 0, FS.game.itemId(item)
    for _, who in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(who, 'transit', key or FS.game.me()) or {}) do
            if t.item and FS.game.itemId(t.item) == id then n = n + (t.count or 0) end
        end
    end
    return n
end
-- PROF-22, QUEST-11c: what the quests in a character's log ask him to bring (never a quest item), by item: {item, need,
-- have, short, title, quest}; several quests asking for one item add up. Held: bags, bank, and on its way by mail.
function Q.bringOf(key)
    local c = charRec(key)
    local by, order = {}, {}
    for _, e in ipairs(c and c.log or {}) do
        if not e.complete then
            local q = FS.ask('Quest data', 'quest', e.id)
            for _, it in ipairs(q and q.i or {}) do
                local id = tonumber(it)
                if id and not Q.isQuestItem(id) and not FS.ask('Library', 'isBook', id) then
                    local d = FS.ask('Quest data', 'item', id)
                    local nm = d and d.n and d.n:lower()
                    local need
                    for _, o in ipairs(e.objs or {}) do
                        if nm and tostring(o.name or ''):lower() == nm and tonumber(o.need) then need = tonumber(o.need) end
                    end
                    need = need or (q.ic and tonumber(q.ic[id]))
                    if need and need > 0 then
                        local b = by[id]
                        if not b then b = {item = id, need = 0, titles = {}, quest = e.id, quests = {}}; by[id] = b; order[#order + 1] = b end
                        b.need = b.need + need
                        b.quests[e.id] = need                             -- BAG-05c: the same need as the log's keep
                        b.titles[#b.titles + 1] = tostring(e.title)
                    end
                end
            end
        end
    end
    for _, b in ipairs(order) do
        b.have = held(b.item, 'bags', key) + held(b.item, 'bank', key) + onTheWay(key, b.item)
        b.short = math.max(0, b.need - b.have)
        b.title = table.concat(b.titles, ', ')
    end
    return order
end

-- PROF-22: a part's price: an unlimited vendor's (never one sold only at a high reputation, MAIL-06's test), else the
-- house's usual (DATA-03); nothing without one.
local function unitPrice(item)
    local v = FS.ask('World', 'vendorPrice', tostring(FS.game.itemId(item) or item))
    if v and v.unit and not (v.faction and (v.rank or 0) > 3) then return v.unit, 'vendor' end
    local h = FS.ask('House prices', 'usual', tostring(item))
    if h then return h, 'house' end
    return nil
end
-- The parts of n crafts at their prices; nothing when a part has none (never a guess).
function Q.partsCost(r, crafts)
    local total = 0
    for _, g in ipairs(r and r.reagents or {}) do
        local p = unitPrice(g.item)
        if not p then return nil end
        total = total + p * (g.count or 1) * crafts
    end
    return total
end
-- PROF-21, PROF-22 (ArthasForever2's P.houseOffer): what the house asks for n: its own check within the hour, else its
-- usual price when it sells every day; nothing otherwise.
function Q.houseOffer(item, n)
    local c = FS.ask('House checks', 'check', tostring(item), Q.HOUR)
    if type(c) == 'table' and type(c.levels) == 'table' then
        local units, cost = 0, 0
        for _, l in ipairs(c.levels) do
            if units >= n or not l.price then break end
            local take = math.min(l.qty or 0, n - units)
            units, cost = units + take, cost + take * l.price
        end
        return units >= n and cost or nil
    end
    local usual = FS.ask('House prices', 'usual', tostring(item))
    local per = tonumber(FS.ask('House prices', 'perDay', tostring(item)))
    if usual and per and per >= 1 then return usual * n end
    return nil
end
-- What another of ours holds spare of an item (it mails it first, MAIL-05c): less what its own log keeps (BAG-05's
-- claims: its count, else all of it) (12-13: Farstride's Bronze Tube waited on the tubes Tidwell and Sparkwright hold for their
-- own Look To The Stars, finished and not turned in).
local function heldElsewhere(item)
    local me, n, id = FS.game.me(), 0, tonumber(item)
    for key in pairs(FS.ask('Characters', 'all') or {}) do
        if key ~= me then
            local has = held(item, nil, key)
            if has > 0 then
                for _, cl in ipairs(Q.claims(key)) do
                    if tonumber(cl.item) == id then has = cl.count and (has - cl.count) or 0 end
                end
                n = n + math.max(0, has)
            end
        end
    end
    return n
end
-- PROF-22: a quest's item in minutes: the quest's experience at his own rate (Pace), never less than its parts' gold in
-- minutes (Gold), at least a minute (ours: "a quest turn-in is worth more than the gold the items would fetch").
function Q.questMinutes(b)
    local q = FS.ask('Quest data', 'quest', b.quest)
    local rate = tonumber(FS.ask('Pace', 'rate'))
    local m = (q and tonumber(q.x) and rate and rate > 0) and (q.x / rate * 60) or 0
    local g = b.craftCost and tonumber(FS.ask('Gold', 'minutes', b.craftCost)) or 0
    return math.max(1, m, g)
end

-- PROF-22 (11-15: "Blacksmithing quest supplying the front and gearing redridge need to be done even i buy them in the
-- ah because its cheaper"): an item his learned recipes make is made ('craft', its parts asked for), or bought at the
-- house when the house's offer is cheaper than the parts ('buy'). QUEST-11c (11-27: "3. that works"): any other is
-- mailed by another of ours, else bought at the house under its worth (QUEST-11b), none with no Make Money spot
-- measured ('bring'). Worked out once a frame.
local planMemo = {}
function Q.plan()
    local t = FS.game.now()
    if planMemo.at == t then return planMemo.list end
    local out = {}
    local p = (mine() or {}).pantry
    local worth = p and tonumber(p.itemWorth)
    if worth and worth <= 0 then worth = nil end
    local gh = p and tonumber(p.goldHour)                       -- QUEST-11d: the gold a minute the pantry weighed with
    local gm = gh and gh > 0 and gh / 60 or nil
    for _, b in ipairs(Q.bringOf()) do
        if b.short > 0 then
            local spell, r, prof = FS.ask('Professions', 'recipe', tostring(b.item))
            if type(r) == 'table' and r.learned then
                b.spell, b.prof, b.r = spell, prof, r
                b.crafts = math.ceil(b.short / math.max(1, tonumber(r.qty) or 1))
                b.craftCost, b.houseCost = Q.partsCost(r, b.crafts), Q.houseOffer(b.item, b.short)
                b.how = (b.houseCost and b.craftCost and b.houseCost < b.craftCost) and 'buy' or 'craft'
            else
                -- QUEST-11d: what its quests pay, when that is more (each quest asking for it must pay its share)
                local paid
                for qid in pairs(b.quests or {}) do
                    local pw = Q.paidWorth(FS.ask('Quest data', 'quest', qid), gm)
                    if not pw then paid = nil; break end
                    paid = paid and math.min(paid, pw) or pw
                end
                local w = worth and math.max(worth, paid or 0) or nil
                b.how, b.worth, b.spare = 'bring', w, heldElsewhere(b.item)
                b.paid = (w and paid and paid > worth) or nil
            end
            out[#out + 1] = b
        end
    end
    planMemo = {at = t, list = out}
    return out
end

------------------------------------------------------------------------------------------------------------- asks
Q:answer('log', function() return (mine() or {}).log end)
Q:answer('quest', Q.entry)
Q:answer('story', function(id) return FS.game.questStory(id) end)                   -- QUEST-06x: read on his hover
-- BAG-05c: how many of an item a quest asks for (a log's count, else the data's), nil when nothing says
Q:answer('countFor', function(qid, item)
    local q = FS.ask('Quest data', 'quest', qid)
    return q and Q.countFor(q, tonumber(item)) or nil
end)
Q:answer('inLog', function(id) return Q.entry(id) ~= nil end)
Q:answer('teachesNotHis', function(id) return Q.teachesNotHis(id) end)                              -- QUEST-41a
Q:answer('done', function(id, key)
    if key then return Q.doneSet(key)[tonumber(id) or -1] == true end
    return Q.isDone(id)
end)
Q:answer('doneSet', function(key) return Q.doneSet(key) end)
Q:answer('whoNow', function() return Q.whoNow() end)                                     -- JOURNEY-33b: the zone's rest
Q:answer('hisRaces', function() return Q.hisRaces() end)                                       -- JOURNEY-17d
-- Whether an objective of a quest in his log is done: by its name, else (no name match) the whole quest.
-- JOURNEY-22: `oi`, the objective's place in the quest data, decides when no name matches (a talk: "recruit the
-- windshapers" is Ayessa Dawnsinger's, the log's second as the data's).
-- QUEST-06u (12-03, A New Threat: "this quest is done, you aren't picking up the fact that i've killed 6 of these guys";
-- the Burly Rockjaw Trogg row read Rockjaw Trogg's count, 0/6 then 1/6 with his 6 Burly slain): the objective named
-- exactly first; else the name that holds it or that it holds, the nearest in length; else its place.
function Q.objectiveOf(e, name, oi)
    local objs = e and e.objs or {}
    local want = norm(name)
    if want ~= '' then
        for _, o in ipairs(objs) do if norm(o.name) == want then return o end end
        local best, bestD
        for _, o in ipairs(objs) do
            local n = norm(o.name)
            if n ~= '' and (n:find(want, 1, true) or want:find(n, 1, true)) then
                local d = math.abs(#n - #want)
                if not bestD or d < bestD then best, bestD = o, d end
            end
        end
        if best then return best end
    end
    oi = tonumber(oi)
    return oi and objs[oi] or nil
end
Q:answer('objectiveOf', function(id, name, oi) return Q.objectiveOf(Q.entry(id), name, oi) end)
Q:answer('timeLeft', function(id) return Q.timeLeft(id) end)                                  -- QUEST-25
Q:answer('retry', function(id) return Q.retry(id) end)                                        -- QUEST-25a
Q:answer('retries', function() return Q.retries() end)
Q:answer('gaveUp', function(id)
    local t = ((mine() or {}).timed or {})[tonumber(id) or -1]
    return t ~= nil and t.gaveUp == true
end)
-- JOURNEY-34e: an objective's count as his log has it (by its name, else its place): have, need; nil when unknown.
Q:answer('objectiveCount', function(id, name, oi)
    local e = Q.entry(id)
    if not e then return nil end
    local o = Q.objectiveOf(e, name, oi)
    if o then return tonumber(o.have), tonumber(o.need) end
    return nil
end)
Q:answer('objectiveDone', function(id, name, oi)
    local e = Q.entry(id)
    if not e then return Q.isDone(id) end
    if e.complete then return true end
    local o = Q.objectiveOf(e, name, oi)
    if o then return o.done == true end
    return false
end)
-- BAG-05, BAG-06, QUEST-01a: what the quests keep (claimsOf above); any character's log as last saved.
Q:answer('claims', function(key) return Q.claims(key) end)
-- QUEST-11, 11c, PROF-22, MAIL-05c: what the quests want held, and how: a craft's parts, an item to bring (by mail from
-- another of ours, a vendor, the bank), the pantry in the bank. Any character, from its saved log and pantry.
Q:answer('stock', function(key)
    key = key or FS.game.me()
    local me = key == FS.game.me()
    local out = {}
    for _, b in ipairs(me and Q.plan() or Q.bringOf(key)) do
        if b.how == 'craft' then
            for _, g in ipairs(b.r.reagents or {}) do
                out[#out + 1] = {item = tostring(g.item), bags = (g.count or 1) * b.crafts, get = {'bank', 'vendor', 'mail'},
                                 urgency = 'soon', why = string.format('For %d %s for your quest %s (PROF-22)', b.short,
                                     nameOf(b.item), b.title)}
            end
        elseif b.how ~= 'buy' and b.short > 0 then
            out[#out + 1] = {item = tostring(b.item), bags = b.need, get = {'bank', 'vendor', 'mail'}, urgency = 'soon',
                             only = b.quests ~= nil or nil, quests = b.quests,              -- BAG-05c: counted once
                             why = string.format('Your quest %s asks for %d (QUEST-11c, MAIL-05c)', b.title, b.need)}
        end
    end
    for _, p in ipairs(Q.pantryOf(key)) do
        out[#out + 1] = {item = tostring(p.item), bags = 0, bank = p.count, get = {'bank', 'mail'}, urgency = 'someday',
                         why = 'Laid up for ' .. p.titles .. ': it waits in the bank (QUEST-11)'}
    end
    return out
end)
-- PROF-22: the quest crafts, made by the executor (Services/Professions.lua) in a city.
Q:answer('crafts', function(key)
    if key and key ~= FS.game.me() then return {} end
    local out = {}
    for _, b in ipairs(Q.plan()) do
        if b.how == 'craft' then
            out[#out + 1] = {key = 'quest:' .. b.item, item = tostring(b.item), spell = b.spell, prof = b.prof, count = b.crafts,
                             urgency = 'soon', why = string.format('For your quest %s (%d of %d held, PROF-22)', b.title, b.have,
                                 b.need)}
        end
    end
    return out
end)
-- PROF-22, QUEST-11b, 11c: what the quests want bought at the house (Buying checks and buys; Gold pays by minutes).
-- Paid from this character's own gold, never the push's (PROF-72a): Buying's wants are each character's own.
Q:answer('houseBuys', function(key)
    if key and key ~= FS.game.me() then return {} end
    local out = {}
    for _, b in ipairs(Q.plan()) do
        if b.how == 'buy' then
            out[#out + 1] = {item = tostring(b.item), count = b.short, minutes = Q.questMinutes(b), urgency = 'soon',
                             why = string.format('For your quest %s: cheaper at the house (%s) than making it (%s) (PROF-22)',
                                 b.title, money(b.houseCost), money(b.craftCost))}
        elseif b.how == 'craft' then
            for _, g in ipairs(b.r.reagents or {}) do
                local _, how = unitPrice(g.item)
                local short = (g.count or 1) * b.crafts - held(g.item, 'bags') - held(g.item, 'bank')
                if how ~= 'vendor' and short > 0 then
                    out[#out + 1] = {item = tostring(g.item), count = short, part = true, minutes = Q.questMinutes(b),
                                     urgency = 'soon', why = string.format('A part of %s for your quest %s (PROF-22)',
                                         nameOf(b.item), b.title)}
                end
            end
        elseif b.how == 'bring' and b.worth and b.spare < b.short then
            local n = b.short - b.spare
            out[#out + 1] = {item = tostring(b.item), count = n, maxUnit = b.worth, minutes = Q.itemMinutes() * n,
                             urgency = 'soon', why = string.format('Your quest %s asks for %d: bought under %s each (%s)',
                                 b.title, b.need, money(b.worth), b.paid and 'what the quest pays, QUEST-11d'
                                     or 'the farming it saves, QUEST-11c')}
        end
    end
    for _, p in ipairs(Q.pantryOf()) do
        local n = p.count - held(p.item, 'bags') - held(p.item, 'bank')
        if n > 0 then
            out[#out + 1] = {item = tostring(p.item), count = n, maxUnit = p.maxEach, minutes = Q.itemMinutes() * n,
                             urgency = 'someday', quiet = true,
                             why = string.format('Laid up for %s (QUEST-11): at most %s each (%s)', p.titles,
                                 money(p.maxEach), p.paid and 'what the quest pays, QUEST-11d' or 'the farming it saves')}
        end
    end
    return out
end)
-- QUEST-16: a leftover quest item a vendor buys goes to the next vendor (Bags offers what nothing claims).
Q:answer('sells', function(s)
    if type(s) ~= 'table' or not s.item or not Q.isQuestItem(s.item) then return nil end
    local ok, it = Q.leftover(s.item)
    if ok and (tonumber(it.sellPrice) or 0) > 0 then
        return {fate = 'vendor', rule = 'QUEST-16', value = it.sellPrice * (s.count or 1),
                why = 'A quest item no quest uses any more: a vendor buys it (QUEST-16)'}
    end
    return nil
end)
-- QUEST-22, 22c, 21, 15c: the marks and the full log, for every module that sends him to an NPC (Leveling, Class kit).
Q:answer('notHere', function(npc) return Q.isNotHere(npc) end)
Q:answer('notOffered', function(id, key) return Q.isNotOffered(id, key) end)
-- QUEST-07e: whether the quest data says the game offers him this quest now (his level, class, race, earlier steps...).
Q:answer('offeredNow', function(id)
    id = tonumber(id)
    return id ~= nil and FS.ask('Quest data', 'offeredTo', id, Q.whoNow()) == true
end)
Q:answer('stepHold', function(kind, quest, npc) return Q.stepHold(kind, quest, npc) end)
Q:answer('notHereTurnWords', function() return Q.NOT_HERE_TURN end)                 -- QUEST-22f: Party's turn-in hold
Q:answer('objectivesLeft', function(quest) return Q.objectivesLeft(quest) end)         -- QUEST-30: Party's too
Q:answer('logFull', function() return Q.logFull() end)
Q:answer('lettingGo', function(id) return dropRows['abandon:' .. tostring(tonumber(id))] ~= nil end)   -- QUEST-15k
Q:answer('rowMenu', Q.rowMenu)                      -- QUEST-22b: the Companion's right-click menu on a quest row
Q:answer('talk', function() return Q.section and Q.section.logs and Q.section.logs.talk end)
Q:answer('notes', function() return Q.section and Q.section.logs and Q.section.logs.notes end)
Q:answer('debug', function()
    local s = mine() or {}
    local live = {}
    for npc, r in pairs(marks()) do
        if Q.markLive(r) then live[#live + 1] = string.format('%s %s (missed %d)', tostring(npc), npcName(npc), tonumber(r.n) or 1) end
    end
    table.sort(live)
    local p = s.pantry or {}
    local rows = {}
    for _, b in ipairs(Q.plan()) do rows[#rows + 1] = string.format('%s %s: %d of %d (%s)', b.how, nameOf(b.item), b.have, b.need, b.title) end
    pcall(Q.useRow, true)                                                                -- OTHER-11o: its reasons now
    return {use = Q.useWhy,                                                                          -- QUEST-06s
            inLog = #(s.log or {}), logMax = s.logMax, done = s.done and s.done.n, via = s.done and s.done.via,
            autoTurnIn = Q:setting('autoTurnIn'), autoAccept = Q:setting('autoAccept'),
            notHere = live, weighedAt = weighed.at, weighErr = weighed.err, drops = weighed.drops,      -- QUEST-15d
            pantry = {items = #(p.items or {}), why = p.why, goldHour = p.goldHour, itemWorth = p.itemWorth, at = p.at},
            bring = rows, start = startRow and startRow.item, destroy = destroyAt and destroyAt.item}
end)

----------------------------------------------------------------------------------------------------------- events
-- The rows (letting go, Start quest, Use, Destroy) and the quest crafts, weighed again once a frame at most when his log,
-- bags, bank, journey or level change; a task, so never in a fight (QUEST-15d).
-- OTHER-11s (12-02: the bank's opening and closing each weighed every quest in his log again, ~3.5 ms of a 6 ms task):
-- the quests to let go follow his log, level, journey and marks; the bags, the bank and the claims move only the item
-- rows (Start quest, Use, Destroy), so those are all they make again.
-- OTHER-11t (12-02, "keep going": every quest-row pass said the quest crafts again, and the craft rows were made again,
-- ~2 ms, at each bank, bag change and mailbox): said only when what the quests want made, bought or brought moved
local craftsSaid
local function sayCrafts()
    local parts = {}
    for _, b in ipairs(Q.plan()) do
        parts[#parts + 1] = tostring(b.item) .. ':' .. tostring(b.how) .. ':' .. tostring(b.crafts or 0) .. ':' .. tostring(b.short)
    end
    local sig = table.concat(parts, ',')
    if sig ~= craftsSaid then craftsSaid = sig; Q:announce('crafts') end
end
local rowsQueued, weighDue = false, false
local function queueRows(weigh)
    if weigh then weighDue = true end
    if rowsQueued then return end
    rowsQueued = true
    local weighed = false
    Q:task(function()
        -- OTHER-11v (12-02, his debug: one pass, ~42 ms in his game): the quests to let go in one frame, the item rows
        -- in the next
        if weighDue and not weighed then weighDue, weighed = false, true; Q.weigh(); return true end
        rowsQueued = false
        spotCache = {}
        Q.startRow()
        Q.useRow()
        Q.leftoverRow()
        sayCrafts()
    end, {label = 'quest rows'})
end
-- OTHER-11v (12-02, his debug: a quest gone from his log made five whole passes in a second, as the log, his finished
-- quests and the steps each said so): a burst is weighed once, Q.SETTLE seconds after its last
Q.SETTLE = 0.5
function Q.refresh() FS.settle(Q, 'rows', Q.SETTLE, function() queueRows(true) end) end
local function itemRows() queueRows(false) end
Q:listen('Quests.logChanged', Q.refresh)
Q:listen('Director.mode', Q.refresh)                             -- QUEST-15g: a party's drops weighed as it starts
Q:listen('Party link.journey', Q.refresh)
Q:listen('Bags.wants', function(key) if key == nil or key == FS.game.me() then itemRows() end end)   -- 11-29: the leftovers
Q:listen('Quests.marks', Q.refresh)
-- OTHER-11u (12-02, "continue": riding his quest path the sweep's next spot (QUEST-20b) said the steps every ~2 s, and
-- every quest in his log was weighed again with the item rows, ~50 ms of a 20 s ride in the test game): where a step
-- points is no quest on the way, so that one changes nothing here
Q:listen('Leveling.steps', function(what) if what ~= 'aim' then Q.refresh() end end)
-- 11-29 (his city stutter): a bags read that moved none of this module's kind of item changes nothing here
-- BAG-06b (12-02, Ira's Dagger looted and set to wait in the bank, no Start quest until a reload): an item that starts a
-- quest arriving is said, so the bag plan asks for the claims again (its claim keeps it in the bags)
local function starterIn(id) return id ~= nil and FS.ask('Quest data', 'startsFrom', id) ~= nil end
for _, e in ipairs({'Characters.bags', 'Characters.bank'}) do
    Q:listen(e, function()
        if e == 'Characters.bags' then
            -- BAG-06c: an item never looked at may begin a quest (its tooltip says so)
            if not FS.bagsTouched(function(id, kind) return FS.bagsIs.quest(id, kind) or Q.unlooked(id) end) then return end
            if FS.bagsTouched(starterIn) then Q:announce('starter') end
        end
        itemRows()
    end)
end
-- OTHER-11t: the bank's opening and closing move only the Destroy row (the bank's leftovers count while it is open)
local leftQueued = false
local function leftoverSoon()
    if leftQueued then return end
    leftQueued = true
    Q:task(function() leftQueued = false; Q.leftoverRow(); return nil end, {label = 'leftover row'})
end
Q:listen('BANKFRAME_OPENED', leftoverSoon)
Q:listen('BANKFRAME_CLOSED', leftoverSoon)
Q:listen('PLAYER_REGEN_ENABLED', function() if weighed.waiting then Q.refresh() end end)
Q:listen('Travel.changed', function() FS.queue(Q, 'use row', Q.useRow, true) end)          -- OTHER-11v
Q:listen('Travel.moved', function() Q.absentCheck() end)
Q:listen('Director.list', function() Q.absentCheck() end)
Q:listen('NAME_PLATE_UNIT_ADDED', plateAdded)
Q:listen('NAME_PLATE_UNIT_REMOVED', function(unit) plates[unit] = nil end)
-- QUEST-11: the pantry is weighed (a slice a frame, never on a clock) once the game has told what it needs at login (his
-- finished quests, read with the log), and again at each level.
local pantryLogin = false
local function pantryAtLogin()
    if pantryLogin then return end
    pantryLogin = true
    Q.weighPantry()
end
Q:listen('Quests.doneChanged', pantryAtLogin)
Q:listen('Quests.logChanged', pantryAtLogin)
Q:listen('Characters.levelUp', function() Q.refresh(); Q.weighPantry() end)
Q:listen('Core.ready', Q.refresh)
Q:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by == 'Quests' then Q.menuPick({owner = owner, key = key}, choice) end
end)
Q:listen('Director.pressed', function(owner, key)
    if owner ~= 'Quests' then return end
    if key == 'start' then                                                -- BAG-06: the item was used in his press
        if startRow then
            started = {at = FS.game.now(), quest = startRow.quest}
            tried[startRow.item] = true
        end
        Q.refresh()
    elseif key == 'destroy' then
        Q.destroy()
        Q.refresh()
    elseif type(key) == 'string' and key:match('^abandon:%d+$') then
        Q.abandon(tonumber(key:match('^abandon:(%d+)$')))
    elseif type(key) == 'string' and key:match('^giveup:%d+$') then                         -- QUEST-25a
        Q.giveUp(tonumber(key:match('^giveup:(%d+)$')))
    elseif key == 'notHere' then                                          -- QUEST-22e: his press marks it
        Q.pressNotHere()
    end
end)
Q:listen('PLAYER_ENTERING_WORLD', function() Q:after(Q.LOG_DELAY, readLog, 'first log read') end)
Q:listen('Core.ready', function() Q:after(Q.DONE_DELAY, readDone, 'finished quests') end)
for _, e in ipairs({'QUEST_LOG_UPDATE', 'UNIT_QUEST_LOG_CHANGED'}) do Q:listen(e, readSoon) end
Q:listen('QUEST_ACCEPTED', function(a, b)
    local id = tonumber(b) or tonumber(a)                   -- (log index, quest id) on classic clients, (quest id) on newer
    readSoon()
    if id then Q:announce('accepted', id) end
end)
Q:listen('QUEST_REMOVED', function(id) readSoon(); if tonumber(id) then Q:announce('removed', tonumber(id)) end end)
Q:listen('QUEST_TURNED_IN', function(id, xp, money)
    id = tonumber(id)
    if not id then return end
    turnedAt[id] = FS.game.now()
    addDone(id)
    readSoon()
    -- QUEST-21g: a mark that stood only for an earlier quest not done goes once it is (the saved file, so the app's
    -- next plan takes it again)
    local s = mine()
    for q, e in pairs(s and s.notOffered or {}) do
        local need = type(e) == 'table' and e.pre ~= true and tonumber(q) and needOf(tonumber(q))
        local asked = false
        for _, p in ipairs(need and need.pg or {}) do asked = asked or tonumber(p) == id end
        for _, p in ipairs(need and need.p1 or {}) do asked = asked or tonumber(p) == id end
        if asked and Q.prereqsDone(q) then
            s.notOffered[q] = nil
            Q.note('notOfferedLapsed', {quest = tonumber(q), after = id})
        end
    end
    Q:announce('turnedIn', id, xp, money)
end)
Q:answer('prereqsDone', function(id, key) return Q.prereqsDone(id, key) end)
-- QUEST-21, QUEST-21b (rebuilt 12-01, his Shoni the Shilent: "there's NOTHING to pick up here", the To do's "Pick up
-- Gyrodrillmatic Excavationators" stood on after her window had offered only Underground Assault; ArthasForever2 did it,
-- ForeverSquire had only the right-click): at a giver's own quest window, a pickup the journey expects of this NPC that
-- the quest data says he is offered now (QUEST-07e: a quest whose earlier step is still in his log, or whose level he
-- has not reached, is not expected yet) and the window does not offer is left out until his next level, noted with
-- what the NPC did offer, and said once in chat. One quest's page counts only when no list or hand-in showed at that
-- NPC in the last minute (it was checked then; a chain's next quest pops up alone after a hand-in).
Q.LIST_FRESH = 60
local listAt = {}
function Q.sawList(npc) if npc then listAt[npc] = FS.game.now() end end
function Q.checkOffered(ids, titles, how)
    local npc, kind, name = FS.game.npc()
    if not npc or kind ~= 'Creature' then return 0 end
    if how == 'page' and listAt[npc] and FS.game.now() - listAt[npc] < Q.LIST_FRESH then return 0 end
    if how ~= 'page' then Q.sawList(npc) end
    local offered, byTitle = {}, {}
    for _, id in ipairs(ids or {}) do if tonumber(id) then offered[tonumber(id)] = true end end
    for _, t in ipairs(titles or {}) do byTitle[norm(t)] = true end
    local who, marked, words = nil, 0, {}
    for _, t in ipairs(titles or {}) do words[#words + 1] = tostring(t) end
    local seen = {}
    for _, e in ipairs(journeySteps()) do
        local s, id = e.s, tonumber(e.s.q)
        if s.kind == 'pick' and id and not seen[id] and tonumber(s.npc) == npc and not offered[id] and not Q.isDone(id)
                and not Q.entry(id) and not Q.isNotOffered(id) then
            seen[id] = true
            local q = FS.ask('Quest data', 'quest', id)
            who = who or Q.whoNow()
            if not (q and byTitle[norm(q.n)]) and FS.ask('Quest data', 'offeredTo', id, who) == true then
                local list = #words > 0 and table.concat(words, ', ') or 'nothing'
                Q.markNotOffered(id, npc, 'window', list)
                marked = marked + 1
                FS.game.say(tostring(name or 'This NPC') .. ' does not offer ' .. tostring(s.title or (q and q.n) or id)
                    .. ' now (offered: ' .. list .. '): left out until your next level (QUEST-21).')
            end
        end
    end
    return marked
end

-- QUEST-21: each window's offers checked against the journey's pickups at that NPC before anything is taken
local function gossipCheck()
    local active, avail = FS.game.gossipQuests()
    local ids, titles = {}, {}
    for _, a in ipairs(avail or {}) do ids[#ids + 1] = a.questID; titles[#titles + 1] = a.title end
    for _, a in ipairs(active or {}) do ids[#ids + 1] = a.questID end
    Q.checkOffered(ids, titles, 'list')
end
local function greetingCheck()
    local active, avail = FS.game.greetingQuests()
    local titles = {}
    for _, t in pairs(avail or {}) do titles[#titles + 1] = t end
    for _, t in pairs(active or {}) do titles[#titles + 1] = t end
    Q.checkOffered({}, titles, 'list')
end
Q:listen('GOSSIP_SHOW', function() Q.talk('GOSSIP_SHOW'); gossipCheck(); Q.gossip() end)
Q:listen('QUEST_GREETING', function() Q.talk('QUEST_GREETING'); greetingCheck(); Q.greeting() end)
Q:listen('QUEST_DETAIL', function()
    Q.talk('QUEST_DETAIL', FS.game.offeredQuest())
    local id = FS.game.offeredQuest()
    if id and not FS.ask('Quests', 'inLog', id) then Q.learnOffers({{id = id, title = FS.game.offeredTitle()}}) end   -- QUEST-34
    if id then Q.checkOffered({id}, {FS.game.offeredTitle()}, 'page') end                                 -- QUEST-21b
    Q.detail()
end)
Q:listen('QUEST_PROGRESS', function() Q.talk('QUEST_PROGRESS'); Q.sawList((FS.game.npc())); Q.progress() end)
Q:listen('QUEST_COMPLETE', function() Q.talk('QUEST_COMPLETE'); Q.sawList((FS.game.npc())); Q.complete() end)
for _, e in ipairs({'GOSSIP_CLOSED', 'QUEST_FINISHED', 'QUEST_ACCEPT_CONFIRM'}) do Q:listen(e, function() Q.talk(e) end) end

-- Find (the blueprint's "quest givers with a quest for you now: Quests"; QUEST-06f's "Quest givers near me"): 'quest
-- givers' (or 'quest giver', 'quests') lists the givers on his map with a quest QuestieDB offers him now, by every rule it
-- keeps (QUEST-07e), never one marked not here (QUEST-22c) nor a quest marked not offered (QUEST-21).
Q.FIND_WORDS = {['quest givers'] = true, ['quest giver'] = true, quests = true, questgivers = true,
                ['quest givers near me'] = true}
Q:answer('find', function(words)
    if not Q.FIND_WORDS[words] then return nil end
    local here = FS.ask('Travel', 'here')
    if not (here and here.map) then return nil end
    local who = Q.whoNow()                                                                                   -- QUEST-29b
    local out = {}
    for _, id in ipairs(FS.ask('Quest data', 'giversOn', here.map) or {}) do
        local n = FS.ask('Quest data', 'npc', id)
        if n and n.x and not Q.isNotHere(id) then
            local titles = {}
            for _, qid in ipairs(n.starts or {}) do
                if FS.ask('Quest data', 'offeredTo', qid, who) == true and not Q.isNotOffered(qid) then
                    local q = FS.ask('Quest data', 'quest', qid)
                    titles[#titles + 1] = q and q.n or ('quest ' .. qid)
                end
            end
            if #titles > 0 then
                out[#out + 1] = {kind = 'giver', name = n.name, from = 'QuestieDB',
                                 words = tostring(n.name) .. ': ' .. titles[1] .. (#titles > 1 and (' (+' .. (#titles - 1) .. ' more)') or ''),
                                 place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = id}}
            end
        end
    end
    return out
end)
