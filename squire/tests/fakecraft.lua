-- The profession windows for ForeverSquire's tests (Foundation/GameCraft.lua), run after fakegame.lua and steered by:
--   fake.craft.open       the window is shown (TradeSkillFrame:IsShown)
--   fake.craft.prof       {name, id, skill, max}: what GetChildProfessionInfo answers
--   fake.craft.ids        the window's recipe ids, in order (GetAllRecipeIDs)
--   fake.craft.recipes[id] = {name, learned, diff (0 orange .. 3 grey), skillUps, category, item, qty,
--                            reagents = {{id, count}}, tools = {{name, met}}, stations = {{name, met}}}
--   fake.craft.categories[id] = {name, parent}
--   fake.craft.calls      every CraftRecipe {spell, n}; fake.craft.refuse makes it fail; fake.craft.stops counts stops
--   fake.craft.opened     every OpenTradeSkill line; fake.craft.selected the last SetSelectedRecipeID
-- A profession trainer's window is fakegear.lua's (fake.openTrainer with list.tradeskill = true).
fake.craft = {open = false, prof = nil, ids = {}, recipes = {}, categories = {}, calls = {}, opened = {}, stops = 0}

local function info()
    local p = fake.craft.prof
    if not p then return nil end
    return {professionName = p.name, professionID = p.id, skillLevel = p.skill, maxSkillLevel = p.max}
end
C_TradeSkillUI = {
    GetAllRecipeIDs = function() return fake.craft.ids end,
    GetChildProfessionInfo = info,
    GetBaseProfessionInfo = info,
    GetRecipeInfo = function(id)
        local r = fake.craft.recipes[id]
        if not r then return nil end
        return {name = r.name, learned = r.learned ~= false, relativeDifficulty = r.diff or 0, numSkillUps = r.skillUps or 1,
                categoryID = r.category}
    end,
    GetRecipeSchematic = function(id)
        local r = fake.craft.recipes[id]
        if not r then return nil end
        local slots = {}
        for _, g in ipairs(r.reagents or {}) do
            slots[#slots + 1] = {reagents = {{itemID = g[1]}}, reagentType = 1, quantityRequired = g[2] or 1}
        end
        return {outputItemID = r.item, quantityMin = r.qty or 1, reagentSlotSchematics = slots}
    end,
    GetRecipeItemLink = function(id) local r = fake.craft.recipes[id]; return r and r.item and ('item:' .. r.item) end,
    GetRecipeRequirements = function(id)
        local r = fake.craft.recipes[id]
        local out = {}
        for _, t in ipairs(r and r.tools or {}) do out[#out + 1] = {name = t[1], type = 1, met = t[2]} end
        for _, s in ipairs(r and r.stations or {}) do out[#out + 1] = {name = s[1], type = 0, met = s[2]} end
        return out
    end,
    GetCategoryInfo = function(id)
        local c = fake.craft.categories[id]
        return c and {name = c[1], parentCategoryID = c[2]}
    end,
    GetRecipeCooldown = function() return nil end,
    CraftRecipe = function(spell, n)
        fake.craft.calls[#fake.craft.calls + 1] = {spell, n}
        if fake.craft.refuse then error('ADDON_ACTION_FORBIDDEN') end
    end,
    StopRecipeRepeat = function() fake.craft.stops = fake.craft.stops + 1 end,
    OpenTradeSkill = function(line) fake.craft.opened[#fake.craft.opened + 1] = line end,
    OpenRecipe = function(spell) fake.craft.openRecipe = spell end,
}
TradeSkillFrame = {
    IsShown = function() return fake.craft.open == true end,
    SearchBox = {SetText = function(_, t) fake.craft.search = t end},
    RecipeList = {SetSelectedRecipeID = function(_, id) fake.craft.selected = id end, ScrollToRecipe = function() end},
    DetailsFrame = {SetSelectedRecipeID = function(_, id) fake.craft.selected = id end},
}

-- The window opens on a profession: TRADE_SKILL_SHOW, read a second later.
function fake.openCraft(prof)
    if prof then fake.craft.prof = prof end
    fake.craft.open = true
    fake.fire('TRADE_SKILL_SHOW')
end
function fake.closeCraft()
    fake.craft.open = false
    fake.fire('TRADE_SKILL_CLOSE')
end
-- n crafts of a recipe land: its cast begins, each result comes (Q-CRAFT-22), the product goes into the bags and the
-- reagents leave them.
local function take(id, n)
    for _, bag in pairs(fake.bags) do
        for slot, e in pairs(bag.items or {}) do
            if e.id == id and n > 0 then
                local k = math.min(n, e.count or 1)
                e.count = (e.count or 1) - k
                n = n - k
                if e.count <= 0 then bag.items[slot] = nil end
            end
        end
    end
end
local function give(id, n)
    local bag = fake.bags[0]
    for slot = 1, bag.size do
        local e = bag.items[slot]
        if e and e.id == id then e.count = e.count + n; return end
    end
    for slot = 1, bag.size do
        if not bag.items[slot] then bag.items[slot] = {id = id, count = n}; return end
    end
end
function fake.crafted(spell, n)
    local r = fake.craft.recipes[spell]
    fake.fire('UNIT_SPELLCAST_START', 'player', 'cast', spell)
    for _ = 1, n or 1 do
        for _, g in ipairs(r.reagents or {}) do take(g[1], g[2] or 1) end
        if r.item then give(r.item, r.qty or 1) end
        fake.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', spell)
        fake.fire('TRADE_SKILL_ITEM_CRAFTED_RESULT', {recipeID = spell})
    end
    fake.fire('BAG_UPDATE_DELAYED')
end
