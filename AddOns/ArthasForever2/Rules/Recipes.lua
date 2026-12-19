-- Recipes: where a recipe a character has not learned comes from, and learning one (RULES.md PROF-25..30,
-- AH-56). Pure: facts and reference data through ctx, never the game.
--   * What a profession's trainers teach: the guide's lessons (guide.trainers, guide.lessons) with the
--     live trainer lists laid over them (the `trainer` facts: a live read wins, docs/history/FACTS.md principle 2).
--   * The recipe items the account knows: held ones and the vendors seen (their names say what they
--     teach: "Pattern: Red Linen Bag" teaches "Red Linen Bag").
--   * PROF-26: where an unlearned recipe is got: one held is read; else the house, unless a vendor nearby
--     sells it for less; else a vendor; a trainer seen teaching it wins when not dearer.
--   * The rules: PROF-28 (learn the recipe in the bags first), PROF-29 (the trainer's lesson for a recipe
--     the path learns), AH-56 (a pattern from the house or a vendor). The path itself is Rules/Prof.lua's.
--   * Merchant's Favor (CRATE-18..20): RC.favorSource is where a gear recipe sold only for Favor comes from,
--     for the gear plan's picks (never the skill path's: Favor buys the crafter's own gear recipes); the
--     CRATE-19 rule spends each character's Favor on the picked ones, weapons first, while it lasts.
local _, NS = ...
local U, K = NS.U, NS.Know
local RC = {}
NS.Recipes = RC

