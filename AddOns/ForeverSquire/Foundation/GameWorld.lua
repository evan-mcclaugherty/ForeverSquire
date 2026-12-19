-- ForeverSquire foundation: the game adapter, what the World plug reads of the game (Plugs/GuideData.lua;
-- squire/spec/data-plugs.md). Like Game.lua, this file touches WoW.
local _, FS = ...
local Game = FS.game

-- DATA-08b (Q-OTHER-13a): the day by his own clock (summer time included), so "the day" a trade camp's bank or mailbox
-- was last seen is his calendar day: one number for every moment of one day. Without the game's calendar, the UTC day.
function Game.day(t)
    t = tonumber(t) or time()
    local date = rawget(_G, 'date')
    if type(date) == 'function' then
        local ok, d = pcall(date, '*t', t)
        if ok and type(d) == 'table' and d.year and d.yday then return d.year * 1000 + d.yday end
    end
    return math.floor(t / 86400)
end
