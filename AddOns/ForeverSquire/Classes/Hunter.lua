-- ForeverSquire class module: Hunter (squire/spec/characters.md; ArthasForever2's Rules/Fight.lua F.ammo, FIGHT-16..21).
-- The pet and what it eats, read from the game (FIGHT-30, Q-SPELL-12); ammo for any ranged weapon: the best a vendor sells
-- stocked (FIGHT-15..18, bought by Vendor), the ammo in use and the best held kept (FIGHT-19), better ammo put in the ammo
-- slot (FIGHT-20), weaker ammo vendored or destroyed (FIGHT-21), and the one stack left alert (FIGHT-18a). Pet training is
-- Training's.
local _, FS = ...
local H = FS.module('Hunter', {
    job = 'Ammo, the pet and its food.',
    saved = {version = 1, limit = 20000},
})

local function me() return FS.ask('Characters', 'me') or {} end
local function isHunter() return me().class == 'HUNTER' end
local function myKey() return FS.game.me() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end

-- The pet as last seen (kept while none is out). FIGHT-34: its diet is said only when a pet is first seen or its diet
-- changes.
function H.readPet()
    if not isHunter() then return end
    local p = FS.game.pet()
    if not p then return end
    local s = H:charSaved()
    local was = s.pet
    s.pet = p
    local diet = table.concat(p.diet or {}, ', ')
    if not was or table.concat(was.diet or {}, ', ') ~= diet or was.name ~= p.name then
        FS.game.say(tostring(p.name or 'Your pet') .. ' eats ' .. (diet ~= '' and diet or 'nothing it says') .. '.')
    end
end

-- FIGHT-15..18: ammo by the projectile (2 arrows, 3 shot) with the level each is used from (ArthasForever2's F.AMMO);
-- a bow (2) and a crossbow (18) fire arrows, a gun (3) shot. Full is the quiver or pouch, its slots times a stack, else
-- 400 (FIGHT-17); topped up whenever a vendor that sells it is open (FIGHT-18).
H.AMMO = {[2] = {{2512, 1}, {2515, 10}, {3030, 25}, {11285, 40}}, [3] = {{2516, 1}, {2519, 10}, {3033, 25}, {11284, 40}}}
H.FIRES = {[2] = 2, [18] = 2, [3] = 3}
H.FAMILY = {[2] = 1, [3] = 2}                -- the bag family bit: a quiver, an ammo pouch (Q-BAG-05)
H.FULL, H.STACK = 400, 200
H.ALERT_LEVEL = 10          -- FIGHT-18d (11-30): no red ammo row before this level; topped up at vendors as he passes
H.WEAPON, H.PROJECTILE = 2, 6                -- the item classes: a weapon, a projectile
H.WORD = {[2] = 'arrows', [3] = 'shot'}
local function hasBit(mask, bit) return math.floor((mask or 0) / bit) % 2 == 1 end
local function rangedKind(c)
    local ranged = c.equipped and c.equipped[18]
    local it = ranged and FS.ask('Item data', 'item', FS.game.itemId(ranged.item))
    if not it or (it.classId and it.classId ~= H.WEAPON) then return nil end
    return H.FIRES[it.subclassId or -1]
end
function H.ammo(key, kind)
    local c = FS.ask('Characters', 'char', key) or {}
    kind = kind or rangedKind(c)
    if not kind then return nil end
    local best
    for _, r in ipairs(H.AMMO[kind]) do
        local ai = FS.ask('Item data', 'item', r[1])
        if ((ai and ai.reqLevel) or r[2]) <= (c.level or 1) then best = r[1] end
    end
    local slots = 0
    for _, b in pairs(c.bags or {}) do
        if type(b) == 'table' and hasBit(b.family, H.FAMILY[kind]) then slots = slots + (b.size or 0) end
    end
    return best, slots > 0 and slots * H.STACK or H.FULL
end

-- FIGHT-15a (12-12, Lenna out questing with an upgrade gun and arrows only, its Put on asked again and again: "probably
-- should wait for ammo"): a bow, crossbow or gun waits in the bags while they hold none of the ammo it fires and the
-- ranged weapon worn still has its own (wearing it would end the shooting); meanwhile the ammo bought is the kind it
-- fires, so the next vendor that sells it brings it on. Nothing lost by the change (no ranged worn, a thrown, or the worn
-- one out of ammo): it goes on as before.
function H.fires(item)
    local it = item and FS.ask('Item data', 'item', FS.game.itemId(item))
    if not it or (it.classId and it.classId ~= H.WEAPON) then return nil end
    return H.FIRES[it.subclassId or -1]
end
local function heldOf(c, kind)                                  -- usable ammo of a kind in the bags
    local n = 0
    for _, b in pairs(c.bags or {}) do
        for _, e in pairs(type(b) == 'table' and type(b.items) == 'table' and b.items or {}) do
            local id = FS.game.itemId(e.item)
            local ai = id and FS.ask('Item data', 'item', id)
            if ai and ai.classId == H.PROJECTILE and ai.subclassId == kind and (ai.reqLevel or 0) <= (c.level or 1) then
                n = n + (e.count or 1)
            end
        end
    end
    return n
end
local told = {}                                      -- what Gear was last told of a piece of his: waits (true) or not
local function waits(item, key)
    local kind = H.fires(item)
    if not kind then return nil end
    local c = FS.ask('Characters', 'char', key) or {}
    if heldOf(c, kind) > 0 then return nil end
    local worn = rangedKind(c)
    if not worn or heldOf(c, worn) == 0 then return nil end
    return H.WORD[kind]
end
function H.waitsForAmmo(item, key)
    local w = waits(item, key)
    if key == nil or key == myKey() then told[tostring(item)] = w ~= nil end
    return w
end
H:answer('waitsForAmmo', H.waitsForAmmo)
-- The bow, crossbow or gun Gear puts on next from the bags (GEAR-03), and the ammo bought: its kind, else the worn one's.
function H.nextRanged(key)
    for _, x in ipairs(FS.ask('Gear', 'wear', key) or {}) do
        if x.slot == 18 and x.place == 'bags' and not x.paused and H.fires(x.item) then return x.item end
    end
    return nil
end
function H.buyAmmo(key)
    local nxt = H.nextRanged(key)
    return H.ammo(key, nxt and H.fires(nxt) or nil)
end

-- What his ammo is now (ArthasForever2's F.ammo, for the character being played): {kind, buy (the vendor kind stocked),
-- slotted, slotLv, best (the best usable held), better (the best usable in the bags over the slot's, FIGHT-20, with its
-- biggest stack), weaker = {[item] = true} (in the bags, under the slot's, FIGHT-21), stacks = {[item] = {{bag, slot,
-- count}}}, bagsUsable (usable ammo in the bags), stack (the game's stack size)}. A kind's level: the client's required
-- level, else the level ArthasForever2's table uses it from.
local cache
function H.ammoState()
    if cache and cache.at == FS.game.now() then return cache.v end
    local c = FS.ask('Characters', 'char') or {}
    local kind = rangedKind(c)
    local v
    if kind then
        local level = c.level or 1
        local fallback = {}
        for _, r in ipairs(H.AMMO[kind]) do fallback[r[1]] = r[2] end
        local function lv(item)
            local id = FS.game.itemId(item)
            local ai = id and FS.ask('Item data', 'item', id)
            if not ai or ai.classId ~= H.PROJECTILE or ai.subclassId ~= kind then return nil end
            return ai.reqLevel or fallback[id] or 0
        end
        v = {kind = kind, buy = (H.ammo()), stacks = {}, weaker = {}, bagsUsable = 0}
        local slotted = c.equipped and c.equipped[0] and c.equipped[0].item
        v.slotLv = slotted and lv(slotted)
        v.slotted = v.slotLv and tostring(slotted) or nil                       -- of another kind: not in use
        local counts = {}
        for bag, b in pairs(c.bags or {}) do
            for slot, e in pairs(type(b) == 'table' and b.items or {}) do
                local k = tostring(e.item)
                local l = lv(k)
                if l then
                    v.stacks[k] = v.stacks[k] or {}
                    table.insert(v.stacks[k], {bag = bag, slot = slot, count = e.count or 1})
                    counts[k] = counts[k] or {bags = 0, all = 0, l = l}
                    counts[k].bags = counts[k].bags + (e.count or 1)
                end
            end
        end
        for _, b in pairs(c.bank or {}) do
            for _, e in pairs(type(b) == 'table' and type(b.items) == 'table' and b.items or {}) do
                local k = tostring(e.item)
                local l = lv(k)
                if l then counts[k] = counts[k] or {bags = 0, all = 0, l = l}; counts[k].all = counts[k].all + (e.count or 1) end
            end
        end
        local keys = {}
        for k in pairs(counts) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local n = counts[k]
            n.all = n.all + n.bags
            if n.l <= level then
                v.bagsUsable = v.bagsUsable + n.bags
                if n.all > 0 and (not v.bestLv or n.l > v.bestLv) then v.best, v.bestLv = k, n.l end
                -- FIGHT-20: better than what the ammo slot holds (or the slot holds none of this kind)
                if n.bags > 0 and (not v.slotLv or n.l > v.slotLv) and (not v.betterLv or n.l > v.betterLv) then
                    v.better, v.betterLv = k, n.l
                end
            end
            if v.slotLv and n.l < v.slotLv and k ~= v.slotted and n.bags > 0 then v.weaker[k] = true end   -- FIGHT-21
        end
        local si = v.slotted and FS.ask('Item data', 'item', FS.game.itemId(v.slotted))
        local bi = v.buy and FS.ask('Item data', 'item', v.buy)
        v.stack = (si and si.stack and si.stack > 0 and si.stack) or (bi and bi.stack and bi.stack > 0 and bi.stack) or nil
    end
    cache = {at = FS.game.now(), v = v}
    return v
end
local function biggest(list)
    local best
    for _, s in ipairs(list or {}) do
        if not best or s.count > best.count or (s.count == best.count and s.bag * 100 + s.slot < best.bag * 100 + best.slot) then best = s end
    end
    return best
end

-- FIGHT-17b, 17c (rebuilt 11-30: "over buying arrows": Farstride at 1,319 Rough Arrows, Lenna at 2,111 Razor Arrows in a
-- 2,000 quiver; a buy rounded up to the vendor's lot and spilled into bag slots): whether an item is ammo, and the room
-- the quiver or pouch has for it now: its free slots and its short stacks of that item (nil without a quiver or pouch).
function H.isAmmo(id)
    local it = FS.ask('Item data', 'item', tonumber(id) or FS.game.itemId(id))
    return it ~= nil and it.classId == H.PROJECTILE
end
function H.ammoRoom(id)
    id = tonumber(id) or FS.game.itemId(id)
    local it = id and FS.ask('Item data', 'item', id)
    if not (it and it.classId == H.PROJECTILE) then return nil end
    local kind = it.subclassId
    local stack = (it.stack and it.stack > 0 and it.stack) or H.STACK
    local c = FS.ask('Characters', 'char') or {}
    local room, any = 0, false
    for _, b in pairs(c.bags or {}) do
        if type(b) == 'table' and H.FAMILY[kind] and hasBit(b.family, H.FAMILY[kind]) then
            any = true
            local used = 0
            for _, e in pairs(type(b.items) == 'table' and b.items or {}) do
                used = used + 1
                if FS.game.itemId(e.item) == id then room = room + math.max(0, stack - (e.count or 1)) end
            end
            room = room + math.max(0, (b.size or 0) - used) * stack
        end
    end
    return any and room or nil
end
H:answer('isAmmo', H.isAmmo)
H:answer('ammoRoom', H.ammoRoom)

H:answer('stock', function(key)
    local out = {}
    local id, full = H.buyAmmo(key)                                                        -- FIGHT-15a
    if id then
        -- FIGHT-17e (11-30 later: "had me get arrows but when i open it it goes blank": 113 short of a 1200 quiver, the
        -- seller's lots are 200, so nothing could be bought): a vendor stop only for a whole lot (the seller's read lot,
        -- else his rule's 200)
        local v = FS.ask('World', 'vendorPrice', tostring(id))
        local lot = (v and tonumber(v.lot) and v.lot > 1) and v.lot or H.STACK
        out[#out + 1] = {item = id, bags = full, get = {'bank', 'vendor'}, urgency = 'soon', lot = lot,
                         why = 'Ammo: the quiver or pouch full, else ' .. H.FULL .. ' (FIGHT-15..18)'}
    end
    if not key or key == FS.game.me() then
        local food, shared, held = H.petFood()
        if food and not shared and not held then                                            -- FIGHT-31a: none held
            out[#out + 1] = {item = food, bags = H.PET_BUY, get = {'bank', 'vendor'}, urgency = 'soon',
                             why = 'A few of the food your pet eats: you hold none (FIGHT-31a)'}
        end
    end
    return out
end)

-- FIGHT-30..33: the pet's food. Its diet is read from the game (GetPetFoodTypes), else known by its family (Q-SPELL-12).
-- One stack, one kind: the food held most that fills the pet while over half a stack, else the cheapest vendor food that
-- fills it; a food counts only up to 10 levels under the pet, full within 5 (FIGHT-32). When her own food fills the pet,
-- that one stack is both.
H.KIND = {Meat = 1, Fish = 2, Cheese = 3, Bread = 4, Fungus = 5, Fruit = 6, ['Raw Meat'] = 1, ['Raw Fish'] = 2}
H.FAMILY_DIET = {Wolf = {1}, Cat = {1, 2}, Spider = {1}, Bear = {1, 2, 3, 4, 5, 6}, Boar = {1, 2, 3, 4, 5, 6},
    Crocolisk = {1, 2}, ['Carrion Bird'] = {1, 2}, Crab = {2, 4, 5, 6}, Gorilla = {5, 6}, Raptor = {1},
    Tallstrider = {3, 5, 6}, Scorpid = {1}, Turtle = {2, 5, 6}, Bat = {5, 6}, Hyena = {1, 6}, Owl = {1},
    ['Wind Serpent'] = {2, 3, 4}}
H.PET_FULL = 5
function H.diet()
    local s = H:charSaved()
    local pet = s and s.pet
    if not pet then return nil end
    local out, any = {}, false
    for _, v in ipairs(pet.diet or {}) do local n = H.KIND[v]; if n then out[n], any = true, true end end
    if not any then for _, n in ipairs(H.FAMILY_DIET[pet.family or ''] or {}) do out[n], any = true, true end end
    return any and out or nil, pet.level
end
function H.fills(id)
    local diet, plv = H.diet()
    local f = diet and (FS.ask('World', 'petFood') or {})[tonumber(id) or -1]
    return f ~= nil and diet[f[1]] == true and (f[2] or 0) >= (plv or 1) - H.PET_FULL
end
-- FIGHT-31a (12-02, his raptor: "yes, i think even the spider meat i was feeding it for a while too, and i dont' really
-- feed my pet that much to be honest so proabably don't need a full stack?"): every food in his bags that fills the pet,
-- looted meat too, is its food and stays in the bags; a vendor's is bought only when he holds none, H.PET_BUY of it
H.PET_BUY = 5
H.PET_STACK = 20             -- FIGHT-31b: a stack when the item's own size is not loaded yet
function H.heldPetFoods()
    local seen, held = {}, {}
    local c = FS.ask('Characters', 'char') or {}
    for _, b in pairs(c.bags or {}) do
        for _, e in pairs(type(b) == 'table' and type(b.items) == 'table' and b.items or {}) do
            local id = FS.game.itemId(e.item)
            if id then
                if seen[id] == nil then seen[id] = H.fills(id) end
                if seen[id] then held[id] = (held[id] or 0) + (e.count or 1) end
            end
        end
    end
    return held
end
-- The pet's food: (id, shared with his own food, held). His own food when it fills the pet (one stack is both), else the
-- most held that fills it, else the cheapest vendor food that fills it (FIGHT-33).
function H.petFood()
    if (FS.ask('Characters', 'me') or {}).class ~= 'HUNTER' or not H.diet() then return nil end
    for _, st in ipairs(FS.ask('Supplies', 'stock') or {}) do
        if st.kind == 'food' and H.fills(st.item) then return st.item, true end           -- one stack is both
    end
    local best, most
    for id, n in pairs(H.heldPetFoods()) do                                                -- FIGHT-31a
        if not most or n > most or (n == most and id < best) then best, most = id, n end
    end
    if best then return best, false, true end
    -- FIGHT-33: the cheapest to buy, by what a vendor asks him (World's price, his measured vendor discount in it); only
    -- when World prices none of them, by what a vendor pays for it (the item's sell price) as before
    local cheap, price, cheapSold, sold
    for _, id in ipairs(FS.ask('World', 'foodSold') or {}) do
        if H.fills(id) then
            local v = FS.ask('World', 'vendorPrice', id)
            local unit = v and tonumber(v.unit)
            if unit and unit > 0 and (not price or unit < price) then cheap, price = id, unit end
            local it = FS.ask('Item data', 'item', id)
            if it and (not sold or (it.sellPrice or 0) < sold) then cheapSold, sold = id, it.sellPrice or 0 end
        end
    end
    return cheap or cheapSold
end

H:answer('fills', function(id) return H.fills(id) end)
H:answer('pet', function() local s = H:charSaved(); return s and s.pet end)
H:answer('claims', function(key)
    local c = FS.ask('Characters', 'char', key) or {}
    local out = {}
    local ammo = c.equipped and c.equipped[0]
    if ammo then out[#out + 1] = {item = ammo.item, where = 'any', never = {'sell', 'mail', 'bank'}, why = 'The ammo in use (FIGHT-19)'} end
    local buy = H.buyAmmo(key)                                                             -- FIGHT-15a
    if buy then out[#out + 1] = {item = buy, where = 'bags', never = {'sell', 'mail', 'bank'}, why = 'The ammo you buy (FIGHT-16, 19)'} end
    if not key or key == FS.game.me() then
        -- FIGHT-19: the best kind held, every copy, rides in the bags (the bank's comes out), never sold, banked or mailed
        local a = H.ammoState()
        if a and a.best and tostring(a.best) ~= tostring(buy) and a.best ~= a.slotted then
            out[#out + 1] = {item = a.best, where = 'bags', never = {'sell', 'mail', 'bank'}, why = 'The best ammo you hold (FIGHT-19)'}
        end
        -- FIGHT-31b (12-13, "lenna just sent a debug, you are keeping too many different kinds of pet food for her in her bags, she only needs 1 food..."): one kind, one stack. Her own food that fills the pet
        -- is both (Supplies keeps it, nothing more here); else the kind she holds most, a stack in the bags (more of it
        -- waits in the bank); every other food it eats goes the other rules' way (was FIGHT-31a: all of them kept)
        local food, shared, held = H.petFood()
        if food and not shared and held then
            local it = FS.ask('Item data', 'item', tonumber(food) or FS.game.itemId(food))
            local stack = (it and it.stack and it.stack > 0 and it.stack) or H.PET_STACK
            out[#out + 1] = {item = food, where = 'bags', count = stack, never = {'sell', 'mail'},
                             why = 'Your pet\'s food: one kind, one stack (FIGHT-31b)'}
        end
    end
    return out
end)

------------------------------------------------------------------------------------------- weaker and better
-- FIGHT-21, 21a (11-15: "weaker arrows or ammo shot should be vendored or destroyed if they can't be vendored"; 11-24, her
-- Sharp Arrows banked "for the house" while they filled her quiver): ammo weaker than the slot's goes to a vendor, his
-- wish beating any other way out, the house's included (Selling leaves it to this module); one no vendor buys and the house
-- has no price for is destroyed in a town, a stack a press (the Quick button, his click).
local function vendorPays(item) return (FS.ask('House prices', 'vendorPrice', tostring(item)) or 0) > 0 end
function H.weakerAmmo(item)
    local a = H.ammoState()
    return a ~= nil and a.weaker[tostring(item)] == true and vendorPays(item)
end
H:answer('weakerAmmo', function(item) return H.weakerAmmo(item) end)
-- FIGHT-21b (11-30 later: "why isn't the addon deleting old arrows taht can't be vendored": Farstride's 559 Rough Arrows,
-- weaker than the Sharp Arrows in his slot, no vendor price, were "Waits in the bank: it is not field kit" and the destroy
-- row came only in a town; with the realm's price feed a 1c listing of them held it back): weaker ammo no vendor buys is
-- destroyed wherever he is, a stack a press, never banked; the house is no way out for it (his words: "destroyed if they
-- can't be vendored").
function H.deadAmmo(item)
    local a = H.ammoState()
    item = tostring(item)
    return a ~= nil and a.weaker[item] == true and not vendorPays(item)
end
-- Bags' way out for a stack nothing claims (BAG-02): weaker ammo to a vendor, or destroyed (FIGHT-21b).
H:answer('sells', function(st)
    if type(st) ~= 'table' or (st.place and st.place ~= 'bags') or not st.item then return nil end
    if H.deadAmmo(st.item) then
        return {fate = 'destroy', rule = 'FIGHT-21b', why = 'Weaker than the ammo in your slot, and no vendor buys it: destroyed (FIGHT-21)'}
    end
    if not H.weakerAmmo(st.item) then return nil end
    local price = FS.ask('House prices', 'vendorPrice', tostring(st.item)) or 0
    return {fate = 'vendor', rule = 'FIGHT-21a', value = price * (st.count or 1),
            why = "Weaker than the ammo in your slot: a vendor takes it (FIGHT-21, 21a)"}
end)

local destroying
function H.rows()
    local a = H.ammoState()                       -- FIGHT-15: anyone with a bow, gun or crossbow
    -- FIGHT-20: "Put X in your ammo slot", the Quick button's (a use of the bag stack puts it in the slot, Q-SEC-12)
    local s = a and a.better and biggest(a.stacks[a.better])
    if s then
        local name = nameOf(a.better)
        H:need('ammoSlot', {words = 'Put ' .. name .. ' in your ammo slot', quick = true, urgency = 'now',
                            why = name .. ' is better than what your ammo slot holds (FIGHT-20)',
                            act = {type = 'item', item = 'item:' .. tostring(FS.game.itemId(a.better))}})   -- OTHER-19 (12-02): by its item, never a bag slot a clean-up can move another item into
    else
        H:drop('ammoSlot')
    end
    -- FIGHT-21, 21b: the weaker kind no vendor buys and the house has no price for, wherever he is
    destroying = nil
    if a then
        local keys = {}
        for k in pairs(a.weaker) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do
            if H.deadAmmo(k) then
                local st = biggest(a.stacks[k])
                if st then destroying = {bag = st.bag, slot = st.slot, item = k, count = st.count}; break end
            end
        end
    end
    if destroying then
        H:need('destroyAmmo', {words = 'Destroy ' .. nameOf(destroying.item) .. (destroying.count > 1 and (' x' .. destroying.count) or ''),
                               quick = true, urgency = 'now',
                               why = 'Weaker than the ammo in your slot, and no vendor buys it (FIGHT-21)'})
    else
        H:drop('destroyAmmo')
    end
    -- FIGHT-18a (11-16: "with 1 stack left of ammo do the same thing we do with rogues and turn the action button border
    -- red"): out of a town, down to one stack (the game's stack size; Q-ITEM-25: no guess), the row leads, naming the nearest
    -- seller. FIELD-02's one exception to "no supply line in the field". FIGHT-17a: one stack is all a non-hunter carries
    -- when that is his full: warned at a quarter of it (ours).
    -- FIGHT-18d (11-30: "dude, level 2, enough with the god dam arrows"; his pick: "never below level 10; just top up
    -- when you pass a vendor"): no red row before level 10, for any character
    local low
    if a and a.stack and FS.ask('Travel', 'inTown') == false and (me().level or 1) >= H.ALERT_LEVEL then
        local _, full = H.ammo()
        low = (not isHunter() and full == a.stack) and math.floor(a.stack / 4) or a.stack
        if a.bagsUsable > low then low = nil end
        -- FIGHT-18b (11-29, a new hunter with its starting stack and no copper: "not sure if you wanna just skip it if i
        -- have no money"): no row while his gold cannot buy one of the seller's lots (its price known); it comes back
        -- once it can
        local v = low and a.buy and FS.ask('World', 'vendorPrice', tostring(a.buy))
        if v and v.unit and FS.game.money() < v.unit * math.max(1, v.lot or 1) then low = nil end
    end
    if low then
        local seller = H.nearestSeller(a.buy)
        H:need('ammoLow', {words = low < a.stack and 'Ammo running low' or 'Ammo: 1 stack left', urgency = 'now',
                           place = seller and {map = seller.map, x = seller.x, y = seller.y, name = seller.name, npc = seller.id} or nil,
                           why = string.format('%d %s left: %s sells more (FIGHT-18a)', a.bagsUsable, H.WORD[a.kind] or 'ammo',
                               seller and tostring(seller.name) or 'a vendor')})
    else
        H:drop('ammoLow')
    end
end
-- The nearest vendor of his side that sells it (met first, then the guide's), as Travel measures.
function H.nearestSeller(item)
    if not item then return nil end
    local side = FS.game.side()
    local best, bestYd
    for _, npc in ipairs(FS.ask('World', 'vendorsOf', item) or {}) do
        local n = FS.ask('World', 'npc', npc)
        if n and n.map and (not n.side or n.side == 'AH' or tostring(n.side):find(side or '', 1, true)) then
            local yd = FS.ask('Travel', 'yards', n)
            if yd and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
        end
    end
    return best
end
-- His press on "Destroy X": the stack goes in his click (Q-SEC-08).
H:listen('Director.pressed', function(owner, key)
    -- FIGHT-18c (11-29, the new hunter at Uualia Suncrest pressed "Ammo: 1 stack left" and nothing was bought): at an
    -- open vendor the ammo row's press buys there
    if owner == 'Hunter' and key == 'ammoLow' then H:announce('buyHere'); return end
    if owner ~= 'Hunter' or key ~= 'destroyAmmo' or not destroying then return end
    local d = destroying
    local s = FS.game.slotItem(d.bag, d.slot)
    if not s or s.item ~= d.item then return end
    if FS.game.destroySlot(d.bag, d.slot) then
        FS.game.say('Destroyed ' .. nameOf(d.item) .. ': weaker than your ammo slot\'s, and no vendor buys it.')
    end
end)
-- FIGHT-15a: Gear plans again on no ammo move (each shot is one, OTHER-11 stutter), so the waiting piece's word comes
-- from here: when its ammo arrives (or runs out) Gear's Put on row is looked at again
local function fresh()
    cache = nil
    H.rows()
    local nxt = H.nextRanged()
    local was = nxt and told[tostring(nxt)]
    if was ~= nil and (waits(nxt) ~= nil) ~= was then H:announce('ammoWait') end
end
for _, e in ipairs({'Characters.bags', 'Characters.bank', 'Characters.equipped', 'Characters.levelUp', 'Core.ready'}) do
    H:listen(e, fresh)
end
H:listen('Travel.changed', function() FS.queue(H, 'rows', fresh, true) end)                     -- OTHER-11v

H:listen('UNIT_PET', function(unit) if unit == 'player' then H:after(0.5, H.readPet, 'pet') end end)
H:listen('PET_BAR_UPDATE', H.readPet)
H:listen('Core.ready', function() H:after(2, H.readPet, 'pet') end)
H:answer('debug', function()
    local a = H.ammoState()
    if not a then return {ammo = 'no ranged weapon'} end
    local weaker = {}
    for k in pairs(a.weaker) do weaker[#weaker + 1] = k end
    table.sort(weaker)
    local nxt = H.nextRanged()
    return {kind = a.kind, buy = a.buy, slotted = a.slotted, best = a.best, better = a.better, weaker = weaker,
            bagsUsable = a.bagsUsable, stack = a.stack, nextRanged = nxt,
            waitsForAmmo = nxt and H.waitsForAmmo(nxt) or nil, buying = (H.buyAmmo())}           -- FIGHT-15a
end)
