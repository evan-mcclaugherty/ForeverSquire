-- ForeverSquire foundation: the game adapter, the profession windows and the trainer (squire/spec/crafting.md).
-- Ported from ArthasForever2's Game/Professions.lua and Game/ExecCraft.lua: only the modern trade-skill API exists on
-- Forever (Q-CRAFT-01), so everything goes through C_TradeSkillUI. Like Game.lua, this file touches WoW; the crafting
-- modules read and act through what it names here. Every quirk is named by its QUIRKS.md id.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

Game.CRAFT_DIFF = {[0] = 'orange', [1] = 'yellow', [2] = 'green', [3] = 'grey'}      -- Q-CRAFT-04
Game.CRAFT_REQ_TOOL, Game.CRAFT_REQ_STATION = 1, 0                                    -- Q-CRAFT-08
-- Q-CRAFT-08, PROF-53: tools are named, not given as items; Forever's own are found by name once the client has them.
Game.CRAFT_TOOLS = {['Flint and Tinder'] = 4471, ['Blacksmith Hammer'] = 5956, ['Mining Pick'] = 2901,
    ['Skinning Knife'] = 7005, ['Arclight Spanner'] = 6219, ['Gyromatic Micro-Adjustor'] = 10498,
    ['Runed Copper Rod'] = 6218, ['Runed Silver Rod'] = 6339, ['Runed Golden Rod'] = 11130,
    ['Runed Truesilver Rod'] = 11145, ['Runed Arcanite Rod'] = 16207, ["Philosopher's Stone"] = 9149,
    ["Alchemists' Stone"] = 13503, ['Fishing Pole'] = 6256}
-- Q-CRAFT-08: Forever's Basic Campfire Kit needs Flint and Tinder though a window may not say so.
Game.CRAFT_KNOWN_TOOLS = {['279981'] = {4471}}
Game.CRAFT_COOLDOWN_NAMES = {'transmute', 'mooncloth'}                                 -- Q-CRAFT-24
Game.CRAFT_CAMP_DEPTH = 6                                                              -- Q-CRAFT-09
-- The spell that opens each window from the secure button (Q-SEC-18, PROF-35a), by id: the name is the client's.
Game.CRAFT_OPEN_SPELL = {Alchemy = 2259, Blacksmithing = 2018, Enchanting = 7411, Engineering = 4036,
    Leatherworking = 2108, Tailoring = 3908, Cooking = 2550, ['First Aid'] = 3273, Mining = 2656, Poisons = 2842}
Game.CRAFT_OPEN_NAME = {Mining = 'Smelting'}
Game.CRAFT_POISONS_SPELL = 2842                                                        -- Q-CRAFT-20
Game.CRAFT_ALIAS = {Smelting = 'Mining'}             -- Mining's window is Smelting's

-- Q-CRAFT-20: the Poisons window's name is its spell's.
function Game.craftPoisonsName()
    return Game.spellName(Game.CRAFT_POISONS_SPELL) or 'Poisons'
end

-- The skills' name for what the client calls a window (Smelting is Mining; the Poisons window is Poisons).
function Game.craftCanon(name, id)
    name = str(name)
    if name and name == Game.craftPoisonsName() then return 'Poisons' end
    if name and Game.CRAFT_ALIAS[name] then return Game.CRAFT_ALIAS[name] end
    if not name and id then
        for _, line in ipairs(Game.SKILL_LINES or {}) do if line[1] == id then return line[2] end end
    end
    return name
end

-- Q-CRAFT-18: the open window's profession: the child's info, else the base's, else the old call.
function Game.craftInfo()
    local info = call('C_TradeSkillUI.GetChildProfessionInfo')
    if not (type(info) == 'table' and (num(info.skillLevel) or 0) > 0) then
        info = call('C_TradeSkillUI.GetBaseProfessionInfo')
    end
    if type(info) == 'table' and str(info.professionName) then
        return {name = Game.craftCanon(info.professionName, info.professionID), skill = num(info.skillLevel) or 0,
                max = num(info.maxSkillLevel) or 0}
    end
    local name, rank, max = call('GetTradeSkillLine')
    if str(name) and name ~= 'UNKNOWN' then return {name = Game.craftCanon(name), skill = num(rank) or 0, max = num(max) or 0} end
    return nil
