-- ForeverSquire data plug: Route data (squire/spec/data-plugs.md).
-- Shortest Path Forever's flight network and the class teleports (Data/TaxiData.lua): nodes [id] = {continent, world x,
-- world y, name, side}; paths = {{from, to, seconds}}; teleports [spell] = {continent, world x, world y, reagent item,
-- cast seconds}.
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Route data', {
    job = "The flight network and the class teleports, from Shortest Path Forever's data.",
})

local function data() return type(FS.TaxiData) == 'table' and FS.TaxiData or nil end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['TaxiData.lua'] end)

P:answer('node', function(id)
    local d = data()
    local n = d and d.nodes and d.nodes[tonumber(id)]
    return n and {id = tonumber(id), continent = n[1], wx = n[2], wy = n[3], name = n[4], side = n[5]}
end)

P:answer('nodes', function() local d = data(); return d and d.nodes end)
P:answer('paths', function() local d = data(); return d and d.paths end)

P:answer('teleport', function(spell)
    local d = data()
    local t = d and d.teleports and d.teleports[tonumber(spell)]
    return t and {spell = tonumber(spell), continent = t[1], wx = t[2], wy = t[3], reagent = t[4], cast = t[5]}
end)

P:answer('debug', function()
    local d, n = data(), 0
    for _ in pairs(d and d.nodes or {}) do n = n + 1 end
    return {stamp = FS.dataStamps and FS.dataStamps['TaxiData.lua'], nodes = n, paths = d and d.paths and #d.paths or 0}
end)
