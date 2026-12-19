-- ForeverSquire service: Party link (squire/spec/party.md; ArthasForever2's Game/Partner.lua, QUEST-13a, 13h, 13i, 13k).
-- In a party, our copy and the partner's tell each other who they are (class, race, level and experience, the map and
-- spot), their quest logs and the quests they finished, how far each is from leaving town, where each stands, and the
-- journey for two the leading copy has. What the partner told is kept in the saved file (Q-SV-04), so a reload keeps it
-- and the app reads it from the leader's file for the journey for two; it is forgotten when the partner leaves the party.
-- Messages ride the party's addon channel under our own prefix, each cut to the game's 255 letters and sent a little
-- apart (Q-OTHER-05: one's own come back as an echo and are dropped). Nothing runs on a clock: what changed is told.
local _, FS = ...
local PL = FS.module('Party link', {
    job = "Talks with your partner's copy in your party: who it is, its level, quest log, finished quests and where it stands.",
    saved = {version = 1, limit = 200000},
})
PL.PREFIX = 'FSQ1'           -- ours: ForeverSquire's own; ArthasForever2's 'AF2P' talks only to ArthasForever2
PL.VERSION = 1
PL.CHUNK = 200               -- QUEST-13a: letters of a list a message (the game takes 255 with the header)
PL.MAX = 250                 -- QUEST-13a: no message longer (the game's 255, a margin kept)
PL.GAP = 0.25                -- QUEST-13a: seconds between our messages (ours)
PL.RETRY = 1                 -- seconds before a message the game held back is sent again (ours)
PL.TRIES = 5                 -- times a held-back message is tried (ours)
PL.XP_EVERY = 30             -- QUEST-13a: experience told at most this often (seconds)
PL.ASK_EVERY = 10            -- seconds between two asks for everything (ours)
PL.RECHECK_EVERY = 30        -- QUEST-13t: seconds between two asks a hello's counts made (ours)
PL.STALE = 120               -- QUEST-13h: seconds unheard after which another copy takes the partner's place (ours)
PL.POS_EVERY = 1             -- Q-MAP-12: his spot told once a second while he moves
PL.POS_FRESH = 6             -- Q-MAP-12: a heard spot of one moving is good this long; a still one until the next
PL.READY_AGAIN = 30          -- QUEST-13m: the same readiness told again after this (ours)
PL.READY_EVERY = 2           -- QUEST-13m: seconds between two readiness messages (ours)
PL.STEPS_MAX = 80            -- journey steps told at most (ours: about 20 messages)
PL.MEASURED_FOR = 60         -- seconds the measured count is kept before it is counted again (ArthasForever2's)

local S = {queue = {}, sending = false, bufs = {}, heads = {}, sentHello = -1e9, asked = -1e9, logKey = nil, doneN = nil,
           heard = 0, sent = 0, held = 0, dropped = 0, log = {}, posAt = -1e9, pos = {}, rev = 0}
PL.talk = S                   -- (never PL.state: that is the module's own, the foundation's)

local function mine() return PL:charSaved() end
local function now() return FS.game.now() end
local function clock() return FS.game.time() end
local function note(what)
    S.log[#S.log + 1] = {at = clock(), what = what}
    while #S.log > 30 do table.remove(S.log, 1) end
end

-- QUEST-13q's encoding, kept: what separates the fields is written as %XX inside one.
local function enc(s) return (tostring(s or ''):gsub('[%%,\t~|]', function(c) return string.format('%%%02X', c:byte()) end)) end
local function dec(s) return (tostring(s or ''):gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end)) end
PL.enc, PL.dec = enc, dec

----------------------------------------------------------------------------------------------------------- names
-- Q-OTHER-05, Q-UNSURE-15: a sender may carry a realm ("Lenna Marvel-Realm") or only a first name.
local function plain(name)
    if type(name) ~= 'string' or name == '' then return nil end
    return (name:gsub('%-.*$', ''))
end
local function sameName(a, b)
    a, b = plain(a), plain(b)
    if not (a and b) then return false end
    return a == b or a:match('^(%S+)') == b or b:match('^(%S+)') == a
end
PL.plain, PL.sameName = plain, sameName

-- Our own message, echoed (Q-OTHER-05). QUEST-13h: told apart by the full name, so another character of the same first
-- name is someone else; a sender with a first name only is his own when it is his first name.
function PL.isMe(sender)
    local s, me = plain(sender), FS.game.name()
    if not s then return false end
    if s == me then return true end
    return not s:find(' ', 1, true) and s == me:match('^(%S+)')
end

local function rosterNames()
    local out = {}
    for _, m in ipairs((FS.game.roster())) do if not PL.isMe(m.name) then out[#out + 1] = m end end
    return out
end
-- Whether a name is in his party (or raid) now, and its unit.
function PL.inParty(name)
    if not name then return false end
    for _, m in ipairs(rosterNames()) do if sameName(m.name, name) then return true, m.unit, m end end
    return false
end

------------------------------------------------------------------------------------------------------------ sending
local function channel() return FS.game.groupChannel() end

-- QUEST-13a: one message at a time, a little apart; one the game held back for going too fast is tried again a moment
-- later (its own answer), a few times at most.
function PL.pump()
    if S.sending then return end
    local item = S.queue[1]
    if not item then return end
    local ch = channel()
    if not ch then S.queue = {}; return end
    local ok, why = FS.game.sendAddon(PL.PREFIX, item.msg, ch)
    local wait = PL.GAP
    if ok then
        table.remove(S.queue, 1)
        S.sent = S.sent + 1
    elseif why == 'throttle' and item.tries < PL.TRIES then
        item.tries = item.tries + 1
        S.held = S.held + 1
        wait = PL.RETRY
    else
        table.remove(S.queue, 1)
        S.dropped = S.dropped + 1
        note('not sent (' .. tostring(why) .. '): ' .. item.msg:sub(1, 1))
    end
    S.sending = true
    PL:after(wait, function() S.sending = false; PL.pump() end, 'send')
end
-- QUEST-13x (12-02, both debugs: her copy had 2716 messages waiting, her log reaching him minutes late, "when she finished
-- embalmers heart its still not updating on my screen"; each "asked again" queued her whole log, finished list and
-- journey once more): only the newest of a kind waits to go, an older one still waiting is let go
PL.REPLACE = {H = true, L = true, D = true, I = true, J = true, R = true, P = true, Q = true, O = true}
local function dropQueued(kind)
    if not PL.REPLACE[kind] then return end
    for i = #S.queue, 1, -1 do
        local it = S.queue[i]
        if it.msg:sub(1, 2) == kind .. '\t' then table.remove(S.queue, i) end           -- none waiting is on its way
    end
end
-- For the tests: the messages waiting, oldest first.
function PL.queueDebug()
    local out = {}
    for _, it in ipairs(S.queue) do out[#out + 1] = it.msg end
    return out
end
function PL.push(msg, keep)
    if not channel() then return end
    if #msg > PL.MAX then msg = msg:sub(1, PL.MAX) end
    if not keep then dropQueued(msg:sub(1, 1)) end
    S.queue[#S.queue + 1] = {msg = msg, tries = 0}
    PL.pump()
end
-- A list cut into parts of at most PL.CHUNK letters: "K\trev\ti\tn\tpart".
function PL.sendList(kind, rev, items)
    local parts, cur, len = {}, {}, 0
    for _, it in ipairs(items) do
        local s = tostring(it)
        if len + #s + 1 > PL.CHUNK and #cur > 0 then parts[#parts + 1] = table.concat(cur, ','); cur, len = {}, 0 end
        cur[#cur + 1] = s
        len = len + #s + 1
    end
    parts[#parts + 1] = table.concat(cur, ',')
    dropQueued(kind)                                                       -- QUEST-13x: the older list waiting goes
    for i, part in ipairs(parts) do PL.push(kind .. '\t' .. rev .. '\t' .. i .. '\t' .. #parts .. '\t' .. part, true) end
end
local function nextRev()
    S.rev = S.rev + 1
    return tostring(clock() % 100000) .. '.' .. S.rev
end

-- JOURNEY-34d (12-02: "i was killing these skeletal fiends for lenna and her computer never alerted me on my computer
-- that was all done", The Night Watch's Skeletal Fiends done, its Skeletal Horrors not): an open quest says which of its
-- objectives are done, by their place in the quest data ("57o+1": the first), so a help step for one is done when hers
-- is (an older copy reads "57o" and leaves the rest)
local objNames = {}               -- quest id -> its objectives' names (the quest data's order), read once: a kill moves the log
local function namesOf(id)
    local n = objNames[id]
    if not n then
        n = {}
        for i, o in ipairs(FS.ask('Quest data', 'objectives', id) or {}) do n[i] = o.name or false end
        objNames[id] = n
    end
    return n
end
local function doneObjs(id)
    local out = {}
    for i, name in ipairs(namesOf(id)) do
        if i <= 9 and name and FS.ask('Quests', 'objectiveDone', id, name, i) == true then out[#out + 1] = tostring(i) end
    end
    return table.concat(out)
end
local function myLog()
    local items = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id then
            -- JOURNEY-08a: 'u', an open one the game says cannot be shared (an older copy reads it as open)
            local st = e.failed and 'f' or (e.complete and 'c' or (FS.game.questPushable(id) == false and 'u' or 'o'))
            local objs = (st == 'o' or st == 'u') and doneObjs(id) or ''
            items[#items + 1] = id .. st .. (objs ~= '' and ('+' .. objs) or '')
        end
    end
    table.sort(items)
    return items, table.concat(items, ',')
end
local function myDone()
    local out = {}
    for id in pairs(FS.ask('Quests', 'doneSet') or {}) do out[#out + 1] = id end
    table.sort(out)
    return out
end

-- QUEST-13i: how much this PC has measured (turn-ins and kills alone, every character's), for who leads.
local measuredAt, measuredN = -1e9, 0
function PL.measured()
    if now() - measuredAt < PL.MEASURED_FOR then return measuredN end
    local n = 0
    for key in pairs(FS.ask('Characters', 'all') or {}) do
        local d = FS.ask('Pace', 'record', key)
        for id, r in pairs(type(d) == 'table' and type(d.quests) == 'table' and d.quests or {}) do
            if type(r) == 'table' and r.xp and r.my and r.ql then
                local q = FS.ask('Quest data', 'quest', id)
                if not q or (q.x or 0) > 0 then n = n + 1 end
            end
        end
        for _, f in ipairs(type(d) == 'table' and type(d.fights) == 'table' and d.fights or {}) do
            if type(f) == 'table' and not f.g and (f.k or 0) > 0 and (f.x or 0) > 0 then n = n + f.k end
        end
    end
    measuredAt, measuredN = now(), n
    return n
end

local function fmt1(v) return v and string.format('%.1f', v) or '' end

-- QUEST-13a: hello: who he is and where, the size of his log and his finished list, his measured play.
function PL.hello(force)
    if not channel() then return end
    local t = now()
    if not force and t - S.sentHello < 1 then return end
    S.sentHello = t
    local me = FS.ask('Characters', 'me') or {}
    local here = FS.ask('Travel', 'here') or {}
    local items = myLog()
    PL.push(table.concat({'H', PL.VERSION, tostring(me.class or ''), tostring(me.raceId or ''), tostring(me.classId or ''),
        tostring(me.level or 1), tostring(me.xp or 0), tostring(me.xpMax or 1), tostring(here.map or me.map or 0),
        fmt1(here.x or me.x), fmt1(here.y or me.y), tostring(#items), tostring(#myDone()), tostring(PL.measured()),
        enc(FS.game.me()), FS.game.isLeader() and '1' or '0', tostring(FS.game.version() or '')}, '\t'))
end
function PL.sendLog(force)
    local items, key = myLog()
    if not force and key == S.logKey then return end
    S.logKey = key
    PL.sendList('L', nextRev(), items)
end
-- JOURNEY-34e (12-02: "we have no way of knowing how many we have killed and how many we have left to kill, in both solo
-- and party mode, whether i'm helping lenna or she's helping me"): each open quest's counts, by the quest data's places
-- ("57:1=6/10:2=0/8"), told as they move (only the newest waits to go, QUEST-13x); an older copy leaves an 'O' unread
local function myCounts()
    local items = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do
        local id = tonumber(e.id)
        if id and not e.complete and not e.failed then
            local parts = {}
            for i, name in ipairs(namesOf(id)) do
                if i <= 9 and name then
                    local have, need = FS.ask('Quests', 'objectiveCount', id, name, i)
                    if have and need then parts[#parts + 1] = i .. '=' .. have .. '/' .. need end
                end
            end
            if #parts > 0 then items[#items + 1] = id .. ':' .. table.concat(parts, ':') end
        end
    end
    table.sort(items)
    return items, table.concat(items, ',')
end
function PL.sendCounts(force)
    local items, key = myCounts()
    if not force and key == S.countKey then return end
    S.countKey = key
    PL.sendList('O', nextRev(), items)
end
function PL.sendDone(force)
    local ids = myDone()
    if not force and #ids == S.doneN then return end
    S.doneN = #ids
    PL.sendList('D', nextRev(), ids)
end
function PL.sendAll()
    PL.hello(true)
    PL.sendLog(true)
    PL.sendDone(true)
    PL.sendCounts(true)
    local g = FS.ask('Party', 'go')                                                  -- JOURNEY-08a
    if g and not g.auto then PL.sendGo(g) end                  -- DUNGEON-08b: one picked by going in is each copy's own
end
function PL.ask()
    if not channel() or now() - S.asked < PL.ASK_EVERY then return end
    S.asked = now()
    PL.push('Q\t' .. PL.VERSION)
end

----------------------------------------------------------------------------------------------------------- hearing
function PL.current()
    local s = mine()
    local p = s and s.partner
    return type(p) == 'table' and p.name and p or nil
end

local function update(sender, fn)
    local s = mine()
    if not s then return end
    local p = s.partner
    if type(p) == 'table' and p.name and not sameName(p.name, sender) then                         -- QUEST-13h
        note('partner changed: ' .. tostring(p.name) .. ' -> ' .. tostring(plain(sender)))
        p = nil
    end
    local fresh = type(p) ~= 'table'
    if fresh then p = {name = plain(sender), log = {}, done = {}} end
    fn(p)
    p.at = clock()
    s.partner = p
    S.rev = S.rev + 1                                              -- what was heard changed: 'who' is made again
    return p, fresh
end

local function assemble(sender, kind, rev, i, n, part)
    local key = tostring(plain(sender)) .. '|' .. kind
    local b = S.bufs[key]
    if not b or b.rev ~= rev then b = {rev = rev, n = n, parts = {}, got = 0}; S.bufs[key] = b end
    if not b.parts[i] then b.parts[i] = part; b.got = b.got + 1 end
    if b.got < b.n then return nil end
    S.bufs[key] = nil
    local out = {}
    for k = 1, b.n do out[k] = b.parts[k] or '' end
    return table.concat(out, ',')
end

-- A journey step as it rides the link: kind and whose (b both, l the lower one only), quest, NPC, map, x, y, the
-- objective or flight point. The names come from each copy's own quest data.
local KIND_CHAR = {pick = 'p', turn = 't', obj = 'o', learn = 'l'}
local CHAR_KIND = {p = 'pick', t = 'turn', o = 'obj', l = 'learn'}
-- JOURNEY-34, QUEST-36 (12-02): whose ('l' his, 'h' hers, 'b' both: an older copy reads 'h' as both) and, for a quest an
-- item starts, the item and who drops it (two fields more, which an older copy leaves unread).
local FOR_CHAR = {low = 'l', high = 'h'}
local CHAR_FOR = {l = 'low', h = 'high'}
-- JOURNEY-13g (12-13: "when she got to ironforge there was no "fly to wetlands" ... get us in sync"): a travel leg rides
-- too, 'v': its flight master (NPC, map, x, y), where it lands (the flight point; the zone for a walk or a boat), then
-- after the two item fields how it goes, the zone's map, the zone, the flight master's name and the point it leaves
-- from. An older copy has no kind 'v' and leaves it out, as before.
function PL.stepItem(s)
    if s.kind == 'travel' then
        return table.concat({'v' .. (FOR_CHAR[s['for'] or ''] or 'b'), '', tostring(s.npc or ''), tostring(s.map or ''),
            fmt1(s.x), fmt1(s.y), enc(s.dest or ''), '', '', enc(s.how or ''), tostring(s.toMap or ''), enc(s.to or ''),
            enc(s.who or ''), enc(s.node or '')}, '~')
    end
    local what = s.kind == 'learn' and s.node or s.what
    local f = {(KIND_CHAR[s.kind] or 'o') .. (FOR_CHAR[s['for'] or ''] or 'b'), tostring(s.q or ''),
        tostring(s.npc or ''), tostring(s.map or ''), fmt1(s.x), fmt1(s.y), enc(what or '')}
    if s.startItem then
        f[#f + 1] = tostring(tonumber(s.startItem) or 1)
        f[#f + 1] = enc(s.mobName or '')
    end
    return table.concat(f, '~')
end
function PL.parseStep(item)
    local f = {}
    for x in (tostring(item) .. '~'):gmatch('([^~]*)~') do f[#f + 1] = x end
    if (f[1] or ''):sub(1, 1) == 'v' then                                                  -- JOURNEY-13g
        local to, how = dec(f[12] or ''), dec(f[10] or '')
        if to == '' or how == '' then return nil end
        local s = {kind = 'travel', ['for'] = CHAR_FOR[f[1]:sub(2, 2)] or 'both', how = how, to = to,
                   title = 'Travel to ' .. to, toMap = tonumber(f[11]), npc = tonumber(f[3]), map = tonumber(f[4]),
                   x = tonumber(f[5]), y = tonumber(f[6])}
        local dest, who, node = dec(f[7] or ''), dec(f[13] or ''), dec(f[14] or '')
        if dest ~= '' then s.dest = dest end
        if who ~= '' then s.who = who end
        if node ~= '' then s.node = node end
        return s
    end
    local kind = CHAR_KIND[(f[1] or ''):sub(1, 1)]
    if not kind then return nil end
    local s = {kind = kind, ['for'] = CHAR_FOR[f[1]:sub(2, 2)] or 'both', q = tonumber(f[2]), npc = tonumber(f[3]),
               map = tonumber(f[4]), x = tonumber(f[5]), y = tonumber(f[6])}
    local what = dec(f[7] or '')
    if what ~= '' then if kind == 'learn' then s.node = what else s.what = what end end
    if f[8] and f[8] ~= '' then
        s.startItem = tonumber(f[8]) or true
        local who = dec(f[9] or '')
        if who ~= '' then s.mobName = who end
    end
    return s
end

function PL.hear(prefix, text, ch, sender)
    if prefix ~= PL.PREFIX or type(text) ~= 'string' or type(sender) ~= 'string' then return end
    if ch ~= 'PARTY' and ch ~= 'RAID' then return end
    if PL.isMe(sender) then return end                                              -- our own, echoed (Q-OTHER-05)
    local cur = PL.current()
    -- partner mode is for two; QUEST-13h: a partner unheard for PL.STALE, or out of the party, gives way
    if cur and not sameName(cur.name, sender) and PL.inParty(cur.name) and clock() - (tonumber(cur.at) or 0) < PL.STALE then
        return
    end
    S.heard = S.heard + 1
    local f = {}
    for x in (text .. '\t'):gmatch('([^\t]*)\t') do f[#f + 1] = x end
    local kind = f[1]
    if kind == 'H' then
        local function id(x) x = tonumber(x); return (x and x > 0) and x or nil end       -- none told: unknown
        local fresh = not (cur and sameName(cur.name, sender) and cur.helloAt)          -- its first hello this party
        local p = update(sender, function(p)
            p.ver, p.class, p.raceId, p.classId = tonumber(f[2]), f[3] ~= '' and f[3] or nil, id(f[4]), id(f[5])
            p.level, p.xp, p.xpMax = tonumber(f[6]) or 1, tonumber(f[7]) or 0, tonumber(f[8]) or 1
            p.map, p.x, p.y = id(f[9]), tonumber(f[10]), tonumber(f[11])
            p.logN, p.doneN, p.measured = tonumber(f[12]), tonumber(f[13]), tonumber(f[14])     -- QUEST-13i
            local key = dec(f[15] or '')
            if key ~= '' then p.key, p.name = key, plain(key) end                               -- QUEST-13h: the full name
            p.leader = f[16] == '1'
            p.build = (f[17] or '') ~= '' and f[17] or nil                  -- QUEST-40l: its build, which copy is behind
            p.helloAt = clock()
        end)
        if fresh then
            note('partner found: ' .. tostring(p and p.name))
            PL.sendAll()
            PL:announce('joined', p and p.name)
        elseif p and p.logAt then                                             -- a list heard before: compare
            -- QUEST-13t (11-29: "was also trying to share quests i was already on so it wasn't aware of that"): her hello
            -- says how many quests her log and finished list hold; a count ours does not match (a part lost on the way, a
            -- change missed) asks her lists again
            local held = 0
            for _ in pairs(p.log or {}) do held = held + 1 end
            local off = (p.logN and p.logN ~= held) or (p.doneN and p.doneN ~= #(p.done or {}))
            if off and now() - (S.rechecked or -1e9) >= PL.RECHECK_EVERY then
                S.rechecked, S.asked = now(), now()
                note('her counts differ from what was heard: asked again')
                if channel() then PL.push('Q	' .. PL.VERSION) end
            end
        end
        PL:announce('heard', 'H')
    elseif kind == 'L' or kind == 'D' then
        local whole = assemble(sender, kind, f[2], tonumber(f[3]) or 1, tonumber(f[4]) or 1, f[5] or '')
        if not whole then return end
        update(sender, function(p)
            if kind == 'L' then
                p.log, p.objs = {}, {}
                for item in (whole .. ','):gmatch('([^,]*),') do
                    local qid, st, objs = item:match('^(%d+)(%a)%+?(%d*)$')
                    if qid then
                        p.log[tonumber(qid)] = st
                        if objs and objs ~= '' then                                       -- JOURNEY-34d
                            local set = {}
                            for d in objs:gmatch('%d') do set[tonumber(d)] = true end
                            p.objs[tonumber(qid)] = set
                        end
                    end
                end
                p.logAt = clock()
            else
                p.done = {}
                for qid in whole:gmatch('(%d+)') do p.done[#p.done + 1] = tonumber(qid) end
                p.doneAt = clock()
            end
        end)
        PL:announce('heard', kind)
    elseif kind == 'O' then                                                             -- JOURNEY-34e
        local whole = assemble(sender, kind, f[2], tonumber(f[3]) or 1, tonumber(f[4]) or 1, f[5] or '')
        if not whole then return end
        update(sender, function(p)
            p.counts = {}
            for item in (whole .. ','):gmatch('([^,]*),') do
                local qid, rest = item:match('^(%d+):(.*)$')
                if qid then
                    local c = {}
                    for i, have, need in rest:gmatch('(%d)=(%d+)/(%d+)') do
                        c[tonumber(i)] = {have = tonumber(have), need = tonumber(need)}
                    end
                    p.counts[tonumber(qid)] = c
                end
            end
            p.countsAt = clock()
        end)
        PL:announce('heard', kind)
    elseif kind == 'R' then                                                             -- QUEST-13m
        update(sender, function(p)
            p.ready = {ready = f[2] == '1', left = tonumber(f[3]) or 0, next = (f[4] or '') ~= '' and dec(f[4]) or nil,
                       atMeet = f[5] == '1', phase = (f[6] or '') ~= '' and f[6] or nil, at = clock()}
        end)
        PL:announce('heard', 'R')
    elseif kind == 'P' then                                                             -- Q-MAP-12
        S.pos[tostring(plain(sender))] = {map = tonumber(f[2]), x = tonumber(f[3]), y = tonumber(f[4]),
                                          moving = f[5] == '1', at = now()}
        PL:announce('heard', 'P')
    elseif kind == 'I' then                                                             -- a journey's header
        S.heads[tostring(plain(sender)) .. '|' .. tostring(f[2])] = {rev = f[2], stamp = tonumber(f[3]), interim = f[4] == '1',
            low = dec(f[5] or ''), high = dec(f[6] or ''), to = tonumber(f[7]), n = tonumber(f[8]) or 0}
    elseif kind == 'J' then
        local whole = assemble(sender, kind, f[2], tonumber(f[3]) or 1, tonumber(f[4]) or 1, f[5] or '')
        if not whole then return end
        local head = S.heads[tostring(plain(sender)) .. '|' .. tostring(f[2])] or {}
        local steps = {}
        for item in (whole .. ','):gmatch('([^,]*),') do
            local st = item ~= '' and PL.parseStep(item)
            if st then steps[#steps + 1] = st end
        end
        update(sender, function(p)
            p.journey = {stamp = head.stamp, interim = head.interim, low = head.low, high = head.high, to = head.to,
                         steps = steps, at = clock()}
        end)
        note('journey heard: ' .. #steps .. ' steps' .. (head.interim and ' (the leader\'s own until the app plans)' or ''))
        PL:announce('journey', head.stamp, head.interim)
    elseif kind == 'G' then                                                             -- JOURNEY-08a
        local name = dec(f[2] or '')
        note('dungeon pick heard: ' .. (name ~= '' and name or 'stopped'))
        PL:announce('go', name ~= '' and {name = name, map = tonumber(f[3]), x = tonumber(f[4]), y = tonumber(f[5]),
                                          age = tonumber(f[6]) or 0} or false, plain(sender))
    elseif kind == 'S' then                                                             -- QUEST-13z
        note('a share refused by the game: ' .. dec(f[2] or '') .. ' (' .. tostring(f[3]) .. ')')
        PL:announce('shareRefused', dec(f[2] or ''), f[3])
    elseif kind == 'A' then                                                             -- AH-36a
        local market, at = dec(f[2] or ''), tonumber(f[3])
        if market ~= '' and at then
            note('house scan ' .. tostring(f[4]) .. ' by ' .. tostring(plain(sender)))
            PL:announce('scan', market, at, f[4], plain(sender))
        end
    elseif kind == 'F' then                                                             -- QUEST-40
        note('level a friend: ' .. tostring(f[2]) .. (f[3] and (' ' .. dec(f[3])) or ''))
        PL:announce('friend', f[2], plain(sender), f[3] and dec(f[3]) or nil)
    elseif kind == 'Q' then
        note('asked for everything by ' .. tostring(plain(sender)))
        PL.sendAll()
        PL:announce('asked')
    end
end

-- JOURNEY-08a: the dungeon picked for both (its name, where the pick was made, how long ago), or its end (no name).
function PL.sendGo(g)
    if not (PL.current() and channel()) then return end
    if type(g) ~= 'table' then PL.push('G\t'); return end
    PL.push(table.concat({'G', enc(g.name), tostring(g.map or ''), string.format('%.4f', tonumber(g.x) or 0),
        string.format('%.4f', tonumber(g.y) or 0), tostring(math.max(0, math.floor(FS.game.time() - (g.at or FS.game.time()))))}, '\t'))
end
PL:answer('sendGo', function(g) PL.sendGo(g); return true end)

-- QUEST-13z: his game refused a share of the partner's (its own words, the quest's title and why): her copy is told, so
-- the share stops being offered there.
function PL.sendRefused(title, kind)
    PL.push('S\t' .. enc(title) .. '\t' .. tostring(kind or 'refused'), true)
end
PL:answer('sendRefused', function(title, kind) PL.sendRefused(title, kind); return true end)

-- AH-36a (12-05: "you need to send a message faster for full scanning of the auction house because i started and finished
-- scanning i just haven't done the first reload yet and lenna had no idea i had already scanned the auction house"): a
-- full scan started or ended by his copy is told to the partner's copy at once over the party line, so it counts as the
-- house's newest scan there (no scan of hers, the house's 15 minutes kept); its prices still come through the reloads.
function PL.sendScan(market, at, how)
    if not (PL.current() and channel() and market and tonumber(at)) then return end
    PL.push(table.concat({'A', enc(market), tostring(math.floor(tonumber(at))), tostring(how or 'done')}, '\t'), true)
end
PL:answer('sendScan', function(market, at, how) PL.sendScan(market, at, how); return true end)

-- QUEST-40: Level a friend's word to the partner's copy: 'lead' (you follow me), 'end', 'follow' (follow me now), 'ask'
-- (are you following?), and the follower's answers 'following', 'stopped', 'blocked' (the game wants her press). Each is
-- sent as it is (never replaced by a newer one waiting). QUEST-40g: 'fly' carries the flight he took (its node's name).
function PL.sendFriend(what, arg)
    if not (PL.current() and channel()) then return end
    PL.push('F	' .. tostring(what) .. (arg ~= nil and ('	' .. enc(arg)) or ''), true)
end
PL:answer('sendFriend', function(what, arg) PL.sendFriend(what, arg); return true end)

-- He left the party, or the partner did: forgotten (QUEST-13a, 13k).
function PL.forget(why)
    local s = mine()
    local cur = PL.current()
    if not cur then return end
    note('partner gone (' .. tostring(why) .. '): ' .. tostring(cur.name))
    s.partner = nil
    S.bufs, S.heads, S.pos = {}, {}, {}
    PL:announce('left', cur.name)
end
function PL.roster()
    local cur = PL.current()
    if cur and (not channel() or not PL.inParty(cur.name)) then PL.forget('left the party'); return end
    if channel() then PL.hello(); PL.ask() end
end

---------------------------------------------------------------------------------------------- the copy that leads
-- QUEST-13i (12-07, his word: "leader always plans"): the party leader's copy leads; no leader known, the name first in
-- order. Was (11-24, "3. yes"): the copy with more measured play, the leader's only on a level.
function PL.leads()
    local p = PL.current()
    if FS.game.isLeader() then return true, 'the party leader' end
    if not p then return false, 'no partner' end
    for _, m in ipairs(rosterNames()) do if m.leader then return false, 'the party leader' end end
    if p.leader then return false, 'the party leader' end
    return tostring(FS.game.name()) < tostring(p.name), 'the name first in order'
end

-- The partner as Quest data's offeredTo reads a character: level, race, class, finished and in the log. Made again only
-- when something was heard (a read-only answer: its sets are shared with whoever asks).
local whoMade
-- QUEST-13v (12-02, Darkshire: Lenna's copy never offered to share Crime and Punishment with Farstride, "lenna has it but
-- theres nothing on her todo to share it with me": both are race 95, one of Forever's own, which the quest data's Alliance
-- list leaves out; his own copy counts a list on a quest he finished or holds as his, JOURNEY-17d, hers did not): the
-- partner's race lists worked out the same way, from the quests the link told.
function PL.racesOf(raceId, done, inLog)
    local set = {}
    if not raceId then return set end
    local seen = {}
    local function look(id)
        local q = FS.ask('Quest data', 'quest', id)
        local ra = q and tonumber(q.ra) or 0
        if ra ~= 0 and not seen[ra] then
            if FS.ask('Quest data', 'fits', id, raceId, nil) == false then set[ra] = true; seen[ra] = true end
        end
    end
    for id in pairs(done or {}) do look(id) end
    for id in pairs(inLog or {}) do look(id) end
    return set
end
function PL.who()
    local p = PL.current()
    if not p then return nil end
    if whoMade and whoMade.rev == S.rev and whoMade.name == p.name then return whoMade.who end
    local inLog, done, log = {}, {}, {}
    for qid, st in pairs(p.log or {}) do
        qid = tonumber(qid)
        if qid and st ~= 'f' then inLog[qid] = true; log[qid] = {complete = st == 'c', noShare = st == 'u' or nil} end
    end
    for _, qid in ipairs(p.done or {}) do if tonumber(qid) then done[tonumber(qid)] = true end end
    local w = {level = p.level or 1, xp = p.xp, xpMax = p.xpMax, raceId = p.raceId, classId = p.classId, class = p.class,
               side = FS.game.side(), done = done, inLog = inLog, log = log, key = p.key, name = p.name,
               objs = p.objs or {},                                                                -- JOURNEY-34d
               ras = PL.racesOf(tonumber(p.raceId), done, inLog)}                               -- QUEST-13v
    whoMade = {rev = S.rev, name = p.name, who = w}
    return w
end

-- Q-MAP-12: where the partner stands: the game's own reading of the party member, else what its copy told (good for
-- PL.POS_FRESH seconds while it moved, until the next while it stands), and the yards from him.
function PL.partnerAt()
    local p = PL.current()
    if not p then return nil end
    local _, unit = PL.inParty(p.name)
    local place = unit and FS.game.unitPlace(unit)
    if not place then
        local h = S.pos[tostring(p.name)] or S.pos[tostring(plain(p.name):match('^(%S+)'))]
        if h and h.map and h.x and (not h.moving or now() - h.at <= PL.POS_FRESH) then
            place = {map = h.map, x = h.x, y = h.y}
        end
    end
    if not place then return nil end
    return place, FS.ask('Travel', 'yards', place)
end

-- OTHER-11z (12-05, her debug: her game says "started moving" and "stopped moving" in one frame 50 to 75 times a second,
-- standing or following, and each stop was told): at most one spot a second, a stop inside it told when the second is
-- up; a spot where the last was told is told as standing, and once.
local stopSoon = false
local function sendPos(moving)
    if not (PL.current() and channel()) then return end
    local wait = S.posAt + PL.POS_EVERY - now()
    if wait > 0 then
        if not moving and not stopSoon then
            stopSoon = true
            PL:after(wait, function() stopSoon = false; sendPos(false) end, 'spot')
        end
        return
    end
    local here = FS.ask('Travel', 'here')
    if not (here and here.map and here.x and not here.instance) then return end
    local xy = table.concat({here.map, string.format('%.2f', here.x), string.format('%.2f', here.y)}, '\t')
    if xy == S.posXY then
        if S.posStill then return end
        moving = false
    end
    S.posAt, S.posXY, S.posStill = now(), xy, not moving
    PL.push('P\t' .. xy .. '\t' .. (moving and '1' or '0'))
end

-- QUEST-13m: his readiness to leave town, as Party gives it: told when it changes (at most every 2 s; the same again after
-- 30 s), the last word kept for when the wait is over.
local readySent, readyAt, readyLater = nil, -1e9, nil
local function sendReady(info)
    if not (info and PL.current() and channel()) then return end
    local msg = table.concat({'R', info.ready and '1' or '0', tostring(info.left or 0),
        enc(tostring(info.next or ''):sub(1, 60)), info.atMeet and '1' or '0', tostring(info.phase or '')}, '\t')
    local t = now()
    if msg == readySent and t - readyAt < PL.READY_AGAIN then return end
    if t - readyAt < PL.READY_EVERY then
        if not readyLater then
            readyLater = info
            PL:after(PL.READY_EVERY - (t - readyAt) + 0.05, function()
                local i = readyLater
                readyLater = nil
                sendReady(i)
            end, 'ready')
        else
            readyLater = info
        end
        return
    end
    readySent, readyAt = msg, t
    PL.push(msg)
end

-- The journey for two (or the leader's own until the app has planned it), as the leading copy's Party gives it: told
-- once for each journey, again when the partner asks or joins. {stamp, interim, low, high, to, steps}.
local journeySent
function PL.sendJourney(j, force)
    if not (type(j) == 'table' and type(j.steps) == 'table' and PL.current() and channel()) then return end
    local key = table.concat({tostring(j.stamp), tostring(j.interim), tostring(j.low), tostring(j.high)}, '|')
    if not force and key == journeySent then return end
    journeySent = key
    local items = {}
    for i, s in ipairs(j.steps) do
        if i > PL.STEPS_MAX then break end
        items[#items + 1] = PL.stepItem(s)
    end
    local rev = nextRev()
    PL.push(table.concat({'I', rev, tostring(j.stamp or 0), j.interim and '1' or '0', enc(j.low or ''), enc(j.high or ''),
        tostring(j.to or ''), tostring(#items)}, '\t'))
    PL.sendList('J', rev, items)
    note('journey told: ' .. #items .. ' steps')
end

------------------------------------------------------------------------------------------------------------- asks
local function copy(t, deep)
    if type(t) ~= 'table' then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deep and copy(v, true) or v end
    return out
end
-- The partner in his party now: who it is, its level and where, what it told of leaving town (its log and finished
-- quests are in 'who', its journey in 'journey').
local LISTS = {log = true, done = true, journey = true}
-- OTHER-11ac (12-05, Brightwell and Lenna in Hall of Thanes, Party mode, 0.7.547: 145-160 ms stutters every few seconds, his saved slow frames each "Party | ask steps" 145-160 ms and 625 KB, "its so bad right now": one To do asked it 56 times, each a whole copy
-- of her record, ~5 KB): her record is copied once each time anything is heard or sent (S.rev, as 'who' is made), and
-- every ask until then is given that copy (its askers only read it)
local partnerMade, journeyMade
PL:answer('partner', function()
    local p = PL.current()
    if not p or not PL.inParty(p.name) then return nil end
    if partnerMade and partnerMade.rev == S.rev and partnerMade.p == p then return partnerMade.out end
    local out = {}
    for k, v in pairs(p) do if not LISTS[k] then out[k] = copy(v, true) end end
    partnerMade = {rev = S.rev, p = p, out = out}
    return out
end)
PL:answer('known', function() return copy(PL.current(), true) end)
PL:answer('inParty', function(name) return (PL.inParty(name)) end)
PL:answer('who', function() local p = PL.current(); return p and PL.inParty(p.name) and PL.who() or nil end)
PL:answer('leads', function() return PL.leads() end)
PL:answer('counts', function() local p = PL.current(); return p and PL.inParty(p.name) and p.counts or nil end)   -- 34e
PL:answer('measured', PL.measured)
PL:answer('partnerAt', PL.partnerAt)
PL:answer('partnerUnit', function()                                     -- OTHER-02e: the party slot the partner is in
    local p = PL.current()
    if not p then return nil end
    local ok, unit = PL.inParty(p.name)
    return ok and unit or nil
end)
PL:answer('journey', function()                                                       -- OTHER-11ac: as 'partner'
    local p = PL.current()
    if not p then return nil end
    if journeyMade and journeyMade.rev == S.rev and journeyMade.p == p then return journeyMade.out end
    local out = copy(p.journey, true)
    journeyMade = {rev = S.rev, p = p, out = out}
    return out
end)
PL:answer('debug', function()
    local units = {}
    for _, m in ipairs((FS.game.roster())) do units[#units + 1] = {unit = m.unit, read = m.name, leader = m.leader} end
    local leads, why = PL.leads()
    local p = PL.current()
    return {partner = p and {name = p.name, key = p.key, level = p.level, at = p.at, logAt = p.logAt, doneAt = p.doneAt,
            measured = p.measured, ready = p.ready, journey = p.journey and #(p.journey.steps or {})},
            heard = S.heard, sent = S.sent, held = S.held, dropped = S.dropped, queued = #S.queue, log = S.log,
            leads = leads, leadsWhy = why, measured = PL.measured(), channel = channel(), units = units, me = FS.game.name()}
end)

----------------------------------------------------------------------------------------------------------- events
PL:listen('PLAYER_LOGIN', function() FS.game.addonPrefix(PL.PREFIX) end)                        -- Q-OTHER-05
PL:listen('CHAT_MSG_ADDON', function(prefix, text, ch, sender) PL.hear(prefix, text, ch, sender) end)
PL:listen('GROUP_ROSTER_UPDATE', PL.roster)
-- QUEST-13k: logging in alone forgets a partner kept from before; in a group, everything is told and asked for.
PL:listen('PLAYER_ENTERING_WORLD', function()
    if not channel() then PL.forget('not in a group'); return end
    PL.hello(true)
    PL.ask()
end)
PL:listen('Characters.levelUp', function() PL.hello(true) end)
PL:listen('ZONE_CHANGED_NEW_AREA', function() if PL.current() then PL.hello(true) end end)
PL:listen('PLAYER_XP_UPDATE', function() if PL.current() and now() - S.sentHello >= PL.XP_EVERY then PL.hello() end end)
PL:listen('Quests.logChanged', function() if PL.current() then PL.sendLog(); PL.sendCounts() end end)
-- The quests finished are told a moment after a turn-in (the list is read again first).
PL:listen('Quests.turnedIn', function() if PL.current() then PL:after(1, function() PL.sendDone() end, 'done told') end end)
PL:listen('Quests.doneChanged', function() if PL.current() then PL.sendDone() end end)
PL:listen('Travel.moved', function() sendPos(true) end)
PL:listen('PLAYER_STOPPED_MOVING', function() sendPos(false) end)
PL:listen('Party.ready', sendReady)
PL:listen('Party.journey', function(j, force) PL.sendJourney(j, force) end)
