-- ForeverSquire data plug: Recipe data (squire/spec/data-plugs.md).
-- Every recipe of every profession, from OneForAll's recipe list (the Forever client's own tables, GPL-3), as
-- Data/RecipeData.lua holds it: s spell, i item made, c count, n name, q quality, lv item level, cat category,
-- req skill to learn it, y/g/gr the skill it turns yellow, green and grey at, r reagents {{item, count, name}},
-- ri/rn the recipe item and its name, fav bought with Merchant's Favor, start known from the start, side, src where the
-- recipe item comes from (v vendors, d drops, dn how many drop it).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
-- Answers are read-only: a module never changes what it is given.
local _, FS = ...
local P = FS.module('Recipe data', {
    job = 'Every recipe of every profession: skill colours, reagents, and where the recipe is learned.',
})

local byId, byItem, byRecipeItem

local function data() return type(FS.RecipeData) == 'table' and FS.RecipeData or nil end

local function index()
    if byId then return end
    byId, byItem, byRecipeItem = {}, {}, {}
    local d = data()
    for prof, list in pairs(d and d.profs or {}) do
        for _, r in ipairs(list) do
            r.prof = prof
            if r.s then byId[r.s] = r end
            if r.i then
                byItem[r.i] = byItem[r.i] or {}
                table.insert(byItem[r.i], r)
            end
            if r.ri then byRecipeItem[r.ri] = r end
        end
    end
end

P:answer('stamp', function() local d = data(); return d and d.stamp end)

P:answer('professions', function()
    local out = {}
    for prof in pairs(data() and data().profs or {}) do out[#out + 1] = prof end
    table.sort(out)
    return out
end)

P:answer('recipes', function(prof) local d = data(); return d and d.profs and d.profs[prof] end)
P:answer('recipe', function(spell) index(); return byId[tonumber(spell)] end)
P:answer('madeBy', function(item) index(); return byItem[tonumber(item)] end)
P:answer('taughtBy', function(recipeItem) index(); return byRecipeItem[tonumber(recipeItem)] end)
P:answer('bossDrops', function(npc) local d = data(); return d and d.bossDrops and d.bossDrops[tonumber(npc)] end)

P:answer('debug', function()
    index()
    local n = 0
    for _ in pairs(byId) do n = n + 1 end
    return {stamp = data() and data().stamp, recipes = n}
end)
