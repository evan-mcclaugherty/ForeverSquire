-- ForeverSquire foundation: Recorder (squire/spec/foundation.md).
-- Keeps the last minutes of what the game said (events), what we did (actions) and what modules announced (said), for
-- session replay. In memory only; Send debug writes it into its report.
local _, FS = ...
local Rec = {}
FS.recorder = Rec

Rec.MAX = 20000
local buf, head, tail = {}, 1, 0

local function plain(v)
    local t = type(v)
    if t == 'string' or t == 'number' or t == 'boolean' or t == 'nil' then return v end
    return '<' .. t .. '>'
end

function Rec.minutes() return FS.setting('Core', 'recordMinutes') or 15 end

function Rec.note(kind, name, ...)
    local minutes = Rec.minutes()
    if minutes <= 0 or not FS.game then return end
    local now = FS.game.now()
    local n = select('#', ...)
    local args = {n = n}
    for i = 1, n do args[i] = plain((select(i, ...))) end
    tail = tail + 1
    buf[tail] = {t = now, k = kind, e = tostring(name), a = args}
    local cutoff = now - minutes * 60
    while head <= tail and (buf[head].t < cutoff or tail - head + 1 > Rec.MAX) do
        buf[head] = nil
        head = head + 1
    end
end

function Rec.count() return tail - head + 1 end

function Rec.dump()
    local entries = {}
    for i = head, tail do entries[#entries + 1] = buf[i] end
    return {minutes = Rec.minutes(), entries = entries, wall = FS.game and FS.game.time() or 0,
            now = FS.game and FS.game.now() or 0}
end

function Rec.clear()
    buf, head, tail = {}, 1, 0
end
