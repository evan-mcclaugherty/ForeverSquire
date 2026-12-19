-- ForeverSquire service: Experience food (squire/spec/items.md, squire/spec/professions.md "Cooking"; ArthasForever2's
-- Rules/Fight.lua xpSpec, F.buffSpec, F.cookFrom, F.isCook, F.takesSpices, Rules/Field.lua F.foodState, F.cookable and the
-- FIELD-11..13 rules, Game/Field.lua's Well Fed read, Data/XpFood.lua; FIGHT-05a..g, FIELD-11, 11a, 12, 13, PROF-33a).
-- Below level 60 the buff food is experience food: what the game marks Nutritious (Well Fed, 5% more experience from
-- kills for 15 minutes), every class alike, the mage too (FIGHT-05g). One kind, one stack in the bags, the best for his
-- spec's stats, bought again at half; a second stack waits in the bank (FIGHT-39). The cook keeps what he cooks his own
-- from (FIGHT-05c, 05e) and never Mild Spices (05d). Out in the field, after the first fight, Well Fed gone: "Eat X" on
-- the Quick button, else "Make N X" from what the bags hold (a campfire placed first), else a greyed "next town" line.
local _, FS = ...
local X = FS.module('Experience food', {
    job = 'Below level 60: one stack of the best experience food for your spec, and a reminder to eat it out in the field.',
    saved = {version = 1, limit = 20000},
})
X.MAX_LEVEL = 60                      -- FIGHT-05a: no experience at the cap
X.NUTRITIOUS = {['Nutritious Food'] = true, ['Nutritious Drink'] = true}   -- FIGHT-05a, Q-UNSURE-18
X.HALF = 0.5                          -- FIGHT-12a: bought again at half a stack
X.CONFIRM = 1.5                       -- FIELD-11a: Well Fed gone must still be gone 1.5 s later (ours)
X.SPICE = '2678'                      -- FIGHT-05d: Mild Spices
X.CAMPFIRES = {['279981'] = true, ['279961'] = true, ['279974'] = true}    -- Camping's campfire kits (Q-ITEM-13)
X.FIRE_KEEP = 300                     -- PROF-33a: seconds a campfire he placed is trusted to burn (ours)
X.MINUTES = 0.75                      -- what one food saves: 15 minutes of Well Fed at 5% more experience (ours)
-- FIELD-11: the eating aura is named for the food's use; while it is on, nothing is asked (Game/Field.lua Fd.EATING).
X.EATING = {Food = true, Drink = true, Refreshment = true, ['Nutritious Food'] = true, ['Nutritious Drink'] = true}
-- FIGHT-05b (ours, adjustable): the order of Well Fed stats each kind of spec eats for. A food of no listed stat, or a stat
-- not in the order, comes after them all.
X.ORDER = {
    str = {'str', 'ap', 'agi', 'sta'},          -- Arms, Fury, Retribution, Enhancement
    agi = {'agi', 'ap', 'str', 'sta'},          -- rogues, hunters, Feral
    tank = {'sta', 'str', 'agi', 'ap'},         -- Protection
    int = {'spd', 'int', 'spi', 'sta'},         -- mages, warlocks, Shadow, Elemental, Balance
    heal = {'heal', 'int', 'spi', 'sta'},       -- Holy, Discipline, Restoration
}
-- The spec's tree (Gear's spec, OneForAll's names: ArthasForever2's G.SPECS) to its section.
X.PROFILE = {Arms = 'str', Fury = 'str', Retribution = 'str', Enhancement = 'str',
    Assassination = 'agi', Combat = 'agi', Subtlety = 'agi', ['Beast Mastery'] = 'agi', Marksmanship = 'agi',
    Survival = 'agi', ['Feral Combat'] = 'agi', Protection = 'tank', ['Feral (Bear)'] = 'tank',
    Arcane = 'int', Fire = 'int', Frost = 'int', Affliction = 'int', Demonology = 'int', Destruction = 'int',
    Shadow = 'int', Elemental = 'int', Balance = 'int', Holy = 'heal', Discipline = 'heal', Restoration = 'heal'}
