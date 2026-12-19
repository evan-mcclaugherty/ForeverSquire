-- Bank: the field kit rides in the bags, everything else that waits goes in the bank, and the bank
-- grows the cheapest way per slot when it fills (RULES.md BANK-01..24).
-- The field kit here: the Hearthstone, the sleeping bag, Mining/Skinning/Fishing tools, keys, class
-- reagents and the quiver (quest items are Bag.lua's BAG-05). Supplies, ammo, the rogue kit, totems,
-- pet food and camp items are the supplies builder's (Fight.lua, Camp.lua).
-- Not here: holdings counting bank, mail and transit (BANK-01, 02: the planner), takes and put-aways
-- by place (BANK-06, 08, 22: Errands), the bank's moves (BANK-10..17: the actions), gear for a later
-- level (BANK-21: the gear builder's keep, waiting in the bank), what the house's yes takes out of the
-- bank (BANK-08: Rules/House.lua), the bank's dead weight going (BANK-23: the selling rules, Sell.lua).
local _, NS = ...
local U, L, K, B, S = NS.U, NS.Lib, NS.Know, NS.Bag, NS.Sell
local BK = {}
NS.Bank = BK

BK.HOUSE_SHARE = 0.5      -- BUILD-C: what the house might pay, unchecked, is worth half (BANK-07)
BK.LOW_FREE = 8           -- BANK-19: the bank is filling up under 8 free slots (ours, adjustable)
BK.SLOT_PRICES = {1000, 10000, 100000, 250000, 500000, 1000000}   -- BANK-18: 10s, 1g, 10g, 25g, 50g, 100g
BK.MAX_SLOTS = 8          -- BANK-18: the 7th and 8th are priced at the banker

local function id(item) return U.itemId(item) or 0 end

-- A ranged weapon that fires ammo is worn (Q-ITEM-23): the quiver is field kit.
local function firesAmmo(ctx)
    local eq = ctx:mine('equipped')
    local r = eq and eq[K.SLOT.ranged]
    local i = r and ctx:info(r.item)
    return i and i.class == K.CLASS.weapon and (i.sub == K.SUB.bow or i.sub == K.SUB.gun or i.sub == K.SUB.crossbow) or false
end

-- Never banked: what the press opens (BAG-08), totems (FIGHT-35), the pet's food (FIGHT-30).
function BK.notBanked(ctx, item)
    return ctx:flags(item).open or L.TOTEMS[id(item)] ~= nil or B.isPetFood(ctx, item)
end

-- BANK-03, BANK-04: leaving a city the bags hold the field kit. These keeps hold all of each, in the
-- bags (a copy in the bank comes out, BANK-16).
NS.Rules.add{id = 'BANK-04', title = 'Field kit: it rides in your bags',
    wants = function(ctx)
        local seen, quiver, quiverSize = {}, nil, -1
        for _, h in ipairs(ctx:stacks()) do
            local item = h.item
            if not seen[item] and h.place ~= 'worn' then
                seen[item] = true
                local i = ctx:info(item)
                if i then
                    local n = ctx:held(item) - ctx:held(item, 'worn')
                    if L.FIELD_KIT[id(item)] or i.class == K.CLASS.key then
                        ctx:keep{item = item, count = n, where = 'bags', tier = 'must', why = 'Field kit: it rides in your bags'}
                    elseif B.isClassReagent(ctx, item) then
                        ctx:keep{item = item, count = n, where = 'bags', tier = 'fight', why = 'A reagent for your spells'}
                    elseif i.class == K.CLASS.quiver and firesAmmo(ctx) then
                        local size = ctx:flags(item).bagSlots or 0
                        if size > quiverSize or (size == quiverSize and item < quiver) then quiver, quiverSize = item, size end
                    end
                end
            end
        end
        if quiver then
            ctx:keep{item = quiver, count = 1, where = 'bags', tier = 'fight', why = 'A quiver for your ammo'}
        end
    end}

-- BANK-05 with PROF-50, PROF-51: one of each profession tool is kept on every character, never
-- sold. Mining, Skinning and Fishing tools of a profession it has ride in the bags (BANK-04); the
-- rest (hammer, spanner, rods) wait in the bank (tier 'ahead', so a craft that needs one in the bags
-- claims it first, PROF-52). A worn tool is the one kept. Flint and Tinder is the supplies builder's.
NS.Rules.add{id = 'BANK-05', title = 'Town-only things wait in the bank',
    wants = function(ctx)
        local seen = {}
        for _, h in ipairs(ctx:stacks()) do
            local n = id(h.item)
            if not seen[h.item] and L.TOOLS[n] and n ~= L.FLINT then
                seen[h.item] = true
                local prof = L.TOOLS[n]
                local mine = false
                for p in (prof .. ' and '):gmatch('(.-) and ') do      -- 'Blacksmithing and Engineering'
                    if ctx:skill(p) then mine = mine or p end
                end
                if ctx:held(h.item, 'worn') > 0 then
                    ctx:keep{item = h.item, count = 1, where = 'worn', tier = 'must', why = 'Your ' .. prof .. ' tool'}
                elseif mine and L.FIELD_PROFESSIONS[mine] then
                    ctx:keep{item = h.item, count = 1, where = 'bags', tier = 'must', why = 'Your ' .. mine .. ' tool rides in your bags'}
                else
                    ctx:keep{item = h.item, count = 1, where = 'bank', tier = 'ahead',
                        why = mine and ('Your ' .. mine .. ' tool: used in town, kept in the bank')
                            or ('A ' .. prof .. ' tool, kept in the bank')}
                end
            end
        end
    end,
    -- Whatever else waits goes in the bank: an unbound stack nothing else offers for waits there
    -- (value 0: any sale wins). Never bound (BANK-24), never one taken out of the vendor list this
    -- visit (SELL-09), never what must ride in the bags (BK.notBanked).
    fate = function(ctx, st)
        if st.bound or (st.place ~= 'bags' and st.place ~= 'bank') or not ctx:info(st.item) then return end
        if BK.notBanked(ctx, st.item) or ctx:skipped('sell', st.item) then return end
        ctx:offer{fate = 'bank', value = 0, why = 'Waits in the bank'}
    end}

-- BANK-07, BANK-24: what the house nets more for (SELL-05) and has not said yes to waits in the bank;
-- the house checks it there on the next visit (AH-31). Worth half the house's usual net, unchecked.
-- Never a soulbound item (BANK-24: no waiting for a better price).
NS.Rules.add{id = 'BANK-07', title = 'Waits in the bank for the house',
    fate = function(ctx, st)
        if BK.notBanked(ctx, st.item) or not S.forTheHouse(ctx, st) then return end
        local v = math.floor(S.unitNet(ctx, st.item) * st.count * BK.HOUSE_SHARE)
        ctx:offer{fate = 'bank', value = v, why = 'Waits in the bank for the house'}
    end}

---------------------------------------------------------------------------------------------------
-- Bank growth (BANK-18..20, BAG-17).

-- The bank's free general slots, and how many stacks wait to go in (an estimate made before the
-- fates: bag stacks that are not field kit, supplies, grey or a bag of its own).
function BK.room(ctx)
    local bank = ctx:mine('bank')
    if not bank then return nil end                       -- Q-BANK-08: never read is unknown
    local free = 0
    for bag, c in U.spairs(bank) do
        if type(bag) == 'number' and B.general(c) then
            local used = 0
            for _ in pairs(c.items or {}) do used = used + 1 end
            free = free + (c.size or 0) - used
        end
    end
    local waiting = 0
    for _, h in ipairs(ctx:stacks('bags')) do
        local i = ctx:info(h.item)
        if i and (i.quality or 0) > K.QUALITY.poor and i.class ~= K.CLASS.consumable and i.class ~= K.CLASS.projectile
                and i.class ~= K.CLASS.container and i.class ~= K.CLASS.quiver and i.class ~= K.CLASS.key
                and not B.neverSell(ctx, h.item) and not ctx:isQuestItem(h.item)
                and not (L.TOOLS[id(h.item)] and L.FIELD_PROFESSIONS[L.TOOLS[id(h.item)]]) then
            waiting = waiting + 1
        end
    end
    return free, waiting
end

-- BANK-19: "needed" means the bank is filling up: under 8 free, or less room than what waits.
function BK.needed(ctx)
    local free, waiting = BK.room(ctx)
    if not free then return false end
    return free < BK.LOW_FREE or free < waiting, free
end

-- BANK-20: the biggest plain bag the account makes, from the tailors' recipes (nil: not known).
-- Only the planned characters' records are read: the recipes fact is big, and a snapshot keeps
-- every record a plan read.
function BK.biggestMade(ctx, worn)
    local best
    for _, c in ipairs(B.chars(ctx)) do
        local rec = ctx:fact('recipes', c)
        for _, r in U.spairs(rec and rec.Tailoring or {}) do
            if type(r) == 'table' and r.learned and r.item and B.bagKind(ctx, r.item) == 'plain' then
                local size = B.bagSize(ctx, r.item, worn)
                if size and (not best or size > best) then best = size end
            end
        end
    end
    return best
end

-- BANK-20: every character carries the biggest bag the account makes in every slot.
function BK.allCarry(ctx, a, biggest)
    if not biggest then return false end
    for _, c in ipairs(a.chars) do
        local s = a.slots[c]
        if not s then return false end
        for _, slot in ipairs(s.plain) do
            if slot.size < biggest then return false end
        end
    end
    return true
end

-- The plain bags the account knows (worn, held, or sold by a recorded vendor), cheapest per size: a
-- vendor's price or the house's usual (BAG-11: one price per size).
function BK.bagPrices(ctx, worn)
    local items = {}
    for n in pairs(worn) do items[tostring(n)] = true end
    local tick = NS.Planner and NS.Planner.deepTick or function() end
    for _, c in ipairs(B.chars(ctx)) do
        tick()
        for _, h in ipairs(ctx.out.holdingsOf(c)) do if ctx:isBag(h.item) then items[h.item] = true end end
    end
    for n, key in ipairs(ctx:keys('sells')) do          -- the live sellers' index, smaller than every vendor
        if n % 25 == 0 then tick() end  -- OTHER-14 (11-27): a pause
        if ctx:isBag(key) then items[key] = true end
    end
    -- BAG-12a: every plain bag the guide knows the size of, so a bigger one only the house sells is weighed too
    local guide = {}
    for n in pairs(ctx.view:refAll('guide.bags')) do items[tostring(n)] = true; guide[tostring(n)] = true end
    local bySize = {}
    for _, item in ipairs(U.keys(items)) do
        local kind = B.bagKind(ctx, item) or (guide[item] and not ctx:info(item) and 'plain') or nil
        if kind == 'plain' then
            local size = B.bagSize(ctx, item, worn)
            local v, h = ctx:vendorBuyPrice(item), ctx:usual(item)
            local price = (v and h) and math.min(v, h) or v or h
            if size and size > 0 and price then
                local cur = bySize[size]
                if not cur or price < cur.price then
                    local seller
                    for _, s in ipairs(ctx:sellers(item)) do
                        if not s.limited and s.price == price then seller = s.npc; break end
                    end
                    bySize[size] = {size = size, item = item, price = price, npc = seller}
                end
            end
        end
    end
    return bySize
end

-- The cheapest way per slot gained (BANK-18): a bigger bag in a bank bag slot (its price / the slots
-- it adds), or the next bank bag slot with a bag in it ((slot price + bag price) / the bag's slots).
function BK.growth(ctx, bankSlots, worn)
    local bank = ctx:mine('bank')
    local low = 0
    local s = nil
    for _, slot in ipairs(bankSlots) do if not s or slot.size < s.size then s = slot end end
    if s then low = s.size end
    local best
    local function consider(o) if not best or o.per < best.per then best = o end end
    local prices = BK.bagPrices(ctx, worn)
    for _, size in ipairs(U.keys(prices)) do
        local p = prices[size]
        if s and size > low then
            consider({kind = 'bag', bag = p, cost = p.price, gain = size - low, per = p.price / (size - low)})
        end
    end
    local owned = bank.slots.owned or #bankSlots
    if not bank.slots.full and owned < BK.MAX_SLOTS and not bank.slots.tabs then        -- BANK-18c: never on a tab bank
        local read = tonumber(bank.slots.nextCost)
        local price = (read and read > 0) and read or BK.SLOT_PRICES[owned + 1]    -- Q-BANK-02: <= 0 is unknown
        if price then
            for _, size in ipairs(U.keys(prices)) do
                local p = prices[size]
                consider({kind = 'slot', bag = p, slotPrice = price, cost = price + p.price, gain = size,
                    per = (price + p.price) / size})
            end
        end
    end
    return best
end

-- BANK-18, BANK-19, BANK-20, BAG-17: a bag of this character's that adds bank slots goes into a
-- bank bag slot when the bank is filling up, or once every character carries the biggest bag the
-- account makes; when the bank is filling up and no such bag is held, the cheapest way to grow it
-- is a reminder, offered once its gold is there (MONEY-20).
NS.Rules.add{id = 'BANK-18', title = 'The bank grows the cheapest way per slot',
    wants = function(ctx)
        local bankSlots = B.bankSlotsOf(ctx, ctx.char)
        if not bankSlots then return end
        local needed, free = BK.needed(ctx)
        local a
        local hasBag = false
        for _, h in ipairs(ctx:stacks()) do
            if h.place ~= 'worn' and B.bagKind(ctx, h.item) == 'plain' then hasBag = true; break end
        end
        if hasBag then
            a = B.allocate(ctx)
            local spare = {}
            for _, h in ipairs(ctx:stacks()) do
                if a.bank[h.id] then spare[#spare + 1] = h end
            end
            if #spare > 0 and (needed or BK.allCarry(ctx, a, BK.biggestMade(ctx, B.wornSizes(ctx)))) then
                for _, h in ipairs(spare) do
                    local b = a.bank[h.id]
                    ctx:remind{kind = 'bank-bag', text = 'Bank bag slot: ' .. ctx:name(h.item), item = h.item, stack = h.id,
                        place = {kind = 'bank'}, tier = 'gear', bag = b.bag, over = b.over,      -- BANK-18a: over a smaller one
                        why = string.format('Put it in a bank bag slot: %d more bank slots', b.size - b.over)}
                end
                return
            end
        end
        if not needed then return end
        local g = BK.growth(ctx, bankSlots, B.wornSizes(ctx))
        if not g or g.cost > ctx:money() then return end
        local why = string.format('The bank is filling up (%d free): %s a slot gained', free, U.money(g.per))
        if g.kind == 'slot' then
            ctx:remind{kind = 'bank-grow', text = 'Buy a bank bag slot', place = {kind = 'bank'}, cost = g.slotPrice,
                item = g.bag.item, tier = 'gear',
                why = why .. string.format(' (the slot %s, a %d-slot bag %s)', U.money(g.slotPrice), g.bag.size, U.money(g.bag.price))}
        elseif g.bag.npc then
            ctx:remind{kind = 'bank-grow', text = 'Bigger bank bag: ' .. ctx:name(g.bag.item), item = g.bag.item,
                cost = g.cost, tier = 'gear', place = {kind = 'vendor', npc = g.bag.npc},
                why = why .. string.format(' (a %d-slot bag, %d more slots)', g.bag.size, g.gain)}
        else
            -- BANK-18b (11-23, the whole-process review: "Bigger bank bag" led to the house and nothing there bought it; "make
            -- it a real house buy"): a bag only the house sells is a want the house buys as any other (AH-43: its own check,
            -- its price, its trip rules). Only one his own bag slots would not take first (BAG-10 gives his own slots
            -- first), so it goes to the bank bag slot (BANK-18a) once bought.
            local alloc = a or B.allocate(ctx)
            local own = math.huge
            for _, slot in ipairs((alloc.slots[ctx.char] or {}).plain or {}) do own = math.min(own, slot.size) end
            if own >= g.bag.size then
                ctx:want{item = g.bag.item, count = 1, tier = 'gear', where = 'any',
                    why = why .. string.format(' (a %d-slot bag for a bank bag slot, %d more slots)', g.bag.size, g.gain)}
            end
        end
    end}
