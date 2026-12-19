-- ForeverSquire foundation: the game adapter for supplies and experience food (squire/spec/items.md; ArthasForever2's
-- Game/Readers.lua item spell read and Game/Field.lua Fd.buffs). An item's use spell, which tells food from drink and
-- Forever's experience food from the rest (Q-ITEM-24, Q-UNSURE-18), and the player's buffs (Q-SPELL-17). Like Game.lua,
-- this file touches WoW; Services/Supplies.lua and Services/XpFood.lua read through what it names here.
local _, FS = ...
local Game = FS.game
local call = Game.call

-- Q-ITEM-24, Q-UNSURE-18: the use spell's name ("Food", "Drink", "Nutritious Food", "Nutritious Drink"...), from
-- C_Item.GetItemSpell, else GetItemSpell; nothing for an item with no use or not loaded yet. A name once read is kept.
local spells = {}
function Game.itemSpell(id)
    id = tonumber(id)
    if not id then return nil end
    local known = spells[id]
    if known then return known end
    local name = call('C_Item.GetItemSpell', id)
    if name == nil then name = call('GetItemSpell', id) end
    if type(name) == 'string' and name ~= '' then
        spells[id] = name
        return name
    end
    return nil
end

-- Q-SPELL-17: the player's buff names: C_UnitAuras.GetAuraDataByIndex('player', i, 'HELPFUL') (.name), else UnitBuff,
-- 1..40 to the first empty one; nothing when the client has no way to say (never a guess).
function Game.buffNames()
    local auras = rawget(_G, 'C_UnitAuras')
    local hasNew = type(auras) == 'table' and type(auras.GetAuraDataByIndex) == 'function'
    if not hasNew and type(rawget(_G, 'UnitBuff')) ~= 'function' then return nil end
    local out = {}
    for i = 1, 40 do
        local name
        if hasNew then
            local data = call('C_UnitAuras.GetAuraDataByIndex', 'player', i, 'HELPFUL')
            name = type(data) == 'table' and data.name or nil
        else
            name = call('UnitBuff', 'player', i)
        end
        if not name then break end
        out[#out + 1] = name
    end
    return out
end

-- FIELD-14a: one of the player's buffs by its name: its stacks and the seconds left (nil: no end); false when it is not
-- on; nothing when the client has no way to say (never a guess). A secret number (OTHER-14n) reads as none.
function Game.buff(want)
    local auras = rawget(_G, 'C_UnitAuras')
    local hasNew = type(auras) == 'table' and type(auras.GetAuraDataByIndex) == 'function'
    if not hasNew and type(rawget(_G, 'UnitBuff')) ~= 'function' then return nil end
    local function n(v) if type(v) == 'number' and not (Game.secretValue and Game.secretValue(v)) then return v end end
    for i = 1, 40 do
        local name, count, expires
        if hasNew then
            local d = call('C_UnitAuras.GetAuraDataByIndex', 'player', i, 'HELPFUL')
            if type(d) ~= 'table' then break end
            name, count, expires = d.name, d.applications, d.expirationTime
        else
            local b, _, c, _, _, e = call('UnitBuff', 'player', i)
            if not b then break end
            name, count, expires = b, c, e
        end
        if name == want then
            local e = n(expires)
            return math.max(1, n(count) or 1), (e and e > 0) and (e - GetTime()) or nil
        end
    end
    return false
end
