-- ForeverSquire foundation: the game adapter, Errands' one read (squire/spec/errands.md). A long trip names its zone
-- (CITY-19): the game's own name of a map. Like Game.lua, this file touches WoW; Errands reads the game only through it.
local _, FS = ...
local Game = FS.game
local call = Game.call

local names = {}
-- A map's name as the game gives it (C_Map.GetMapInfo), kept for the session; nothing for a map it does not know.
function Game.mapName(map)
    map = tonumber(map)
    if not map then return nil end
    local n = names[map]
    if n ~= nil then return n or nil end
    local info = call('C_Map.GetMapInfo', map)
    n = type(info) == 'table' and type(info.name) == 'string' and info.name ~= '' and info.name or false
    names[map] = n
    return n or nil
end