end

-- Q-EVT-13: the window is up only while its frame shows (the CLOSE event can lag). Q-CRAFT-02 (11-30): Forever's window
-- is Blizzard_Professions' ProfessionsFrame (his debugs: no TradeSkillFrame; Blizzard_Professions loaded when he crafted).
Game.CRAFT_FRAMES = {'TradeSkillFrame', 'ProfessionsFrame'}
function Game.craftShown()
    for _, n in ipairs(Game.CRAFT_FRAMES) do
        local f = rawget(_G, n)
        if type(f) == 'table' and type(f.IsShown) == 'function' then
            local ok, shown = pcall(f.IsShown, f)
            if ok then return shown == true end
        end
    end
    return nil
end

-- Q-CRAFT-03: every recipe of the window, learned or not.
function Game.craftRecipeIds()
    local ids = call('C_TradeSkillUI.GetAllRecipeIDs')
    if type(ids) ~= 'table' then return {} end
    return ids
end
function Game.craftInList(spell)
    for _, id in ipairs(Game.craftRecipeIds()) do if id == spell then return true end end
    return false
end

-- Q-CRAFT-04: the window's own colour of a recipe now.
function Game.craftColour(spell)
    local i = call('C_TradeSkillUI.GetRecipeInfo', spell)
    return type(i) == 'table' and Game.CRAFT_DIFF[i.relativeDifficulty] or nil
end

