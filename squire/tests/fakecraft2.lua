-- The profession extras for ForeverSquire's tests (Foundation/GameCraft2.lua), run after fakegame.lua (and before
-- fakefarm.lua and fakegear.lua, which add casting, spell names and item tooltips) and steered by:
--   fake.cooldowns[spell name] = {start, duration}   what C_Spell.GetSpellCooldown answers (GetTime seconds)
--   fake.casting                                      UnitCastingInfo's answer (fakefarm.lua)
--   fake.lootGuid                                     the loot window's source (fakefarm.lua)
-- fake.disenchanted(bag, slot, mats) plays a Disenchant cast on that slot: its start, its success, the piece gone from the
-- bags and its materials in a loot window from no creature ({{id, count}}).
fake.cooldowns = {}
C_Spell = C_Spell or {}
C_Spell.GetSpellCooldown = function(name)
    local c = fake.cooldowns[name]
    if not c then return nil end
    return {startTime = c[1], duration = c[2]}
end

function fake.disenchanted(bag, slot, mats)
    fake.fire('UNIT_SPELLCAST_START', 'player', 'cast', 13262)
    fake.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 13262)
    local c = fake.bags[bag]
    if c and c.items then c.items[slot] = nil end
    fake.fire('BAG_UPDATE_DELAYED')
    fake.lootGuid = 'Item-0-0-0-0-0-0000'
    fake.loot = {}
    for _, m in ipairs(mats or {}) do fake.loot[#fake.loot + 1] = {id = m[1], name = 'mat ' .. m[1], count = m[2], quality = 1} end
    fake.fire('LOOT_OPENED')
end
