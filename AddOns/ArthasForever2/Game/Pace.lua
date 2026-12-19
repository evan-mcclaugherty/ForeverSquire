-- Pace: the pace log (RULES.md QUEST-04..04f, 11-24). The quest router is to decide by experience per hour of his own
-- play, never a guess about the game ("quests MY current level take substantially longer to kill which may or may not
-- reduce the amount of experience per hour we get", 11-23). This measures that play, for each character, from day
-- one, so the numbers are there when the router is:
--   * each fight, in combat to out of it: its seconds, his level, the experience it paid and the kills that paid it, the
--     mobs named by the game's experience lines with the level and elite last seen on his target, mouseover or a
--     nameplate, and the target he started it on (QUEST-04);
--   * the recovery after it: the seconds he stood still below 90% health, mana or pet health (QUEST-04a);
--   * deaths (QUEST-04b); every experience gain filed as a kill's, a quest's or other (QUEST-04c);
--   * each quest's acceptance, objectives done and turn-in in played time (QUEST-04d); the quest log's limit (QUEST-04e).
-- No combat log (Q-SEC-21: Forever forbids an addon to listen to it), and nothing of a fight is read during it: Forever's
-- client can make combat numbers secret then (issecretvalue, as Game/Value.lua found with its damage meter). Kept in
-- ArthasForever2DB.pace[character], apart from the plan's facts, so a fight never rebuilds the plan. Shown nowhere but
-- Send debug for now (QUEST-04f).
local _, NS = ...
local G = NS.Game
local P = {}
NS.Pace = P

P.FIGHTS_KEEP = 1000     -- QUEST-04 (ours)
P.DEATHS_KEEP = 200      -- QUEST-04b (ours)
P.QUESTS_KEEP = 500      -- QUEST-04d (ours)
P.OTHER_KEEP = 100       -- QUEST-04c (ours)
P.READY = 0.9            -- QUEST-04a: health, mana and the pet's health back (ours)
P.REST_CAP = 180         -- QUEST-04a: seconds (ours)
P.REST_TICK = 1
P.AFTER_FIGHT = 2        -- QUEST-04c: seconds after a fight that a gain or a kill line is still its own
P.QUEST_NEAR = 2         -- QUEST-04c: seconds either side of a turn-in
P.PLAYED_TICK = 10       -- QUEST-04d: played time is counted every 10 s, not while the game says he is away
P.SCAN_DELAY = 1
P.TARGET_FRESH = 60      -- the target he had up to a minute before a fight is the one he started it on
P.MOBS_KEEP = 300        -- mobs seen this session, by name

local function secret(v)
    local f = rawget(_G, 'issecretvalue')
    return type(f) == 'function' and f(v) and true or false
end
local function num(v) if type(v) == 'number' and not secret(v) then return v end end
local function str(v) if type(v) == 'string' and not secret(v) and v ~= '' then return v end end
local function push(list, rec, max)
    list[#list + 1] = rec
    while #list > max do table.remove(list, 1) end
end
local function round(x, n) local m = 10 ^ (n or 0); return math.floor(x * m + 0.5) / m end
local function myLevel() return num(G.call('UnitLevel', 'player')) end

-- This character's log: {fights = {...}, deaths = {...}, other = {...}, quests = {[quest id] = {...}}, played = s}.
function P.db(char)
    if type(ArthasForever2DB) ~= 'table' then return nil end
    if type(ArthasForever2DB.pace) ~= 'table' then ArthasForever2DB.pace = {} end
    local k = char or G.charKey()
    local d = ArthasForever2DB.pace[k]
    if type(d) ~= 'table' then d = {}; ArthasForever2DB.pace[k] = d end
    for _, f in ipairs({'fights', 'deaths', 'other', 'quests'}) do
        if type(d[f]) ~= 'table' then d[f] = {} end
    end
    d.played = tonumber(d.played) or 0
    return d
end

---------------------------------------------------------------------------------------------------
-- Mobs: the level and elite of each mob name, as last seen on a unit he can attack (never read in a fight: secret).
P.mobs, P.mobCount = {}, 0
function P.noteUnit(unit)
    if not G.call('UnitExists', unit) or G.call('UnitIsPlayer', unit) then return nil end
    if not G.call('UnitCanAttack', 'player', unit) then return nil end
    local name, lvl = str(G.call('UnitName', unit)), num(G.call('UnitLevel', unit))
    if not name or not lvl then return nil end
    local cls = str(G.call('UnitClassification', unit))
    if not P.mobs[name] then
        P.mobCount = P.mobCount + 1
        if P.mobCount > P.MOBS_KEEP then P.mobs, P.mobCount = {}, 1 end
    end
    P.mobs[name] = {lvl = lvl, elite = (cls == 'elite' or cls == 'rareelite' or cls == 'worldboss') or nil}
    return name
end
-- "Kobold Vermin:3", "Defias Pillager:16e" (elite), "Name:?" (never seen).
function P.tag(name)
    local m = P.mobs[name]
    return name .. ':' .. (m and m.lvl or '?') .. ((m and m.elite) and 'e' or '')
end
function P.targetChanged()
    local name = P.noteUnit('target')
    P.lastTarget = name and {tag = P.tag(name), at = G.clock()} or nil
end

---------------------------------------------------------------------------------------------------
-- Fights (QUEST-04): {t = when, d = seconds, lv = his level, x = experience, k = kills that paid it, m = {tags},
-- tg = the target he started on, rb = the rested bonus in it, r = seconds stood still recovering after (QUEST-04a),
-- rn = 1 when the next fight came before he was back, dd = 1 when he died in it}.
-- QUEST-13g ("do 3.", 11-24): a fight in a group is marked g = 1, and wp = 1 when his linked partner is in it.
function P.groupNow()
    if not G.call('IsInGroup') then return nil, nil end
    local st = NS.store
    local p = st and st:get('partner', G.charKey())
    local with = type(p) == 'table' and p.name and NS.Partner and NS.Partner.inParty and NS.Partner.inParty(p.name)
    return 1, with and 1 or nil
end
-- QUEST-13g: the fights a number is measured from: alone (never grouped), or with his partner when asked.
local function counts(f, party)
    if party then return f.wp == 1 end
    return not f.g
end
P.counts = counts

function P.startFight()
    P.endRest('fight')
    local tg = P.lastTarget
    local g, wp = P.groupNow()
    P.fight = {at = G.clock(), t = G.now(), lv = myLevel(), x = 0, k = 0, names = {}, g = g, wp = wp,
        tg = (tg and G.clock() - tg.at <= P.TARGET_FRESH) and tg.tag or nil}
end
function P.endFight()
    local f = P.fight
    if not f then return end
    P.fight = nil
    local d = P.db()
    if not d then return end
    P.noteUnit('target')                                   -- the mob he just killed, read once the fight is over
    local tags = {}
    for i, name in ipairs(f.names) do tags[i] = P.tag(name) end
    local rec = {t = f.t, d = round(G.clock() - f.at, 1), lv = f.lv, x = f.x, k = f.k, m = #tags > 0 and tags or nil,
        tg = f.tg, rb = f.rb, dd = f.died and 1 or nil, g = f.g, wp = f.wp}                 -- QUEST-13g
    push(d.fights, rec, P.FIGHTS_KEEP)
    P.last = {rec = rec, at = G.clock()}
    if not f.died then P.startRest(rec) end
    if P.scanAfterFight then P.scanSoon() end
end

-- The game's experience line for a kill: "Kobold Vermin dies, you gain 45 experience. (+22 exp Rested bonus)".
function P.parseKill(text)
    text = str(text)
    if not text then return nil end
    local fmt = str(rawget(_G, 'COMBATLOG_XPGAIN_FIRSTPERSON'))
    local mid = fmt and fmt:match('^%%s(.-)%%d') or ' dies, you gain '
    if mid == '' then return nil end
    local s = text:find(mid, 1, true)
    if not s or s <= 1 then return nil end
    return text:sub(1, s - 1), tonumber(text:sub(s + #mid):match('^(%d+)')), tonumber(text:match('%(%+?(%d+) exp'))
end
function P.killLine(text)
    local name, _, bonus = P.parseKill(text)
    if not name then return end
    local f = P.fight
    if f then
        f.names[#f.names + 1] = name
        if bonus then f.rb = (f.rb or 0) + bonus end
        return
    end
    local last = P.last and G.clock() - P.last.at <= P.AFTER_FIGHT and P.last.rec
    if last then
        last.m = last.m or {}
        last.m[#last.m + 1] = P.tag(name)
        if bonus then last.rb = (last.rb or 0) + bonus end
    end
end

---------------------------------------------------------------------------------------------------
-- Recovery (QUEST-04a): stood still, below 90% health (or mana for a mana user, or the pet's health).
function P.readyNow()
    local hp, hpMax = num(G.call('UnitHealth', 'player')), num(G.call('UnitHealthMax', 'player'))
    if not (hp and hpMax and hpMax > 0) then return true end            -- unreadable: nothing is counted
    if hp / hpMax < P.READY then return false end
    if num(G.call('UnitPowerType', 'player')) == 0 then
        local mp, mpMax = num(G.call('UnitPower', 'player', 0)), num(G.call('UnitPowerMax', 'player', 0))
        if mp and mpMax and mpMax > 0 and mp / mpMax < P.READY then return false end
    end
    if G.call('UnitExists', 'pet') and not G.call('UnitIsDead', 'pet') then
        local ph, pm = num(G.call('UnitHealth', 'pet')), num(G.call('UnitHealthMax', 'pet'))
        if ph and pm and pm > 0 and ph / pm < P.READY then return false end
    end
    return true
end
function P.stopTicker()
    if P.ticker then pcall(P.ticker.Cancel, P.ticker) end
    P.ticker = nil
end
function P.startRest(rec)
    if G.call('UnitIsDeadOrGhost', 'player') or P.readyNow() then return end
    local now = G.clock()
    P.rest = {rec = rec, at = now, last = now, still = 0}
    if not P.ticker and C_Timer and C_Timer.NewTicker then
        P.ticker = C_Timer.NewTicker(P.REST_TICK, function() pcall(P.restTick) end)
    end
end
function P.restTick()
    local r = P.rest
    if not r then return P.stopTicker() end
    local now = G.clock()
    local dt = now - r.last
    r.last = now
    if (num(G.call('GetUnitSpeed', 'player')) or 0) == 0 and not G.flying() then r.still = r.still + dt end
    if P.readyNow() or now - r.at >= P.REST_CAP or G.call('UnitIsDeadOrGhost', 'player') then P.endRest('ready') end
end
function P.endRest(why)
    local r = P.rest
    if not r then return end
    P.rest = nil
    r.rec.r = round(r.still, 0)
    if why == 'fight' then r.rec.rn = 1 end
    P.stopTicker()
end

---------------------------------------------------------------------------------------------------
-- Deaths (QUEST-04b): {t, lv, m = the fight's mob tags, tg, back = seconds until alive again}.
function P.died()
    local d = P.db()
    if not d then return end
    local f = P.fight
    local rec = {t = G.now(), lv = myLevel(), tg = f and f.tg or nil}
    if f then
        f.died = true
        local tags = {}
        for i, name in ipairs(f.names) do tags[i] = P.tag(name) end
        rec.m = #tags > 0 and tags or nil
    end
    P.endRest('dead')
    P.dead = {rec = rec, at = G.clock()}
    push(d.deaths, rec, P.DEATHS_KEEP)
end
function P.alive()
    if not P.dead or G.call('UnitIsDeadOrGhost', 'player') then return end
    P.dead.rec.back = round(G.clock() - P.dead.at, 0)
    P.dead = nil
end

---------------------------------------------------------------------------------------------------
-- Experience (QUEST-04c): each gain, from the change in his experience bar (a level crossed counted in).
function P.readXp()
    local c, m, l = num(G.call('UnitXP', 'player')), num(G.call('UnitXPMax', 'player')), myLevel()
    if c and m and l then
        local d = P.db()                                   -- QUEST-17e: each level's bar, as the client gives it
        if d and m > 0 then d.xpMax = type(d.xpMax) == 'table' and d.xpMax or {}; d.xpMax[l] = m end
        return {cur = c, max = m, lvl = l}
    end
end
function P.xpGain()
    local now = P.readXp()
    if not now then return end
    local old = P.xp
    if not old then P.xp = now; return end
    local gain
    if now.lvl == old.lvl then
        if now.cur < old.cur then return end               -- the bar reset before the level did: wait for the level
        gain = now.cur - old.cur
    elseif now.lvl == old.lvl + 1 then
        gain = (old.max - old.cur) + now.cur
    end
    P.xp = now
    if gain and gain > 0 then return P.file(gain) end
end
function P.file(gain)
    local d = P.db()
    if not d then return nil end
    local now = G.clock()
    local q = P.turnIn
    if q and not q.filled and now - q.at <= P.QUEST_NEAR then
        q.filled = true
        q.rec.xp = (q.rec.xp or 0) + gain
        return 'quest'
    end
    local f = P.fight or (P.last and now - P.last.at <= P.AFTER_FIGHT and P.last.rec)
    if f then
        f.x = f.x + gain
        f.k = f.k + 1
        return 'kill'
    end
    local rec = {t = G.now(), x = gain, lv = P.xp and P.xp.lvl or nil}
    push(d.other, rec, P.OTHER_KEEP)
    P.lastOther = {rec = rec, at = now}
    return 'other'
end

---------------------------------------------------------------------------------------------------
-- Played time (QUEST-04d): logged in and not away, kept over sessions.
function P.tickPlayed()
    local d = P.db()
    if not d then return end
    local now = G.clock()
    if P.playedAt and not P.away then d.played = d.played + math.max(0, now - P.playedAt) end
    P.playedAt = now
    P.away = G.call('UnitIsAFK', 'player') and true or false
end
function P.playedNow()
    local d = P.db()
    if not d then return 0 end
    local extra = (P.playedAt and not P.away) and math.max(0, G.clock() - P.playedAt) or 0
    return round(d.played + extra, 0)
end

-- Quests (QUEST-04d): [id] = {ql = its level, acc = accepted, done = objectives done, ti = turned in, ab = abandoned
-- (played seconds), accT/tiT = when (server time), lvA/my = his level then, xp = experience measured, xa/ma = the
-- game's own turn-in arguments, rest = the rested pool at the turn-in}.
function P.readLog()
    local out = {}
    local n = num(G.call('C_QuestLog.GetNumQuestLogEntries')) or num(G.call('GetNumQuestLogEntries')) or 0
    for i = 1, n do
        local info = G.call('C_QuestLog.GetInfo', i)
        local title, header, id, lvl, comp
        if type(info) == 'table' then
            title, header, id, lvl = info.title, info.isHeader, info.questID, info.level
        else
            local t, l, _, hd, _, c, _, qid = G.call('GetQuestLogTitle', i)
            title, header, id, lvl, comp = t, hd, qid, l, c
        end
        id = num(id)
        if title and not header and id then
            local done = G.call('C_QuestLog.IsComplete', id)
            if done == nil then done = comp == 1 or comp == true end
            out[id] = {lvl = num(lvl), done = done and true or false}
        end
    end
    return out
end
function P.scanSoon(delay)
    if P.scanPending then return end
    P.scanPending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(delay or P.SCAN_DELAY, function() pcall(P.scan) end)
    else
        pcall(P.scan)
    end
end
function P.scan()
    P.scanPending = false
    if P.fight or G.call('InCombatLockdown') then P.scanAfterFight = true; return end
    P.scanAfterFight = false
    local d = P.db()
    if not d then return end
    local log = P.readLog()
    local first = P.inLog == nil
    local now = P.playedNow()
    for id, q in pairs(log) do
        local rec = d.quests[id]
        local was = P.inLog and P.inLog[id]
        if not first and not was and (not rec or rec.ti or rec.ab) then      -- accepted while we watched
            rec = {ql = q.lvl, acc = now, accT = G.now(), lvA = myLevel()}
            d.quests[id] = rec
        elseif not rec then
            rec = {ql = q.lvl}                                               -- in the log before we watched
            d.quests[id] = rec
        end
        rec.ql = rec.ql or q.lvl
        if q.done and not rec.done and was and not was.done then rec.done = now end
        if not q.done and rec.done and was and was.done then rec.done = nil end   -- an item lost again
    end
    for id in pairs(P.inLog or {}) do
        local rec = d.quests[id]
        if not log[id] and rec and not rec.ti then rec.ab = now end           -- gone with no turn-in: abandoned
    end
    P.inLog = log
    P.trimQuests(d)
end
function P.turnedIn(qid, xpArg, money)
    local d = P.db()
    qid = num(qid)
    if not (d and qid) then return end
    local rec = d.quests[qid]
    if not rec then rec = {}; d.quests[qid] = rec end
    rec.ti, rec.tiT, rec.ab = P.playedNow(), G.now(), nil
    rec.my = (P.xp and P.xp.lvl) or myLevel()
    rec.xa, rec.ma = num(xpArg), num(money)
    rec.rest = num(G.call('GetXPExhaustion'))
    local now = G.clock()
    P.turnIn = {rec = rec, at = now}
    local o = P.lastOther                                   -- a gain that came just before: the client's order is unknown
    if o and not o.taken and now - o.at <= P.QUEST_NEAR then
        o.taken = true
        P.turnIn.filled = true
        rec.xp = (rec.xp or 0) + o.rec.x
        for i = #d.other, 1, -1 do
            if d.other[i] == o.rec then table.remove(d.other, i); break end
        end
    end
    if P.inLog then P.inLog[qid] = nil end
end
function P.trimQuests(d)
    local list = {}
    for id, r in pairs(d.quests) do list[#list + 1] = {id = id, at = r.tiT or r.accT or 0, open = not (r.ti or r.ab)} end
    if #list <= P.QUESTS_KEEP then return end
    table.sort(list, function(a, b)
        if a.open ~= b.open then return not a.open end      -- finished ones go first
        return a.at < b.at
    end)
    for i = 1, #list - P.QUESTS_KEEP do d.quests[list[i].id] = nil end
end

-- QUEST-04e: the quest log's limit, as the client gives it.
function P.readLimits(d)
    local n = num(G.call('C_QuestLog.GetMaxNumQuestsCanAccept')) or num(G.call('C_QuestLog.GetMaxNumQuests'))
        or num(rawget(_G, 'MAX_QUESTLOG_QUESTS'))
    if n then d.logMax = n end
end

function P.login()
    P.xp = P.readXp()
    P.playedAt, P.away = G.clock(), false
    local d = P.db()
    if d then P.readLimits(d) end
    if not P.playTicker and C_Timer and C_Timer.NewTicker then
        P.playTicker = C_Timer.NewTicker(P.PLAYED_TICK, function() pcall(P.tickPlayed) end)
    end
    P.scanSoon(2)
end

---------------------------------------------------------------------------------------------------
-- QUEST-18b: his experience an hour, the gains (kills, turn-ins, the rest) of the last hour over the time they span;
-- nil until 10 minutes of it are known.
P.RATE_WINDOW = 3600
P.RATE_MIN = 600
function P.rate(char)
    local d = P.db(char)
    if not d then return nil end
    local now = G.now()
    local from = now - P.RATE_WINDOW
    local xp, first = 0, nil
    local function take(t, x)
        if t and x and t >= from then
            xp = xp + x
            if not first or t < first then first = t end
        end
    end
    for _, f in ipairs(d.fights) do take(f.t, f.x) end
    for _, o in ipairs(d.other) do take(o.t, o.x) end
    for _, q in pairs(d.quests) do take(q.tiT, q.xp) end
    if not first or now - first < P.RATE_MIN then return nil end
    return math.floor(xp * 3600 / (now - first) + 0.5)
end

-- QUEST-07b: his own pace at a level gap (the mobs' level less his), elite or not, once 5 kills there are known:
-- {secsPerKill, restPerKill, kills}; nil before.
P.PACE_MIN = 5
function P.paceAt(gap, elite, party)
    local d = P.db()
    if not d then return nil end
    local kills, secs, rest = 0, 0, 0
    for _, f in ipairs(d.fights) do
        local g, e = P.gapOf(f)
        if counts(f, party) and g == gap and (e and true or false) == (elite and true or false) and (f.k or 0) > 0 then
            kills, secs, rest = kills + f.k, secs + (f.d or 0), rest + (f.r or 0)
        end
    end
    if kills < P.PACE_MIN then return nil end
    return {secsPerKill = secs / kills, restPerKill = rest / kills, kills = kills}
end
-- QUEST-07b: what his turn-ins paid of QuestieDB's experience at a level gap (his level less the quest's), from two
-- turn-ins on; nil before.
function P.questFactor(gap)
    local d, QD = P.db(), NS.QData
    if not (d and QD and QD.loaded()) then return nil end
    local paid, base, n = 0, 0, 0
    for id, r in pairs(d.quests) do
        if r.xp and r.my and r.ql and (r.my - r.ql) == gap then
            local q = QD.quest(id)
            if q and (q.x or 0) > 0 then paid, base, n = paid + r.xp, base + q.x, n + 1 end
        end
    end
    if n < 2 or base <= 0 then return nil end
    return paid / base
end

---------------------------------------------------------------------------------------------------
-- QUEST-17i (11-24: "do what you think"): what the other PC measured, from the desktop app's world facts:
-- {[pc id] = {q = {[gap] = {p, b, n}}, k = {['lv|gap|e'] = {x, k}}, xm = {[level] = bar}}}, its own left out.
NS.Store.KINDS.paceShared = 'PC id'
function P.shareId()
    local db = type(ArthasForever2DB) == 'table' and ArthasForever2DB or nil
    if not db then return nil end
    if type(db.shareId) ~= 'string' then
        db.shareId = string.format('%08x%04x', math.floor(G.now() or 0) % 4294967296, math.random(0, 65535))
    end
    return db.shareId
end
function P.shared()
    local st = NS.store
    local own = P.shareId()
    local out = {}
    local all = st and st.db and st.db.facts and st.db.facts.paceShared or {}
    for key in pairs(type(all) == 'table' and all or {}) do
        local v, r = st:get('paceShared', key)
        if key ~= own and type(v) == 'table' and r and r.src == 'shared' then out[#out + 1] = v end
    end
    return out
end
local function sharedQ(fn)
    for _, v in ipairs(P.shared()) do
        for g, s in pairs(type(v.q) == 'table' and v.q or {}) do
            g = tonumber(g)
            if g and type(s) == 'table' and tonumber(s.b) and tonumber(s.b) > 0 then fn(g, tonumber(s.p) or 0, tonumber(s.b), tonumber(s.n) or 0) end
        end
    end
end

-- QUEST-17e: measured on any of his characters (the game's rules are the same for each). The pace records of all.
local function allPace()
    local out = {}
    local all = type(ArthasForever2DB) == 'table' and type(ArthasForever2DB.pace) == 'table' and ArthasForever2DB.pace or {}
    for _, d in pairs(all) do if type(d) == 'table' then out[#out + 1] = d end end
    return out
end
-- QUEST-07b: what a turn-in of this quest paid, on any character (the newest measured); nil when none was measured.
function P.questXp(id)
    local best, at
    for _, d in ipairs(allPace()) do
        local r = type(d.quests) == 'table' and d.quests[tonumber(id)]
        if type(r) == 'table' and (tonumber(r.xp) or 0) > 0 and (not at or (r.tiT or 0) > at) then best, at = r.xp, r.tiT or 0 end
    end
    return best
end
-- What a level's bar holds, as the client gave it on any character; nil when no character has been that level.
function P.levelXp(lvl)
    lvl = tonumber(lvl)
    for _, d in ipairs(allPace()) do
        local m = type(d.xpMax) == 'table' and tonumber(d.xpMax[lvl])
        if m and m > 0 then return m end
    end
    for _, v in ipairs(P.shared()) do                                                   -- QUEST-17i
        local xm = type(v.xm) == 'table' and v.xm or {}
        local m = tonumber(xm[lvl]) or tonumber(xm[tostring(lvl)])
        if m and m > 0 then return m end
    end
end
-- The widest gap (his level less the quest's) at which his turn-ins paid full experience: at least P.FULL of
-- QuestieDB's (ours), two turn-ins a gap, below the first gap measured paying less. 0 before any is measured.
P.FULL = 0.95
function P.fullWindow()
    local QD = NS.QData
    if not (QD and QD.loaded()) then return 0 end
    local gaps = {}
    for _, d in ipairs(allPace()) do
        for id, r in pairs(type(d.quests) == 'table' and d.quests or {}) do
            if r.xp and r.my and r.ql then
                local q = QD.quest(id)
                if q and (q.x or 0) > 0 then
                    local g = r.my - r.ql
                    local s = gaps[g] or {paid = 0, base = 0, n = 0}
                    s.paid, s.base, s.n = s.paid + r.xp, s.base + q.x, s.n + 1
                    gaps[g] = s
                end
            end
        end
    end
    sharedQ(function(g, paid, base, n)                                             -- QUEST-17i
        local s = gaps[g] or {paid = 0, base = 0, n = 0}
        s.paid, s.base, s.n = s.paid + paid, s.base + base, s.n + n
        gaps[g] = s
    end)
    local w = 0
    for g = 0, 20 do
        local s = gaps[g]
        if s and s.n >= 2 then
            if s.paid / s.base >= P.FULL then w = g else break end
        end
    end
    return w
end
-- QUEST-07b (11-24, "the rewards for these quest are literally like 100 and 200 experience": level-7 quests priced at
-- QuestieDB's 475 at level 22, that gap never measured): what a quest pays at a gap (his level less the quest's), from
-- every character's turn-ins: 1 inside the full window; else that gap's own once two turn-ins measure it; else the
-- nearest gap measured past it (a quest further under pays no more); else the furthest measured under it; nil when
-- nothing past the full window is measured (not known).
P.FACTOR_AGE = 10
function P.factors()
    local c = P._factors
    if c and G.clock() - c.at < P.FACTOR_AGE then return c.byGap end
    local QD = NS.QData
    local per = {}
    if QD and QD.loaded() then
        for _, d in ipairs(allPace()) do
            for id, r in pairs(type(d.quests) == 'table' and d.quests or {}) do
                if r.xp and r.my and r.ql then
                    local q = QD.quest(id)
                    if q and (q.x or 0) > 0 then
                        local g = r.my - r.ql
                        local s = per[g] or {paid = 0, base = 0, n = 0}
                        s.paid, s.base, s.n = s.paid + r.xp, s.base + q.x, s.n + 1
                        per[g] = s
                    end
                end
            end
        end
    end
    sharedQ(function(g, paid, base, n)                                             -- QUEST-17i
        local s = per[g] or {paid = 0, base = 0, n = 0}
        s.paid, s.base, s.n = s.paid + paid, s.base + base, s.n + n
        per[g] = s
    end)
    local out = {}
    for g, s in pairs(per) do if s.n >= 2 and s.base > 0 then out[g] = s.paid / s.base end end
    P._factors = {at = G.clock(), byGap = out}
    return out
end
function P.factorAt(gap)
    gap = tonumber(gap) or 0
    local f = P.factors()
    if f[gap] then return f[gap] end
    if gap <= P.fullWindow() then return 1 end
    local above, below
    for g, v in pairs(f) do
        if g > gap and (not above or g < above) then above = g end
        if g < gap and g > P.fullWindow() and (not below or g > below) then below = g end
    end
    if above then return f[above] end
    if below then return f[below] end
    return nil
end
-- QUEST-07h (11-24: "yes count the experience from kills ... do specific level mobs drop the same experience or does it
-- depend on my level? elites?"; "2. without rested"): what one kill pays him, measured: every character's fights at his
-- level (the nearest level within 2 measured), at that gap (the mobs' level less his; else the nearest gap measured
-- there), elite apart (an elite never measured counts as a normal kill: never more than measured), the rested bonus
-- taken out; P.PACE_MIN kills at least. nil when nothing is measured near his level.
P.KILL_LEVELS = 2
P._kills = {}
function P.killTable(party)
    local which = party and 'party' or 'alone'                                     -- QUEST-13g: kept apart
    P._kills = P._kills or {}                                                      -- nil clears it
    local c = P._kills[which]
    if c and G.clock() - c.at < P.FACTOR_AGE then return c.t end
    local t = {}
    for _, d in ipairs(allPace()) do
        for _, f in ipairs(type(d.fights) == 'table' and d.fights or {}) do
            local g, e = P.gapOf(f)
            if counts(f, party) and g and f.lv and (f.k or 0) > 0 and (f.x or 0) > 0 then
                local key = f.lv .. '|' .. g .. '|' .. (e and 'e' or 'n')
                local s = t[key] or {x = 0, k = 0, lv = f.lv, g = g, e = e and true or false}
                s.x, s.k = s.x + math.max(0, f.x - (f.rb or 0)), s.k + f.k
                t[key] = s
            end
        end
    end
    if not party then                                                               -- QUEST-17i: alone only
        for _, v in ipairs(P.shared()) do
            for key, s in pairs(type(v.k) == 'table' and v.k or {}) do
                local lv, g, e = tostring(key):match('^(%-?%d+)|(%-?%d+)|([en])$')
                if lv and type(s) == 'table' and (tonumber(s.k) or 0) > 0 then
                    local cur = t[key] or {x = 0, k = 0, lv = tonumber(lv), g = tonumber(g), e = e == 'e'}
                    cur.x, cur.k = cur.x + (tonumber(s.x) or 0), cur.k + tonumber(s.k)
                    t[key] = cur
                end
            end
        end
    end
    P._kills[which] = {at = G.clock(), t = t}
    return t
end

-- QUEST-17i: this PC's own measurements, as the other PC reads them: turn-ins by gap, kills alone, the level bars.
function P.ownSummary()
    local QD = NS.QData
    local q, k, xm, n = {}, {}, {}, 0
    for _, d in ipairs(allPace()) do
        if QD and QD.loaded() then
            for id, r in pairs(type(d.quests) == 'table' and d.quests or {}) do
                if r.xp and r.my and r.ql then
                    local qq = QD.quest(id)
                    if qq and (qq.x or 0) > 0 then
                        local g = tostring(r.my - r.ql)
                        local s = q[g] or {p = 0, b = 0, n = 0}
                        s.p, s.b, s.n = s.p + r.xp, s.b + qq.x, s.n + 1
                        q[g] = s
                        n = n + 1
                    end
                end
            end
        end
        for _, f in ipairs(type(d.fights) == 'table' and d.fights or {}) do
            local g, e = P.gapOf(f)
            if counts(f) and g and f.lv and (f.k or 0) > 0 and (f.x or 0) > 0 then
                local key = f.lv .. '|' .. g .. '|' .. (e and 'e' or 'n')
                local s = k[key] or {x = 0, k = 0}
                s.x, s.k = s.x + math.max(0, f.x - (f.rb or 0)), s.k + f.k
                k[key] = s
                n = n + f.k
            end
        end
        for lvl, m in pairs(type(d.xpMax) == 'table' and d.xpMax or {}) do
            if tonumber(m) and (not xm[tostring(lvl)] or tonumber(m) > xm[tostring(lvl)]) then xm[tostring(lvl)] = tonumber(m) end
        end
    end
    return {v = 1, q = q, k = k, xm = xm, n = n}
end
-- QUEST-13i: how much this PC has measured (turn-ins and kills alone), for who weighs the adventure.
function P.measured()
    local c = P._measured
    if c and G.clock() - c.at < 60 then return c.n end
    local n = P.ownSummary().n
    P._measured = {at = G.clock(), n = n}
    return n
end
P.SHARE_EVERY = 900          -- QUEST-17i: seconds between writing this PC's summary (ours)
function P.writeShared()
    local id, st = P.shareId(), NS.store
    if not (id and st) then return end
    local sum = P.ownSummary()
    if sum.n == 0 and not next(sum.xm) then return end
    st:set('paceShared', id, sum)
end
function P.killXpAt(level, gap, elite, party)
    local t = P.killTable(party)
    local function at(lv, e)
        local exact = t[lv .. '|' .. gap .. '|' .. (e and 'e' or 'n')]
        if exact and exact.k >= P.PACE_MIN then return exact.x / exact.k end
        local best, bd
        for _, s in pairs(t) do
            if s.lv == lv and s.e == (e and true or false) and s.k >= P.PACE_MIN then
                local dd = math.abs(s.g - gap)
                if not bd or dd < bd then best, bd = s, dd end
            end
        end
        return best and best.x / best.k or nil
    end
    for _, e in ipairs(elite and {true, false} or {false}) do
        local v = at(level, e)
        for dl = 1, P.KILL_LEVELS do
            if v then break end
            v = at(level - dl, e) or at(level + dl, e)
        end
        if v then return v end
    end
    return nil
end
-- QUEST-12c: what his rested kills paid over their plain experience (the pace log's rested bonus), every character's;
-- nil until P.PACE_MIN rested kills are measured.
function P.restedFactor()
    local x, plain, k = 0, 0, 0
    for _, d in ipairs(allPace()) do
        for _, f in ipairs(type(d.fights) == 'table' and d.fights or {}) do
            if counts(f) and (f.rb or 0) > 0 and (f.x or 0) > f.rb and (f.k or 0) > 0 then
                x, plain, k = x + f.x, plain + (f.x - f.rb), k + f.k
            end
        end
    end
    if k < P.PACE_MIN or plain <= 0 then return nil end
    return x / plain
end
-- Experience a kill by gap (the mobs' level less his), from every character's fights: {[gap] = xp a kill}, a gap once
-- P.PACE_MIN kills paid there.
function P.killXpByGap()
    local per = {}
    for _, d in ipairs(allPace()) do
        for _, f in ipairs(type(d.fights) == 'table' and d.fights or {}) do
            local g = P.gapOf(f)
            if counts(f) and g and (f.k or 0) > 0 and (f.x or 0) > 0 then
                local s = per[g] or {x = 0, k = 0}
                s.x, s.k = s.x + f.x, s.k + f.k
                per[g] = s
            end
        end
    end
    local out = {}
    for g, s in pairs(per) do if s.k >= P.PACE_MIN then out[g] = s.x / s.k end end
    return out
end

---------------------------------------------------------------------------------------------------
-- QUEST-04f: Send debug's summary. Fights by level gap (the mobs' level less his): how many, kills, seconds a kill,
-- experience a kill, recovery seconds a fight; then the newest records.
function P.gapOf(f)
    local sum, n, elite = 0, 0, false
    for _, tag in ipairs(f.m or (f.tg and {f.tg}) or {}) do
        local lvl, e = tostring(tag):match(':(%-?%d+)(e?)$')
        if lvl then sum, n = sum + tonumber(lvl), n + 1; if e == 'e' then elite = true end end
    end
    if n == 0 or not f.lv then return nil end
    return math.floor(sum / n - f.lv + 0.5), elite
end
local function tail(list, n)
    local out = {}
    for i = math.max(1, #list - n + 1), #list do out[#out + 1] = list[i] end
    return out
end
function P.debug()
    local d = P.db()
    if not d then return nil end
    local gaps = {}
    for _, f in ipairs(d.fights) do
        local g, elite = P.gapOf(f)
        if g then
            local key = (f.wp == 1 and 'partner ' or (f.g and 'group ' or '')) .. (elite and 'elite ' or '')
                .. (g > 0 and '+' or '') .. g                                       -- QUEST-13g: apart
            local s = gaps[key] or {fights = 0, kills = 0, secs = 0, xp = 0, rest = 0, deaths = 0}
            gaps[key] = s
            s.fights, s.kills, s.secs, s.xp = s.fights + 1, s.kills + (f.k or 0), s.secs + (f.d or 0), s.xp + (f.x or 0)
            s.rest, s.deaths = s.rest + (f.r or 0), s.deaths + (f.dd or 0)
        end
    end
    for _, s in pairs(gaps) do
        s.secsPerKill = s.kills > 0 and round(s.secs / s.kills, 1) or nil
        s.xpPerKill = s.kills > 0 and round(s.xp / s.kills, 0) or nil
        s.restPerFight = round(s.rest / s.fights, 1)
    end
    local quests, open = {}, 0
    for id, r in pairs(d.quests) do
        if not (r.ti or r.ab) then open = open + 1 end
        if r.ti or r.ab then quests[#quests + 1] = {id = id, r = r} end
    end
    table.sort(quests, function(a, b) return (a.r.tiT or 0) > (b.r.tiT or 0) end)
    local newestQuests = {}
    for i = 1, math.min(15, #quests) do
        local r = quests[i].r
        newestQuests[i] = {id = quests[i].id, ql = r.ql, lvA = r.lvA, my = r.my, xp = r.xp, xa = r.xa, ma = r.ma, rest = r.rest,
            mins = (r.acc and r.ti) and round((r.ti - r.acc) / 60, 1) or nil,
            toDone = (r.acc and r.done) and round((r.done - r.acc) / 60, 1) or nil, ab = r.ab and true or nil}
    end
    local sq, sk = 0, 0                                                             -- QUEST-17i
    for _, v in ipairs(P.shared()) do
        for _, s in pairs(type(v.q) == 'table' and v.q or {}) do sq = sq + (tonumber(type(s) == 'table' and s.n) or 0) end
        for _, s in pairs(type(v.k) == 'table' and v.k or {}) do sk = sk + (tonumber(type(s) == 'table' and s.k) or 0) end
    end
    return {shared = {pcs = #P.shared(), turnIns = sq, kills = sk}, measured = P.measured(),
        played = d.played, logMax = d.logMax, fights = #d.fights, deaths = #d.deaths, otherGains = #d.other,
        openQuests = open, finishedQuests = #quests, byGap = gaps, newestFights = tail(d.fights, 15),
        newestQuests = newestQuests, newestDeaths = tail(d.deaths, 5), newestOther = tail(d.other, 10)}
end

---------------------------------------------------------------------------------------------------
G.on('PLAYER_LOGIN', function() P.login() end)
G.on('PLAYER_REGEN_DISABLED', function() P.startFight() end)
G.on('PLAYER_REGEN_ENABLED', function() P.endFight() end)
G.on('PLAYER_TARGET_CHANGED', function() P.targetChanged() end)
G.on('UPDATE_MOUSEOVER_UNIT', function() P.noteUnit('mouseover') end)
G.on('NAME_PLATE_UNIT_ADDED', function(_, unit) if type(unit) == 'string' then P.noteUnit(unit) end end)
G.on('CHAT_MSG_COMBAT_XP_GAIN', function(_, text) P.killLine(text) end)
G.on('PLAYER_XP_UPDATE', function() P.xpGain() end)
G.on('PLAYER_LEVEL_UP', function()
    if C_Timer and C_Timer.After then C_Timer.After(0.5, function() pcall(P.xpGain) end) else P.xpGain() end
end)
G.on('QUEST_TURNED_IN', function(_, qid, xp, money) P.turnedIn(qid, xp, money) end)
G.on('QUEST_LOG_UPDATE', function() P.scanSoon() end)
G.on('QUEST_ACCEPTED', function() P.scanSoon() end)
G.on('PLAYER_DEAD', function() P.died() end)
G.on('PLAYER_ALIVE', function() P.alive() end)
G.on('PLAYER_UNGHOST', function() P.alive() end)
G.on('PLAYER_LOGOUT', function() pcall(P.tickPlayed); pcall(P.writeShared) end)
G.on('PLAYER_ENTERING_WORLD', function()                                             -- QUEST-17i
    if P.sharedTicker or not (C_Timer and C_Timer.NewTicker) then return end
    C_Timer.After(30, function() pcall(P.writeShared) end)
    P.sharedTicker = C_Timer.NewTicker(P.SHARE_EVERY, function() pcall(P.writeShared) end)
end)
