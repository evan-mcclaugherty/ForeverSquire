-- ForeverSquire service: Merchant's Favor (squire/spec/gold.md; CRATE-01..24, MONEY-27, memory "Merchant's Favor";
-- ArthasForever2's Rules/Crate.lua, Rules/Recipes.lua's Favor part and Game/ExecItems.lua's Favor reads).
-- Forever's Favor, per character, earned from Waylaid Crates filled and turned in at Three Corners (CRATE-01):
--   * each character's Favor and Commerce Authority standing (CRATE-18, Q-EVT-16), and what each vendor asks in Favor,
--     read at the vendor (CRATE-22, Q-VEND-05) over ArthasForever2's reads;
--   * Favor items are never sold, mailed or destroyed (CRATE-02, 03); sealed crates wait in the bank (CRATE-15, 15a) and
--     at five go to Marcy Baker (CRATE-16, 17);
--   * a crate held is filled with its cheapest bundle (CRATE-10, 11), never with what another module claims (CRATE-12),
--     by his press on To do once that bundle alone is in the bags (CRATE-13, 14), at the bank in a city (14a), the bags
--     opened with it (14b..d);
--   * crates are bought at the house only as far as the gold-first recipes are short of Favor (CRATE-04a, 19a), best
--     Favor per gold first (CRATE-07, 07a), each with its fill (CRATE-05), at a good price (CRATE-06); a cheap crate
--     stocks further ahead (04c), a nearly free one is bought every one listed (04d, 04e). Gold pays for them through its
--     needs by value: Favor answers `spend` with what the Favor earns back as minutes (MONEY-27), and buys only what Gold
--     funded, through Buying (houseBuys, `funds`);
--   * Favor is spent on the gold-first recipes at the Favor vendor (CRATE-19a, 19b, 20); Certifications never (21).
local _, FS = ...
local F = FS.module("Merchant's Favor", {
    job = "Merchant's Favor: crates bought, filled and turned in, and what each character holds and spends.",
    saved = {version = 1, limit = 80000},
})
F.CURRENCY = "Merchant's Favor"
F.FACTION = {A = 'Azeroth Commerce Authority', H = 'Durotar Supply and Logistics'}
F.FACTION_ID = {A = 2586, H = 2587}           -- CRATE-18a: Forever's own ids (QuestieDB's Forever factions)
F.GIVER = {A = 'Marcy Baker', H = 'Dokimi'}
-- CRATE-16a: the camp's own giver, the "Inventory Intake" who takes Crate Return (93862) in Forever's quest data; a "Supply
-- Officer" of the same name stands in a capital (Marcy Baker in Darnassus, Dokimi in Orgrimmar)
F.GIVER_NPC = {A = 256390, H = 256386}
F.PATTERNS = {'^Waylaid Crate', '^Notarized Shipping Container', "^Craftsman's Writ", '^Sealed .*Writ$', '^Shipping Label',
              '^Forged Delivery Receipt'}
F.RANGE = {248640, 248800}                    -- Forever's crate ids: Classic has sealed crates of its own (fishing)
F.SEALED_IDS = {248765, 248779}               -- Q-ITEM-15: the sealed crates (Apprentice .. Elite, white to blue)
F.TURN_IN_AT = 5                              -- CRATE-16
F.NEAR = 200                                  -- CRATE-17: yards of the Favor giver that count as at the Commerce Authority
F.READ_AFTER = 1                              -- Q-EVT-16
F.COSTS_AFTER = 0.4                           -- Q-VEND-01: the merchant's goods are read a beat after it opens
-- Numbers. "Ours" are ArthasForever2's own, adjustable (RULES.md).
F.REFUND = 50                                 -- CRATE-07a: a sealed crate turned in pays 50c a Favor point (seen 11-20)
F.OVER = 1.15                                 -- CRATE-06: at most 15% over the normal price (ours)
F.CUT = 0.05                                  -- CRATE-11: the house's cut, for what a held bundle would sell for
F.FREE_SHARE = 0.10                           -- CRATE-04d: the turn-in pays back 90% or more: nearly free
F.CHEAP = 0.80                                -- CRATE-04c: a crate under 80% of its usual price (ours)
F.STOCK_SKILL = 50                            -- CRATE-04c: a cheap crate stocks Favor for recipes within 50 skill (ours)
F.SOON_SKILL = 10                             -- CRATE-04a, 19b: within a batch of skill (PROF-07's 10)
F.PAYBACK_MAX = 30                            -- CRATE-19a: a recipe slower to pay back its Favor is not bought (ours)
F.DAY_SHARE = 0.10                            -- CRATE-19a: a tenth of the product's confirmed daily sales made (AH-61)
F.SALES_MIN, F.SALES_DAYS = 10, 3             -- AH-59c: 10 sales his scans confirmed in 7 days, on 3 days (ours)
F.HOUSE_NEAR = 150                            -- CRATE-24, CITY-21: a crate buy is a trip only within 150 yd of the house
F.AT_BANK = 30                                -- CRATE-14a: yards of a banker that count as at the bank (ours)
F.LIVE = 3600                                 -- AH-30, CITY-20: a house check counts as live for an hour
F.WATCH = 3                                   -- the best crates searched at each visit while Favor is short (ours)
F.FRESH = 30                                  -- seconds a worked-out plan is kept while nothing it reads changed (11-29:
                                              -- was 2; a bag read of a Favor item or a bundle now makes it again)
F.DEMAND_KEEP = 3600                          -- seconds the recipes' Favor demand is kept (OTHER-11ak: was 30; what it
                                              -- reads says when it changed: skills, books, levels, Favor, costs, the house)
F.HELD_FILL = 1.01                            -- CRATE-05, 11: a held crate's fill is worth at least what it costs
F.FREE_WORTH = 1.10                           -- CRATE-04d: a nearly free crate is worth at least 10% over its cost
F.OPEN_GAP = 1                                -- CRATE-14d: the down and up halves of one press open the bags once
-- CRATE-08, CRATE-09: Favor a crate pays (white; green doubles) and the level that opens it. Artisan's from the game (11-17:
-- "White Quality (Raw Materials): 20 Merchant's Favor; Green Quality (Crafted Goods): 40").
F.TIERS = {Apprentice = {favor = 5, level = 10}, Journeyman = {favor = 10, level = 10}, Expert = {favor = 15, level = 20},
           Artisan = {favor = 20, level = 35}}
-- CRATE-20: a Favor recipe's standing by its price's place among its vendor's recipe prices: the cheapest open to all, the
-- next at Friendly, the dearer at Honored (ours, inferred; Q-OTHER-13).
F.TIER_STANDING = {4, 5, 6}
F.STANDING_NAME = {[1] = 'Hated', [2] = 'Hostile', [3] = 'Unfriendly', [4] = 'Neutral', [5] = 'Friendly', [6] = 'Honored',
                   [7] = 'Revered', [8] = 'Exalted'}
F.PLACED = {['Reagent Bot'] = true, ['Repair Bot'] = true, ['Field Repair Bot 74A'] = true}   -- DATA-07: never recorded
-- CRATE-03, CRATE-10, Q-ITEM-15: every Waylaid Crate by id: its kind ("Waylaid Crate: <kind>"), its quality and its
-- bundles {item, count, name}, as his game's crates showed them (ArthasForever2's crate table and item reads, 11-15..11-28).
-- Bundles are fixed per crate id, so a crate's fill cost is known before buying it; a crate's own tooltip read wins.
F.CRATES = {
    [248682] = {'Apprentice Herbs', 1, {{2447, 20, 'Peacebloom'}, {765, 20, 'Silverleaf'}, {2449, 10, 'Earthroot'}, {785, 10, 'Mageroyal'}, {2450, 10, 'Briarthorn'}}},
    [248683] = {'Apprentice Ore', 1, {{2770, 20, 'Copper Ore'}, {2771, 20, 'Tin Ore'}}},
    [248684] = {'Apprentice Textiles', 1, {{2589, 40, 'Linen Cloth'}, {2318, 20, 'Light Leather'}}},
    [248685] = {'Apprentice Curiosities', 1, {{10940, 20, 'Strange Dust'}, {10939, 4, 'Greater Magic Essence'}, {10978, 6, 'Small Glimmering Shard'}, {11084, 2, 'Large Glimmering Shard'}}},
    [248686] = {'Journeyman Herbs', 1, {{3820, 10, 'Stranglekelp'}, {2453, 10, 'Bruiseweed'}, {3355, 10, 'Wild Steelbloom'}, {3369, 10, 'Grave Moss'}, {3356, 10, 'Kingsblood'}}},
    [248687] = {'Journeyman Ore', 1, {{2775, 10, 'Silver Ore'}, {2772, 20, 'Iron Ore'}}},
    [248688] = {'Journeyman Textiles', 1, {{2592, 20, 'Wool Cloth'}, {4306, 40, 'Silk Cloth'}, {2319, 20, 'Medium Leather'}}},
    [248689] = {'Journeyman Curiosities', 1, {{11083, 20, 'Soul Dust'}, {11082, 4, 'Greater Astral Essence'}, {11138, 6, 'Small Glowing Shard'}, {11139, 2, 'Large Glowing Shard'}}},
    [248690] = {'Earthly Expert Herbs', 1, {{3357, 20, 'Liferoot'}, {3818, 10, 'Fadeleaf'}, {3821, 10, 'Goldthorn'}, {3358, 10, "Khadgar's Whisker"}}},
    [248691] = {'Flowering Expert Herbs', 1, {{3819, 10, 'Wintersbite'}, {4625, 10, 'Firebloom'}, {8831, 20, 'Purple Lotus'}, {8836, 10, "Arthas' Tears"}}},
    [248692] = {'Expert Ore', 1, {{2776, 10, 'Gold Ore'}, {3858, 20, 'Mithril Ore'}}},
    [248693] = {'Expert Textiles', 1, {{4338, 40, 'Mageweave Cloth'}, {4234, 20, 'Heavy Leather'}}},
    [248694] = {'Expert Curiosities', 1, {{11137, 20, 'Vision Dust'}, {11135, 4, 'Greater Mystic Essence'}, {11177, 6, 'Small Radiant Shard'}, {11178, 2, 'Large Radiant Shard'}}},
    [248695] = {'Earthly Artisan Herbs', 1, {{13464, 10, 'Golden Sansam'}, {8838, 20, 'Sungrass'}, {8839, 10, 'Blindweed'}, {8845, 10, 'Ghost Mushroom'}, {8846, 10, 'Gromsblood'}}},
    [248696] = {'Flowering Artisan Herbs', 1, {{13463, 20, 'Dreamfoil'}, {13465, 20, 'Mountain Silversage'}, {13466, 20, 'Plaguebloom'}, {13467, 20, 'Icecap'}}},
    [248697] = {'Artisan Ore', 1, {{7911, 10, 'Truesilver Ore'}, {10620, 20, 'Thorium Ore'}, {11370, 20, 'Dark Iron Ore'}}},
    [248698] = {'Artisan Textiles', 1, {{14047, 40, 'Runecloth'}, {4304, 20, 'Thick Leather'}, {8170, 20, 'Rugged Leather'}}},
    [248699] = {'Artisan Curiosities', 1, {{11176, 20, 'Dream Dust'}, {11175, 4, 'Greater Nether Essence'}, {14343, 6, 'Small Brilliant Shard'}, {14344, 2, 'Large Brilliant Shard'}}},
    [248702] = {'Apprentice Fabrics', 2, {{4231, 2, 'Cured Light Hide'}, {2996, 20, 'Bolt of Linen Cloth'}}},
    [248703] = {'Apprentice Ingots', 2, {{2840, 20, 'Copper Bar'}, {3576, 20, 'Tin Bar'}, {2841, 10, 'Bronze Bar'}}},
    [248704] = {'Apprentice Parts', 2, {{4359, 16, 'Handful of Copper Bolts'}, {4361, 16, 'Copper Tube'}, {4363, 4, 'Copper Modulator'}}},
    [248705] = {'Journeyman Fabrics', 2, {{2997, 6, 'Bolt of Woolen Cloth'}, {4305, 10, 'Bolt of Silk Cloth'}, {4233, 2, 'Cured Medium Hide'}}},
    [248706] = {'Journeyman Ingots', 2, {{2842, 10, 'Silver Bar'}, {3575, 20, 'Iron Bar'}}},
    [248707] = {'Journeyman Parts', 2, {{4371, 8, 'Bronze Tube'}, {4375, 7, 'Whirring Bronze Gizmo'}, {4382, 4, 'Bronze Framework'}, {10558, 45, 'Gold Power Core'}}},
    [248708] = {'Expert Fabrics', 2, {{4339, 8, 'Bolt of Mageweave'}, {4236, 2, 'Cured Heavy Hide'}}},
    [248709] = {'Expert Ingots', 2, {{3860, 20, 'Mithril Bar'}, {3859, 15, 'Steel Bar'}, {3577, 10, 'Gold Bar'}}},
    [248710] = {'Expert Parts', 2, {{4387, 8, 'Iron Strut'}, {10559, 5, 'Mithril Tube'}, {10560, 12, 'Unstable Trigger'}, {10561, 5, 'Mithril Casing'}}},
    [248711] = {'Artisan Fabrics', 2, {{14048, 8, 'Bolt of Runecloth'}, {8172, 2, 'Cured Thick Hide'}}},
    [248712] = {'Artisan Ingots', 2, {{11371, 2, 'Dark Iron Bar'}, {6037, 10, 'Truesilver Bar'}, {12359, 20, 'Thorium Bar'}}},
    [248713] = {'Artisan Parts', 2, {{15994, 5, 'Thorium Widget'}, {18631, 5, 'Truesilver Transformer'}, {16000, 2, 'Thorium Tube'}}},
}