-- Q-CRAFT-07: only what the craft uses up: reagent slots of type nil or 1.
local function reagentsOf(sch)
    local out = {}
    for _, slot in ipairs(type(sch) == 'table' and type(sch.reagentSlotSchematics) == 'table' and sch.reagentSlotSchematics or {}) do
        local first = type(slot.reagents) == 'table' and slot.reagents[1]
        if first and first.itemID and (slot.reagentType == nil or slot.reagentType == 1) then
            out[#out + 1] = {item = tostring(first.itemID), count = num(slot.quantityRequired) or 1}
        end
    end
    return out
end
-- The reagents the window lists now for a recipe (Q-CRAFT-13 counts them in the bags).
function Game.craftReagents(spell) return reagentsOf(call('C_TradeSkillUI.GetRecipeSchematic', spell, false)) end

-- Q-CRAFT-08: a tool's item, by the fixed table, then by the name the client knows.
local function toolItem(name)
    local id = Game.CRAFT_TOOLS[name]
    if id then return id end
    local _, link = call('C_Item.GetItemInfo', name)
    return type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
end
-- PROF-53, Q-CRAFT-08: the tools (type 1) and the place to stand (type 0) under "Requires:", with the window's own
-- word on whether each is met: {tools = {{name, item, met}}, stations = {{name, met}}}.
function Game.craftRequirements(spell)
    local out = {tools = {}, stations = {}}
    local reqs = call('C_TradeSkillUI.GetRecipeRequirements', spell)
    for _, q in ipairs(type(reqs) == 'table' and reqs or {}) do
        if type(q) == 'table' and str(q.name) then
            if q.type == Game.CRAFT_REQ_TOOL or (q.type == nil and Game.CRAFT_TOOLS[q.name]) then
                out.tools[#out.tools + 1] = {name = q.name, item = toolItem(q.name), met = q.met}
            elseif q.type == Game.CRAFT_REQ_STATION then
                out.stations[#out.stations + 1] = {name = q.name, met = q.met}
            end
        end
    end
    return out
end

-- CAMP-02, Q-CRAFT-09: the window's category of a recipe; "Camping" when it sits anywhere under it.
local function headerOf(cat, memo)
    if cat == nil then return nil end
    if memo[cat] ~= nil then return memo[cat] or nil end
    local first, camping, at = nil, nil, cat
    for _ = 1, Game.CRAFT_CAMP_DEPTH do
        local c = call('C_TradeSkillUI.GetCategoryInfo', at)
        if type(c) ~= 'table' then break end
        if str(c.name) then
            first = first or c.name
            if c.name:lower() == 'camping' then camping = c.name; break end
        end
        at = c.parentCategoryID
        if at == nil then break end
    end
    local h = camping or first
    memo[cat] = h or false
    return h
end

-- Q-CRAFT-24: when a cooldown recipe is ready (the realm's clock, to the minute), 0 when ready now.
local function cooldownOf(spell, name)
    local cd, _, _, maxCharges = call('C_TradeSkillUI.GetRecipeCooldown', spell)
    cd = num(cd)
    if cd and cd > 0 then return math.ceil((Game.time() + cd) / 60) * 60 end
    if (num(maxCharges) or 0) > 0 then return 0 end
    local low = tostring(name or ''):lower()
    for _, w in ipairs(Game.CRAFT_COOLDOWN_NAMES) do if low:find(w, 1, true) then return 0 end end
    return nil
end

-- One recipe of the open window: {name, learned, diff, skillUps, header, item, qty, reagents, tools, station, cooldown}.
function Game.craftRecipe(id, memo)
    local info = call('C_TradeSkillUI.GetRecipeInfo', id)
    if type(info) ~= 'table' or not str(info.name) then return nil end
    local r = {name = info.name, learned = info.learned and true or false, diff = Game.CRAFT_DIFF[info.relativeDifficulty],
               skillUps = num(info.numSkillUps), header = headerOf(info.categoryID, memo or {})}
    local sch = call('C_TradeSkillUI.GetRecipeSchematic', id, false)
    local item
    if type(sch) == 'table' then
        item = num(sch.outputItemID)
        r.qty = num(sch.quantityMin)
        r.reagents = reagentsOf(sch)
    end
    if not item then                                                         -- Q-CRAFT-07
        local link = call('C_TradeSkillUI.GetRecipeItemLink', id)
        item = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
    end
    r.item = item and tostring(item) or nil
    r.qty = math.max(1, r.qty or 1)
    r.reagents = r.reagents or {}
    local req = Game.craftRequirements(id)
    local tools = {}
    for _, t in ipairs(req.tools) do if t.item then tools[#tools + 1] = t.item end end
    if #tools == 0 and r.item and Game.CRAFT_KNOWN_TOOLS[r.item] then
        for _, t in ipairs(Game.CRAFT_KNOWN_TOOLS[r.item]) do tools[#tools + 1] = t end
    end
    r.tools = tools
    r.station = req.stations[1] and req.stations[1].name or nil
    if r.learned then r.cooldown = cooldownOf(id, r.name) end
    return r
end

-- Q-CRAFT-02: select through the frame (search text first, then the list, then the details); OpenRecipe only with no
-- such frame, and never while a window is up (PROF-35b: it opens the profession again). Always before a craft.
local function tryCall(obj, method, ...)
    if type(obj) ~= 'table' or type(obj[method]) ~= 'function' then return false end
    return (pcall(obj[method], obj, ...))
end
local function selectIn(frame, spell)
    tryCall(frame, 'SelectRecipe', spell)
    local list = frame.RecipeList
    if type(list) == 'table' then
        if type(list.SelectRecipe) == 'function' then tryCall(list, 'SelectRecipe', spell)
        else tryCall(list, 'SetSelectedRecipeID', spell) end
        tryCall(list, 'ScrollToRecipe', spell)
        tryCall(list, 'ForceRecipeIntoView', spell)
    end
    tryCall(frame.DetailsFrame, 'SetSelectedRecipeID', spell)
end
-- Q-CRAFT-02 (11-30): the ProfessionsFrame's list selects a recipe by its info (C_TradeSkillUI.GetRecipeInfo), the page
-- showing it; each call guarded, which ones this window has is in Send debug (Professions' `select`)
local function selectInProfessions(page, spell)
    local ui = rawget(_G, 'C_TradeSkillUI')
    if type(ui) ~= 'table' or type(ui.GetRecipeInfo) ~= 'function' then return end
    local ok, info = pcall(ui.GetRecipeInfo, spell)
    if not ok or type(info) ~= 'table' then return end
    if not tryCall(page.RecipeList, 'SelectRecipe', info, true) then tryCall(page, 'SelectRecipe', info) end
end
function Game.craftSelect(spell, name)
    local pf = rawget(_G, 'ProfessionsFrame')
    local page = type(pf) == 'table' and pf.CraftingPage or nil
    if type(page) == 'table' and Game.craftShown() ~= false then
        tryCall(type(page.RecipeList) == 'table' and page.RecipeList.SearchBox or nil, 'SetText', name or '')
        selectInProfessions(page, spell)
        local after = rawget(_G, 'C_Timer') and C_Timer.After
        if type(after) == 'function' then                  -- the search's redraw undoes a selection made with it
            pcall(after, 0.1, function() selectInProfessions(page, spell) end)
            pcall(after, 0.4, function() selectInProfessions(page, spell) end)
        end
        return 'professions'
    end
    local frame = rawget(_G, 'TradeSkillFrame')
    if type(frame) == 'table' and Game.craftShown() ~= false then
        tryCall(frame.SearchBox, 'SetText', name or '')
        selectIn(frame, spell)
        -- Q-CRAFT-02 (11-29: "whenever i'm crafting it never opens the wow crafting window to the item i'm crafting"): the
        -- search box redraws the list a frame later and undoes a selection made with it: selected again after it
        local after = rawget(_G, 'C_Timer') and C_Timer.After
        if type(after) == 'function' then
            pcall(after, 0.1, function() selectIn(frame, spell) end)
            pcall(after, 0.4, function() selectIn(frame, spell) end)
        end
        return 'frame'
    end
    return nil
end
-- Q-CRAFT-02's read-out: which of the selection calls this client's window has (Send debug).
function Game.craftSelectProbe()
    local pf = rawget(_G, 'ProfessionsFrame')
    if type(pf) == 'table' then
        local out, page = {'ProfessionsFrame'}, pf.CraftingPage
        local function has(obj, label, method) if type(obj) == 'table' and type(obj[method]) == 'function' then out[#out + 1] = label .. ':' .. method end end
        out[#out + 1] = 'page:' .. tostring(type(page) == 'table')
        if type(page) == 'table' then
            has(page, 'page', 'SelectRecipe')
            has(page.RecipeList, 'list', 'SelectRecipe')
            has(page.RecipeList and page.RecipeList.SearchBox, 'search', 'SetText')
        end
        return table.concat(out, ', ')
    end
    local frame = rawget(_G, 'TradeSkillFrame')
    if type(frame) ~= 'table' then return 'no TradeSkillFrame, no ProfessionsFrame' end
    local out = {}
    local function has(obj, label, method) if type(obj) == 'table' and type(obj[method]) == 'function' then out[#out + 1] = label .. ':' .. method end end
    has(frame, 'frame', 'SelectRecipe')
    has(frame.SearchBox, 'search', 'SetText')
    for _, m in ipairs({'SelectRecipe', 'SetSelectedRecipeID', 'ScrollToRecipe', 'ForceRecipeIntoView', 'SelectRecipeID'}) do
        has(frame.RecipeList, 'list', m)
    end
    has(frame.DetailsFrame, 'details', 'SetSelectedRecipeID')
    return table.concat(out, ', ')
end
function Game.craftOpenRecipe(spell)
    local f = rawget(_G, 'C_TradeSkillUI') and C_TradeSkillUI.OpenRecipe
    if type(f) ~= 'function' then return false end
    return (pcall(f, spell))
end

-- Q-SEC-05: CraftRecipe only inside his press (the module makes sure); guarded, the game's refusal returned.
function Game.craftMake(spell, n)
    if FS.recorder then FS.recorder.note('action', 'craft', spell, n) end
    local f = rawget(_G, 'C_TradeSkillUI') and C_TradeSkillUI.CraftRecipe
    if type(f) ~= 'function' then return false, 'no CraftRecipe' end
    local ok, err = pcall(f, spell, n)
    return ok, err
end
-- Q-SEC-06: asking a chain to stop may be refused when not from a press.
function Game.craftStop()
    local f = rawget(_G, 'C_TradeSkillUI') and C_TradeSkillUI.StopRecipeRepeat
    if type(f) ~= 'function' then return false end
    return (pcall(f))
end
-- Q-CRAFT-15: a window opened from addon code by its skill line.
function Game.craftOpenLine(prof)
    local line
    for _, l in ipairs(Game.SKILL_LINES or {}) do if l[2] == prof then line = l[1] end end
    local f = rawget(_G, 'C_TradeSkillUI') and C_TradeSkillUI.OpenTradeSkill
    if not line or type(f) ~= 'function' then return false end
    return (pcall(f, line))
end
-- PROF-35a: the spell name the secure button casts to open a window (the client's own name for it).
function Game.craftOpenSpell(prof)
    local id = Game.CRAFT_OPEN_SPELL[prof or '']
    if not id then return nil end
    return Game.spellName(id) or Game.CRAFT_OPEN_NAME[prof] or prof
end
-- Q-SEC-06: the addon's name, to know its own blocked calls.
function Game.craftAddonName() return FS.name end

-------------------------------------------------------------------------------------------------------- the trainer
-- Q-SPELL-01: a service's category is found by its value among the 2nd and 3rd answers; its cost is one value
-- (Forever answers cost, flag). Every service: {i, name, category, cost, skill, prof, level}: DATA-13b, the skill the
-- trainer itself asks (GetTrainerServiceSkillReq: skill name, rank, has a requirement) and the level it asks.
local CATEGORIES = {available = true, unavailable = true, used = true, header = true}
function Game.craftTrainerServices()
    local out = {}
    for i = 1, (num((call('GetNumTrainerServices'))) or 0) do
        local name, a2, a3 = call('GetTrainerServiceInfo', i)
        local cat = (CATEGORIES[a2 or ''] and a2) or (CATEGORIES[a3 or ''] and a3) or nil
        if str(name) and cat ~= 'header' then
            local prof, rank = call('GetTrainerServiceSkillReq', i)
            rank = num(rank)
            local level = num((call('GetTrainerServiceLevelReq', i)))
            out[#out + 1] = {i = i, name = name, category = cat, cost = num((call('GetTrainerServiceCost', i))) or 0,
                             skill = (rank and rank > 0) and rank or nil, prof = str(prof),
                             level = (level and level > 0) and level or nil}
        end
    end
    return out
end
function Game.craftTrainerShown() return call('IsTradeskillTrainer') and true or false end
-- DATA-13a: how many lessons the open trainer window lists (a refusing trainer lists none)
function Game.craftTrainerCount() return num((call('GetNumTrainerServices'))) or 0 end
-- Q-SPELL-02, TRAIN-15b (11-30: "i had the trainer filtered to show only unavailable"): the trainer window's own filters
-- ({available, unavailable, used} on or off), and a read or buy made with every one of them on, put back after.
Game.TRAINER_FILTERS = {'available', 'unavailable', 'used'}
function Game.trainerFilters()
    local get = rawget(_G, 'GetTrainerServiceTypeFilter')
    if type(get) ~= 'function' then return nil end
    local out = {}
    for _, kind in ipairs(Game.TRAINER_FILTERS) do
        local ok, on = pcall(get, kind)
        if not ok then return nil end
        out[kind] = (on and on ~= 0) and true or false
    end
    return out
end
function Game.sameFilters(a, b)
    if not (a and b) then return a == b end
    for _, kind in ipairs(Game.TRAINER_FILTERS) do if a[kind] ~= b[kind] then return false end end
    return true
end
Game.trainerFiltering = false
function Game.craftTrainerWithAll(fn)
    local set = rawget(_G, 'SetTrainerServiceTypeFilter')
    local was = Game.trainerFilters()
    if not was or type(set) ~= 'function' then return fn() end
    Game.trainerFiltering = true
    for _, kind in ipairs(Game.TRAINER_FILTERS) do if not was[kind] then pcall(set, kind, 1) end end
    local ok, res = pcall(fn)
    for _, kind in ipairs(Game.TRAINER_FILTERS) do if not was[kind] then pcall(set, kind, 0) end end
    Game.trainerFiltering = false
    if not ok then error(res) end
    return res
end
-- Q-SPELL-06: a lesson bought leaves its row and moves the rows under it up, so several are bought last to first.
-- Q-SPELL-06a (12-01): BuyTrainerService is the game's own on Forever: never called (his click on Train buys it)
function Game.craftTrainerBuy(i)
    if FS.recorder then FS.recorder.note('action', 'train (not called: the game\'s own)', i) end
    return false
end
-- The NPC he is talking to (Q-VEND-16: the 6th field of its GUID).
function Game.craftNpc()
    local g = str(call('UnitGUID', 'npc'))
    local kind, id
    if g then kind, id = g:match('^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-') end   -- (`g and g:match` kept one capture only)
    return kind == 'Creature' and tonumber(id) or nil, str((call('UnitName', 'npc')))
end
