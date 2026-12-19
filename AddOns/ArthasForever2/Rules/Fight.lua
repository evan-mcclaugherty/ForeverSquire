-- Fight: ready to fight (RULES.md FIGHT-01..42; the field poison reminder is Rules/Field.lua's,
-- and FIGHT-13/38, buying at an open vendor and auto-repair, are the actions').
-- Every supply is a want in the bags (tier 'fight': the field kit stays in the bags, BANK-03/04); the
-- bank's copies come out by the planner's take move. What may never be sold is kept, every copy.
-- Vendor buys name their seller; poisons are made, never bought (FIGHT-27, Q-VEND-15).
-- Rules are pure: they have no position, so "nearest" is the seller in the zone he is in (the
-- errands, which know where he stands, order the stops).
local _, NS = ...
local U, K, L = NS.U, NS.Know, NS.Lib
local F = {}
NS.Fight = F

---------------------------------------------------------------------------------------------------
-- Tables. Levels here are only used when the client has not said (info.req).

-- Vendor drinks, and the mage's conjured water: told apart from food by id until the item info
-- carries its use spell ("Drink", Q-ITEM-24).
F.DRINKS = {[159] = true, [1179] = true, [1205] = true, [1708] = true, [1645] = true, [8766] = true,
    [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true, [8079] = true,
    [4791] = true, [10841] = true, [19300] = true}
-- FIGHT-05a: Forever's experience food: the game names its use "Nutritious Food" or "Nutritious Drink" (Well
-- Fed for 15 min, +5% experience from kills; all 88 foods of Wowhead's list carry it, Q-UNSURE-18); counted
-- below the level cap, where experience still comes.
F.NUTRITIOUS = {['Nutritious Food'] = true, ['Nutritious Drink'] = true}
F.MAX_LEVEL = 60
-- FIGHT-05b: the order of Well Fed stats each kind of spec eats for (Data/XpFood.lua says which stat a food
-- gives; ours, adjustable). A food of no listed stat, or a stat not in the order, comes after them all.
F.XP_ORDER = {
    str = {'str', 'ap', 'agi', 'sta'},          -- Arms, Fury, Retribution, Enhancement
    agi = {'agi', 'ap', 'str', 'sta'},          -- rogues, hunters, Feral
    tank = {'sta', 'str', 'agi', 'ap'},         -- Protection
    int = {'spd', 'int', 'spi', 'sta'},         -- mages, warlocks, Shadow, Elemental, Balance
    heal = {'heal', 'int', 'spi', 'sta'},       -- Holy, Discipline, Restoration
}
-- Well Fed foods (FIGHT-05), until a tooltip flag says so.
F.BUFF_FOOD = {}
for _, id in ipairs({2680, 2888, 5472, 5474, 724, 2683, 2687, 3220, 5476, 5477, 1082, 1017, 3662, 3663, 3664,
    3665, 3666, 3726, 3727, 3728, 3729, 4457, 5478, 5479, 5480, 5525, 5527, 6038, 6888, 12209, 12210, 12212,
    12213, 12214, 12215, 12216, 12218, 13851, 13927, 13928, 13929, 13930, 13931, 13932, 13934, 13935, 16766,
    17222, 18045, 18254, 20452, 21023, 21072, 21217}) do F.BUFF_FOOD[id] = true end
-- Healing potions, weakest first (FIGHT-04).
F.POTIONS = {{118, 1}, {858, 3}, {929, 12}, {1710, 21}, {3928, 35}, {13446, 45}}
-- Bandages and the First Aid skill each needs (FIGHT-03).
F.BANDAGES = {{1251, 1}, {2581, 20}, {3530, 50}, {3531, 75}, {6450, 100}, {6451, 125}, {8544, 150},
    {8545, 175}, {14529, 200}, {14530, 225}}
-- Ammo by the projectile it is (Q-ITEM-23/24: 2 arrows, 3 shot), with the level it is used from.
F.AMMO = {[2] = {{2512, 1}, {2515, 10}, {3030, 25}, {11285, 40}}, [3] = {{2516, 1}, {2519, 10}, {3033, 25}, {11284, 40}}}
F.FIRES = {[2] = 2, [18] = 2, [3] = 3}         -- a bow and a crossbow fire arrows, a gun shot (FIGHT-16)
F.AMMO_FAMILY = {[2] = 1, [3] = 2}               -- the bag family bit: a quiver, an ammo pouch (Q-BAG-05)
F.AMMO_FULL = 400                                -- FIGHT-17: "400 is ok"
F.AMMO_WORD = {[2] = 'arrows', [3] = 'shot'}
-- Poisons: every line, its ranks and the level each is used from; what each rank is made of; the
-- craft spell that makes it (VMaNGOS, the old addon's Mail.lua; Q-CRAFT-21: Crippling takes Essence of
-- Pain). Reagents: 2928 Dust of Decay, 2930 Essence of Pain, 5173 Deathweed, 8923 Essence of Agony,
-- 8924 Dust of Deterioration; vials 3371 Empty, 3372 Leaded, 8925 Crystal.
F.POISON_LINES = {
    {name = 'Instant Poison', ranks = {{6947, 20}, {6949, 28}, {6950, 36}, {8926, 44}, {8927, 52}, {8928, 60}}},
    {name = 'Deadly Poison', ranks = {{2892, 30}, {2893, 38}, {8984, 46}, {8985, 54}, {20844, 60}}},
    {name = 'Crippling Poison', ranks = {{3775, 20}, {3776, 50}}},
    {name = 'Mind-numbing Poison', ranks = {{5237, 24}, {6951, 38}, {9186, 52}}},
    {name = 'Wound Poison', ranks = {{10918, 32}, {10920, 40}, {10921, 48}, {10922, 56}}},
}
F.POISON_RECIPES = {
    [6947] = {{2928, 1}, {3371, 1}}, [6949] = {{2928, 3}, {3372, 1}}, [6950] = {{8924, 1}, {3372, 1}},
    [8926] = {{8924, 2}, {8925, 1}}, [8927] = {{8924, 3}, {8925, 1}}, [8928] = {{8924, 4}, {8925, 1}},
    [2892] = {{5173, 1}, {3372, 1}}, [2893] = {{5173, 2}, {3372, 1}}, [8984] = {{5173, 3}, {8925, 1}},
    [8985] = {{5173, 5}, {8925, 1}}, [20844] = {{5173, 7}, {8925, 1}},
    [3775] = {{2930, 1}, {3371, 1}}, [3776] = {{8923, 3}, {8925, 1}},
    [5237] = {{2928, 1}, {2930, 1}, {3371, 1}}, [6951] = {{2928, 4}, {2930, 4}, {3372, 1}}, [9186] = {{8924, 2}, {8923, 2}, {8925, 1}},
    [10918] = {{2930, 1}, {5173, 1}, {3372, 1}}, [10920] = {{2930, 1}, {5173, 2}, {3372, 1}},
    [10921] = {{8923, 1}, {5173, 2}, {8925, 1}}, [10922] = {{8923, 2}, {5173, 2}, {8925, 1}},
}
F.POISON_SPELL = {[6947] = 8681, [6949] = 8687, [6950] = 8691, [8926] = 11341, [8927] = 11342, [8928] = 11343,
    [2892] = 2835, [2893] = 2837, [8984] = 11357, [8985] = 11358, [20844] = 25347, [3775] = 3420, [3776] = 3421,
    [5237] = 5763, [6951] = 8694, [9186] = 11400, [10918] = 13220, [10920] = 13228, [10921] = 13229, [10922] = 13230}
-- Known before the Poisons window is read: the two ranks learned with the skill at 20 (old addon).
F.POISON_FIRST = {[6947] = true, [3775] = true}
F.POISON = {}
for _, line in ipairs(F.POISON_LINES) do for _, r in ipairs(line.ranks) do F.POISON[r[1]] = line.name end end
F.POISON_LEVEL = 20                              -- FIGHT-23, SKILL-05
F.MAKE_SECONDS = 3                               -- a poison is a 3 s cast (ours)
-- FIGHT-26: never sold, vendored, mailed, dropped or destroyed, in any amount.
F.NEVER_MAILED = {[L.FLASH_POWDER] = true, [L.THIEVES_TOOLS] = true}
for id in pairs(F.POISON) do F.NEVER_MAILED[id] = true end
-- Pet food (FIGHT-30..33): the diet's names, the guide's kinds (GuideData.petfood), and each family's
-- diet when the game gives none (Q-SPELL-12).
F.FOOD_KIND = {Meat = 1, Fish = 2, Cheese = 3, Bread = 4, Fungus = 5, Fruit = 6, ['Raw Meat'] = 1, ['Raw Fish'] = 2}
F.FOOD_WORD = {'meat', 'fish', 'cheese', 'bread', 'fungus', 'fruit'}
F.PET_FAMILY_DIET = {
    Wolf = {1}, Cat = {1, 2}, Spider = {1}, Bear = {1, 2, 3, 4, 5, 6}, Boar = {1, 2, 3, 4, 5, 6},
    Crocolisk = {1, 2}, ['Carrion Bird'] = {1, 2}, Crab = {2, 4, 5, 6}, Gorilla = {5, 6}, Raptor = {1},
    Tallstrider = {3, 5, 6}, Scorpid = {1}, Turtle = {2, 5, 6}, Bat = {5, 6}, Hyena = {1, 6}, Owl = {1},
    ['Wind Serpent'] = {2, 3, 4},
}
F.PET_FULL, F.PET_PART = 5, 10                   -- FIGHT-32: full benefit within 5 levels, none past 10
F.POTION_COUNT, F.BANDAGE_COUNT = 5, 5           -- FIGHT-04: one stack (they stack to 5); FIGHT-03: 5 (11-27; was 20)
F.REPAIR_NEAR = 150                              -- FIGHT-37: within 150 yd of him or of a stop, or on his way

---------------------------------------------------------------------------------------------------
-- Helpers.

-- One answer per plan (the view) and character: the wants, the sources and the fates ask the same
-- question many times.
local memos = setmetatable({}, {__mode = 'k'})
function F.memo(ctx, name, fn)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    local k = tostring(ctx.char) .. '|' .. name
    local v = m[k]
    if v == nil then
        v = fn(ctx)
        if v == nil then v = false end
        m[k] = v
    end
    return v or nil
end

-- A whole reference table; the snapshot then keeps all of it (the pet food list is small).
function F.refAll(ctx, name) return ctx.view:refAll(name) end

local function key(id) return tostring(id) end
local function idOf(item) return U.itemId(item) end

-- What this character holds of each item: all (bags, bank, mail, on its way, worn), bags, and the
-- ammo slot. The ammo slot's count is the bags' count again (GetInventoryItemCount, Q-ITEM-23), so
-- it is kept apart and never counted as more ammo.
function F.counts(ctx)
    return F.memo(ctx, 'counts', function()
        local out = {}
        for _, h in ipairs(ctx:stacks()) do
            local c = out[h.item]
            if not c then c = {all = 0, bags = 0, bank = 0, phantom = 0, bound = false, stacks = {}}; out[h.item] = c end
            if h.place == 'worn' and h.slot == K.SLOT.ammo then
                c.phantom = c.phantom + h.count
            else
                c.all = c.all + h.count
                if h.place == 'bags' then c.bags = c.bags + h.count end
                if h.place == 'bank' then c.bank = c.bank + h.count end
                if h.bound then c.bound = true end
                c.stacks[#c.stacks + 1] = h
            end
        end
        return out
    end)
end
function F.held(ctx, item)
    local c = F.counts(ctx)[item]
    return c and c.all or 0, c
end

-- The level an item is used from: the client's word, else ours.
function F.level(ctx, item, fallback)
    local i = ctx:info(item)
    return i and i.req or fallback
end

-- What a food-and-drink item is: 'food', 'drink', 'buff', or nil (not loaded, not food, or not
-- known: then nothing is decided about it).
function F.foodKind(ctx, item)
    local i = ctx:info(item)
    if not i or i.class ~= K.CLASS.consumable or i.sub ~= K.SUB.food then return nil end
    local id = idOf(item)
    if ctx:flags(item).wellFed or F.BUFF_FOOD[id] or F.NUTRITIOUS[i.spell or ''] then return 'buff' end   -- FIGHT-05a
    if i.spell == 'Drink' or F.DRINKS[id] then return 'drink' end
    if i.spell == 'Food' or i.spell == 'Refreshment' then return 'food' end
    if ctx:ref('guide.petfood', id) then return 'food' end      -- bread, cheese, meat, fish, fungus, fruit
    return nil
end

-- A vendor's price for one: the guide's exact lot price, else the captured unit price.
function F.unit(ctx, s, item)
    if s.src == 'guide' then
        local p = ctx:ref('guide.prices', idOf(item))
        if p and p[1] then return p[1] / math.max(1, p[2] or 1) end
        return nil
    end
    return s.price
end

-- The seller to buy from: an unlimited one with a price; the one in this zone first (the nearest a
-- rule can know), then the cheapest, then live captures before the guide (FIGHT-11, FIGHT-33).
function F.seller(ctx, item)
    return F.memo(ctx, 'seller:' .. tostring(item), function()
        local zone = ctx:where().zone
        local best
        for i, s in ipairs(ctx:sellers(item)) do
            if not s.limited then
                local unit = F.unit(ctx, s, item)
                if unit then
                    local near = (zone and s.place and s.place.zone == zone) and 0 or 1
                    if not best or near < best.near or (near == best.near and (unit < best.unit
                        or (unit == best.unit and i < best.i))) then
                        best = {npc = s.npc, name = s.name, unit = unit, near = near, i = i, lot = tonumber(s.lot) or 1}
                    end
                end
            end
        end
        return best
    end)
end

-- A vendor offer for a short want: the item from its seller (FIGHT-11).
function F.offerVendor(ctx, w, item)
    local s = item and F.seller(ctx, item)
    if not s or w.unmet <= 0 then return end
    ctx:offer{kind = 'vendor', npc = s.npc, item = item, count = w.unmet, cost = math.ceil(s.unit * w.unmet),
        why = 'Sold by ' .. tostring(s.name or 'a vendor')}
end

-- What this character's recipes make, learned: {[item] = {profession, spell}} (read from the
-- profession windows, a later step; nil until then).
function F.makes(ctx, char)
    return F.memo(ctx, 'makes:' .. tostring(char or ctx.char), function()
        local rec = ctx:fact('recipes', char or ctx.char)
        if not rec then return nil end
        local out = {}
        for prof, list in U.spairs(rec) do
            if type(list) == 'table' then
                for spell, r in U.spairs(list) do
                    if type(r) == 'table' and r.item and r.learned ~= false then
                        local id = idOf(r.item)
                        if id and not out[key(id)] then out[key(id)] = {profession = prof, spell = spell} end
                    end
                end
            end
        end
        return out
    end)
end

-- Something this character can get: held, sold by a vendor, priced at the house, or made by it.
function F.obtainable(ctx, item)
    if F.held(ctx, item) > 0 or F.seller(ctx, item) or ctx:usual(item) then return true end
    local m = F.makes(ctx)
    return m and m[item] ~= nil or false
end

---------------------------------------------------------------------------------------------------
-- Food and drink (FIGHT-01, 02, 06..12).

-- FIGHT-07a (11-20, Sparkwright at 6 with Conjured Water, 151 mana, while Ice Cold Milk gives 436: "what are your
-- thoughts on buying the best water when its better than what he can conjure until he gets a better rank?"): Conjure
-- Water's ranks come 5 levels after the vendor water of the same strength. {level the rank is learned, the level its
-- water is for}; a rank is taken as trained when it comes (TRAIN-01 sends him).
F.CONJURED_WATER = {{4, 1}, {10, 5}, {20, 15}, {30, 25}, {40, 35}, {50, 45}, {60, 55}}
function F.conjuredTier(level)
    local t = 0
    for _, r in ipairs(F.CONJURED_WATER) do if (level or 0) >= r[1] then t = r[2] end end
    return t
end
-- FIGHT-07e (11-20: "milk could be drank at level 5 and restores WAY more mana than my conjured water. why didn't it
-- kick in to buy the milk"; at 10 the rank 2 he had not trained was taken as his): the rank he knows, as the spell book
-- says (Game/Readers.lua), decides the tier of what he conjures; the level's only while the book has not said.
F.CONJURED_ITEMS = {drink = {'5350', '2288', '2136', '3772', '8077', '8078', '8079'},
    food = {'5349', '1113', '1114', '1487', '8075', '8076', '22895'}}
function F.knownRank(ctx, kind)
    local sp = ctx:mine('spells')
    local r = tonumber(sp and type(sp.ranks) == 'table' and sp.ranks[kind == 'drink' and 'Conjure Water' or 'Conjure Food'])
    -- FIGHT-07g (11-20: "it had me create new water but not destroy the old water in my bags": the book had said no
    -- rank): the best conjured water (or food) he holds is a rank he knows, the book or not
    for item, c in pairs(F.counts(ctx)) do
        local cr = c.all > 0 and F.conjuredRank(item, kind)
        if cr and (not r or cr > r) then r = cr end
    end
    return r
end
function F.myConjuredTier(ctx, kind)
    local r = F.knownRank(ctx, kind)
    local list = kind == 'drink' and F.CONJURED_WATER or F.CONJURED_FOOD
    if r then return list[r] and list[r][2] or 0 end
    return kind == 'drink' and F.conjuredTier(ctx:level()) or F.conjuredFoodTier(ctx:level())
end
-- The rank of a conjured item (1 = the first), or nil.
function F.conjuredRank(item, kind)
    for i, id in ipairs(F.CONJURED_ITEMS[kind] or {}) do if id == tostring(U.itemId(item) or item) then return i end end
    return nil
end

-- {items (best first, the one to buy first among equals), count (a stack), buy, have, acquire}, or nil.
function F.foodSpec(ctx, kind)
    return F.memo(ctx, 'eat:' .. kind, function()
        local cls = ctx:class()
        if not cls then return nil end
        if kind == 'food' and not K.NO_HEAL[cls] then return nil end         -- FIGHT-01
        if kind == 'drink' and not K.MANA[cls] then return nil end           -- FIGHT-02, FIGHT-10
        local level = ctx:level()
        local mage = cls == 'MAGE'                                            -- makes its own, buys none
        -- FIGHT-07a (11-27: "i no longer want to buy food on the mage. mage only gets what it can conjur"): a mage buys no
        -- water or food; only what he conjures counts (was: his water bought while a vendor's was a better tier, 11-20)
        local conj = nil
        -- FIGHT-08: the tier is the best a vendor sells that this level can eat; FIGHT-11: of those,
        -- the nearest seller, then the cheapest.
        local tier, buy, buyS
        if not mage or conj then
            local cands = {}
            if kind == 'drink' then
                for id in pairs(F.DRINKS) do cands[#cands + 1] = id end
            else
                for id in pairs(F.refAll(ctx, 'guide.petfood')) do cands[#cands + 1] = id end
            end
            table.sort(cands)
            for _, id in ipairs(cands) do
                local k = key(id)
                if F.foodKind(ctx, k) == kind then
                    local lv = F.level(ctx, k, 1) or 1
                    local s = lv <= level and F.seller(ctx, k)
                    if s then
                        local better = not tier or lv > tier or (lv == tier and (s.near < buyS.near
                            or (s.near == buyS.near and (s.unit < buyS.unit or (s.unit == buyS.unit and id < idOf(buy))))))
                        if better then tier, buy, buyS = lv, k, s end
                    end
                end
            end
        end
        if conj and tier and tier <= conj then tier, buy, buyS = nil, nil, nil end   -- FIGHT-07a: his own is as good
        -- What it holds of that kind, that it can eat.
        local held = {}
        for item, c in U.spairs(F.counts(ctx)) do
            if c.all > 0 and F.foodKind(ctx, item) == kind and not (mage and not F.conjuredRank(item, kind)) then
                local lv = F.level(ctx, item, 1) or 1
                if lv <= level then held[#held + 1] = {item = item, lv = lv, n = c.all} end
            end
        end
        if not tier then                                                     -- else the best held
            for _, h in ipairs(held) do if not tier or h.lv > tier then tier = h.lv end end
        end
        if not tier then return nil end
        -- FIGHT-07 (11-24: "end the mixed food rule its just too much bag space. only the best food, and only 1 stack period
        -- in bags"): one kind. The best held at the best tier (for a hunter one her pet eats too, FIGHT-31; then the most
        -- held), while it is over half a stack; else the vendor's, which the top-up buys. Another kind leaves the bags.
        local petFills = kind == 'food' and F.petFills or nil
        local best
        for _, h in ipairs(held) do
            if h.lv >= tier then
                local better = not best or h.lv > best.lv
                if best and h.lv == best.lv then
                    local hp = petFills and petFills(ctx, h.item) or false
                    local bp = petFills and petFills(ctx, best.item) or false
                    if hp ~= bp then better = hp
                    elseif h.n ~= best.n then better = h.n > best.n
                    elseif (h.item == buy) ~= (best.item == buy) then better = h.item == buy
                    else better = h.item < best.item end
                end
                if better then best = h end
            end
        end
        local one = best and best.item or buy
        local info = ctx:info(buy or one)
        local stack = info and info.stack
        if not (stack and one) then return nil end                          -- Q-ITEM-25: no guess
        if buy and best and one ~= buy and best.n <= math.floor(stack * F.HALF) then one, best = buy, nil end   -- the top-up
        local have = 0
        for _, h in ipairs(held) do if h.item == one then have = h.n end end
        local b = one == buy and buy or nil
        -- tier..cap is the kind it uses now (FIGHT-40: lower food is outgrown); stack, its extra (FIGHT-39); one: only
        -- that kind comes from the others (FIGHT-40)
        return {items = {one}, count = stack, buy = b, have = have, acquire = not mage or b ~= nil, tier = tier,
            cap = level, stack = stack, one = true}
    end)
end

-- FIGHT-07b (11-20: "yes conjure food and water if total food and or water gets to a quantity of like 5, put it on the
-- todo"; "or maybe just conjure 3 times in total that should be fine"): a mage with 5 or fewer of his conjured water
-- (while no vendor's is better, FIGHT-07a) or food (its rank's tier or better) gets "Conjure Water (3 casts)", one
-- press a cast, gone after the third. Conjure Food's ranks: learned at 6, 12, 22 ... 60, for levels 1, 5, 15 ... 55.
-- FIGHT-07c (11-20: "when you conjure water it conjures multiples for how many levels you are above what level you
-- learned the spell ... 3 conjures isn't gonna work anymore"): no fixed 3 casts. From 5 or fewer the row asks for a full
-- stack, "Conjure Water (about 4 casts)", the casts reckoned from what one of his casts made (Game/ExecItems.lua
-- measures it: 2 a cast until one is measured), and goes once the stack is full; a cast in the last 3 minutes keeps it
-- going up to the full stack.
F.CONJURE_AT, F.CONJURE_SPAN, F.CONJURE_FULL, F.CONJURE_YIELD = 5, 180, 20, 2   -- ours: a stack is 20
F.CONJURED_FOOD = {{6, 1}, {12, 5}, {22, 15}, {32, 25}, {42, 35}, {52, 45}, {60, 55}}
F.CONJURE_SPELL = {drink = 'Conjure Water', food = 'Conjure Food'}
NS.Store.KINDS.conjured = 'char'      -- {drink = {at, n}, food = {at, n}}: his last casts (Game/ExecItems.lua)
function F.conjuredFoodTier(level)
    local t = 0
    for _, r in ipairs(F.CONJURED_FOOD) do if (level or 0) >= r[1] then t = r[2] end end
    return t
end
NS.Rules.add{id = 'FIGHT-07b', title = 'Conjure food and water',
    wants = function(ctx)
        if ctx:class() ~= 'MAGE' then return end
        local level = ctx:level()
        local cast = ctx:mine('conjured') or {}
        for _, kind in ipairs({'drink', 'food'}) do
            local spell = F.CONJURE_SPELL[kind]
            local tier = F.myConjuredTier(ctx, kind)
            local known = F.knownRank(ctx, kind)
            local spec = kind == 'drink' and F.foodSpec(ctx, kind) or nil
            if tier > 0 and ctx:knows(spell) and not (spec and spec.buy) then           -- FIGHT-07a: water bought then
                -- FIGHT-07d (11-20: "are you actually looking at the water in my bags? i have 60 and its still asking me
                -- to conjure more": 46 Conjured Water of the first rank counted as none at level 10): every conjured
                -- one he holds counts, whatever its rank, and any other at his rank's tier or better
                local have = 0
                for item, c in U.spairs(F.counts(ctx)) do
                    if c.all > 0 and F.foodKind(ctx, item) == kind then
                        local lv = F.level(ctx, item, 1) or 1
                        local i = ctx:info(item)
                        local conjured = i and type(i.name) == 'string' and i.name:find('^Conjured ') ~= nil
                        -- FIGHT-07e: with his rank known, only his rank's conjured counts (the old is destroyed)
                        local cr = conjured and known and F.conjuredRank(item, kind)
                        if cr and cr < known then conjured = false end
                        if lv <= level and (conjured or lv >= tier) then have = have + c.all end
                    end
                end
                local b = type(cast[kind]) == 'table' and cast[kind] or nil
                local going = b and ctx.now and ctx.now - (b.at or 0) <= F.CONJURE_SPAN
                if have < F.CONJURE_FULL and (have <= F.CONJURE_AT or going) then
                    local yield = math.max(1, tonumber(b and b.yield) or F.CONJURE_YIELD)
                    local left = math.ceil((F.CONJURE_FULL - have) / yield)
                    local what = kind == 'drink' and 'water' or 'food'
                    ctx:remind{id = 'conjure-' .. kind, kind = 'conjure', spell = spell, tier = 'fight', where = 'field',
                        text = string.format('%s (about %d cast%s)', spell, left, left == 1 and '' or 's'),
                        why = string.format('%d %s left: up to a stack of %d, %d a cast%s, one cast a press', have, what,
                            F.CONJURE_FULL, yield, (b and b.yield) and '' or ' until one is measured')}
                end
            end
        end
    end}

-- FIGHT-07f (11-20: "when i learn a new water i need you to destory all the old water and have me conjure the new
-- stuff"): a mage's conjured water (or food) of a rank under the one he knows is destroyed, a stack a press, once
-- nothing keeps it (the new is conjured first: until then the old is his stack, FIGHT-07).
NS.Rules.add{id = 'FIGHT-07f', title = 'Old conjured water is destroyed',
    fate = function(ctx, st)
        if ctx:class() ~= 'MAGE' or st.place ~= 'bags' and st.place ~= 'bank' then return end
        for _, kind in ipairs({'drink', 'food'}) do
            local r = F.conjuredRank(st.item, kind)
            local known = r and F.knownRank(ctx, kind)
            if r and known and r < known then
                -- FIGHT-07h (11-20: "not asking me to destroy water": "Waits in the bank" outbid a destroy worth 0): his
                -- own wish, so it beats any other fate
                ctx:offer{fate = 'destroy', value = NS.Planner.MAIL_VALUE or 1e8,
                    why = string.format('Old conjured %s: you conjure a better one now', kind == 'drink' and 'water' or 'food')}
                return
            end
        end
    end}

-- FIGHT-07i (11-20: "its putting all my conjured food in the bank and telling me to go to the bank constantly"; the Boar
-- Ribs he eats for Well Fed outranked rank 1's muffins, so they went to the bank as outgrown and he was asked about them,
-- while FIGHT-07b asked for more): a mage's own conjured food and water of the rank he knows (or the best he holds,
-- FIGHT-07g) stay in his bags, all of them: never banked, sold, mailed or asked about. An old rank is FIGHT-07f's.
NS.Rules.add{id = 'FIGHT-07i', title = 'His own conjured food and water stay in his bags',
    wants = function(ctx)
        if ctx:class() ~= 'MAGE' then return end
        for _, kind in ipairs({'food', 'drink'}) do
            local known = F.knownRank(ctx, kind)
            for item, c in U.spairs(F.counts(ctx)) do
                local r = c.all > 0 and F.conjuredRank(item, kind)
                if r and (not known or r >= known) then
                    ctx:keep{item = item, count = c.all, where = 'bags', tier = 'fight',
                        why = string.format('Your own conjured %s: it stays in your bags', kind == 'food' and 'food' or 'water')}
                end
            end
        end
    end}

NS.Rules.add{id = 'FIGHT-07', title = 'One stack of food and one of drink',
    -- FIGHT-01/02 who eats and drinks; FIGHT-07/08 one stack, all kinds of the best tier together,
    -- bags and bank; FIGHT-09 it stays in the bags (the bank's comes out), never sold or mailed;
    -- FIGHT-10 drink on a class without mana is left to the selling rules; FIGHT-12 topped up to full.
    wants = function(ctx)
        for _, kind in ipairs({'food', 'drink'}) do
            local s = F.foodSpec(ctx, kind)
            if s then
                local what = kind == 'food' and 'Food between fights' or 'Drink for your mana'
                local fill = F.topUp(s)                                       -- FIGHT-12a
                local pet = kind == 'food' and F.petFills(ctx, s.items[1])     -- FIGHT-31: one stack for both
                ctx:want{items = s.items, count = fill and s.count or math.min(s.have, s.count), where = 'bags',
                    tier = 'fight', acquire = s.acquire and fill, label = kind,
                    why = string.format('%s: %d of %d (one stack, the best%s%s)', what, s.have, s.count,
                        pet and '; your pet eats it too' or '', (fill or s.have >= s.count) and '' or '; bought again at half')}
                F.extraStack(ctx, s, what)
            end
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-07' then return end
        local s = F.foodSpec(ctx, w.label)
        F.offerVendor(ctx, w, s and s.buy)
    end,
}

---------------------------------------------------------------------------------------------------
-- Bandages, potions and buff food: the best this character can use that it can get (FIGHT-03..05).

-- From a list of {id, level}: the best usable (level up to cap) and obtainable, and every held one at
-- least as good: the kind it uses now (FIGHT-40).
-- FIGHT-03b: made from what the bags hold now (MONEY-23 makes it, the house never sells it)
function F.makeable(ctx, item)
    local Ga = NS.Gather
    local m = Ga and Ga.recipeFor and Ga.recipeFor(ctx, item)
    if not (m and m.r and m.r.reagents) then return false end
    for _, p in ipairs(m.r.reagents) do
        if ctx:held(tostring(p.item), 'bags') < math.max(1, tonumber(p.count) or 1) then return false end
    end
    return true
end
-- FIGHT-03b: opts.noHouse: only what is held, a vendor sells, the bags' parts make, or another character has outgrown
-- counts as obtainable; s.noGet when neither a vendor sells it nor the bags make it.
local function bestOf(ctx, list, cap, count, opts)
    local function usable(e) return e.lv <= cap end
    local noHouse = opts and opts.noHouse
    local function gettable(k)
        -- FIGHT-03b: held, a vendor's, or what another character has outgrown to mail down (FIGHT-40): never the house's
        if noHouse then
            if F.held(ctx, k) > 0 or F.seller(ctx, k) ~= nil or F.makeable(ctx, k) then return true end
            -- FIGHT-04c: the highest potion it can use, made by the account's alchemist
            if opts.type == 'potion' and k == F.topPotion(ctx) and F.potionMaker(ctx, k) ~= nil then return true end
            return not opts.noOthers and opts.type ~= nil and (F.freeFromOthers(ctx, opts.type)[k] or 0) > 0
        end
        return F.obtainable(ctx, k)
    end
    local best, bestLv, bestCost
    for _, e in ipairs(list) do
        local k = key(e.id)
        if ctx:info(k) and usable(e) and gettable(k) then
            local s = F.seller(ctx, k)
            local cost = (s and s.unit) or ctx:usual(k) or 1e12
            if not best or e.lv > bestLv or (e.lv == bestLv and (cost < bestCost or (cost == bestCost and e.id < idOf(best)))) then
                best, bestLv, bestCost = k, e.lv, cost
            end
        end
    end
    if not best then return nil end
    local items, have = {best}, F.held(ctx, best)
    local more = {}
    for _, e in ipairs(list) do
        local k = key(e.id)
        if k ~= best and e.lv >= bestLv and usable(e) and ctx:info(k) and F.held(ctx, k) > 0 then more[#more + 1] = e end
    end
    table.sort(more, function(a, b) if a.lv ~= b.lv then return a.lv > b.lv end return a.id < b.id end)
    for _, e in ipairs(more) do items[#items + 1] = key(e.id); have = have + F.held(ctx, key(e.id)) end
    local info = ctx:info(best)
    local stack = info and info.stack
    local c = count == 'stack' and stack or count
    if not c then return nil end                                             -- Q-ITEM-25
    return {items = items, count = c, buy = best, have = have, tier = bestLv, cap = cap, stack = stack,
        noGet = (noHouse and F.seller(ctx, best) == nil and not F.makeable(ctx, best)
            and not (opts.type == 'potion' and best == F.topPotion(ctx) and F.potionMaker(ctx, best))) or nil}   -- FIGHT-03b, 04c
end

-- FIGHT-03a (11-17: "you had me buy lower level bandages ... then as i leveld up first aid you had me vendor them ...
-- and then buy the next level badages? just want to be sure when we buy bandages its for the highest bandage the
-- character can use, not the highest they can craft"): a bandage is chosen by the First Aid skill it needs to be
-- used, never by what can be made. When this town visit's First Aid crafting raises that skill, the skill it reaches
-- counts, so a lower kind is never bought minutes before the next is usable (Bumblewit, 44 to 75 in one visit: Heavy
-- Linen sold, Wool bought, Heavy Wool bought 7 minutes later).
function F.firstAidSoon(ctx)
    local fa = ctx:skill('First Aid') or 0
    if F.inSoon or not ctx:inTown() or not (NS.Prof and NS.Prof.plan) then return fa end
    F.inSoon = true
    local ok, plan = NS.Planner.protect(NS.Prof.plan, ctx)        -- OTHER-14: it pauses inside
    F.inSoon = nil
    if not ok or type(plan) ~= 'table' then return fa end
    local to = fa
    for _, c in ipairs(plan.crafts or {}) do
        if c.prof == 'First Aid' and c.purpose == 'skill' and c.learned and (c.k or 0) > 0 and (c.skillTo or 0) > to then
            to = c.skillTo
        end
    end
    return to
end

-- own: the kind this character carries from what it holds or a vendor sells alone (FIGHT-03b's look at another
-- character: what it has outgrown is free to come down).
function F.bandageSpec(ctx, own)
    return F.memo(ctx, own and 'bandage:own' or 'bandage', function()
        if not K.NO_HEAL[ctx:class() or ''] then return nil end              -- FIGHT-03, FIGHT-06
        local fa = ctx:skill('First Aid')
        if not fa then return nil end                                        -- no First Aid: no bandage it can use
        local list = {}
        for _, b in ipairs(F.BANDAGES) do list[#list + 1] = {id = b[1], lv = b[2]} end
        local cap = own and fa or math.max(fa, F.firstAidSoon(ctx))           -- FIGHT-03a
        return bestOf(ctx, list, cap, F.BANDAGE_COUNT, {noHouse = true, noOthers = own, type = 'bandage'})   -- FIGHT-03b
    end)
end

-- FIGHT-04c (11-27: "Ashgrove but only the appropriate potion if he can, highest level, if not, then don't"): the
-- highest-level healing potion a character can use, made or not.
function F.topPotion(ctx)
    return F.memo(ctx, 'potion:top', function()
        local level, best, bestLv = ctx:level(), nil, nil
        for _, p in ipairs(F.POTIONS) do
            local k = key(p[1])
            local lv = F.level(ctx, k, p[2]) or p[2]
            if lv <= level and (not bestLv or lv > bestLv) then best, bestLv = k, lv end
        end
        return best
    end)
end
-- Who of ours makes this potion: the Alchemy leveler when he does, else the one with the most Alchemy. char, its make.
function F.potionMaker(ctx, item)
    local P = NS.Prof
    if not (P and P.makes and P.playing) then return nil end
    local lead = P.leveler(ctx.view, 'Alchemy')
    local best, bestS, bestM
    for _, c in ipairs(P.playing(ctx)) do
        local m = P.makes(ctx, c)[tostring(item)]
        if m and m.prof == 'Alchemy' then
            if c == lead then return c, m end
            local sk = ctx.view:get('skills', c)
            local s = type(sk) == 'table' and type(sk.Alchemy) == 'table' and tonumber(sk.Alchemy.rank) or 0
            if not best or s > bestS then best, bestS, bestM = c, s, m end
        end
    end
    return best, bestM
end
-- FIGHT-04c: what the alchemist makes for the account: {[potion] = {count, whom = {chars}}}, each playing character's
-- top potion that he makes, 5 each, less what they hold of it.
function F.potionOrders(ctx, maker)
    return F.memoAll(ctx, 'potion:orders', function()
        local P = NS.Prof
        local out = {}
        for _, c in ipairs(P and P.playing and P.playing(ctx) or {}) do
            local cc = NS.Rules.context(ctx.view, c, nil, ctx.rule, ctx.out)
            local top = F.topPotion(cc)
            local who = top and F.potionMaker(cc, top)
            if who then
                local o = out[top] or {count = 0, held = 0, whom = {}, maker = who}
                out[top] = o
                o.count = o.count + F.POTION_COUNT
                if c ~= who then o.held = o.held + cc:held(top) end
                o.whom[#o.whom + 1] = c
            end
        end
        return out
    end) or {}
end

function F.potionSpec(ctx, own)
    return F.memo(ctx, own and 'potion:own' or 'potion', function()
        local level = ctx:level()
        local list = {}
        for _, p in ipairs(F.POTIONS) do list[#list + 1] = {id = p[1], lv = F.level(ctx, key(p[1]), p[2]) or p[2]} end
        return bestOf(ctx, list, level, F.POTION_COUNT, {noHouse = true, noOthers = own, type = 'potion'})   -- FIGHT-03b
    end)
end

-- FIGHT-03b: what the other characters hold of a kind (bandage, potion) and do not use themselves: under the kind
-- each carries now (outgrown), or all of it when it uses none. Free to come down by mail (FIGHT-40).
function F.freeFromOthers(ctx, t)
    return F.memo(ctx, 'free:' .. t, function()
        local out = {}
        for _, c in ipairs(ctx:keys('identity')) do
            if c ~= ctx.char then
                local cc = NS.Rules.context(ctx.view, c, nil, ctx.rule, ctx.out)
                local ok, own = NS.Planner.protect(t == 'bandage' and F.bandageSpec or F.potionSpec, cc, true)
                own = ok and own or nil
                for _, h in ipairs(ctx.out.holdingsOf(c)) do
                    if not h.bound and (h.place == 'bags' or h.place == 'bank' or h.place == 'mail')
                            and F.supplyType(ctx, h.item) == t then
                        local lv = F.levelIn(cc, t, h.item)
                        if not own or (lv and lv < own.tier) then out[h.item] = (out[h.item] or 0) + h.count end
                    end
                end
            end
        end
        return out
    end)
end

-- FIGHT-05a: food or drink the game marks Nutritious (its Well Fed adds 5% to the experience from kills).
function F.nutritious(ctx, item)
    local i = ctx:info(item)
    return i ~= nil and F.NUTRITIOUS[i.spell or ''] == true
end
-- A character still gaining experience (FIGHT-05a, FIELD-11).
function F.leveling(ctx) return (ctx:level() or 1) < F.MAX_LEVEL end

-- FIGHT-05b: {[stat] = rank} for this character's spec (picked, or OneForAll's read of it), nil without one.
function F.xpOrder(ctx)
    local Gr = NS.Gear
    if not (Gr and Gr.specOf and Gr.PROFILE) then return nil end
    local spec = Gr.specOf(ctx.view, ctx.char, tostring(ctx:class() or ''):upper())
    local order = spec and F.XP_ORDER[Gr.PROFILE[spec[3]] or '']
    if not order then return nil end
    local rank = {}
    for i, stat in ipairs(order) do rank[stat] = i end
    return rank, spec[1]
end
-- How good an experience food is for this character: lower rank first, then more of the stat, then a higher
-- level. A stat outside the order (or none known) ranks after all of them (FIGHT-05b).
function F.xpRank(ctx, item, order)
    local e = NS.XpFood and NS.XpFood[idOf(item) or 0]
    local r = (e and order and order[e[1]]) or 99
    return r, (e and r < 99) and e[2] or 0, F.level(ctx, item, 1) or 1
end
function F.xpBetter(a, b)            -- each {r, amount, lv, cost, id}
    if a.r ~= b.r then return a.r < b.r end
    if a.amount ~= b.amount then return a.amount > b.amount end
    if a.lv ~= b.lv then return a.lv > b.lv end
    if a.cost ~= b.cost then return a.cost < b.cost end
    return a.id < b.id
end

-- FIGHT-05a/b (11-17): below the cap the stack is experience food ("change all leveling characters to use the
-- experience buff food instead"): the one to get is the best for the spec's stats ("how are we correctly
-- applying it to different classes?"); every Nutritious food it holds and can eat counts toward the stack, as
-- each gives the same experience.
local function xpSpec(ctx)
    local level = ctx:level()
    local order = F.xpOrder(ctx)
    local seen = {}
    for id in pairs(NS.XpFood or {}) do seen[id] = true end
    for id in pairs(F.BUFF_FOOD) do seen[id] = true end
    for id in pairs(F.refAll(ctx, 'guide.petfood')) do seen[id] = true end     -- the fish vendors sell
    local heldList = {}
    for item, c in pairs(F.counts(ctx)) do
        local id = idOf(item)
        if c.all > 0 and id then seen[id] = true end
    end
    local best
    for _, id in ipairs(U.keys(seen)) do
        local k = key(id)
        local lv = F.level(ctx, k, 1) or 1
        if F.nutritious(ctx, k) and lv <= level and ctx:info(k) then
            local r, amount = F.xpRank(ctx, k, order)
            local e = {id = id, k = k, r = r, amount = amount, lv = lv}
            if F.held(ctx, k) > 0 then heldList[#heldList + 1] = e end
            if F.obtainable(ctx, k) then
                local s = F.seller(ctx, k)
                e.cost = (s and s.unit) or ctx:usual(k) or 1e12
                if not best or F.xpBetter(e, best) then best = e end
            end
        end
    end
    if not best then return nil end
    for _, e in ipairs(heldList) do e.cost = e.cost or 0 end
    table.sort(heldList, F.xpBetter)
    local info = ctx:info(best.k)
    local stack = info and info.stack
    if not stack then return nil end                                         -- Q-ITEM-25
    -- FIGHT-05f (11-24: "its too many to hold 3 different kinds of experience buff food. only 1 stack, same food at a time in
    -- the bags"): one kind: the one held most while over half a stack, else the best for his spec (the top-up buys it)
    local one, most = best.k, nil
    for _, e in ipairs(heldList) do
        local n = F.held(ctx, e.k)
        if not most or n > most.n then most = {k = e.k, n = n} end
    end
    if most and most.k ~= best.k and most.n > math.floor(stack * F.HALF) then one = most.k end
    -- tier 1: any Nutritious food it can eat is in use, none outgrown (FIGHT-40); one: only that kind comes from others
    return {items = {one}, count = stack, buy = one == best.k and best.k or nil, have = F.held(ctx, one), tier = 1,
        cap = level, stack = stack, xp = true, one = true}
end

function F.buffSpec(ctx)
    return F.memo(ctx, 'buff', function()
        -- FIGHT-05g (11-27: "i meant food for health not food for experience"): a mage's buff and experience food as
        -- every class's; only his food and drink for health are conjured (FIGHT-07a)
        if F.leveling(ctx) then return xpSpec(ctx) end
        local level = ctx:level()
        local list, seen = {}, {}
        for id in pairs(F.BUFF_FOOD) do seen[id] = true end
        for item, c in pairs(F.counts(ctx)) do
            local id = idOf(item)
            if c.all > 0 and id and F.foodKind(ctx, item) == 'buff' then seen[id] = true end
        end
        for _, id in ipairs(U.keys(seen)) do
            if F.foodKind(ctx, key(id)) == 'buff' then list[#list + 1] = {id = id, lv = F.level(ctx, key(id), 1) or 1} end
        end
        return bestOf(ctx, list, level, 'stack')
    end)
end

-- FIGHT-39: one extra stack of the kind it uses now waits in the bank: kept, never bought. Anything
-- past that, and what it has outgrown, is not kept: it trickles down (FIGHT-40) or is sold.
function F.extraStack(ctx, s, what)
    if s and s.stack and s.acquire ~= false then                          -- a mage's own water: none
        ctx:keep{items = s.items, count = s.stack, where = 'bank', tier = 'fight',
            why = what .. ': one extra stack in the bank'}
    end
end

-- FIGHT-12a (11-17: one Redridge Goulash bought at the house, and a trip to the mailbox for it, because the
-- stack was 19 of 20: "top up only once you're down to 10" - "yes"): food and drink are bought once the
-- stack is down to half, then back to full; until then what is held is kept. Potions and bandages fill
-- to full (FIGHT-12).
F.HALF = 0.5
function F.topUp(s) return s.have <= math.floor(s.count * F.HALF) end
-- FIGHT-12b (11-18: "i just don't want to run around every time i come in for bandages and wondering about health
-- pots too"; "Trip at half, top off free"): bandages and potions are a trip only once down to half; above it the
-- rest is topped off where he already is: a buy that never makes a stop of its own (Core/Errands.lua: it rides
-- along with a stop made anyway, or is done standing at its seller, whose window buys it, FIGHT-13). It claims
-- nothing held, asks no mail and comes last on the money list, so it never takes gold from anything.
local function supplyRule(id, title, spec, what, half, topOff)
    NS.Rules.add{id = id, title = title,
        wants = function(ctx)
            local s = spec(ctx)
            if s then
                local w = type(what) == 'function' and what(s) or what
                local fill = not (half or topOff) or F.topUp(s)
                local get = fill and not s.noGet                       -- FIGHT-03b: none sold by a vendor: kept, not bought
                local note = (s.have >= s.count) and '' or (s.noGet and ' (kept: never bought at the house)')
                    or (fill and '' or ' (bought again at half)')
                local n = get and s.count or math.min(s.have, s.count)
                if n > 0 then                                          -- FIGHT-03b: none held, none to get: no want
                    ctx:want{items = s.items, count = n, where = 'bags', tier = 'fight', acquire = get,
                        why = string.format('%s: %d of %d%s', w, s.have, s.count, note)}
                end
                if topOff and not fill and s.have < s.count and s.buy and s.acquire ~= false and not s.noGet then
                    ctx:want{items = {s.buy}, count = s.count - s.have, where = 'bags', tier = 'ahead', acquire = true,
                        only = {}, mail = false, topOff = true,
                        why = string.format('%s: %d of %d, topped off where you already are (a trip only at %d)', w,
                            s.have, s.count, math.floor(s.count * F.HALF))}
                end
                F.extraStack(ctx, s, w)
            end
        end,
        source = function(ctx, w)
            if w.rule ~= id then return end
            local s = spec(ctx)
            F.offerVendor(ctx, w, s and s.buy)
        end,
    }
end
-- FIGHT-36a (11-27: "3 yes to topping off but only buy the reagants for the spells we know, when we learn them"): each
-- reagent a known spell asks (its tooltip's "Reagents:" line, Game/Readers.lua): one stack in the bags, a trip at half,
-- topped off where he already is above it; no vendor sells it: kept as held.
function F.reagentSpecs(ctx)
    return F.memo(ctx, 'reagents', function()
        local sp = ctx:mine('spells')
        local out, seen = {}, {}
        for spell, list in U.spairs(type(sp) == 'table' and type(sp.reagents) == 'table' and sp.reagents or {}) do
            for _, nm in ipairs(type(list) == 'table' and list or {}) do
                local id = U.idByName(nm)
                local k = id and key(id)
                local info = k and ctx:info(k)
                local stack = info and tonumber(info.stack)
                if k and not seen[k] and stack and stack > 0 then
                    seen[k] = true
                    out[#out + 1] = {items = {k}, count = stack, buy = k, have = F.held(ctx, k), stack = stack,
                        noGet = F.seller(ctx, k) == nil or nil, spell = spell, name = nm}
                end
            end
        end
        return out
    end)
end
NS.Rules.add{id = 'FIGHT-36a', title = 'A stack of each reagent your spells use',
    wants = function(ctx)
        for _, s in ipairs(F.reagentSpecs(ctx)) do
            local fill = F.topUp(s) and not s.noGet
            local n = fill and s.count or math.min(s.have, s.count)
            local w = 'A reagent for ' .. tostring(s.spell)
            if n > 0 then
                -- MONEY-02g: bought only from the gold left after his spells (the 'reagents' step, after training)
                ctx:want{items = s.items, count = n, where = 'bags', tier = 'reagents', acquire = fill,
                    why = string.format('%s: %d of %d%s', w, s.have, s.count, (s.have >= s.count or fill) and ''
                        or (s.noGet and ' (no vendor known to sell it)' or ' (bought again at half)'))}
            end
            if not fill and not s.noGet and s.have < s.count then
                ctx:want{items = s.items, count = s.count - s.have, where = 'bags', tier = 'ahead', acquire = true,
                    only = {}, mail = false, topOff = true,
                    why = string.format('%s: %d of %d, topped off where you already are (a trip only at %d)', w,
                        s.have, s.count, math.floor(s.count * F.HALF))}
            end
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-36a' then return end
        F.offerVendor(ctx, w, w.items[1])
    end,
}
supplyRule('FIGHT-03', 'A stack of bandages for classes without a heal', F.bandageSpec, 'Bandages, as you have no heal', false, true)
supplyRule('FIGHT-04', 'Everyone carries 5 of the best healing potion', F.potionSpec, 'Healing potions', false, true)

-- FIGHT-03c (11-27: "1. no" to buying cloth or herbs; "they only need 5 bandages per character"): the cloth for the five
-- bandages its First Aid makes is kept, never sold
NS.Rules.add{id = 'FIGHT-03c', title = 'Cloth for your five bandages',
    wants = function(ctx)
        local s = F.bandageSpec(ctx)
        local k = s and s.items and s.items[1]
        if not k then return end
        local short = (s.count or F.BANDAGE_COUNT) - ctx:held(k)
        if short <= 0 then return end
        local m = NS.Gather and NS.Gather.recipeFor and NS.Gather.recipeFor(ctx, k)
        if not (m and m.r and m.r.reagents) then return end
        local n = math.ceil(short / math.max(1, tonumber(m.r.qty) or 1))
        for _, g in ipairs(m.r.reagents) do
            local item = tostring(g.item)
            local have = ctx:held(item)
            if have > 0 then
                ctx:keep{item = item, count = math.min(have, n * (tonumber(g.count) or 1)), where = 'any', tier = 'fight',
                    why = 'Cloth for your ' .. F.BANDAGE_COUNT .. ' bandages'}
            end
        end
    end}
supplyRule('FIGHT-05', 'One stack of buff food, kept for its buff', F.buffSpec, function(s)
    return s.xp and 'Experience food: Well Fed adds 5% to the experience from kills' or 'Buff food, for its buff'
end, true)

-- FIGHT-05c (11-17): what a leveling character cooks its own experience food from stays in its bags: the
-- ingredients of a learned Nutritious recipe it can eat, when it holds all of them (never a quest's objectives),
-- up to a stack of what they make. Out in the field FIELD-13 cooks them. 11-17, Lakeshire, the Chunk of Boar Meat
-- on the junk list: "first you were telling me to throw fire down and cook boar meet but as soon as i got into
-- town you vendored the 1 think that would get me the exp buff?"
function F.cookFrom(ctx)
    return F.memo(ctx, 'cookFrom', function()
        if not F.leveling(ctx) then return nil end
        if not F.isCook(ctx) then return nil end                                            -- FIGHT-05e
        local book = (ctx:mine('recipes') or {}).Cooking
        if type(book) ~= 'table' then return nil end
        local level, out = ctx:level(), {}
        for _, spell in ipairs(U.keys(book)) do
            local r = book[spell]
            if type(r) == 'table' and r.learned ~= false and r.item and type(r.reagents) == 'table' and #r.reagents > 0
                and F.nutritious(ctx, r.item) and (F.level(ctx, r.item, 1) or 1) <= level and not F.takesSpices(r) then
                local n
                for _, g in ipairs(r.reagents) do
                    local k = tostring(g.item)
                    local can = math.floor(math.max(0, ctx:held(k) - ctx:questNeed(k)) / math.max(1, tonumber(g.count) or 1))
                    if not n or can < n then n = can end
                end
                n = math.min(n or 0, (ctx:info(r.item) or {}).stack or 20)
                if n > 0 then
                    for _, g in ipairs(r.reagents) do
                        local k = tostring(g.item)
                        local c = n * (tonumber(g.count) or 1)
                        if not out[k] or c > out[k].count then out[k] = {count = c, makes = r.item, n = n} end
                    end
                end
            end
        end
        return out
    end)
end
-- FIGHT-05d (11-25: "just drop the mild spices from needing them at all in our  bags and topped off"; Tidwell with no
-- room in the bags or the bank): no Mild Spices carried, and a recipe that takes them keeps no ingredients (was: the cook
-- carried 20, bought again at 5, "sure keep mild spice in the bags", 11-17).
F.SPICE = '2678'
function F.takesSpices(r)
    for _, g in ipairs(r.reagents or {}) do if tostring(g.item) == F.SPICE then return true end end
    return false
end
-- FIGHT-05e (11-23, Ashgrove, no cook, keeping 20 Chunks of Boar Meat to cook his own: "no, no other cook is designated
-- for this. if that is what he needs then tidwell has to make it, or we buy it from the AH"): with a cook chosen (PROF-10)
-- only the cook cooks; the others' experience food is the cook's or the house's. No cook chosen: each cooks its own.
function F.isCook(ctx)
    local cook = NS.Prof and NS.Prof.leveler and NS.Prof.leveler(ctx.view, 'Cooking')
    return not cook or cook == ctx.char
end
NS.Rules.add{id = 'FIGHT-05c', title = 'What you cook your experience food from',
    wants = function(ctx)
        for _, k in ipairs(U.keys(F.cookFrom(ctx) or {})) do
            local e = F.cookFrom(ctx)[k]
            ctx:keep{item = k, count = e.count, where = 'bags', tier = 'fight',
                why = string.format('For %d %s: experience food you cook (5%% more experience from kills)', e.n,
                    tostring(ctx:name(e.makes)))}
        end
    end,
}

---------------------------------------------------------------------------------------------------
-- Trickle-down (FIGHT-40, FIGHT-41): what one character has outgrown, or holds past its carry and
-- extra stack, goes into the bank of another playing character that uses that kind now, the highest
-- level first, up to what that one carries plus a stack; whatever no one takes is sold.

F.POTION_LV, F.BANDAGE_FA = {}, {}
for _, p in ipairs(F.POTIONS) do F.POTION_LV[p[1]] = p[2] end
for _, b in ipairs(F.BANDAGES) do F.BANDAGE_FA[b[1]] = b[2] end
F.TYPES = {'food', 'drink', 'potion', 'bandage', 'buff'}
F.TYPE_WORD = {food = 'Food', drink = 'Drink', potion = 'Healing potions', bandage = 'Bandages', buff = 'Buff food'}
F.CARRY_RULE = {food = 'FIGHT-07', drink = 'FIGHT-07', potion = 'FIGHT-04', bandage = 'FIGHT-03', buff = 'FIGHT-05'}
F.CARRY_RULES = {['FIGHT-03'] = true, ['FIGHT-04'] = true, ['FIGHT-05'] = true, ['FIGHT-07'] = true}

-- Which supply an item is: 'food' (cooked food too), 'drink', 'buff', 'potion', 'bandage', or nil.
function F.supplyType(ctx, item)
    local id = idOf(item)
    if F.POTION_LV[id] then return 'potion' end
    if F.BANDAGE_FA[id] then return 'bandage' end
    return F.foodKind(ctx, item)
end
-- Its level in that kind's own terms: the First Aid a bandage needs, else the level it is used from.
function F.levelIn(ctx, t, item)
    local id = idOf(item)
    if t == 'bandage' then return F.BANDAGE_FA[id] end
    if t == 'potion' then return F.level(ctx, item, F.POTION_LV[id]) end
    return F.level(ctx, item, 1) or 1
end
function F.specOf(ctx, t)
    if t == 'food' or t == 'drink' then return F.foodSpec(ctx, t) end
    if t == 'potion' then return F.potionSpec(ctx) end
    if t == 'bandage' then return F.bandageSpec(ctx) end
    return F.buffSpec(ctx)
end

-- What the other playing characters hold that could go by mail (unbound, in their bags, bank or
-- mailbox), by item. The planner leaves Resting characters out, so they hold nothing here.
function F.othersHold(ctx)
    return F.memo(ctx, 'others', function()
        local out = {}
        for _, c in ipairs(ctx:keys('identity')) do
            if c ~= ctx.char then
                for _, h in ipairs(ctx.out.holdingsOf(c)) do
                    if not h.bound and (h.place == 'bags' or h.place == 'bank' or h.place == 'mail') then
                        out[h.item] = (out[h.item] or 0) + h.count
                    end
                end
            end
        end
        return out
    end)
end

NS.Rules.add{id = 'FIGHT-40', title = 'Outgrown supplies trickle down',
    -- From the receiver's side: of each kind it uses now (and buys, so never a mage's water), what the
    -- others hold of it comes by mail into its bank, up to its carry plus a stack, never bought
    -- (onlyMail). Its own carry and extra stack are claimed first (FIGHT-03..07, 39), and each giver's
    -- own the same way, so only what a giver does not use any more is free to come. The highest level
    -- is served first (order).
    wants = function(ctx)
        local others = F.othersHold(ctx)
        for _, t in ipairs(F.TYPES) do
            local s = F.specOf(ctx, t)
            if s and s.acquire ~= false and s.stack then
                local need = s.count + s.stack - s.have
                local items = {}
                if need > 0 then
                    for _, item in ipairs(U.keys(others)) do
                        if F.supplyType(ctx, item) == t and not (s.one and s.items[1] ~= item) then   -- FIGHT-07: one kind
                            local lv = F.levelIn(ctx, t, item)
                            if lv and lv >= s.tier and lv <= s.cap then items[#items + 1] = item end
                        end
                    end
                end
                if #items > 0 then
                    ctx:want{items = items, count = need, where = 'bank', tier = 'ahead', onlyMail = true,
                        order = -ctx:level(), label = t,
                        why = string.format('%s another character has outgrown: for your bank (%d of %d)',
                            F.TYPE_WORD[t], s.have, s.count + s.stack)}
                end
            end
        end
    end,
}

F.SOON = 5                                       -- FIGHT-42: usable within 5 levels

NS.Rules.add{id = 'FIGHT-42', title = 'A supply to use soon waits in the bank',
    -- A potion, bandage, food or drink too high to use yet waits in the bank, one stack at most, when
    -- the character reaches it within 5 levels. Its own claim comes before any other character's
    -- trickle-down want (FIGHT-40); past the stack, or further off, it trickles down or is sold.
    wants = function(ctx)
        local level = ctx:level()
        for item, c in U.spairs(F.counts(ctx)) do
            local i = c.all > 0 and ctx:info(item)
            local st = i and F.supplyType(ctx, item)
            -- FIGHT-07a (11-27): a mage keeps no food or drink for health he did not conjure, a later one neither (his
            -- buff food as anyone's: FIGHT-05g)
            if st and ctx:class() == 'MAGE' and (st == 'food' or st == 'drink') then st = nil end
            if i and i.req and i.req > level and i.req <= level + F.SOON and i.stack and st then
                ctx:keep{item = item, count = math.min(c.all, i.stack), where = 'bank', tier = 'ahead',
                    why = string.format('For level %d: waits in the bank', i.req)}
            end
        end
    end,
}

-- The house's cut, for what a stack would sell for (Q-AH-04; House.lua's when loaded).
local function cut() return NS.HouseRules and NS.HouseRules.CUT or 0.05 end

NS.Rules.add{id = 'FIGHT-41', title = 'Send or sell an outgrown supply',
    -- On the giver: a supply goes to another character only by trickle-down (a carry want buys its
    -- own, so nothing is sent twice), and only when what the receiver would pay for it beats what the
    -- stack sells for plus the stamp; otherwise it is sold and the receiver buys its own.
    mailable = function(ctx, w, st, n)
        local t = F.supplyType(ctx, st.item)
        if not t or n <= 0 then return n end
        if F.CARRY_RULES[w.rule] then return 0 end
        if w.rule ~= 'FIGHT-40' then return n end
        local usual = ctx:usual(st.item)
        local unit = ctx:vendorBuyPrice(st.item) or usual
        if not unit then return 0 end                                        -- it would not buy it: sold
        local sale = math.max(ctx:vendorPrice(st.item) * n, usual and math.floor(usual * (1 - cut()) * n) or 0)
        if unit * n > sale + NS.Planner.STAMP then return n end
        return 0
    end,
}

---------------------------------------------------------------------------------------------------
-- Ammo (FIGHT-15..21).

-- {kind, items (counted to full), count, buy, full, have, keep = {item = n}, slotted, slotLv,
--  usable = {item = level}, bagsUsable, stack, weaker = {item = true}} or nil without a ranged weapon.
function F.ammo(ctx)
    return F.memo(ctx, 'ammo', function()
        local eq = ctx:mine('equipped') or {}
        local ranged = eq[K.SLOT.ranged]
        local wi = ranged and ctx:info(ranged.item)
        local slotted = eq[K.SLOT.ammo] and eq[K.SLOT.ammo].item
        if (ranged and not wi) or (slotted and not ctx:info(slotted)) then
            -- not loaded: nothing is decided, but what is in the ammo slot is never sold on a doubt
            local out = {keep = {}, usable = {}, weaker = {}, bagsUsable = 0}
            local c = slotted and F.counts(ctx)[slotted]
            if c and c.all + c.phantom > 0 then out.keep[slotted] = c.all + c.phantom end
            return out
        end
        local kind = wi and wi.class == K.CLASS.weapon and F.FIRES[wi.sub]
        if not kind then return nil end                                      -- FIGHT-15
        local level = ctx:level()
        local fallback = {}
        for _, a in ipairs(F.AMMO[kind]) do fallback[key(a[1])] = a[2] end
        -- an item's level when it is ammo of this kind, else nil
        local function lv(item)
            local i = ctx:info(item)
            if not i or i.class ~= K.CLASS.projectile or i.sub ~= kind then return nil end
            return i.req or fallback[item] or 0
        end
        local out = {kind = kind, keep = {}, usable = {}, weaker = {}, bagsUsable = 0}
        local counts = F.counts(ctx)
        -- FIGHT-16: the best a vendor sells for the level, of the kind the weapon fires.
        for _, a in ipairs(F.AMMO[kind]) do
            local k = key(a[1])
            local l = lv(k) or a[2]
            if l <= level and F.seller(ctx, k) and (not out.buyLv or l > out.buyLv) then out.buy, out.buyLv = k, l end
        end
        out.slotLv = slotted and lv(slotted)
        out.slotted = out.slotLv and slotted or nil                            -- of another kind: not in use
        local best, bestLv
        for item, c in U.spairs(counts) do
            local l = lv(item)
            if l and l <= level and (c.all > 0 or c.phantom > 0) then
                out.usable[item] = l
                out.bagsUsable = out.bagsUsable + c.bags
                if c.all > 0 and (not bestLv or l > bestLv or (l == bestLv and item < best)) then best, bestLv = item, l end
            end
            if l and out.slotLv and l < out.slotLv and item ~= out.slotted and c.all > 0 then out.weaker[item] = true end
        end
        out.best, out.bestLv = best, bestLv
        -- FIGHT-17: full is the quiver's (or pouch's) slots times a stack, else 400.
        local binfo = out.buy and ctx:info(out.buy)
        local sinfo = out.slotted and ctx:info(out.slotted)
        out.stack = (sinfo and sinfo.stack) or (binfo and binfo.stack)
        local slots, bit, qbags = 0, F.AMMO_FAMILY[kind], {}
        for b, c in U.spairs(ctx:mine('bags') or {}) do
            local fam = type(c) == 'table' and tonumber(c.family) or 0
            if type(b) == 'number' and b > 0 and fam and fam > 0 and math.floor(fam / bit) % 2 == 1 then
                slots = slots + (c.size or 0)
                qbags[b] = c.size or 0
            end
        end
        -- FIGHT-17a (11-19, Bumblewit with 916 Heavy Shot in five bag slots: "i'm only a rogue all i do is shoot to pull mobs
        -- 1 time before a fight, for classes that don't have a quiver or ammo pouch only 1 extra stack of ammo is needed"):
        -- anyone but a hunter carries one stack, and no more is kept
        out.oneStack = tostring(ctx:class() or ''):upper() ~= 'HUNTER'
        if slots > 0 then
            out.full = binfo and binfo.stack and slots * binfo.stack               -- Q-ITEM-25: no guess
        elseif out.oneStack and out.stack then
            out.full = out.stack
        else
            out.full = F.AMMO_FULL
        end
        -- What counts towards full: ammo at least as good as what is bought (FIGHT-16).
        if out.buy and out.full then
            local list = {}
            for item, l in pairs(out.usable) do
                if l >= out.buyLv then list[#list + 1] = {item = item, l = l} end
            end
            table.sort(list, function(a, b)
                if a.l ~= b.l then return a.l > b.l end
                if (a.item == out.buy) ~= (b.item == out.buy) then return a.item == out.buy end
                return a.item < b.item
            end)
            local items, have, phantom, seen = {}, 0, 0, {}
            for _, e in ipairs(list) do
                items[#items + 1] = e.item; seen[e.item] = true
                have = have + counts[e.item].all
                phantom = phantom + counts[e.item].phantom
            end
            if not seen[out.buy] then items[#items + 1] = out.buy end
            out.items, out.have = items, have
            -- every counted copy stays, but past one stack for anyone but a hunter (FIGHT-17a)
            out.count = (out.oneStack and slots == 0) and out.full or (math.max(out.full, have) + phantom)
            -- FIGHT-17b (11-21, his partner's pouch: 1236 of 1600 asked 164 and 200, the vendor sells Heavy Shot only in
            -- lots of 200 and a buy of 164 brought 200, so 36 went into an ordinary bag slot): a quiver or pouch is
            -- filled only as far as whole lots of the seller's fit in it
            local s = slots > 0 and F.seller(ctx, out.buy)
            local lot = s and s.lot or 1
            if lot > 1 and out.count > have + phantom then
                out.count = out.count - ((out.count - have - phantom) % lot)
            end
            -- FIGHT-17c (11-24, her quiver: "Had me buy WAY too many arrows, i only had 1 slot letf in my quiever": 600 Razor
            -- Arrows at 957 of 2000, 4 stacks of Sharp Arrows in the quiver): a buy fills only the room it has now, its free
            -- slots and the bought kind's short stacks; other ammo's slots are room once it has gone (FIGHT-21)
            local stack = binfo and binfo.stack
            if slots > 0 and stack and out.count > have + phantom then
                local room, used = 0, {}
                for _, h in ipairs(ctx:stacks()) do
                    if h.place == 'bags' and qbags[tonumber(h.bag) or -1] then
                        used[h.bag] = (used[h.bag] or 0) + 1
                        if h.item == out.buy then room = room + math.max(0, stack - (h.count or 0)) end
                    end
                end
                for b, size in pairs(qbags) do room = room + math.max(0, size - (used[b] or 0)) * stack end
                local buyN = math.min(out.count - have - phantom, room)
                if lot > 1 then buyN = buyN - buyN % lot end
                out.count, out.room = have + phantom + math.max(0, buyN), room
            end
            out.slots, out.lot = slots, lot
            out.counted = seen
        end
        -- FIGHT-19: the ammo in use and the best kind held, every copy.
        for _, item in ipairs({out.slotted, out.best}) do
            if item and not (out.counted and out.counted[item]) and not out.keep[item] then
                local c = counts[item]
                local n = c and (c.all + c.phantom) or 0
                if n > 0 then out.keep[item] = n end
            end
        end
        return out
    end)
end

NS.Rules.add{id = 'FIGHT-16', title = 'Ammo for the ranged weapon',
    -- FIGHT-15 who carries it; FIGHT-16 the best a vendor sells for the level; FIGHT-17 full; FIGHT-18
    -- topped up at any seller (the vendor buys it when opened, FIGHT-13); FIGHT-19 the ammo in use and
    -- the best held are never sold, banked or mailed, and the bank's comes out.
    wants = function(ctx)
        local a = F.ammo(ctx)
        if not a then return end
        local word = F.AMMO_WORD[a.kind]
        if a.items then
            ctx:want{items = a.items, count = a.count, where = 'bags', tier = 'fight', label = 'ammo',
                why = string.format('Ammo (%s) for your ranged weapon: %d of %d', word, a.have, a.full)}
        end
        for _, item in ipairs(U.keys(a.keep)) do
            ctx:keep{item = item, count = a.keep[item], where = 'bags', tier = 'fight',
                why = item == a.slotted and 'The ammo in your ammo slot' or 'The best ammo you hold'}
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-16' then return end
        local a = F.ammo(ctx)
        F.offerVendor(ctx, w, a and a.buy)
    end,
}

NS.Rules.add{id = 'FIGHT-18a', title = 'Ammo at one stack',
    -- The one urgent field row: down to one stack (the game's stack size), out of town.
    wants = function(ctx)
        if not ctx.current or ctx:inTown() then return end
        local a = F.ammo(ctx)
        if not a or not a.stack then return end                             -- Q-ITEM-25: no guess
        -- FIGHT-17a: one stack is all a non-hunter carries: warned at a quarter of it (ours)
        local low = (a.oneStack and a.full == a.stack) and math.floor(a.stack / 4) or a.stack
        if a.bagsUsable > low then return end
        local s = a.buy and F.seller(ctx, a.buy)
        ctx:remind{text = low < a.stack and 'Ammo running low' or 'Ammo: 1 stack left', urgent = true, where = 'field', kind = 'ammo', tier = 'fight',
            item = a.buy, count = a.bagsUsable, place = s and {kind = 'vendor', npc = s.npc} or nil,
            why = string.format('%d %s left: %s sells more', a.bagsUsable, F.AMMO_WORD[a.kind],
                s and tostring(s.name) or 'a vendor')}
    end,
}

NS.Rules.add{id = 'FIGHT-20', title = 'Better ammo goes in the ammo slot',
    wants = function(ctx)
        if not ctx.current then return end
        local a = F.ammo(ctx)
        if not a then return end
        local best, bestLv, stack
        for item, l in U.spairs(a.usable) do
            local c = F.counts(ctx)[item]
            if c and c.bags > 0 and (not a.slotLv or l > a.slotLv) and (not bestLv or l > bestLv) then best, bestLv = item, l end
        end
        if not best then return end
        for _, h in ipairs(F.counts(ctx)[best].stacks) do
            if h.place == 'bags' and (not stack or h.count > stack.count) then stack = h end
        end
        local name = ctx:name(best)
        -- 'ammo-slot': the actions put it in the slot through the secure button (Q-SEC-12, UI-09)
        ctx:remind{text = 'Put ' .. name .. ' in your ammo slot', kind = 'ammo-slot', tier = 'fight', item = best,
            stack = stack.id, why = name .. ' is better than what your ammo slot holds'}
    end,
}

NS.Rules.add{id = 'FIGHT-21', title = 'Weaker ammo than the slot\'s goes',
    -- Vendored; destroyed only when no vendor buys it and the house has no price for it.
    wants = function(ctx)
        if not ctx.current or not ctx:inTown() then return end
        local a = F.ammo(ctx)
        if not a then return end
        for _, item in ipairs(U.keys(a.weaker)) do
            if ctx:vendorPrice(item) <= 0 and not ctx:usual(item) then
                for _, h in ipairs(F.counts(ctx)[item].stacks) do
                    if h.place == 'bags' then
                        ctx:remind{text = 'Destroy ' .. ctx:name(item), kind = 'destroy', tier = 'fight', where = 'town',
                            item = item, count = h.count, stack = h.id,
                            why = 'Weaker than the ammo in your slot, and no vendor buys it'}
                    end
                end
            end
        end
    end,
    fate = function(ctx, st)
        local a = F.ammo(ctx)
        if not a or not a.weaker[st.item] then return end
        local v = ctx:vendorPrice(st.item) * st.count
        -- FIGHT-21a (11-24: her Sharp Arrows banked "for the house" while they filled her quiver): his wish beats any worth
        if v > 0 then ctx:offer{fate = 'vendor', value = v, wish = true, why = 'Weaker than the ammo in your slot'} end
    end,
}

---------------------------------------------------------------------------------------------------
-- The rogue's kit (FIGHT-22..29): Thieves' Tools, every poison, Flash Powder.

local function isRogue(ctx) return ctx:class() == 'ROGUE' end

-- Whether this rogue can make a poison: its Poisons window says so; before the window is read, the
-- two first ranks that come with the skill.
function F.knowsPoison(ctx, id)
    local rec = ctx:mine('recipes')
    local seen = false
    if rec then
        for _, list in U.spairs(rec) do
            if type(list) == 'table' then
                for spell, r in pairs(list) do
                    if type(r) == 'table' and F.POISON[idOf(r.item) or 0] then
                        seen = true
                        if (idOf(r.item) == id or spell == F.POISON_SPELL[id]) and r.learned ~= false then return true end
                    end
                end
            end
        end
    end
    if seen then return false end
    return F.POISON_FIRST[id] or false
end

-- {lines = {{item, name, stack, have, make}}, best = {item = true}, reagents = {item = {need, for}},
--  order} for a rogue that has Poisons; nil otherwise.
function F.rogueKit(ctx)
    return F.memo(ctx, 'rogue', function()
        if not isRogue(ctx) then return nil end
        local level = ctx:level()
        if level < F.POISON_LEVEL or not ctx:skill('Poisons') then return nil end   -- SKILL-05
        local out = {lines = {}, best = {}, reagents = {}, order = {}}
        for _, line in ipairs(F.POISON_LINES) do
            local best
            for _, r in ipairs(line.ranks) do
                if r[2] <= level and F.knowsPoison(ctx, r[1]) then best = r[1] end   -- FIGHT-23: the best rank
            end
            if best then
                local k = key(best)
                local info = ctx:info(k)
                local stack = info and info.stack
                local have = F.held(ctx, k)
                -- FIGHT-24: made again once the bank's stack is used up (bags and bank down to one stack)
                local make = (stack and have <= stack) and (2 * stack - have) or 0
                out.lines[#out.lines + 1] = {item = k, name = info and info.name or line.name, stack = stack, have = have, make = make}
                out.best[k] = true
                if make > 0 then
                    for _, r in ipairs(F.POISON_RECIPES[best] or {}) do
                        local rk = key(r[1])
                        local m = out.reagents[rk]
                        if not m then m = {need = 0, ['for'] = {}}; out.reagents[rk] = m; out.order[#out.order + 1] = rk end
                        m.need = m.need + make * r[2]
                        m['for'][#m['for'] + 1] = make .. ' ' .. (info and info.name or line.name)
                    end
                end
            end
        end
        return out
    end)
end

-- A stack in the bags and one in the bank; the bags refill from the bank; more is got only once the
-- bank's is used up; extras wait in the bank (FIGHT-24, FIGHT-25).
local function bagsAndBank(ctx, item, stack, have, what)
    local why = string.format("%s: a stack in your bags and one in the bank (%d of %d)", what, have, 2 * stack)
    ctx:want{item = item, count = stack, where = 'bags', tier = 'fight', mail = false, label = 'bags', why = why}
    ctx:want{item = item, count = stack, where = 'bank', tier = 'fight', mail = false, label = 'bank',
        acquire = have <= stack, why = why}
    if have > 2 * stack then
        ctx:keep{item = item, count = have - 2 * stack, where = 'bank', tier = 'fight', why = what .. ': extras wait in the bank'}
    end
end

-- Every copy held, wherever it is (FIGHT-26).
local function keepAll(ctx, item, why)
    local n = F.held(ctx, item)
    if n > 0 then ctx:keep{item = item, count = n, where = 'any', tier = 'fight', why = why} end
end

NS.Rules.add{id = 'FIGHT-22', title = "Thieves' Tools once it can pick locks",
    wants = function(ctx)
        local item = key(L.THIEVES_TOOLS)
        local n = F.held(ctx, item)
        if isRogue(ctx) and ctx:knows('Pick Lock') then
            ctx:want{item = item, count = 1, where = 'bags', tier = 'fight', mail = false,
                why = 'Pick Lock needs them: always in your bags'}
            if n > 1 then ctx:keep{item = item, count = n - 1, where = 'any', tier = 'fight', why = "Thieves' Tools: never sold"} end
        else
            keepAll(ctx, item, "Thieves' Tools: never sold")
        end
    end,
    source = function(ctx, w)
        if w.rule == 'FIGHT-22' then F.offerVendor(ctx, w, w.items[1]) end
    end,
}

NS.Rules.add{id = 'FIGHT-23', title = 'A stack of every poison, the best rank',
    -- FIGHT-23 every poison it can use, best rank for its level, from 20; FIGHT-24 a stack in the bags
    -- and one in the bank, made again when the bank's is used up, extras in the bank; FIGHT-26 every
    -- other poison held (a lower rank, a non-rogue's) is kept; FIGHT-27 made, not bought.
    wants = function(ctx)
        local kit = F.rogueKit(ctx)
        local done = {}
        for _, p in ipairs(kit and kit.lines or {}) do
            done[p.item] = true
            if p.stack then bagsAndBank(ctx, p.item, p.stack, p.have, p.name)
            else keepAll(ctx, p.item, p.name .. ': never sold') end           -- Q-ITEM-25: no stack, no make
        end
        for item, c in U.spairs(F.counts(ctx)) do
            if not done[item] and F.POISON[idOf(item) or 0] and c.all > 0 then
                ctx:keep{item = item, count = c.all, where = 'any', tier = 'fight', why = 'A poison: never sold'}
            end
        end
    end,
    -- Made in the Poisons window. Its reagents are wants of their own (FIGHT-27), so the make costs
    -- nothing here: the gold is counted once, on the reagents.
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-23' or w.unmet <= 0 then return end
        ctx:offer{kind = 'craft', item = w.items[1], count = w.unmet, cost = 0,
            minutes = math.ceil(w.unmet * F.MAKE_SECONDS / 60), why = 'Made in your Poisons window'}
    end,
}

NS.Rules.add{id = 'FIGHT-27', title = 'Poison reagents from the rogue suppliers',
    -- FIGHT-27 the reagents are bought, the poisons made; FIGHT-28 a make waits for its reagents in
    -- the bags (the bank's come out first); FIGHT-29 a reagent no known vendor sells: the row names a
    -- rogue supplier not yet seen to sell it, as likely.
    wants = function(ctx)
        local kit = F.rogueKit(ctx)
        if not kit then return end
        for _, item in ipairs(kit.order) do
            local r = kit.reagents[item]
            ctx:want{item = item, count = r.need, where = 'bags', tier = 'fight',
                why = string.format('For %s, made in your Poisons window: %d of %d', table.concat(r['for'], ' and '),
                    F.held(ctx, item), r.need)}
            if ctx.current and not F.seller(ctx, item) then
                local s = F.seller(ctx, key(L.FLASH_POWDER))                   -- a rogue supplier
                for _, other in ipairs(kit.order) do s = s or F.seller(ctx, other) end
                if s then
                    ctx:remind{text = 'Buy ' .. ctx:name(item) .. ' (likely)', tier = 'fight', item = item,
                        place = {kind = 'vendor', npc = s.npc},
                        why = tostring(s.name) .. ' likely sells it: no vendor seen sells it yet'}
                end
            end
        end
    end,
    source = function(ctx, w)
        if w.rule == 'FIGHT-27' then F.offerVendor(ctx, w, w.items[1]) end
    end,
}

NS.Rules.add{id = 'FIGHT-25', title = 'Flash Powder once Vanish is known',
    wants = function(ctx)
        local item = key(L.FLASH_POWDER)
        local info = ctx:info(item)
        if isRogue(ctx) and ctx:knows('Vanish') and info and info.stack then
            bagsAndBank(ctx, item, info.stack, F.held(ctx, item), 'Flash Powder for Vanish')
        else
            keepAll(ctx, item, 'Flash Powder: never sold')
        end
    end,
    source = function(ctx, w)
        if w.rule == 'FIGHT-25' then F.offerVendor(ctx, w, w.items[1]) end
    end,
}

NS.Rules.add{id = 'FIGHT-26', title = "Poisons, Flash Powder and Thieves' Tools never go",
    -- Kept by FIGHT-22/23/25 (every copy); never mailed either, whatever wants them.
    mailable = function(ctx, w, st, n)
        if F.NEVER_MAILED[idOf(st.item) or 0] then return 0 end
        return n
    end,
}

---------------------------------------------------------------------------------------------------
-- Pet food (FIGHT-30..33). FIGHT-34, the diet in chat and /af pet, is the game side's.

function F.diet(ctx, pet)
    local out, any = {}, false
    for k, v in pairs(type(pet.diet) == 'table' and pet.diet or {}) do
        local n = type(v) == 'string' and F.FOOD_KIND[v] or (v == true and tonumber(k)) or nil
        if n then out[n] = true; any = true end
    end
    if not any then                                                          -- Q-SPELL-12
        for _, n in ipairs(F.PET_FAMILY_DIET[pet.family or ''] or {}) do out[n] = true; any = true end
    end
    return any and out or nil
end

-- FIGHT-31: whether her pet eats this and is filled by it.
function F.petFills(ctx, item)
    if not item or ctx:class() ~= 'HUNTER' then return false end
    local pet = ctx:mine('pet')
    local diet = pet and F.diet(ctx, pet)
    local f = diet and F.refAll(ctx, 'guide.petfood')[idOf(item)]
    return f ~= nil and diet[f[1]] == true and (f[2] or 0) >= (pet.level or ctx:level()) - F.PET_FULL
end

function F.petSpec(ctx)
    return F.memo(ctx, 'pet', function()
        if ctx:class() ~= 'HUNTER' then return nil end
        local pet = ctx:mine('pet')
        local diet = pet and F.diet(ctx, pet)
        if not diet then return nil end                                      -- no pet, or a demon
        local words = {}
        for n = 1, #F.FOOD_WORD do if diet[n] then words[#words + 1] = F.FOOD_WORD[n] end end
        -- FIGHT-31 (11-24: "if a hunter and pet can eat and share the same food, only keep 1 stack in the bags"): her own
        -- food fills the pet: that one stack is both
        local own = F.foodSpec(ctx, 'food')
        if own and own.items[1] and F.petFills(ctx, own.items[1]) then
            return {shared = own.items[1], diet = table.concat(words, ', ')}
        end
        local plv = pet.level or ctx:level()
        local guide = F.refAll(ctx, 'guide.petfood')
        local function benefit(id)
            local f = id and guide[id]
            if not f or not diet[f[1]] then return nil end
            if (f[2] or 0) >= plv - F.PET_FULL then return 'full' end
            if (f[2] or 0) >= plv - F.PET_PART then return 'part' end
            return nil                                                       -- FIGHT-32: too low
        end
        -- FIGHT-33: the cheapest vendor food that fills the pet, then the nearest.
        local buy, buyS
        for _, id in ipairs(U.keys(guide)) do
            local k = key(id)
            if benefit(id) == 'full' and ctx:info(k) then
                local s = F.seller(ctx, k)
                if s and (not buy or s.unit < buyS.unit or (s.unit == buyS.unit and (s.near < buyS.near
                    or (s.near == buyS.near and id < idOf(buy))))) then buy, buyS = k, s end
            end
        end
        -- FIGHT-31: one kind: the most held of the foods that fill it while over half a stack, else the vendor's
        local best
        for item, c in U.spairs(F.counts(ctx)) do
            if c.all > 0 and benefit(idOf(item)) == 'full' then
                local s = F.seller(ctx, item)
                local e = {item = item, n = c.all, cost = s and s.unit or ctx:vendorPrice(item)}
                if not best or e.n > best.n or (e.n == best.n and (e.cost < best.cost or (e.cost == best.cost and e.item < best.item))) then
                    best = e
                end
            end
        end
        local one = best and best.item or buy
        if not one then return nil end
        local info = ctx:info(buy or one)
        if not (info and info.stack) then return nil end                    -- Q-ITEM-25
        if buy and best and one ~= buy and best.n <= math.floor(info.stack * F.HALF) then one, best = buy, nil end
        local have = best and best.item == one and best.n or F.held(ctx, one)
        return {items = {one}, count = one == buy and info.stack or math.min(have, info.stack), buy = one == buy and buy or nil,
            have = have, diet = table.concat(words, ', ')}
    end)
end

NS.Rules.add{id = 'FIGHT-31', title = 'One stack of pet food',
    -- FIGHT-30 what the pet eats stays in the bags (never sold, mailed or banked; the bank's comes
    -- out); FIGHT-31 one stack across its foods, looted food too; the hunter's own food is claimed
    -- first (FIGHT-07 comes earlier), so it is not counted twice; FIGHT-32 levels; FIGHT-33 the buy.
    wants = function(ctx)
        local s = F.petSpec(ctx)
        if not s or s.shared then return end                                 -- FIGHT-31: her own stack is both
        ctx:want{items = s.items, count = s.count, where = 'bags', tier = 'fight', label = 'pet',
            why = string.format('Food for your pet (it eats %s): %d of %d', s.diet, s.have, s.count)}
    end,
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-31' then return end
        local s = F.petSpec(ctx)
        F.offerVendor(ctx, w, s and s.buy)
    end,
}

---------------------------------------------------------------------------------------------------
-- A shaman's totems (FIGHT-35): one each in its bags, never banked, sold, mailed or destroyed.
-- FIGHT-35a: a second copy stays where it is. A totem banked on Forever comes back by mail ("Lost
-- Item" from Steamwheedle Lost and Found), and the game will not hand over a second while one is
-- carried, nor let the mail be deleted: it falls off in about 30 days. So it is never asked for (the player,
-- 11-16: "can we do a work around so that its not always sending me to constantly collect my mail").

NS.Rules.add{id = 'FIGHT-35', title = "A shaman's totems stay in its bags",
    wants = function(ctx)
        if ctx:class() ~= 'SHAMAN' then return end
        for _, id in ipairs(U.keys(L.TOTEMS)) do
            local n = F.held(ctx, key(id))
            if n > 0 then
                ctx:keep{item = key(id), count = 1, where = 'bags', tier = 'fight',
                    why = 'Your totem spells need it in your bags'}
                if n > 1 then
                    ctx:keep{item = key(id), count = n - 1, where = 'stay', tier = 'fight',
                        why = 'A second totem: the game gives no second while you carry one; it falls off the mail in time'}
                end
            end
        end
    end,
    mailable = function(ctx, w, st, n)
        if ctx:class() == 'SHAMAN' and L.TOTEMS[idOf(st.item) or 0] then return 0 end
        return n
    end,
}

---------------------------------------------------------------------------------------------------
-- Repair (FIGHT-37): whenever a repairer is close and any gear needs it. The auto-repair at the
-- vendor is the actions' (FIGHT-38).

-- Every repairer of this zone: the ones seen to repair (the same subzone first), then the guide's he has not read
-- (DATA-09a: one he read that does not repair is passed). FIGHT-37 (11-27): the errands pick the one near him or on
-- his way (Core/Errands.lua placeRepair).
function F.repairers(ctx)
    return F.memo(ctx, 'repairers', function()
        local w = ctx:where()
        if not w.zone then return {} end
        local seen, out, has = {}, {}, {}
        for _, npc in ipairs(ctx:fact('vendorsIn', w.zone) or {}) do
            local v = ctx:fact('vendor', npc)
            if v and v.repair and not has[npc] then
                has[npc] = true
                seen[#seen + 1] = {npc = npc, rank = (w.sub and v.place and v.place.sub == w.sub) and 0 or 1}
            end
        end
        table.sort(seen, function(a, b)
            if a.rank ~= b.rank then return a.rank < b.rank end
            return tostring(a.npc) < tostring(b.npc)
        end)
        for _, e in ipairs(seen) do out[#out + 1] = e.npc end
        local faction = ctx:me().faction
        local side = faction == 'Horde' and 'H' or faction == 'Alliance' and 'A' or nil
        local guide = {}
        for _, npc in ipairs(ctx:ref('guide.places', 'repair') or {}) do
            local g = ctx:ref('guide.npcs', npc)
            local z = g and ctx:ref('guide.zones', g[3])
            -- DATA-09a: a guide repairer he has read that does not repair is no repairer (his live capture wins)
            local live = ctx:fact('vendor', npc)
            if z and z[1] == w.zone and (not side or tostring(g[2]):find(side, 1, true)) and not (live and not live.repair)
                    and not has[npc] then
                has[npc] = true
                guide[#guide + 1] = npc
            end
        end
        table.sort(guide)
        for _, npc in ipairs(guide) do out[#out + 1] = npc end
        return out
    end)
end
-- The first of them: one seen to repair (the same subzone first), else the guide's.
function F.repairer(ctx) return F.repairers(ctx)[1] end

NS.Rules.add{id = 'FIGHT-37', title = 'Repair when a repairer is close',
    wants = function(ctx)
        if not ctx.current then return end
        local worst
        for _, e in U.spairs(ctx:mine('equipped') or {}) do
            if e.durMax and e.durMax > 0 and e.dur and e.dur < e.durMax then
                local pct = e.dur / e.durMax
                if not worst or pct < worst then worst = pct end
            end
        end
        if not worst then return end
        local all = F.repairers(ctx)
        if #all == 0 then return end
        -- FIGHT-37 (11-27: "Only near or on the way"): every repairer of the zone; the errands take the one his journey
        -- stops at anyway, else one within 150 yd of him, else in a town one on his way (Core/Errands.lua placeRepair)
        ctx:remind{text = 'Repair', kind = 'repair', tier = 'fight', where = 'town', near = F.REPAIR_NEAR,
            place = {kind = 'vendor', npc = all[1], npcs = all},
            why = string.format('Your gear is down to %d%%', math.floor(worst * 100 + 0.5))}
    end,
}

---------------------------------------------------------------------------------------------------
-- The items these rules weigh, for the readers to load at login (decided nothing until loaded).
function F.preloadIds(guide)
    local ids = {}
    for id in pairs(F.DRINKS) do ids[id] = true end
    for id in pairs(F.BUFF_FOOD) do ids[id] = true end
    for _, p in ipairs(F.POTIONS) do ids[p[1]] = true end
    for _, b in ipairs(F.BANDAGES) do ids[b[1]] = true end
    for _, list in pairs(F.AMMO) do for _, a in ipairs(list) do ids[a[1]] = true end end
    for id, recipe in pairs(F.POISON_RECIPES) do
        ids[id] = true
        for _, r in ipairs(recipe) do ids[r[1]] = true end
    end
    ids[L.FLASH_POWDER], ids[L.THIEVES_TOOLS], ids[L.FLINT] = true, true, true
    for id in pairs(L.TOTEMS) do ids[id] = true end
    for id in pairs((guide or {}).petfood or {}) do ids[id] = true end
    for id in pairs(F.LURES) do ids[id] = true end                    -- FIGHT-43
    for _, list in ipairs({F.STONES.edged, F.STONES.blunt, F.KITS, F.SPIKES}) do  -- OTHER-08
        for _, e in ipairs(list) do ids[e[1]] = true end
    end
    return ids
end

---------------------------------------------------------------------------------------------------
-- FIGHT-43: the fisherman's lures (the player, 11-16: "add a stack of fishing lures, the highest we can buy,
-- for our fisherman ... to make sure we are topped off on fishing equipment"). The fisherman carries a
-- stack of the best lure its Fishing can use that a vendor sells, topped off like any supply (bought
-- when such a vendor opens, FIGHT-13); every lure it can use is kept, never sold; a lure on any other
-- character goes to the fisherman. A lure's bonus and its Fishing come from its tooltip; this table
-- only knows the lures, and their bonus until a tooltip is read.
F.LURES = {[6529] = 25, [6530] = 50, [6811] = 50, [6532] = 75, [7307] = 75, [6533] = 100}

local function lureBonus(ctx, item)
    local f = ctx:flags(item)
    return f.lure or F.LURES[idOf(item) or 0]
end
-- Whether this character's Fishing can use the lure: only when its tooltip was read (no guess).
local function lureUsable(ctx, item, fishing)
    local f = ctx:flags(item)
    if not f.tooltip then return false end
    return (f.reqFishing or 0) <= fishing
end
local function fisherman(ctx)
    local acct = ctx:fact('settings', 'account')
    return acct and acct.fisherman or nil
end

-- Every planned character with Fishing ({char, fishing}), the designated fisherman first, then the
-- most Fishing (a lower "fisherman alt" after him).
local function fishers(ctx)
    local fm, out = fisherman(ctx), {}
    for _, c in ipairs(ctx:keys('identity')) do
        local st, sk = ctx:fact('settings', c), ctx:fact('skills', c)
        local f = sk and sk.Fishing and sk.Fishing.rank
        if f and f > 0 and not (st and st.resting) then out[#out + 1] = {char = c, fishing = f} end
    end
    table.sort(out, function(a, b)
        if (a.char == fm) ~= (b.char == fm) then return a.char == fm end
        if a.fishing ~= b.fishing then return a.fishing > b.fishing end
        return a.char < b.char
    end)
    return out
end

-- The best lure a fisher could use: the best usable among the lures it holds and those a vendor sells.
local function bestFor(ctx, char, fishing)
    local best = 0
    local held = {}
    for _, h in ipairs(ctx.out.holdingsOf(char)) do held[h.item] = true end
    for id, bonus in pairs(F.LURES) do
        local item = key(id)
        if lureUsable(ctx, item, fishing) and (held[item] or ctx:vendorBuyPrice(item)) then
            best = math.max(best, lureBonus(ctx, item) or bonus)
        end
    end
    for item in pairs(held) do
        local b = lureBonus(ctx, item)
        if b and lureUsable(ctx, item, fishing) then best = math.max(best, b) end
    end
    return best
end

NS.Rules.add{id = 'FIGHT-43', title = 'Fishing lures for the fisherman',
    wants = function(ctx)
        local fishing = ctx:skill('Fishing')
        if not fishing or fishing <= 0 then return end
        local fm = fisherman(ctx)
        local best = bestFor(ctx, ctx.char, fishing)
        if best <= 0 then return end
        -- the fisherman tops off a stack of the best one a vendor sells, when it is his best
        local buy, stack
        if fm == ctx.char then
            for id in U.spairs(F.LURES) do
                local item = key(id)
                if lureUsable(ctx, item, fishing) and lureBonus(ctx, item) == best and ctx:vendorBuyPrice(item) then buy = item end
            end
            local info = buy and ctx:info(buy)
            stack = info and info.stack
            if not (stack and stack > 0) then buy = nil end
        end
        if buy then
            ctx:want{item = buy, count = stack, where = 'bags', tier = 'fight',
                why = 'A stack of ' .. ctx:name(buy) .. ' for fishing (+' .. tostring(best) .. ')'}
        end
        -- the lures at its own best level ride in the bags and are never sold; lower ones go on (FIGHT-43a).
        -- FIGHT-43b: the stack the fisherman buys is the want's: the keep holds only what is beyond it, else the keep
        -- took every bauble bought and the stack was bought again and again (11-16: 66 Bright Baubles
        -- bought for a stack of 20, "instead of topping me of to a total of 20 it bought so many and now
        -- i'm broke")
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and not seen[h.item] and lureUsable(ctx, h.item, fishing) and lureBonus(ctx, h.item) == best then
                seen[h.item] = true
                local n = ctx:held(h.item) - ctx:held(h.item, 'worn')
                if h.item == buy then n = n - stack end
                if n > 0 then
                    ctx:keep{item = h.item, count = n, where = 'bags', tier = 'fight', why = 'Your fishing lures'}
                end
            end
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'FIGHT-43' then return end
        F.offerVendor(ctx, w, w.items[1])
    end,
    -- A lure nobody here keeps goes to the character it is still the best for: the fisherman first, else
    -- a lower fisherman alt; with nobody, it is sold (no offer here: the selling rules take it).
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank' and st.place ~= 'mail') then return end
        local b = lureBonus(ctx, st.item)
        if not b then return end
        for _, f in ipairs(fishers(ctx)) do
            if f.char ~= ctx.char and lureUsable(ctx, st.item, f.fishing) and bestFor(ctx, f.char, f.fishing) == b then
                ctx:offer{fate = 'mail', to = f.char, value = 1e8, why = 'A fishing lure for ' .. NS.Planner.short(f.char)}
                return
            end
        end
    end}

---------------------------------------------------------------------------------------------------
-- The best version of the level (OTHER-08, 11-15: "every slot and bags; enchants (before an item binds, or on
-- the enchanter's own gear); stones, kits and spikes; ..."). A melee character carries the best weapon stone its
-- weapons take and the armor kit it can use, like its other supplies (FIGHT-12: to full); each is bought, or made
-- by one of our own crafters when that is cheaper (PROF-21: the house first; the stamp counted, MAIL-04). A shield
-- spike and an enchant are suggestions only: permanent enchants the addon never puts on, and never trades for.
-- The stone's button in the missing-buffs bar is Rules/Field.lua's (UI-43); its press Game/Field.lua's.

-- Weapon stones by the edge they take, each {item, level used from} (the client's req wins; these stand in until
-- it is read). Elemental Sharpening Stone is left out: a crit buff, not damage, and dear (ours).
F.STONES = {
    edged = {{2862, 1}, {2863, 5}, {2871, 15}, {7964, 25}, {12404, 35}},      -- sharpening stones
    blunt = {{3239, 1}, {3240, 5}, {3241, 15}, {7965, 25}, {12643, 35}},      -- weightstones
}
F.STONE_WORD = {edged = 'Sharpening stone', blunt = 'Weightstone'}
F.STONE_WORDS = {edged = 'Sharpening stones', blunt = 'Weightstones'}
-- Which stone a weapon takes (Q-ITEM-24: weapon subclasses): edged for axes, polearms, swords and daggers, blunt
-- for maces and staves. Fist weapons (13) are left out: which one they take is not known here (never a guess).
F.EDGE = {[0] = 'edged', [1] = 'edged', [6] = 'edged', [7] = 'edged', [8] = 'edged', [15] = 'edged',
    [4] = 'blunt', [5] = 'blunt', [10] = 'blunt'}
F.STONE_HANDS = {{hand = 'main', slot = 16, word = 'main hand'}, {hand = 'off', slot = 17, word = 'off hand'}}
F.STONE_COUNT = 5            -- a hand, kept to full (FIGHT-12); one lasts 30 minutes (ours, adjustable)
-- Armor kits {item, level}: a permanent armor bonus for the chest, legs, hands or feet (Forever: stamina too).
F.KITS = {{2304, 1}, {2313, 5}, {4265, 20}, {8173, 30}, {15564, 40}}
F.KIT_SLOTS = {5, 7, 10, 8}
F.KIT_WORD = {[5] = 'chest', [7] = 'legs', [10] = 'hands', [8] = 'feet'}
-- Shield spikes {item, item level}: suggested for a shield with nothing on it.
F.SPIKES = {{6042, 30}, {7967, 43}, {12645, 55}}
-- Who is melee: warriors and rogues; paladins, shamans and druids by the spec picked (else OneForAll's read of it,
-- as the gear rules read it; none: nothing, never a guess). A rogue takes stones only until it poisons (FIGHT-23:
-- its poisons hold the same place on the weapon); a shaman's weapon imbues and a druid's forms leave a stone
-- nothing to do, so they carry kits only.
F.ALWAYS_MELEE = {WARRIOR = true, ROGUE = true}
F.MELEE_SPECS = {PALADIN = {Protection = true, Retribution = true}, SHAMAN = {Enhancement = true},
    DRUID = {['Feral Combat'] = true, ['Feral (Bear)'] = true}}
F.NO_STONES = {SHAMAN = true, DRUID = true}
F.SUGGEST = 'A suggestion: done by hand'       -- the greyed rows' word (never the big button's, UI-08)
F.CHEAP = 0.10              -- an enchant's or a spike's missing materials at most a tenth of the spare gold (ours)
F.DIFF_RANK = {orange = 4, yellow = 3, green = 2, grey = 1}

-- One answer per plan for the whole account (the make-or-buy plan every character reads).
function F.memoAll(ctx, name, fn)
    local m = memos[ctx.view]
    if not m then m = {}; memos[ctx.view] = m end
    local k = '*|' .. name
    local v = m[k]
    if v == nil then
        v = fn(ctx)
        if v == nil then v = false end
        m[k] = v
    end
    return v or nil
end

-- Another character's context on the same plan (the gear rules' way).
function F.ctxFor(ctx, char)
    if char == ctx.char then return ctx end
    return NS.Rules.context(ctx.view, char, nil, ctx.rule, ctx.out)
end

-- The playing characters (never a Resting one, OTHER-09).
function F.playing(ctx)
    if NS.Prof and NS.Prof.playing then return NS.Prof.playing(ctx) end
    local out = {}
    for _, c in ipairs(ctx:keys('identity')) do
        local s = ctx:fact('settings', c)
        if not (s and s.resting) then out[#out + 1] = c end
    end
    return out
end

-- The enchant on a link: its number, 0 for none, nil with no link (unknown: nothing is decided).
function F.enchantOf(link)
    if type(link) ~= 'string' then return nil end
    local e = link:match('item:%-?%d+:(%-?%d*)')
    if e == nil then return nil end
    return tonumber(e) or 0
end

-- The spec picked (else OneForAll's read of it), by name.
function F.specName(ctx)
    local s = ctx:mine('settings')
    if s and s.spec then return s.spec end
    -- GEAR-09: OneForAll's read of the spec (its talent tree)
    local spec = NS.Gear and NS.Gear.specOf(ctx.view, ctx.char, tostring(ctx:class() or ''):upper())
    return spec and spec[1] or nil
end

-- {stones = bool, kits = true} for a melee character, else nil.
function F.melee(ctx)
    return F.memo(ctx, 'melee', function()
        local cls = tostring(ctx:class() or ''):upper()
        local melee = F.ALWAYS_MELEE[cls]
        if not melee and F.MELEE_SPECS[cls] then
            local spec = F.specName(ctx)
            melee = spec ~= nil and F.MELEE_SPECS[cls][spec] or false
        end
        if not melee then return nil end
        local stones = not F.NO_STONES[cls]
        if cls == 'ROGUE' and ctx:level() >= F.POISON_LEVEL and ctx:skill('Poisons') then stones = false end
        return {stones = stones, kits = true}
    end)
end

-- The hands holding a weapon that takes a stone: {hand, slot, word, weapon (key), kind}.
function F.stoneHands(ctx)
    local eq = ctx:mine('equipped') or {}
    local out = {}
    for _, h in ipairs(F.STONE_HANDS) do
        local e = eq[h.slot]
        local i = e and e.item and ctx:info(e.item)
        local kind = i and i.class == K.CLASS.weapon and F.EDGE[i.sub or -1]
        -- a profession tool in the hand (the smith's hammer is a mace to the game, Q-ITEM-20) takes none
        if kind and not ctx:isTool(e.item) then
            out[#out + 1] = {hand = h.hand, slot = h.slot, word = h.word, weapon = e.item, kind = kind}
        end
    end
    return out
end

-- The level a stone of a kind is used from, nil when the item is no stone of that kind.
F.STONE_OF = {}
for kind, list in pairs(F.STONES) do for _, e in ipairs(list) do F.STONE_OF[key(e[1])] = {kind = kind, lv = e[2]} end end
function F.stoneLevel(ctx, item, kind)
    local s = F.STONE_OF[key(idOf(item) or 0)]
    if not s or s.kind ~= kind then return nil end
    return F.level(ctx, item, s.lv) or s.lv
end

-- Who of ours makes an item: {{char, prof, spell, r}} from the recipes read (learned; the craft plan's own test,
-- tools held, when it is loaded).
function F.makersOf(ctx, item)
    local out = {}
    for _, c in ipairs(F.playing(ctx)) do
        local m
        if NS.Prof and NS.Prof.makes then
            m = NS.Prof.makes(ctx, c)[item]
        else
            for prof, list in U.spairs(ctx:fact('recipes', c) or {}) do
                if type(list) == 'table' then
                    for spell, r in U.spairs(list) do
                        if not m and type(r) == 'table' and r.learned ~= false and tostring(r.item) == tostring(item)
                                and type(r.reagents) == 'table' and #r.reagents > 0 then
                            m = {prof = prof, spell = spell, r = r}
                        end
                    end
                end
            end
        end
        if m then out[#out + 1] = {char = c, prof = m.prof, spell = m.spell, r = m.r} end
    end
    return out
end

-- Something this character can get: held, sold by a vendor, priced at the house, or made by one of ours.
function F.gettable(ctx, item)
    return F.obtainable(ctx, item) or #F.makersOf(ctx, item) > 0
end

-- The best of a line this level can use and get: its key and level, or nil.
function F.bestLine(ctx, list)
    local level = ctx:level()
    local best, bestLv
    for _, e in ipairs(list) do
        local k = key(e[1])
        local lv = F.level(ctx, k, e[2]) or e[2]
        if ctx:info(k) and lv <= level and (not bestLv or lv > bestLv) and F.gettable(ctx, k) then best, bestLv = k, lv end
    end
    return best, bestLv
end

-- The best first, then every held one of the line at least as good (the kind it uses now, FIGHT-40); the count held.
local function atLeast(ctx, list, lv, best)
    local level = ctx:level()
    local items, have, more = {best}, F.held(ctx, best), {}
    for _, e in ipairs(list) do
        local k = key(e[1])
        local l = F.level(ctx, k, e[2]) or e[2]
        if k ~= best and l >= lv and l <= level and F.held(ctx, k) > 0 then more[#more + 1] = {k = k, l = l} end
    end
    table.sort(more, function(a, b) if a.l ~= b.l then return a.l > b.l end return a.k < b.k end)
    for _, e in ipairs(more) do items[#items + 1] = e.k; have = have + F.held(ctx, e.k) end
    return items, have
end

local function joinWords(list)
    if #list <= 1 then return list[1] or '' end
    return table.concat(list, ', ', 1, #list - 1) .. ' and ' .. list[#list]
end
F.joinWords = joinWords

-- OTHER-08: what this character carries for the best version of its level: {key, item (the one to get), items
-- (counted), count, have, words (where it goes)}. A stone a hand of each kind its weapons take; a kit for each
-- chest, legs, hands and feet piece worn with nothing on it (read from its link: none read, nothing decided).
function F.bestSpecs(ctx)
    return F.memo(ctx, 'best', function()
        local m = F.melee(ctx)
        local out = {}
        if not m then return out end
        if m.stones then
            local per, order = {}, {}
            for _, h in ipairs(F.stoneHands(ctx)) do
                if not per[h.kind] then per[h.kind] = {n = 0, words = {}}; order[#order + 1] = h.kind end
                per[h.kind].n = per[h.kind].n + 1
                table.insert(per[h.kind].words, h.word)
            end
            for _, kind in ipairs(order) do
                local best, lv = F.bestLine(ctx, F.STONES[kind])
                if best then
                    local items, have = atLeast(ctx, F.STONES[kind], lv, best)
                    out[#out + 1] = {key = 'stone-' .. kind, kind = kind, item = best, items = items, have = have,
                        count = F.STONE_COUNT * per[kind].n, words = joinWords(per[kind].words)}
                end
            end
        end
        if m.kits then
            local eq = ctx:mine('equipped') or {}
            local bare = {}
            for _, slot in ipairs(F.KIT_SLOTS) do
                local e = eq[slot]
                local i = e and e.item and ctx:info(e.item)
                if i and i.class == K.CLASS.armor and F.enchantOf(e.link) == 0 then bare[#bare + 1] = F.KIT_WORD[slot] end
            end
            if #bare > 0 then
                local best, lv = F.bestLine(ctx, F.KITS)
                if best then
                    local items, have = atLeast(ctx, F.KITS, lv, best)
                    out[#out + 1] = {key = 'kit', item = best, items = items, have = have, count = #bare,
                        words = joinWords(bare)}
                end
            end
        end
        return out
    end)
end

-- The price to buy one: a vendor's or the house's (the craft plan's test when loaded), else nil.
function F.buyUnit(ctx, item)
    if NS.Prof and NS.Prof.buyPrice then
        local b = NS.Prof.buyPrice(ctx, item)
        return b and b[1] or nil
    end
    local s = F.seller(ctx, item)
    return (s and s.unit) or ctx:usual(item)
end

-- What n of an item cost a maker of ours: its parts at what they fetch or cost (PROF-15, PROF-19: unpriced 5g).
function F.makeCost(ctx, mk, n)
    local qty = math.max(1, tonumber(mk.r.qty) or 1)
    local crafts = math.ceil(n / qty)
    local mctx = F.ctxFor(ctx, mk.char)
    if NS.Prof and NS.Prof.cost then return (NS.Prof.cost(mctx, mk.r, crafts)) end
    local c = 0
    for _, g in ipairs(mk.r.reagents) do
        c = c + (F.buyUnit(mctx, tostring(g.item)) or 50000) * (tonumber(g.count) or 1) * crafts
    end
    return c
end

-- PROF-21: bought, or made by one of ours when that is cheaper; another character's make comes by mail, its stamp
-- counted (MAIL-04), and never for what a vendor sells (MAIL-06: each buys its own). {how = 'buy'} or
-- {how = 'make', maker, prof, spell, r}.
function F.chooseSource(ctx, item, n)
    local makers = F.makersOf(ctx, item)
    if #makers == 0 then return {how = 'buy'} end
    local vendor = ctx:vendorBuyPrice(item) ~= nil
    local best
    for _, mk in ipairs(makers) do
        if mk.char == ctx.char or not vendor then
            local cost = F.makeCost(ctx, mk, n)
            if cost then
                if mk.char ~= ctx.char then cost = cost + NS.Planner.STAMP end
                if not best or cost < best.cost or (cost == best.cost and mk.char == ctx.char) then best = {cost = cost, mk = mk} end
            end
        end
    end
    if not best then return {how = 'buy'} end
    local unit = F.buyUnit(ctx, item)
    if unit and unit * n <= best.cost then return {how = 'buy'} end
    return {how = 'make', maker = best.mk.char, prof = best.mk.prof, spell = best.mk.spell, r = best.mk.r}
end

-- The account's plan, once a plan: {choice = {[char|key] = choice}, makes = {[maker] = {[item] = {n, prof, spell,
-- r, who}}}}. A maker makes what each character short of one asks, less what it already holds past its own carry
-- (that is mailed first, PROF-23).
function F.bestPlan(ctx)
    return F.memoAll(ctx, 'bestPlan', function()
        local plan = {choice = {}, makes = {}}
        for _, c in ipairs(F.playing(ctx)) do
            NS.Planner.deepTick()
            local cctx = F.ctxFor(ctx, c)
            for _, s in ipairs(F.bestSpecs(cctx)) do
                local short = s.count - s.have
                local ch = short > 0 and F.chooseSource(cctx, s.item, short) or {how = 'buy'}
                plan.choice[c .. '|' .. s.key] = ch
                if ch.how == 'make' then
                    local mk = plan.makes[ch.maker] or {}
                    plan.makes[ch.maker] = mk
                    local e = mk[s.item]
                    if not e then
                        e = {item = s.item, n = 0, prof = ch.prof, spell = ch.spell, r = ch.r, who = {}}
                        mk[s.item] = e
                    end
                    e.n = e.n + short
                    if c ~= ch.maker then e.who[#e.who + 1] = c end
                end
            end
        end
        for _, m in ipairs(U.keys(plan.makes)) do
            local mctx = F.ctxFor(ctx, m)
            for _, item in ipairs(U.keys(plan.makes[m])) do
                local e = plan.makes[m][item]
                local own = 0
                for _, s in ipairs(F.bestSpecs(mctx)) do if s.item == item then own = own + s.count end end
                e.n = math.max(0, e.n - math.max(0, F.held(mctx, item) - own))
            end
        end
        return plan
    end)
end

-- The maker's side: the parts as wants (in a town the bags, BANK-11) and the craft row for the character played.
function F.makeFor(ctx, e)
    local town = ctx.current and ctx:inTown()
    local qty = math.max(1, tonumber(e.r.qty) or 1)
    local crafts = math.ceil(e.n / qty)
    local name = tostring(ctx:name(e.item))
    local who = {}
    for _, c in ipairs(e.who) do who[#who + 1] = NS.Planner.short(c) end
    local forWhom = #who > 0 and ('for ' .. joinWords(who)) or 'for you'
    local why = string.format('%d %s %s, made in your %s window: cheaper than buying them', crafts * qty, name,
        forWhom, tostring(e.prof))
    for _, g in ipairs(e.r.reagents) do
        ctx:want{item = tostring(g.item), count = crafts * (tonumber(g.count) or 1), where = town and 'bags' or 'any',
            tier = 'fight', label = 'part', craft = 'best:' .. e.item, why = 'For ' .. why}
    end
    if not ctx.current then return end
    local count = crafts
    if not town then                                      -- out in the world: only what the bags hold the parts for
        for _, g in ipairs(e.r.reagents) do
            count = math.min(count, math.floor(ctx:held(tostring(g.item), 'bags') / math.max(1, tonumber(g.count) or 1)))
        end
    end
    if count <= 0 then return end
    local P = NS.Prof
    local grey
    if P and P.bagsFull and P.bagsFull(ctx) and not (P.stacksOnto and P.stacksOnto(ctx, e.item)) then
        if not town then return end
        grey = 'Bags full: make room first'                -- BAG-30
    end
    local parts = {}
    for _, g in ipairs(e.r.reagents) do parts[#parts + 1] = {item = tostring(g.item), count = count * (tonumber(g.count) or 1)} end
    ctx:remind{kind = 'craft', id = 'best:' .. e.item, text = 'Make ' .. count .. ' ' .. name, item = e.item, count = count,
        spell = tonumber(e.spell) or e.spell, profession = e.prof, parts = parts, tools = e.r.tools, grey = grey,
        place = P and P.stationPlace and P.stationPlace(ctx, e.r.station) or nil, tier = 'fight', where = 'any', why = why}
end

NS.Rules.add{id = 'OTHER-08', title = 'Weapon stones and armor kits',
    -- The carry (to full, FIGHT-12, in the bags), and what this character makes for itself or another of ours. Made
    -- here: the craft row makes it (no buy); made by another: it comes by mail only (PROF-23); else bought from a
    -- vendor (below) or the house (AH-43).
    wants = function(ctx)
        local plan = F.bestPlan(ctx)
        for _, s in ipairs(F.bestSpecs(ctx)) do
            local ch = plan.choice[ctx.char .. '|' .. s.key] or {how = 'buy'}
            local made = ch.how == 'make'
            local by = made and (ch.maker == ctx.char and 'you make them' or (NS.Planner.short(ch.maker) .. ' makes them')) or nil
            local why
            if s.key == 'kit' then
                why = string.format('Armor kits for your %s: %d of %d. Each adds armor for good: the button beside '
                    .. 'To do puts it on%s', s.words, s.have, s.count, by and ('; ' .. by) or '')
            else
                why = string.format('%s for your %s: %d of %d. Each adds damage for 30 minutes; the button under the '
                    .. 'companion puts one on%s', F.STONE_WORDS[s.kind], s.words, s.have, s.count, by and ('; ' .. by) or '')
            end
            ctx:want{items = s.items, count = s.count, where = 'bags', tier = 'fight', label = s.key,
                acquire = not (made and ch.maker == ctx.char), onlyMail = (made and ch.maker ~= ctx.char) or nil, why = why}
        end
        local mine = plan.makes[ctx.char] or {}
        for _, item in ipairs(U.keys(mine)) do
            if mine[item].n > 0 then F.makeFor(ctx, mine[item]) end
        end
    end,
    -- a vendor that sells it, or a part of it (FIGHT-11's choice)
    source = function(ctx, w)
        if w.rule ~= 'OTHER-08' or (w.unmet or 0) <= 0 then return end
        F.offerVendor(ctx, w, w.items[1])
    end,
}

-- A recipe's missing materials, held anywhere or bought: {held = bool, cost, priced}.
local function materials(ctx, r)
    local cost, priced, held = 0, true, true
    for _, g in ipairs(r.reagents or {}) do
        local k = tostring(g.item)
        local miss = (tonumber(g.count) or 1) - ctx:held(k)
        if miss > 0 then
            held = false
            local unit = F.buyUnit(ctx, k)
            if unit then cost = cost + unit * miss else priced = false end
        end
    end
    return {held = held, cost = cost, priced = priced}
end
F.materials = materials
local function cheap(ctx, mat)
    if mat.held then return true end
    if not mat.priced then return false end
    local spare = NS.Money and NS.Money.spare and NS.Money.spare(ctx) or ctx:money()
    return mat.cost <= math.max(0, spare) * F.CHEAP
end

NS.Rules.add{id = 'OTHER-08-spike', title = 'A spike for your shield',
    -- A melee character's shield worn with nothing on it: the best spike one of our blacksmiths makes, or the best
    -- the house usually has cheaply (F.CHEAP): a greyed suggestion only (a permanent enchant: never put on here).
    wants = function(ctx)
        if not ctx.current or not ctx:inTown() or not F.melee(ctx) then return end
        local e = (ctx:mine('equipped') or {})[17]
        local i = e and e.item and ctx:info(e.item)
        if not (i and i.equip == 'INVTYPE_SHIELD') or F.enchantOf(e.link) ~= 0 then return end
        local best, by
        for _, s in ipairs(F.SPIKES) do
            local k = key(s[1])
            if ctx:info(k) then
                local mk = F.makersOf(ctx, k)[1]
                local usual = ctx:usual(k)
                if mk and cheap(F.ctxFor(ctx, mk.char), materials(F.ctxFor(ctx, mk.char), mk.r)) then
                    best, by = k, (mk.char == ctx.char and 'you make it' or (NS.Planner.short(mk.char) .. ' makes it'))
                elseif not mk and usual and cheap(ctx, {priced = true, cost = usual}) then
                    best, by = k, 'the house usually has it at ' .. U.money(usual)
                end
            end
        end
        if not best then return end
        local name = tostring(ctx:name(best))
        ctx:remind{kind = 'spike', id = 'spike:' .. best, text = 'Shield spike: ' .. name, grey = F.SUGGEST, tier = 'ahead',
            where = 'town', item = best,
            why = string.format('Your %s has nothing on it: %s adds damage to every block (%s). A permanent enchant: put '
                .. 'it on yourself, the addon never does.', tostring(ctx:name(e.item)), name, by)}
    end,
}

-- Enchants: the slot word of a recipe's name ("Enchant Bracer - Minor Deflect") and where it goes.
F.ENCHANT_SLOTS = {Bracer = {9}, Chest = {5}, Boots = {8}, Gloves = {10}, Cloak = {15}, Shield = {17},
    ['2H Weapon'] = {16}, Weapon = {16, 17}}
function F.enchantFits(word, slot, info)
    local ok = false
    for _, s in ipairs(F.ENCHANT_SLOTS[word] or {}) do if s == slot then ok = true end end
    if not ok then return false end
    if word == 'Shield' then return info.equip == 'INVTYPE_SHIELD' end
    if word == '2H Weapon' then return info.equip == 'INVTYPE_2HWEAPON' end
    if word == 'Weapon' then return info.class == K.CLASS.weapon end
    return info.class == K.CLASS.armor
end

-- The enchanter's learned enchants (no product item; its tools held): {{spell, r, word, effect}}.
function F.enchants(ctx)
    return F.memo(ctx, 'enchants', function()
        local book = (ctx:mine('recipes') or {}).Enchanting
        local out = {}
        if type(book) ~= 'table' then return out end
        for _, spell in ipairs(U.keys(book)) do
            local r = book[spell]
            if type(r) == 'table' and r.learned ~= false and r.item == nil and type(r.reagents) == 'table' then
                local word, effect = tostring(r.name or ''):match('^Enchant (.-) %- (.+)$')
                local tools = true
                for _, t in ipairs(r.tools or {}) do if ctx:held(tostring(t)) <= 0 then tools = false end end
                if word and F.ENCHANT_SLOTS[word] and tools then out[#out + 1] = {spell = spell, r = r, word = word, effect = effect} end
            end
        end
        return out
    end)
end

-- What the enchanter could enchant: its own worn gear with nothing on it, and the bind-on-equip pieces it holds
-- unbound that the plan puts on (GEAR-03) or mails to another of ours (MAIL-09), before they bind.
-- {{item, slot, info, forChar}}.
function F.enchantPieces(ctx)
    local out, seen = {}, {}
    for slot, e in U.spairs(ctx:mine('equipped') or {}) do
        local i = type(slot) == 'number' and slot >= 1 and e.item and ctx:info(e.item)
        -- never a profession tool or a fishing pole in the hands (GEAR-34, Q-ITEM-20)
        local tool = i and i.class == K.CLASS.weapon and (i.sub == K.SUB.fishingPole or ctx:isTool(e.item))
        if i and not tool and (i.class == K.CLASS.armor or i.class == K.CLASS.weapon) and F.enchantOf(e.link) == 0 then
            out[#out + 1] = {item = e.item, slot = slot, info = i}
        end
    end
    local G = NS.Gear
    if not (G and G.own and G.remote) then return out end
    local function heldBare(item)
        local i = ctx:info(item)
        if not i or i.bind ~= 2 then return false end                            -- bind on equip only
        for _, h in ipairs(ctx:stacks()) do
            if h.item == item and (h.place == 'bags' or h.place == 'bank') and not h.bound and F.enchantOf(h.link) == 0 then
                return true
            end
        end
        return false
    end
    local function add(item, slot, forChar)
        local k = tostring(item) .. '|' .. tostring(slot)
        if seen[k] or not heldBare(item) then return end
        seen[k] = true
        out[#out + 1] = {item = item, slot = slot, info = ctx:info(item), forChar = forChar}
    end
    local d = G.own(ctx.view, ctx.char, ctx.out.holdingsOf)
    for _, x in ipairs(d and d.wear or {}) do if x.place ~= 'worn' then add(x.item, x.slot) end end
    for _, c in ipairs(F.playing(ctx)) do
        if c ~= ctx.char then
            NS.Planner.deepTick()
            for _, x in ipairs(G.remote(ctx.view, c, ctx.out.holdingsOf)) do
                if x.from == ctx.char then add(x.item, x.slot, c) end
            end
        end
    end
    return out
end

NS.Rules.add{id = 'OTHER-08-enchant', title = 'An enchant for your gear',
    -- Planned only: a greyed suggestion "Enchant X: Y" for the enchanter played, in a town, when it knows an enchant
    -- for the piece and its materials are held or cheap (F.CHEAP). The best by the window's colour (the harder
    -- recipe), then the cheaper. Never put on by the addon, never traded.
    wants = function(ctx)
        if not ctx.current or not ctx:inTown() then return end
        local list = F.enchants(ctx)
        if #list == 0 then return end
        for _, p in ipairs(F.enchantPieces(ctx)) do
            local best, bestMat, bestRank
            for _, en in ipairs(list) do
                if F.enchantFits(en.word, p.slot, p.info) then
                    local mat = materials(ctx, en.r)
                    local rank = F.DIFF_RANK[en.r.diff or ''] or 0
                    if cheap(ctx, mat) and (not best or rank > bestRank or (rank == bestRank and mat.cost < bestMat.cost)) then
                        best, bestMat, bestRank = en, mat, rank
                    end
                end
            end
            if best then
                local piece = tostring(ctx:name(p.item))
                local parts = {}
                for _, g in ipairs(best.r.reagents) do
                    parts[#parts + 1] = (tonumber(g.count) or 1) .. ' ' .. tostring(ctx:name(tostring(g.item)))
                end
                local whose = p.forChar and string.format('for %s, before you mail it and it binds', NS.Planner.short(p.forChar))
                    or 'yours'
                ctx:remind{kind = 'enchant', id = 'enchant:' .. tostring(p.item) .. ':' .. p.slot,
                    text = 'Enchant ' .. piece .. ': ' .. tostring(best.effect), grey = F.SUGGEST, tier = 'ahead',
                    where = 'town', item = p.item, spell = tonumber(best.spell) or best.spell,
                    why = string.format('%s (%s) has no enchant: %s from your Enchanting window. Materials: %s (%s). '
                        .. 'Put it on yourself: the addon never enchants or trades.', piece, whose, tostring(best.r.name),
                        table.concat(parts, ', '), bestMat.held and 'held' or ('about ' .. U.money(bestMat.cost) .. ' to buy'))}
            end
        end
    end,
}
