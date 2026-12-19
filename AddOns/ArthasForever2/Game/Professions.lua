-- Professions: the profession window into the `recipes` fact (docs/history/BUILD-D.md), for every window alike: the
-- crafts, Cooking, First Aid, Skinning and the rogue's Poisons (PROF-37). Each recipe gets its name, the
-- product, how many a craft makes, learned or not, the window's own colour, the skill-ups, its category
-- header (the Camping header marks camp items: CAMP-02), the reagents it uses up, the tools and the place
-- to stand named under "Requires:" (PROF-53), and a cooldown.
--   recipes[char] = {[profession] = {_at, _skill, _max, [spellId] = {name, item, qty, learned, header, diff,
--                    skillUps, reagents = {{item, count}}, tools = {itemId, ...}, station, recipe, cooldown}}}
-- `_skill` and `_max` are the skill the colours were read at. Read a beat after the window shows, after
-- its list updates settle, on a recipe learned (Q-EVT-08) and a trainer closed (Q-EVT-09).
local ADDON, NS = ...
local G, U = NS.Game, NS.U
local P = {up = false, profession = nil, stale = {}, said = {}, suspect = nil}
NS.Professions = P

-- The camp items every window read files under "Camping" (CAMP-02), as one small account fact the
-- rules read (so a plan never has to read every character's whole recipe list).
function P.campItems()
    local out = {}
    for _, char in ipairs(NS.U.keys(NS.store.db.facts.recipes or {})) do
        for _, list in pairs(NS.store:get('recipes', char) or {}) do
            if type(list) == 'table' then
                for _, r in pairs(list) do
                    local id = type(r) == 'table' and r.item and NS.U.itemId(r.item)
                    if id and type(r.header) == 'string' and r.header:lower():find('camping', 1, true) then out[tostring(id)] = true end
                end
            end
        end
    end
    -- DATA-14a: the Camping items other players' windows filed stay in the set
    for id in pairs(NS.Scan and NS.Scan.sharedCamp or {}) do out[id] = true end
    NS.store:set('campItems', 'account', out)
end

P.READ_AFTER = 1            -- Q-EVT-13: a trade skill window is read 1 s after it shows
P.LIST_QUIET = 0.5          -- Q-EVT-06: list updates come in bursts; read 0.5 s after the last
P.NAME_SETTLE = 3           -- Q-CRAFT-05: a list sharing nothing with its named book waits 3 s
P.LEARNED_EVERY = 5         -- Q-CRAFT-10: the learned count is asked at most once in 5 s
P.CAMP_DEPTH = 6            -- Q-CRAFT-09: category levels walked up to find "Camping"
P.RELEARN_AFTER = 1         -- Q-EVT-09: the client reports a new spell a moment after the learn
P.LOGIN_RELEARN = 5         -- Q-EVT-09: and 5 s after entering the world
P.POISONS_SPELL = 2842      -- Q-CRAFT-20: the Poisons window's spell, named as the profession

-- Q-CRAFT-04: Enum.TradeskillRelativeDifficulty (Optimal, Medium, Easy, Trivial).
P.DIFF = {[0] = 'orange', [1] = 'yellow', [2] = 'green', [3] = 'grey'}
-- Q-CRAFT-08: the requirement types, a tool ("Totem") and the place to stand ("SpellFocus").
P.REQ_TOOL, P.REQ_STATION = 1, 0
-- Q-CRAFT-08, PROF-53: tools are named, not given as items; Forever has tools of its own only the
-- windows name, found by name once the client has them cached.
P.TOOL_ITEMS = {['Flint and Tinder'] = 4471, ['Blacksmith Hammer'] = 5956, ['Mining Pick'] = 2901,
    ['Skinning Knife'] = 7005, ['Arclight Spanner'] = 6219, ['Gyromatic Micro-Adjustor'] = 10498,
    ['Runed Copper Rod'] = 6218, ['Runed Silver Rod'] = 6339, ['Runed Golden Rod'] = 11130,
    ['Runed Truesilver Rod'] = 11145, ['Runed Arcanite Rod'] = 16207, ["Philosopher's Stone"] = 9149,
    ["Alchemists' Stone"] = 13503, ['Fishing Pole'] = 6256}
-- Q-CRAFT-08: Forever's Basic Campfire Kit needs Flint and Tinder though a window may not say so.
P.KNOWN_TOOLS = {['279981'] = {4471}}
-- Q-CRAFT-24: recipes with a cooldown even when the window reports none (ready now).
P.COOLDOWN_NAMES = {'transmute', 'mooncloth'}
-- A window the client names otherwise than the skills fact does (Mining's window is Smelting's); the
-- skill lines in Rules/Windows.lua name a window by its id.
P.ALIAS = {Smelting = 'Mining'}

local function me() return G.charKey() end
local function store() return NS.store end
local function clock() return G.clock() end
local function later(s, fn)
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(s, function()
        local ok, err = pcall(fn)
        if not ok then G.say('reading a profession window failed: ' .. tostring(err)) end
    end)
end
P.later = later

---------------------------------------------------------------------------------------------------
-- Which window is open.

-- Q-CRAFT-20: the Poisons window's name is its spell's.
function P.poisonsName()
    return G.call('C_Spell.GetSpellName', P.POISONS_SPELL) or G.call('GetSpellInfo', P.POISONS_SPELL) or 'Poisons'
end

-- The skills fact's name for what the client calls a window.
function P.canon(name, id)
    if type(name) ~= 'string' or name == '' then name = nil end
    if name and name == P.poisonsName() then return 'Poisons' end
    if name and P.ALIAS[name] then return P.ALIAS[name] end
    local lines = NS.Windows and NS.Windows.LINES or {}
    if name and lines[name] then return name end
    for prof, line in pairs(lines) do if id and line == id then return prof end end
    return name
end

-- Q-CRAFT-18: the open window's profession: the child's info, else the base's, else the old call.
function P.info()
    local info = G.call('C_TradeSkillUI.GetChildProfessionInfo')
    if not (type(info) == 'table' and (tonumber(info.skillLevel) or 0) > 0) then
        info = G.call('C_TradeSkillUI.GetBaseProfessionInfo')
    end
    if type(info) == 'table' and type(info.professionName) == 'string' and info.professionName ~= '' then
        return {name = P.canon(info.professionName, info.professionID), skill = tonumber(info.skillLevel) or 0,
            max = tonumber(info.maxSkillLevel) or 0}
    end
    local name, rank, max = G.call('GetTradeSkillLine')
    if type(name) == 'string' and name ~= '' and name ~= 'UNKNOWN' then
        return {name = P.canon(name), skill = tonumber(rank) or 0, max = tonumber(max) or 0}
    end
end

-- The window is open now (TRADE_SKILL_SHOW without its TRADE_SKILL_CLOSE, Q-EVT-13).
function P.isUp()
    if not P.up then return false end
    local f = _G.TradeSkillFrame
    if type(f) == 'table' and type(f.IsShown) == 'function' then
        local ok, shown = pcall(f.IsShown, f)
        if ok and shown == false then return false end
    end
    return true
end
-- The profession of the open window, as its last read named it (nil while it is not read yet).
function P.current() return P.isUp() and P.profession or nil end

-- This character's whole fact, and one profession's list.
function P.all() return store() and store():get('recipes', me()) or nil end
function P.book(prof) local a = P.all(); return a and a[prof] or nil end

-- Q-CRAFT-05: a saved list holding the window's first recipes names it.
function P.nameByRecipes(ids)
    local all = P.all() or {}
    local want = math.min(#ids, 3)
    if want == 0 then return nil end
    for _, prof in ipairs(U.keys(all)) do
        local book = all[prof]
        if type(book) == 'table' then
            local hits = 0
            for i = 1, want do if type(book[ids[i]]) == 'table' then hits = hits + 1 end end
            if hits == want then return prof end
        end
    end
end

-- Q-CRAFT-05: the catalogue's vote, product to profession: the guide's trainer lessons and the poisons.
local catalogue
function P.catalogue()
    if catalogue then return catalogue end
    catalogue = {}
    local g, lines = NS.GuideData, NS.Windows and NS.Windows.LINES or {}
    if type(g) == 'table' and type(g.trainers) == 'table' and type(g.lessons) == 'table' then
        for _, npc in ipairs(U.keys(g.trainers)) do
            local t = g.trainers[npc]
            local prof, n = t[1], t[2]
            if type(prof) == 'string' and lines[prof] and n and type(g.lessons[n]) == 'table' then
                for _, l in ipairs(g.lessons[n]) do
                    local item = tonumber(l[5])
                    if item and item > 0 and not catalogue[item] then catalogue[item] = prof end
                end
            end
        end
    end
    for id in pairs(NS.Fight and NS.Fight.POISON or {}) do catalogue[id] = 'Poisons' end
    return catalogue
end

---------------------------------------------------------------------------------------------------
-- One recipe.

-- Q-CRAFT-07: only what the craft uses up: reagent slots of type nil or 1.
local function reagentsOf(sch)
    local out = {}
    for _, slot in ipairs(type(sch.reagentSlotSchematics) == 'table' and sch.reagentSlotSchematics or {}) do
        local first = type(slot.reagents) == 'table' and slot.reagents[1]
        if first and first.itemID and (slot.reagentType == nil or slot.reagentType == 1) then
            out[#out + 1] = {item = tostring(first.itemID), count = tonumber(slot.quantityRequired) or 1}
        end
    end
    return out
end
P.reagentsOf = reagentsOf
-- Q-CRAFT-07: no reagents from the window: the catalogue's (the poisons', Q-CRAFT-21).
local function catalogueReagents(item)
    local list = item and NS.Fight and NS.Fight.POISON_RECIPES and NS.Fight.POISON_RECIPES[tonumber(item)]
    if not list then return nil end
    local out = {}
    for _, g in ipairs(list) do out[#out + 1] = {item = tostring(g[1]), count = g[2]} end
    return out
end

-- Q-CRAFT-08: a tool's item, by the fixed table, then by the name the client knows.
local function toolItem(name)
    local id = P.TOOL_ITEMS[name]
    if id then return id end
    local _, link = G.call('C_Item.GetItemInfo', name)
    return type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
end
-- PROF-53, Q-CRAFT-08: the tools (type 1) and the place to stand (type 0) under "Requires:".
function P.requirements(spell)
    local reqs = G.call('C_TradeSkillUI.GetRecipeRequirements', spell)
    local tools, station = {}, nil
    for _, q in ipairs(type(reqs) == 'table' and reqs or {}) do
        if type(q) == 'table' and type(q.name) == 'string' then
            if q.type == P.REQ_TOOL or (q.type == nil and P.TOOL_ITEMS[q.name]) then
                local id = toolItem(q.name)
                if id then tools[#tools + 1] = id end
            elseif q.type == P.REQ_STATION then
                station = q.name
            end
        end
    end
    return tools, station, reqs
end

-- CAMP-02, Q-CRAFT-09: the window's category for a recipe; "Camping" when it sits anywhere under it.
local function headerOf(cat, memo)
    if cat == nil then return nil end
    if memo[cat] ~= nil then return memo[cat] or nil end
    local first, camping, at = nil, nil, cat
    for _ = 1, P.CAMP_DEPTH do
        local c = G.call('C_TradeSkillUI.GetCategoryInfo', at)
        if type(c) ~= 'table' then break end
        if type(c.name) == 'string' then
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

-- Q-CRAFT-24: when a cooldown recipe is ready (server time, to the minute), 0 when ready now.
local function cooldownOf(spell, name)
    local cd, _, _, maxCharges = G.call('C_TradeSkillUI.GetRecipeCooldown', spell)
    cd = tonumber(cd)
    if cd and cd > 0 then return math.ceil((G.now() + cd) / 60) * 60 end
    if (tonumber(maxCharges) or 0) > 0 then return 0 end
    local low = tostring(name or ''):lower()
    for _, w in ipairs(P.COOLDOWN_NAMES) do if low:find(w, 1, true) then return 0 end end
    return nil
end

function P.readRecipe(id, memo, old)
    local info = G.call('C_TradeSkillUI.GetRecipeInfo', id)
    if type(info) ~= 'table' or type(info.name) ~= 'string' then return nil end
    local r = {name = info.name, learned = info.learned and true or false, diff = P.DIFF[info.relativeDifficulty],
        skillUps = tonumber(info.numSkillUps), header = headerOf(info.categoryID, memo)}
    local sch = G.call('C_TradeSkillUI.GetRecipeSchematic', id, false)
    local item
    if type(sch) == 'table' then
        item = tonumber(sch.outputItemID)
        r.qty = tonumber(sch.quantityMin)
        r.reagents = reagentsOf(sch)
    end
    if not item then                                                        -- Q-CRAFT-07
        local link = G.call('C_TradeSkillUI.GetRecipeItemLink', id)
        item = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
    end
    r.item = item and tostring(item) or nil
    r.qty = math.max(1, r.qty or 1)
    if not r.reagents or #r.reagents == 0 then r.reagents = catalogueReagents(item) or r.reagents or {} end
    local tools, station = P.requirements(id)
    if #tools == 0 and r.item and P.KNOWN_TOOLS[r.item] then
        for _, t in ipairs(P.KNOWN_TOOLS[r.item]) do tools[#tools + 1] = t end
    end
    r.tools, r.station = tools, station
    if r.learned then r.cooldown = cooldownOf(id, r.name) end
    if type(old) == 'table' then r.recipe = old.recipe end                 -- what taught it: not in the window
    return r
end

---------------------------------------------------------------------------------------------------
-- The window.

-- Q-CRAFT-10: whether the window differs from its saved list: skill, cap, how many recipes, and (at
-- most once in 5 s) how many are learned. Cheap: one call a recipe at most.
function P.changed(prof, ids, info, old)
    if type(old) ~= 'table' or P.stale[prof] then return true end
    if info and info.skill > 0 and (old._skill ~= info.skill or old._max ~= info.max) then return true end
    local n, learned = 0, 0
    for _, r in pairs(old) do
        if type(r) == 'table' then n = n + 1; if r.learned then learned = learned + 1 end end
    end
    if n ~= #ids then return true end
    if P.learnedAt and clock() - P.learnedAt < P.LEARNED_EVERY then return false end
    P.learnedAt = clock()
    local now = 0
    for _, id in ipairs(ids) do
        local i = G.call('C_TradeSkillUI.GetRecipeInfo', id)
        if type(i) == 'table' and i.learned then now = now + 1 end
    end
    return now ~= learned
end

local function sameList(a, b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return false end
    local at = b._at
    b._at = a._at
    local same = U.deepEqual(a, b)
    b._at = at
    return same
end

-- Chat says only a recipe learned, by name, and a first look once (PROF-39). Q-CRAFT-06: news is an increase only:
-- a recipe the last read had unlearned, now learned.
local function sayOnce(line)
    if P.said[line] then return end
    P.said[line] = true
    G.say(line)
end
function P.news(prof, old, new)
    local learned = 0
    for _, r in pairs(new) do if type(r) == 'table' and r.learned then learned = learned + 1 end end
    if type(old) ~= 'table' then
        sayOnce(string.format('%s: %d learned recipes read, skill %d/%d.', prof, learned, new._skill or 0, new._max or 0))
        return
    end
    local names = {}
    for spell, r in pairs(new) do
        local o = old[spell]
        if type(r) == 'table' and r.learned and type(o) == 'table' and not o.learned then names[#names + 1] = r.name end
    end
    table.sort(names)
    if #names > 0 then sayOnce(prof .. ': learned ' .. table.concat(names, ', ') .. '.') end
end

-- Read the open window into the fact. Without `force`, a window that matches its list is left alone.
-- Returns the profession's list, or nil when the window cannot be named or read yet.
function P.read(force)
    if not (store() and P.isUp()) then return nil end
    local ids = G.call('C_TradeSkillUI.GetAllRecipeIDs')
    -- Q-CRAFT-19: an empty read (a window still loading, the logout) never replaces a list
    if type(ids) ~= 'table' or #ids == 0 then return nil end
    local info = P.info()
    local name = P.nameByRecipes(ids) or (info and info.name)
    local old = name and P.book(name)
    if name and not force and old and not P.changed(name, ids, info, old) then
        P.profession = name
        P.selected(name)
        return old
    end
    -- the full read
    local list, memo, votes, total = {}, {}, {}, 0
    for _, id in ipairs(ids) do
        local r = P.readRecipe(id, memo, old and old[id])
        if r then
            list[id] = r
            local v = r.item and P.catalogue()[tonumber(r.item)]
            if v then votes[v] = (votes[v] or 0) + 1; total = total + 1 end
        end
    end
    if next(list) == nil then return nil end
    -- Q-CRAFT-05: when most known products belong to another profession, the list is that one's
    local voted, most = nil, 0
    for _, prof in ipairs(U.keys(votes)) do if votes[prof] > most then voted, most = prof, votes[prof] end end
    local skills = store():get('skills', me()) or {}
    if voted and voted ~= name and most * 2 > total and (skills[voted] or P.book(voted)) then name = voted end
    if not name then return nil end
    old = P.book(name)
    -- Q-CRAFT-05: a list sharing no recipe with the book of its name waits until that name has stood 3 s;
    -- Q-CRAFT-06: so does a shorter list (a window still loading: a window never drops a recipe)
    local disjoint, shorter = false, false
    if type(old) == 'table' then
        disjoint = true
        for id in pairs(list) do if type(old[id]) == 'table' then disjoint = false; break end end
        local n, m = 0, 0
        for _, r in pairs(old) do if type(r) == 'table' then n = n + 1 end end
        for _, r in pairs(list) do if type(r) == 'table' then m = m + 1 end end
        if n == 0 then disjoint = false end
        shorter = m < n
    end
    if disjoint or shorter then
        local sig = name .. '|' .. #ids .. '|' .. tostring(ids[1])
        local s = P.suspect
        if not (s and s.sig == sig) then
            P.suspect = {sig = sig, at = clock()}
            later(P.NAME_SETTLE + 0.25, function() P.readSoon(true, 0) end)
            return nil
        end
        if clock() - s.at < P.NAME_SETTLE then return nil end
    end
    P.suspect = nil
    local skill = info and info.name == name and info.skill or 0
    local max = info and info.name == name and info.max or 0
    local s = skills[name]
    if skill > 0 and NS.Readers and NS.Readers.noteSkill then NS.Readers.noteSkill(name, skill, max) end   -- Q-OTHER-23
    if skill <= 0 and type(s) == 'table' then skill, max = s.rank or 0, s.max or 0 end   -- Q-CRAFT-18
    list._skill, list._max = skill, max
    list._at = G.now()
    P.profession = name
    P.stale[name] = nil
    if not sameList(old, list) then
        local all = U.copy(P.all() or {})
        all[name] = list
        store():set('recipes', me(), all)
        P.campItems()
        P.news(name, old, list)
    end
    P.learnBands(name, list, skill)
    P.preload(list)
    P.selected(name)
    return list
end

-- The products, reagents and tools of a list get their item info (the rules decide nothing about an item
-- not loaded, Q-ITEM-02): twenty a second, so a 471-recipe window never stalls a frame (Q-CRAFT-10).
P.PRELOAD_BATCH = 20
local queue, queued, draining = {}, {}, false
function P.preload(list)
    local ids = {}
    for _, r in pairs(list) do
        if type(r) == 'table' then
            ids[#ids + 1] = U.itemId(r.item)
            for _, g in ipairs(r.reagents or {}) do ids[#ids + 1] = U.itemId(g.item) end
            for _, t in ipairs(r.tools or {}) do ids[#ids + 1] = U.itemId(t) end
        end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do
        if id and not queued[id] and not store():get('iteminfo', tostring(id)) then
            queued[id] = true
            queue[#queue + 1] = id
        end
    end
    if draining or #queue == 0 or not (NS.Readers and NS.Readers.readInfo) then return end
    draining = true
    local function batch()
        for _ = 1, P.PRELOAD_BATCH do
            local id = table.remove(queue, 1)
            if not id then draining = false; return end
            queued[id] = nil
            if not store():get('iteminfo', tostring(id)) then NS.Readers.readInfo(id) end
        end
        if #queue == 0 then draining = false; return end
        later(1, batch)
    end
    batch()
end

-- Q-CRAFT-04: every colour a window shows, at which skill, for the account: Forever moved some recipes'
-- thresholds away from the catalogue. bands[profession] = {[spellId] = {orangeMax, yellowMin, yellowMax,
-- greenMin, greenMax, greyMin}}; learned recipes only.
NS.Store.KINDS.bands = 'profession (the colours the windows showed, at which skill: Q-CRAFT-04)'
function P.learnBands(prof, list, skill)
    if not (skill and skill > 0) then return end
    local old = store():get('bands', prof)
    local out
    for _, spell in ipairs(U.keys(list)) do
        local r = list[spell]
        if type(spell) == 'number' and type(r) == 'table' and r.learned and r.diff then
            local was = old and old[spell]
            local b = was and U.copy(was) or {}
            if r.diff == 'orange' then b.orangeMax = math.max(b.orangeMax or 0, skill)
            elseif r.diff == 'yellow' then b.yellowMin = math.min(b.yellowMin or 9999, skill); b.yellowMax = math.max(b.yellowMax or 0, skill)
            elseif r.diff == 'green' then b.greenMin = math.min(b.greenMin or 9999, skill); b.greenMax = math.max(b.greenMax or 0, skill)
            elseif r.diff == 'grey' then b.greyMin = math.min(b.greyMin or 9999, skill) end
            if not U.deepEqual(b, was) then
                out = out or U.copy(old or {})
                out[spell] = b
            end
        end
    end
    if out then store():set('bands', prof, out) end
end

-- A recipe selection waiting for this window (the craft press opened it, PROF-35, Q-CRAFT-15).
function P.selected(name)
    if NS.Craft and NS.Craft.applyPending then pcall(NS.Craft.applyPending, name) end
end

-- A read soon: once a burst of list updates has settled (Q-EVT-06), never while the press's crafts are
-- still casting (Q-EVT-07): after them.
local wantForce, lastAsk, waiting, quietFor = false, 0, false, 0
function P.readSoon(force, delay)
    delay = delay or P.LIST_QUIET
    wantForce = wantForce or force or false
    lastAsk = clock()
    quietFor = waiting and math.max(quietFor, delay) or delay
    if waiting then return end
    waiting = true
    local function try()
        local quiet = quietFor - (clock() - lastAsk)
        if quiet > 0.001 then return later(quiet, try) end
        if NS.Craft and NS.Craft.busy and NS.Craft.busy() then return later(P.LIST_QUIET, try) end
        waiting = false
        local f = wantForce
        wantForce = false
        P.read(f)
    end
    later(delay, try)
end

---------------------------------------------------------------------------------------------------
-- Learned away from the window (Q-CRAFT-11, Q-EVT-08, Q-EVT-09).

local function knowsSpell(spell)
    if type(_G.IsPlayerSpell) == 'function' then return G.call('IsPlayerSpell', spell) and true or false end   -- Q-SPELL-08
    if type(_G.IsSpellKnown) == 'function' then return G.call('IsSpellKnown', spell) and true or false end
    return nil
end

-- Mark recipes now learned: NEW_RECIPE_LEARNED's id at once, the rest by asking the client. Where the
-- client cannot say, the next open reads the window again. Returns how many were marked.
function P.relearn(learnedId)
    local all = P.all()
    learnedId = tonumber(learnedId)
    if not all then return 0 end
    local canAsk = type(_G.IsPlayerSpell) == 'function' or type(_G.IsSpellKnown) == 'function'
    local out, names, found = nil, {}, false
    for _, prof in ipairs(U.keys(all)) do
        local book = all[prof]
        if type(book) == 'table' then
            for spell, r in U.spairs(book) do
                if type(r) == 'table' then
                    if spell == learnedId then found = true end
                    local teach = learnedId and spell == learnedId and NS.Craft and NS.Craft.taught and NS.Craft.taught()
                    local yes = r.learned == false and ((learnedId ~= nil and spell == learnedId) or (canAsk and knowsSpell(spell)))
                    if yes or (teach and r.recipe ~= teach) then
                        out = out or U.copy(all)
                        local e = out[prof][spell]
                        if yes then e.learned = true; names[#names + 1] = prof .. ': learned ' .. tostring(r.name) .. '.' end
                        if teach then e.recipe = teach end                 -- the item that taught it
                    end
                end
            end
        end
    end
    if learnedId and not found then for prof in pairs(all) do P.stale[prof] = true end end
    if not canAsk and not learnedId then for prof in pairs(all) do P.stale[prof] = true end end
    if out then
        store():set('recipes', me(), out)
        P.campItems()
        table.sort(names)
        for _, line in ipairs(names) do sayOnce(line) end
    end
    return #names
end

---------------------------------------------------------------------------------------------------
-- Events (Q-EVT-13: TRADE_SKILL_SHOW and TRADE_SKILL_CLOSE, not _CLOSED).

local function on(event, fn) pcall(G.on, event, fn) end         -- Q-EVT-01

on('TRADE_SKILL_SHOW', function()
    P.up, P.profession, P.shownAt = true, nil, clock()
    P.readSoon(false, P.READ_AFTER)
end)
on('TRADE_SKILL_LIST_UPDATE', function() if P.up then P.readSoon(false) end end)
on('TRADE_SKILL_CLOSE', function() P.up, P.profession = false, nil end)
on('NEW_RECIPE_LEARNED', function(_, id)
    pcall(P.relearn, id)                                          -- that one at once
    later(P.RELEARN_AFTER, function() P.relearn() end)            -- the rest a moment later
    if P.up then P.readSoon(true) end                             -- with the window open, all of it
end)
on('TRAINER_CLOSED', function() later(P.RELEARN_AFTER, function() P.relearn() end) end)
on('LEARNED_SPELL_IN_TAB', function() later(P.RELEARN_AFTER, function() P.relearn() end) end)   -- Q-UNSURE-04
local loginChecked = false
on('PLAYER_ENTERING_WORLD', function()
    if loginChecked then return end
    loginChecked = true
    later(P.LOGIN_RELEARN, function() P.relearn() end)
end)

-- /af recipes: what has been read of each window, for this character.
NS.commands = NS.commands or {}
NS.commands.recipes = function()
    local all = P.all()
    if not all then G.say('No profession window read yet on this character.'); return end
    for _, prof in ipairs(U.keys(all)) do
        local list = all[prof]
        local n, learned = 0, 0
        for _, r in pairs(list) do if type(r) == 'table' then n = n + 1; if r.learned then learned = learned + 1 end end end
        local mins = math.floor((G.now() - (list._at or G.now())) / 60)
        G.say(string.format('%s: %d recipes, %d learned, skill %d/%d, read %d min ago', prof, n, learned,
            list._skill or 0, list._max or 0, mins))
    end
end

---------------------------------------------------------------------------------------------------
-- PROF-61 (11-20, the route overhaul: "this needs to be BULLET PROOF"): every craft is recorded, so the chance of a
-- point is his game's, not a guess: its colour in his window, what Classic's rule expected at his skill (Forever's
-- yellow and grey for it, Rules/Routes.lua), and whether the game said "Your skill in X has increased" just after it.
-- Kept in the account's skillUps fact: {[prof] = {[colour] = {n, ups, expected}}}.
P.SKILL_AFTER = 3              -- seconds after a craft its skill message still counts for it (ours)
-- PROF-61a (11-21: "i'm putting all my points into professions ... we'll be getting EXTRA skill ups so it might happen
-- sooner you know? we need to be recalculating when we get those extra skillups from the legacy points"): every point a
-- craft or a gather gives is counted, two or more too (the skill's new rank in its message against the rank before), the
-- newest weighing most: each record weighs the ones before it down by P.DECAY (about the last 50 count, ours), so the
-- measure follows the legacy points as they are spent. A recipe whose window says it gives more than one skill-up is
-- expected to give that many.
P.DECAY = 0.98
P.MAX_POINTS = 5               -- points one craft or gather is ever counted for (a stale rank read, ours)
P.rankSeen = {}
P.lastCraft = nil
local function weighed(m)
    return {n = (m and m.n or 0) * P.DECAY, ups = (m and m.ups or 0) * P.DECAY, expected = (m and m.expected or 0) * P.DECAY}
end
P.weighed = weighed
function P.noteCraft(prof, r, skill)
    local RT = NS.Routes
    local colour = r.diff
    if not (NS.store and colour and (colour == 'orange' or colour == 'yellow' or colour == 'green' or colour == 'grey')) then
        return nil
    end
    local exp = colour == 'orange' and 1 or 0
    local f = RT and RT.find(prof, r)
    if f and (colour == 'yellow' or colour == 'green') and f.grey and f.yellow and f.grey > f.yellow and skill then
        exp = math.max(0, math.min(1, (f.grey - skill) / (f.grey - f.yellow)))
    end
    exp = exp * math.max(1, tonumber(r.skillUps) or 1)                   -- PROF-61a: the window's skill-ups
    local all = U.copy(NS.store:get('skillUps', 'account') or {})
    all[prof] = all[prof] or {}
    local m = weighed(all[prof][colour])
    m.n, m.expected = m.n + 1, m.expected + exp
    all[prof][colour] = m
    NS.store:set('skillUps', 'account', all)
    if skill and skill > (P.rankSeen[prof] or 0) then P.rankSeen[prof] = skill end
    P.lastCraft = {prof = prof, colour = colour, at = G.clock(), counted = false}
    return P.lastCraft
end

-- PROF-61a: the points one skill message stands for: its rank against the rank seen before (1 when either is unknown).
function P.pointsOf(prof, rank)
    local before = P.rankSeen[prof]
    local n = 1
    if rank and before then n = rank - before end
    if rank and (not before or rank > before) then P.rankSeen[prof] = rank end
    if n < 1 then n = (rank and before) and 0 or 1 end
    return math.min(n, P.MAX_POINTS)
end
-- FARM-32: a herb or ore gathered: counted for its colour; the skill's line may come just before the loot or after it
P.lastSkillUp = {}
P.GATHER_BEFORE = 3        -- seconds: a skill line this soon before a gather's loot is its point (ours)
function P.noteGather(prof, colour, exp)
    if not (NS.store and prof and colour) then return nil end
    local all = U.copy(NS.store:get('skillUps', 'account') or {})
    all[prof] = all[prof] or {}
    local m = weighed(all[prof][colour])                                     -- PROF-61a: the newest weigh most
    m.n, m.expected = m.n + 1, m.expected + (exp or 0)
    local before = P.lastSkillUp[prof]
    local counted = before and G.clock() - before.at <= P.GATHER_BEFORE or false
    if counted then m.ups = m.ups + (before.n or 1); P.lastSkillUp[prof] = nil end
    all[prof][colour] = m
    NS.store:set('skillUps', 'account', all)
    P.lastCraft = {prof = prof, colour = colour, at = G.clock(), counted = counted}
    return P.lastCraft
end

function P.noteSkillUp(prof, rank)
    local n = P.pointsOf(prof, rank)                                          -- PROF-61a: every point it stands for
    if n <= 0 then return false end
    local c = P.lastCraft
    if not (c and NS.store and c.prof == prof and G.clock() - c.at <= P.SKILL_AFTER) then
        local was = P.lastSkillUp[prof]
        P.lastSkillUp[prof] = {at = G.clock(), n = ((was and G.clock() - was.at <= P.GATHER_BEFORE) and was.n or 0) + n}
        return false
    end
    c.counted = true
    local all = U.copy(NS.store:get('skillUps', 'account') or {})
    local m = all[prof] and all[prof][c.colour]
    if not m then return false end
    m.ups = (m.ups or 0) + n
    NS.store:set('skillUps', 'account', all)
    return true
end
G.on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellId)
    if unit ~= 'player' or not NS.store or not spellId then return end
    local key = G.charKey()
    local rec = NS.store:get('recipes', key)
    for prof, book in pairs(type(rec) == 'table' and rec or {}) do
        local r = type(book) == 'table' and (book[spellId] or book[tostring(spellId)])
        if type(r) == 'table' and r.learned then
            local sk = NS.store:get('skills', key)
            P.noteCraft(prof, r, sk and type(sk[prof]) == 'table' and sk[prof].rank or nil)
            return
        end
    end
end)
G.on('CHAT_MSG_SKILL', function(_, text)
    -- 11-22 (Idlewood: "attempt to index local 'text' (a secret string value ...)"): a secret value is never read
    if G.call('issecretvalue', text) == true then return end
    local prof = type(text) == 'string' and text:match('[Yy]our skill in (.-) has increased')
    if prof then P.noteSkillUp(prof, tonumber(text:match('increased to (%d+)'))) end
    -- BAG-37b (11-25: Comprehension never read, Forever lists no skill lines): the rank the game names is kept
    local rank = prof and tonumber(text:match('increased to (%d+)'))
    if rank and NS.Readers and NS.Readers.noteSkill then pcall(NS.Readers.noteSkill, prof, rank) end
end)
