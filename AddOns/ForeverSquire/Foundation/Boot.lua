-- ForeverSquire foundation: Boot (squire/spec/foundation.md).
-- Starts it all, and keeps ForeverSquire off while ArthasForever2 is on: the two never run together; ArthasForever2 found
-- on is turned off for the character, so the next reload starts ForeverSquire (OTHER-17).
local _, FS = ...
local Boot = FS.module('Boot', {
    job = 'Starts it all, and keeps ForeverSquire off while ArthasForever2 is on.',
    always = true,
})

local OTHER = 'ArthasForever2'

-- OTHER-17 (11-29: "push all to her computer"): ForeverSquire takes over. Finding ArthasForever2 on, it turns it off for
-- this character in the game's AddOns list (from the next reload) and shows a Reload button; this session it still stays
-- off itself (the two never run together). Where the game will not turn it off, he is told to.
local tookOver
local function halt()
    if tookOver == nil then
        tookOver = FS.game.disableAddon(OTHER)
        if tookOver then
            pcall(FS.game.reloadPrompt, 'ForeverSquire takes over from ' .. OTHER .. '.\n'
                .. 'Reload once to start it: your ' .. OTHER .. ' data comes with it.')
        end
    end
    if tookOver then
        FS.game.say('ForeverSquire takes over: ' .. OTHER .. ' is turned off. Reload once (/reload) to start ForeverSquire.')
    else
        FS.game.say(OTHER .. ' is on, so ForeverSquire stays off. Turn one of them off in the AddOns list.')
    end
    FS.haltAll(OTHER .. ' is on')
end

Boot:listen('ADDON_LOADED', function(name)
    if name ~= FS.name or FS.started then return end
    FS.started = true
    if FS.game.isLoaded(OTHER) then return halt() end
    local db = FS.saved.load(FS.game.savedVariable('ForeverSquireDB'))
    FS.game.setSavedVariable('ForeverSquireDB', db)
    FS.startModules()
end)

-- ArthasForever2 may load after us: by login every addon has loaded.
Boot:listen('PLAYER_LOGIN', function()
    if FS.game.isLoaded(OTHER) then return halt() end
    -- the switch (11-28): his old To do key presses ours
    local ok, moved = pcall(FS.game.takeOldKeys)
    pcall(FS.game.bindKey)                                   -- UI-61b: his To do key presses the key button
    if ok and moved and #moved > 0 then
        FS.game.say(table.concat(moved, ', ') .. ' now presses ForeverSquire\'s To do (it was ' .. OTHER .. '\'s).')
    end
end)

-- Q-SV-02: PLAYER_LOGOUT fires at a reload too, and is the last chance to write.
Boot:listen('PLAYER_LOGOUT', function()
    FS.beforeSave()
    local core = FS.core:saved()
    if core then core.overLimit = FS.saved.overLimit() end
end)
