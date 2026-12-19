-- ForeverSquire service: Enchanting (squire/spec/professions.md; ArthasForever2's Rules/Disenchant.lua and the disenchant
-- press of Game/ExecItems.lua: PROF-44..49, MAIL-10, SELL-03, Q-CRAFT-23, Q-SEC-11, Q-SEC-17, Q-SPELL-14, Q-LOOT-07).
-- Disenchant or sell (the player, 11-10: "leveling is the goal, then gold making is the next"; "it has to beat the stamp cost for
-- sure"): a spare piece nothing keeps is worth its materials, at their buying price while the enchanter's leveling uses
-- them, else at what the house reliably nets for them. It is disenchanted only when that beats the sale the house (or a
-- vendor) will make; on another character it is mailed to the enchanter only when it still does with the 30c stamp paid.
-- A piece it disenchants is claimed (kept in the bags, the bank's taken out), so Selling never offers it; the press is the
-- Quick button's, one piece a press (PROF-48).
local _, FS = ...
local E = FS.module('Enchanting', {
    job = 'Disenchanting: what a spare piece is worth disenchanted, who disenchants it, and the press that does it.',
    saved = {version = 1, limit = 60000},
    init = function(m)
        local b = m:imported()                          -- ArthasForever2's deSeen: what Forever's disenchants really gave
        if b and type(b.deSeen) == 'table' then
            local s = m:saved()
            s.seen = s.seen or {}
            for k, rec in pairs(b.deSeen) do
                local v = type(rec) == 'table' and (type(rec.v) == 'table' and rec.v or rec) or nil
                if type(v) == 'table' and tonumber(v.n) then s.seen[k] = {n = tonumber(v.n), mats = v.mats or {}} end
            end
        end
    end,
})
E.LEARN_N = 20               -- PROF-49: disenchants of a row seen before Forever's yield replaces the table (ours)
E.CUT = 0.05                 -- Q-AH-04: the faction house keeps 5%
E.SALE_SHARE = 0.9           -- a material's sale counts at 90%, as the house's sale of the piece does (SELL-05)
E.STAMP = 30                 -- MAIL-04, PROF-44: a 30c stamp a piece (gear does not stack: one attachment each)
E.REFUSED_DAYS = 7           -- PROF-45: the house's sale counts only when it has not refused the piece in 7 days (ours)
E.REFUSE_SPAN = 2            -- PROF-47a: the game's refusal comes within 2 s of the press
E.LOOT_SPAN = 6              -- Q-LOOT-07: a disenchant's materials arrive as a loot window about 5 s later
E.WEAPON, E.ARMOR = 2, 4
-- Crafting and gathering tools are never gear (PROF-50, GEAR-34): ArthasForever2's L.TOOLS.
E.TOOLS = {[5956] = true, [2901] = true, [7005] = true, [6219] = true, [10498] = true, [6218] = true, [6339] = true,
           [11130] = true, [11145] = true, [16207] = true, [9149] = true, [13503] = true, [6256] = true, [6365] = true,
           [6366] = true, [6367] = true, [12225] = true, [19970] = true, [19022] = true}
-- Merchant's Favor items, known by name (CRATE-02, CRATE-03): never disenchanted.
E.FAVOR = {'^Waylaid Crate', '^Notarized Shipping Container', "^Craftsman's Writ", '^Sealed .*Writ$', '^Shipping Label',
           '^Forged Delivery Receipt'}

-- PROF-49, Q-CRAFT-23: the tables (warcraft.wiki.gg "Disenchanting tables", Disenchant Buddy 2.8.0 agreeing row for row)
-- with Forever's corrections: green weapons of item level 21-30 give Greater Magic Essence, never the astral essences
-- (forever-bugs #351); green weapons from 51 give dust 22% and a shard 3%. Forever asks no Enchanting skill to disenchant.
-- Each row: the highest item level it covers, then each outcome {item, chance %, fewest, most}.
local SD, SOUL, VIS, DREAM, ILL = 10940, 11083, 11137, 11176, 16204
local LME, GME, LAE, GAE, LMY, GMY, LNE, GNE, LEE, GEE = 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203
local SGS, LGS, SGLOW, LGLOW, SRS, LRS, SBS, LBS, NEXUS = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725
E.NAMES = {[SD] = 'Strange Dust', [SOUL] = 'Soul Dust', [VIS] = 'Vision Dust', [DREAM] = 'Dream Dust', [ILL] = 'Illusion Dust',
    [LME] = 'Lesser Magic Essence', [GME] = 'Greater Magic Essence', [LAE] = 'Lesser Astral Essence', [GAE] = 'Greater Astral Essence',
    [LMY] = 'Lesser Mystic Essence', [GMY] = 'Greater Mystic Essence', [LNE] = 'Lesser Nether Essence', [GNE] = 'Greater Nether Essence',
    [LEE] = 'Lesser Eternal Essence', [GEE] = 'Greater Eternal Essence', [SGS] = 'Small Glimmering Shard', [LGS] = 'Large Glimmering Shard',
    [SGLOW] = 'Small Glowing Shard', [LGLOW] = 'Large Glowing Shard', [SRS] = 'Small Radiant Shard', [LRS] = 'Large Radiant Shard',
    [SBS] = 'Small Brilliant Shard', [LBS] = 'Large Brilliant Shard', [NEXUS] = 'Nexus Crystal'}
local function o(item, pct, lo, hi) return {item = item, pct = pct, lo = lo, hi = hi or lo} end
local function r(top, ...) return {top = top, out = {...}} end
E.TABLE = {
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

local castingDE = false      -- Q-SEC-17: a Disenchant cast runs
local settling = false       -- Q-SEC-17: a cast went through and the bags are not read again yet (the slot it emptied)
E.SETTLE = 2                 -- seconds a cast's bag read is waited for at most
local target                 -- the piece the last press aimed at: {item, info, at}
local lastLoot               -- PROF-49: the piece a cast just took apart, waiting for its loot: {info, at}
local memo = {at = nil, verdicts = {}, keeps = {}, ench = {}, needs = {}}
local busy = false

local function me() return FS.game.me() end
local function now() return FS.game.now() end
-- the frame's memo (verdicts, keeps, enchanters, material needs), new each frame
local function memoFresh()
    local stamp = now()
    if memo.at ~= stamp then memo = {at = stamp, verdicts = {}, keeps = {}, ench = {}, needs = {}} end
end
local function itemOf(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(math.floor(c or 0)) .. 'c') end
local function short(key) return (FS.ask('Characters', 'char', key) or {}).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end

---------------------------------------------------------------------------------------------------- the tables
-- The table row for a piece ({classId, quality, ilvl} of its item info), and its kind.
function E.row(info)
    if not info or not info.ilvl or info.ilvl <= 0 then return nil end
    local q = info.quality or 0
    local kind = (q == 3 and 'rare') or (q == 4 and 'epic')
        or (q == 2 and (info.classId == E.WEAPON and 'weapon' or 'armor')) or nil
    local t = kind and E.TABLE[kind]
    if not t then return nil end
    for _, row in ipairs(t) do if info.ilvl <= row.top then return row, kind end end
    return t[#t], kind
end
function E.key(info)
    local row, kind = E.row(info)
    return row and (kind .. ':' .. row.top) or nil
end

local function seen()
    local s = E:saved()
    s.seen = s.seen or {}
    return s.seen
end
-- What one piece disenchants into: {{item, chance, yield (average units when it comes), learned}}. PROF-49: a row Forever
-- has shown 20 times gives what it really gave, each material's average a disenchant.
function E.mats(info)
    local row, kind = E.row(info)
    if not row then return {} end
    local out = {}
    local s = seen()[kind .. ':' .. row.top]
    if type(s) == 'table' and (s.n or 0) >= E.LEARN_N then
        local ids = {}
        for id in pairs(s.mats or {}) do ids[#ids + 1] = tostring(id) end
        table.sort(ids)
        for _, id in ipairs(ids) do
            out[#out + 1] = {item = id, chance = 1, yield = (s.mats[id] or s.mats[tonumber(id)] or 0) / s.n, learned = s.n}
        end
        return out
    end
    for _, x in ipairs(row.out) do out[#out + 1] = {item = tostring(x.item), chance = x.pct / 100, yield = (x.lo + x.hi) / 2} end
    return out
end
-- PROF-49: a disenchant's result, {[item id] = units}, added to its row's record.
function E.record(info, mats)
    local key = E.key(info)
    if not key then return false end
    local all = seen()
    local cur = all[key] or {n = 0, mats = {}}
    cur.n = (cur.n or 0) + 1
    cur.mats = cur.mats or {}
    for id, n in pairs(mats or {}) do
        local k = tostring(id)
        cur.mats[k] = (cur.mats[k] or 0) + (tonumber(n) or 0)
    end
    all[key] = cur
    return true
end

----------------------------------------------------------------------------------------------- who disenchants
local function enchanting(key)
    local s = FS.ask('Professions', 'skill', 'Enchanting', key)
    return s and s > 0 and s or nil
end
local function resting(key) return FS.ask('Characters', 'resting', key) == true end
-- The account's enchanter: the Enchanting leveler when it has the skill (his switch), else the playing character with the
-- most Enchanting; never a Resting one (MAIL-30).
function E.accountEnchanter()
    local lead = FS.ask('Craft routes', 'leveler', 'Enchanting')
    if lead and enchanting(lead) and not resting(lead) then return lead end
    local best, bestRank
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        local rk = enchanting(c)
        if rk and not resting(c) and (not best or rk > bestRank or (rk == bestRank and c < best)) then best, bestRank = c, rk end
    end
    return best
end
-- PROF-46: the holder when it has Enchanting, else the account's enchanter.
-- OTHER-11ae (12-06, his debug after a reload: Enchanting's claims 50-55 ms on every bag pass, its disenchant row 54 ms
-- with 17 ms of skill reads and 12 leveler asks): who disenchants is worked out once a frame per holder, not per piece
function E.enchanter(key)
    key = key or me()
    memoFresh()
    local m = memo.ench[key]
    if m ~= nil then return m or nil end
    local e
    if enchanting(key) then e = key else e = E.accountEnchanter() end
    memo.ench[key] = e or false
    return e
end

-- PROF-45: the enchanter's leveling uses a material: it is switched on for Enchanting (PROF-03) and a recipe its window
-- shows learned and still orange or yellow takes it. A window never read: no.
local needsNow
function E.needs(ench, item)
    local k = tostring(ench) .. '|' .. tostring(item)                      -- OTHER-11ae: once a frame each, not per piece
    memoFresh()
    local m = memo.needs[k]
    if m == nil then m = needsNow(ench, item); memo.needs[k] = m end
    return m
end
needsNow = function(ench, item)
    if FS.ask('Craft routes', 'leveler', 'Enchanting') ~= ench then return false end
    local book = FS.ask('Professions', 'book', 'Enchanting', ench)
    if type(book) ~= 'table' then return false end
    for k, rec in pairs(book) do
        if type(k) == 'number' and type(rec) == 'table' and rec.learned and (rec.diff == 'orange' or rec.diff == 'yellow') then
            for _, p in ipairs(rec.reagents or {}) do
                if tostring(p.item) == tostring(item) then return true end
            end
        end
    end
    return false
end

-- PROF-45: a material's worth a unit: its buying price while the enchanter's leveling needs it, else what the house
-- reliably nets for it (DATA-04) at the share the house's own sale of a piece counts at, else a vendor's.
function E.unit(ench, item)
    if E.needs(ench, item) then
        local buy = FS.ask('House prices', 'usual', item)
        if not buy then local v = FS.ask('World', 'vendorPrice', item); buy = v and v.unit end
        return buy or 0
    end
    local w = FS.ask('House prices', 'reliableWorth', item) or 0
    if w > 0 then return w * (1 - E.CUT) * E.SALE_SHARE end
    return FS.ask('House prices', 'vendorPrice', item) or 0
end

-- The materials' worth of n pieces, floored, and the materials.
function E.worth(ench, info, n)
    local total = 0
    local mats = E.mats(info)
    for _, m in ipairs(mats) do total = total + m.chance * m.yield * E.unit(ench, m.item) end
    return math.floor(total * (n or 1)), mats
end
local function matNames(mats)
    local out = {}
    for _, m in ipairs(mats) do out[#out + 1] = E.NAMES[tonumber(m.item) or 0] or nameOf(m.item) end
    return table.concat(out, ', ')
end

---------------------------------------------------------------------------------------------------- the pieces
-- PROF-47a: the game's own refusal (recorded here, or carried as the item's learned noDisenchant), else Forever's data.
function E.refused(item)
    local id = FS.game.itemId(item) or 0
    local s = E:saved()
    if s.refused and s.refused[tostring(id)] then return true end
    local l = FS.ask('Item data', 'learned', tostring(item))
    if l and l.noDisenchant then return true end
    return type(FS.NoDisenchant) == 'table' and FS.NoDisenchant[id] == true or false
end
local function isFavor(name)
    for _, pat in ipairs(E.FAVOR) do if tostring(name or ''):find(pat) then return true end end
    return false
end
-- A piece that may be disenchanted: a green, blue or purple weapon or armor, its item level known, never a tool, a Favor
-- item or one the game will not take apart (PROF-47, 47a).
function E.piece(item)
    local info = itemOf(item)
    if not info or (info.classId ~= E.WEAPON and info.classId ~= E.ARMOR) then return nil end   -- Q-ITEM-02: nothing on a guess
    if E.TOOLS[FS.game.itemId(item) or 0] then return nil end
    if (info.quality or 0) < 2 or (info.quality or 0) > 4 or not E.row(info) then return nil end
    if isFavor(info.name) or E.refused(item) then return nil end
    return info
end

-- PROF-47: what every other module keeps of a character's items (its holding bin, quests, gear to wear, plans), by item.
local function others(key)
    local m = memo.keeps[key]
    if m then return m end
    -- 11-29: Bags knows who claims what (and hands it over while asking us last): no second pass over every module
    m = FS.ask('Bags', 'claimedBy', key, E.name)
    if type(m) == 'table' then memo.keeps[key] = m; return m end
    m = {}
    for _, name in ipairs(FS.answering('claims')) do
        if name ~= E.name then
            for _, c in ipairs(FS.ask(name, 'claims', key) or {}) do if c.item then m[tostring(c.item)] = true end end
        end
    end
    memo.keeps[key] = m
    return m
end
local function fresh() memoFresh() end
local function kept(item, key)
    local m = others(key)
    return m[tostring(item)] or m[tostring(FS.game.itemId(item))] or FS.ask('Bags', 'binned', tostring(item), key) == true
end

-- What a piece sells for, all of them (PROF-45, the memory note of 11-13: "a sale the house will actually make"): a bound
-- piece only at a vendor; else Selling's own way out (the house on its live check, else a vendor); else what it reliably
-- fetches, but no house sale for one the house refused in the last 7 days or gave up on.
function E.sale(st, key)
    local item = tostring(st.item)
    local n = st.count or 1
    local vendor = (FS.ask('House prices', 'vendorPrice', item) or 0) * n
    if st.bound then return vendor, 'a vendor' end
    if not key or key == me() then
        local f = FS.ask('Selling', 'sells', {item = item, count = n, bound = st.bound, damaged = st.damaged})
        if type(f) == 'table' and (f.fate == 'house' or f.fate == 'vendor') and f.value then
            return f.value, f.fate == 'house' and 'the house' or 'a vendor'
        end
    end
    local rec = FS.ask('Selling', 'record', item) or {}
    local refusedLately = (rec.refused or rec.refusedWhy) and rec.at and FS.game.time() - rec.at <= E.REFUSED_DAYS * 86400
    if refusedLately or FS.ask('House prices', 'gaveUp', item, n) == true then return vendor, 'a vendor' end
    local w = FS.ask('House prices', 'worth', item, n) or vendor
    return math.max(w, vendor), w > vendor and 'the house' or 'a vendor'
end

-- The verdict on one stack of a character's (place 'bags' or 'bank'): {fate = 'disenchant' | 'mail', to, value, sale,
-- mats, why} or nothing (it goes the usual way).
function E.verdict(st, key)
    key = key or me()
    fresh()
    local info = E.piece(st.item)
    if not info then return nil end
    local ench = E.enchanter(key)
    if not ench then return nil end
    -- MAIL-10 (below), looked at first (OTHER-11ae: on another character every bank or bound piece had its price worked
    -- out, then went the usual way): a piece for another's enchanter goes by mail from the bags only, never a bound one
    if ench ~= key and (st.bound or info.bind == 1 or st.place ~= 'bags') then return nil end
    -- PROF-47: only a spare piece Gear has judged and nothing else keeps (a piece made or bought to wear never)
    if FS.ask('Gear', 'spare', st.item, key) ~= true or kept(st.item, key) then return nil end
    local n = st.count or 1
    local sale, where = E.sale(st, key)
    if ench == key then
        local v, mats = E.worth(ench, info, n)                                -- PROF-44
        if v <= 0 or v <= sale then return nil end
        return {fate = 'disenchant', value = v, sale = sale, mats = mats,
                why = string.format('Disenchants into %s (about %s); it sells for %s at %s (PROF-44)', matNames(mats),
                    money(v), money(sale), where)}
    end
    -- MAIL-10: never a bound piece (PROF-46: bound gear on another character gets no verdict; MAIL-08), never one that
    -- binds when picked up; from the bags (the letter goes from there): looked at above, before its price
    local v, mats = E.worth(ench, info, n)
    v = v - E.STAMP * n                                                       -- PROF-44: a 30c stamp a piece
    if v <= 0 or v <= sale then return nil end
    return {fate = 'mail', to = ench, value = v, sale = sale, mats = mats,
            why = string.format('%s disenchants it into %s (about %s after the stamp); it sells for %s at %s (MAIL-10)',
                short(ench), matNames(mats), money(v), money(sale), where)}
end

-- Every verdict of a character's, by stack: {{bag, slot, place, item, count, verdict}}.
function E.verdicts(key)
    key = key or me()
    fresh()
    if memo.verdicts[key] then return memo.verdicts[key] end
    local out = {}
    memo.verdicts[key] = out
    busy = true
    local ok, err = pcall(function()
        for _, place in ipairs({'bags', 'bank'}) do
            for bag, c in pairs(FS.ask('Characters', place, key) or {}) do
                for slot, e in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do
                    local st = {bag = bag, slot = slot, place = place, item = e.item, count = e.count or 1, bound = e.bound,
                                damaged = e.damaged}
                    local v = E.verdict(st, key)
                    if v then st.verdict = v; out[#out + 1] = st end
                end
            end
        end
    end)
    busy = false
    if not ok then error(err, 0) end
    table.sort(out, function(a, b)
        if a.place ~= b.place then return a.place == 'bags' end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
    return out
end

------------------------------------------------------------------------------------------------ the items contract
-- A piece it disenchants rides in the bags (the bank's come out), never sold, mailed or banked; one for the enchanter
-- stays in the bags for the letter (a claim of none: Mail sends what this character does not keep), never sold or banked.
E:answer('claims', function(key)
    key = key or me()
    if busy then return {} end
    local by, order = {}, {}
    for _, st in ipairs(E.verdicts(key)) do
        local v = st.verdict
        local k = tostring(st.item)
        if not by[k] then by[k] = {item = k, count = 0, fate = v.fate, why = v.why}; order[#order + 1] = k end
        if by[k].fate == v.fate then by[k].count = by[k].count + (st.count or 1) end
    end
    local out = {}
    for _, k in ipairs(order) do
        local b = by[k]
        if b.fate == 'disenchant' then
            out[#out + 1] = {item = k, count = b.count, where = 'bags', never = {'sell', 'mail', 'bank'}, why = b.why}
        else
            out[#out + 1] = {item = k, count = 0, where = 'bags', never = {'sell', 'bank', 'destroy'}, why = b.why}
        end
    end
    return out
end)
-- MAIL-10: what the enchanter wants mailed to it, asked by the Mail of the character holding it (this one).
E:answer('stock', function(key)
    if not key or key == me() or busy then return {} end
    local out = {}
    for _, st in ipairs(E.verdicts(me())) do
        local v = st.verdict
        if v.fate == 'mail' and v.to == key then
            local has = FS.ask('Characters', 'count', tostring(st.item), nil, key) or 0
            out[#out + 1] = {item = tostring(st.item), bags = has + (st.count or 1), bank = 0, get = {'mail'}, urgency = 'soon',
                             why = v.why}
        end
    end
    return out
end)

-------------------------------------------------------------------------------------------------------- the press
-- PROF-48, Q-SEC-11, Q-SEC-17: where he stands, the Quick button casts Disenchant on the next piece still in the bags and
-- not locked; nothing is armed while a Disenchant cast runs (the next would aim at nothing); never a macro.
function E.next()
    for _, st in ipairs(E.verdicts(me())) do
        if st.place == 'bags' and st.verdict.fate == 'disenchant' then
            local s = FS.game.slotItem(st.bag, st.slot)
            if s and s.item == st.item and not s.locked then return st end
        end
    end
end
function E.update()
    local st = E.next()
    if not st then E:drop('disenchant'); return end
    local name = nameOf(st.item)
    local n = 0
    for _, x in ipairs(E.verdicts(me())) do if x.place == 'bags' and x.verdict.fate == 'disenchant' then n = n + (x.count or 1) end end
    local busyNow = castingDE or settling or FS.game.casting()
    E:need('disenchant', {words = 'Disenchant ' .. tostring(name) .. (n > 1 and (' (' .. n .. ' pieces)') or ''),
                          why = st.verdict.why, urgency = 'now', quick = true,
                          wait = busyNow and 'Disenchanting: the next piece after this cast' or nil,
                          act = (not busyNow) and {type = 'spell', spell = FS.game.disenchantName(), bag = st.bag, slot = st.slot} or nil})
    E.aimed = {item = st.item, bag = st.bag, slot = st.slot}
end
local pendingUpdate = false
local function soon()
    if pendingUpdate then return end
    pendingUpdate = true
    E:task(function() pendingUpdate = false; E.update() end, {label = 'disenchant row'})
end

E:listen('Director.pressed', function(owner, key)
    if owner ~= E.name or key ~= 'disenchant' or not E.aimed then return end
    target = {item = E.aimed.item, info = itemOf(E.aimed.item), at = now()}
end)
-- Q-SPELL-14: a Disenchant cast is known by its spell id.
local function isDE(spell) return tonumber(spell) == FS.game.DISENCHANT_SPELL end
E:listen('UNIT_SPELLCAST_START', function(unit, _, spell)
    if unit == 'player' and isDE(spell) then castingDE = true; soon() end
end)
E:listen('UNIT_SPELLCAST_SUCCEEDED', function(unit, _, spell)
    if unit ~= 'player' or not isDE(spell) then return end
    castingDE = false
    settling = true
    E:after(E.SETTLE, function() if settling then settling = false; soon() end end, 'disenchant settle')
    if target and target.info then lastLoot = {info = target.info, at = now()} end
    soon()
end)
for _, ev in ipairs({'UNIT_SPELLCAST_FAILED', 'UNIT_SPELLCAST_INTERRUPTED', 'UNIT_SPELLCAST_STOP'}) do
    E:listen(ev, function(unit, _, spell)
        if unit == 'player' and (spell == nil or isDE(spell)) and castingDE then castingDE = false; soon() end
    end)
end
-- PROF-49, Q-LOOT-07: what the cast gave comes as a loot window from no creature or object; recorded for its row.
E:listen('LOOT_OPENED', function()
    local l = lastLoot
    if not l or now() - l.at > E.LOOT_SPAN then return end
    local kind = FS.game.guidInfo(FS.game.lootSource())
    if kind == 'Creature' or kind == 'GameObject' or kind == 'Vehicle' then return end
    local mats, any = {}, false
    for _, it in ipairs(FS.game.lootItems() or {}) do
        local id = FS.game.itemId(it.item)
        if id then mats[tostring(id)] = (mats[tostring(id)] or 0) + (it.count or 1); any = true end
    end
    lastLoot = nil
    if any then E.record(l.info, mats) end
end)
-- PROF-47a (11-16, a Lesser Magic Wand just made: "That item is not a valid target."): the game's refusal is kept, so the
-- piece is never offered again; its answer wins over the data's.
E:listen('UI_ERROR_MESSAGE', function(a, b)
    local t = target
    if not (t and now() - t.at <= E.REFUSE_SPAN) then return end
    local text = type(b) == 'string' and b or a                                  -- Q-EVT-14: (type, text)
    if type(text) ~= 'string' or not text:lower():find('not a valid target', 1, true) then return end
    local id = FS.game.itemId(t.item)
    if not id then return end
    local s = E:saved()
    s.refused = s.refused or {}
    s.refused[tostring(id)] = true
    target = nil
    castingDE = false
    FS.game.say(tostring(nameOf(t.item)) .. ' cannot be disenchanted: it will not be asked again.')
    soon()
end)
E:listen('Characters.bags', function() settling = false end)
-- 11-29: the others' claims worked out anew in the background: the disenchant row's aim (a secure cast) follows at once
E:listen('Bags.wants', function(key) if key == nil or key == FS.game.me() then soon() end end)
-- 11-29 (his city stutter): a bags read that moved none of this module's kind of item changes nothing here
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Characters.equipped', 'Characters.profSkills', 'Professions.read',
                     'Craft routes.built', 'Core.ready', 'Travel.town'}) do
    E:listen(ev, function() if ev == 'Characters.bags' and not FS.bagsTouched(FS.bagsIs.disenchant) then return end; soon() end)
end

E:answer('verdict', function(st, key) return E.verdict(st, key) end)
E:answer('enchanter', function(key) return E.enchanter(key) end)
E:answer('mats', function(item) local info = itemOf(item); return info and E.mats(info) or {} end)
E:answer('worth', function(item, n, ench)
    local info = E.piece(item)
    if not info then return 0 end
    return (E.worth(ench or E.enchanter(), info, n or 1))
end)
E:answer('debug', function()
    local out = {enchanter = E.enchanter(), casting = castingDE, pieces = {}, seen = {}}
    for _, st in ipairs(E.verdicts(me())) do
        out.pieces[#out.pieces + 1] = string.format('%s %s %s: %s', st.place, tostring(st.item), st.verdict.fate, st.verdict.why)
    end
    for k, v in pairs(seen()) do out.seen[k] = v.n end
    return out
end)