local function me() return FS.game.me() end
local function now() return FS.game.now() end
local function stamp() return FS.game.time() end
local function idOf(item) return FS.game.itemId(item) end
local function info(item) return FS.ask('Item data', 'item', idOf(item)) end
local function nameOf(item) return FS.ask('Item data', 'name', idOf(item)) end
local function money(c) return FS.ask('House prices', 'money', math.floor((c or 0) + 0.5)) or (tostring(math.floor(c or 0)) .. 'c') end
local function count(item, where, key) return FS.ask('Characters', 'count', idOf(item) or tostring(item), where, key) or 0 end
local function crateName(id) local c = F.CRATES[tonumber(id)]; return c and ('Waylaid Crate: ' .. c[1]) or nil end

-------------------------------------------------------------------------------------------------------- what it is
-- What a Favor item is: 'waylaid' (to fill), 'sealed' (to turn in), 'other' (writs, labels, receipts), or nil. Known by
-- name (CRATE-03), and Forever's crate ids stand for an item not loaded yet.
function F.kind(item)
    local id = idOf(item) or 0
    local name = nameOf(item)
    if F.CRATES[id] and (not name or name:find('^item %d')) then return 'waylaid' end
    if id >= F.SEALED_IDS[1] and id <= F.SEALED_IDS[2] and (not name or name:find('^item %d')) then return 'sealed' end
    if not name then return nil end
    local favor = false
    for _, pat in ipairs(F.PATTERNS) do if name:find(pat) then favor = true end end
    local forever = id >= F.RANGE[1] and id <= F.RANGE[2]
    if name:find('^Sealed ') and not name:find('Writ') and forever then return 'sealed' end
    if not favor then return nil end
    if name:find('^Waylaid Crate') then return 'waylaid' end
    if name:find('^Notarized Shipping Container') and forever then return 'sealed' end
    return 'other'                                                  -- CRATE-02a: a sealed writ is kept, no crate
end

function F.tier(name)
    for t in pairs(F.TIERS) do if tostring(name or ''):find(t, 1, true) then return t end end
end
-- CRATE-09: the Favor a crate (or the sealed crate it becomes) pays: its tier's, doubled for a green one; nil when unknown.
function F.favorOf(name, quality)
    local t = F.tier(name)
    local f = t and F.TIERS[t].favor
    if not f then return nil end
    return f * (((quality or 1) >= 2) and 2 or 1)
end
-- CRATE-08: the level that opens a crate: its own level when it names one, else its tier's.
function F.openLevel(name, req)
    if tonumber(req) and tonumber(req) > 1 then return tonumber(req) end
    local t = F.tier(name)
    return t and F.TIERS[t].level or nil
end
-- A crate by id: {id, name, quality, favor, level}: the crate table's (never asked of the client: a crate not held is
-- never loaded), else the game's answer for a crate he holds; the level ArthasForever2 read from its tooltip.
function F.crate(id)
    id = tonumber(id)
    local c = id and F.CRATES[id]
    local it = id and not c and info(id)
    local name = (c and crateName(id)) or (it and it.name and not it.name:find('^item %d') and it.name)
    if not name then return nil end
    local learned = FS.ask('Item data', 'learned', tostring(id))
    local crate = learned and learned.crate
    local quality = (c and c[2]) or (it and it.quality) or (crate and crate.q) or 1
    local req = (crate and crate.lvl) or (it and it.reqLevel)
    return {id = id, name = name, quality = quality, favor = F.favorOf(name, quality), level = F.openLevel(name, req)}
end

-------------------------------------------------------------------------------------------------------- the bundles
-- CRATE-10, Q-ITEM-15: a crate's tooltip lists its bundles ("Use: Fill the crate with any bundle from the following list:",
-- then one "- 2 Cured Light Hide" a line). CRATE-10a: each name is resolved to its item, so it can be priced and bought.
local function resolve(name)
    local id = FS.ask('Item data', 'idByName', name)
    if id then return id end
    for _, where in ipairs({'bags', 'bank'}) do
        for _, c in pairs(FS.ask('Characters', where) or {}) do
            for _, e in pairs(type(c) == 'table' and c.items or {}) do
                if nameOf(e.item) == name then return idOf(e.item) end
            end
        end
    end