-- FIGHT-05b: Forever's experience food by the stat its Well Fed gives, {stat, amount} (ArthasForever2's Data/XpFood.lua:
-- Wowhead's list as he pasted it on 11-17, the ids his client's). Stats: ap Attack Power, spd Spell Damage, heal Healing
-- Power, sta, str, agi, int, spi. What counts as experience food is the game's own "Nutritious" label; this only ranks.
X.FOOD = {
    [6290] = {'ap', 2}, [787] = {'ap', 6}, [4592] = {'ap', 10}, [8364] = {'ap', 20}, [13927] = {'ap', 30},
    [13934] = {'ap', 40}, [13932] = {'ap', 40},
    [5095] = {'spd', 1}, [21072] = {'spd', 4}, [21217] = {'spd', 7}, [274971] = {'spd', 14}, [13931] = {'spd', 22},
    [13935] = {'spd', 28}, [249869] = {'spd', 33},
    [249865] = {'heal', 2}, [249866] = {'heal', 7}, [249867] = {'heal', 11}, [249868] = {'heal', 22}, [13933] = {'heal', 28},
    [249870] = {'heal', 44},
    [6888] = {'sta', 1}, [5472] = {'sta', 1}, [3663] = {'sta', 1}, [263509] = {'sta', 1}, [250080] = {'sta', 3},
    [12213] = {'sta', 3}, [5479] = {'sta', 3}, [3665] = {'sta', 5}, [3666] = {'sta', 5}, [12214] = {'sta', 5},
    [3729] = {'sta', 5}, [6038] = {'sta', 10}, [250078] = {'sta', 10}, [12215] = {'sta', 10}, [12218] = {'sta', 15},
    [17222] = {'sta', 15}, [250068] = {'sta', 20},
    [2888] = {'str', 1}, [2681] = {'str', 1}, [6890] = {'str', 1}, [3726] = {'str', 3}, [3220] = {'str', 3},
    [2687] = {'str', 3}, [724] = {'str', 3}, [5480] = {'str', 5}, [2685] = {'str', 5}, [250074] = {'str', 10},
    [274976] = {'str', 10}, [250065] = {'str', 15}, [250070] = {'str', 20}, [20452] = {'str', 20}, [250071] = {'str', 20},
    [2680] = {'agi', 1}, [2684] = {'agi', 3}, [3662] = {'agi', 3}, [3664] = {'agi', 5}, [3727] = {'agi', 5},
    [12209] = {'agi', 5}, [1017] = {'agi', 5}, [20074] = {'agi', 10}, [13851] = {'agi', 10}, [12212] = {'agi', 15},
    [18045] = {'agi', 15}, [250069] = {'agi', 20}, [250072] = {'agi', 20},
    [2682] = {'int', 1}, [12224] = {'int', 1}, [263512] = {'int', 1}, [5477] = {'int', 1}, [250079] = {'int', 1},
    [2683] = {'int', 3}, [1082] = {'int', 3}, [250077] = {'int', 3}, [12210] = {'int', 5}, [4457] = {'int', 10},
    [250073] = {'int', 10}, [12216] = {'int', 10}, [250076] = {'int', 15}, [18254] = {'int', 15}, [250067] = {'int', 20},
    [250075] = {'int', 20}, [250066] = {'int', 20},
    [249871] = {'spi', 1}, [249872] = {'spi', 3}, [249873] = {'spi', 5}, [249874] = {'spi', 10}, [249875] = {'spi', 15},
    [249876] = {'spi', 20},
}

local function me() return FS.game.me() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function info(id) return FS.ask('Item data', 'item', FS.game.itemId(id)) end
local function nameOf(id) return tostring(FS.ask('Item data', 'name', FS.game.itemId(id)) or id) end
local function lean(id) return FS.ask('Item data', 'lean', FS.game.itemId(id)) end         -- OTHER-11y: no load
local function levelOf(id) local it = lean(id); return it and it.reqLevel or 1 end
local function held(id, key, where) return FS.ask('Characters', 'count', tostring(id), where, key) or 0 end

