-- Crate: Merchant's Favor (RULES.md CRATE-01..24, MONEY-06).
--   * Every Favor item is kept, all held: never sold, vendored, disenchanted, mailed or destroyed
--     (CRATE-02, known by name, CRATE-03). Sealed crates wait in the bank (CRATE-15); at 5 or more,
--     they come out of a real bank and To do sends him to Marcy Baker, Three Corners (Horde: Durotar
--     Supply), to be turned in 5 at a time; the camp's own bank only on a day its banker was seen
--     (CRATE-16, CRATE-17, DATA-08b).
--   * A Waylaid Crate held is filled with its cheapest bundle (CRATE-10, 11): the bundle's materials
--     join the needs at the Favor step of the money list (CRATE-04, 12), and once crate and bundle are
--     in the bags the big button uses the crate (CRATE-13, 14). Each crate's bundle list is its tooltip's
--     (Q-ITEM-15, `item[crate].bundles`), else the table below (his crates as the old addon read them).
--   * The Favor table and who may open a crate (CRATE-08, 09).
--   * Buying crates at the house (CRATE-06 with CRATE-05, 07, 23, 24): the character playing buys the
--     crates it can open, best Favor per gold first, each together with what fills it, at most 15% over
--     usual, with the gold the money list leaves at its Favor step; never a trip of its own; a greyed
--     line at the house when none can be bought.
--   * The Favor each character holds and its Commerce Authority standing (CRATE-18: Game/ExecItems.lua
--     reads them into the `favor` fact) and what a vendor asks in Favor (`favorCost`, CRATE-22), for the
--     Favor recipes (Rules/Recipes.lua, CRATE-19, CRATE-20) and the tooltip.
local _, NS = ...
local U = NS.U
local C = {}
NS.Crate = C

-- CRATE-22, Q-VEND-05: what a vendor asks in Merchant's Favor, by npc: {[item key] = {favor = n, recipe =
-- true when it is a recipe}} (Game/ExecItems.lua reads it when the vendor opens). The `favor` fact (per
-- character, a core kind) is {amount, standing (4 Neutral .. 8 Exalted), faction} (CRATE-18).
NS.Store.KINDS.favorCost = 'npc id'

C.RANGE = {248640, 248800}  -- Q-ITEM-15: Forever's crate ids sit here
C.TURN_IN = 5               -- CRATE-16: turned in 5 at a time
C.CUT = 0.05                -- the house's cut, for what a held bundle would sell for (CRATE-11)
C.OVER = 1.15               -- CRATE-06: a good price is at most 15% over its normal price (ours, adjustable)
C.KEY = 'crate:'            -- a crate buy's want: no stack is claimed by it, and no other area answers it
C.CURRENCY = "Merchant's Favor"
-- CRATE-18, Q-EVT-16: the Commerce Authority, by faction's name for it.
C.FACTIONS = {['Azeroth Commerce Authority'] = true, ['Durotar Supply and Logistics'] = true}
C.STANDING_NAME = {[1] = 'Hated', [2] = 'Hostile', [3] = 'Unfriendly', [4] = 'Neutral', [5] = 'Friendly',
    [6] = 'Honored', [7] = 'Revered', [8] = 'Exalted'}
