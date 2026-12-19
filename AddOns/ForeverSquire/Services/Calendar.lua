-- ForeverSquire service: Calendar (squire/spec/party.md; ArthasForever2's Game/Readers.lua R.calendar, SKILL-08a,
-- Q-OTHER-11, Q-EVT-15).
-- Forever's in-game calendar: the holidays this month and next, and the realm clock's lead on his own, read only to show
-- what is on (Find answers "holiday", "event" or a holiday's name) and for any module that asks (the fishing tournament's
-- realm time). The Darkmoon Faire's turn-ins are retired (11-15: "completely ditch the darkmoon fair entirely"): no job is
-- made from a holiday here. Nothing runs on a clock: the game is asked on entering the world and read when it answers.
local _, FS = ...
local C = FS.module('Calendar', {
    job = "Forever's calendar: the holidays on now and soon, in the realm's time, to show what is on.",
    saved = {version = 1, limit = 40000},
})
C.MONTHS = 2                 -- SKILL-08a: this month and the next
C.READ_AFTER = 2             -- SKILL-08a: seconds after the game's answer before it is read
C.FIRST_READ = 4             -- seconds after entering the world for the first read (ArthasForever2's 6, made 4 so the
                             -- login's one-time work is over within 5 s)
C.READ_EVERY = 60            -- Q-EVT-15: read at most once a minute
C.ROUND = 900                -- Q-OTHER-11: the realm's lead on his clock, to 15 minutes

local readAt = -1e9

-- Days from 1970-01-01 to a civil date (ArthasForever2's U.civil).
local function civil(y, m, d)
    y = (m <= 2) and (y - 1) or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end
C.civil = civil
local function realmSecs(t)
    if type(t) ~= 'table' or not (t.year and t.month and t.monthDay) then return nil end
    return civil(t.year, t.month, t.monthDay) * 86400 + (t.hour or 0) * 3600 + (t.minute or 0) * 60
end

-- The realm clock's lead on his (to 15 minutes): from the realm's date and time, else its hour and minute (within half a
-- day); nothing when the game says neither.
function C.offset(now)
    local t = FS.game.realmClock()
    if type(t) ~= 'table' then return nil end
    local off
    local realm = realmSecs(t)
    if realm then
        off = realm - now
    elseif t.hour then
        off = (t.hour * 3600 + (t.minute or 0) * 60 - now % 86400 + 43200) % 86400 - 43200
    else
        return nil
    end
    return math.floor(off / C.ROUND + 0.5) * C.ROUND
end

-- SKILL-08a, Q-OTHER-11: the holidays of this month and the next, in his own clock (a holiday of several days is listed
-- on each of them: kept once).
function C.read()
    if FS.game.calendarShown() then return false end                              -- Q-EVT-15: not while it is up
    local nowT = FS.game.time()
    local off = C.offset(nowT)
    if not off then return false end
    readAt = FS.game.now()
    local list = FS.game.holidays(C.MONTHS)
    local s = C:saved()
    s.offset, s.at = off, nowT
    if not list then return true end
    local events, seen = {}, {}
    for _, e in ipairs(list) do
        local st, fin = realmSecs(e.startTime), realmSecs(e.endTime)
        local key = st and fin and (tostring(e.title) .. '|' .. st)
        if key and not seen[key] then
            seen[key] = true
            events[#events + 1] = {title = tostring(e.title), start = st - off, finish = fin - off}
        end
    end
    table.sort(events, function(a, b) if a.start ~= b.start then return a.start < b.start end return a.title < b.title end)
    s.events = events
    C:announce('read', #events)
    return true
end

local function events() return (C:saved() or {}).events or {} end

-- The holidays on at a moment (his clock, the game's time() seconds), and those to come.
function C.on(at)
    at = at or FS.game.time()
    local out = {}
    for _, e in ipairs(events()) do if e.start <= at and at < e.finish then out[#out + 1] = e end end
    return out
end
function C.soon(at)
    at = at or FS.game.time()
    local out = {}
    for _, e in ipairs(events()) do if e.start > at then out[#out + 1] = e end end
    return out
end
-- A holiday by part of its title ("Fishing Extravaganza"): the one on now, else the next: {title, start, finish, on}.
function C.holiday(words)
    words = tostring(words or ''):lower()
    local at = FS.game.time()
    local next
    for _, e in ipairs(events()) do
        if e.title:lower():find(words, 1, true) then
            if e.start <= at and at < e.finish then return {title = e.title, start = e.start, finish = e.finish, on = true} end
            if e.start > at and (not next or e.start < next.start) then next = e end
        end
    end
    return next and {title = next.title, start = next.start, finish = next.finish, on = false} or nil
end

local DAYS = {'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'}
-- "Sat 14 at 16:00" in the realm's time, as the game's calendar shows it (the realm's lead added back to time()).
local function when(t)
    local off = (C:saved() or {}).offset or 0
    local r = t + off
    local days = math.floor(r / 86400)
    local secs = r - days * 86400
    local dow = DAYS[((days + 4) % 7) + 1]                         -- 1970-01-01 was a Thursday
    local z = days + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    return string.format('%s %d at %02d:%02d', dow, d, math.floor(secs / 3600), math.floor(secs % 3600 / 60))
end
C.when = when

-- Find: "holiday", "event", "calendar" list what is on and next; a holiday's own words find it. Nothing to go to.
C.FIND_WORDS = {holiday = true, holidays = true, event = true, events = true, calendar = true, ['what is on'] = true,
                ['on now'] = true}
C:answer('find', function(words)
    local at = FS.game.time()
    local all = C.FIND_WORDS[words]
    local out = {}
    for _, e in ipairs(events()) do
        if e.finish > at and (all or e.title:lower():find(words, 1, true)) then
            local on = e.start <= at
            out[#out + 1] = {kind = 'holiday', name = e.title, from = 'calendar',
                             words = e.title .. (on and (' · on now, until ' .. when(e.finish)) or (' · from ' .. when(e.start)))}
        end
    end
    return out
end)

C:answer('holidays', function() return events() end)
C:answer('on', C.on)
C:answer('soon', C.soon)
C:answer('holiday', C.holiday)
C:answer('realmOffset', function() return (C:saved() or {}).offset end)
C:answer('debug', function()
    local s = C:saved() or {}
    local on = {}
    for _, e in ipairs(C.on()) do on[#on + 1] = e.title end
    return {offset = s.offset, at = s.at, events = #(s.events or {}), on = on}
end)

-- SKILL-08a, Q-EVT-15: asked on entering the world, as ArthasForever2's last reader did (the quirk's older note says about
-- 8 s after), read once a moment later and again when the game answers (at most once a minute).
C:listen('PLAYER_ENTERING_WORLD', function()
    FS.game.openCalendar()
    C:after(C.FIRST_READ, C.read, 'calendar read')
end)
C:listen('CALENDAR_UPDATE_EVENT_LIST', function()
    if FS.game.now() - readAt < C.READ_EVERY then return end
    C:after(C.READ_AFTER, C.read, 'calendar read')
end)