-- FIGHT-05a: food or drink the game marks Nutritious (its use spell, Q-UNSURE-18).
function X.nutritious(id) return X.NUTRITIOUS[FS.game.itemSpell(FS.game.itemId(id)) or ''] == true end
function X.leveling(key) return (charOf(key).level or 1) < X.MAX_LEVEL end

-- FIGHT-05b: {[stat] = rank} for a character's spec (picked, or OneForAll's read: Gear's spec), nil without one.
function X.order(key)
    local s = FS.ask('Gear', 'spec', key)
    local order = s and s.name and X.ORDER[X.PROFILE[s.name] or '']
    if not order then return nil end
    local rank = {}
    for i, stat in ipairs(order) do rank[stat] = i end
    return rank
end
-- How good an experience food is for him: the lower rank first, then more of the stat, then a higher level.
function X.rank(id, order)
    local e = X.FOOD[tonumber(FS.game.itemId(id)) or 0]
    local r = (e and order and order[e[1]]) or 99
    return r, (e and r < 99) and e[2] or 0, levelOf(id)
end
function X.better(a, b)                         -- each {r, amount, lv, cost, id}
    if a.r ~= b.r then return a.r < b.r end
    if a.amount ~= b.amount then return a.amount > b.amount end
    if a.lv ~= b.lv then return a.lv > b.lv end
    if a.cost ~= b.cost then return a.cost < b.cost end
    return a.id < b.id
end

