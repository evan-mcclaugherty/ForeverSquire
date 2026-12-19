-- ForeverSquire data plug: Gear weights (squire/spec/data-plugs.md).
-- Stat weights by class, talent tree and level, from OneForAll (Geared Forever's values, GPL-3; Data/GearWeights.lua):
-- weights [CLASS] = {specs = {{name, raid = {weights at 60}, curve}}, curves = {[name] = {{level, {weights}}, ...},
-- Leveling = the curve for no talents}}; keys [ITEM_MOD_*_SHORT] = the weight's short name; rating [stat] = rating a 1%.
-- Read as OneForAll's own UI/GearValue.lua reads them, so a piece is valued the same in both.
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Gear weights', {
    job = "Stat weights by class, talent tree and level, from OneForAll's Geared Forever values.",
})

local function data() return type(FS.GearWeights) == 'table' and FS.GearWeights or nil end

-- The weights at a level (OneForAll's curveAt and buildWeights: straight lines between a curve's level keyframes,
-- the raid profile at 60) are third-party code under GPL-3.0 and are not included in this public copy.

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['GearWeights.lua'] end)
P:answer('statKey', function(mod) local d = data(); return d and d.keys and d.keys[mod] end)
P:answer('rating', function(stat) local d = data(); return d and d.rating and d.rating[stat] end)

P:answer('specs', function(class)
    local c = data() and data().weights and data().weights[class]
    if not c then return nil end
    local out = {}
    for _, s in ipairs(c.specs or {}) do out[#out + 1] = s.name end
    return out
end)

-- The weights of a class's tree at a level: see the note above (not included in this public copy).
P:answer('weights', function(class, tree, level) return nil end)

P:answer('debug', function()
    local n = 0
    for _ in pairs(data() and data().weights or {}) do n = n + 1 end
    return {stamp = FS.dataStamps and FS.dataStamps['GearWeights.lua'], classes = n}
end)
