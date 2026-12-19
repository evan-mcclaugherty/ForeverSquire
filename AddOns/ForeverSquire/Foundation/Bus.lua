-- ForeverSquire foundation: Bus (squire/spec/foundation.md).
-- Carries game events and module announcements to the modules that listen, in the order they started listening.
-- An announcement made during a delivery waits its turn, so the order things are delivered is the order they happened.
local _, FS = ...
local Bus = {}
FS.bus = Bus

Bus.MAX_DRAIN = 1000           -- deliveries in one go before the rest waits for the next frame (a storm)
Bus.storms = {}                -- each storm, for Send debug
Bus.wantGame = nil             -- set by the game adapter: registers a game event once someone listens

local subs = {}                -- event -> {{m = module, fn = handler}, ...}
local queue, head, tail = {}, 1, 0
local draining = false

local function isGameEvent(event) return event:find('^[%u%d_]+$') ~= nil end

function Bus.listen(m, event, fn)
    assert(type(event) == 'string' and type(fn) == 'function', 'listen needs an event name and a function')
    local list = subs[event]
    if not list then
        list = {}
        subs[event] = list
        if isGameEvent(event) and Bus.wantGame then Bus.wantGame(event) end
    end
    list[#list + 1] = {m = m, fn = fn}
end

-- The game events some module listens to (the adapter registers these when it loads).
function Bus.gameEvents()
    local out = {}
    for event in pairs(subs) do
        if isGameEvent(event) then out[#out + 1] = event end
    end
    table.sort(out)
    return out
end

function Bus.listening(event)
    local list = subs[event]
    return list and #list or 0
end

local function pack(...) return {n = select('#', ...), ...} end

Bus.serial = 0                 -- 11-29: counts every event and announcement
Bus.counts = {}                -- 11-29: and each by name, as it is said (before anyone hears it): shared answers watch these
function Bus.publish(event, ...)
    Bus.serial = Bus.serial + 1
    Bus.counts[event] = (Bus.counts[event] or 0) + 1
    if not isGameEvent(event) and FS.recorder then FS.recorder.note('said', event, ...) end
    tail = tail + 1
    queue[tail] = pack(event, ...)
    if not draining then Bus.drain() end
end

-- what a press does (FS.act): its listeners work on the moment's own answers, not a shared one a moment old
Bus.ACTS = {['Director.pressed'] = true}
local function deliver(e)
    local list = subs[e[1]]
    if not list then return end
    local acts = Bus.ACTS[e[1]] and FS.acting ~= nil
    if acts then FS.acting = FS.acting + 1 end
    for i = 1, #list do                    -- one who starts listening now hears the next event, not this one
        local s = list[i]
        if s.m.state == 'ready' then FS.guard(s.m, e[1], s.fn, unpack(e, 2, e.n)) end
    end
    if acts then FS.acting = FS.acting - 1 end
end

function Bus.drain()
    draining = true
    local count = 0
    while head <= tail do
        if count >= Bus.MAX_DRAIN then
            local storms = Bus.storms
            storms[#storms + 1] = {at = FS.game and FS.game.now() or 0, waiting = tail - head + 1, next = queue[head][1]}
            if #storms > 20 then table.remove(storms, 1) end
            draining = false
            FS.core:task(function() Bus.drain() end, {label = 'bus storm', combat = true})
            return
        end
        local e = queue[head]
        queue[head] = nil
        head = head + 1
        count = count + 1
        local ok, err = pcall(deliver, e)
        if not ok then FS.stop(FS.core, 'bus', err) end
    end
    head, tail = 1, 0
    draining = false
end

function Bus.waiting() return tail - head + 1 end
