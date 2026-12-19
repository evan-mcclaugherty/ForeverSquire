-- ForeverSquire service: Supplies (squire/spec/items.md; ArthasForever2's Rules/Fight.lua, FIGHT-01..14, 39..42).
-- Food, drink, healing potions, bandages and buff food kept topped up, as stock and claims: Vendor buys, Bank takes and
-- puts, the alchemist and First Aid make (later steps). Bandages are never bought at the house (FIGHT-03b); healing potions
-- are, at the house only, the best he can use up to 5 (FIGHT-04d).
-- Below level 60 the buff food is experience food, the Experience food module's (FIGHT-05a). What one character has
-- outgrown trickles down by mail when the stamp is worth it (FIGHT-40, 41); a supply to use within 5 levels waits in the
-- bank (FIGHT-42); drink on a class without mana is sold (FIGHT-10).
local _, FS = ...
local S = FS.module('Supplies', {
    job = 'Food, drink, healing potions, bandages and buff food, kept topped up.',
    saved = {version = 1, limit = 20000},
})
S.NO_HEAL = {WARRIOR = true, ROGUE = true, HUNTER = true, WARLOCK = true}                      -- FIGHT-01, 03
S.MANA = {PRIEST = true, WARLOCK = true, DRUID = true, PALADIN = true, SHAMAN = true, HUNTER = true}   -- FIGHT-02 (a mage conjures)
-- Vendor drinks and the mage's conjured water, told apart from food by id (Q-ITEM-24).
S.DRINKS = {[159] = true, [1179] = true, [1205] = true, [1708] = true, [1645] = true, [8766] = true,
    [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true, [8079] = true,
    [4791] = true, [10841] = true, [19300] = true}
S.CONJURED = {[5349] = true, [1113] = true, [1114] = true, [1487] = true, [8075] = true, [8076] = true, [22895] = true,
    [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true, [8079] = true}
S.CONJURED_IDS = {}                                                                             -- FIGHT-07o, in order
for id in pairs(S.CONJURED) do S.CONJURED_IDS[#S.CONJURED_IDS + 1] = id end
table.sort(S.CONJURED_IDS)
S.BUFF_FOOD = {}
for _, id in ipairs({2680, 2888, 5472, 5474, 724, 2683, 2687, 3220, 5476, 5477, 1082, 1017, 3662, 3663, 3664,
    3665, 3666, 3726, 3727, 3728, 3729, 4457, 5478, 5479, 5480, 5525, 5527, 6038, 6888, 12209, 12210, 12212,
    12213, 12214, 12215, 12216, 12218, 13851, 13927, 13928, 13929, 13930, 13931, 13932, 13934, 13935, 16766,
    17222, 18045, 18254, 20452, 21023, 21072, 21217}) do S.BUFF_FOOD[id] = true end
-- FIGHT-05a, Q-UNSURE-18: Forever's experience food names its use "Nutritious Food" or "Nutritious Drink".
S.NUTRITIOUS = {['Nutritious Food'] = true, ['Nutritious Drink'] = true}
S.MAX_LEVEL = 60                                                                               -- FIGHT-05a
S.POTIONS = {{118, 1}, {858, 3}, {929, 12}, {1710, 21}, {3928, 35}, {13446, 45}}             -- FIGHT-04, weakest first
S.BANDAGES = {{1251, 1}, {2581, 20}, {3530, 50}, {3531, 75}, {6450, 100}, {6451, 125}, {8544, 150},
    {8545, 175}, {14529, 200}, {14530, 225}}                                                   -- FIGHT-03: First Aid needed
S.STACK, S.POTION_COUNT, S.BANDAGE_COUNT = 20, 5, 5
S.HEALER_DRINK = 2                                                                             -- FIGHT-07n: stacks
S.FOOD_CLASS, S.FOOD_SUB = 0, 5                                                                -- Consumable, Food & Drink
S.SOON = 5                                                                                     -- FIGHT-42: within 5 levels
S.IS_POTION, S.IS_BANDAGE = {}, {}
for _, r in ipairs(S.POTIONS) do S.IS_POTION[r[1]] = true end
for _, r in ipairs(S.BANDAGES) do S.IS_BANDAGE[r[1]] = true end

-- Any character, from what Characters keeps of it (the one logged in when no key is given).
local function me(key) return FS.ask('Characters', 'char', key) or {} end
local function item(id) return FS.ask('Item data', 'item', id) end
local function held(id, key) return FS.ask('Characters', 'count', id, 'bags', key) or 0 end

-- What a food-and-drink item is (ArthasForever2's F.foodKind, Q-ITEM-24: told apart by its use spell): 'buff' (buff
-- and experience food, FIGHT-05a), 'drink', 'food', or nothing (not loaded, not food, or not known: nothing decided).
function S.foodKind(id)
    id = tonumber(id)
    local it = id and item(id)
    if not it or it.classId ~= S.FOOD_CLASS or it.subclassId ~= S.FOOD_SUB then return nil end
    local spell = FS.game.itemSpell(id)
    if S.BUFF_FOOD[id] or S.NUTRITIOUS[spell or ''] then return 'buff' end
    if spell == 'Drink' or S.DRINKS[id] then return 'drink' end
    if spell == 'Food' or spell == 'Refreshment' then return 'food' end
    local pf = FS.ask('World', 'petFood')                                     -- bread, cheese, meat, fish, fungus, fruit
    if type(pf) == 'table' and pf[id] then return 'food' end
    return nil
end

-- The foods and drinks a vendor sells that he can eat now, by level: what the item list and World know.
local sold
local function vendorFood()
    if sold then return sold end
    sold = {food = {}, drink = {}}
    for id in pairs(S.DRINKS) do if not S.CONJURED[id] then sold.drink[#sold.drink + 1] = id end end
    for _, id in ipairs(FS.ask('World', 'foodSold') or {}) do
        if not S.DRINKS[id] and not S.BUFF_FOOD[id] and not S.CONJURED[id] then sold.food[#sold.food + 1] = id end
    end
    return sold
end
local function levelOf(id) local it = FS.ask('Item data', 'lean', id); return it and it.reqLevel or 0 end   -- OTHER-11y

-- FIGHT-08 ("else the best held"): with no vendor food known for his level, the best of that kind he holds (bags and
-- bank) that he can eat: the highest level, then the most held. Never conjured, buff or experience food.
function S.bestHeld(which, key, lvl, except)
    local best, bestLv, bestN
    for _, where in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where, key) or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                local id = FS.game.itemId(e.item)
                if id and id ~= tonumber(except) and not S.CONJURED[id] and S.foodKind(id) == which then
                    local l = levelOf(id)
                    if l <= lvl then
                        local n = FS.ask('Characters', 'count', id, nil, key) or 0
                        if not best or l > bestLv or (l == bestLv and (n > bestN or (n == bestN and id < best))) then
                            best, bestLv, bestN = id, l, n
                        end
                    end
                end
            end
        end
    end
    return best
end

-- FIGHT-07, 08: the kind he carries: the best tier a vendor sells for his level; of that tier, the one held most while
-- over half a stack, else the one picked at a vendor that sells it, else the first known; with no vendor food known for
-- his level, the best held (FIGHT-08).
function S.kind(which, key)
    local lvl = me(key).level or 1
    local tier, list = -1, {}
    for _, id in ipairs(vendorFood()[which]) do
        local l = levelOf(id)
        if l <= lvl then
            if l > tier then tier, list = l, {id} elseif l == tier then list[#list + 1] = id end
        end
    end
    if #list == 0 then return S.bestHeld(which, key, lvl) end
    local best, most
    for _, id in ipairs(list) do
        local n = held(id, key)
        if n > S.STACK / 2 and (not most or n > most) then best, most = id, n end
    end
    if best then return best end
    local all = S:charsSaved() or {}
    local s = (key and all[key]) or S:charSaved()
    local picked = s and s.picked and s.picked[which]
    for _, id in ipairs(list) do if id == picked then return id end end
    table.sort(list)
    if which == 'food' then                                    -- FIGHT-31: of two as good, the one her pet eats too
        for _, id in ipairs(list) do if FS.ask('Hunter', 'fills', id) then return id end end
    end
    return list[1]
end

-- FIGHT-07j (12-12, Grimsby at 15: his Freshly Baked Bread sold at Cliff Hadin once Dwarven Mild became his food, and
-- no vendor in Loch Modan sells Dwarven Mild: "he had bread and i think you had it vendored? now i have none.. why didn't
-- he pick up more?"): while he holds half a stack or less of his kind, the best other food (or drink) he holds that he
-- can eat is his for now: kept in the bags (the bank's comes out) and topped up like his kind, until his kind is bought;
-- then it leaves the bags (FIGHT-07). FIGHT-11a: holding none of either, at an open vendor that sells none of his kind,
-- the best this vendor sells that he can eat is bought (a stack).
S.atVendor = {}
-- FIGHT-07l (12-13, Grimsby at the Lakeshire inn: 20 Dwarven Mild and 15 Moist Cornbread bought in one visit: "why are
-- you buying 2 different types of food?"): at an open vendor that sells his own kind, his kind is bought on this visit, so
-- the food (or drink) for now is not bought there too; what he holds of it stays until his kind is in the bags (07k).
S.sellsKind = {}
-- FIGHT-07k (12-13): only while he holds NONE of his kind; with some of it the old kind goes (SELL-07a, 11-30: "why are
-- you keeping old gear and old food and water in my bags")
function S.stopgap(which, kind, key)
    if not kind or held(kind, key) > 0 then return nil end
    local h = S.bestHeld(which, key, me(key).level or 1, kind)
    if h then return h end
    if key == nil or key == FS.game.me() then return S.atVendor[which] end
    return nil
end

local function best(tbl, ok)
    local out
    for _, row in ipairs(tbl) do if ok(row) then out = row[1] end end
    return out
end
-- FIGHT-03b (11-27): the kind is the best he can use that he can get: held (bags or bank), sold by a vendor, made from
-- what his bags hold (his First Aid's bandage, the First Aid module says), (FIGHT-04c) his top potion when the account's
-- alchemist makes it (the Potions module says), or what another of ours holds and has outgrown or uses none of (FIGHT-40:
-- it comes down by mail); with none of these nothing is stocked. `own`: his own sources only (the other's look).
local tierOf
local function gettable(id, key, kind, own)
    if (FS.ask('Characters', 'count', id, nil, key) or 0) > 0 then return true end
    if FS.ask('World', 'vendorPrice', tostring(id)) then return true end
    if kind == 'potion' and FS.ask('Potions', 'top', key) == tostring(id) and FS.ask('Potions', 'maker', tostring(id)) ~= nil then
        return true
    end
    if kind == 'bandage' and FS.ask('First Aid', 'makeable', tostring(id), key) == true then return true end
    if own then return false end
    local mine = key or FS.game.me()
    for k, c in pairs(FS.ask('Characters', 'all') or {}) do
        if k ~= mine and not c.resting and (FS.ask('Characters', 'count', id, 'bags', k) or 0) + (FS.ask('Characters', 'count', id, 'bank', k) or 0) > 0 then
            local theirs
            if kind == 'potion' then theirs = S.potion(k, true)
            elseif S.NO_HEAL[c.class or ''] then theirs = S.bandage(k, true) end
            if not theirs or tierOf(kind, theirs, k) > tierOf(kind, id, k) then return true end
        end
    end
    return false
end
tierOf = function(kind, id, key)
    for _, r in ipairs(kind == 'potion' and S.POTIONS or S.BANDAGES) do
        if r[1] == tonumber(id) then
            if kind == 'potion' then local l = levelOf(r[1]); return l > 0 and l or r[2] end
            return r[2]
        end
    end
    return 0
end
function S.potion(key, own)
    local lvl = me(key).level or 1
    return best(S.POTIONS, function(r)
        local l = levelOf(r[1])
        return (l > 0 and l or r[2]) <= lvl and gettable(r[1], key, 'potion', own)
    end)
end
function S.bandage(key, own)
    local rank = FS.ask('Characters', 'skill', 'First Aid', key) or 0
    return best(S.BANDAGES, function(r) return r[2] <= rank and gettable(r[1], key, 'bandage', own) end)
end

-- PROF-51a (12-03, Thumpwell learned Mining and was never sent for a pick: "i picked up mining but you nver had me buy a
-- mining pick"): a gathering profession's tool, one in the bags of each character that has the profession. His own count:
-- bags and bank (the Bank row takes a banked one out), worn (PROF-51: a worn tool counts), or on its way to him; another
-- character's pick is that one's own (PROF-50, one each), and a spare is never mailed (a stamp costs more than the pick
-- at a vendor, MAIL-03). Herbalism needs no tool; the Fishing Pole is the Fishing module's.
S.GATHER_TOOLS = {{skill = 'Mining', item = 2901, name = 'Mining Pick'}, {skill = 'Skinning', item = 7005, name = 'Skinning Knife'}}
function S.gatherTools(key)
    local out = {}
    for _, t in ipairs(S.GATHER_TOOLS) do
        if FS.ask('Characters', 'skill', t.skill, key) then
            local worn = FS.ask('Characters', 'count', t.item, 'worn', key) or 0
            local who = key or FS.game.me()
            if worn < 1 and not FS.ask('Craft routes', 'toolOnWay', who, tostring(t.item)) then
                out[#out + 1] = {item = t.item, kind = 'tool', bags = 1, bank = 0, get = {'bank', 'vendor'}, urgency = 'soon',
                                 why = string.format('%s needs a %s: one in the bags (PROF-51a)', t.skill, t.name)}
            end
        end
    end
    return out
end

-- FIGHT-04e (12-15, Sparkwright at 25 in Ironforge: his 5 Healing Potions waited in the bank as "not field kit" while he
-- held none of his best, Greater Healing Potion: "why did the healing potion stay in the bank and not in my bags?"): while
-- he holds fewer than 5 of his best potion (bags and bank), the weaker ones he holds fill his bags up to 5, the best of
-- them first: kept in the bags (the bank's come out), never sold or mailed, never bought or sent for. Once 5 of the best
-- are held they go as FIGHT-04d says (outgrown: mailed down). {{id, n}}
function S.potionsForNow(key, best)
    local from
    for i, r in ipairs(S.POTIONS) do if r[1] == tonumber(best) then from = i end end
    if not from then return {} end
    local function total(id) return held(id, key) + (FS.ask('Characters', 'count', id, 'bank', key) or 0) end
    local need, out = S.POTION_COUNT - total(S.POTIONS[from][1]), {}
    for i = from - 1, 1, -1 do
        if need <= 0 then break end
        local id = S.POTIONS[i][1]
        local n = math.min(total(id), need)
        if n > 0 then out[#out + 1] = {id = id, n = n}; need = need - n end
    end
    return out
end

-- FIGHT-07l: where the food (or drink) for now comes from: never this vendor when it sells his own kind
function S.stopgapGet(which, key)
    if (key == nil or key == FS.game.me()) and S.sellsKind[which] then return {'bank'} end
    return {'bank', 'vendor'}
end
function S.entries(key)
    local c = me(key)
    local out = {}
    -- FIGHT-12a (11-17, "top up only once you're down to 10"): food and drink are bought again at half a stack, then back
    -- to full, in a city too; potions and bandages fill to full (FIGHT-12)
    local function refillOf(kind, n)
        return (kind == 'food' or kind == 'drink' or kind == 'food for now' or kind == 'drink for now') and (n or S.STACK) / 2 or nil
    end
    -- FIGHT-40, 41: `trickle`: what comes by mail is another character's outgrown stack, sent only when its stamp is worth
    -- it (Mail's check); MAIL-06's "a vendor's goods each buys its own" gives way to it
    local function add(id, kind, n, get, rule, bank, trickle)
        bank = bank or n
        if id then out[#out + 1] = {item = id, kind = kind, bags = n, bank = bank, refill = refillOf(kind, n), get = get, urgency = 'soon',
                                    trickle = trickle or nil,
                                    why = bank > 0 and string.format('%d %s in the bags and %d in the bank (%s, FIGHT-39)', n,
                                    tostring(FS.ask('Item data', 'name', id)), bank, rule)
                                    or string.format('%d %s in the bags (%s)', n, tostring(FS.ask('Item data', 'name', id)), rule)} end
    end
    if not c.class then return out end
    if S.NO_HEAL[c.class] then
        local k = S.kind('food', key)
        add(k, 'food', S.STACK, {'bank', 'vendor', 'mail'}, 'FIGHT-01', nil, true)
        add(S.stopgap('food', k, key), 'food for now', S.STACK, S.stopgapGet('food', key), 'FIGHT-07j: until your own kind is bought', 0)
    end
    if S.MANA[c.class] then
        local k = S.kind('drink', key)
        -- FIGHT-07n: a healer (his talent build heals, Training's) keeps 2 stacks in the bags for dungeons, bought again at
        -- half of them; the bank's extra stack stays one (FIGHT-39)
        local heals = FS.ask('Training', 'heals', key) == true
        add(k, 'drink', heals and S.STACK * S.HEALER_DRINK or S.STACK, {'bank', 'vendor', 'mail'},
            heals and 'FIGHT-02, 07n: a healer keeps 2 stacks for dungeons' or 'FIGHT-02', S.STACK, true)
        add(S.stopgap('drink', k, key), 'drink for now', S.STACK, S.stopgapGet('drink', key), 'FIGHT-07j: until your own kind is bought', 0)
    end
    -- FIGHT-04c (11-27, "enough for 5 each"): the alchemist makes five each; the bank's stack (FIGHT-39) is kept when held,
    -- never sent for (ArthasForever2's F.extraStack). His letters are a need (MAIL-03); another's outgrown potion trickles
    -- down (FIGHT-40; FIGHT-04d, 12-14: "when we outgrow them mail them to other characters"): one no vendor sells goes
    -- as any stock does, one a vendor sells on its stamp check when nobody of ours makes it
    local potion = S.potion(key)
    add(potion, 'potion', S.POTION_COUNT, {'bank', 'vendor', 'mail'}, 'FIGHT-04, 04c, 04d', 0,
        potion ~= nil and FS.ask('Potions', 'maker', tostring(potion)) == nil)
    for _, x in ipairs(S.potionsForNow(key, potion)) do                                       -- FIGHT-04e
        add(x.id, 'potion for now', x.n, {'bank'},
            'FIGHT-04e: until 5 ' .. tostring(FS.ask('Item data', 'name', potion) or potion) .. ' are held', 0)
    end
    if S.NO_HEAL[c.class] then add(S.bandage(key), 'bandage', S.BANDAGE_COUNT, {'bank', 'make', 'mail'}, 'FIGHT-03', nil, true) end
    for _, t in ipairs(S.gatherTools(key)) do out[#out + 1] = t end                          -- PROF-51a
    return out
end

S:answer('stock', function(key) return S.entries(key) end)
-- FIGHT-03b (11-27: "stop buying bandages from the AH and potions. we need to craft those ourselves"): a bandage is never
-- bought at the auction house, by any module (Buying asks). What it is, or nothing. (A healing potion is again since
-- 12-14, by FIGHT-04d's want below.)
S.NEVER_HOUSE = {}
for _, r in ipairs(S.BANDAGES) do S.NEVER_HOUSE[r[1]] = 'a bandage' end

-- FIGHT-04d (12-14: "i think we need to go back to getting 5 healing potions, the highest we can buy when we are at the
-- AH, just top off to 5 in our bags"): at the house, the best healing potion he can use is bought up to 5, counting what
-- he holds (bags and bank) of it and of any better one; one the house has none of at his price this visit (Buying's
-- pass: none listed, too dear) gives way to the next best. Only while the house is open (`atHouseOnly`): never a trip of
-- its own (FIGHT-12b), never on the "Buy at the house" row away from it. What it outgrows goes down by mail (FIGHT-40).
function S.houseBuys(key)
    if key and key ~= FS.game.me() then return {} end
    local c = me(key)
    if not c.class then return {} end
    local lvl = c.level or 1
    local have = 0
    for i = #S.POTIONS, 1, -1 do
        local id, from = S.POTIONS[i][1], S.POTIONS[i][2]
        local l = levelOf(id)
        if (l > 0 and l or from) <= lvl then
            have = have + held(id, key) + (FS.ask('Characters', 'count', id, 'bank', key) or 0)
            if have >= S.POTION_COUNT then return {} end
            if not FS.ask('Buying', 'passed', tostring(id)) then
                return {{item = tostring(id), count = S.POTION_COUNT - have, urgency = 'soon', atHouseOnly = true,
                         funds = true,                                  -- his word: topped off, within AH-43's limit
                         why = string.format('Healing potions: %d of %d, %s the best you can use (FIGHT-04d)', have,
                             S.POTION_COUNT, tostring(FS.ask('Item data', 'name', id) or id))}}
            end
        end
    end
    return {}
end
S:answer('houseBuys', S.houseBuys)
S:answer('neverAtHouse', function(item) return S.NEVER_HOUSE[FS.game.itemId(item) or -1] end)

-- The supply kind an item is for this character, when its class uses it (FIGHT-01..04; FIGHT-07a: a mage keeps no food or
-- drink for health he did not conjure; FIGHT-05g: his buff food as anyone's), or nothing.
local function usedKind(id, class)
    if S.IS_POTION[id] then return 'potion' end
    if S.IS_BANDAGE[id] then return S.NO_HEAL[class] and 'bandage' or nil end
    if S.CONJURED[id] then return nil end
    local k = S.foodKind(id)
    if k == 'buff' then return 'buff' end
    if k == 'food' then return S.NO_HEAL[class] and 'food' or nil end
    if k == 'drink' then return S.MANA[class] and 'drink' or nil end
    return nil
end
-- FIGHT-42 (11-16: "yes wait in the bank, nor more than 1 stack"; ArthasForever2's FIGHT-42): a supply too high to use
-- yet (a looted potion above his level) waits in the bank when he can use it within 5 levels, one stack (the game's
-- stack size); further off it trickles down or is sold.
function S.soon(key)
    local c = me(key)
    local lvl, out, seen = c.level or 1, {}, {}
    if not c.class then return out end
    for _, where in ipairs({'bags', 'bank'}) do
        for _, cont in pairs(FS.ask('Characters', where, key) or {}) do
            for _, e in pairs(type(cont) == 'table' and cont.items or {}) do
                local id = FS.game.itemId(e.item)
                if id and not seen[id] then
                    seen[id] = true
                    local req = levelOf(id)
                    local kind = req > lvl and req <= lvl + S.SOON and usedKind(id, c.class) or nil
                    if kind then
                        local it = item(id)
                        local n = FS.ask('Characters', 'count', id, nil, key) or 0
                        out[#out + 1] = {item = id, count = math.min(n, (it and it.stack) or n), where = 'bank',
                                         never = {'sell', 'mail'}, kind = kind,
                                         why = string.format('For level %d: waits in the bank (FIGHT-42)', req)}
                    end
                end
            end
        end
    end
    return out
end

-- FIGHT-09: the kinds he carries stay in the bags; FIGHT-05: at level 60 a stack of buff food is kept for the buff (below
-- it, the Experience food module's one kind, FIGHT-05a, 05f); FIGHT-42: a supply to use soon waits in the bank.
S:answer('claims', function(key)
    local out = {}
    for _, e in ipairs(S.entries(key)) do
        -- FIGHT-04c: a potion may go by mail (the alchemist's to the others), and its five in the bags are the stock's (Bags
        -- adds a claim's count to the stock's, so a claim of none here keeps the alchemist's spares free for the letter);
        -- the food and drink never go by mail (FIGHT-09)
        local potion = e.kind == 'potion'
        out[#out + 1] = {item = e.item, count = potion and 0 or e.bags, where = 'bags', never = potion and {'sell'} or {'sell', 'mail'},
                         why = e.why}
    end
    if (me(key).level or 1) >= S.MAX_LEVEL then
        local buff, most
        for id in pairs(S.BUFF_FOOD) do
            local n = held(id, key) + (FS.ask('Characters', 'count', id, 'bank', key) or 0)   -- BANK-16: the bank's comes out
            if n > 0 and (not most or n > most) then buff, most = id, n end
        end
        if buff then
            out[#out + 1] = {item = buff, count = S.STACK, where = 'bags', never = {'sell'}, why = 'A stack of buff food, for the buff (FIGHT-05)'}
        end
    end
    for _, c in ipairs(S.soon(key)) do out[#out + 1] = c end
    -- FIGHT-07o (12-17, Brightwell, a priest, at the Stormwind bank with a mage's Conjured Purified and Spring Water
    -- offered for Destroy as dead weight: "conjured water should never be destroyed or put in a bank, same with conjured
    -- food"): conjured food and water, whoever holds it, rides in the bags, all of it: never banked, destroyed, sold or
    -- mailed, never dead weight; the bank's comes out at the next bank visit.
    -- Every rank, held or not (as the Mage's claim): a bank read the claims have not seen yet never lists one as dead.
    for _, id in ipairs(S.CONJURED_IDS) do
        out[#out + 1] = {item = id, where = 'bags', never = {'sell', 'mail', 'bank', 'destroy'},
                         why = 'Conjured food and water stay in the bags: never banked or destroyed (FIGHT-07o)'}
    end
    return out
end)

-- FIGHT-10 (11-14: "since i don't have any mana and drink can just be sold/vendored/whatever"), FIGHT-07a ("a later one
-- does not wait in his bank either"): drink on a class without mana, and a mage's food or drink he did not conjure, are
-- sold: to a vendor, unless the house's own check says it pays more; never left to wait in the bank for the house.
S:answer('sells', function(st)
    local c = me()
    if not (c.class and st and st.item) then return nil end
    local id = FS.game.itemId(st.item)
    if not id or S.CONJURED[id] then return nil end
    local kind = S.foodKind(id)
    local why
    if c.class == 'MAGE' and (kind == 'food' or kind == 'drink') then
        why = 'A mage eats and drinks only what he conjures: it is sold (FIGHT-07a)'
    elseif kind == 'drink' and not S.MANA[c.class] then
        why = 'Drink on a class without mana is sold (FIGHT-10)'
    end
    if not why then return nil end
    local f = FS.ask('Selling', 'sells', st)
    if type(f) == 'table' and f.fate == 'house' then return nil end            -- the house's own yes decides
    local price = FS.ask('House prices', 'vendorPrice', tostring(st.item)) or 0
    if price <= 0 then return nil end                                         -- SELL-08: no vendor buys it
    return {fate = 'vendor', why = why, rule = kind == 'drink' and 'FIGHT-10' or 'FIGHT-07a', value = price * (st.count or 1)}
end)

-- At a vendor that sells a food of the tier he needs, that one is his kind from now on (FIGHT-11: the nearest seller).
S:listen('Vendor.read', function(_, goods)
    local s = S:charSaved()
    s.picked = s.picked or {}
    local lvl = me().level or 1
    for _, which in ipairs({'food', 'drink'}) do
        local tier = -1
        for _, id in ipairs(vendorFood()[which]) do local l = levelOf(id); if l <= lvl and l > tier then tier = l end end
        for _, g in ipairs(goods or {}) do
            local isWhich = (which == 'drink') == (S.DRINKS[g.id] == true)
            if isWhich and levelOf(g.id) == tier and not S.CONJURED[g.id] and not S.BUFF_FOOD[g.id] then
                if held(S.kind(which) or 0) <= S.STACK / 2 then s.picked[which] = g.id end
                break
            end
        end
        -- FIGHT-11a: none of his kind sold here and nothing to eat held: the best here he can eat, a stack
        S.atVendor[which] = nil
        local kind = S.kind(which)
        local sellsKind = false
        for _, g in ipairs(goods or {}) do if g.id == kind then sellsKind = true end end
        S.sellsKind[which] = sellsKind or nil                                                     -- FIGHT-07l
        if kind and not sellsKind and held(kind) <= 0 and not S.bestHeld(which, nil, lvl, kind) then   -- FIGHT-07k
            local best, bestLv
            for _, g in ipairs(goods or {}) do
                local id = tonumber(g.id)
                if id and not S.CONJURED[id] and S.foodKind(id) == which then
                    local l = levelOf(id)
                    if l <= lvl and (not best or l > bestLv or (l == bestLv and id < best)) then best, bestLv = id, l end
                end
            end
            S.atVendor[which] = best
        end
    end
end)
S:listen('MERCHANT_CLOSED', function() S.atVendor, S.sellsKind = {}, {} end)

S:answer('foodKind', function(id) return S.foodKind(id) end)
S:answer('debug', function()
    local out = {}
    for _, e in ipairs(S.entries()) do out[#out + 1] = e.kind .. ' ' .. e.item .. ' held ' .. held(e.item) end
    for _, c in ipairs(S.soon()) do out[#out + 1] = 'soon ' .. c.item .. ' (' .. c.kind .. ')' end
    return out
end)
