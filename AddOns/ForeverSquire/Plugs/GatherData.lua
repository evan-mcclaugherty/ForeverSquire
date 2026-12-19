-- ForeverSquire data plug: Gather data (squire/spec/data-plugs.md).
-- Every ore, herb and treasure spot of GatherMate2_Data's Forever set (Data/GatherData.lua): mine / herb / treasure
-- [uiMapID] = {[node name] = {x1, y1, x2, y2, ...} (percent)}. Treasure since 12-06 (FARM-59).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Gather data', {
    job = 'Every ore, herb and treasure spot on every map, from GatherMate2_Data.',
})

local KINDS = {mine = true, herb = true, treasure = true}
local function data() return type(FS.GatherData) == 'table' and FS.GatherData or nil end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['GatherData.lua'] end)

-- spots(kind, map): {[node name] = {x1, y1, ...}} for 'mine', 'herb' or 'treasure' on one map.
P:answer('spots', function(kind, map)
    local d = data()
    if not (d and KINDS[kind] and d[kind]) then return nil end
    return d[kind][tonumber(map)]
end)

-- The maps that have spots of a kind.
P:answer('maps', function(kind)
    local d = data()
    if not (d and KINDS[kind] and d[kind]) then return nil end
    local out = {}
    for map in pairs(d[kind]) do out[#out + 1] = map end
    table.sort(out)
    return out
end)

P:answer('debug', function()
    local d, n = data(), {}
    for kind in pairs(KINDS) do
        local k = 0
        for _, nodes in pairs(d and d[kind] or {}) do
            for _, pts in pairs(nodes) do k = k + #pts / 2 end
        end
        n[kind] = k
    end
    return {stamp = FS.dataStamps and FS.dataStamps['GatherData.lua'], spots = n}
end)
