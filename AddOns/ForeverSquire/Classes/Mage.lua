-- ForeverSquire class module: Mage (squire/spec/characters.md).
-- A mage buys no food or drink for health: it conjures them (FIGHT-07a). Light Feathers are the mage's (BAG-38).
local _, FS = ...
local M = FS.module('Mage', {
    job = 'Conjured food and water; the mage\'s feathers and scrolls.',
})
-- What each rank of Conjure Water and Conjure Food makes (VMaNGOS; ArthasForever2's CONJURE ranks).
M.WATER = {5350, 2288, 2136, 3772, 8077, 8078, 8079}
M.FOOD = {5349, 1113, 1114, 1487, 8075, 8076, 22895}
M.LIGHT_FEATHER = 17056
M.STACK = 20

local function me() return FS.ask('Characters', 'me') or {} end
local function isMage() return me().class == 'MAGE' end

local function rank(spell)
    local s = me().spells or {}
    if not (s.known and s.known[spell]) then return nil end
    return (s.ranks and s.ranks[spell]) or 1
end

M:answer('claims', function()
    local out = {{item = M.LIGHT_FEATHER, where = 'any', never = {'sell', 'destroy'}, why = 'Light Feathers are the mage\'s (BAG-38)'}}
    if isMage() then
        for _, list in ipairs({M.WATER, M.FOOD}) do
            for _, id in ipairs(list) do
                out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                                 why = 'Conjured: the mage\'s own (FIGHT-07a, 07o)'}
            end
        end
    end
    return out
end)

-- FIGHT-07b, 07c (11-20: "yes conjure food and water if total food and or water gets to a quantity of like 5"; "3
-- conjures isn't gonna work anymore"; rebuilt 12-14, Sparkwright: "first conjuring water in much needed bag space", the
-- row standing at anything under a stack): from 5 or fewer the row asks for a full stack, "Conjure Water (about 4
-- casts)", the casts reckoned from what one of his own casts made (2 until measured); a cast in the last 3 minutes keeps
-- it going up to the stack. FIGHT-07m (12-14): with no free slot in the general bags it waits, greyed, for the room.
M.LOW = 5
M.GOING = 180
M.PER_CAST = 2
M.FULL = 'Bags full: make room first (FIGHT-07m)'
local CONJURES = {{key = 'conjureWater', spell = 'Conjure Water', list = M.WATER},
                  {key = 'conjureFood', spell = 'Conjure Food', list = M.FOOD}}
local cast, made = {}, {}     -- FIGHT-07c: [key] = {at, had} at his last cast; [key] = what one of his casts made
local function held(c)
    local r = rank(c.spell)
    local id = r and c.list[math.min(r, #c.list)]
    return id, id and (FS.ask('Characters', 'count', id, 'bags') or 0) or 0
end

function M.update()
    if not isMage() then M:drop('conjureWater'); M:drop('conjureFood'); return end
    for _, c in ipairs(CONJURES) do
        local id, have = held(c)
        local last = cast[c.key]
        if last and last.had and have > last.had then made[c.key], last.had = have - last.had, nil end
        local going = last ~= nil and FS.game.now() - last.at < M.GOING
        if id and (have <= M.LOW or (going and have < M.STACK)) then
            local per = made[c.key] or M.PER_CAST
            local n = math.max(1, math.ceil((M.STACK - have) / per))
            M:need(c.key, {words = string.format('%s (about %d %s)', c.spell, n, n == 1 and 'cast' or 'casts'),
                           quick = true, urgency = 'now',
                           why = string.format('A mage conjures its own: %d in the bags, so a full stack (%d) at about %d '
                               .. 'a cast (FIGHT-07a, 07c)', have, M.STACK, per),
                           wait = (FS.ask('Characters', 'free') or 1) <= 0 and M.FULL or nil,
                           act = {type = 'spell', spell = c.spell}})
        else
            M:drop(c.key)
        end
    end
end
for _, e in ipairs({'Characters.bags', 'Characters.spells', 'Characters.levelUp', 'Core.ready'}) do M:listen(e, M.update) end
-- FIGHT-07c: his cast of it, and what it held then (what one cast makes is read from the bags after)
M:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spell)
    if unit ~= 'player' or not spell or not isMage() then return end
    local name = FS.game.spellName(spell)
    for _, c in ipairs(CONJURES) do
        if name == c.spell then
            local _, have = held(c)
            cast[c.key] = {at = FS.game.now(), had = have}
            M:after(M.GOING + 1, M.update, 'conjure going')
        end
    end
end)
