-- Disenchant: what a spare piece of gear is worth disenchanted, and who disenchants it (RULES.md
-- PROF-44..49, MAIL-10).
--   * The disenchanter is the holder when it has Enchanting, else the account's enchanter (PROF-46).
--   * A piece nothing keeps (the planner offers fates only for those, PROF-47) is worth its materials:
--     what buying them costs while the enchanter's leveling needs them, else what the house nets for
--     them (PROF-44, PROF-45). The planner weighs that against the house, the vendor and the bank.
--   * The holder disenchants where it stands (a `disenchant` fate; PROF-48 is the big button's), or
--     mails an unbound piece to the enchanter when the materials beat the sale and the stamp (MAIL-10).
--   * The tables are the Classic wiki's with Forever's corrections; after 20 disenchants of a row, what
--     Forever really gave replaces it (PROF-49, Q-CRAFT-23; the `deSeen` fact).
local _, NS = ...
local U, K = NS.U, NS.Know
local D = {}
NS.Disenchant = D

-- PROF-49: what disenchants of each table row gave on Forever, by the row's key ("armor:20"):
-- {n = disenchants seen, mats = {[item id] = units}}. Imported from the old addon's deSeen; added to by
-- the game side after each disenchant (D.record).
NS.Store.KINDS.deSeen = 'disenchant row key ("armor:20")'

D.LEARN_N = 20             -- PROF-49: disenchants of a row seen before Forever's yield replaces the table (ours)
D.CUT = 0.05               -- the faction house's cut (Q-AH-04)
D.SALE_SHARE = 0.9         -- a material's sale counts at 90%, as the house's sale of the piece does (SELL-05)
D.CLASS_WEAPON, D.CLASS_ARMOR = 2, 4

-- The tables (warcraft.wiki.gg "Disenchanting tables", Disenchant Buddy 2.8.0 agreeing row for row)
-- with Forever's corrections (Q-CRAFT-23): green weapons of item level 21-30 give Greater Magic Essence,
-- never the astral essences (forever-bugs #351); green weapons from 51 give dust 22% and a shard 3%.
-- Forever asks no Enchanting skill to disenchant. Each row: the highest item level it covers, then
-- each outcome {item, chance %, fewest, most}.
local SD, SOUL, VIS, DREAM, ILL = 10940, 11083, 11137, 11176, 16204
local LME, GME, LAE, GAE, LMY, GMY, LNE, GNE, LEE, GEE = 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203
local SGS, LGS, SGLOW, LGLOW, SRS, LRS, SBS, LBS, NEXUS = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725
D.NAMES = {[SD] = 'Strange Dust', [SOUL] = 'Soul Dust', [VIS] = 'Vision Dust', [DREAM] = 'Dream Dust', [ILL] = 'Illusion Dust',
    [LME] = 'Lesser Magic Essence', [GME] = 'Greater Magic Essence', [LAE] = 'Lesser Astral Essence', [GAE] = 'Greater Astral Essence',
    [LMY] = 'Lesser Mystic Essence', [GMY] = 'Greater Mystic Essence', [LNE] = 'Lesser Nether Essence', [GNE] = 'Greater Nether Essence',
    [LEE] = 'Lesser Eternal Essence', [GEE] = 'Greater Eternal Essence', [SGS] = 'Small Glimmering Shard', [LGS] = 'Large Glimmering Shard',
    [SGLOW] = 'Small Glowing Shard', [LGLOW] = 'Large Glowing Shard', [SRS] = 'Small Radiant Shard', [LRS] = 'Large Radiant Shard',
    [SBS] = 'Small Brilliant Shard', [LBS] = 'Large Brilliant Shard', [NEXUS] = 'Nexus Crystal'}
local function o(item, pct, lo, hi) return {item = item, pct = pct, lo = lo, hi = hi or lo} end
local function r(top, ...) return {top = top, out = {...}} end
D.TABLE = {
    armor = {                                           -- green armor
        r(15, o(SD, 80, 1, 2), o(LME, 20, 1, 2)),
        r(20, o(SD, 75, 2, 3), o(GME, 20, 1, 2), o(SGS, 5, 1)),
        r(25, o(SD, 75, 4, 6), o(LAE, 15, 1, 2), o(SGS, 10, 1)),
        r(30, o(SOUL, 75, 1, 2), o(GAE, 20, 1, 2), o(LGS, 5, 1)),
        r(35, o(SOUL, 75, 2, 5), o(LMY, 20, 1, 2), o(SGLOW, 5, 1)),
        r(40, o(VIS, 75, 1, 2), o(GMY, 20, 1, 2), o(LGLOW, 5, 1)),
        r(45, o(VIS, 75, 2, 5), o(LNE, 20, 1, 2), o(SRS, 5, 1)),
        r(50, o(DREAM, 75, 1, 2), o(GNE, 20, 1, 2), o(LRS, 5, 1)),
        r(55, o(DREAM, 75, 2, 5), o(LEE, 20, 1, 2), o(SBS, 5, 1)),
        r(60, o(ILL, 75, 1, 2), o(GEE, 20, 1, 2), o(LBS, 5, 1)),
        r(65, o(ILL, 75, 2, 5), o(GEE, 20, 2, 3), o(LBS, 5, 1)),
    },
    weapon = {                                          -- green weapons: the essence first
        r(15, o(LME, 80, 1, 2), o(SD, 20, 1, 2)),
        r(20, o(GME, 75, 1, 2), o(SD, 20, 2, 3), o(SGS, 5, 1)),
        r(25, o(GME, 75, 1, 2), o(SD, 15, 4, 6), o(SGS, 10, 1)),            -- Forever: not Lesser Astral (#351)
        r(30, o(GME, 75, 1, 2), o(SOUL, 20, 1, 2), o(LGS, 5, 1)),           -- Forever: not Greater Astral (#351)
        r(35, o(LMY, 75, 1, 2), o(SOUL, 20, 2, 5), o(SGLOW, 5, 1)),
        r(40, o(GMY, 75, 1, 2), o(VIS, 20, 1, 2), o(LGLOW, 5, 1)),
        r(45, o(LNE, 75, 1, 2), o(VIS, 20, 2, 5), o(SRS, 5, 1)),
        r(50, o(GNE, 75, 1, 2), o(DREAM, 20, 1, 2), o(LRS, 5, 1)),
        r(55, o(LEE, 75, 1, 2), o(DREAM, 22, 2, 5), o(SBS, 3, 1)),
        r(60, o(GEE, 75, 1, 2), o(ILL, 22, 1, 2), o(LBS, 3, 1)),
        r(65, o(GEE, 75, 2, 3), o(ILL, 22, 2, 5), o(LBS, 3, 1)),
    },
    rare = {                                            -- blue: always one shard
        r(25, o(SGS, 100, 1)), r(30, o(LGS, 100, 1)), r(35, o(SGLOW, 100, 1)), r(40, o(LGLOW, 100, 1)),
        r(45, o(SRS, 100, 1)), r(50, o(LRS, 100, 1)), r(55, o(SBS, 100, 1)),
        r(74, o(LBS, 99.5, 1), o(NEXUS, 0.5, 1)),
    },
    epic = {                                            -- purple: shards by the handful, then Nexus Crystals
        r(45, o(SRS, 100, 2, 4)), r(50, o(LRS, 100, 2, 4)), r(55, o(SBS, 100, 2, 4)), r(60, o(NEXUS, 100, 1)),
        r(92, o(NEXUS, 33, 1), o(NEXUS, 67, 2)),
    },
}

-- The table row for a piece ({class, quality, ilvl} from the item info), and its kind.
function D.row(info)
    if not info or not info.ilvl or info.ilvl <= 0 then return nil end
    local q = info.quality or 0
    local kind = (q == 3 and 'rare') or (q == 4 and 'epic')
        or (q == 2 and (info.class == D.CLASS_WEAPON and 'weapon' or 'armor')) or nil
    local t = kind and D.TABLE[kind]
    if not t then return nil end
    for _, row in ipairs(t) do if info.ilvl <= row.top then return row, kind end end
    return t[#t], kind
end

function D.key(info)
    local row, kind = D.row(info)
    return row and (kind .. ':' .. row.top) or nil
end

-- What one piece disenchants into: {{item, chance, yield (average units when it comes), learned}}.
-- PROF-49: a row Forever has shown D.LEARN_N times gives what it really gave, each material's
-- average a disenchant.
function D.mats(ctx, info)
    local row, kind = D.row(info)
    if not row then return {} end
    local out = {}
    local seen = ctx:fact('deSeen', kind .. ':' .. row.top)
    if type(seen) == 'table' and (seen.n or 0) >= D.LEARN_N then
        for _, id in ipairs(U.keys(seen.mats or {})) do
            out[#out + 1] = {item = tostring(id), chance = 1, yield = (seen.mats[id] or 0) / seen.n, learned = seen.n}
        end
        return out
    end
    for _, x in ipairs(row.out) do
        out[#out + 1] = {item = tostring(x.item), chance = x.pct / 100, yield = (x.lo + x.hi) / 2}
    end
    return out
end

-- A disenchant's result, for the game side to record once Forever has given it (PROF-49).
-- mats = {[item id] = units}. Pure: the store only.
function D.record(store, info, mats)
    local key = D.key(info)
    if not key then return false end
    local cur = U.copy(store:get('deSeen', key) or {n = 0, mats = {}})
    cur.n = (cur.n or 0) + 1
    cur.mats = cur.mats or {}
    for id, n in pairs(mats or {}) do
        local k = tostring(id)
        cur.mats[k] = (cur.mats[k] or 0) + (tonumber(n) or 0)
    end
    return store:set('deSeen', key, cur)
end

---------------------------------------------------------------------------------------------------
-- Who disenchants (PROF-46).

local function enchanting(ctx, char)
    local s = ctx:fact('skills', char)
    local e = s and s.Enchanting
    return e and (e.rank or 0) > 0 and e.rank or nil
end
local function resting(ctx, char)
    local s = ctx:fact('settings', char)
    return s and s.resting or false
end

-- The account's enchanter: the Enchanting leveler when it has the skill (his switch), else the one with
-- the most Enchanting; never a Resting character (MAIL-30).
function D.accountEnchanter(ctx)
    local lead = ctx:leveler('Enchanting')
    if lead and enchanting(ctx, lead) and not resting(ctx, lead) then return lead end
    local best, bestRank
    for _, c in ipairs(ctx:keys('identity')) do
        local r = enchanting(ctx, c)
        if r and not resting(ctx, c) and (not best or r > bestRank or (r == bestRank and c < best)) then best, bestRank = c, r end
    end
    return best
end

-- PROF-46: the holder when it has Enchanting, else the account's enchanter.
function D.enchanter(ctx)
    if enchanting(ctx, ctx.char) then return ctx.char end
    return D.accountEnchanter(ctx)
end

-- PROF-45: the enchanter's leveling needs a material: it is switched on for Enchanting (PROF-03) and a
-- recipe it knows that still gives skill takes it (its Enchanting window, read). Never read: no.
function D.needs(ctx, ench, item)
    if ctx:leveler('Enchanting') ~= ench then return false end
    local rec = ctx:fact('recipes', ench)
    local book = rec and rec.Enchanting
    if type(book) ~= 'table' then return false end
    for _, r in pairs(book) do
        if type(r) == 'table' and r.learned and (r.diff == 'orange' or r.diff == 'yellow') then
            for _, p in ipairs(r.reagents or {}) do
                if tostring(p.item) == tostring(item) then return true end
            end
        end
    end
    return false
end

-- A material's worth a unit: its buying price while the enchanter's leveling needs it, else what the
-- house reliably nets for it (DATA-04), at the share the house's own sale of a piece counts at.
function D.unit(ctx, ench, item)
    if D.needs(ctx, ench, item) then
        return ctx:usual(item) or ctx:vendorBuyPrice(item) or 0
    end
    local w = ctx.worth and ctx:worth(item) or 0
    if w > 0 then return w * (1 - D.CUT) * D.SALE_SHARE end
    return ctx:vendorPrice(item)
end

-- The materials' worth of n pieces, floored, and the materials.
function D.worth(ctx, ench, info, n)
    local total = 0
    local mats = D.mats(ctx, info)
    for _, m in ipairs(mats) do total = total + m.chance * m.yield * D.unit(ctx, ench, m.item) end
    return math.floor(total * (n or 1)), mats
end

-- "Strange Dust, Lesser Magic Essence".
local function matNames(ctx, mats)
    local out = {}
    for _, m in ipairs(mats) do
        local id = tonumber(m.item)
        out[#out + 1] = D.NAMES[id or 0] or ctx:name(m.item)
    end
    return table.concat(out, ', ')
end

-- A piece that may be disenchanted: green, blue or purple weapon or armor, its item level known, in
-- the bags or bank, never a tool, a quest item, a Favor item or gear bought for this character
-- (PROF-47: gear crafted or bought to wear is never disenchanted).
function D.piece(ctx, st)
    if st.place ~= 'bags' and st.place ~= 'bank' then return nil end
    local info = ctx:info(st.item)
    if not info or not ctx:isGear(st.item) then return nil end             -- Q-ITEM-02, GEAR-34
    if (info.quality or 0) < K.QUALITY.uncommon or (info.quality or 0) > K.QUALITY.epic then return nil end
    if not D.row(info) then return nil end
    if ctx:isQuestItem(st.item) or ctx:isFavorItem(st.item) then return nil end
    -- PROF-47a: never one the game will not disenchant: its own refusal (recorded live), else the item
    -- data's list (11-16: a Lesser Magic Wand just made, "That item is not a valid target.")
    if ctx:flags(st.item).noDisenchant or (NS.NoDisenchant and NS.NoDisenchant[U.itemId(st.item) or 0]) then return nil end
    local bought = ctx:mine('gearBought')
    if type(bought) == 'table' and bought[st.item] then return nil end
    return info
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- PROF-44 (with PROF-45, PROF-46, PROF-47, PROF-49): the holder that enchants disenchants a piece
-- nothing keeps, worth its materials; the planner gives it the fate when that beats the house's sale
-- and the vendor.
NS.Rules.add{id = 'PROF-44', title = 'Disenchanted for its materials',
    fate = function(ctx, st)
        if D.enchanter(ctx) ~= ctx.char then return end
        local info = D.piece(ctx, st)
        if not info then return end
        local v, mats = D.worth(ctx, ctx.char, info, st.count)
        if v > 0 then
            ctx:offer{fate = 'disenchant', value = v, why = 'Disenchants into ' .. matNames(ctx, mats)}
        end
    end}

-- MAIL-10: a piece worth more disenchanted, the stamp paid, goes to the account's enchanter. Never a
-- bound one (PROF-46: bound gear on another character gets no verdict; MAIL-08).
NS.Rules.add{id = 'MAIL-10', title = 'To the enchanter, worth more disenchanted',
    fate = function(ctx, st)
        if st.bound then return end
        local ench = D.enchanter(ctx)
        if not ench or ench == ctx.char then return end
        local info = D.piece(ctx, st)
        if not info or info.bind == 1 then return end                        -- bind on pickup never goes
        local v, mats = D.worth(ctx, ench, info, st.count)
        v = v - NS.Planner.STAMP * st.count                                 -- PROF-44: a 30c stamp a piece
        if v > 0 then
            ctx:offer{fate = 'mail', to = ench, value = v,
                why = string.format('%s disenchants it into %s', NS.Planner.short(ench), matNames(ctx, mats))}
        end
    end}
