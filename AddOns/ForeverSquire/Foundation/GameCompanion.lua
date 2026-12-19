-- ForeverSquire game adapter: the Companion's own pieces of the game (squire/spec/director.md).
--   * UI-18: the key bindings that pick the next and the previous row (Bindings.xml calls ForeverSquireStep);
--   * UI-53: a class's colour, the game's own table (RAID_CLASS_COLORS).
local _, FS = ...
local Game = FS.game

-- UI-18 (11-11: "key bindings pick next and previous"): Bindings.xml runs ForeverSquireStep(1) or (-1); the Director picks.
_G.BINDING_NAME_FOREVERSQUIRE_NEXT = 'Next row'
_G.BINDING_NAME_FOREVERSQUIRE_PREVIOUS = 'Previous row'
function _G.ForeverSquireStep(d)
    FS.bus.publish('Game.step', tonumber(d) or 1)
end

-- A class's colour from the game ({r, g, b}), else nothing.
function Game.classColor(class)
    local t = rawget(_G, 'RAID_CLASS_COLORS')
    local c = type(t) == 'table' and t[tostring(class or ''):upper()]
    if type(c) == 'table' and type(c.r) == 'number' then return {c.r, c.g, c.b} end
    return nil
end
