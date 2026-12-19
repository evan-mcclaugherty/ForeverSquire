-- ForeverSquire service: Pace (squire/spec/leveling.md; ArthasForever2's Game/Pace.lua, QUEST-04, 04a-d, 28).
-- Measures each character's play so the journey compiler plans on his own numbers, never a guess: fights, kills, the
-- recovery after them, deaths, every experience gain, each quest's times, the played time. ArthasForever2's pace log is
-- carried over and kept in its shape: {fights, deaths, other, quests, played, xpMax, logMax}. No combat log (Q-SEC-21),
-- nothing of a fight read during it (Forever can make its numbers secret), and no timer: the game's own events drive it.
local _, FS = ...
local P = FS.module('Pace', {
    job = 'Measures fights, kills, quests and walks for each character; the journey is planned on them.',
    saved = {version = 1, limit = 3000000},
    -- JOURNEY-11 (11-29): what "easily" means for the fight cap to move up one level (ours, his to tune)
    settings = {
        {key = 'capKills', default = 10, min = 3, max = 100, step = 1,
         words = 'Fight cap: kills at its top level gap before it may move up one'},
        {key = 'capPace', default = 130, min = 100, max = 400, step = 10,
         words = 'Fight cap: easy is a kill there (with the rest after it) in at most this % of one at your own level'},
        {key = 'capDeaths', default = 0, min = 0, max = 10, step = 1,
         words = 'Fight cap: deaths at its top level gap that still count as easy'},
    },
})
P.FIGHTS_KEEP = 1000          -- QUEST-04 (ours)
P.DEATHS_KEEP = 200           -- QUEST-04b (ours)
P.QUESTS_KEEP = 500           -- QUEST-04d (ours)
P.OTHER_KEEP = 100            -- QUEST-04c (ours)
P.READY = 0.9                 -- QUEST-04a: health, mana and the pet's health back (ours)
P.REST_CAP = 180              -- QUEST-04a: seconds (ours)
P.AFTER_FIGHT = 2             -- QUEST-04c: seconds after a fight that a gain or a kill line is still its own
P.QUEST_NEAR = 2              -- QUEST-04c: seconds either side of a turn-in
P.TARGET_FRESH = 60           -- the target he had up to a minute before a fight is the one he started it on
P.MOBS_KEEP = 300             -- mobs seen this session, by name
P.RATE_WINDOW = 3600          -- QUEST-18b
P.RATE_MIN = 600
P.CYCLE_GAP = 120             -- seconds between two kills that still count as one stretch in the field (the prototype's)
P.PACE_MIN = 5                -- QUEST-28: kills measured at a level and gap before they say it pays (ArthasForever2's)
P.CAP_START = 2               -- JOURNEY-11 (11-29): every character's fight cap starts 2 levels over him

local fight, last, rest, dead, turnIn, lastOther, lastTarget, xpNow, inLog
local mobs, mobCount = {}, 0
local sessionStart, awayTotal, awaySince = nil, 0, nil
local restSeq = 0
local poolSeen                -- QUEST-12c: the rested pool as last read
local kills                   -- QUEST-28: {['level|gap|e'] = kills that paid}, every character's, built when asked

local function round(x, n) local m = 10 ^ (n or 0); return math.floor(x * m + 0.5) / m end
local function push(list, rec, max)
    list[#list + 1] = rec
    while #list > max do table.remove(list, 1) end
end

-- This character's log.
function P.db(key)
    local s
    if key and key ~= FS.game.me() then
        local all = P:charsSaved()
        s = all and all[key]
        if type(s) ~= 'table' then return nil end
    else
        s = P:charSaved()
        if not s then return nil end
    end
    for _, f in ipairs({'fights', 'deaths', 'other', 'quests'}) do if type(s[f]) ~= 'table' then s[f] = {} end end
    s.played = tonumber(s.played) or 0
    return s
end

--------------------------------------------------------------------------------------------------------- mobs
local function noteUnit(unit)
    local u = FS.game.mobUnit(unit)
    if not u then return nil end
    if not mobs[u.name] then
        mobCount = mobCount + 1
        if mobCount > P.MOBS_KEEP then mobs, mobCount = {}, 1 end
    end
    mobs[u.name] = {lvl = u.level, elite = u.elite}
    return u.name
end
-- "Kobold Vermin:3", "Defias Pillager:16e" (elite), "Name:?" (never seen).
function P.tag(name)
    local m = mobs[name]
    return name .. ':' .. (m and m.lvl or '?') .. ((m and m.elite) and 'e' or '')
end

----------------------------------------------------------------------------------------------------- recovery
local function endRest(why)
    local r = rest
    if not r then return end
    rest = nil
    local now = FS.game.now()
    if r.stillSince then r.still = r.still + (now - r.stillSince) end
    r.rec.r = round(math.min(r.still, P.REST_CAP), 0)
    if why == 'fight' then r.rec.rn = 1 end
end
local function startRest(rec)
    if FS.game.dead() or FS.game.ready(P.READY) then return end
    local now = FS.game.now()
    rest = {rec = rec, at = now, still = 0, stillSince = now}
    restSeq = restSeq + 1
    local seq = restSeq
    P:after(P.REST_CAP, function() if rest and seq == restSeq then endRest('cap') end end, 'rest cap')
end
local function restCheck()
    if not rest then return end
    if FS.game.ready(P.READY) or FS.game.dead() or FS.game.now() - rest.at >= P.REST_CAP then endRest('ready') end
end

------------------------------------------------------------------------------------------------------- fights
function P.startFight()
    endRest('fight')
    local tg = lastTarget
    -- QUEST-13g: a fight in a group is marked g = 1, and wp = 1 when his linked partner is in it (Party link)
    local partner = FS.game.inGroup() and FS.ask('Party link', 'partner')
    local withPartner = partner and partner.name and FS.ask('Party link', 'inParty', partner.name)
    fight = {at = FS.game.now(), t = FS.game.time(), lv = FS.game.level(), x = 0, k = 0, names = {},
             g = FS.game.inGroup() and 1 or nil, wp = withPartner and 1 or nil,
             tg = (tg and FS.game.now() - tg.at <= P.TARGET_FRESH) and tg.tag or nil}
end
function P.endFight()
    local f = fight
    if not f then return end
    fight = nil
    local d = P.db()
    if not d then return end
    noteUnit('target')                                       -- the mob he just killed, read once the fight is over
    local tags = {}
    for i, name in ipairs(f.names) do tags[i] = P.tag(name) end
    local rec = {t = f.t, d = round(FS.game.now() - f.at, 1), lv = f.lv, x = f.x, k = f.k, m = #tags > 0 and tags or nil,
                 tg = f.tg, rb = f.rb, rp = f.rp, dd = f.died and 1 or nil, g = f.g, wp = f.wp}
    kills = nil
    push(d.fights, rec, P.FIGHTS_KEEP)
    last = {rec = rec, at = FS.game.now()}
    if not f.died then startRest(rec) end
    P:announce('fight', rec)
    P.weighCap()
end

-- The game's experience line for a kill: "Kobold Vermin dies, you gain 45 experience. (+22 exp Rested bonus)".
function P.parseKill(text)
    if type(text) ~= 'string' or text == '' then return nil end
    local mid = FS.game.killLineMiddle()
    if mid == '' then return nil end
    local s = text:find(mid, 1, true)
    if not s or s <= 1 then return nil end
    return text:sub(1, s - 1), tonumber(text:sub(s + #mid):match('^(%d+)')), tonumber(text:match('%(%+?(%d+) exp'))
end
local function killLine(text)
    local name, _, bonus = P.parseKill(text)
    if not name then return end
    if fight then
        fight.names[#fight.names + 1] = name
        if bonus then fight.rb = (fight.rb or 0) + bonus end
        return
    end
    local rec = last and FS.game.now() - last.at <= P.AFTER_FIGHT and last.rec
    if rec then
        rec.m = rec.m or {}
        rec.m[#rec.m + 1] = P.tag(name)
        if bonus then rec.rb = (rec.rb or 0) + bonus end
    end
end

------------------------------------------------------------------------------------------------------- deaths
local function died()
    local d = P.db()
    if not d then return end
    local rec = {t = FS.game.time(), lv = FS.game.level(), tg = fight and fight.tg or nil}
    if fight then
        fight.died = true
        local tags = {}
        for i, name in ipairs(fight.names) do tags[i] = P.tag(name) end
        rec.m = #tags > 0 and tags or nil
    end
    endRest('dead')
    dead = {rec = rec, at = FS.game.now()}
    push(d.deaths, rec, P.DEATHS_KEEP)
end
local function alive()
    if not dead or FS.game.dead() then return end
    dead.rec.back = round(FS.game.now() - dead.at, 0)
    dead = nil
end

--------------------------------------------------------------------------------------------------- experience
local function readXp()
    local c, m, l = FS.game.xp()
    if not (c and m and l) then return nil end
    local d = P.db()
    if d and m > 0 then d.xpMax = type(d.xpMax) == 'table' and d.xpMax or {}; d.xpMax[l] = m end
    return {cur = c, max = m, lvl = l}
end
function P.file(gain)
    local d = P.db()
    if not d then return nil end
    local now = FS.game.now()
    local q = turnIn
    if q and not q.filled and now - q.at <= P.QUEST_NEAR then
        q.filled = true
        q.rec.xp = (q.rec.xp or 0) + gain
        return 'quest'
    end
    local f = fight or (last and now - last.at <= P.AFTER_FIGHT and last.rec)
    if f then
        f.x = f.x + gain
        f.k = f.k + 1
        return 'kill'
    end
    local rec = {t = FS.game.time(), x = gain, lv = xpNow and xpNow.lvl or nil}
    push(d.other, rec, P.OTHER_KEEP)
    lastOther = {rec = rec, at = now}
    return 'other'
end
-- QUEST-12c: the rested pool a kill spent, read from the pool itself (11-29: in 1,500 fights the kill line never carried
-- Forever's "Rested bonus", while his turn-ins saw a pool): a drop of the pool in a fight, or just after it, is that
-- fight's (rp); the kill line's own bonus (rb) wins where it is read.
local function poolSpent()
    local now = FS.game.restedXp() or 0
    local was = poolSeen
    poolSeen = now
    if not was or now >= was then return end
    local f = fight or (last and FS.game.now() - last.at <= P.AFTER_FIGHT and last.rec)
    if f then f.rp = (f.rp or 0) + (was - now) end
end
P.poolSpent = poolSpent
local function xpGain()
    local now = readXp()
    if not now then return end
    local old = xpNow
    if not old then xpNow = now; return end
    local gain
    if now.lvl == old.lvl then
        if now.cur < old.cur then return end                  -- the bar reset before the level did: wait for the level
        gain = now.cur - old.cur
    elseif now.lvl == old.lvl + 1 then
        gain = (old.max - old.cur) + now.cur
    end
    xpNow = now
    if gain and gain > 0 then
        local kind = P.file(gain)
        poolSpent()
        return kind
    end
end

------------------------------------------------------------------------------------------------------- played
function P.playedNow()
    local d = P.db()
    if not d then return 0 end
    if not sessionStart then return round(d.played, 0) end
    local now = FS.game.now()
    local away = awayTotal + (awaySince and (now - awaySince) or 0)
    return round(d.played + math.max(0, now - sessionStart - away), 0)
end
local function flags()
    local afk = FS.game.afk()
    local now = FS.game.now()
    if afk and not awaySince then awaySince = now
    elseif not afk and awaySince then awayTotal, awaySince = awayTotal + (now - awaySince), nil end
end
local function saveplayed()
    local d = P.db()
    if not d then return end
    d.played = P.playedNow()
    sessionStart, awayTotal = FS.game.now(), 0
    if awaySince then awaySince = FS.game.now() end
end

------------------------------------------------------------------------------------------------------- quests
-- QUEST-04d: [id] = {ql its level, acc accepted, done objectives done, ti turned in, ab abandoned (played seconds),
-- accT/tiT when (server time), lvA/my his level then, xp measured, xa/ma the game's own turn-in arguments, rest}.
local function logNow()
    local out = {}
    for _, e in ipairs(FS.ask('Quests', 'log') or {}) do out[e.id] = {lvl = e.level, done = e.complete and true or false} end
    return out
end
local function trimQuests(d)
    local list = {}
    for id, r in pairs(d.quests) do list[#list + 1] = {id = id, at = r.tiT or r.accT or 0, open = not (r.ti or r.ab)} end
    if #list <= P.QUESTS_KEEP then return end
    table.sort(list, function(a, b)
        if a.open ~= b.open then return not a.open end
        return a.at < b.at
    end)
    for i = 1, #list - P.QUESTS_KEEP do d.quests[list[i].id] = nil end
end
local function scan()
    local d = P.db()
    if not d then return end
    local log = logNow()
    local first = inLog == nil
    local now = P.playedNow()
    for id, q in pairs(log) do
        local rec = d.quests[id]
        local was = inLog and inLog[id]
        if not first and not was and (not rec or rec.ti or rec.ab) then
            rec = {ql = q.lvl, acc = now, accT = FS.game.time(), lvA = FS.game.level()}
            d.quests[id] = rec
        elseif not rec then
            rec = {ql = q.lvl}
            d.quests[id] = rec
        end
        rec.ql = rec.ql or q.lvl
        if q.done and not rec.done and was and not was.done then rec.done = now end
        if not q.done and rec.done and was and was.done then rec.done = nil end
    end
    for id in pairs(inLog or {}) do
        local rec = d.quests[id]
        if not log[id] and rec and not rec.ti then rec.ab = now end
    end
    inLog = log
    trimQuests(d)
end
local function turnedIn(id, xpArg, money)
    local d = P.db()
    id = tonumber(id)
    if not (d and id) then return end
    local rec = d.quests[id] or {}
    d.quests[id] = rec
    rec.ti, rec.tiT, rec.ab = P.playedNow(), FS.game.time(), nil
    rec.my = (xpNow and xpNow.lvl) or FS.game.level()
    rec.xa, rec.ma = tonumber(xpArg), tonumber(money)
    rec.rest = FS.game.restedXp()
    local now = FS.game.now()
    turnIn = {rec = rec, at = now}
    local o = lastOther                                      -- a gain just before it: the client's order is unknown
    if o and not o.taken and now - o.at <= P.QUEST_NEAR then
        o.taken = true
        turnIn.filled = true
        rec.xp = (rec.xp or 0) + o.rec.x
        for i = #d.other, 1, -1 do if d.other[i] == o.rec then table.remove(d.other, i); break end end
    end
    if inLog then inLog[id] = nil end
end

---------------------------------------------------------------------------------------------------- the numbers
-- QUEST-18b: experience an hour over the last hour; nil until 10 minutes of it are known.
function P.rate(key)
    local d = P.db(key)
    if not d then return nil end
    local now = FS.game.time()
    local from, xp, first = now - P.RATE_WINDOW, 0, nil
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
-- Seconds from one kill to the next out in the field (fighting, looting, resting, walking on), the median of the last 300.
-- OTHER-11s (12-02: the gold plan at a trainer asked it 6 times, 4 ms, each trimming a long list one gap at a time from
-- its front): worked out once a fight (the last one's kills counted too) and kept.
local cycleMemo = setmetatable({}, {__mode = 'k'})
function P.cycle(key)
    local d = P.db(key)
    if not d then return nil end
    local fights = d.fights
    local lastF = fights[#fights]
    local m = cycleMemo[d]
    if m and m.fights == fights and m.n == #fights and m.last == lastF and m.k == (lastF and lastF.k) and m.g == (lastF and lastF.g) then
        return m.v
    end
    local gaps, prev = {}, nil
    for _, f in ipairs(fights) do
        if (f.k or 0) >= 1 and not f.g then
            if prev and f.t - prev > 0 and f.t - prev <= P.CYCLE_GAP then gaps[#gaps + 1] = f.t - prev end
            prev = f.t
        end
    end
    local tail = {}
    for i = math.max(1, #gaps - 299), #gaps do tail[#tail + 1] = gaps[i] end   -- the last 300
    local v
    if #tail > 0 then
        table.sort(tail)
        v = tail[math.floor((#tail + 1) / 2)]
    end
    cycleMemo[d] = {fights = fights, n = #fights, last = lastF, k = lastF and lastF.k, g = lastF and lastF.g, v = v}
    return v
end
-- A fight's level gap (the mob he started on less his level) and whether it was an elite, from its target's tag.
function P.gapOf(f)
    local lvl, e = tostring(f.tg or ''):match(':(%d+)(e?)$')
    lvl = tonumber(lvl)
    if not (lvl and f.lv) then return nil end
    return lvl - f.lv, e == 'e'
end
-- QUEST-28: whether his own kills (every character's) at this level and gap paid him: true from P.PACE_MIN kills that
-- paid; nil when not measured (the 5-level line then decides).
function P.paysAt(level, gap, elite)
    if not kills then
        kills = {}
        for _, d in pairs(P:charsSaved() or {}) do
            for _, f in ipairs(type(d) == 'table' and type(d.fights) == 'table' and d.fights or {}) do
                local g, e = P.gapOf(f)
                if g and (f.k or 0) > 0 and (f.x or 0) - (f.rb or f.rp or 0) > 0 then
                    local k = f.lv .. '|' .. g .. '|' .. (e and 'e' or 'n')
                    kills[k] = (kills[k] or 0) + f.k
                end
            end
        end
    end
    local n = kills[tostring(level) .. '|' .. tostring(gap) .. '|' .. (elite and 'e' or 'n')]
    if n and n >= P.PACE_MIN then return true end
    return nil
end
-- QUEST-07h, 28: what his kills alone at a gap paid of a level's base experience (5 x level + 45), the rested bonus out;
-- nil under P.PACE_MIN fights.
function P.killShare(gap, key)
    local d = P.db(key)
    if not d then return nil end
    local list = {}
    for _, f in ipairs(d.fights) do
        local g, e = P.gapOf(f)
        local plain = (f.x or 0) - (f.rb or f.rp or 0)
        if g == tonumber(gap) and not e and not f.g and (f.k or 0) > 0 and plain > 0 then
            list[#list + 1] = plain / (5 * f.lv + 45) / f.k
        end
    end
    if #list < P.PACE_MIN then return nil end
    table.sort(list)
    return list[math.floor((#list + 1) / 2)]
end

------------------------------------------------------------------------------------------------- the fight cap
-- JOURNEY-11 (11-29: "the cap is per character, learned"): the hardest mob the journey may send this character to is
-- his level + his cap. It starts at +2 and moves up one when he kills mobs at its top gap easily, measured on his own
-- fights alone (never another character's: their power and gear differ), against his kills at his own level:
--   * at least capKills kills at that gap (non-elite, alone), and P.PACE_MIN at his own level;
--   * a kill there, with the rest after it, in at most capPace % of the seconds one at his own level takes;
--   * at most capDeaths deaths at that gap (his kept deaths).
-- No ceiling; each step needs measured easy kills at the cap he has. It never moves down.
local function capRec(d)
    d.cap = type(d.cap) == 'table' and d.cap or {gap = P.CAP_START}
    d.cap.gap = tonumber(d.cap.gap) or P.CAP_START
    return d.cap
end
function P.capMeasure(d, gap)
    local function at(g)
        local k, secs = 0, 0
        for _, f in ipairs(d.fights) do
            local fg, e = P.gapOf(f)
            if fg == g and not e and not f.g and (f.k or 0) > 0 and not f.dd then
                k, secs = k + f.k, secs + (f.d or 0) + (f.r or 0)
            end
        end
        return k, k > 0 and secs / k or nil
    end
    local kills, per = at(gap)
    local evenKills, even = at(0)
    local deaths = 0
    for _, r in ipairs(d.deaths) do if P.gapOf(r) == gap then deaths = deaths + 1 end end
    local m = {gap = gap, kills = kills, per = per and round(per, 1), evenKills = evenKills, even = even and round(even, 1),
               deaths = deaths, need = P:setting('capKills'), pace = P:setting('capPace'), allowed = P:setting('capDeaths')}
    m.easy = kills >= m.need and evenKills >= P.PACE_MIN and per ~= nil and even ~= nil and even > 0
        and per <= even * m.pace / 100 and deaths <= m.allowed
    return m
end
function P.weighCap()
    local d = P.db()
    if not d then return end
    local c = capRec(d)
    local m = P.capMeasure(d, c.gap)
    c.last = m
    if not m.easy then return end
    c.gap, c.at, c.steps = c.gap + 1, FS.game.time(), (c.steps or 0) + 1
    c.last = nil
    FS.game.say(string.format('Your fight cap is now +%d: you kill mobs %d levels over you easily (%d kills, %.0f s each '
        .. 'against %.0f s at your level).', c.gap, m.gap, m.kills, m.per, m.even))
    P:announce('capUp', c.gap)
end
-- His cap: the gap over his level the journey may send him to fight (any character's, as last kept).
function P.capOf(key)
    local d = P.db(key)
    return d and type(d.cap) == 'table' and tonumber(d.cap.gap) or P.CAP_START
end

-- What a level's bar holds, as the client gave it on any character.
function P.levelXp(lvl)
    lvl = tonumber(lvl)
    for _, d in pairs(P:charsSaved() or {}) do
        local m = type(d) == 'table' and type(d.xpMax) == 'table' and tonumber(d.xpMax[lvl])
        if m and m > 0 then return m end
    end
end

----------------------------------------------------------------------------------------------------- carried over
P.def.init = function(m)
    local b = m:imported()
    if not b then return end
    local chars = m:charsSaved()
    for key, rec in pairs(b.pace or {}) do
        if chars and type(rec) == 'table' and not (chars[key] and chars[key].fights) then chars[key] = rec end
    end
    m:saved().carried = {levelPlanLog = b.levelPlanLog}
end

------------------------------------------------------------------------------------------------------------- asks
P:answer('rate', P.rate)
P:answer('cycle', P.cycle)
P:answer('levelXp', P.levelXp)
P:answer('paysAt', P.paysAt)
P:answer('cap', P.capOf)
P:answer('killShare', P.killShare)
P:answer('played', P.playedNow)
P:answer('record', function(key) return P.db(key) end)
P:answer('debug', function()
    local d = P.db() or {}
    local c = type(d.cap) == 'table' and d.cap or {}
    return {fights = #(d.fights or {}), deaths = #(d.deaths or {}), played = P.playedNow(), rate = P.rate(),
            cycle = P.cycle(), fighting = fight ~= nil, resting = rest ~= nil,
            cap = {gap = c.gap or P.CAP_START, steps = c.steps, at = c.at, last = c.last}}
end)

----------------------------------------------------------------------------------------------------------- events
P:listen('Core.ready', function()
    xpNow = readXp()
    poolSeen = FS.game.restedXp() or 0
    P.weighCap()
    sessionStart, awayTotal, awaySince = FS.game.now(), 0, nil
    flags()
    local d = P.db()
    if d then d.logMax = FS.game.questLogMax() or d.logMax end
end)
P:listen('PLAYER_REGEN_DISABLED', P.startFight)
P:listen('PLAYER_REGEN_ENABLED', P.endFight)
P:listen('PLAYER_TARGET_CHANGED', function()
    local name = noteUnit('target')
    lastTarget = name and {tag = P.tag(name), at = FS.game.now()} or nil
end)
P:listen('UPDATE_MOUSEOVER_UNIT', function() noteUnit('mouseover') end)
P:listen('NAME_PLATE_UNIT_ADDED', function(unit) if type(unit) == 'string' then noteUnit(unit) end end)
P:listen('CHAT_MSG_COMBAT_XP_GAIN', killLine)
P:listen('PLAYER_XP_UPDATE', xpGain)
P:listen('UPDATE_EXHAUSTION', poolSpent)
P:listen('PLAYER_LEVEL_UP', function() P:after(0.5, xpGain, 'level up') end)
P:listen('PLAYER_DEAD', died)
P:listen('PLAYER_ALIVE', alive)
P:listen('PLAYER_UNGHOST', alive)
P:listen('PLAYER_FLAGS_CHANGED', function(unit) if unit == 'player' or unit == nil then flags() end end)
P:listen('PLAYER_LOGOUT', saveplayed)
P:listen('Quests.logChanged', scan)
P:listen('Quests.turnedIn', turnedIn)
-- QUEST-04a: standing still counts; health and power coming back end it.
P:listen('PLAYER_STARTED_MOVING', function()
    if rest and rest.stillSince then rest.still = rest.still + (FS.game.now() - rest.stillSince); rest.stillSince = nil end
end)
P:listen('PLAYER_STOPPED_MOVING', function() if rest and not rest.stillSince then rest.stillSince = FS.game.now() end end)
for _, e in ipairs({'UNIT_HEALTH', 'UNIT_POWER_UPDATE'}) do
    P:listen(e, function(unit) if unit == 'player' or unit == 'pet' then restCheck() end end)
end