end
function F.parseBundles(lines)
    local out, listing = {}, false
    for _, t in ipairs(lines or {}) do
        if t:find('following list', 1, true) then
            listing = true
            local rest = t:match('following list:%s*(.*)$') or ''
            for n, name in (' ' .. rest):gmatch('%-%s*(%d+)%s+(.-)%s*%f[%-%z]') do out[#out + 1] = {count = tonumber(n), name = name} end
        elseif listing then
            local n, name = t:match('^%s*%-%s*(%d+)%s+(.-)%s*$')
            if not n then break end                                  -- the list ends at the first line that is no bundle
            out[#out + 1] = {count = tonumber(n), name = name}
        end
    end
    if not listing then                                              -- a reader that gave the lines without the heading
        for _, t in ipairs(lines or {}) do
            local n, name = t:match('^%s*%-%s*(%d+)%s+(.-)%s*$')
            if n and name ~= '' then out[#out + 1] = {count = tonumber(n), name = name} end
        end
    end
    return out
end
-- A held crate's tooltip read once (kept by crate id); a read whose every name resolved wins over the crate table.
local function readBundles(id, bag, slot)
    local s = F:saved()
    s.bundles = s.bundles or {}
    local old = s.bundles[tostring(id)]
    if old and old.whole then return end
    local list = F.parseBundles(FS.game.slotLines(bag, slot))
    if #list == 0 then return end
    local whole = true
    for _, b in ipairs(list) do
        b.item = resolve(b.name)
        if not b.item then whole = false end
    end
    s.bundles[tostring(id)] = {at = stamp(), whole = whole, list = list}
    F.bundlesRead = (F.bundlesRead or 0) + 1                                         -- OTHER-11n
end
-- A crate's bundles: {{item (id string), count, name}}; its tooltip's read when whole, else the crate table, else what
-- the tooltip did resolve.
function F.bundles(id)
    id = tonumber(id)
    local s = F:saved()
    local read = s and s.bundles and s.bundles[tostring(id)]
    local function from(list)
        local out = {}
        for _, b in ipairs(list) do
            if b.item and (b.count or 0) > 0 then out[#out + 1] = {item = tostring(b.item), count = b.count, name = b.name} end
        end
        return out
    end
    if read and read.whole then return from(read.list) end
    local c = F.CRATES[id]
    if c then
        local out = {}
        for _, b in ipairs(c[3]) do out[#out + 1] = {item = tostring(b[1]), count = b[2], name = b[3]} end
        return out
    end
    return read and from(read.list) or {}
end

------------------------------------------------------------------------------------------------------------ prices
local function usual(item) return FS.ask('House prices', 'usual', tostring(item)) end
-- CRATE-06 (11-17, asked: "Normal price"): a crate's price is the feed's normal one (crates trade well over their 7-day
-- low), else the usual (DATA-03).
function F.normal(item)
    local p = FS.ask('Prices', 'price', tostring(item))
    local n = p and tonumber(p.normal)
    if n and n > 0 then return n end
    return usual(item)
end
-- CRATE-11: what a held unit would sell for: the house's usual less its cut, or a vendor, whichever pays more.
local function sellValue(item)
    local u = usual(item)
    return math.max(FS.ask('House prices', 'vendorPrice', tostring(item)) or 0, u and math.floor(u * (1 - F.CUT)) or 0)
end
-- The cheapest buy of a unit: an unlimited vendor (never one at a reputation, PROF-60b), else the house's usual.
local function buyUnit(item)
    local v = FS.ask('World', 'vendorPrice', tostring(idOf(item) or item))
    local vu = v and v.unit and v.unit > 0 and not (v.faction and (v.rank or 0) > 3) and v.unit or nil
    local h = usual(item)
    if vu and h then return math.min(vu, h) end
    return vu or h
end
-- The house's own check within the hour: units at or under a cap, up to n, and their cost (others' listings only).
local function check(item) return FS.ask('House checks', 'check', tostring(item), F.LIVE) end
local function within(c, cap, n)
    local units, cost, low = 0, 0, nil
    for _, l in ipairs(c and c.levels or {}) do
        low = low or l.price
        if units >= n or not l.price or l.price > cap then break end
        local take = math.min(l.qty or 0, n - units)
        units, cost = units + take, cost + take * l.price
    end
    return units, cost, low
end
-- A fill's units bought at the house: the house's limit (AH-43), the live check's price within it, else the limit.
local function fillOffer(item, n)
    if n <= 0 then return {cost = 0, units = 0} end
    local cap = FS.ask('Buying', 'limit', tostring(item))
    if not cap then return nil end
    local c = check(item)
    if c then
        local units, cost = within(c, cap, n)
        if units < n then return nil, 'its fill is not at the house at a good price' end
        return {cost = cost, units = n, cap = cap, live = true}
    end
    return {cost = cap * n, units = n, cap = cap}
end

------------------------------------------------------------------------------------------------- vendors' Favor
-- CRATE-22, Q-VEND-05: what each vendor asks in Favor, by npc: {name, at, v = {[item key] = {favor, recipe}}}: his own
-- reads at the vendor over ArthasForever2's (its favorCost facts, carried).
local costsMemo
local function costs()
    if costsMemo then return costsMemo end
    local s = F:saved() or {}
    local out = {}
    for npc, rec in pairs(type(s.carried) == 'table' and s.carried.favorCost or {}) do
        if type(rec) == 'table' and type(rec.v) == 'table' then out[tonumber(npc) or npc] = {at = rec.at, v = rec.v} end
    end
    for npc, rec in pairs(s.costs or {}) do
        if type(rec) == 'table' and type(rec.v) == 'table' then out[tonumber(npc) or npc] = rec end
    end
    costsMemo = out
    return out
end
-- The recipes' Favor demand changes with this (skills, books, levels, Favor, costs, the house: OTHER-11ak). Another
-- character's only with what all share (the vendors' costs, the house's prices, the settings): `sharedGen`; his own
-- skills, books, level and Favor are read for him alone.
local demandGen, sharedGen = 0, 0
-- OTHER-11ak: within one demand, an item's offers and a product's confirmed sales are the same for every character
local offersKept, salesKept, keptGen = {}, {}, -1
local function keptFresh() if keptGen ~= demandGen then offersKept, salesKept, keptGen = {}, {}, demandGen end end
-- CRATE-20: the standing a Favor recipe asks, from where its price sits among its vendor's recipe prices; nil for what
-- is no recipe.
local tiersOf = setmetatable({}, {__mode = 'k'})
function F.standingFor(list, item)
    local mine = type(list) == 'table' and list[tostring(item)]
    if type(mine) ~= 'table' or not mine.recipe or not mine.favor then return nil end
    local tiers = tiersOf[list]
    if not tiers then
        local seen = {}
        tiers = {}
        for _, x in pairs(list) do
            if type(x) == 'table' and x.recipe and x.favor and not seen[x.favor] then seen[x.favor] = true; tiers[#tiers + 1] = x.favor end
        end
        table.sort(tiers)
        tiersOf[list] = tiers
    end
    local idx = 1
    for i, v in ipairs(tiers) do if v == mine.favor then idx = i end end
    return F.TIER_STANDING[math.min(idx, #F.TIER_STANDING)]
end
-- CRATE-22: who sells an item for Favor, cheapest first: {{npc, name, favor, standing, recipe}}.
function F.offers(item)
    local key, id = tostring(item), tostring(idOf(item) or item)
    local out = {}
    for npc, rec in pairs(costs()) do
        local x = rec.v[key] or rec.v[id]
        if type(x) == 'table' and tonumber(x.favor) then
            local n = FS.ask('World', 'npc', npc)
            out[#out + 1] = {npc = npc, name = rec.name or (n and n.name), favor = tonumber(x.favor), recipe = x.recipe or nil,
                             standing = F.standingFor(rec.v, rec.v[key] and key or id)}
        end
    end
    table.sort(out, function(a, b)
        if a.favor ~= b.favor then return a.favor < b.favor end
        return tostring(a.npc) < tostring(b.npc)
    end)
    return out
end
-- CRATE-22, Q-VEND-05: an open vendor's Favor prices, read a beat after it opens; only a vendor that sells for Favor, never
-- a placed one (DATA-07).
function F.readCosts()
    local npc, kind, name = FS.game.npc()
    if not npc or (kind and kind ~= 'Creature') or F.PLACED[name or ''] then return false end
    local out = {}
    for _, r in ipairs(FS.game.merchantCurrencyCosts(F.CURRENCY) or {}) do
        local it = info(r.id)
        out[tostring(r.id)] = {favor = r.value, recipe = (it and it.classId == 9) or nil}       -- Q-ITEM-24: 9 recipes
    end
    if not next(out) then return false end
    local s = F:saved()
    s.costs = s.costs or {}
    s.costs[tostring(npc)] = {at = stamp(), name = name, v = out}
    costsMemo = nil
    F:announce('costs', npc)
    return true
end

----------------------------------------------------------------------------------------------- Favor and standing
local function readFavor()
    local s = F:charSaved()
    if not s then return end
    local f = FS.game.currency(F.CURRENCY)
    -- CRATE-18a (12-13: no character's standing had ever been read, the faction's name never found in the list the game
    -- walks, so every Friendly and Honored recipe counted as shut): by the faction's id first, as QUEST-07e2 reads one
    local side = FS.game.side()
    local standing, value = FS.game.factionStanding(F.FACTION_ID[side]), nil
    if not standing then standing, value = FS.game.standing(F.FACTION[side]) end
    -- 11-29 (his stutter: read on every coin looted, and each read made the whole crate plan again): said only when the
    -- Favor or the standing moved
    local moved = (f and f ~= s.favor) or (standing and standing ~= s.standing)
    if f then s.favor = f end
    if standing then s.standing, s.repValue = standing, value end
    s.at = stamp()
    if moved then F:announce('changed', s.favor) end
end
-- CRATE-18: a character's Favor and standing as last read (his own reads, else ArthasForever2's), nil when never read.
function F.favor(key)
    local all = F:charsSaved() or {}
    local s = (key and all[key]) or (not key and F:charSaved()) or nil
    local amount, standing = s and s.favor, s and s.standing
    if amount == nil then
        local carried = (F:saved() or {}).carried
        local c = type(carried) == 'table' and carried.favor and carried.favor[key or me()]
        local v = type(c) == 'table' and c.v
        if type(v) == 'table' then amount, standing = v.amount, standing or v.standing end
    end
    return amount, standing
end

--------------------------------------------------------------------------------------- the recipes' Favor demand
-- CRATE-19a (11-19: "we need to switch our strategy to gold first ... if the item it actually crafts is not 'Binds when
-- picked up' ... we can sell it"; "1. yes"): this character's unlearned recipes sold for Favor whose products earn, best
-- payback first: {{prof, r, item (the recipe item), favor, npc, standing, ready, soon, able, gap, day, payback, vpf}}.
-- A product that binds on pickup, has no sales his scans confirmed (AH-59c), or a part with no price is left out: never
-- on a guess. Payback is its Favor in crate gold (`gpf`, the best crate's gold a Favor) over the gold a day; never slower
-- than 30 days. `vpf` is what a Favor point earns over those 30 days. CRATE-21: only recipes (never a Certification).
local function confirmed(item)
    local p = FS.ask('Prices', 'price', tostring(item))
    if not p then return false end
    local n, d = tonumber(p.sales7), tonumber(p.soldDays) or 0
    if not n or n < F.SALES_MIN or d < F.SALES_DAYS then return false end
    local per = tonumber(p.soldDay)
    return true, tonumber(p.soldP) or usual(item), per and per / 100 or nil
end
local function partsCost(r)
    local total = 0
    for _, g in ipairs(r.r or {}) do
        local u = buyUnit(g[1])
        if not u then return nil end
        total = total + u * (g[2] or 1)
    end
    return total
end
-- Whether a character has learned a recipe, from its profession window's last read: nil while never read (never a guess).
-- OTHER-11ak: the learned recipes as a set, read once a profession (was: the whole book walked for each recipe)
local function learnedSet(key, prof)
    local book = FS.ask('Professions', 'book', prof, key)
    if type(book) ~= 'table' then return nil end
    local known = {}
    for k, e in pairs(book) do
        if type(k) == 'number' and type(e) == 'table' and e.learned then
            known[k] = true
            if e.item then known['i' .. tostring(e.item)] = true end
        end
    end
    return known
end
function F.recipes(key, gpf)
    key = key or me()
    keptFresh()
    local c = FS.ask('Characters', 'char', key) or {}
    local level = c.level or 0
    local _, standing = F.favor(key)
    local out = {}
    for _, prof in ipairs(FS.ask('Recipe data', 'professions') or {}) do
        local have = FS.ask('Professions', 'skill', prof, key) or FS.ask('Characters', 'skill', prof, key)
        -- only a profession this character levels (PROF-02), where the leveling switches are known
        local known = have and have > 0 and FS.ask('Craft routes', 'levels', key, prof) ~= false and learnedSet(key, prof)
        if known then
            for _, r in ipairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
                -- OTHER-11ak: an offer first (most Favor recipes have none read yet), the bags' count only then
                local o
                if r.fav and r.ri and r.i and not tostring(r.n or ''):find('Certification', 1, true)
                        and not (known[r.s] or known['i' .. tostring(r.i)]) then
                    local ok = offersKept[r.ri]
                    if ok == nil then ok = F.offers(r.ri)[1] or false; offersKept[r.ri] = ok end
                    o = ok or nil
                end
                if o and count(r.ri, nil, key) == 0 then
                    -- the sales first: the product is asked of the client only when they are confirmed
                    local sk = salesKept[r.i]
                    if not sk then sk = {confirmed(r.i)}; salesKept[r.i] = sk end
                    local ok, soldP, perDay = sk[1], sk[2], sk[3]
                    local product = ok and info(r.i)
                    if not (product and product.bind ~= 1) then ok = false end          -- not loaded, or binds on pickup
                    local parts = ok and partsCost(r)
                    if ok and soldP and parts then
                        local qty = math.max(1, tonumber(r.c) or 1)
                        local each = math.floor(soldP * qty * (1 - F.CUT)) - parts
                        local day = math.floor(math.max(0, each) * (perDay or 0) * F.DAY_SHARE / qty)
                        local payback = (gpf and day > 0) and (o.favor * gpf / day) or nil
                        if each > 0 and day > 0 and (not payback or payback <= F.PAYBACK_MAX) then
                            local ri = info(r.ri)
                            local open = F.TIER_STANDING[1]
                            local standingOk = o.standing == nil or o.standing <= open or (standing ~= nil and standing >= o.standing)
                            local able = standingOk and ((ri and ri.reqLevel) or 0) <= level
                            local need = tonumber(r.req) or 0
                            out[#out + 1] = {prof = prof, r = r, item = tostring(r.ri), product = tostring(r.i), favor = o.favor,
                                             npc = o.npc, vendor = o.name, standing = o.standing, able = able,
                                             ready = able and have >= need, soon = able and have < need and have + F.SOON_SKILL >= need,
                                             gap = math.max(0, need - have), day = day, each = each, perDay = perDay, payback = payback,
                                             vpf = day * F.PAYBACK_MAX / o.favor}
                        end
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local pa, pb = a.payback or math.huge, b.payback or math.huge
        if pa ~= pb then return pa < pb end
        if a.day ~= b.day then return a.day > b.day end
        return a.item < b.item
    end)
    return out
end

------------------------------------------------------------------------------------------------- the whole plan
-- Every Favor item a character holds, bags and bank: {[item] = {kind, n, bags, bank}}.
local function heldFavor(key)
    local out = {}
    for _, where in ipairs({'bags', 'bank'}) do
        for bag, c in pairs(FS.ask('Characters', where, key) or {}) do
            for slot, e in pairs(type(c) == 'table' and c.items or {}) do
                local k = F.kind(e.item)
                if k then
                    local h = out[e.item]
                    if not h then h = {kind = k, n = 0, bags = 0, bank = 0, slots = {}}; out[e.item] = h end
                    h.n, h[where] = h.n + (e.count or 1), h[where] + (e.count or 1)
                    if e.bound then h.bound = true end                       -- CRATE-02c: a bound one is never mailed
                    if where == 'bags' then h.slots[#h.slots + 1] = {bag = bag, slot = slot} end
                end
            end
        end
    end
    return out
end
function F.sealed(key)
    local n = 0
    for _, h in pairs(heldFavor(key)) do if h.kind == 'sealed' then n = n + h.n end end
    return n
end

-- CRATE-12, 12a, 12b: what every other module claims or stocks of the items asked, for this character: a claim with no
-- count takes all of it. A crate's fill takes only what is left (12a: after every other want).
local function reservedBy(items)
    local out = {}
    local lists = FS.ask('Bags', 'lists', me()) or {}         -- 11-29: the lists of Bags' own pass, not every module again
    for _, kind in ipairs({'claims', 'stock'}) do
        for _, name in ipairs(FS.answering(kind)) do
            if name ~= F.name then
                local per = {}
                for _, c in ipairs((lists[kind] or {})[name] or {}) do
                    local k = tostring(idOf(c.item) or c.item)
                    if type(c) == 'table' and items[k] then
                        local n
                        if kind == 'claims' then n = c.count or math.huge
                        else n = (c.bags or 0) + (c.bank or 0) end
                        per[k] = math.max(per[k] or 0, n)
                    end
                end
                for k, n in pairs(per) do out[k] = (out[k] or 0) + n end
            end
        end
    end
    return out
end

-- The recipes' Favor demand, kept a while (the recipes change rarely).
local demand = {at = nil}
local function demandOf(key, gpf)
    if demand.at and demand.gen == demandGen and now() - demand.at < F.DEMAND_KEEP and demand.key == key then return demand.list end
    demand = {at = now(), gen = demandGen, key = key, list = F.recipes(key, gpf)}
    return demand.list
end
-- CRATE-02c (12-04, Idlewood, the cook, with a Journeyman Ingots crate and only gathering besides: "he has no profession
-- to turn them in for"; "mail them to another character who can actulaly use them"): a Waylaid Crate held by a character
-- with no Favor recipe to buy in a craft it levels (Cooking, First Aid and Fishing left out) and none on CRATE-19a's list
-- is not filled: it goes by mail, unfilled, to the one of ours on its side, not resting, that can open it (CRATE-08) and
-- has Favor recipes to buy: the best gold a day first (CRATE-04b's order), then the most Favor recipes within 10 skill.
-- With nobody to take it, it is filled as before. A bound one stays.
F.SIDE_SKILLS = {Cooking = true, ['First Aid'] = true, Fishing = true}
local usesMemo = {}
-- A character's Favor recipes still to buy in the crafts it levels: {n, near (within F.SOON_SKILL)}, and on asking
-- `day` (CRATE-19a's best gold a day).
function F.favorUse(key, withDay)
    local u = usesMemo[key]
    local g = key == me() and demandGen or sharedGen                                   -- OTHER-11ak
    if not (u and u.gen == g and now() - u.at < F.DEMAND_KEEP) then
        u = {at = now(), gen = g, n = 0, near = 0}
        for _, prof in ipairs(FS.ask('Recipe data', 'professions') or {}) do
            local have = not F.SIDE_SKILLS[prof] and (FS.ask('Professions', 'skill', prof, key) or FS.ask('Characters', 'skill', prof, key))
            if have and have > 0 and FS.ask('Craft routes', 'levels', key, prof) ~= false then
                local known = {}
                local book = FS.ask('Professions', 'book', prof, key)
                for k, e in pairs(type(book) == 'table' and book or {}) do
                    if type(k) == 'number' and type(e) == 'table' and e.learned then
                        known[k] = true
                        if e.item then known['i' .. tostring(e.item)] = true end
                    end
                end
                for _, r in ipairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
                    if r.fav and not tostring(r.n or ''):find('Certification', 1, true) and not known[r.s]
                            and not known['i' .. tostring(r.i)] then
                        u.n = u.n + 1
                        if (tonumber(r.req) or 0) <= have + F.SOON_SKILL then u.near = u.near + 1 end
                    end
                end
            end
        end
        usesMemo[key] = u
    end
    if withDay and u.day == nil then
        u.day = 0
        for _, x in ipairs(F.recipes(key)) do if (x.day or 0) > u.day then u.day = x.day end end
    end
    return u
end
function F.taker(id, from)
    from = from or me()
    local mine = F.favorUse(from)
    if mine.n > 0 or F.favorUse(from, true).day > 0 then return nil end
    local cr = F.crate(id)
    local all = FS.ask('Characters', 'all') or {}
    local side = (all[from] or {}).side
    local best, bu
    for key, c in pairs(all) do
        if key ~= from and c.side == side and not c.resting and not (cr and cr.level and (c.level or 0) < cr.level) then
            local u = F.favorUse(key, true)
            if u.day > 0 or u.near > 0 then
                local better = not bu or u.day > bu.day or (u.day == bu.day and (u.near > bu.near or (u.near == bu.near and key < best)))
                if better then best, bu = key, u end
            end
        end
    end
    return best
end
-- CRATE-02d (12-13, Idlewood with a Sealed Expert's Writ: "why aren't we sending these to our crafters? not sure what they
-- do as far as reputation but they need to go to the crafter who make the most gold from whatever they can buy or allow
-- you to buy"): a sealed writ (unopened, unbound) goes by mail to the one of ours on its side, not resting, at its
-- required level, whose Favor recipes still to buy earn the most gold a day (CRATE-04b's measure); it stays with the one
-- holding it when that one earns as much. Its order pays Commerce Authority reputation, which opens the dearer Favor
-- recipes (CRATE-20). Never sold or destroyed (CRATE-02).
function F.isSealedWrit(item)
    local name = nameOf(item)
    return name ~= nil and name:find('^Sealed .*Writ$') ~= nil
end
function F.writTaker(id, from)
    from = from or me()
    local it = info(id)
    local req = it and tonumber(it.reqLevel) or 0
    local all = FS.ask('Characters', 'all') or {}
    local side = (all[from] or {}).side
    local best, bu
    for key, c in pairs(all) do
        if key ~= from and c.side == side and not c.resting and (c.level or 0) >= req then
            local u = F.favorUse(key, true)
            if u.day > 0 and (not bu or u.day > bu.day or (u.day == bu.day and key < best)) then best, bu = key, u end
        end
    end
    if best and bu.day > (F.favorUse(from, true).day or 0) then return best end
    return nil
end
-- What the Favor held and coming does not cover of the recipes near enough: {{favor, vpf, item}} in payback order.
local function uncovered(list, have, near)
    local out, total = {}, 0
    for _, x in ipairs(list) do
        if near(x) then
            local cover = math.min(have, x.favor)
            have = have - cover
            if x.favor - cover > 0 then
                out[#out + 1] = {favor = x.favor - cover, vpf = x.vpf, item = x.item}
                total = total + x.favor - cover
            end
        end
    end
    return out, total
end
-- The gold the Favor of a buy earns back: each point toward the short recipes at what it earns them over 30 days, the
-- rest at what a Favor point costs by the best crate (gpf).
local function worth(chunks, favor, gpf)
    local v = 0
    for _, c in ipairs(chunks) do
        if favor <= 0 then break end
        local take = math.min(favor, c.favor)
        v, favor, c.favor = v + take * c.vpf, favor - take, c.favor - take
    end
    return v + math.max(0, favor) * (gpf or 0)
end

------------------------------------------------------------------------------------------------------ the Favor push
-- CRATE-25 (12-13, Lenna, her 310 Favor spent on receipts: "can we have a waylaid crate mode that starts buying the
-- cheapest waylaid crates to fill, and what they need to be filled with in order to buy the honored recipe that makes the
-- most gold? its sort of like a crafting push but for merchants favor? disregard teh cost"; "whatever can sell and make
-- the most money, and the market can actually support it. we don't need to go through all that work just to post items
-- that don't sell"): a switch of the character's own. Its recipe is the one on CRATE-19a's list (a product that does not
-- bind and that our scans saw sell, AH-59c) earning the most gold a day, whatever standing or skill it asks; crates and
-- their fills are bought, the cheapest gold a Favor first (CRATE-07, 07a), until the Favor held and coming covers it,
-- Gold paying them whatever minutes they save (the reserve kept: training, repairs); its Favor is kept for it (as 19b
-- keeps one's). With nothing on that list nothing is bought.
function F.pushOn(key)
    local s
    if key then s = (F:charsSaved() or {})[key] else s = F:charSaved() end
    return type(s) == 'table' and s.push == true
end
function F.pushTarget(list)
    local best
    for _, x in ipairs(list or {}) do
        if (x.day or 0) > 0 and (not best or x.day > best.day or (x.day == best.day and x.item < best.item)) then best = x end
    end
    return best
end

local cache, building = nil, false
local gen = 0
local function bump() gen = gen + 1 end
local fillOpened, openedAt = {}, nil

local function nearest(kind)
    local best, bestYd
    for _, id in ipairs(FS.ask('World', 'places', kind) or {}) do
        local n = FS.ask('World', 'npc', id)
        local yd = n and n.map and (kind ~= 'house' or not FS.ask('Auction', 'neutral', n.name)) and FS.ask('Travel', 'yards', n)
        if yd and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
    end
    return best, bestYd
end
local function houseOpen() return FS.ask('Auction', 'houseOpen') == true end

-- The plan's first part, worked out again when the bags, the bank or what it reads change: the crates held and their
-- fills, the crates to buy with theirs, Gold's asks and the house's checks.
local function build(c)
    local p = {at = now(), bags = c.bags, bank = c.bank, gen = gen, claims = {}, sets = {}, spend = {}, checks = {}}
    local key = me()
    local level = c.level or 0
    local s = F:charSaved() or {}
    local held = heldFavor(key)
    p.held = held
    -- what is on its way from the house counts as held (AH-48); each unit counts once, for the first that takes it
    local wayLeft = {}
    for _, t in ipairs(FS.ask('Bought', 'onTheWay') or {}) do
        if t.item then wayLeft[tostring(t.item)] = (wayLeft[tostring(t.item)] or 0) + (t.count or 0) end
    end
    local function onWay(item) return wayLeft[item] or 0 end
    local function takeWay(item, n)
        local t = math.min(onWay(item), math.max(0, n))
        wayLeft[item] = onWay(item) - t
        return t
    end
    -- the items a crate's fill may use: every bundle of every crate (held or to buy)
    local items = {}
    for id in pairs(F.CRATES) do for _, b in ipairs(F.bundles(id)) do items[b.item] = true end end
    for item, h in pairs(held) do
        if h.kind == 'waylaid' then for _, b in ipairs(F.bundles(idOf(item))) do items[b.item] = true end end
    end
    -- what other modules keep matters only with a crate to fill or at the house: else every material counts as kept
    -- (the crates to buy are priced at what their fills cost to buy), so a bag change asks no other module (OTHER-14)
    local needSpare = houseOpen()
    for _, h in pairs(held) do if h.kind == 'waylaid' then needSpare = true end end
    local reserved = needSpare and reservedBy(items) or setmetatable({}, {__index = function() return math.huge end})
    p.reserved = reserved
    -- CRATE-11a, 11b: what was bought to fill a crate is that crate's (as far as its crates take), never another's
    local bought = s.fillBought or {}
    local spareLeft = {}
    local function spare(item)
        if spareLeft[item] == nil then
            local h = count(item, 'bags') + count(item, 'bank')
            local kept = math.min(h, tonumber(bought[item]) or 0)
            spareLeft[item] = math.max(kept, h - (reserved[item] or 0))
        end
        return spareLeft[item]
    end
    local function use(item, n)
        local u = math.min(spare(item), math.max(0, n))
        spareLeft[item] = spare(item) - u
        return u
    end
    -- CRATE-11: a bundle's cost, what is spare counting at what it would sell for, the rest at the cheapest buy
    local function bundleCost(b, n)
        local need = b.count * (n or 1)
        local have = math.min(spare(b.item), need)
        local rest = need - have
        local cost = have > 0 and have * sellValue(b.item) or 0
        if rest > 0 then
            local u = buyUnit(b.item)
            if not u then return nil end                         -- never chosen on a guess
            cost = cost + rest * u
        end
        return cost
    end
    local function cheapest(id, n)
        local best
        for _, b in ipairs(F.bundles(id)) do
            local cost = bundleCost(b, n)
            if cost and (not best or cost < best.cost) then best = {item = b.item, count = b.count, name = b.name, cost = cost} end
        end
        return best
    end
    local have = F.favor(key) or 0
    -- the crates held, and the fills they take (CRATE-05: the crates held are filled first)
    p.fills = {}
    local order = {}
    for item in pairs(held) do order[#order + 1] = item end
    table.sort(order)
    for _, item in ipairs(order) do
        local h = held[item]
        local id = idOf(item)
        local to = (h.kind == 'waylaid' and not h.bound) and F.taker(id, key) or nil                -- CRATE-02c
        local writ = h.kind == 'other' and not h.bound and F.isSealedWrit(item)                    -- CRATE-02d
        if writ then to = F.writTaker(id, key) end
        if writ then
            if to then
                p.mails = p.mails or {}
                p.mails[#p.mails + 1] = {item = item, id = id, n = h.n, to = to, name = nameOf(item), writ = true}
            end
        elseif h.kind == 'sealed' then
            local i = info(item)
            have = have + (F.favorOf(i and i.name, i and i.quality) or 0) * h.n
        elseif to then                                                                              -- CRATE-02c
            local cr = F.crate(id)
            p.mails = p.mails or {}
            p.mails[#p.mails + 1] = {item = item, id = id, n = h.n, to = to, name = cr and cr.name or nameOf(item)}
        elseif h.kind == 'waylaid' then
            local cr = F.crate(id)
            local coming = takeWay(tostring(id), math.huge)
            local n = h.n + coming
            have = have + ((cr and cr.favor) or 0) * n
            local f = {item = item, id = id, name = cr and cr.name or nameOf(item), favor = cr and cr.favor, n = n, now = h.n,
                       bags = h.bags, slots = h.slots, ready = 0}
            if cr and cr.level and level < cr.level then
                f.open = cr.level                                    -- CRATE-08: it waits for the level that opens it
            else
                f.bundle = cheapest(id, n)
                if f.bundle then
                    local b = f.bundle
                    f.use = use(b.item, n * b.count)
                    f.ready = math.min(h.n, math.floor(f.use / b.count))     -- CRATE-10b: as far as it can be brought now
                    f.way = takeWay(b.item, n * b.count - f.use)            -- CRATE-10b: what is on its way counts too
                    f.short = n * b.count - f.use - f.way
                end
            end
            p.fills[#p.fills + 1] = f
        end
    end
    p.have = have
    -- the crates this character can open, best Favor per gold first (CRATE-07, 07a, 08)
    local cands = {}
    for id in pairs(F.CRATES) do
        local cr = F.crate(id)
        if cr and cr.favor and cr.level and level >= cr.level then
            local price = F.normal(id)
            local b = price and cheapest(id, 1)
            if b then
                cr.price, cr.bundle, cr.refund = price, b, cr.favor * F.REFUND
                cr.per = (price + b.cost - cr.refund) / cr.favor
                cands[#cands + 1] = cr
            end
        end
    end
    table.sort(cands, function(a, b) if a.per ~= b.per then return a.per < b.per end return a.id < b.id end)
    p.cands = cands
    local gpf = cands[1] and math.max(0, cands[1].per) or nil       -- CRATE-07a: never under nothing
    p.gpf = gpf
    -- CRATE-04a: the Favor the gold-first recipes need (ready, or within 10 skill) less what he holds and his crates pay;
    -- CRATE-04c: for a cheap crate, the recipes within 50 skill
    local list = demandOf(key, gpf)
    p.recipes = list
    local near, short = uncovered(list, have, function(x) return x.ready or x.soon end)
    local far, stock = uncovered(list, have, function(x) return x.able and x.gap <= F.STOCK_SKILL end)
    p.short, p.stock = short, stock
    -- CRATE-25: the Favor push: its recipe's Favor less what he holds and his crates pay
    if s.push == true then
        local tg = F.pushTarget(list)
        p.push = {target = tg, short = tg and math.max(0, tg.favor - have) or 0}
    end
    local pushShort = p.push and p.push.short or 0
    local function setOf(t) p.sets[#p.sets + 1] = t; return t end
    -- the held crates' fills to buy: worth what their Favor and turn-in pay, and at least what they cost (CRATE-11: "if we
    -- just need to save for it thats fine")
    for _, f in ipairs(p.fills) do
        if f.bundle and (f.short or 0) > 0 then
            local o, why = fillOffer(f.bundle.item, f.short)
            local set = setOf({id = 'fill:' .. f.id, crate = f.id, name = f.name, k = 0, held = f.n, bundle = f.bundle,
                               fill = f.short, way = f.way or 0, fillCap = o and o.cap, live = o and o.live, why = why,
                               takes = f.n * f.bundle.count, always = p.push ~= nil and p.push.target ~= nil or nil})
            if o then
                set.cost = o.cost
                set.value = math.max(f.n * (f.favor or 0) * (F.REFUND + (gpf or 0)), set.cost * F.HELD_FILL)
            end
        end
    end
    -- crates bought, each with its fill (CRATE-05, 06, 07): only while the recipes are short of Favor, but a nearly free one
    local gap, stockGap = math.max(short, pushShort), stock                                    -- CRATE-25
    local lastBuy = s.crateBought or {}
    for _, cr in ipairs(cands) do
        local b = cr.bundle
        local cap = math.floor(cr.price * F.OVER)                   -- CRATE-06: at most 15% over its normal price
        local c = check(cr.id)
        local units, freeUnits, freeCap = 0, 0, nil
        if c then
            units, _, cr.unit = within(c, cap, math.huge)
            -- CRATE-04d: nearly free: the turn-in pays back 90% of the crate and its fill (bought, or held at its worth)
            freeCap = math.floor(cr.refund / (1 - F.FREE_SHARE) - (b.cost or 0))
            if freeCap > 0 then freeUnits = within(c, math.min(cap, freeCap), math.huge) end
        end
        cr.live = c ~= nil
        local cheap = cr.unit and cr.unit <= cr.price * F.CHEAP                                  -- CRATE-04c
        local want = cheap and math.max(gap, stockGap) or gap
        local k, free = 0, false
        if freeUnits > 0 then
            k, free = freeUnits, true                                -- CRATE-04d: every one listed at or under its cap
        elseif want > 0 then
            k = math.ceil(want / cr.favor)                           -- CRATE-04a: no more crates than the Favor short
            if c then k = math.min(k, units) end
        end
        if k > 0 then
            local fillNeed = k * b.count
            local u = use(b.item, fillNeed)
            local way = takeWay(b.item, fillNeed - u)
            local fill = fillNeed - u - way
            local o, why = fillOffer(b.item, fill)
            local crateCap = free and math.min(cap, freeCap) or cap
            local crateCost = cr.price * k
            if c then local _, cost = within(c, crateCap, k); crateCost = cost end
            local set = setOf({id = 'crate:' .. cr.id, crate = cr.id, name = cr.name, k = k, bundle = b, fill = fill, use = u,
                               way = way, takes = fillNeed, fillCap = o and o.cap, crateCap = crateCap, crateCost = crateCost,
                               live = c ~= nil, free = free, favor = cr.favor, refund = cr.refund, per = cr.per, why = why,
                               always = pushShort > 0 or nil})
            if o then
                set.cost = crateCost + o.cost
                local v = k * cr.refund + worth(cheap and far or near, k * cr.favor, gpf)
                if free then v = math.max(v, set.cost * F.FREE_WORTH) end
                set.value = v
            end
            gap, stockGap = math.max(0, gap - k * cr.favor), math.max(0, stockGap - k * cr.favor)
            -- CRATE-24: not bought again just after a buy, until the house's next look shows what is left
            local lb = lastBuy[tostring(cr.id)]
            if lb and not (c and (c.at or 0) > lb) then set.recent = true end
        end
    end
    -- Gold's asks (MONEY-27: gold pays for crates and fills; the Favor they earn back is what they save him, as minutes)
    for _, set in ipairs(p.sets) do
        if set.cost and set.cost > 0 and set.value then
            set.gold = 'favor:' .. set.id
            set.minutes = FS.ask('Gold', 'minutes', set.value) or 0
            set.words = set.k > 0 and string.format('Buy %d %s and its fill at the house', set.k, set.name)
                or string.format('Buy %d %s to fill your %s', set.fill, tostring(set.bundle.name), set.name)
            set.whyText = set.k > 0 and string.format(
                "%sFor Merchant's Favor: %s filled with %d %s pays %d Favor and %s back when turned in (%s a Favor)",
                set.free and 'Nearly free! ' or '', set.name, set.bundle.count, tostring(set.bundle.name), set.favor,
                money(set.refund), money(math.max(0, set.per or 0)))
                or string.format('To fill your %s (CRATE-05, 11)', set.name)
            if set.always then                                                                  -- CRATE-25
                set.whyText = set.whyText .. string.format(' (the Favor push, for %s)', tostring(nameOf(p.push.target.item)))
            end
            p.spend[#p.spend + 1] = {id = set.gold, cost = set.cost, minutes = set.minutes, words = set.words, why = set.whyText,
                                     always = set.always}
        end
    end
    -- the house's checks: the best crates while Favor is short, and every one that could be nearly free (CRATE-04e)
    local seen = {}
    local function checkOf(item, why)
        if not seen[item] then seen[item] = true; p.checks[#p.checks + 1] = {item = item, order = 2, why = why} end
    end
    for i, cr in ipairs(cands) do
        local couldBeFree = cr.refund / (1 - F.FREE_SHARE) - (cr.bundle.cost or 0) >= 1
        if ((short > 0 or pushShort > 0) and i <= F.WATCH) or couldBeFree then
            checkOf(tostring(cr.id), "Merchant's Favor: " .. cr.name .. (couldBeFree and ' (could be nearly free, CRATE-04e)' or ''))
            if spare(cr.bundle.item) < cr.bundle.count then checkOf(cr.bundle.item, 'To fill ' .. cr.name) end
        end
    end
    -- what the crates keep (CRATE-02, 08, 10, 10b, 11, 15, 15a)
    local filling = false
    for _, f in ipairs(p.fills) do if f.ready > 0 then filling = true end end
    p.filling = filling
    local claims = p.claims
    local NEVER = {'sell', 'mail', 'destroy'}
    local mailed = {}                                                                            -- CRATE-02d
    for _, m in ipairs(p.mails or {}) do mailed[m.item] = true end
    for _, item in ipairs(order) do
        local h = held[item]
        if h.kind == 'sealed' then
            -- CRATE-15a: while a crate is still to be filled the sealed ones stay where they are; then all go in the bank
            claims[#claims + 1] = {item = item, where = filling and 'any' or 'bank', never = NEVER,
                                   why = filling and 'A sealed crate: it stays put until every crate is filled, then all go in the bank (CRATE-15a)'
                                       or 'A sealed crate waits in the bank until five go in (CRATE-15)'}
        elseif h.kind == 'other' and not mailed[item] then
            claims[#claims + 1] = {item = item, where = 'any', never = NEVER, why = "Merchant's Favor: never sold (CRATE-02)"}
        end
    end
    for _, m in ipairs(p.mails or {}) do                                                         -- CRATE-02c, 02d
        local who = tostring(m.to):match('^(.-)%-') or tostring(m.to)
        claims[#claims + 1] = {item = m.item, count = m.n, where = 'bags', mail = m.n, never = {'sell', 'destroy'},
                               why = m.writ and string.format("Merchant's Favor: mailed to %s, whose Favor recipes earn the "
                                   .. "most gold: its order pays Commerce Authority reputation (CRATE-02d)", who)
                                   or string.format("Merchant's Favor: mailed to %s, who has Favor recipes to buy; you have none (CRATE-02c)", who)}
    end
    for _, f in ipairs(p.fills) do
        if f.ready > 0 then
            claims[#claims + 1] = {item = f.item, count = f.ready, where = 'bags', never = NEVER,
                                   why = "Merchant's Favor: fill it with " .. f.bundle.count .. ' ' .. tostring(f.bundle.name) .. ' (CRATE-10)'}
        end
        if f.now > f.ready then
            claims[#claims + 1] = {item = f.item, where = 'bank', never = NEVER,
                                   why = f.open and ("Merchant's Favor: opens at level " .. f.open .. '; waits in the bank (CRATE-08)')
                                       or "Merchant's Favor: waits in the bank for its bundle (CRATE-10)"}
        end
        if f.bundle and (f.use or 0) > 0 then
            local inBags = math.min(f.use, f.ready * f.bundle.count)
            if inBags > 0 then
                claims[#claims + 1] = {item = f.bundle.item, count = inBags, where = 'bags', never = NEVER,
                                       why = 'To fill ' .. tostring(f.name) .. ' (CRATE-10)'}
            end
            if f.use > inBags then
                claims[#claims + 1] = {item = f.bundle.item, count = f.use - inBags, where = 'any', never = NEVER,
                                       why = 'Kept to fill ' .. tostring(f.name) .. ' (CRATE-11)'}
            end
        end
    end
    -- CRATE-11b: what was bought to fill the crates is theirs as far as they take; the rest is anyone's again
    local takes = {}
    for _, f in ipairs(p.fills) do if f.bundle then takes[f.bundle.item] = (takes[f.bundle.item] or 0) + f.n * f.bundle.count end end
    for _, set in ipairs(p.sets) do if set.k > 0 then takes[set.bundle.item] = (takes[set.bundle.item] or 0) + set.takes end end
    p.kept, p.keepBought = {}, {}
    for item, n in pairs(bought) do
        local k = math.min(tonumber(n) or 0, takes[item] or 0)
        if k > 0 then
            p.keepBought[item] = k                                   -- the crates' share of what was bought for them
            local h = count(item, 'bags') + count(item, 'bank')
            if h > 0 then p.kept[item] = math.min(k, h) end          -- what of it is held now (the rest still comes)
        end
    end
    -- the fill on To do (CRATE-13, 14): a crate in the bags whose cheapest bundle alone is there
    for _, f in ipairs(p.fills) do
        if not p.fill and f.ready > 0 and f.bags > 0 and f.bundle and count(f.bundle.item, 'bags') >= f.bundle.count then
            local other
            for _, o in ipairs(F.bundles(f.id)) do
                if o.item ~= f.bundle.item and count(o.item, 'bags') >= o.count then other = o; break end
            end
            p.fill = {f = f, slot = f.slots[1], other = other}
            if other then
                -- CRATE-13, 13a: another bundle in the bags goes in the bank first, so the crate takes the cheaper one
                claims[#claims + 1] = {item = other.item, where = 'bank', never = {'sell', 'destroy'},
                                       why = 'Banked first: ' .. tostring(f.name) .. ' would take it instead of the cheaper '
                                           .. f.bundle.count .. ' ' .. tostring(f.bundle.name) .. ' (CRATE-13)'}
            end
        end
    end
    return p
end

-- The plan's second part, worked out again whenever Gold plans: which sets Gold paid for, the buys they make at the
-- house (houseBuys, `funds`: Favor's own ask paid for them), what those keep, and CRATE-23's line.
local function finish(p, goldPlan)
    p.goldPlan = goldPlan or false
    p.buys, p.fundClaims, p.none = {}, {}, nil
    local paid, waits = {}, {}
    for _, a in ipairs(goldPlan or {}) do paid[a.id], waits[a.id] = a.paid == true, a.waits end
    local _, houseYd = nearest('house')
    local open = houseOpen()
    p.nearHouse = open or (houseYd ~= nil and houseYd <= F.HOUSE_NEAR)                   -- CRATE-24, CITY-21
    local byItem = {}
    local function add(item, n, max, why)
        if n <= 0 then return end
        local w = byItem[item]
        if not w then
            w = {item = item, count = 0, maxUnit = max, why = why, urgency = 'soon', funds = true, minutes = 0}
            byItem[item] = w
            p.buys[#p.buys + 1] = w
        end
        w.count = w.count + n
        if max and (not w.maxUnit or max < w.maxUnit) then w.maxUnit = max end
    end
    for _, set in ipairs(p.sets) do
        set.funded = set.gold ~= nil and paid[set.gold] == true
        if set.funded and (set.k == 0 or p.nearHouse) then
            -- what is on its way is counted by Buying (AH-48): the want asks for it too, so it is not bought again
            add(set.bundle.item, (set.fill or 0) + (set.way or 0), set.fillCap, 'To fill ' .. (set.k > 0 and (set.k .. ' ') or 'your ') .. set.name)
            -- CRATE-05: the crate once its fill is held or on its way: never an empty crate
            if set.k > 0 and (set.fill or 0) <= 0 and not set.recent then
                add(tostring(set.crate), set.k + (FS.ask('Bought', 'transit', tostring(set.crate)) or 0), set.crateCap, set.whyText)
            end
        end
        if set.funded and set.k > 0 and (set.use or 0) > 0 then
            p.fundClaims[#p.fundClaims + 1] = {item = set.bundle.item, count = set.use, where = 'any', never = {'sell', 'mail', 'destroy'},
                                               why = 'To fill ' .. set.name .. ', bought at the house (CRATE-11)'}
        end
    end
    -- CRATE-23: at the house with Favor short and no crate to buy, why, naming the best crate and the gold spare
    local best = p.cands and p.cands[1]
    if open and ((p.short or 0) > 0 or (p.push and p.push.short or 0) > 0) and best then
        local any, set = false, nil
        for _, x in ipairs(p.sets) do
            if x.k > 0 and x.funded and not x.why then any = true end
            if x.k > 0 and x.crate == best.id then set = x end
        end
        if not any then
            local why
            if set and set.why then why = set.why
            elseif set and set.gold then why = waits[set.gold] or 'waits for gold'
            elseif not best.live then why = 'not checked at the house yet'
            else why = 'none at a good price' end
            p.none = {why = why, text = string.format("Best now: %s, %s with its fill for %d Merchant's Favor (%s a Favor); your spare gold: %s",
                best.name, money(best.price + (best.bundle.cost or 0)), best.favor, money(math.max(0, best.per)),
                money(FS.ask('Gold', 'spendable') or 0))}
        end
    end
    return p
end

local EMPTY = {claims = {}, fundClaims = {}, sets = {}, spend = {}, buys = {}, checks = {}, fills = {}, kept = {}, keepBought = {}, recipes = {},
               short = 0, stock = 0}
function F.plan()
    local c = FS.ask('Characters', 'me') or {}
    local p = cache
    if not (p and p.bank == c.bank and p.gen == gen and now() - p.at < F.FRESH) then
        if building then return cache or EMPTY end                -- asked again from inside: what was last worked out
        building = true
        local ok, res = pcall(build, c)
        building = false
        if not ok then error(res, 0) end
        p, cache = res, res
        p.goldPlan = nil
    end
    local gp = FS.ask('Gold', 'plan')
    if p.goldPlan == nil or p.goldPlan ~= (gp or false) then finish(p, gp) end
    return p
end

------------------------------------------------------------------------------------------------------------ claims
-- Every Favor item, bags and bank, is never sold, mailed or destroyed; for the character playing also its crates' fills.
F:answer('claims', function(key)
    if not key or key == me() then
        local out = {}
        -- 11-29 (his debug: 505 ms of slow frames were this ask building the whole crate plan for Bags): the plan last
        -- built (Favor builds it again on its own events), the plan only when none was ever built
        local p = cache or F.plan()
        for _, c in ipairs(p.claims) do out[#out + 1] = c end
        for _, c in ipairs(p.fundClaims or {}) do out[#out + 1] = c end
        return out
    end
    local out = {}
    for item, h in pairs(heldFavor(key)) do
        out[#out + 1] = {item = item, where = h.kind == 'sealed' and 'bank' or 'any', never = {'sell', 'mail', 'destroy'},
                         why = h.kind == 'sealed' and 'A sealed crate waits in the bank until five go in (CRATE-15)'
                             or "Merchant's Favor: never sold (CRATE-02)"}
    end
    return out
end)

-- CRATE-11a, 11b: what was bought to fill a crate and is still that crate's: no craft plan counts it as its own.
F:answer('kept', function(item, key)
    if key and key ~= me() then return 0 end
    return F.plan().kept[tostring(idOf(item) or item)] or 0
end)
F:answer('keptAll', function(key)
    if key and key ~= me() then return {} end
    local s = F:charSaved()
    if not (s and s.fillBought and next(s.fillBought)) then return {} end     -- nothing bought for a crate: no plan asked
    local out = {}
    for k, n in pairs(F.plan().kept) do out[k] = n end
    return out
end)

-------------------------------------------------------------------------------------------------- the turn-in
local giver
local function giverPlace()
    if giver then return giver end
    local side = FS.game.side()
    local n = FS.ask('World', 'npc', F.GIVER_NPC[side])                                  -- CRATE-16a
    if n and n.map and n.x and n.y then
        giver = {map = n.map, x = n.x, y = n.y, name = n.name or F.GIVER[side], npc = n.id}
        return giver
    end
    local name = F.GIVER[side]
    for _, r in ipairs(FS.ask('Quest data', 'find', name:lower()) or {}) do
        if r.name == name and r.place then giver = r.place; return giver end
    end
end
local function atCommerce()
    local place = giverPlace()
    local yd = place and FS.ask('Travel', 'yards', place)
    return yd ~= nil and yd <= F.NEAR, place
end

-- DATA-08b, CRATE-16 (11-17, "yes on all 3"): the camp's banker comes and goes (a mailbox on other days). On a day it was
-- seen there (by him or the others sharing) the sealed crates come out of that bank next door; else out of a real bank
-- before the trip, and they ride in the bags until handed in.
local function campBank() return FS.ask('World', 'campToday', 'bank') == true end
local function batchOf(n) return math.floor(n / F.TURN_IN_AT) * F.TURN_IN_AT end   -- CRATE-16: 5 at a time
local function sealedIn(held, where)
    local n = 0
    for _, h in pairs(held) do if h.kind == 'sealed' then n = n + (where and h[where] or h.n) end end
    return n
end
F:answer('stock', function(key)
    if key and key ~= me() then
        -- CRATE-02c: the crates this character mails, as the taker's ask (Mail sends what a `stock` by mail asks)
        local out = {}
        for _, m in ipairs((cache or F.plan()).mails or {}) do
            if m.to == key then
                out[#out + 1] = {item = m.item, bags = count(m.item, nil, key) + m.n, get = {'mail'}, urgency = 'soon',
                                 why = m.writ and string.format("%s: Commerce Authority reputation for your Favor recipes (CRATE-02d)", tostring(m.name))
                                     or string.format("%s: Favor for its recipes; the one holding it has none to buy (CRATE-02c)", tostring(m.name))}
            end
        end
        return out
    end
    local here = atCommerce()
    -- 11-29: only the sealed crates held count here; the whole crate plan (14 ms in the test game, every bag change) is
    -- not worked out for them
    local held = heldFavor(me())
    local n = sealedIn(held)
    local camp = campBank()
    if n < F.TURN_IN_AT or (camp and not here) then return {} end
    local order = {}
    for item, h in pairs(held) do if h.kind == 'sealed' then order[#order + 1] = item end end
    table.sort(order)
    local out, left = {}, batchOf(n)
    for _, item in ipairs(order) do
        local take = math.min(held[item].n, left)
        left = left - take
        if take > 0 then
            out[#out + 1] = {item = item, bags = take, get = {'bank'}, urgency = 'now',
                             why = camp and ('To hand to ' .. F.GIVER[FS.game.side()] .. ', next door (CRATE-16)')
                                 or ("To hand to " .. F.GIVER[FS.game.side()] .. "; out of the bank now, as the camp's banker isn't there every day (CRATE-16, DATA-08b)")}
        end
    end
    return out
end)

--------------------------------------------------------------------------------------------- gold and the house
-- MONEY-27 (Favor and gold buy different things): gold pays for crates and their fills at the house, through Gold's needs
-- by value: what a buy saves him is the gold its Favor earns back, as minutes.
-- 11-29 (his stutter: Gold's plan asked this and the whole crate plan was built on every bag change): crates are bought
-- at the house, so away from it the plan last built answers; at the house it is built fresh.
local function planNow() if houseOpen() or not cache then return F.plan() end; return cache end
F:answer('spend', function(key)
    if key and key ~= me() then return {} end
    return planNow().spend
end)
F:answer('houseBuys', function(key)
    if key and key ~= me() then return {} end
    return planNow().buys
end)
F:answer('houseChecks', function()
    if not houseOpen() then return {} end
    return F.plan().checks
end)

----------------------------------------------------------------------------------------------- Favor recipes bought
-- CRATE-19a, 19b, 20 (with MONEY-27: Favor is spent only on what Favor buys): at a vendor that sells one of the gold-first
-- recipes for Favor, the recipes ready to learn are bought on his press, quickest payback first; a better one coming
-- within 10 skill keeps its Favor (19b). Certifications are never bought (CRATE-21).
local merchant = {open = false}
-- The gold-first recipe to buy now, quickest payback first, with the Favor a better one coming keeps (19b); only one this
-- vendor sells when `sold` is given: {x, row}.
function F.favorPick(sold)
    local left = F.favor() or 0
    local p = F.plan()
    local tg = p.push and p.push.target                                                       -- CRATE-25
    if tg then
        if tg.ready and tg.favor <= left and (not sold or sold[tg.item]) then return {x = tg, row = sold and sold[tg.item]} end
        left = left - tg.favor
    end
    for _, x in ipairs(p.recipes or {}) do
        if x == tg then x = {} end
        if x.soon and x.favor <= left then left = left - x.favor end
        if x.ready and x.favor <= left then
            local r = sold and sold[x.item]
            if not sold or r then return {x = x, row = r} end
            left = left - x.favor
        end
    end
    return nil
end
function F.favorBuy()
    if not merchant.open then return nil end
    local sold = {}
    for _, r in ipairs(merchant.rows or {}) do sold[tostring(r.id)] = r end
    return F.favorPick(sold)
end
-- CRATE-19c: where a recipe's Favor vendor stands (the quest data's npc), for the row that leads there.
local function vendorPlace(npc)
    local n = npc and FS.ask('World', 'npc', npc)
    if not (n and n.map and n.x and n.y) then return nil end
    return {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.id or npc}
end

--------------------------------------------------------------------------------------------------------- the rows
local function bankPlace()
    local n, yd = nearest('bank')
    if not n then return nil end
    return {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.id}, yd
end
-- CRATE-14b, 14c, 14d, OTHER-14f: the bags opened for a crate's fill; in gamepad style a chat line asks him to.
local function openBags(words)
    if FS.game.inCombat() then return end
    if openedAt and now() - openedAt < F.OPEN_GAP then return end
    openedAt = now()
    if FS.game.gamepad() then
        FS.game.say('Open your bags to ' .. tostring(words):gsub('^Fill', 'fill') .. '.')
        return
    end
    FS.game.openAllBags()
end

local spendSig
function F.update(rowsOnly)
    local p = (rowsOnly == true and cache) or F.plan()                -- OTHER-11t: the rows again from the plan there is
    -- the fill (CRATE-13, 14)
    local fl = p.fill
    if fl then
        local f = fl.f
        local words = 'Fill ' .. tostring(f.name) .. ' (' .. f.bundle.count .. ' ' .. tostring(f.bundle.name) .. ')'
        -- CRATE-14e (12-02, "Fill Waylaid Crate was in the wrong spot in my bags... it had me equip a cloth piece of armor
        -- instead"): the button uses the crate by its item, never a bag slot a clean-up can move another item into
        local need = {words = words, urgency = 'now', why = 'Its bundle is in your bags (CRATE-13); then it waits in the bank to be turned in',
                      act = {type = 'item', item = 'item:' .. tostring(f.id)}}
        local inTown = FS.ask('Travel', 'inTown') == true
        local bank, yd = bankPlace()
        local reach = (FS.setting('Travel', 'townYards') or 150) * 4
        if fl.other then
            need.act = nil
            need.wait = 'Bank the ' .. fl.other.count .. ' ' .. tostring(fl.other.name) .. ' first, so the crate takes the cheaper '
                .. f.bundle.count .. ' ' .. tostring(f.bundle.name) .. ' (CRATE-13)'
        elseif inTown and bank and yd and yd <= reach and not FS.ask('Characters', 'bankOpen') and yd > F.AT_BANK then
            -- CRATE-14a: in a city the crate is filled at the bank, so the sealed crate goes in on the same visit
            need.act, need.urgency, need.place = nil, 'soon', bank
            need.why = 'Filled at the bank, so the sealed crate goes in on the same visit (CRATE-14a)'
        end
        F:need('fill', need)
        -- CRATE-14b, 14c: the bags open once for each crate whose fill can be done where he stands
        local k = tostring(f.item) .. '|' .. fl.slot.bag .. ':' .. fl.slot.slot
        if need.act and not fillOpened[k] then fillOpened[k] = true; openBags(words) end
    else
        F:drop('fill')
    end
    -- the turn-in (CRATE-16, 17): 5 at a time; with no camp banker seen today the trip waits until they ride in the bags
    local batch = batchOf(sealedIn(p.held or {}))
    local here, place = atCommerce()
    local camp = campBank()
    if batch > 0 and place and (camp or here or sealedIn(p.held or {}, 'bags') >= batch) then
        F:need('turnIn', {words = 'Turn in ' .. batch .. ' sealed crates · ' .. tostring(place.name), urgency = here and 'now' or 'soon',
                          why = batch .. " sealed crates for Merchant's Favor at the Commerce Authority (CRATE-16)"
                              .. (camp and '; the bank next door holds them until you are there (its banker was there today)' or ''),
                          place = place})
    else
        F:drop('turnIn')
    end
    -- CRATE-23: at the house, no crate to buy
    if p.none then
        F:need('none', {words = 'Waylaid Crates: ' .. p.none.why, urgency = 'now', wait = p.none.why, why = p.none.text})
    else
        F:drop('none')
    end
    -- CRATE-19a: a Favor recipe at its vendor; CRATE-19c: at the Commerce Authority, the row leads to that vendor
    local fb = F.favorBuy()
    local vendor
    if not fb and here then
        fb = F.favorPick()
        vendor = fb and vendorPlace(fb.x.npc)
        if not vendor then fb = nil end
    end
    if fb then
        local why = string.format("For gold: %s sells about %d a day; making a tenth of that earns about %s a day%s. It costs %d of your %d Merchant's Favor (CRATE-19a)",
            tostring(nameOf(fb.x.product)), math.floor((fb.x.perDay or 0) + 0.5), money(fb.x.day),
            fb.x.payback and string.format(', paying its Favor back in %.0f days', fb.x.payback) or '',
            fb.x.favor, F.favor() or 0)
        local words = string.format('Buy %s for %d Favor', tostring(nameOf(fb.x.item)), fb.x.favor)
        if vendor then
            words = words .. ' · ' .. tostring(vendor.name)
            why = why .. '; ' .. tostring(vendor.name) .. ' sells it here at the Commerce Authority (CRATE-19c)'
        end
        F:need('favorBuy', {words = words, urgency = 'now', why = why, place = vendor})
    else
        F:drop('favorBuy')
    end
    -- Gold weighs the crates again when what they cost or earn has changed
    local sig = {}
    for _, a in ipairs(p.spend) do sig[#sig + 1] = a.id .. ':' .. a.cost .. ':' .. math.floor(a.minutes or 0) end
    for _, w in ipairs(p.buys) do sig[#sig + 1] = w.item .. 'x' .. w.count end
    sig = table.concat(sig, ',')
    if sig ~= spendSig then
        spendSig = sig
        F:announce('spendChanged')
    end
end

---------------------------------------------------------------------------------------------------------- events
-- What Buying bought for a crate: its fill is the crate's (CRATE-11a); a crate is not bought again until the house looks
-- again (CRATE-24).
F:listen('Buying.bought', function(b)
    if type(b) ~= 'table' or b.by ~= F.name then return end
    local s = F:charSaved()
    local item = tostring(b.item)
    if F.CRATES[tonumber(item)] then
        s.crateBought = s.crateBought or {}
        s.crateBought[item] = stamp()
    else
        s.fillBought = s.fillBought or {}
        s.fillBought[item] = (s.fillBought[item] or 0) + (b.n or 0)
    end
    bump()
    F.update()
end)
-- What the crates no longer take of a fill bought for them is anyone's again (CRATE-11b).
local function tidy()
    local s = F:charSaved()
    if not (s and s.fillBought) then return end
    local p = F.plan()
    for item in pairs(s.fillBought) do
        local k = (p.keepBought or {})[item]
        if not k or k <= 0 then s.fillBought[item] = nil else s.fillBought[item] = k end
    end
end

-- A crate's tooltip read when it is in the bags (CRATE-10).
local function readHeld()
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if F.kind(e.item) == 'waylaid' then readBundles(idOf(e.item), bag, slot) end
        end
    end
end

F:listen('Director.pressed', function(owner, key)
    if owner ~= F.name then return end
    if key == 'fill' then
        local p = F.plan()
        local fl = p.fill
        if fl and not fl.other then
            -- CRATE-14d: each press on a crate's fill opens the bags too, also after he closed them
            openBags('Fill ' .. tostring(fl.f.name))
        elseif fl and not FS.ask('Characters', 'bankOpen') then
            FS.game.say('Fill ' .. tostring(fl.f.name) .. ' at the bank: the arrow points to it.')
        end
    elseif key == 'favorBuy' then
        local fb = F.favorBuy()
        if fb and merchant.open then
            FS.game.buy(fb.row.index, 1)
            FS.game.say(string.format("Bought %s for %d Merchant's Favor.", tostring(nameOf(fb.x.item)), fb.x.favor))
            F:after(F.READ_AFTER, readFavor, 'favor read')
        end
    end
end)

F:answer('favor', function(key) return F.favor(key) end)
F:answer('crate', function(id) return F.crate(id) end)          -- CRATE-08, 09: a crate kind
F:answer('offers', function(item) return F.offers(item) end)
-- CRATE-22: the Favor a vendor asks for an item (the cheapest when no vendor is named).
F:answer('costAt', function(item, npc)
    for _, o in ipairs(F.offers(item)) do if not npc or tostring(o.npc) == tostring(npc) then return o.favor end end
end)
-- CRATE-22: the tooltip's words, "30 at Stondry Darkhammer (Friendly); you have 45", or nothing.
F:answer('tip', function(item)
    local o = F.offers(item)[1]
    if not o then return nil end
    local st = o.standing and F.STANDING_NAME[o.standing]
    local have = F.favor()
    local tip = string.format('%d at %s%s%s', o.favor, tostring(o.name or 'its vendor'), st and (' (' .. st .. ')') or '',
        have and ('; you have ' .. have) or '')
    -- CRATE-25: what the Favor push saves for, on anything else sold for Favor (a Forged Delivery Receipt too)
    local push = F.pushOn() and F.plan().push
    local tg = push and push.target
    if tg and tostring(idOf(item) or item) ~= tg.item then
        tip = tip .. string.format('. The Favor push is saving %d Favor for %s', tg.favor, tostring(nameOf(tg.item)))
    end
    return tip
end)
-- CRATE-25: the Favor push's state for the menu: {on, name, favor, short}
F:answer('push', function()
    if not F.pushOn() then return {on = false} end
    local push = F.plan().push or {}
    local tg = push.target
    return {on = true, name = tg and nameOf(tg.item) or nil, favor = tg and tg.favor or nil, short = push.short or 0}
end)
-- CRATE-25a (12-13, the push's line on a character with nothing to save for: "favor push chat says, none of your crafts
-- favor recipes makes something our scans saw sell. so nothing bought"): with no recipe to save for, the line says why,
-- as CRATE-19a's list found it: no craft of this character's has Favor recipes (or its leveling is switched off); the
-- craft's recipe list never read; no Favor recipe vendor's prices read for it; the products that sell earning nothing
-- over their parts in 30 days; else the products nearest AH-59c's bar, with their sales and days. Then the characters of
-- ours on its side the push would save for, the best gold a day first, with their recipe.
F.WHY_NOT_NEAR, F.WHY_NOT_OTHERS = 2, 3
local function named(id, fallback)                -- the item data's name, else the recipe data's ('item N' is no name)
    local n = nameOf(id)
    if not n or tostring(n):match('^item %d+$') then return fallback or n or ('item ' .. tostring(id)) end
    return n
end
function F.pushWhyNot(key, gpf)
    key = key or me()
    local profs, unread, offered, sellers, near, seen = {}, {}, 0, 0, {}, {}
    for _, prof in ipairs(FS.ask('Recipe data', 'professions') or {}) do
        local have = not F.SIDE_SKILLS[prof] and (FS.ask('Professions', 'skill', prof, key) or FS.ask('Characters', 'skill', prof, key))
        if have and have > 0 and FS.ask('Craft routes', 'levels', key, prof) ~= false then
            local fav = false
            for _, r in ipairs(FS.ask('Recipe data', 'recipes', prof) or {}) do
                if r.fav and r.ri and r.i and not tostring(r.n or ''):find('Certification', 1, true) then
                    fav = true
                    if F.offers(r.ri)[1] and not seen[r.i] then
                        seen[r.i] = true
                        offered = offered + 1
                        if confirmed(r.i) then
                            sellers = sellers + 1
                        else
                            local pr = FS.ask('Prices', 'price', tostring(r.i))
                            local n = pr and tonumber(pr.sales7) or 0
                            if n > 0 then
                                near[#near + 1] = {name = named(r.i, r.n), n = n, d = tonumber(pr.soldDays) or 0}
                            end
                        end
                    end
                end
            end
            if fav then
                profs[#profs + 1] = prof
                if learnedSet(key, prof) == nil then unread[#unread + 1] = prof end
            end
        end
    end
    local c = FS.ask('Characters', 'char', key) or {}
    local who = c.name or tostring(key):match('^[^-]+') or tostring(key)
    local why
    if #profs == 0 then
        why = string.format("%s has no craft that Merchant's Favor recipes are for, so nothing is bought on it", who)
    elseif #unread == #profs then
        why = string.format('your %s recipe list is not read yet: open its window once and it looks again',
            table.concat(unread, ' and '))
    elseif offered == 0 then
        why = string.format("the Favor recipe vendor's prices for your %s are not read yet: open their window at the "
            .. 'Commerce Authority once and it looks again', table.concat(profs, ' and '))
    else
        table.sort(near, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.d > b.d end)
        local parts = {}
        for i = 1, math.min(F.WHY_NOT_NEAR, #near) do
            local x = near[i]
            parts[#parts + 1] = string.format('%s %d sales on %d %s', tostring(x.name), x.n,
                x.d, x.d == 1 and 'day' or 'days')
        end
        why = string.format("none of your %s Favor recipes makes something our scans saw sell (%d sales in 7 days, on %d "
            .. 'days)', table.concat(profs, ' and '), F.SALES_MIN, F.SALES_DAYS)
        if sellers > 0 then why = why .. string.format(' at a profit within %d days', F.PAYBACK_MAX) end
        if #parts > 0 then why = why .. '; closest: ' .. table.concat(parts, ', ') end
        why = why .. '; nothing is bought until one does'
    end
    local all = FS.ask('Characters', 'all') or {}
    local side = (all[key] or {}).side
    local others = {}
    for k, o in pairs(all) do
        if k ~= key and o.side == side then
            local tg = F.pushTarget(F.recipes(k, gpf))
            if tg then others[#others + 1] = {name = o.name or k:match('^[^-]+') or k, tg = tg} end
        end
    end
    table.sort(others, function(a, b) if a.tg.day ~= b.tg.day then return a.tg.day > b.tg.day end return a.name < b.name end)
    local list = {}
    for i = 1, math.min(F.WHY_NOT_OTHERS, #others) do
        local o = others[i]
        list[#list + 1] = string.format('%s (%s)', o.name, tostring(named(o.tg.item, o.tg.r and o.tg.r.rn)))
    end
    return why, list
end
function F.setPush(on)
    local s = F:charSaved()
    if not s then return end
    s.push = on and true or nil
    bump()
    F.update()
    if not on then
        FS.game.say("Favor push off: crates are bought only as your Favor recipes come near your skill (CRATE-04a).")
        return
    end
    local p = F.plan()
    local tg = p.push and p.push.target
    if not tg then
        local why, others = F.pushWhyNot(me(), p.gpf)                                           -- CRATE-25a
        FS.game.say(string.format('Favor push on, but %s (CRATE-25a).%s', why,
            #others > 0 and (' It would save for: ' .. table.concat(others, ', ') .. '; turn it on there.') or ''))
        return
    end
    local asks = {}
    if (tg.gap or 0) > 0 then asks[#asks + 1] = string.format('%s %d', tostring(tg.prof), tonumber(tg.r and tg.r.req) or 0) end
    if not tg.able and tg.standing then asks[#asks + 1] = tostring(F.STANDING_NAME[tg.standing]) .. ' with the Commerce Authority' end
    FS.game.say(string.format("Favor push on: saving %d Merchant's Favor for %s (its %s earns about %s a day%s). You hold %d "
        .. "with your crates; crates and their fills are bought at the house, the cheapest Favor first (CRATE-25).",
        tg.favor, tostring(nameOf(tg.item)), tostring(nameOf(tg.product)), money(tg.day),
        #asks > 0 and ('; it asks ' .. table.concat(asks, ' and ')) or '', p.have or 0))
end
F:answer('setPush', function(on) F.setPush(on) end)
F:answer('recipes', function(key) return (not key or key == me()) and F.plan().recipes or F.recipes(key) end)
F:answer('debug', function()
    local p = F.plan()
    local amount, standing = F.favor()
    local out = {favor = amount, standing = standing, sealed = F.sealed(), short = p.short, stock = p.stock, have = p.have,
                 gpf = p.gpf, recipes = #(p.recipes or {}), sets = {}, fill = p.fill and tostring(p.fill.f.name) or nil,
                 none = p.none and p.none.why or nil, nearHouse = p.nearHouse,
                 push = p.push and {target = p.push.target and p.push.target.item or false, short = p.push.short} or nil}
    out.mails = {}
    for _, m in ipairs(p.mails or {}) do out.mails[#out.mails + 1] = string.format('%d %s to %s', m.n, tostring(m.name), tostring(m.to)) end
    for _, set in ipairs(p.sets) do
        out.sets[#out.sets + 1] = string.format('%s k%d fill %d cost %s value %s%s%s%s', set.id, set.k, set.fill or 0,
            tostring(set.cost), tostring(set.value and math.floor(set.value)), set.funded and ' funded' or '',
            set.free and ' free' or '', set.why and (' (' .. set.why .. ')') or '')
    end
    return out
end)

F.def.init = function(m)
    local b = m:imported()
    if b then m:saved().carried = b end                     -- ArthasForever2's Favor costs and reads
    costsMemo = nil
end
for _, e in ipairs({'PLAYER_ENTERING_WORLD', 'QUEST_TURNED_IN', 'MERCHANT_CLOSED', 'UPDATE_FACTION', 'PLAYER_MONEY',
                    'CURRENCY_DISPLAY_UPDATE'}) do
    F:listen(e, function() F:after(F.READ_AFTER, readFavor, 'favor read') end)
end
F:listen("Merchant's Favor.changed", function()                    -- said only when it moved: rare, so all again
    demandGen, sharedGen = demandGen + 1, sharedGen + 1; bump(); F.update()
end)
F:listen('MERCHANT_SHOW', function()
    merchant = {open = true}
    F:after(F.COSTS_AFTER, function()
        if not merchant.open then return end
        merchant.rows = FS.game.merchantCurrencyCosts(F.CURRENCY) or {}
        if next(merchant.rows) == nil then return end       -- 11-29: no Favor goods here: nothing of Favor's to work out
        merchant.favor = true
        if F.readCosts() then demandGen, sharedGen = demandGen + 1, sharedGen + 1; bump() end
        F.update()
    end, 'favor costs')
end)
F:listen('MERCHANT_CLOSED', function()
    local was = merchant and merchant.favor
    merchant = {open = false}
    if was then F.update() end                               -- 11-29: only a Favor vendor's close changes anything here
end)
for _, e in ipairs({'Characters.profSkills', 'Characters.levelUp', 'Professions.read'}) do
    F:listen(e, function() demandGen = demandGen + 1; bump() end)
end
F:listen('Core.settingChanged', function() demandGen, sharedGen = demandGen + 1, sharedGen + 1; bump() end)
-- OTHER-11ak (12-11, Stormwind: the recipes' demand of every character worked out again each 30 s, 420 ms in his game,
-- though nothing it reads had changed): the prices it weighs move at the house, so a visit's end or a full scan says so
for _, e in ipairs({'AUCTION_HOUSE_CLOSED', 'Auction.scanned'}) do
    F:listen(e, function() demandGen, sharedGen = demandGen + 1, sharedGen + 1; bump() end)
end
-- 11-29: only a Favor item (a crate, a writ) or a crate's bundle (its fill) moved is Favor's business; the plan is made
-- again on that (not on every bag read, 13-15 ms a time in a town)
local updateQueued = false
local function updateSoon()
    if updateQueued then return end
    updateQueued = true
    F:task(function() updateQueued = false; F.update(); return nil end, {label = 'update'})
end
-- OTHER-11n (12-02: every bag change, an arrow shot too, listed every crate's bundles again, ~32 KB a time): the bundles'
-- items are listed once a tooltip read
local bundleSet, bundleSetFor
local function bundleItems()
    if bundleSet and bundleSetFor == (F.bundlesRead or 0) then return bundleSet end
    local set = {}
    for cid in pairs(F.CRATES) do for _, b in ipairs(F.bundles(cid)) do set[b.item] = true end end
    bundleSet, bundleSetFor = set, F.bundlesRead or 0
    return set
end
F:listen('Characters.bags', function()
    if FS.bagsTouched(function(id) return F.kind(id) ~= nil end) then readHeld(); bump(); F.update(); tidy(); return end
    local bundles = bundleItems()
    if FS.bagsTouched(function(id) return bundles[tostring(id)] == true end) then bump(); updateSoon() end
end)
-- 11-29: never on every 25 yd (30 ms a time in his Ashenvale stutter): a town entered or left, or the Commerce
-- Authority's 200 yd line crossed.
local wasAtCommerce
F:listen('Travel.changed', function()
    local at = atCommerce() == true
    if at ~= wasAtCommerce then wasAtCommerce = at; bump(); F.update() end
end)
-- 11-29 (his game, 07:36: 38-72 ms inside every bank read): made again in the frame-budgeted queue, once a frame
for _, e in ipairs({'Characters.bank', 'Travel.town', 'AUCTION_HOUSE_SHOW',
                    'AUCTION_HOUSE_CLOSED', 'House checks.checked', 'Bought.changed', 'Core.ready'}) do
    F:listen(e, function() bump(); updateSoon() end)
end
-- OTHER-11t (12-02, "keep going": the bank's opening and closing each made the whole crate plan again, ~4 ms, ~380 KB,
-- though neither changes what it reads; only the fill's row asks whether the bank is open): the rows are made again from
-- the plan there is; the bank's own read (a new bank) makes the plan again
local rowsQueued = false
local function rowsSoon()
    if rowsQueued then return end
    rowsQueued = true
    F:task(function() rowsQueued = false; F.update(true); return nil end, {label = 'rows'})
end
for _, e in ipairs({'BANKFRAME_OPENED', 'BANKFRAME_CLOSED'}) do F:listen(e, rowsSoon) end
-- 11-29 (his stutter: every gold plan in a town made the whole crate plan again, 17 ms in the test game): only at the
-- house, or with a crate or bundle held, does what Gold paid for change a Favor row
F:listen('Gold.plan', function()                 -- 11-29: in the queue, not inside Gold's news (his game: 11-50 ms)
    if houseOpen() or next(heldFavor(me())) ~= nil then updateSoon() end
end)
F:listen('World.places', function(kind) if kind == 'bank' then F.update() end end)     -- DATA-08b: a camp's banker seen          -- only what Gold paid for changed: the plan's second part