-- Recipe items (class 9) by subclass, to the profession that learns them (Q-ITEM-24; Bag.lua's table).
RC.PROF_OF_SUB = {[1] = 'Leatherworking', [2] = 'Tailoring', [3] = 'Engineering', [4] = 'Blacksmithing',
    [5] = 'Cooking', [6] = 'Alchemy', [7] = 'First Aid', [8] = 'Enchanting', [9] = 'Fishing'}
-- Rank lessons (Q-CRAFT-25): the cap each lifts, the skill and level it needs, the guide's fee when no
-- trainer list names it.
RC.RANKS = {
    {word = 'Journeyman', from = 75, to = 150, skill = 50, level = 10, cost = 500},
    {word = 'Expert', from = 150, to = 225, skill = 125, level = 20, cost = 5000},
    {word = 'Artisan', from = 225, to = 300, skill = 200, level = 35, cost = 50000},
}
RC.RANK_WORD = {Apprentice = true, Journeyman = true, Expert = true, Artisan = true, Master = true}
-- The word a trainer's rank lessons use for the profession ("Journeyman Tailor"), to know a live trainer
-- the guide has not heard of.
RC.WORD = {Alchemy = 'Alchem', Blacksmithing = 'Blacksmith', Enchanting = 'Enchant', Engineering = 'Engineer',
    Leatherworking = 'Leatherwork', Tailoring = 'Tailor', Cooking = 'Cook', ['First Aid'] = 'First Aid',
    Herbalism = 'Herbalis', Mining = 'Min', Skinning = 'Skinn', Fishing = 'Fish'}

local function lower(s) return tostring(s or ''):lower() end
-- The plan may pause in these long walks, a slice a frame (Core/Planner.lua P.deepTick)
local function tick() NS.Planner.deepTick() end
local function id(item) return U.itemId(item) or 0 end

-- DATA-13a: a profession trainer whose window showed this character nothing ("You'll need more training
-- before I can share my knowledge with you": Georgio Bolero, an Artisan trainer, at Journeyman Tailoring)
-- is passed over until its cap in that profession rises: {[npc] = {prof, max, at}}.
NS.Store.KINDS.trainerRefused = 'character'

-- What a recipe item teaches, by its name ("Plans: Copper Chain Belt" teaches "Copper Chain Belt").
function RC.teaches(name)
    if type(name) ~= 'string' then return nil end
    return (name:gsub('^[^:]+:%s*', ''))
end

-- One memo a plan (keyed by the plan's view), so hundreds of recipes are indexed once.
local memos = setmetatable({}, {__mode = 'k'})
function RC.memo(ctx, key, fn)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    local v = m[key]
    if v == nil then
        v = fn()
        if v == nil then v = false end
        m[key] = v
    end
    return v or nil
end

-- A context for another character, to ask what it holds and knows (reads only).
function RC.ctxFor(ctx, char)
    if char == ctx.char then return ctx end
    return NS.Rules.context(ctx.view, char, nil, ctx.rule, ctx.out)
end

-- 'A' or 'H' from the character's faction, nil when not read (then every trainer counts).
function RC.side(ctx)
    local f = ctx:me().faction
    if f == 'Alliance' then return 'A' elseif f == 'Horde' then return 'H' end
    return nil
end

local function friendly(ctx, npc, side)
    if not side then return true end
    local n = ctx:ref('guide.npcs', npc)
    return not n or tostring(n[2] or ''):find(side, 1, true) ~= nil
end

-- A rank lesson's word ("Journeyman"), or nil.
local function rankWord(name, item)
    local w = tostring(name or ''):match('^(%a+)')
    if w and RC.RANK_WORD[w] and (item == nil or item == 0) then return w end
    return nil
end

---------------------------------------------------------------------------------------------------
-- Trainers and their lessons.

-- The trainers of a profession this character's faction may use: the guide's, then live ones the guide
-- does not know whose list names the profession. Sorted npc ids.
-- PROF-60a (11-20): a specialization's trainer (its guide entry's third field, the spell it needs: Gnomish or Goblin
-- Engineering, Armorsmith, Dragonscale ...) only for a character the game said knows that spell.
function RC.specs(ctx)
    local s = ctx:mine('spells')
    local out = {}
    for k in pairs(type(s) == 'table' and type(s.specs) == 'table' and s.specs or {}) do out[#out + 1] = tostring(k) end
    table.sort(out)
    return out
end

function RC.trainers(ctx, prof)
    local side = RC.side(ctx)
    local specs = RC.specs(ctx)
    local has = {}
    for _, k in ipairs(specs) do has[k] = true end
    return RC.memo(ctx, 'trainers:' .. prof .. ':' .. tostring(side) .. ':' .. table.concat(specs, ','), function()
        local out, seen = {}, {}
        local guide = ctx.view:refAll('guide.trainers')
        for i, npc in ipairs(U.keys(guide)) do
            if i % 50 == 0 then tick() end
            local t = guide[npc]
            local need = type(t) == 'table' and type(t[3]) == 'number' and t[3] or nil     -- a weapon master's are skills
            if type(t) == 'table' and t[1] == prof and friendly(ctx, npc, side) and (not need or has[tostring(need)]) then
                out[#out + 1] = npc; seen[npc] = true
            end
        end
        local word = RC.WORD[prof]
        for _, npc in ipairs(ctx:keys('trainer')) do
            local f = not seen[npc] and not guide[npc] and ctx:fact('trainer', npc)
            if f and f.tradeskill and word then
                for _, s in ipairs(f.services or {}) do
                    if rankWord(s.name) and tostring(s.name):find(word, 1, true) then out[#out + 1] = npc; seen[npc] = true; break end
                end
            end
        end
        table.sort(out, function(a, b) return tostring(a) < tostring(b) end)
        return out
    end) or {}
end

-- What the trainers of a profession teach: {byItem = {[item id] = L}, byName = {[lower name] = L},
-- ranks = {[word] = L}}, L = {name, cost, skill, level, item, npcs, live, category}. A live list's
-- cost and category win over the guide's (DATA-13: trainers seen first; the guide only where none
-- seen teaches it).
-- OTHER-14 (11-27, his stutter report: the route's pieces): the key's side and specialisations read once a plan and
-- character, not at each of the thousands of lessons asked.
local lessonKeys = setmetatable({}, {__mode = 'k'})
local function lessonKey(ctx)
    local byView = lessonKeys[ctx.view]
    if not byView then byView = {}; lessonKeys[ctx.view] = byView end
    local k = byView[ctx.char]
    if not k then
        k = tostring(RC.side(ctx)) .. ':' .. table.concat(RC.specs(ctx), ',')
        byView[ctx.char] = k
    end
    return k
end
-- and the answer itself kept a plan, character and profession: no key made or function built at each ask
local lessonsAt = setmetatable({}, {__mode = 'k'})
function RC.lessons(ctx, prof)
    local byView = lessonsAt[ctx.view]
    if not byView then byView = {}; lessonsAt[ctx.view] = byView end
    local byChar = byView[ctx.char]
    if not byChar then byChar = {}; byView[ctx.char] = byChar end
    local v = byChar[prof]
    if v == nil then
        v = RC.lessonsOf(ctx, prof) or false
        byChar[prof] = v
    end
    return v or nil
end
function RC.lessonsOf(ctx, prof)
    return RC.memo(ctx, 'lessons:' .. prof .. ':' .. lessonKey(ctx), function()
        local side = RC.side(ctx)
        local idx = {byItem = {}, byName = {}, ranks = {}}
        local function add(e, npc)
            local key = lower(e.name)
            local L = idx.byName[key]
            if not L then
                L = {name = e.name, cost = e.cost, skill = e.skill, level = e.level, item = e.item, npcs = {}}
                idx.byName[key] = L
                if e.item and e.item > 0 then idx.byItem[e.item] = L end
                local w = rankWord(e.name, e.item)
                if w then idx.ranks[w] = L end
            end
            local has = false
            for _, n in ipairs(L.npcs) do if n == npc then has = true end end
            if not has then L.npcs[#L.npcs + 1] = npc end
            return L
        end
        for _, npc in ipairs(RC.trainers(ctx, prof)) do
            tick()
            local t = ctx:ref('guide.trainers', npc)
            local list = type(t) == 'table' and t[2] and ctx:ref('guide.lessons', t[2])
            for _, e in ipairs(type(list) == 'table' and list or {}) do
                add({name = e[1], cost = e[2], skill = e[3], level = e[4], item = tonumber(e[5])}, npc)
            end
        end
        for _, npc in ipairs(RC.trainers(ctx, prof)) do
            local f = ctx:fact('trainer', npc)
            for _, s in ipairs(f and f.services or {}) do
                if s.name then
                    local L = idx.byName[lower(s.name)] or add({name = s.name, cost = s.cost, level = s.level}, npc)
                    L.live, L.category = true, s.category
                    if s.cost then L.cost = s.cost end
                    L.liveNpcs = L.liveNpcs or {}
                    L.liveNpcs[npc] = true
                end
            end
        end
        -- DATA-13: who teaches it, like what it costs: the trainers seen teaching it; the guide's only where
        -- no trainer seen does (11-17: "Learn Green Woolen Vest" went to the guide's Georgio Bolero, 139 yd
        -- off, though Sellandus was seen teaching it)
        for _, L in pairs(idx.byName) do
            -- Q-TRAIN-09 (11-23, his partner sent past Geofram Bouldertoe for Expert Miner: her own reads of Geofram and Brock
            -- Stoneseeker did not list it, and DATA-09a had dropped them for it): a trainer's list as read is no proof of
            -- what it does not teach (a rank shows once it can be learned), so the guide's trainers stay
            if L.liveNpcs then L.npcs = U.keys(L.liveNpcs); L.liveNpcs = nil end
            table.sort(L.npcs, function(a, b) return tostring(a) < tostring(b) end)
        end
        return idx
    end) or {byItem = {}, byName = {}, ranks = {}}
end

-- DATA-13a: the trainers of a list this character can use now: not one that showed it nothing at its
-- present cap in the profession.
function RC.open(ctx, prof, npcs)
    local refused = ctx:mine('trainerRefused') or {}
    local _, max = ctx:skill(prof)
    local out = {}
    for _, npc in ipairs(npcs or {}) do
        local r = refused[npc] or refused[tostring(npc)]
        if not (r and r.prof == prof and r.max == (max or 0)) then out[#out + 1] = npc end
    end
    return out
end

-- The lesson that teaches a recipe entry (by the item it makes, else by its name: Q-CRAFT-26).
function RC.lessonFor(ctx, prof, r)
    local idx = RC.lessons(ctx, prof)
    return (r.item and idx.byItem[id(r.item)]) or idx.byName[lower(r.name)]
end

---------------------------------------------------------------------------------------------------
-- Recipe items.

-- Every recipe item the account knows, by profession and what it teaches: {[prof] = {[lower name] =
-- {item, ...}}}. From what the planned characters hold and what the vendors seen sell (PROF-25: "a vendor
-- seen"); a name says what it teaches. The house's patterns count once one of these has named them (the
-- price feed has no names, and the whole guide would weigh down every snapshot).
function RC.items(ctx)
    return RC.memo(ctx, 'items', function()
        local out, seen = {}, {}
        local function add(item)
            item = tostring(item)
            if seen[item] then return end
            seen[item] = true
            local i = ctx:info(item)
            if not i or i.class ~= K.CLASS.recipe then return end
            local prof = RC.PROF_OF_SUB[i.sub or -1]
            local t = RC.teaches(i.name)
            if not prof or not t then return end
            out[prof] = out[prof] or {}
            local key = lower(t)
            out[prof][key] = out[prof][key] or {}
            table.insert(out[prof][key], item)
        end
        for _, c in ipairs(ctx:keys('identity')) do
            for i, h in ipairs(ctx.out.holdingsOf(c)) do
                if i % 50 == 0 then tick() end
                add(h.item)
            end
        end
        for i, key in ipairs(ctx:keys('sells')) do
            if i % 50 == 0 then tick() end
            add(key)
        end
        for _, p in pairs(out) do for _, list in pairs(p) do table.sort(list) end end
        return out
    end) or {}
end

-- The recipe items that teach a recipe entry of a profession.
function RC.itemsFor(ctx, prof, r)
    local p = RC.items(ctx)[prof]
    return p and p[lower(r.name)] or {}
end

-- Whether a recipe item can be learned by this character now: its profession is known, its window
-- read and the recipe not learned there (PROF-30: a learned one is never bought again), and the level
-- is there. PROF-28a (11-16: "Learn Blood Sausage" offered at Cooking 2, the recipe asking 60): the skill
-- its tooltip asks is there too, and no other character levels the profession (MAIL-11: the recipe goes
-- to that one, MAIL-07).
-- A rank's book (P.SPECIAL_RANKS' item): {name = 'Expert Cooking', rank = true} when this character is at the
-- cap it raises, false when it is not (learned already, or not yet), nil when the item is no rank's book.
function RC.rankBook(ctx, prof, item)
    local P = NS.Prof
    local ranks = P and P.SPECIAL_RANKS and P.SPECIAL_RANKS[prof]
    if not ranks then return nil end
    local key = tostring(U.itemId(item) or item)
    local skill = ctx:mine('skills')
    local cap = type(skill) == 'table' and type(skill[prof]) == 'table' and skill[prof].max or nil
    for from, r in pairs(ranks) do
        if r.item == key then
            if cap ~= from then return false end
            return {name = tostring(r.word) .. ' ' .. prof, rank = true}
        end
    end
    return nil
end

-- `skillAt`: the skill to judge it at (PROF-28b: what this visit's crafts reach), else the skill now.
function RC.learnable(ctx, item, skillAt)
    local i = ctx:info(item)
    if not i or i.class ~= K.CLASS.recipe then return nil end
    local prof = RC.PROF_OF_SUB[i.sub or -1]
    if not prof or not ctx:skill(prof) or (ctx:skill(prof) or 0) <= 0 then return nil end
    if (i.req or 0) > ctx:level() then return nil end
    local need = ctx:flags(item).reqSkill
    if need and (skillAt or ctx:skill(prof) or 0) < need then return nil end
    local lead = NS.Prof and NS.Prof.leveler and NS.Prof.leveler(ctx.view, prof)
    if lead and lead ~= ctx.char then return nil end
    -- PROF-28c (11-17: the Expert Cookbook bought from Shandrina was banked as "a recipe to learn"): a rank's
    -- book (PROF-09's) teaches no recipe of the window but the next rank: learnable at the cap it raises
    local rank = RC.rankBook(ctx, prof, item)
    if rank ~= nil then return rank and prof or nil, rank or nil end
    local book = ctx:mine('recipes')
    book = book and book[prof]
    if type(book) ~= 'table' then return nil end                          -- never read: unknown
    local t = lower(RC.teaches(i.name))
    for _, r in (NS.Prof and NS.Prof.each or U.spairs)(book) do
        if type(r) == 'table' and (lower(r.name) == t or (r.recipe and tostring(r.recipe) == tostring(item))) then
            if r.learned then return nil end
            return prof, r
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- Merchant's Favor (CRATE-18, CRATE-19, CRATE-20).

-- CRATE-19 (with CRATE-18, CRATE-20): where an unlearned gear recipe sold only for Merchant's Favor comes
-- from: {kind = 'vendor', cost = 0 (Favor and gold buy different things), favor, standing, item (the
-- recipe item), npc, name, ready, skill, own = true}, or nil. Favor recipes bind on pickup and so does
-- their gear: only gear this character can wear (the gear plan keeps a Favor piece for its crafter).
-- Ready only when the Favor and the Commerce Authority standing it read (CRATE-18) cover the price and the
-- standing its price tier asks (CRATE-20), and the level and the recipe's skill are there. Unknown Favor
-- or standing: nil (never a guess). Only the gear plan asks this (Rules/Prof.lua); RC.source leaves Favor
-- out, so the skill path never spends it.
function RC.favorSource(ctx, prof, r)
    local C, G = NS.Crate, NS.Gear
    if not (C and G) or type(r) ~= 'table' or r.learned or not r.item then return nil end
    local info = ctx:info(r.item)
    if not (info and G.isGear(r.item, info)) then return nil end
    if not G.ownType(ctx:class(), ctx:level(), info) then return nil end
    local fav = C.favorOf(ctx)
    if not (fav and fav.amount) then return nil end
    local best
    for _, item in ipairs(RC.itemsFor(ctx, prof, r)) do
        for _, o in ipairs(C.favorOffers(ctx, item)) do
            if not best or o.favor < best.o.favor then best = {item = item, o = o} end
        end
    end
    if not best then return nil end
    local o = best.o
    local rinfo = ctx:info(best.item)
    local need = ctx:flags(best.item).reqSkill
    local standing = o.standing ~= nil and fav.standing ~= nil and fav.standing >= o.standing
    local ready = fav.amount >= o.favor and standing and (rinfo and rinfo.req or 0) <= ctx:level()
        and (not need or (ctx:skill(prof) or 0) >= need)
    return {kind = 'vendor', cost = 0, favor = o.favor, standing = o.standing, item = best.item, npc = o.npc,
        name = o.name, ready = ready and true or false, skill = need, own = true}
end

-- CRATE-19a (11-19: "we need to switch our strategy to gold first ... if the item it actually crafts is not 'Binds when
-- picked up' ... we can sell it"; "1. yes"): what a Favor recipe's product earns. nil and why when it binds on pickup, its
-- sales are not confirmed (AH-59c), or its parts cost more than it sells for. {each (copper a craft after the cut),
-- perDay (crafts a day at a tenth of its confirmed sales), day (copper a day), payback (days its Favor, in crate gold,
-- takes to come back), favorGold}.
RC.PAYBACK_MAX = 30          -- CRATE-19a: a recipe that takes longer to pay back its Favor is not bought for gold (ours)
function RC.goldPerFavor(ctx)
    local C = NS.Crate
    if not (C and C.picks) then return nil end
    return RC.memo(ctx, 'gpf:' .. tostring(ctx.char), function()               -- once a plan a character
        -- guarded where the plan may still pause (Core/Planner.lua P.protect, 11-21: a pcall here lost the gold a Favor)
        local ok, _, best = NS.Planner.protect(C.picks, ctx, {})
        return ok and best and best.per and math.max(0, best.per) or nil              -- CRATE-07a: never under nothing
    end)
end
function RC.favorProfit(ctx, r, favor, gpf)
    local E, H, P = NS.Earn, NS.HouseRules, NS.Prof
    if not (E and E.confirmed and H and P and P.cost and type(r) == 'table' and r.item) then return nil, 'not known' end
    local product = tostring(r.item)
    local info = ctx:info(product)
    if not info then return nil, 'not loaded' end
    if info.bind == 1 then return nil, 'binds on pickup' end
    local ok, soldP = E.confirmed(ctx, product)
    if not ok then return nil, soldP end
    soldP = (soldP and soldP > 0) and soldP or ctx:usual(product)
    if not soldP or soldP <= 0 then return nil, 'no price' end
    local qty = math.max(1, tonumber(r.qty) or 1)
    local parts = P.cost(ctx, r, 1) or 0
    local each = math.floor(soldP * qty * (1 - H.CUT)) - parts
    if each <= 0 then return nil, 'its parts cost more than it sells for' end
    local perDay = (E.soldPerDay(ctx, product) or 0) * E.VENDOR_DAY_SHARE / qty
    local out = {each = each, perDay = perDay, day = math.floor(each * perDay), soldP = soldP}
    gpf = gpf or RC.goldPerFavor(ctx)
    if favor and gpf then
        out.favorGold = math.floor(favor * gpf)
        if out.day > 0 then out.payback = out.favorGold / out.day end
    end
    return out
end

-- CRATE-19a: this character's unlearned recipes sold for Favor whose products earn, best payback first:
-- {{r, prof, item (the recipe item), favor, npc, name, standing, ready, p}}.
function RC.favorProfits(ctx)
    return RC.memo(ctx, 'favorProfits:' .. tostring(ctx.char), function() return RC.favorProfitsNow(ctx) end) or {}
end
function RC.favorProfitsNow(ctx)
    local C = NS.Crate
    local fav = C and C.favorOf(ctx)
    local rec = ctx:mine('recipes') or {}
    local gpf = RC.goldPerFavor(ctx)
    local out = {}
    local P = NS.Prof
    for _, prof in ipairs(U.keys(rec)) do
        local book = rec[prof]
        -- only a profession this character levels (PROF-02: the one cook, the leveler the Settings page names)
        if type(book) == 'table' and not (P and P.levels and not P.levels(ctx.view, ctx.char, prof)) then
            for _, spell in ipairs(U.keys(book)) do
                tick()                                                 -- 11-21 (Ashgrove's stutter report): one a recipe
                local r = book[spell]
                if type(r) == 'table' and r.learned == false and r.item then
                    local best
                    for _, item in ipairs(RC.itemsFor(ctx, prof, r)) do
                        for _, o in ipairs(C.favorOffers(ctx, item)) do
                            if not best or o.favor < best.o.favor then best = {item = item, o = o} end
                        end
                    end
                    if best then
                        local p = RC.favorProfit(ctx, r, best.o.favor, gpf)
                        if p and p.day > 0 and (not p.payback or p.payback <= RC.PAYBACK_MAX) then
                            local rinfo = ctx:info(best.item)
                            local need = ctx:flags(best.item).reqSkill
                            local o = best.o
                            -- CRATE-20: the cheapest tier is open to all, its standing never read or not
                            local open = C.TIER_STANDING and C.TIER_STANDING[1]
                            local standing = o.standing == nil or (open and o.standing <= open)
                                or (fav and fav.standing ~= nil and fav.standing >= o.standing)
                            local levelOk = (rinfo and rinfo.req or 0) <= ctx:level()
                            local have = ctx:skill(prof) or 0
                            local able = fav and standing and levelOk and true or false
                            local ready = able and (not need or have >= need)
                            -- CRATE-19b: within a batch of skill (PROF-07's 10) it is coming soon: its Favor is held for it
                            local soon = not ready and able and need and have + (P and P.BATCH or 10) >= need
                            out[#out + 1] = {r = r, prof = prof, item = best.item, favor = o.favor, npc = o.npc, name = o.name,
                                standing = o.standing, ready = ready and true or false, soon = soon and true or nil, skill = need, p = p,
                                able = able, gap = need and math.max(0, need - have) or 0}           -- CRATE-04c: how far
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local pa, pb = a.p.payback or math.huge, b.p.payback or math.huge
        if pa ~= pb then return pa < pb end
        if a.p.day ~= b.p.day then return a.p.day > b.p.day end
        return tostring(a.item) < tostring(b.item)
    end)
    return out
end

---------------------------------------------------------------------------------------------------
-- PROF-26: where an unlearned recipe comes from, for this character.
-- Returns {kind = 'held'|'house'|'vendor'|'trainer', cost, item (the recipe item), npc, lesson, npcs,
-- ready (learnable now), skill (the lesson's)} or nil.
RC.NEAR_ZONE = true      -- PROF-26 "a vendor within 2,000 yd": rules have no position, so the vendor in
                         -- this zone is the near one (ours)

function RC.source(ctx, prof, r)
    if r.learned then return nil end
    local skill = ctx:skill(prof) or 0
    local level = ctx:level()
    local zone = ctx:where().zone
    local items = RC.itemsFor(ctx, prof, r)
    -- PROF-26a (11-17: Plans: Hardened Iron Shortsword, "Requires Blacksmithing (135)", bought at 110 for
    -- the next craft, then banked as not learnable yet): ready only at the skill its tooltip asks
    local function skillOk(item)
        local need = ctx:flags(item).reqSkill
        return not need or skill >= need, need
    end
    -- 1. one held: read it (PROF-28 learns it where he stands)
    for _, item in ipairs(items) do
        if ctx:held(item) - ctx:held(item, 'worn') > 0 then
            local i = ctx:info(item)
            local sOk, need = skillOk(item)
            return {kind = 'held', cost = 0, item = item, ready = (i and i.req or 0) <= level and sOk, skill = need}
        end
    end
    -- 2. the house, unless a vendor nearby sells it for less; else a vendor (a recipe vendor's stock is
    -- often limited: one is enough). A Favor-only recipe is the Favor's (Ctx:sellers leaves it out).
    local house, near, far
    for _, item in ipairs(items) do
        local i = ctx:info(item)
        local sOk, need = skillOk(item)
        local ok = (i and i.req or 0) <= level and sOk
        local u = ctx:usual(item)
        if u and (not house or u < house.cost) then house = {kind = 'house', cost = u, item = item, ready = ok, skill = need} end
        for _, s in ipairs(ctx:sellers(item)) do
            if s.price then
                local o = {kind = 'vendor', cost = s.price, item = item, npc = s.npc, name = s.name, ready = ok, skill = need}
                local isNear = RC.NEAR_ZONE and zone and s.place and s.place.zone == zone
                if isNear and (not near or o.cost < near.cost) then near = o end
                if not far or o.cost < far.cost then far = o end
            end
        end
    end
    local best
    if house then
        best = house
        if near and near.cost < house.cost then best = near end
    else
        best = far
    end
    -- 3. a trainer seen teaching it wins when not dearer; a trainer only in the guide when nothing else
    local L = RC.lessonFor(ctx, prof, r)
    local npcs = L and RC.open(ctx, prof, L.npcs) or {}
    if L and L.category ~= 'used' and #npcs > 0 then                          -- DATA-13a
        -- PROF-29b (11-20, Bumblewit: Light Leather Pants "unavailable" on a list read below its 95, at Leatherworking 111): a
        -- lesson the list showed unavailable is ready once the skill and level it asks are there; a trainer that still
        -- refuses is DATA-13a's
        local met = L.skill ~= nil and (L.skill or 0) <= skill and (L.level or 0) <= level
        local ready = (L.category == 'available') or ((L.category == nil or L.category == 'unavailable') and met)
            or (L.category == nil and L.skill == nil and (L.level or 0) <= level)
        local t = {kind = 'trainer', cost = L.cost or 0, lesson = L.name, npcs = npcs, skill = L.skill, ready = ready}
        if not best or (L.live and t.cost <= best.cost) then best = t end
    end
    return best
end

-- The lowest skill above `skill` (and within the cap) at which a trainer teaches this profession a recipe
-- not learned yet: a green may be used to get there (PROF-14).
function RC.nextUnlock(ctx, prof, skill, max)
    local book = ctx:mine('recipes')
    book = book and book[prof]
    local learned = {}
    for _, r in (NS.Prof and NS.Prof.each or U.spairs)(type(book) == 'table' and book or {}) do
        if type(r) == 'table' and r.learned then learned[lower(r.name)] = true end
    end
    local best
    for key, L in pairs(RC.lessons(ctx, prof).byName) do
        if not rankWord(L.name, L.item) and not learned[key] and L.category ~= 'used' and L.skill
            and L.skill > skill and L.skill <= max and (not best or L.skill < best) then best = L.skill end
    end
    return best
end

-- A rank lesson of a profession (Q-CRAFT-25): the trainers' own, else the classic table's.
function RC.rank(ctx, prof, max)
    for _, rk in ipairs(RC.RANKS) do
        if rk.from == max then
            local L = RC.lessons(ctx, prof).ranks[rk.word]
            return {word = rk.word, to = rk.to, skill = (L and L.skill and L.skill > 0) and L.skill or rk.skill,
                level = (L and L.level and L.level > 0) and L.level or rk.level, cost = L and L.cost or rk.cost,
                lesson = L and L.name, npcs = RC.open(ctx, prof, L and #L.npcs > 0 and L.npcs or RC.trainers(ctx, prof)),
                live = L and L.live, category = L and L.category}
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- PROF-28: a recipe in the bags that can be learned now is learned where he stands, first, by the big
-- button (the crafting actions use the item by a secure press, UI-09). One in the bank comes out for it
-- (the keep in the bags, tier must, claims it before BAG-07's bank keep); the row shows once it is in
-- the bags. PROF-30: a recipe learned leaves every buy list (RC.learnable is nil once learned).
NS.Rules.add{id = 'PROF-28', title = 'A recipe to learn now',
    wants = function(ctx)
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if (h.place == 'bags' or h.place == 'bank') and not seen[h.item] and ctx:isRecipe(h.item) then
                seen[h.item] = true
                local prof = RC.learnable(ctx, h.item)
                -- PROF-28b (11-17: "could have gotten the shoulder patterns when i was there the 1st time"):
                -- one this visit's own crafts make learnable comes out on the same bank stop
                local soonProf = not prof and NS.Prof and NS.Prof.reach and RC.learnable(ctx, h.item, math.huge)
                local reach = soonProf and NS.Prof.reach(ctx, soonProf)
                if soonProf and reach > (ctx:skill(soonProf) or 0) and RC.learnable(ctx, h.item, reach) then
                    ctx:keep{item = h.item, count = 1, where = 'bags', tier = 'must',
                        why = string.format('A %s recipe: learned once the crafts this visit reach %d', soonProf, reach)}
                end
                if prof then
                    local _, entry = RC.learnable(ctx, h.item)
                    local t = (type(entry) == 'table' and entry.rank) and entry.name or RC.teaches(ctx:name(h.item))
                    ctx:keep{item = h.item, count = 1, where = 'bags', tier = 'must', why = 'A ' .. prof .. ' recipe: learn it now'}
                    local inBags
                    for _, b in ipairs(ctx:stacks('bags')) do if b.item == h.item then inBags = b; break end end
                    if inBags then
                        ctx:remind{kind = 'learn', id = 'learn:' .. h.item, text = 'Learn ' .. tostring(t), item = h.item,
                            stack = inBags.id, profession = prof, tier = 'must', where = 'any',
                            why = 'A ' .. prof .. ' recipe in your bags: learned where you stand'}
                    end
                end
            end
        end
    end}

-- PROF-29 (with PROF-13): a recipe the path learns at a trainer sends him there first; its fee counts
-- against that step (the reminder's cost). Gear recipes are learned before anything is crafted for skill
-- (their tier is the gear's, and the profession's skill crafts wait for the lesson: Rules/Prof.lua).
-- MONEY-20: a lesson is offered only once its gold is there.
NS.Rules.add{id = 'PROF-29', title = 'Learn it at the trainer',
    wants = function(ctx)
        local plan = NS.Prof and NS.Prof.plan(ctx)
        if not plan then return end
        local spare = NS.Money and NS.Money.spare(ctx) or ctx:money()
        for _, l in ipairs(plan.lessons) do
            if (l.cost or 0) <= spare and #(l.npcs or {}) > 0 then
                ctx:remind{kind = 'train', id = 'lesson:' .. l.profession .. ':' .. l.lesson, text = 'Learn ' .. l.lesson,
                    lessons = {l.lesson}, cost = l.cost, profession = l.profession, tier = l.tier, where = 'town',
                    place = {kind = 'trainer', npcs = l.npcs}, why = l.why}
            end
        end
    end}

-- AH-56 (with PROF-25, PROF-26, PROF-27): a pattern the path needs is bought: at the house (the house's
-- source, AH-43, at up to twice its price, AH-45) unless a vendor nearby sells it for less, else from a
-- vendor however far (PROF-27: the long trip names the place). Bought, it counts as held on its way, so
-- it is not offered again until collected (AH-48); learned, it leaves every buy list (PROF-30).
NS.Rules.add{id = 'AH-56', title = 'A recipe to buy',
    wants = function(ctx)
        local plan = NS.Prof and NS.Prof.plan(ctx)
        if not plan then return end
        local town = ctx.current and ctx:inTown()
        for _, b in ipairs(plan.recipeBuys) do
            ctx:want{item = b.item, count = 1, where = town and 'bags' or 'any', tier = b.tier, recipeFor = b.recipe,
                profession = b.profession, why = b.why}
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'AH-56' or w.unmet <= 0 then return end
        local item = w.items[1]
        -- PROF-26b (11-28, Ashgrove's Alchemy at 75 in Crafting Mode, its route on Rage Potion and nothing to do: the
        -- house's usual 6s 83c for Recipe: Rage Potion kept its 1s vendors out, while the house's own check had none under
        -- 14s): the house is first only while it may sell it (HR.buyOffer: its check at the price, or no check yet);
        -- once its check finds none at the price (AH-54: for a day), a vendor
        local HR = NS.HouseRules
        local o = HR and HR.buyOffer and HR.buyOffer(ctx, item, 1)
        local house = o and o.cost or nil
        local zone = ctx:where().zone
        local function ok(s)
            local isNear = zone and s.place and s.place.zone == zone
            -- PROF-26: with the house selling it, only a vendor nearby that asks less
            return s.price ~= nil and (not house or (isNear and s.price < house))
        end
        local best
        for _, s in ipairs(ctx:sellers(item)) do
            if ok(s) and (not best or s.price < best.price) then best = s end
        end
        if best then
            -- of the vendors at that price the errands take the nearest by the real trip (Core/Errands.lua, as a lesson's
            -- trainers). PROF-27: for the character in Crafting Mode (JOURNEY-06: its only job) the trip is a row however far
            -- (PROF-09a); anyone else's waits for the next city (CITY-17, TRAIN-03's "if i'm out questing")
            local npcs = {}
            for _, s in ipairs(ctx:sellers(item)) do
                if ok(s) and s.price == best.price then npcs[#npcs + 1] = s.npc end
            end
            local crafter = NS.Push and NS.Push.crafter and NS.Push.crafter(ctx.view)
            ctx:offer{kind = 'vendor', npc = #npcs <= 1 and best.npc or nil, item = item, count = 1, cost = best.price,
                place = #npcs > 1 and {kind = 'vendor', npcs = npcs} or nil,
                anywhere = (crafter ~= nil and crafter == ctx.char) or nil,
                why = 'Sold by ' .. tostring(best.name or 'a vendor') .. (#npcs > 1 and (' and ' .. (#npcs - 1) .. ' more') or '')}
        end
    end}

-- CRATE-19 (with CRATE-20): Merchant's Favor is spent on the crafter's own gear recipes, weapons first, then
-- the biggest upgrade, while it lasts ("yes please do #4", 11-10). The gear plan picks the pieces (a Favor
-- recipe's source is RC.favorSource); each picked recipe this character's Favor and standing cover is a
-- "Buy" row at its Favor vendor (Game/ExecItems.lua buys it there with his press); held, PROF-28 learns it.
-- Favor and gold buy different things: no gold is spent or saved for it.
NS.Rules.add{id = 'CRATE-19', title = "Gear recipes for Merchant's Favor",
    wants = function(ctx)
        local C, G = NS.Crate, NS.Gear
        local fav = C and C.favorOf(ctx)
        if not (fav and (fav.amount or 0) > 0 and G) then return end
        local plan = NS.Prof and NS.Prof.plan(ctx)
        if not plan then return end
        local list, seen = {}, {}
        for _, c in ipairs(plan.crafts or {}) do
            local src = not c.learned and c.src
            if src and src.own and src.favor and src.item and not seen[src.item] and c.purpose == 'gear'
                    and (c.forChar == nil or c.forChar == ctx.char) and src.ready and ctx:held(src.item) == 0 then
                seen[src.item] = true
                list[#list + 1] = {c = c, src = src, weapon = G.WEAPON_SLOTS[c.slot or 0] and 1 or 2}
            end
        end
        table.sort(list, function(a, b)
            if a.weapon ~= b.weapon then return a.weapon < b.weapon end
            if (a.c.gain or 0) ~= (b.c.gain or 0) then return (a.c.gain or 0) > (b.c.gain or 0) end
            return tostring(a.src.item) < tostring(b.src.item)
        end)
        local left = fav.amount
        -- CRATE-19a ("1. yes" to gold first): recipes whose products sell come first, the quickest to pay back their Favor
        for _, x in ipairs(RC.favorProfits(ctx)) do
            -- CRATE-19b (11-19: Ashgrove's 85 Favor would have bought Elixir of Lesser Spirit, leaving too little for Lesser
            -- Mageblood Elixir, twice the gold, 5 Alchemy away): a better recipe coming soon keeps its Favor
            if x.soon and x.favor <= left and ctx:held(x.item) == 0 then left = left - x.favor end
            if x.ready and x.favor <= left and ctx:held(x.item) == 0 then
                left = left - x.favor
                local p = x.p
                ctx:remind{kind = 'favor-buy', id = 'favor-buy:' .. x.item, text = 'Buy ' .. ctx:name(x.item) .. ' for ' .. x.favor .. ' Favor',
                    item = x.item, count = 1, favor = x.favor, npc = x.npc, place = {kind = 'vendor', npc = x.npc},
                    tier = 'favor', profession = x.prof,
                    why = string.format("For gold: %s sells about %d a day at %s; making a tenth of that earns about %s a day%s. "
                        .. "It costs %d of your %d Merchant's Favor", ctx:name(x.r.item), math.floor((NS.Earn.soldPerDay(ctx, x.r.item) or 0) + 0.5),
                        U.money(p.soldP), U.money(p.day), p.payback and string.format(', paying its Favor back in %.0f days', p.payback) or '',
                        x.favor, fav.amount)}
            end
        end
        for _, x in ipairs(list) do
            local s = x.src
            if s.favor <= left then
                left = left - s.favor
                ctx:remind{kind = 'favor-buy', id = 'favor-buy:' .. s.item, text = 'Buy ' .. ctx:name(s.item) .. ' for ' .. s.favor .. ' Favor',
                    item = s.item, count = 1, favor = s.favor, npc = s.npc, place = {kind = 'vendor', npc = s.npc},
                    tier = x.c.tier or 'gear', profession = x.c.prof,
                    why = string.format("To make %s: %s. It costs %d of your %d Merchant's Favor%s", ctx:name(x.c.product),
                        tostring(x.c.why), s.favor, fav.amount,
                        s.standing and (', at ' .. (C.STANDING_NAME[s.standing] or 'your') .. ' with the Commerce Authority') or '')}
            end
        end
    end}