-- What a character holds (bags and bank), by item id: {[id] = count}, read once.
local function heldIds(key, places)
    local out = {}
    for _, where in ipairs(places or {'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where, key) or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                local id = FS.game.itemId(e.item)
                if id then out[id] = (out[id] or 0) + (e.count or 1) end
            end
        end
    end
    return out
end

-- FIGHT-05a, 05b, 05f (ArthasForever2's xpSpec): {item (the one kind), count (a stack), buy (the best for his spec, when
-- that is the kind), have, stack} or nothing (at the cap, or nothing he can get). The kind: the one held most while over
-- half a stack, else the best for his spec he can get (held, sold by a vendor, or priced at the house), which the top-up
-- at half buys.
-- 11-29 (his stutter: worked out on every ask, each asking the prices of all 200 things he holds): kept until his bags,
-- bank, level, spec or the prices change
local memo = {}
-- OTHER-11am (12-14, his vendor visit: each sale's bag read worked the food out again, every food's vendor and house
-- price, ~30 ms in his game): of the bags and the bank the food reads only the foods held, so a read that moved no food
-- (and no count of one) changes nothing; the foods held are looked over once a read
local foodSeen = {}
function X.foodHeld(key, c)
    local seq = tostring(c.bagsSeq or c.bagsAt) .. '/' .. tostring(c.bankSeq or c.bankAt)
    local m = foodSeen[key]
    if m and m.seq == seq then return m.sig end
    local have = heldIds(key)
    local ids = {}
    for id in pairs(have) do if X.FOOD[id] or X.nutritious(id) then ids[#ids + 1] = id end end
    table.sort(ids)
    local parts = {}
    for _, id in ipairs(ids) do parts[#parts + 1] = id .. 'x' .. have[id] end
    local sig = table.concat(parts, ',')
    foodSeen[key] = {seq = seq, sig = sig}
    return sig
end
local function specSig(key)
    local c = charOf(key)
    local s = FS.ask('Gear', 'spec', key)
    return table.concat({X.foodHeld(key, c), tostring(c.level), tostring(s and s.name),
                         tostring(FS.ask('Prices', 'stamp')), tostring(FS.ask('Cooking', 'cook'))}, '|')
end
function X.spec(key)
    key = key or me()
    if not key then return nil end
    local sig = specSig(key)
    local m = memo[key]
    if m and m.sig == sig then return m.out or nil end
    local out = X.specOf(key)
    memo[key] = {sig = sig, out = out or false}
    return out
end
function X.specOf(key)
    local c = charOf(key)
    if not c.class or not X.leveling(key) then return nil end
    local level = c.level or 1
    local order = X.order(key)
    local have = heldIds(key)
    local seen = {}
    for id in pairs(have) do if X.FOOD[id] or X.nutritious(id) then seen[id] = true end end   -- 11-29: foods only
    for id in pairs(X.FOOD) do seen[id] = true end
    local best, heldList = nil, {}
    local ids = {}
    for id in pairs(seen) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        -- what he can get first (held, a vendor's, the house's price): no item is asked of the client for nothing
        local n = have[id] or 0
        local vp = FS.ask('World', 'vendorPrice', tostring(id))
        local usual = FS.ask('House prices', 'usual', tostring(id))
        if (n > 0 or vp or usual) and lean(id) and levelOf(id) <= level and X.nutritious(id) then
            local r, amount, lv = X.rank(id, order)
            local e = {id = id, r = r, amount = amount, lv = lv, n = n}
            if n > 0 then heldList[#heldList + 1] = e end
            e.cost = (vp and vp.unit) or usual or 0
            if not best or X.better(e, best) then best = e end
        end
    end
    if not best then return nil end
    local it = info(best.id)
    local stack = it and tonumber(it.stack)
    if not stack or stack < 1 then return nil end                             -- Q-ITEM-25: decided on nothing
    local one, most = best.id, nil
    for _, e in ipairs(heldList) do if not most or e.n > most.n then most = e end end
    if most and most.id ~= best.id and most.n > math.floor(stack * X.HALF) then one = most.id end
    return {item = one, count = stack, buy = one == best.id and best.id or nil, have = held(one, key), stack = stack}
end

-- FIGHT-05e (11-23: "no, no other cook is designated for this ..."): with a cook chosen (PROF-10, Cooking's) only the cook
-- cooks experience food; no cook chosen, each cooks its own.
function X.isCook(key)
    local cook = FS.ask('Cooking', 'cook')
    return cook == nil or cook == key
end
-- FIGHT-05d (11-25: "just drop the mild spices from needing them at all in our  bags and topped off").
function X.takesSpices(r)
    for _, g in ipairs(r.reagents or {}) do if tostring(g.item) == X.SPICE then return true end end
    return false
end
-- What a quest in his log asks for (Quests' claims): never cooked away (FIGHT-05c, FIELD-13).
local function questItems(key)
    local out = {}
    for _, c in ipairs(FS.ask('Quests', 'claims', key) or {}) do out[tostring(FS.game.itemId(c.item) or c.item)] = true end
    return out
end
-- His learned Cooking recipes that make experience food he can eat: {spell, r}.
local function xpRecipes(key)
    local book = FS.ask('Professions', 'book', 'Cooking', key)
    local out = {}
    if type(book) ~= 'table' then return out end
    local level = charOf(key).level or 1
    for spell, r in pairs(book) do
        if type(spell) == 'number' and type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table'
                and #r.reagents > 0 and levelOf(r.item) <= level and X.nutritious(r.item) then
            out[#out + 1] = {spell = spell, r = r}
        end
    end
    table.sort(out, function(a, b) return a.spell < b.spell end)
    return out
end
-- How many crafts the ingredients allow (never a quest's objectives), from `where` (nil: bags and bank).
local function crafts(r, key, where, quest)
    local n
    for _, g in ipairs(r.reagents) do
        local k = tostring(g.item)
        local have = quest[k] and 0 or held(k, key, where)
        local can = math.floor(have / math.max(1, tonumber(g.count) or 1))
        if not n or can < n then n = can end
    end
    return n or 0
end

-- FIGHT-05c (11-17, Lakeshire: "as soon as i got into town you vendored the 1 think that would get me the exp buff?"):
-- what a leveling character cooks its own experience food from stays in its bags, never sold: the ingredients of a
-- learned Nutritious recipe it can eat when it holds all of them (never a quest's objectives), up to a stack of what they
-- make; never one that takes Mild Spices (05d); the cook's alone when a cook is chosen (05e). {[item] = {count, makes, n}}.
function X.cookFrom(key)
    key = key or me()
    local out = {}
    if not (key and X.leveling(key) and X.isCook(key)) then return out end
    local quest = questItems(key)
    for _, e in ipairs(xpRecipes(key)) do
        if not X.takesSpices(e.r) then
            local it = info(e.r.item)
            local n = math.min(crafts(e.r, key, nil, quest), (it and it.stack) or 20)
            if n > 0 then
                for _, g in ipairs(e.r.reagents) do
                    local k = tostring(g.item)
                    local c = n * (tonumber(g.count) or 1)
                    if not out[k] or c > out[k].count then out[k] = {count = c, makes = e.r.item, n = n} end
                end
            end
        end
    end
    return out
end

-- FIELD-13 (ArthasForever2's F.cookable): a learned recipe that makes experience food from what the bags hold (never a
-- quest's objectives), with a fire to hand: a campfire kit in the bags, or a recipe that needs none; the cook's alone
-- (05e). The best for the spec, then the most it makes: {spell, r, n, kit = {bag, slot}} or nothing.
function X.cookable(key)
    key = key or me()
    if not (key and X.isCook(key)) then return nil end
    local kit
    for bag, c in pairs(FS.ask('Characters', 'bags', key) or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if X.CAMPFIRES[tostring(FS.game.itemId(e.item))] then kit = {bag = bag, slot = slot, item = e.item} end
        end
    end
    local order, quest, best = X.order(key), questItems(key), nil
    for _, e in ipairs(xpRecipes(key)) do
        if kit or not e.r.station then
            local n = crafts(e.r, key, 'bags', quest)
            if n > 0 then
                local rk, amount, lv = X.rank(e.r.item, order)
                local c = {spell = e.spell, r = e.r, n = n, rk = rk, amount = amount, lv = lv, kit = e.r.station and kit or nil}
                if not best or rk < best.rk or (rk == best.rk and (amount > best.amount
                        or (amount == best.amount and (lv > best.lv or (lv == best.lv and n > best.n))))) then
                    best = c
                end
            end
        end
    end
    return best
end

-------------------------------------------------------------------------------------------------- stock and claims
-- FIGHT-05a, 05f, 12a, 39, 40: the one kind, a stack in the bags (bought again at half) and one in the bank; from the
-- bank, a vendor that sells it, or another of ours who has outgrown it (trickle-down, its stamp checked, FIGHT-41).
X:answer('stock', function(key)
    local s = X.spec(key)
    if not s then return {} end
    local get = {'bank', 'mail'}
    if s.buy and FS.ask('World', 'vendorPrice', tostring(s.buy)) then get[#get + 1] = 'vendor' end
    return {{item = s.item, kind = 'xp', bags = s.count, bank = s.count, refill = math.floor(s.count * X.HALF), get = get,
             trickle = true, urgency = 'soon',
             why = string.format('Experience food: %d of %d %s in the bags and %d in the bank; Well Fed adds 5%% to the '
                 .. 'experience from kills (FIGHT-05a, 05f, 39)', s.have, s.count, nameOf(s.item), s.count)}}
end)
-- FIGHT-05e: "the others' experience food is the cook's or the house's": the best for his spec, when no vendor sells it,
-- is bought at the house at half (FIGHT-12a), on its own live check (Buying). Each saves its 15 minutes' 5%.
X:answer('houseBuys', function(key)
    key = key or me()
    if key ~= me() then return {} end
    local s = X.spec(key)
    if not (s and s.buy) or FS.ask('World', 'vendorPrice', tostring(s.buy)) then return {} end
    if s.have > math.floor(s.count * X.HALF) then return {} end
    local n = s.count - s.have
    return {{item = tostring(s.buy), count = n, minutes = n * X.MINUTES, urgency = 'soon',
             why = string.format('Experience food: %d of %d %s (FIGHT-05a, 05b)', s.have, s.count, nameOf(s.buy))}}
end)
-- FIGHT-05f: the one kind stays in the bags (another kind leaves them: it trickles down or is sold); FIGHT-05c: what the
-- cook cooks it from.
X:answer('claims', function(key)
    key = key or me()
    local out = {}
    local s = X.spec(key)
    if s then
        out[#out + 1] = {item = s.item, count = s.count, where = 'bags', never = {'sell', 'mail'},
                         why = string.format('Experience food: one stack, one kind (FIGHT-05f): %s', nameOf(s.item))}
    end
    local from = X.cookFrom(key)
    local items = {}
    for k in pairs(from) do items[#items + 1] = k end
    table.sort(items)
    for _, k in ipairs(items) do
        local e = from[k]
        out[#out + 1] = {item = k, count = e.count, where = 'bags', never = {'sell'},
                         why = string.format('For %d %s: experience food you cook (FIGHT-05c)', e.n, nameOf(e.makes))}
    end
    return out
end)

------------------------------------------------------------------------------------------------------- the field
-- FIELD-05, 06 (Rogue's reminder, armed for every class): from the first fight out of a town, or entering a dungeon; any
-- town resets it. Kept over a /reload; a fresh login starts clean (Q-EVT-04).
local function armed() local s = X:charSaved(); return s and s.armed == true end
local function arm(on) local s = X:charSaved(); if s then s.armed = on or nil end end
-- FIELD-11, 11a: Well Fed, eating and dying, read from the buffs (Q-SPELL-17) out of a fight only; Well Fed gone counts
-- only when it is still gone 1.5 s later. nil: not read yet (nothing is said).
local fed, eating, dead, lostAt
local fireAt                          -- PROF-33a: when his press placed a campfire to cook on
local cookReq                         -- FIELD-13: the craft asked of the executor while the fire burns
-- The executor reads `crafts` again when told ('Experience food.crafts').
local function setCook(req)
    local was = cookReq and (cookReq.item .. 'x' .. cookReq.count) or ''
    cookReq = req
    if was ~= (req and (req.item .. 'x' .. req.count) or '') then X:announce('crafts') end
end

function X.readFed()
    if FS.game.inCombat() then return end
    local names = FS.game.buffNames()
    if not names then return end
    local f, e = false, false
    for _, n in ipairs(names) do
        if X.EATING[n] then e = true elseif tostring(n):find('Well Fed', 1, true) then f = true end
    end
    local d = FS.game.dead()
    if fed == true and f == false and not d then
        local t = FS.game.now()
        if not lostAt then lostAt = t; X:after(X.CONFIRM, X.readFed, 'well fed'); return end
        if t - lostAt < X.CONFIRM - 1e-6 then return end
    end
    lostAt = nil
    if fed == f and eating == e and dead == d then return end
    fed, eating, dead = f, e, d
    X.field()
end

-- FIELD-11: the best Nutritious food in the bags he can eat: the best for his spec, then the smaller stack.
function X.bestInBags(key)
    key = key or me()
    local level, order, best = charOf(key).level or 1, X.order(key), nil
    for bag, c in pairs(FS.ask('Characters', 'bags', key) or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            local id = FS.game.itemId(e.item)
            if id and levelOf(id) <= level and X.nutritious(id) then
                local r, amount, lv = X.rank(id, order)
                local x = {id = id, r = r, amount = amount, lv = lv, cost = e.count or 1, bag = bag, slot = slot, item = e.item}
                if not best or X.better(x, best) then best = x end
            end
        end
    end
    return best
end

-- FIELD-11, 12, 13: out in the field, below 60, after the first fight, Well Fed gone (not eating, not dead).
function X.field()
    local key = me()
    local function clear() X:drop('eat'); X:drop('none'); X:drop('cook'); setCook(nil) end
    if not (key and X.leveling(key)) or FS.ask('Travel', 'inTown') ~= false or not armed() or fed ~= false or eating or dead then
        clear()
        return
    end
    local b = X.bestInBags(key)
    if b then
        X:drop('none'); X:drop('cook'); setCook(nil)
        X:need('eat', {words = 'Eat ' .. nameOf(b.id), quick = true, urgency = 'now',
                       act = {type = 'item', item = 'item:' .. tostring(b.id)},             -- Q-SEC-12: his click; OTHER-19
                       why = 'Your Well Fed has worn off. Nutritious food gives it back for 15 minutes, and with it 5% '
                           .. 'more experience from every kill while you level. Sit and eat for 10 seconds (FIELD-11).'})
        return
    end
    X:drop('eat')
    local c = X.cookable(key)
    if not c then
        X:drop('cook'); setCook(nil)
        X:need('none', {words = 'No experience food in your bags', urgency = 'way', near = true,
                        wait = 'Next town: experience food comes on your next visit to a town',
                        why = 'Your Well Fed has worn off and no Nutritious food is in your bags. Your next town visit brings '
                            .. 'a stack (it adds 5% to the experience from kills, FIELD-12).'})
        return
    end
    X:drop('none')
    local it = info(c.r.item)
    local n = math.min(c.n, (it and it.stack) or 20)
    local name = nameOf(c.r.item)
    local why = 'Your Well Fed has worn off and no experience food is in your bags, but what you carry makes ' .. name
        .. ': cook it here and eat it for 5% more experience from kills (FIELD-13).'
    local burning = fireAt and FS.game.now() - fireAt < X.FIRE_KEEP
    if c.kit and not burning then
        -- PROF-33a: the press places a campfire from the bags first (his click: Q-SEC-12), then the executor cooks
        setCook(nil)
        X:need('cook', {words = 'Make ' .. n .. ' ' .. name, urgency = 'now',
                        act = {type = 'item', item = 'item:' .. tostring(FS.game.itemId(c.kit.item))},   -- OTHER-19
                        why = why .. '\nThe press places a campfire from your bags first (PROF-33a).'})
        return
    end
    X:drop('cook')
    setCook({key = 'xp-cook', item = tostring(c.r.item), spell = c.spell, prof = 'Cooking', count = n, urgency = 'now',
             anywhere = true, why = why})
    -- the executor's row says the fire is not near: it went out (or never caught), so the press places one again
    local row = FS.ask('Professions', 'row', {owner = 'Experience food', key = 'Experience food:xp-cook', item = cookReq.item,
                                              spell = cookReq.spell, prof = 'Cooking', count = n})
    if c.kit and row and type(row.wait) == 'string' and row.wait:find('^Make it at the') then
        fireAt = nil
        X.field()
    end
end
------------------------------------------------------------------------------------------------- the sleeping bag
-- FIELD-14 (11-17: "i also want to add the sleeping bag buff if the character has it in their bags"; 12-12: "why aren't
-- you reminding those characters with sleeping bags with the icon next to the companion?": ArthasForever2's rule was
-- never brought over): below 60, a sleeping bag in the bags (its name says Sleeping Bag; Cozy Sleeping Bag: "Resting
-- inside for at least one minute will provide a bonus to experience earned, stacking up to 3 times") off its cooldown is a
-- button of the missing-buffs bar under the companion (UI-43), in a town or out; his click unfurls it (Q-SEC-12), he
-- places it. FIELD-14a: only while its buff, Well-Rested, is off, under its 3 stacks, or under 10 minutes from its end.
-- Looked at out of a fight: when the bags change, the buffs change, a cooldown starts, and when the wait it named is over.
X.RESTED = 'Well-Rested'
X.RESTED_STACKS = 3
X.RESTED_LOW = 600
local bagId                           -- FIELD-14: the sleeping bag in the bags, read when the bags change
local sleepAt                         -- when the next look is due (one timer at a time)
local function sleepLater(secs)
    local now = FS.game.now()
    if sleepAt and sleepAt > now and sleepAt <= now + secs then return end
    sleepAt = now + secs
    X:after(secs, function() sleepAt = nil; X.sleep() end, 'sleeping bag')
end
function X.readBag()
    local key = me()
    bagId = nil
    for _, c in pairs(key and FS.ask('Characters', 'bags', key) or {}) do
        for _, e in pairs(type(c) == 'table' and c.items or {}) do
            local id = FS.game.itemId(e.item)
            local n = id and FS.ask('Item data', 'name', id)
            if type(n) == 'string' and n:find('Sleeping Bag', 1, true) then bagId = id; break end
        end
        if bagId then break end
    end
    X.sleep()
end
function X.sleep()
    local key = me()
    if not (bagId and key and X.leveling(key)) then X:drop('sleep'); return end
    if FS.game.inCombat() then return end                                  -- looked at again once the fight is over
    local start, dur = FS.game.itemCooldown(bagId)
    local wait = (start and dur and start > 0 and dur > 0) and (start + dur - FS.game.now()) or 0
    if wait > 0 then X:drop('sleep'); sleepLater(wait + 1); return end
    local count, left = FS.game.buff(X.RESTED)
    count = count or 0
    local low = left ~= nil and left < X.RESTED_LOW
    if count >= X.RESTED_STACKS and not low then
        X:drop('sleep')
        if left then sleepLater(left - X.RESTED_LOW + 1) end
        return
    end
    local state = count == 0 and 'Well-Rested is off.'
        or string.format('Well-Rested is at %d of %d%s.', count, X.RESTED_STACKS,
                         low and string.format(', %d min left', math.max(1, math.ceil(left / 60))) or '')
    X:need('sleep', {words = 'Sleep in your ' .. nameOf(bagId), buff = 'Sleeping bag', urgency = 'now',
                     act = {type = 'item', item = 'item:' .. tostring(bagId)},              -- Q-SEC-12: his click
                     why = state .. ' Unfurl it, place it and rest inside for a minute: a bonus to the experience you earn, '
                         .. 'stacking up to 3 times (FIELD-14).'})
end

-- FIELD-13: the craft the executor makes (Services/Professions.lua), anywhere, while it is the field's row.
X:answer('crafts', function(key)
    if key and key ~= me() then return {} end
    return cookReq and {cookReq} or {}
end)

X:listen('Director.pressed', function(owner, key)
    if owner ~= 'Experience food' then return end
    if key == 'cook' then fireAt = FS.game.now(); X:after(0.5, X.field, 'cook') end          -- PROF-33a: the fire is placed
end)
X:listen('PLAYER_REGEN_DISABLED', function()
    if FS.ask('Travel', 'inTown') == false or FS.game.inInstance() then arm(true) end
end)
X:listen('PLAYER_REGEN_ENABLED', function() X.readFed(); X.field(); X.sleep() end)   -- FIELD-11a, 14: after a fight
local fieldAt = -1e9
X:listen('Travel.changed', function(inTown)
    if FS.game.inInstance() then arm(true) elseif inTown then arm(false); fireAt = nil end    -- FIELD-06
    -- OTHER-11e (11-30: 7 ms on every step out there): the field's look once every X.FIELD_EVERY seconds while he walks
    local t = FS.game.now()
    if inTown or t - fieldAt >= X.FIELD_EVERY then fieldAt = t; FS.queue(X, 'field', X.field, true) end   -- OTHER-11v
end)
X.FIELD_EVERY = 30
X:listen('PLAYER_ENTERING_WORLD', function(isLogin)
    if isLogin == true then arm(false) end
    X.readFed()
end)
X:listen('UNIT_AURA', function(unit) if unit == 'player' then X.readFed(); if bagId then X.sleep() end end end)
X:listen('BAG_UPDATE_COOLDOWN', function() if bagId then X.sleep() end end)       -- FIELD-14: unfurled, its wait starts
for _, e in ipairs({'Characters.bags', 'Core.ready'}) do X:listen(e, X.readBag) end
X:listen('Characters.levelUp', function() X.sleep() end)
for _, e in ipairs({'PLAYER_DEAD', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do X:listen(e, X.readFed) end
for _, e in ipairs({'Characters.bags', 'Characters.levelUp', 'Professions.window', 'Professions.read', 'Core.ready'}) do
    X:listen(e, function() X.field() end)
end

X:answer('spec', function(key) return X.spec(key) end)
X:answer('cookFrom', function(key) return X.cookFrom(key) end)
X:answer('nutritious', function(id) return X.nutritious(id) end)
X:answer('debug', function()
    local s = X.spec()
    return {fed = fed, eating = eating, dead = dead, armed = armed(), kind = s and s.item, have = s and s.have,
            buy = s and s.buy, cook = cookReq and cookReq.item, fireAt = fireAt, sleepingBag = bagId}
end)
