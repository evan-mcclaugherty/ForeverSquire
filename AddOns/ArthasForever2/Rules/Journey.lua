-- Journey: the rows of the journey redesign that are rules (RULES.md JOURNEY-04, JOURNEY-05). The level plan itself is
-- Game/LevelPlan.lua, the pit stop's planning Game/PitStop.lua.
local _, NS = ...
local U = NS.U

-- JOURNEY-06 (11-27: "5 yes, but cheapest crafting mode to 150 gets to hold the crafting mode first in order of
-- cheapest"): with Crafting Mode off, the character the 150 push would take first (the cheapest to 150) gets a row to
-- start it, a side vein he presses when he likes.
NS.Rules.add{id = 'JOURNEY-06', title = 'Crafting Mode for the cheapest push to 150', wants = function(ctx)
    if not ctx.current then return end
    local Push = NS.Push
    if not (Push and Push.candidate and Push.crafter) or Push.crafter(ctx.view) then return end
    local c = Push.candidate(ctx)
    if not (c and c.char == ctx.char) then return end
    local names = {}
    for _, cr in ipairs(c.crafts or {}) do names[#names + 1] = string.format('%s %d', tostring(cr.prof), tonumber(cr.skill) or 0) end
    ctx:remind{id = 'craft-mode', kind = 'craft-mode', where = 'any', tier = 'ahead', char = ctx.char,
        text = 'Start Crafting Mode: ' .. table.concat(names, ', ') .. ' to 150',
        why = 'The cheapest of your characters to bring to 150 (about ' .. U.money(c.cost or 0) .. ' up front, '
            .. U.money(c.gather or 0) .. ' of it could be gathered). Pressed, every other character helps it until you stop it.'}
end}

-- JOURNEY-05 (11-27: "planning the most convenient side veins into the pit stops as needed"): the pit stop's row, until
-- he is there (then the place's own errands lead: Core/Errands.lua E.veins' 'pit' vein).
NS.Rules.add{id = 'JOURNEY-05', title = 'A pit stop before the bags or the gear run out', wants = function(ctx)
    if not ctx.current then return end
    local ps = ctx:mine('pitStop')
    if type(ps) ~= 'table' or type(ps.place) ~= 'table' or ps.arrived then return end
    local place = ps.npc and {kind = 'vendor', npc = ps.npc}
        or {name = ps.name, map = ps.place.map, x = ps.place.x, y = ps.place.y}
    ctx:remind{id = 'pit-stop', kind = 'pit-stop', tier = 'fight', where = 'field', anywhere = true, pit = true,
        text = 'Pit stop: ' .. tostring(ps.name), place = place,
        why = 'Before you run out (' .. tostring(ps.why or '') .. '): the stop with the least detour from your plan, about '
            .. tostring(ps.detour or '?') .. ' yd out of your way; then straight back to it'}
end}
