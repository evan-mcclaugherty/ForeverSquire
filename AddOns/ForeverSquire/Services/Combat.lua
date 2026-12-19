-- ForeverSquire service: Combat (squire/spec/leveling.md).
-- Fight helpers and the away-from-keyboard alarm (OTHER-12, Q-OTHER-04): Forever logs an idle character out 30 minutes
-- after the last input and the AFK flag comes at 5, so once the flag is on, 10 sounds play in the 30 s before 25 minutes
-- are up, until the flag clears. The only sound the addon makes. One-time waits only, no timer that keeps running.
local _, FS = ...
local C = FS.module('Combat', {
    job = 'Fight helpers and the away-from-keyboard alarm.',
    settings = {
        {key = 'afkAlarm', default = true, words = 'Sound an alarm in the 30 s before an idle logout'},
    },
})
C.LOGOUT_AFTER_FLAG = 25 * 60     -- Q-OTHER-04: seconds from the AFK flag to the idle logout
C.WARN_BEFORE = 30                -- OTHER-12 (ours, adjustable)
C.EVERY = 3
C.TIMES = 10

local since, gen = nil, 0

local function sound(g, i)
    if g ~= gen or not since or not C:setting('afkAlarm') then return end
    FS.game.alarm()
    local left = C.LOGOUT_AFTER_FLAG - (FS.game.now() - since)
    FS.game.say(string.format('AFK: logged out in %d s. Move to stay in.', math.max(0, math.floor(left))))
    if i < C.TIMES then C:after(C.EVERY, function() sound(g, i + 1) end, 'afk alarm') end
end

function C.flags()
    local afk = FS.game.afk()
    if afk and not since then
        since, gen = FS.game.now(), gen + 1
        local g = gen
        C:after(C.LOGOUT_AFTER_FLAG - C.WARN_BEFORE, function() sound(g, 1) end, 'afk alarm')
    elseif not afk and since then
        since, gen = nil, gen + 1                              -- back: what was waiting no longer sounds
    end
end

C:answer('debug', function()
    return {away = since ~= nil, left = since and (C.LOGOUT_AFTER_FLAG - (FS.game.now() - since)) or nil,
            alarm = C:setting('afkAlarm')}
end)

C:listen('PLAYER_FLAGS_CHANGED', function(unit) if unit == 'player' or unit == nil then C.flags() end end)
C:listen('PLAYER_ENTERING_WORLD', C.flags)
