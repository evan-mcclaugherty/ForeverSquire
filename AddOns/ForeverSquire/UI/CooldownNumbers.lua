-- ForeverSquire UI: big cooldown numbers on his action bars (UI-72).
-- 12-16: "is there anyway to get a big number countdown for spells on cooldown in my action bars? I looked at bartender
-- but i don't see options", then "build it in the addon which option to turn off and on": the game draws a countdown on
-- a button while its spell or item cools down when its own setting (countdownForCooldowns, Interface > Action Bars) is
-- on, and Bartender's buttons follow that setting while their own is unset. On, this module turns that setting on and
-- makes the numbers big on every action button (Game.cooldownNumbers: the game's bars and every button Bartender draws);
-- off, the setting goes back to what he had and each number's font back as it was. The switch is a line of the Settings
-- page's Screen tab (UI-70), with how big the numbers are. Put on or taken off out of a fight (Q-SEC-13), else at its end.
local _, FS = ...
local game = FS.game
local CN
local function apply(m, on)
    game.ui.whenCalm(m, function()
        local acc = CN.section and CN.section.account or {}
        local now = game.cvarText(CN.CVAR)
        if on then
            if acc.cvarWas == nil and now ~= nil then acc.cvarWas = now end      -- his own, for when it goes off
            if now ~= '1' then game.setCVar(CN.CVAR, '1'); now = '1' end
        elseif acc.cvarWas ~= nil then
            if now ~= acc.cvarWas then game.setCVar(CN.CVAR, acc.cvarWas); now = acc.cvarWas end
            acc.cvarWas = nil
        end
        game.cooldownNumbers(on, (tonumber(CN:setting('size')) or 55) / 100, now == '1')
    end)
end
CN = FS.module('Cooldown numbers', {
    job = "Big countdown numbers on your action buttons while a spell or item cools down: the game's own, made big.",
    screen = {title = 'Your action bars', order = 4,
              words = "Big countdown numbers on your action buttons while a spell or item cools down (the game's own "
                   .. "numbers, made big; Bartender's buttons too). Off: back as you had them"},
    settings = {
        {screen = true, key = 'size', default = 55, min = 30, max = 80, step = 5,
         words = "How big the cooldown numbers are: their height as a share of the button's width (%)"},
    },
    saved = {version = 1},
    off = function() apply(FS.core, false) end,          -- Core's own work: it still runs after a fight
})
CN.CVAR = 'countdownForCooldowns'
CN.apply = apply
-- At login, and again a few seconds on: Bartender makes its bars as the game starts (its later ones: the library's
-- OnButtonCreated, Game.cooldownNumbers)
CN:listen('Core.ready', function()
    apply(CN, true)
    game.after(3, function() if CN.state == 'ready' then apply(CN, true) end end)
end)
CN:listen('Core.moduleSwitched', function(name, on) if name == 'Cooldown numbers' and on then apply(CN, true) end end)
CN:listen('Core.settingChanged', function(name) if name == 'Cooldown numbers' then apply(CN, true) end end)
CN:answer('debug', function()
    local d = game.cooldownText()
    d.setting = game.cvarText(CN.CVAR)
    d.settingWas = CN.section and CN.section.account.cvarWas or nil
    return d
end)