-- CRATE-20: a Favor recipe's standing by its price's place among its vendor's recipe prices: the cheapest
-- open to all, the next at Friendly, the dearer at Honored (ours, inferred; Q-OTHER-13).
C.TIER_STANDING = {4, 5, 6}
-- CRATE-10, Q-ITEM-15: each crate's bundles ({item, qty, name}) as his game's tooltips listed them (the old
-- addon's crateBundles, 11-15), the names resolved to item ids; a tooltip read with every item resolved wins.
C.BUNDLES = {
    [248682] = {{2447, 20, 'Peacebloom'}, {765, 20, 'Silverleaf'}, {2449, 10, 'Earthroot'}, {785, 10, 'Mageroyal'}, {2450, 10, 'Briarthorn'}},
    [248683] = {{2770, 20, 'Copper Ore'}, {2771, 20, 'Tin Ore'}},
    [248684] = {{2589, 40, 'Linen Cloth'}, {2318, 20, 'Light Leather'}},
    [248685] = {{10940, 20, 'Strange Dust'}, {10939, 4, 'Greater Magic Essence'}, {10978, 6, 'Small Glimmering Shard'}, {11084, 2, 'Large Glimmering Shard'}},
    [248686] = {{3820, 10, 'Stranglekelp'}, {2453, 10, 'Bruiseweed'}, {3355, 10, 'Wild Steelbloom'}, {3369, 10, 'Grave Moss'}, {3356, 10, 'Kingsblood'}},
    [248687] = {{2775, 10, 'Silver Ore'}, {2772, 20, 'Iron Ore'}},
    [248688] = {{2592, 20, 'Wool Cloth'}, {4306, 40, 'Silk Cloth'}, {2319, 20, 'Medium Leather'}},
    [248689] = {{11083, 20, 'Soul Dust'}, {11082, 4, 'Greater Astral Essence'}, {11138, 6, 'Small Glowing Shard'}, {11139, 2, 'Large Glowing Shard'}},
    [248690] = {{3357, 20, 'Liferoot'}, {3818, 10, 'Fadeleaf'}, {3821, 10, 'Goldthorn'}, {3358, 10, "Khadgar's Whisker"}},
    [248691] = {{3819, 10, 'Wintersbite'}, {4625, 10, 'Firebloom'}, {8831, 20, 'Purple Lotus'}, {8836, 10, "Arthas' Tears"}},
    [248692] = {{2776, 10, 'Gold Ore'}, {3858, 20, 'Mithril Ore'}},
    [248693] = {{4338, 40, 'Mageweave Cloth'}, {4234, 20, 'Heavy Leather'}},
    [248694] = {{11137, 20, 'Vision Dust'}, {11135, 4, 'Greater Mystic Essence'}, {11177, 6, 'Small Radiant Shard'}, {11178, 2, 'Large Radiant Shard'}},
    [248695] = {{13464, 10, 'Golden Sansam'}, {8838, 20, 'Sungrass'}, {8839, 10, 'Blindweed'}, {8845, 10, 'Ghost Mushroom'}, {8846, 10, 'Gromsblood'}},
    [248696] = {{13463, 20, 'Dreamfoil'}, {13465, 20, 'Mountain Silversage'}, {13466, 20, 'Plaguebloom'}, {13467, 20, 'Icecap'}},
    [248697] = {{7911, 10, 'Truesilver Ore'}, {10620, 20, 'Thorium Ore'}, {11370, 20, 'Dark Iron Ore'}},
    [248698] = {{14047, 40, 'Runecloth'}, {4304, 20, 'Thick Leather'}, {8170, 20, 'Rugged Leather'}},
    [248699] = {{11176, 20, 'Dream Dust'}, {11175, 4, 'Greater Nether Essence'}, {14343, 6, 'Small Brilliant Shard'}, {14344, 2, 'Large Brilliant Shard'}},
    [248702] = {{4231, 2, 'Cured Light Hide'}, {2996, 20, 'Bolt of Linen Cloth'}},
    [248703] = {{2840, 20, 'Copper Bar'}, {3576, 20, 'Tin Bar'}, {2841, 10, 'Bronze Bar'}},
    [248704] = {{4359, 16, 'Handful of Copper Bolts'}, {4361, 16, 'Copper Tube'}, {4363, 4, 'Copper Modulator'}},
    [248705] = {{2997, 6, 'Bolt of Woolen Cloth'}, {4305, 10, 'Bolt of Silk Cloth'}, {4233, 2, 'Cured Medium Hide'}},
    [248706] = {{2842, 10, 'Silver Bar'}, {3575, 20, 'Iron Bar'}},
    [248707] = {{4371, 8, 'Bronze Tube'}, {4375, 7, 'Whirring Bronze Gizmo'}, {4382, 4, 'Bronze Framework'}, {10558, 45, 'Gold Power Core'}},
    [248708] = {{4339, 8, 'Bolt of Mageweave'}, {4236, 2, 'Cured Heavy Hide'}},
    [248709] = {{3860, 20, 'Mithril Bar'}, {3859, 15, 'Steel Bar'}, {3577, 10, 'Gold Bar'}},
    [248710] = {{4387, 8, 'Iron Strut'}, {10559, 5, 'Mithril Tube'}, {10560, 12, 'Unstable Trigger'}, {10561, 5, 'Mithril Casing'}},
    [248711] = {{14048, 8, 'Bolt of Runecloth'}, {8172, 2, 'Cured Thick Hide'}},
    [248712] = {{11371, 2, 'Dark Iron Bar'}, {6037, 10, 'Truesilver Bar'}, {12359, 20, 'Thorium Bar'}},
    [248713] = {{15994, 5, 'Thorium Widget'}, {18631, 5, 'Truesilver Transformer'}, {16000, 2, 'Thorium Tube'}},
}
-- CRATE-08, CRATE-09: Favor a crate pays (white, green doubles) and the level that opens it. Artisan's from the
-- game (11-17: "White Quality (Raw Materials): 20 Merchant's Favor; Green Quality (Crafted Goods): 40").
C.TIERS = {
    Apprentice = {favor = 5, level = 10},
    Journeyman = {favor = 10, level = 10},
    Expert = {favor = 15, level = 20},
    Artisan = {favor = 20, level = 35},              -- 11-17, from the game: white 20, green 40
}
-- CRATE-16, Q-OTHER-13: where the crates are turned in, by faction. Three Corners is in west Redridge
-- (map 1433, about 9.6, 71.0); the Horde's is outside the Crossroads.
C.COMMERCE = {
    Alliance = {zone = 'Redridge Mountains', sub = 'Three Corners', who = 'Marcy Baker',
        where = 'Marcy Baker, at the Azeroth Commerce Authority, Three Corners (west Redridge)', place = 'Three Corners'},
    Horde = {zone = 'The Barrens', who = 'Durotar Supply and Logistics',
        where = 'Durotar Supply and Logistics, outside the Crossroads (the Barrens)', place = 'Durotar Supply'},
}

local function id(item) return U.itemId(item) or 0 end

---------------------------------------------------------------------------------------------------
-- What a Favor item is: 'waylaid' (to fill), 'sealed' (to turn in), 'other' (writs, labels,
-- receipts, containers), or nil. Known by name (CRATE-03, Lib's list). A "Sealed ... Crate" that
-- opens and is not one of Forever's ids (a fishing crate) is kept but never counted for a turn-in.
function C.kind(ctx, item)
    local i = ctx:info(item)
    if not i or not i.name or not ctx:isFavorItem(item) then return nil end
    local n = id(item)
    local forever = n >= C.RANGE[1] and n <= C.RANGE[2]
    if i.name:find('^Waylaid Crate') then return 'waylaid' end
    if i.name:find('Writ') then return 'other' end                  -- CRATE-02a: a sealed writ is no crate to turn in
    if (i.name:find('^Sealed ')or i.name:find('^Notarized Shipping Container'))
            and (forever or not ctx:flags(item).open) then return 'sealed' end
    return 'other'
end

function C.tier(name)
    for t in pairs(C.TIERS) do
        if tostring(name or ''):find(t, 1, true) then return t end
    end
end

-- CRATE-09: Favor a crate pays: the tier's, doubled for a green one; nil when unknown.
function C.favor(name, quality)
    local t = C.tier(name)
    local f = t and C.TIERS[t].favor
    if not f then return nil end
    return f * (((quality or 1) >= 2) and 2 or 1)
end

-- CRATE-08: the level that opens a crate: its own level when it says one, else its tier's.
function C.openLevel(name, req)
    if tonumber(req) and tonumber(req) > 1 then return tonumber(req) end
    local t = C.tier(name)
    return t and C.TIERS[t].level or nil
end

-- A crate's bundles (Q-ITEM-15): {{item, qty, name}}. Its tooltip's list when every name there resolved
-- to an item; else his crates' table (C.BUNDLES); else what the tooltip did resolve.
function C.bundles(ctx, item)
    local b = ctx:flags(item).bundles
    local out, whole = {}, type(b) == 'table' and #b > 0
    for _, e in ipairs(type(b) == 'table' and b or {}) do
        if e.item and (tonumber(e.qty) or 0) > 0 then
            out[#out + 1] = {item = tostring(e.item), qty = tonumber(e.qty), name = e.name}
        else
            whole = false
        end
    end
    if whole then return out end
    local t = C.BUNDLES[id(item)]
    if not t then return out end
    local list = {}
    for _, e in ipairs(t) do
        local key = tostring(e[1])
        local i = ctx:info(key)
        list[#list + 1] = {item = key, qty = e[2], name = i and i.name or e[3]}
    end
    return list
end

-- CRATE-11: a bundle's cost: what is held counts at what it would sell for (the house's usual less
-- its cut, or a vendor, whichever pays more); the rest at the cheapest buy (an unlimited vendor, else
-- the house's usual). nil when the rest has no price (never chosen on a guess). `held`: how many of it
-- count as held (default: all this character holds).
function C.bundleCost(ctx, b, held)
    local qty = tonumber(b.qty)
    held = math.min(held or ctx:held(b.item), qty)
    local u = ctx:usual(b.item)
    local sale = math.max(ctx:vendorPrice(b.item), u and math.floor(u * (1 - C.CUT)) or 0)
    local cost = held * sale
    if held < qty then
        local buy = ctx:vendorBuyPrice(b.item) or u
        if not buy then return nil end
        cost = cost + (qty - held) * buy
    end
    return cost
end

-- The cheapest bundle of a crate, {item, qty, name, cost}, or nil. `spareOf(item)`: how many of a
-- material count as held (CRATE-12: only what no plan needs), default all held.
function C.cheapest(ctx, item, spareOf)
    local best
    for _, b in ipairs(C.bundles(ctx, item)) do
        local c = C.bundleCost(ctx, b, spareOf and spareOf(b.item) or nil)
        if c and (not best or c < best.cost) then
            best = {item = tostring(b.item), qty = tonumber(b.qty), name = b.name or ctx:name(b.item), cost = c}
        end
    end
    return best
end

-- CRATE-06 (11-17, asked: "Normal price"): a crate's price is the feed's normal one (crates trade well over their
-- 7-day low: Apprentice Herbs low 5s, yesterday 9s, so the low found none), else the usual (DATA-03).
function C.price(ctx, item)
    local p = ctx:price(item)
    local n = p and tonumber(p.normal)
    if n and n > 0 then return n end
    return ctx:usual(item)
end

-- CRATE-07, for the house's buys: gold per Favor of a crate at its price (C.price) with its cheapest
-- bundle; nil when either is unknown.
function C.perFavor(ctx, item)
    local i = ctx:info(item)
    local f = i and C.favor(i.name, i.quality)
    local u = C.price(ctx, item)
    local b = C.cheapest(ctx, item)
    if not (f and u and b) then return nil end
    return (u + b.cost) / f
end

---------------------------------------------------------------------------------------------------
-- Where the crates go in.

function C.spot(ctx) return C.COMMERCE[ctx:me().faction or ''] or C.COMMERCE.Alliance end

-- The Favor vendor recorded in the turn-in's zone (a vendor selling for Favor, Q-VEND-01): the npc and
-- its record. Marcy Baker herself opens no vendor window.
function C.favorVendor(ctx)
    local s = C.spot(ctx)
    for _, npc in ipairs(ctx:fact('vendorsIn', s.zone) or {}) do
        local v = ctx:fact('vendor', npc)
        for _, it in U.spairs(v and v.items or {}) do
            if type(it) == 'table' and it.favor then return npc, v end
        end
    end
end

-- CRATE-17: "at the Commerce Authority" is within 200 yd of the Favor vendor (ours). A rule sees no
-- position, so the subzone stands for it: the Favor vendor's recorded subzone, else Three Corners.
function C.atCommerce(ctx)
    local w = ctx:where()
    if w.instance or not w.zone then return false end
    local _, v = C.favorVendor(ctx)
    local p = v and v.place
    if p and p.sub and p.sub ~= '' then return w.zone == p.zone and w.sub == p.sub end
    local s = C.spot(ctx)
    return s.sub ~= nil and w.zone == s.zone and w.sub == s.sub
end

-- This character's Favor items: {[item] = {kind, count}} and the items in order.
function C.held(ctx)
    local by, order = {}, {}
    for _, h in ipairs(ctx:stacks()) do
        if h.place ~= 'worn' then
            local k = C.kind(ctx, h.item)
            if k then
                if not by[h.item] then by[h.item] = {kind = k, count = 0}; order[#order + 1] = h.item end
                by[h.item].count = by[h.item].count + (h.count or 1)
            end
        end
    end
    table.sort(order)
    return by, order
end

function C.sealed(ctx)
    local by, order = C.held(ctx)
    local n = 0
    for _, item in ipairs(order) do if by[item].kind == 'sealed' then n = n + by[item].count end end
    return n
end

-- The sealed crates in the bags only.
function C.sealedInBags(ctx)
    local n = 0
    for _, h in ipairs(ctx:stacks('bags')) do
        if C.kind(ctx, h.item) == 'sealed' then n = n + (h.count or 1) end
    end
    return n
end

-- DATA-08b, CRATE-16 (11-17): the camp's banker comes and goes (a mailbox on other days); its bank counts
-- only on the day it was seen there, by him or the others sharing.
function C.campBank(ctx)
    for _, p in ipairs(ctx:fact('place', 'bank') or {}) do
        if NS.Know.campPlace(p) and NS.Know.placeToday(p, ctx.now) then return true end
    end
    return false
end

-- Each Waylaid Crate held, by item: {n, open (the level it opens at, when above his), bundle (the
-- cheapest), ready (how many of them the bundles held can fill now)}.
function C.fills(ctx)
    local by, order = C.held(ctx)
    local out = {}
    for _, item in ipairs(order) do
        local e = by[item]
        if e.kind == 'waylaid' then
            local i = ctx:info(item)
            local f = {n = e.count, ready = 0, favor = C.favor(i.name, i.quality)}
            local lvl = C.openLevel(i.name, i.req)
            if lvl and ctx:level() < lvl then
                f.open = lvl
            else
                f.bundle = C.cheapest(ctx, item)
                if f.bundle then f.ready = math.min(e.count, math.floor(ctx:held(f.bundle.item) / f.bundle.qty)) end
            end
            out[item] = f
        end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- Merchant's Favor: what a character holds and what vendors ask (CRATE-18, CRATE-20, CRATE-22).

-- CRATE-18: this character's Favor and Commerce Authority standing as last read ({amount, standing}),
-- or nil when never read (never a guess).
function C.favorOf(ctx) return ctx:mine('favor') end

-- CRATE-20: the standing a Favor recipe asks, from where its price sits among its vendor's recipe prices
-- (`costs` is that vendor's favorCost fact). nil for what is no recipe, or not priced in Favor there.
-- OTHER-14 (11-27, his stutter report): a vendor's price tiers read once a costs table, not for each recipe asked.
local tiersOf = setmetatable({}, {__mode = 'k'})
function C.standingFor(costs, item)
    local mine = type(costs) == 'table' and costs[tostring(item)]
    if type(mine) ~= 'table' or not mine.recipe or not mine.favor then return nil end
    local tiers = tiersOf[costs]
    if not tiers then
        local seen = {}
        tiers = {}
        for _, x in pairs(costs) do
            if type(x) == 'table' and x.recipe and x.favor and not seen[x.favor] then
                seen[x.favor] = true
                tiers[#tiers + 1] = x.favor
            end
        end
        table.sort(tiers)
        tiersOf[costs] = tiers
    end
    local idx = 1
    for i, v in ipairs(tiers) do if v == mine.favor then idx = i end end
    return C.TIER_STANDING[math.min(idx, #C.TIER_STANDING)]
end

-- CRATE-22: who sells an item for Merchant's Favor, cheapest first: {{npc, name, place, favor, standing}}.
-- `costsOf(npc)` and `vendorOf(npc)` read the facts; `npcs` lists the vendors whose Favor prices are known.
function C.favorSellers(npcs, costsOf, vendorOf, item)
    local out = {}
    for _, npc in ipairs(npcs or {}) do
        local costs = costsOf(npc)
        local x = type(costs) == 'table' and costs[tostring(item)]
        if type(x) == 'table' and x.favor then
            local v = vendorOf(npc)
            out[#out + 1] = {npc = npc, name = v and v.name, place = v and v.place, favor = x.favor,
                standing = C.standingFor(costs, item)}
        end
    end
    table.sort(out, function(a, b)
        if a.favor ~= b.favor then return a.favor < b.favor end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end
function C.favorOffers(ctx, item)
    return C.favorSellers(ctx:keys('favorCost'), function(npc) return ctx:fact('favorCost', npc) end,
        function(npc) return ctx:fact('vendor', npc) end, item)
end

---------------------------------------------------------------------------------------------------
-- Buying crates at the house (CRATE-05, CRATE-06, CRATE-07, CRATE-23, CRATE-24; MONEY-06).

local function tick() NS.Planner.deepTick() end
local function HR() return NS.HouseRules end
local function money(c) return U.money(c) end

-- CRATE-06: the house's offer for n crates of a kind at a good price: {count, cost, guess, limit}, or nil
-- and why. The house's own check within the hour; else the usual price for what sells there every day
-- (DATA-04), a guess the house checks first when he is there (AH-27; CITY-21: never a trip of its own).
function C.crateOffer(ctx, item, n, cap)
    local H = HR()
    if not H then return nil end
    if ctx:housePassed('buy', item) then return nil, 'passed this visit' end            -- AH-51
    if ctx:houseReset(item) then return nil, 'bought out at the house just now' end      -- AH-18
    local usual = C.price(ctx, item)                                                     -- its normal price
    if not usual then return nil, 'no usual price' end
    local check, age = ctx:houseCheck(item, H.DAY)
    -- CRATE-24: not bought again just after a buy: the house's next look shows what is left
    local rb = (ctx:mine('recentBuys') or {})[tostring(item)]
    if type(rb) == 'table' and not (check and (check.at or 0) > (rb.at or 0)) then return nil, 'bought just now' end
    local limit = H.down(usual * C.OVER)
    if cap then limit = math.min(limit, cap) end                                           -- CRATE-04d: its own cap
    if check then
        local units, cost = H.within(check, limit, n)
        if units <= 0 then return nil, 'none at a good price' end                          -- AH-29, AH-54
        if age <= H.LIVE then return {count = units, cost = cost, limit = limit} end
    end
    if cap then return nil, 'not seen at the house within the hour' end                   -- CRATE-04d: live only
    if ctx:worth(item) <= 0 then return nil, 'no reliable price' end                      -- DATA-04
    return {count = n, cost = usual * n, guess = true, limit = limit}
end

-- How many crates of a kind the house has at a good price: all it showed within the hour, else one.
-- `cap`: at or under a nearly free crate's own price (CRATE-04d).
function C.crateUnits(ctx, item, cap)
    local o = C.crateOffer(ctx, item, 1, cap)
    if not o or o.guess then return o and 1 or 0 end
    local H = HR()
    local check = ctx:houseCheck(item, H.LIVE)
    return (H.within(check, o.limit, math.huge))
end

-- A crate's fill bought at the house (AH-43's limits): {count, cost, guess}, or nil when the house cannot
-- supply all of it (CRATE-05: never an empty crate).
function C.fillOffer(ctx, item, n)
    if n <= 0 then return {count = 0, cost = 0} end
    local H = HR()
    local o = H and H.buyOffer(ctx, item, n)
    if not o or (o.count or 0) < n then return nil end
    return {count = n, cost = o.cost or 0, guess = o.guess}
end

-- The most sets (a crate and its fill) the gold covers, up to n: {k, crate, fill, cost}, or nil.
-- p = {item, bundle = {item, qty}, spare (the bundle's units held spare)}.
-- `free` (CRATE-04d): only sets that stay nearly free, each crate at or under its cap (C.freeCap); the set then
-- carries `cap`, the most the house may pay a crate.
function C.sets(ctx, p, n, gold, free)
    for k = n, 1, -1 do
        local crate, fill, cap
        if free then
            fill = C.fillOffer(ctx, p.bundle.item, math.max(0, k * p.bundle.qty - p.spare))
            cap = C.freeCap(ctx, p, k, fill)
            crate = cap and C.crateOffer(ctx, p.item, k, cap)
            if not (crate and crate.count >= k) then fill = nil end
        else
            crate = C.crateOffer(ctx, p.item, k)
            fill = crate and crate.count >= k and C.fillOffer(ctx, p.bundle.item, math.max(0, k * p.bundle.qty - p.spare))
        end
        if fill and crate.cost + fill.cost <= gold then
            return {k = k, crate = crate, fill = fill, cost = crate.cost + fill.cost, cap = cap}
        end
    end
    return nil
end

-- CRATE-04d (11-20, the fix: a cheap crate counted every crate listed under the usual price as nearly free): the
-- most a crate may cost for k sets to stay nearly free, the turn-in paying back 90% (1 - C.FREE_SHARE) of crate and
-- fill, the fill bought (`fill`, C.fillOffer's) and what is held of it at what it would sell for. nil when even a crate
-- for nothing would not be (11-20: only the Fabrics crates can be: every other fill costs more than the turn-in pays).
function C.freeCap(ctx, p, k, fill)
    if not (fill and p.refund and k and k > 0) then return nil end
    local held = math.min(p.spare or 0, k * p.bundle.qty)
    local heldValue = held > 0 and C.bundleCost(ctx, {item = p.bundle.item, qty = held}, held) or 0
    local cap = math.floor(p.refund / (1 - C.FREE_SHARE) - ((fill.cost or 0) + (heldValue or 0)) / k)
    return cap > 0 and cap or nil
end

-- CRATE-04e (11-20: "we need special attention to crates that when returned only cost 10%... we can't pass on
-- those"): the crate kinds that could be nearly free, for a live search on every visit to the house (Game/House.lua):
-- one this character can open whose cheapest fill costs under 90% of what the turn-in pays. The feed's prices are
-- hours old; such a listing goes fast.
function C.toWatch(ctx)
    local out, level = {}, ctx:level()
    for n = C.RANGE[1], C.RANGE[2] do
        local item = tostring(n)
        local i = ctx:info(item)
        if i and i.name and i.name:find('^Waylaid Crate') then
            local favor = C.favor(i.name, i.quality)
            local lvl = C.openLevel(i.name, i.req)
            local b = favor and lvl and level >= lvl and C.cheapest(ctx, item)
            if b and favor * C.REFUND / (1 - C.FREE_SHARE) - b.cost >= 1 then out[#out + 1] = item end
        end
    end
    return out
end

-- CRATE-11, CRATE-12: what this character holds of each material that no plan of its own needs, less what
-- the crates it holds take: {[item] = n} for the items asked.
local function spareCounts(ctx, reserved)
    local held = {}
    for _, h in ipairs(ctx:stacks()) do
        if h.place ~= 'worn' then held[h.item] = (held[h.item] or 0) + (h.count or 1) end
    end
    -- CRATE-12b (11-19, Ashgrove with 17 Greater Magic Essence in the bank asked to buy 4 more for a crate: any recipe of
    -- his that uses essence made all of it "a plan's"): a plan's share is what his craft plan needs of it, the rest is spare
    local need = {}
    local Pr = NS.Prof
    if Pr and Pr.plan then
        local ok, plan = NS.Planner.pcall(Pr.plan, ctx)
        for _, c in ipairs(ok and plan and plan.crafts or {}) do
            for _, p in ipairs(c.parts or {}) do
                local k = tostring(p.item)
                need[k] = (need[k] or 0) + (tonumber(p.need) or 0)
            end
        end
    end
    local plans = need
    local pb = ctx:mine('planBuys') or {}
    return function(item)
        -- CRATE-11a (11-19, Ashgrove at the house: 4 Greater Magic Essence bought for a crate, again and again, the crate
        -- never: Enchanting uses the essence, so none ever counted spare): what the addon bought to fill a crate is that
        -- crate's, less what the crates held take
        local e = pb[tostring(item)]
        local bought = type(e) == 'table' and e.rule == 'CRATE-06' and math.max(0, (tonumber(e.n) or 0) - (reserved[item] or 0)) or 0
        return math.max(0, bought, (held[item] or 0) - (reserved[item] or 0) - (plans[tostring(item)] or 0))
    end
end
C.spareCounts = spareCounts

-- CRATE-04a: the Favor this character still needs for the recipes worth buying (ready, or within 10 skill), less what it
-- holds and what the crates it holds will pay when turned in. 0 or less: no crate is bought.
-- CRATE-07a (11-20, Ashgrove's turn-ins: 2s 50c for a 5 Favor crate, 15s for a 30: "have you noticed we are actually
-- getting paid when we turn crates in!?"): a sealed crate turned in pays 50c a Favor point, so a crate's cost is less that
C.REFUND = 50
-- CRATE-04d ("anything at ALL that is close to breakeven automatically gets bought as fast as we can buy them at 100% of all
-- the gold"): a crate whose turn-in pays back 90% or more of the crate and its fill is bought, as many as the house has
C.FREE_SHARE = 0.10
C.STOCK_SKILL = 50          -- CRATE-04c: crates under C.CHEAP of usual stock Favor for recipes within 50 skill (ours)
C.CHEAP = 0.80              -- CRATE-04c: "clearly cheaper": a crate under 80% of its usual price (ours)
function C.favorShort(ctx, horizon)
    local RC = NS.Recipes
    if not (RC and RC.favorProfits) then return 0 end
    local need = 0
    for _, x in ipairs(RC.favorProfits(ctx)) do
        local near = x.ready or x.soon or (horizon and x.able and (x.gap or 0) <= horizon)
        if near and ctx:held(x.item) == 0 then need = need + (x.favor or 0) end
    end
    if need <= 0 then return 0 end
    local fav = C.favorOf(ctx)
    local have = fav and fav.amount or 0
    for _, f in pairs(C.fills(ctx)) do have = have + (f.favor or 0) * (f.n or 0) end
    local by = C.held(ctx)
    for item, e in pairs(by) do
        if e.kind == 'sealed' then
            local i = ctx:info(item)
            local fv = i and C.favor(i.name, i.quality)
            if fv then have = have + fv * e.count end
        end
    end
    return need - have
end

-- CRATE-04b (11-19: "spread around who is buying the crates based on not only what amount of favor they need but buy what
-- is selling for the most first"; "2. yes"): of the characters short of Favor (C.favorShort), the one whose short recipes
-- earn the most gold a day buys first: {char, day (copper a day), short}, or nil when none is short. Once a plan.
function C.topShort(ctx)
    local RC = NS.Recipes
    if not (RC and RC.memo and RC.favorProfits) then return nil end
    return RC.memo(ctx, 'favorTopShort', function()
        local best
        for _, char in ipairs(ctx.view:keys('identity')) do
            tick()                                                     -- 11-21 (Ashgrove's stutter report): one a character
            local st = ctx.view:get('settings', char)
            if not (st and st.resting) then
                local c2 = char == ctx.char and ctx or NS.Rules.context(ctx.view, char, ctx.current, ctx.rule, ctx.out)
                local short = C.favorShort(c2)
                if short > 0 then
                    local day = 0
                    for _, x in ipairs(RC.favorProfits(c2)) do
                        if (x.ready or x.soon) and c2:held(x.item) == 0 and x.p.day > day then day = x.p.day end
                    end
                    if not best or day > best.day or (day == best.day and tostring(char) < tostring(best.char)) then
                        best = {char = char, day = day, short = short}
                    end
                end
            end
        end
        return best or false
    end) or nil
end

-- CRATE-05: the crates this character holds are filled first: the gold their fills take at the house and
-- the materials they claim ({[item] = n}).
function C.heldNeeds(ctx)
    local items = {}
    for _, f in U.spairs(C.fills(ctx)) do
        local b = f.bundle
        if b then items[b.item] = (items[b.item] or 0) + f.n * b.qty end
    end
    local gold = 0
    for _, item in ipairs(U.keys(items)) do
        local short = items[item] - ctx:held(item)
        local o = short > 0 and C.fillOffer(ctx, item, short)
        if o then gold = gold + o.cost end
    end
    return gold, items
end

-- CRATE-04 (11-17: Favor #3, half the spare): what the Favor step will take of `gold` (the purse above the floor
-- once training is held), for the plans below it to leave alone: the crates held need their fills, and the
-- character playing buys crates; never more than half.
function C.share(ctx)
    local M, T = NS.Money, NS.Train
    local gold = (M and M.spare and M.spare(ctx) or ctx:money()) - (T and T.trainingHold and T.trainingHold(ctx) or 0)
    return math.floor(math.max(0, gold) * NS.Planner.FAVOR_SHARE)
end
-- UI-46b (11-18: 380-480 ms frames on Ashgrove at every disenchant): never C.picks here: it asks the crafts plan
-- what it needs (E.planMaterials), and this runs inside the crafts plan's walk, which then began again, ~200 deep.
function C.hold(ctx, gold)
    local cap = math.floor(math.max(0, gold or 0) * NS.Planner.FAVOR_SHARE)
    if cap <= 0 then return 0 end
    local need = C.heldNeeds(ctx)
    if need < cap and ctx.current and C.anyToBuy(ctx) then need = cap end
    return math.min(cap, need)
end
-- Whether the house has a crate this character can open, with a price and a fill it could buy (no plan asked).
local anyMemo = setmetatable({}, {__mode = 'k'})
function C.anyToBuy(ctx)
    local m = anyMemo[ctx.view]
    if not m then m = {}; anyMemo[ctx.view] = m end
    if m[ctx.char] ~= nil then return m[ctx.char] end
    local level, found = ctx:level(), false
    for n = C.RANGE[1], C.RANGE[2] do
        local item = tostring(n)
        local i = ctx:info(item)
        if i and i.name and i.name:find('^Waylaid Crate') then
            local lvl = C.openLevel(i.name, i.req)
            if C.favor(i.name, i.quality) and lvl and level >= lvl and C.price(ctx, item) and C.cheapest(ctx, item) then
                found = true
                break
            end
        end
    end
    m[ctx.char] = found
    return found
end

-- CRATE-07 (with CRATE-08, CRATE-11, CRATE-12): the crates this character can open that the house can sell
-- it with their fill, best Favor per gold first: {item, name, favor, bundle, spare, avail, set (one set's
-- cost), per (gold a Favor)}. Also the best crate with a price, bought or not (for CRATE-23's line).
function C.picks(ctx, reserved)
    local out, best = {}, nil
    local level = ctx:level()
    local spareOf = spareCounts(ctx, reserved or {})
    for n = C.RANGE[1], C.RANGE[2] do
        local item = tostring(n)
        local i = ctx:info(item)
        if i and i.name and i.name:find('^Waylaid Crate') then
            tick()
            local favor = C.favor(i.name, i.quality)
            local lvl = C.openLevel(i.name, i.req)
            local b = favor and lvl and level >= lvl and C.cheapest(ctx, item, spareOf)
            local usual = b and C.price(ctx, item)
            if usual then
                local p = {item = item, name = i.name, favor = favor, bundle = b, spare = spareOf(b.item)}
                local crate, why = C.crateOffer(ctx, item, 1)
                p.usual, p.unit = usual, crate and crate.cost or nil                 -- CRATE-04c: a cheap crate
                local fill = crate and C.fillOffer(ctx, b.item, math.max(0, b.qty - p.spare))
                if crate and not fill then why = 'its fill is not at the house' end
                p.refund = favor * C.REFUND                                          -- CRATE-07a
                p.per = ((crate and crate.cost or usual) + b.cost - p.refund) / favor
                p.set = (crate and crate.cost or usual) + (fill and fill.cost or b.cost)
                -- CRATE-04d: nearly free: the house showed one within the hour at or under its cap
                p.cap = crate and fill and C.freeCap(ctx, p, 1, fill) or nil
                p.free = p.cap and C.crateOffer(ctx, item, 1, p.cap) and true or false
                if not best or p.per < best.per then best = {name = i.name, per = p.per, set = p.set, favor = favor, why = why} end
                if crate and fill then
                    p.avail = C.crateUnits(ctx, item)
                    p.freeAvail = p.free and C.crateUnits(ctx, item, p.cap) or 0
                    if p.avail > 0 then out[#out + 1] = p end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.per ~= b.per then return a.per < b.per end
        return a.item < b.item
    end)
    return out, best
end

-- CRATE-23 (11-15: "where would i see that i see nothing from the addon ... i probably just don't have enought
-- gold"): with no crate to buy, one greyed line at the house says why, naming the best crate and the gold
-- spare. "At the house" is read as in a capital, where the houses are (ours): a rule sees no position.
function C.noneLine(ctx, best, gold)
    if not best or not ctx:where().capital then return end
    local text = best.why and ('Waylaid Crates: ' .. best.why) or 'Waylaid Crates: waiting for spare gold'
    ctx:remind{id = 'crate-none', kind = 'remind', text = text, tier = 'favor', place = {kind = 'house'},
        waiting = true, near = 150,
        why = string.format('Best now: %s, %s with its fill for %d Merchant\'s Favor (%s a Favor); Favor\'s half of your spare gold: %s',
            best.name, money(best.set), best.favor, money(math.floor(best.per + 0.5)), money(math.max(0, gold or 0)))}
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- CRATE-02 (with CRATE-03, CRATE-15, CRATE-16's take): every Favor item is kept, all of it. Sealed
-- crates wait in the bank; with 5 or more, 5 at a time come out to be handed in: at the Commerce Authority
-- on a day its banker was seen, else at any bank before the trip (DATA-08b). A Waylaid Crate rides in the bags once its bundle is held (to be filled), else waits in the bank.
NS.Rules.add{id = 'CRATE-02', title = "Merchant's Favor: never sold",
    wants = function(ctx)
        local by, order = C.held(ctx)
        if #order == 0 then return end
        local s = C.spot(ctx)
        local sealed = 0
        for _, item in ipairs(order) do if by[item].kind == 'sealed' then sealed = sealed + by[item].count end end
        -- 11-17 (DATA-08b, "yes on all 3"): the batch comes out at the camp's bank only on a day its banker was
        -- seen; else out of a real bank before the trip, and it rides in the bags until handed in
        local out, campBank = 0, C.campBank(ctx)
        if sealed >= C.TURN_IN and (C.atCommerce(ctx) or not campBank) then
            out = math.floor(sealed / C.TURN_IN) * C.TURN_IN
        end
        local fills = C.fills(ctx)
        local filling = false                                    -- CRATE-15a: a crate still to be filled
        for _, f in pairs(fills) do if (f.ready or 0) > 0 then filling = true end end
        for _, item in ipairs(order) do
            local e = by[item]
            if e.kind == 'sealed' then
                local n = math.min(out, e.count)
                out = out - n
                if n > 0 then
                    ctx:keep{item = item, count = n, where = 'bags', tier = 'must',
                        why = campBank and ("Merchant's Favor: hand it to " .. s.who .. ', next door')
                            or ("Merchant's Favor: to hand to " .. s.who .. "; out of the bank now, as the camp's banker isn't there every day")}
                end
                if e.count > n then
                    -- CRATE-15a (11-19, Ashgrove at the bank: "fill it, then put one in the bank... then click on a crate...
                    -- fill it... back in the bank... over and over. just keep all the crates in my bags until i'm done
                    -- right?"): while a crate is still to be filled the sealed ones stay where they are; then all go in
                    -- the bank together
                    ctx:keep{item = item, count = e.count - n, where = filling and 'stay' or 'bank', tier = 'must',
                        why = filling and "Merchant's Favor: stays put until every crate is filled, then all go in the bank together"
                            or ("Merchant's Favor: waits in the bank until " .. C.TURN_IN .. ' go to ' .. s.who)}
                end
            elseif e.kind == 'waylaid' then
                local f = fills[item] or {ready = 0}
                if f.ready > 0 then
                    ctx:keep{item = item, count = f.ready, where = 'bags', tier = 'must',
                        why = "Merchant's Favor: fill it with " .. f.bundle.qty .. ' ' .. f.bundle.name}
                end
                if e.count > f.ready then
                    ctx:keep{item = item, count = e.count - f.ready, where = 'bank', tier = 'must',
                        why = f.open and ("Merchant's Favor: opens at level " .. f.open .. '; waits in the bank')
                            or "Merchant's Favor: waits in the bank for its bundle"}
                end
            else
                ctx:keep{item = item, count = e.count, where = 'any', tier = 'must',
                    why = "Merchant's Favor: never sold, mailed or destroyed"}
            end
        end
    end}

-- CRATE-16, CRATE-17: at 5 sealed crates (bags and bank), turn them in. Away, the stop is the Favor
-- vendor's place (or the turn-in's name, greyed until there); he hands them in himself. The trip waits
-- until they are in the bags, unless the camp's banker was seen today (DATA-08b).
NS.Rules.add{id = 'CRATE-16', title = 'Turn in sealed crates',
    wants = function(ctx)
        local n = C.sealed(ctx)
        if n < C.TURN_IN then return end
        local batch = math.floor(n / C.TURN_IN) * C.TURN_IN
        -- DATA-08b (11-17): no trip to the camp while they wait in the bank and its banker was not seen today;
        -- they come out at the next bank (CRATE-02), then the trip
        local campBank = C.campBank(ctx)
        if not campBank and C.sealedInBags(ctx) < batch then return end
        local s = C.spot(ctx)
        local npc = C.favorVendor(ctx)
        local place
        if npc then place = {kind = 'vendor', npc = npc}
        elseif not C.atCommerce(ctx) then place = {kind = s.place} end
        ctx:remind{id = 'crate-turn-in', text = 'Turn in ' .. batch .. ' sealed crates', tier = 'favor',
            count = batch, place = place,
            why = batch .. " sealed crates for Merchant's Favor: hand them to " .. s.where
                .. (campBank and '; the bank next door holds them until you are there (its banker was there today)' or '')}
    end}

-- CRATE-10 (with CRATE-08, 11..14): a Waylaid Crate held is filled with its cheapest bundle. The
-- bundle joins the needs (Favor, after every plan: a crate never takes what a plan needs, CRATE-12);
-- once crate and bundle are in the bags, the big button uses the crate (UI-09). Another full bundle
-- in the bags goes in the bank first, so the crate takes the cheaper (CRATE-13).
NS.Rules.add{id = 'CRATE-10', title = 'Fill the crate with its cheapest bundle',
    wants = function(ctx)
        for item, f in U.spairs(C.fills(ctx)) do
            local b = f.bundle
            if b then
                local why = 'To fill ' .. ctx:name(item) .. (f.favor and (' (' .. f.favor .. " Merchant's Favor)") or '')
                -- CRATE-10b (11-19, Ashgrove at the house: 4 Greater Magic Essence bought, then 4 more, and a third asked):
                -- the bundle bought made the crate "ready", and its "in the bags" want could not count what was still on
                -- its way, so it was bought again. Only what can be brought to the bags now (bags, bank, mailbox) is
                -- wanted there; the rest is wanted anywhere, where what is on its way counts.
                local reach = ctx:held(b.item, 'bags') + ctx:held(b.item, 'bank') + ctx:held(b.item, 'mail')
                local inBags = math.min(f.ready * b.qty, reach)
                if inBags > 0 then
                    ctx:want{item = b.item, count = inBags, where = 'bags', tier = 'favor', why = why, claimLast = true}
                end
                if f.n * b.qty > inBags then
                    ctx:want{item = b.item, count = f.n * b.qty - inBags, where = 'any', tier = 'favor', why = why, claimLast = true}
                end
                local crate
                for _, h in ipairs(ctx:stacks('bags')) do if h.item == item then crate = h; break end end
                if crate and ctx:held(b.item, 'bags') >= b.qty then
                    local other
                    for _, o in ipairs(C.bundles(ctx, item)) do
                        if o.item ~= b.item and ctx:held(o.item, 'bags') >= o.qty then other = o; break end
                    end
                    if other then
                        for _, h in ipairs(ctx:stacks('bags')) do
                            if h.item == other.item then
                                ctx:remind{id = 'crate-bank:' .. h.id, kind = 'bank-put', text = 'Bank ' .. ctx:name(h.item),
                                    stack = h.id, item = h.item, count = h.count, bag = h.bag, slot = h.slot, tier = 'favor',
                                    why = 'It fills ' .. ctx:name(item) .. ' too: banked first, so the crate takes the cheaper '
                                        .. b.qty .. ' ' .. b.name}
                            end
                        end
                    else
                        -- CRATE-14a (11-19, Ashgrove's crates taken out, filled down the street and carried back to the
                        -- bank, each one a second trip): in a city the fill is done at the bank, where the sealed crate
                        -- goes in at once (CRATE-15)
                        -- CRATE-13a (11-22, his partner at the Darnassus bank: "stuck on bank trying to take 2 stacks and put 2
                        -- stacks": her Copper Bars banked so the crate would take the Bronze Bars, then taken straight back
                        -- for the 150 push, before the crate was filled): the other bundles' items stay out of the bags
                        -- (their takes wait, Core/Errands.lua) until this crate is filled
                        local holdOut = {}
                        for _, o in ipairs(C.bundles(ctx, item)) do
                            if tostring(o.item) ~= tostring(b.item) then holdOut[tostring(o.item)] = true end
                        end
                        ctx:remind{id = 'crate-fill:' .. item, kind = 'fill', text = 'Fill ' .. ctx:name(item),
                            stack = crate.id, item = item, tier = 'favor', place = ctx:inCity() and {kind = 'bank'} or nil,
                            holdOut = holdOut,
                            why = 'Your ' .. b.qty .. ' ' .. b.name .. ' fill it; then it waits in the bank to be turned in'}
                    end
                end
            end
        end
    end}

-- CRATE-11b (11-22, Bumblewit at the house: 10 Bronze Bar bought for her Apprentice Ingots crate six times and 20
-- Copper Ore for her Apprentice Ore crate four times, each lot taken by the 150 push's Bronze Tubes and Copper Bars
-- as it came, so the crate asked again: "why are we not buying an item in the quantity we need?"): what was bought
-- to fill a crate already held (CRATE-10, Game/Hold.lua's `fill`) is that crate's too, as far as its crates take;
-- the other wants share what is left of the item, all together, across every stack (on its way or in hand), and
-- the craft plans count only that (Rules/Prof.lua heldCounts), so they never plan on the crate's.
local kepts = setmetatable({}, {__mode = 'k'})
function C.fillKept(ctx)
    local byBuild = kepts[ctx.out or ctx.view]
    if not byBuild then byBuild = {}; kepts[ctx.out or ctx.view] = byBuild end
    local key = tostring(ctx.char)
    if byBuild[key] then return byBuild[key] end
    local out = {}
    byBuild[key] = out                                   -- set first: the fills below never ask again
    local bought = {}
    for item, e in pairs(ctx:mine('planBuys') or {}) do
        local n = type(e) == 'table' and (tonumber(e.fill) or (e.rule == 'CRATE-10' and tonumber(e.n))) or 0
        if n and n > 0 then bought[tostring(item)] = n end
    end
    if not next(bought) then return out end
    for _, f in pairs(C.fills(ctx)) do
        local b = f.bundle
        local k = b and tostring(b.item)
        if k and bought[k] then out[k] = (out[k] or 0) + f.n * b.qty end
    end
    for k, take in pairs(out) do out[k] = math.min(take, bought[k]) end
    return out
end
local guards = setmetatable({}, {__mode = 'k'})
function C.fillGuard(ctx, item, n)
    local keep = C.fillKept(ctx)[tostring(item)]
    if not keep then return n end
    local byBuild = guards[ctx.out or ctx.view]
    if not byBuild then byBuild = {}; guards[ctx.out or ctx.view] = byBuild end
    local key = tostring(ctx.char) .. '|' .. tostring(item)
    local left = byBuild[key]
    if left == nil then left = math.max(0, ctx:held(item) - keep) end
    n = math.max(0, math.min(n, left))
    byBuild[key] = left - n
    return n
end

-- CRATE-06 (with CRATE-05, CRATE-07, CRATE-23, CRATE-24; MONEY-06): Waylaid Crates are bought at the house,
-- each with what fills it ("buy the crates and fill them in one go. i don't want empty crates sitting
-- around"), at most 15% over usual, by the character playing for itself, best Favor per gold first, as
-- many as the house has and Favor's half of the spare gold covers (CRATE-04, 11-17: #3, right after training)
-- One want a kind of crate, keyed "crate:<id>" (no stack is claimed by it, no other area
-- answers it); its own source buys the fill first and the crate after, both or neither. The crates it holds
-- are filled first (their fills' gold is set aside). A crate buy is never a trip of its own: it rides along
-- with a house stop or is done within 150 yd of the house (CRATE-24, CITY-21: guess = true).
NS.Rules.add{id = 'CRATE-06', title = 'Waylaid Crates bought at the house',
    -- CRATE-11a: what the addon bought to fill a crate is never taken by another plan (on its way first, then in hand)
    claimable = function(ctx, want, stack, n)
        if want.rule == 'CRATE-06' or want.rule == 'CRATE-10' or want.rule == 'CRATE-02' then return n end
        local e = (ctx:mine('planBuys') or {})[tostring(stack.item)]
        local bought = type(e) == 'table' and e.rule == 'CRATE-06' and (tonumber(e.n) or 0) or 0
        if bought > 0 then
            if stack.place == 'transit' then n = math.max(0, n - bought)
            else n = math.max(0, n - math.max(0, bought - ctx:held(stack.item, 'transit'))) end
        end
        return C.fillGuard(ctx, stack.item, n)
    end,
    wants = function(ctx)
        local top = C.topShort(ctx)
        if not ctx.current then
            -- CRATE-04b: the character whose Favor earns the most, short of the gold for its crates: gold is mailed to it
            -- (Core/Planner.lua's MONEY-13, as for training)
            if top and top.char == ctx.char then
                local gpf = NS.Recipes and NS.Recipes.goldPerFavor and NS.Recipes.goldPerFavor(ctx)
                local cost = gpf and math.floor(top.short * gpf + 0.5) or 0
                local spare = NS.Money and NS.Money.spare and NS.Money.spare(ctx) or ctx:money()
                if cost > 0 and spare < cost then
                    ctx:remind{id = 'favor-gold', kind = 'save', text = "Gold for Merchant's Favor", tier = 'favor', cost = cost,
                        held = math.max(0, spare), waiting = true, favorGold = true, where = 'field',
                        why = string.format("%d Favor short for the recipes that earn the most (%s a day): about %s of crates",
                            top.short, money(top.day), money(cost))}
                end
            end
            return                                              -- CRATE-01: each character buys its own
        end
        -- CRATE-04a (11-19, Ashgrove at 20 with 85 Favor: an Expert Fabrics crate for 44s and its hides for 23s while his
        -- level 20 spells waited: "its blowing through all my gold ... AND its buying still a ton of waylaid crates....
        -- our goal was to get to 150 right in skills?"): Favor is bought only as far as the recipes worth buying for gold
        -- (CRATE-19a: ready, or within 10 skill) need more than he has and his crates will bring
        local short = C.favorShort(ctx)
        -- CRATE-04c ("3. yes"): crates clearly under their usual price stock Favor for recipes within 50 skill
        local stock = C.favorShort(ctx, C.STOCK_SKILL)
        -- CRATE-04b: another character's short Favor earns more: this one waits for it (a nearly free crate never waits)
        local freeOnly = (top and top.char ~= ctx.char) or (short <= 0 and stock <= 0)
        local reserve, reserved = C.heldNeeds(ctx)
        local picks, best = C.picks(ctx, reserved)
        if not best then return end
        local spare = C.share(ctx) - reserve                     -- CRATE-04: Favor's half
        -- CRATE-04d: a nearly free crate may take all the spare gold (after ready to fight and the training due)
        local M, T = NS.Money, NS.Train
        local allSpare = (M and M.spare and M.spare(ctx) or ctx:money()) - (T and T.trainingHold and T.trainingHold(ctx) or 0) - reserve
        -- every kind the purse could pay for on its own is asked for; the planner's own budget at the Favor
        -- step then buys them best first as far as it reaches (the source below)
        local chosen, used = {}, {}
        for _, p in ipairs(picks) do
            tick()
            p.spare = math.max(0, p.spare - (used[p.bundle.item] or 0))          -- a spare unit fills one crate
            -- CRATE-04a: no more crates than the Favor short; CRATE-04c: a cheap crate stocks up to the 50-skill need;
            -- CRATE-04d: a nearly free one as many as the house has, on all the spare gold
            local cheap = p.unit and p.usual and p.unit <= p.usual * C.CHEAP
            local gap = cheap and math.max(short, stock) or short
            local s
            if p.free and p.freeAvail > 0 then s = C.sets(ctx, p, p.freeAvail, allSpare, true) end      -- only the nearly free ones
            if not s and not freeOnly and gap > 0 then
                s = C.sets(ctx, p, math.min(p.avail, math.max(1, math.ceil(gap / math.max(1, p.favor or 1)))), spare)
            end
            if s then
                chosen[#chosen + 1] = {p = p, n = s.k, free = s.cap ~= nil}
                used[p.bundle.item] = (used[p.bundle.item] or 0) + math.min(p.spare, s.k * p.bundle.qty)
                short = short - s.k * (p.favor or 0)
                stock = stock - s.k * (p.favor or 0)
            end
        end
        -- CRATE-23: none to buy: the best the house could sell with the gold short, else the best with a price
        if #chosen == 0 then
            if freeOnly then return end
            return C.noneLine(ctx, picks[1] or best, spare)
        end
        local shared = {best = picks[1], any = false}
        for i, c in ipairs(chosen) do
            local p, n = c.p, c.n
            local fillText = p.bundle.qty .. ' ' .. tostring(p.bundle.name)
            local why = string.format("%sFor Merchant's Favor: %s filled with %s pays %d Favor and %s back when turned in (%s a Favor)%s",
                c.free and 'Nearly free! ' or '', p.name, fillText, p.favor, money(p.refund or 0),
                money(math.max(0, math.floor(p.per + 0.5))),
                c.free and string.format('; 90%% back: every one listed at up to %s', money(p.cap or 0)) or '')
            -- CRATE-11: what it holds spare of the fill goes into it, kept from any sale meanwhile
            local keepN = math.min(p.spare, n * p.bundle.qty)
            if keepN > 0 then
                ctx:keep{item = p.bundle.item, count = keepN, where = 'any', tier = 'favor', order = 2 * i - 1, claimLast = true,
                    why = 'To fill ' .. p.name .. ', bought at the house'}
            end
            ctx:want{item = C.KEY .. p.item, count = n * (1 + p.bundle.qty), where = 'any', tier = 'favor', order = 2 * i,
                mail = false, why = why, free = c.free or nil,                           -- CRATE-04d: past Favor's half
                crateBuy = {item = p.item, name = p.name, bundle = {item = p.bundle.item, qty = p.bundle.qty, name = p.bundle.name},
                    spare = p.spare, n = n, reserve = reserve, shared = shared, last = i == #chosen,
                    free = c.free or nil, refund = p.refund}}
        end
    end,
    source = function(ctx, w)
        local cb = w.crateBuy
        if w.rule ~= 'CRATE-06' or type(cb) ~= 'table' or (w.unmet or 0) <= 0 then return end
        local p = {item = cb.item, bundle = cb.bundle, spare = cb.spare, refund = cb.refund}
        if #(w.sources or {}) == 0 then
            -- the gold the money list leaves at the Favor step, less what the crates held still need
            local budget = ctx.out.budget and ctx.out.budget(ctx.char, w.free and 'money' or w.tier)   -- CRATE-04d
            local gold = (budget or NS.Money.spare(ctx)) - cb.reserve
            local s = C.sets(ctx, p, cb.n, gold, cb.free)
            cb.go = s
            if not s then
                if cb.last and not cb.shared.any then C.noneLine(ctx, cb.shared.best, gold) end
                return
            end
            cb.shared.any = true
            if s.fill.count > 0 then
                ctx:offer{kind = 'house', item = p.bundle.item, count = s.fill.count, cost = s.fill.cost, guess = true,
                    why = 'To fill ' .. s.k .. ' ' .. cb.name}
                return
            end
        end
        -- the crate once its fill is bought (or held): never an empty crate
        local s = cb.go
        if not s or cb.crateDone then return end
        local last = w.sources[#w.sources]
        if last and (last.waiting or last.item ~= p.bundle.item) then return end
        cb.crateDone = true
        ctx:offer{kind = 'house', item = p.item, count = s.k, cost = s.crate.cost, guess = true,
            limit = s.cap,                                                                 -- CRATE-04d: never dearer
            why = string.format('%d at up to %s each', s.k, money(s.crate.limit or 0))}
    end}
