-- ForeverSquire class module: reactive abilities light up on the action bars (UI-68), and a ranged ability's button out
-- of range of the target turns red (UI-68a).
local _, FS = ...
local R = FS.module('Reactive glow', {
    job = 'Reactive abilities glow on the action bars while they can be used; ranged buttons out of range turn red.',
    saved = {version = 1, limit = 4000},
})
-- UI-68: the abilities the game lets him use only after something happens (he blocks, dodges or parries, the target
-- dodges, he kills, the target is low), every rank (a button may hold any).
R.SPELLS = {
    {name = 'Revenge', ranks = {6572, 6574, 7379, 11600, 11601}},
    {name = 'Overpower', ranks = {7384, 7887, 11584, 11585}},
    {name = 'Execute', ranks = {5308, 20658, 20660, 20661, 20662}},
    {name = 'Victory Rush', ranks = {402927}},
    {name = 'Riposte', ranks = {14251}},
    {name = 'Mongoose Bite', ranks = {1495, 14269, 14270, 14271}},
    {name = 'Counterattack', ranks = {19306, 20909, 20910}},
    {name = 'Hammer of Wrath', ranks = {24275, 24274, 24239}},
}
R.RANGE_LOOK = 'hotkey'                               -- UI-68a: Bartender's key look (was 'button', every ability)

local mine = {}                                       -- the reactive abilities he knows: {name, id, ranks}
local lit = {}                                        -- [name] = true while its buttons glow
local drawn = true                                    -- false: no action button library draws his bars

local function glow(e, on)
    local seen = {}
    for _, id in ipairs(e.ranks) do seen[id] = true; drawn = FS.game.glowSpell(id, on) and drawn end
    if e.id and not seen[e.id] then FS.game.glowSpell(e.id, on) end
end

-- The abilities he knows of the list, read again when his spells change; a glow left on one he no longer has goes.
function R.read()
    local s = (FS.ask('Characters', 'me') or {}).spells or {}
    local known, ids = s.known or {}, s.ids or {}
    local was = mine
    mine = {}
    for _, e in ipairs(R.SPELLS) do
        if known[e.name] then mine[#mine + 1] = {name = e.name, id = ids[e.name], ranks = e.ranks} end
    end
    for _, e in ipairs(was) do
        if lit[e.name] and not known[e.name] then lit[e.name] = nil; glow(e, false) end
    end
    R.check()
end

-- UI-68: each glows while the game says it can be used now, and stops when it cannot.
function R.check()
    for _, e in ipairs(mine) do
        local usable = FS.game.spellUsable(e.id or e.name)
        local on = usable == true
        if on ~= (lit[e.name] == true) then
            lit[e.name] = on or nil
            drawn = true
            glow(e, on)
        end
    end
end

-- UI-68a (12-04, "just ranged"; was: Bartender's whole-button look, every ability): a ranged ability's button turns red
-- out of range (FS.game.tintRanged); a Bartender profile on the whole-button look goes to the key's look once, so a
-- melee button stays as it was; one he sets back himself stays.
function R.range()
    FS.game.tintRanged(true)
    local name, look = FS.game.barRange()
    if not name then return end
    local s = R:saved()
    s.ranged = nil                                    -- the first UI-68a's marks (every profile to the whole button)
    s.keyed = s.keyed or {}
    if s.keyed[name] or FS.game.inCombat() then return end
    s.keyed[name] = true
    if look == 'button' then
        FS.game.barRange(R.RANGE_LOOK)
        FS.game.say('Bartender: only a ranged ability turns red out of range now (Charge, Shoot ...); the rest show it '
            .. 'on the key.')
    end
end

R:listen('Core.ready', function() R.read(); R.range() end)
R:listen('Characters.spells', R.read)
for _, e in ipairs({'ACTIONBAR_UPDATE_USABLE', 'SPELL_UPDATE_USABLE', 'PLAYER_TARGET_CHANGED', 'UPDATE_SHAPESHIFT_FORM',
                    'PLAYER_REGEN_ENABLED'}) do
    R:listen(e, R.check)
end

R:answer('debug', function()
    local names = {}
    for _, e in ipairs(mine) do names[#names + 1] = e.name .. (lit[e.name] and ' (lit)' or '') end
    local profile, look = FS.game.barRange()
    return {reactive = names, bars = drawn and 'drawn' or 'no action button library', profile = profile, range = look,
            ranged = FS.game.rangeTint()}
end)
