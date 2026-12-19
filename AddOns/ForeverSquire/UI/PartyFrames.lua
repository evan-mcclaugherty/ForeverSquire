-- ForeverSquire UI: his own portrait frame in a party (UI-69).
-- 12-05: "ina party use the raid frames in the screenshot top left and hide the single character health/mana/name/
-- character icon that is next to the chat box": while he is in a party or raid the game's own Party frames show him with
-- the rest, so his portrait frame (the game's PlayerFrame) hides; out of a group it shows again. The game's own secure
-- driver does it, so a party joined or left in a fight changes it too; it is put on or taken off only out of a fight
-- (Q-SEC-13). Switched off, the frame shows as the game keeps it. UI-69a (12-05, Lenna wants hers back): the switch is
-- the first line of the Settings page's Screen tab (UI-70), in plain words, per account (her PC keeps her own).
local _, FS = ...
local driven = false        -- the game's driver on his frame this session (a /reload starts without it)
local function apply(m, on)
    FS.game.ui.whenCalm(m, function()
        if driven == on then return end
        if FS.game.playerFrameInGroup(on) then driven = on end
    end)
end
local PF = FS.module('Party frames', {
    screen = {title = 'In a party', order = 1,
              words = 'Hide your own frame by the chat in a party or raid (portrait, name, health, mana): the Party '
                   .. 'frames show you with the rest. Off: it always shows'},
    job = "In a party or raid, the game's Party frames only: your own portrait frame by the chat hides, and shows after.",
    off = function() apply(FS.core, false) end,          -- Core's own work: it still runs after a fight
})
PF:listen('Core.ready', function() apply(PF, true) end)
PF:listen('Core.moduleSwitched', function(name, on) if name == 'Party frames' and on then apply(PF, true) end end)
PF:answer('debug', function() return {hiddenInGroup = driven} end)
