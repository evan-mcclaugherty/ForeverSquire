-- Partner: partner mode (RULES.md QUEST-13, QUEST-13a..f; 11-24: "i want to play my character but then we get our quests
-- mismatched, or i finish some and get ahead and we just want to play together but don't know what to do. Maybe when i'm
-- in a party with another person who has the same addon the addons can talk to each other, compare, find an adventure
-- for us to go on!").
--   * QUEST-13a the link: party addon messages (P.PREFIX), each cut to the game's 255 letters and sent a little apart:
--       H  hello: version, class, race id, class id, level, experience, its bar, map, log revision, quests finished
--       L  the log: revision, part, parts, "id" + o (open) / c (done) / f (failed), comma separated
--       D  the quests finished: revision, part, parts, ids
--       Q  asks for all of it;  A  the adventure the party leader's copy weighed (QUEST-13e)
--     what the partner told is the 'partner' fact; forgotten when he leaves the party.
--   * QUEST-13b..d: the comparison, the 'partnerPlan' fact the rules read (Rules/Quest.lua): the gap and the mode
--     (together, behind, ahead, far), the quests in both logs, his to share, hers he can take.
--   * QUEST-13e: the adventure, weighed for both a little at a time (a coroutine on a ticker, never in a fight).
local _, NS = ...
local G = NS.Game
local P = {}
NS.Partner = P

P.PREFIX = 'AF2P'
P.VERSION = 1
P.CHUNK = 200              -- letters of a list a message (the game takes 255 with the header)
P.GAP_SEND = 0.25          -- seconds between our messages (ours)
P.XP_EVERY = 30            -- QUEST-13a: experience told at most this often (seconds)
P.ASK_EVERY = 10           -- seconds between two asks for everything
P.CATCH = 1.0              -- QUEST-13b: levels apart that make one catch up (ours)
P.TOO_FAR = 5              -- QUEST-13b: levels apart too far to quest together (QUEST-07c's band)
P.STALE = 120              -- QUEST-13h: seconds unheard after which another addon user takes the partner's place (ours)

local S = {queue = {}, sending = false, bufs = {}, sentHello = 0, asked = 0, logKey = nil, doneN = nil, heard = 0, sent = 0,
    log = {}}
P.state = S

local function store() return NS.store end
local function me() return G.charKey() end
local function note(what)
    S.log[#S.log + 1] = {at = G.now(), what = what}
    while #S.log > 30 do table.remove(S.log, 1) end
end

-- A unit's name as G.name reads his own: first, and the second part when it is a surname, not a realm.
function P.unitName(unit)
    local first, last = G.call('UnitName', unit)
    if type(first) ~= 'string' then return nil end
    if type(last) == 'string' and last ~= '' and last ~= G.call('GetRealmName') then return first .. ' ' .. last end
    return first
end
local function plain(name)
    if type(name) ~= 'string' then return nil end
    return (name:gsub('%-.*$', ''))
end
local function sameName(a, b)
    a, b = plain(a), plain(b)
    if not (a and b) then return false end
    return a == b or a:match('^(%S+)') == b or b:match('^(%S+)') == a
end
P.sameName = sameName
function P.isMe(sender)
    return sameName(sender, G.name()) or sameName(sender, (G.call('UnitName', 'player')))
end
-- Whether a name is in his party (or raid) now.
function P.inParty(name)
    if not (name and G.call('IsInGroup')) then return false end
    local raid = G.call('IsInRaid')
    for i = 1, raid and 40 or 4 do
        local n = P.unitName((raid and 'raid' or 'party') .. i)
        if n and sameName(n, name) and not P.isMe(n) then return true end
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- QUEST-13a: sending.
local function channel()
    if G.call('IsInRaid') then return 'RAID' end
    if G.call('IsInGroup') then return 'PARTY' end
    return nil
end
function P.pump()
    if S.sending then return end
    local msg = table.remove(S.queue, 1)
    if not msg then return end
    local ch = channel()
    if ch then
        G.call('C_ChatInfo.SendAddonMessage', P.PREFIX, msg, ch)
        S.sent = S.sent + 1
    end
    S.sending = true
    local function nextOne() S.sending = false; P.pump() end
    if C_Timer and C_Timer.After then C_Timer.After(P.GAP_SEND, nextOne) else nextOne() end
end
function P.push(msg)
    if not channel() then return end
    S.queue[#S.queue + 1] = msg
    P.pump()
end
-- A list cut into parts of at most P.CHUNK letters: "K\trev\ti\tn\tpart".
function P.sendList(kind, rev, items)
    local parts, cur = {}, {}
    local len = 0
    for _, it in ipairs(items) do
        local s = tostring(it)
        if len + #s + 1 > P.CHUNK and #cur > 0 then parts[#parts + 1] = table.concat(cur, ','); cur, len = {}, 0 end
        cur[#cur + 1] = s
        len = len + #s + 1
    end
    parts[#parts + 1] = table.concat(cur, ',')
    for i, part in ipairs(parts) do P.push(kind .. '\t' .. rev .. '\t' .. i .. '\t' .. #parts .. '\t' .. part) end
end

local function myLog()
    local log = store() and store():get('quests', me())
    local items, key = {}, {}
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        local id = tonumber(e.id)
        if id then
            local st = e.failed and 'f' or (e.complete and 'c' or 'o')
            items[#items + 1] = id .. st
        end
    end
    table.sort(items)
    return items, table.concat(items, ',')
end
local function myDone()
    local out = {}
    for id in pairs(NS.QuestsDone and NS.QuestsDone.set() or {}) do out[#out + 1] = id end
    table.sort(out)
    return out
end
function P.hello(force)
    if not channel() then return end
    local now = G.now()
    if not force and now - S.sentHello < 1 then return end
    S.sentHello = now
    local _, cls, classId = G.call('UnitClass', 'player')
    local _, _, raceId = G.call('UnitRace', 'player')
    local here = NS.Pos and NS.Pos.read() or {}
    local _, key = myLog()
    P.push(table.concat({'H', P.VERSION, tostring(cls or ''), tostring(raceId or ''), tostring(classId or ''),
        tostring(G.call('UnitLevel', 'player') or 1), tostring(G.call('UnitXP', 'player') or 0),
        tostring(G.call('UnitXPMax', 'player') or 1), tostring(here.map or 0), tostring(#key),
        tostring(#myDone()), tostring(NS.Pace and NS.Pace.measured and NS.Pace.measured() or 0)}, '\t'))   -- QUEST-13i
end
function P.sendLog(force)
    local items, key = myLog()
    if not force and key == S.logKey then return end
    S.logKey = key
    P.sendList('L', math.floor(G.now()) % 100000, items)
end
function P.sendDone(force)
    local ids = myDone()
    if not force and #ids == S.doneN then return end
    S.doneN = #ids
    P.sendList('D', math.floor(G.now()) % 100000, ids)
end
function P.sendAll()
    P.hello(true); P.sendLog(true); P.sendDone(true)
end
function P.ask()
    if not channel() or G.now() - S.asked < P.ASK_EVERY then return end
    S.asked = G.now()
    P.push('Q\t' .. P.VERSION)
end

---------------------------------------------------------------------------------------------------
-- QUEST-13a: hearing.
function P.current()
    local p = store() and store():get('partner', me())
    return type(p) == 'table' and p.name and p or nil
end
local function update(sender, fn)
    local s = store()
    if not s then return end
    local p = s:get('partner', me())
    if type(p) == 'table' and p.name and not sameName(p.name, sender) then                  -- QUEST-13h
        note('partner changed: ' .. tostring(p.name) .. ' -> ' .. tostring(plain(sender)))
        s:forget('partnerPlan', me())
    end
    p = (type(p) == 'table' and sameName(p.name, sender)) and NS.U.copy(p) or {name = plain(sender), log = {}, done = {}}
    fn(p)
    p.at = G.now()
    s:set('partner', me(), p)
    P.soon()
end
local function assemble(sender, kind, rev, i, n, part)
    local key = plain(sender) .. '|' .. kind
    local b = S.bufs[key]
    if not b or b.rev ~= rev then b = {rev = rev, n = n, parts = {}, got = 0}; S.bufs[key] = b end
    if not b.parts[i] then b.parts[i] = part; b.got = b.got + 1 end
    if b.got < b.n then return nil end
    S.bufs[key] = nil
    return table.concat(b.parts, ',')
end
function P.hear(prefix, text, ch, sender)
    if prefix ~= P.PREFIX or type(text) ~= 'string' or not sender then return end
    if ch ~= 'PARTY' and ch ~= 'RAID' then return end
    if P.isMe(sender) then return end                                        -- our own, echoed (Q-OTHER-05)
    local cur = P.current()
    -- partner mode is for two; QUEST-13h (11-24): a partner unheard for P.STALE gives way (a switched character)
    if cur and not sameName(cur.name, sender) and P.inParty(cur.name)
        and G.now() - (tonumber(cur.at) or 0) < P.STALE then return end
    S.heard = S.heard + 1
    local f = {}
    for x in (text .. '\t'):gmatch('([^\t]*)\t') do f[#f + 1] = x end
    local kind = f[1]
    if kind == 'H' then
        local fresh = not cur or not sameName(cur.name, sender)
        update(sender, function(p)
            local function id(x) x = tonumber(x); return (x and x > 0) and x or nil end             -- none told: unknown
            p.ver, p.class, p.raceId, p.classId = tonumber(f[2]), f[3], id(f[4]), id(f[5])
            p.level, p.xp, p.xpMax, p.map = tonumber(f[6]) or 1, tonumber(f[7]) or 0, tonumber(f[8]) or 1, tonumber(f[9])
            p.doneN = tonumber(f[11])
            p.measured = tonumber(f[12])                                                -- QUEST-13i
        end)
        if fresh then note('partner found: ' .. tostring(plain(sender))); P.sendAll() end
    elseif kind == 'L' or kind == 'D' then
        local whole = assemble(sender, kind, f[2], tonumber(f[3]) or 1, tonumber(f[4]) or 1, f[5] or '')
        if not whole then return end
        update(sender, function(p)
            if kind == 'L' then
                p.log = {}
                for id, st in whole:gmatch('(%d+)(%a)') do p.log[tonumber(id)] = st end
            else
                p.done = {}
                for id in whole:gmatch('(%d+)') do p.done[#p.done + 1] = tonumber(id) end
            end
        end)
    elseif kind == 'R' then                                                          -- QUEST-13m
        update(sender, function(p)
            p.ready = {ready = f[2] == '1', left = tonumber(f[3]) or 0, next = f[4] ~= '' and f[4] or nil,
                atMeet = f[5] == '1', at = G.now()}
        end)
    elseif kind == 'C' then                                                          -- QUEST-13q: her catch-up rows
        local whole = assemble(sender, kind, f[2], tonumber(f[3]) or 1, tonumber(f[4]) or 1, f[5] or '')
        if not whole then return end
        local T = NS.Together
        local rows = T and T.parseCatch and T.parseCatch(whole) or {}
        update(sender, function(p) p.catch = {rows = rows, at = G.now()} end)
        if T and T.caught then pcall(T.caught, rows) end
    elseif kind == 'Q' then
        note('asked for everything by ' .. tostring(plain(sender)))
        P.sendAll()
    elseif kind == 'A' then
        update(sender, function(p)
            p.adventure = {map = tonumber(f[2]), x = tonumber(f[3]), y = tonumber(f[4]), giver = f[5], quests = tonumber(f[6]),
                perHour = tonumber(f[7]), new = f[8] == '1' or nil, name = f[9], here = tonumber(f[10]), at = G.now()}
        end)
    end
end
-- He left the party: forgotten (QUEST-13a).
function P.roster()
    local cur = P.current()
    if cur and not P.inParty(cur.name) then
        note('partner left: ' .. tostring(cur.name))
        store():forget('partner', me())
        store():forget('partnerPlan', me())
        S.bufs = {}
        return
    end
    if G.call('IsInGroup') then P.hello(true); P.ask() end
end

---------------------------------------------------------------------------------------------------
-- QUEST-13b..d: the comparison.
local function setOf(list) local s = {}; for _, id in ipairs(list or {}) do s[id] = true end; return s end
-- The partner as QD.available's who.
function P.who(p)
    p = p or P.current()
    if not p then return nil end
    local inLog = {}
    for id in pairs(p.log or {}) do inLog[tonumber(id) or id] = true end
    return {level = p.level or 1, raceId = p.raceId, classId = p.classId, done = setOf(p.done), inLog = inLog}
end
local function inBand(q, level)
    local R = NS.QuestRoute
    local below, above = R and R.GREY_GAP or 6, R and R.ABOVE_MAX or 0
    return level - (q.l or level) < below and (q.l or level) - level <= above
end
P.inBand = inBand
-- Whether she can do a quest with him: in her log, or open to her now and in her band.
function P.canTake(q, pw)
    if not (q and pw) then return false end
    if pw.inLog[q.id] then return true end
    local w = {}
    for k, v in pairs(pw) do w[k] = v end
    w.inLog = {}
    return NS.QData.available(q, w) == true and inBand(q, pw.level)
end
-- The gap: her level and part of one, less his.
function P.gap(p)
    local mine = (tonumber(G.call('UnitLevel', 'player')) or 1) + (tonumber(G.call('UnitXP', 'player')) or 0)
        / math.max(1, tonumber(G.call('UnitXPMax', 'player')) or 1)
    local hers = (p.level or 1) + (p.xp or 0) / math.max(1, p.xpMax or 1)
    return hers - mine
end
function P.modeOf(gap)
    if math.abs(gap) >= P.TOO_FAR then return 'far' end
    if gap >= P.CATCH then return 'behind' end
    if gap <= -P.CATCH then return 'ahead' end
    return 'together'
end
function P.compute()
    local s = store()
    local p = P.current()
    if not (s and p and NS.QData and NS.QData.loaded()) then return nil end
    local QD = NS.QData
    local gap = P.gap(p)
    local pw = P.who(p)
    local myWho = NS.Find and NS.Find.who and NS.Find.who() or {level = 1, done = {}, inLog = {}}
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local out = {name = p.name, gap = math.floor(gap * 10 + 0.5) / 10, mode = P.modeOf(gap), shared = {}, solo = {},
        share = {}, theirs = {}, at = G.now(), linkAt = p.at}
    local log = s:get('quests', me())
    for _, e in ipairs(type(log) == 'table' and log.quests or {}) do
        local id = tonumber(e.id)
        local q = id and QD.quest(id)
        if id and not e.failed then
            if p.log[id] then out.shared[id] = true
            -- QUEST-13p (11-25: "Sharing a quest did not work": The Glowing Shard, started from an item): only one the game
            -- says can be shared
            elseif q and not e.complete and P.canTake(q, pw) and G.call('C_QuestLog.IsPushableQuest', id) ~= false then
                out.share[#out.share + 1] = {id = id, title = q.n or e.title}
            else out.solo[id] = true end
        end
    end
    local npcs = NS.QuestieData and NS.QuestieData.npcs or {}
    for id, st in pairs(p.log or {}) do
        id = tonumber(id)
        local q = id and QD.quest(id)
        if q and st ~= 'f' and not myWho.inLog[id] and QD.available(q, myWho) and inBand(q, level) then
            local giver
            for _, npc in ipairs(q.sn or {}) do
                local row = npcs[npc]
                if row and row[4] and (row[5] or -1) >= 0 then
                    giver = {npc = npc, name = row[1], place = {map = row[4], x = row[5] / 100, y = row[6] / 100}}
                    break
                end
            end
            out.theirs[#out.theirs + 1] = {id = id, title = q.n, npc = giver and giver.npc, giver = giver and giver.name,
                place = giver and giver.place}
        end
    end
    table.sort(out.share, function(a, b) return a.id < b.id end)
    table.sort(out.theirs, function(a, b) return a.id < b.id end)
    local old = s:get('partnerPlan', me())
    out.adventure = P.adventureNow(p, old)
    -- QUEST-13j (his debug 11-24 17:32: 7 of 21 builds started by this, the mailbox's row 15 s late): the times on it never
    -- rebuild the plan; only what the rules read
    if type(old) == 'table' then
        local a, b = NS.U.copy(old), NS.U.copy(out)
        a.at, a.linkAt, b.at, b.linkAt = nil, nil, nil, nil
        if NS.U.deepEqual(a, b) then return old end
    end
    s:set('partnerPlan', me(), out)
    return out
end
-- QUEST-13e: the adventure: the leader's own weighing, else what the leader told.
-- QUEST-13i ("3. yes", 11-24): the addon with more measured play weighs the adventure; level, the party leader's.
function P.leads()
    local p = P.current()
    local mine = NS.Pace and NS.Pace.measured and NS.Pace.measured() or 0
    if p and p.measured and p.measured ~= mine then return mine > p.measured end
    if G.call('UnitIsGroupLeader', 'player') then return true end
    if not p then return false end
    local leaderKnown = false
    local raid = G.call('IsInRaid')
    for i = 1, raid and 40 or 4 do
        if G.call('UnitIsGroupLeader', (raid and 'raid' or 'party') .. i) then leaderKnown = true end
    end
    if leaderKnown then return false end
    return tostring(G.name()) < tostring(p.name)                        -- no leader known: the name first in order
end
function P.adventureNow(p, old)
    if P.leads() then return S.adventure end
    return p.adventure
end

P.pending = false
function P.soon()
    if P.pending then return end
    P.pending = true
    local function run()
        P.pending = false
        local ok, err = pcall(P.compute)
        if not ok then S.err = tostring(err) end
        pcall(P.weighSoon)
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end

---------------------------------------------------------------------------------------------------
-- QUEST-13e: the adventure weighed for both (the leader's copy), a little at a time.
P.SLICE = 10
function P.weighAdventure()
    local QD, Pos, R = NS.QData, NS.Pos, NS.QuestRoute
    local p = P.current()
    if not (p and R and NS.Find) then return nil end
    local pw = P.who(p)
    local level = tonumber(G.call('UnitLevel', 'player')) or 1
    local low = math.min(level, p.level or level)
    local here = Pos and Pos.read() or {}
    local yield = coroutine.yield
    local givers = NS.Find.giversElsewhere(nil, yield)
    local byMap, n = {}, 0
    for _, g in ipairs(givers) do
        for _, q in ipairs(g.quests) do
            if not QD.dungeonOf(q.id) and inBand(q, level) and P.canTake(q, pw) then
                n = n + 1
                if n % P.SLICE == 0 then yield() end
                local mins, xp = R.estimate(q, g.place, low)
                if xp > 0 then
                    local m = byMap[g.map] or {list = {}}
                    m.list[#m.list + 1] = {id = q.id, title = q.n, mins = mins, xp = xp, rate = xp / mins, giver = g.name, place = g.place}
                    byMap[g.map] = m
                end
            end
        end
    end
    -- "a spot we've never been": a map where neither has finished a quest its givers give
    local doneMe, doneHer = NS.QuestsDone and NS.QuestsDone.set() or {}, pw.done
    local visited, k = {}, 0
    for _, row in pairs(NS.QuestieData and NS.QuestieData.npcs or {}) do
        k = k + 1
        if k % 400 == 0 then yield() end
        if row[4] and type(row[8]) == 'table' and not visited[row[4]] then
            for _, id in ipairs(row[8]) do if doneMe[id] or doneHer[id] then visited[row[4]] = true; break end end
        end
    end
    local hereHour = byMap[here.map] and R.hourOf(byMap[here.map].list, 0).perHour or 0
    local locate = NS.Arrow and NS.Arrow.locate or function(x) return x end
    local mePos = locate(here)
    local best
    for map, m in pairs(byMap) do
        if map ~= here.map then
            local h = R.hourOf(m.list, 0)
            local near, nd
            for i = 1, h.quests do
                local d = Pos.distance(mePos, locate(m.list[i].place))
                if d and (not nd or d < nd) then near, nd = m.list[i], d end
            end
            near = near or m.list[1]
            local secs = NS.Route and NS.Route.seconds and NS.Route.seconds({map = near.place.map, x = near.place.x, y = near.place.y})
            if not (type(secs) == 'number' and secs > 0) then
                local bl = locate(near.place)
                secs = (bl.continent and mePos.continent and bl.continent ~= mePos.continent) and R.FAR_CONTINENT or R.FAR_MAP
            end
            h = R.hourOf(m.list, secs / 60)
            if not best or h.perHour > best.perHour then
                local info = G.call('C_Map.GetMapInfo', map)
                best = {map = map, name = type(info) == 'table' and info.name or ('map ' .. tostring(map)), quests = h.quests,
                    perHour = h.perHour, giver = near.giver, x = near.place.x, y = near.place.y, new = not visited[map] or nil,
                    here = hereHour, at = G.now()}
            end
        end
    end
    S.adventure = best
    if best then
        P.push(table.concat({'A', best.map, string.format('%.4f', best.x), string.format('%.4f', best.y), tostring(best.giver or ''),
            best.quests, best.perHour, best.new and '1' or '0', tostring(best.name), hereHour}, '\t'))
    end
    pcall(P.compute)
    return best
end
P.weigh = {key = nil}
function P.weighSoon()
    local p = P.current()
    local plan = store() and store():get('partnerPlan', me())
    if not (p and type(plan) == 'table' and plan.mode == 'together' and P.leads()) or P.weigh.co then return end
    local here = NS.Pos and NS.Pos.read() or {}
    local nd = 0
    for _ in pairs(NS.QuestsDone and NS.QuestsDone.set() or {}) do nd = nd + 1 end
    local key = table.concat({tostring(G.call('UnitLevel', 'player')), tostring(p.level), tostring(here.map), nd, #(p.done or {})}, '|')
    if key == P.weigh.key then return end
    P.weigh.key = key
    P.weigh.co = coroutine.create(P.weighAdventure)
    local t
    local function step()
        local st = P.weigh
        if not st.co then if t then t:Cancel() end; return end
        if G.call('InCombatLockdown') then return end
        local ok, err = coroutine.resume(st.co)
        if not ok then st.co, st.err = nil, tostring(err); if t then t:Cancel() end; return end
        if coroutine.status(st.co) == 'dead' then st.co = nil; if t then t:Cancel() end end
    end
    if C_Timer and C_Timer.NewTicker then t = C_Timer.NewTicker(0.1, step) else
        while P.weigh.co do step() end
    end
end

---------------------------------------------------------------------------------------------------
-- QUEST-13d: sharing a quest (the game's own share, on his press).
function P.share(row)
    local st = row and row.steps and row.steps[1]
    local qid = st and tonumber(st.quest)
    if not qid then return 'nothing', 'No quest to share' end
    local p = P.current()
    local pushable = G.call('C_QuestLog.IsPushableQuest', qid)
    if pushable == false then                                                          -- QUEST-13p
        return 'nothing', tostring(st.questTitle) .. ' cannot be shared (the game will not share this one)'
    end
    G.call('C_QuestLog.SetSelectedQuest', qid)
    local n = G.call('GetNumQuestLogEntries') or 0
    for i = 1, (type(n) == 'number' and n or 0) do
        local _, _, _, header, _, _, _, id = G.call('GetQuestLogTitle', i)
        if not header and tonumber(id) == qid then G.call('SelectQuestLogEntry', i) end
    end
    G.call('QuestLogPushQuest')
    note('shared ' .. qid)
    return 'acting', 'Shared ' .. tostring(st.questTitle) .. ' with ' .. tostring(p and p.name or 'your partner')
end
-- QUEST-13d: a quest in his partner's log (QuestTalk takes it when she shares it).
function P.has(qid)
    local p = P.current()
    return p ~= nil and p.log ~= nil and p.log[tonumber(qid) or -1] ~= nil and P.inParty(p.name) or false
end

function P.debug()
    -- QUEST-13h: the party's names as the game reads them (UnitName's two answers, and ours)
    local units = {}
    for i = 1, 4 do
        local u = 'party' .. i
        local a, b = G.call('UnitName', u)
        if a then units[#units + 1] = {unit = u, first = tostring(a), second = b and tostring(b) or nil, read = P.unitName(u)} end
    end
    return {partner = P.current(), plan = store() and store():get('partnerPlan', me()), heard = S.heard, sent = S.sent,
        log = S.log, err = S.err, weighErr = P.weigh.err, leads = P.leads(), inGroup = G.call('IsInGroup') and true or false,
        units = units, me = G.name()}
end

G.on('CHAT_MSG_ADDON', function(_, prefix, text, ch, sender) pcall(P.hear, prefix, text, ch, sender) end)
G.on('PLAYER_LOGIN', function()
    G.call('C_ChatInfo.RegisterAddonMessagePrefix', P.PREFIX)
end)
G.on('GROUP_ROSTER_UPDATE', function() pcall(P.roster) end)
G.on('PLAYER_ENTERING_WORLD', function() if G.call('IsInGroup') then pcall(P.hello, true); pcall(P.ask) end end)
-- QUEST-13k (11-24: "it thinks i'm with Lenna in a group but i am not"): a partner not in his party is forgotten at login
-- and on a look each minute, not only when the party changes (logging in alone changes nothing)
P.LOOK_EVERY = 60
function P.lookParty()
    local cur = P.current()
    if cur and not G.call('IsInGroup') then pcall(P.roster) end
end
G.on('PLAYER_LOGIN', function()
    if C_Timer and C_Timer.After then C_Timer.After(5, function() pcall(P.lookParty) end) end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(P.LOOK_EVERY, function() pcall(P.lookParty) end) end
end)
G.on('PLAYER_LEVEL_UP', function() pcall(P.hello, true); P.soon() end)
G.on('ZONE_CHANGED_NEW_AREA', function() pcall(P.hello, true) end)
G.on('PLAYER_XP_UPDATE', function()
    if G.now() - S.sentHello >= P.XP_EVERY then pcall(P.hello) end
end)
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind)
        if not P.current() then return end
        if kind == 'quests' then pcall(P.sendLog); P.soon() end
    end)
end)
-- The quests finished are no fact (Game/QuestsDone.lua keeps them): told after a turn-in
G.on('QUEST_TURNED_IN', function()
    if not P.current() then return end
    local function later() pcall(P.sendDone); P.soon() end
    if C_Timer and C_Timer.After then C_Timer.After(1, later) else later() end
end)
