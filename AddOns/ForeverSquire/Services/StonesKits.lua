-- ForeverSquire service: Stones and kits (squire/spec/items.md; ArthasForever2's Rules/Fight.lua OTHER-08 and
-- Rules/Field.lua's stone and kit buttons with UI-43, OTHER-08a, 08b; rebuilt 12-04: "i haven't been seeing the armor
-- kits recently either").
-- A melee character carries the best weapon stone its weapons take (5 a hand) and an armor kit for each chest, legs,
-- hands and feet piece worn with nothing on it; a tank a spike for a shield worn with nothing on it (OTHER-08d). Each is
-- bought (a vendor, else the house), or made by one of ours when that is cheaper, the stamp counted (PROF-21, MAIL-04):
-- the maker's craft row makes it in a city and Mail takes it to the others (OTHER-08e). With one in the bags, a
-- missing-buffs button (UI-43) puts it on with his click: a stone on a bare hand, a kit on the first bare piece, a spike
-- on a bare shield.
local _, FS = ...
local K = FS.module('Stones and kits', {
    job = "Weapon stones, armor kits and a tank's shield spike: carried, made or bought, put on with a click.",
    saved = {version = 1, limit = 8000},
})
K.KITS = {2304, 2313, 4265, 8173, 15564}                 -- Light .. Rugged Armor Kit, weakest first
K.KIT_SLOTS = {5, 7, 10, 8}                               -- chest, legs, hands, feet: UI-43's order
K.WORD = {[5] = 'chest', [7] = 'legs', [10] = 'hands', [8] = 'feet', [16] = 'main hand', [17] = 'off hand'}
-- Weapon stones by the edge they take (Elemental Sharpening Stone left out: a crit buff, and dear).
K.STONES = {edged = {2862, 2863, 2871, 7964, 12404}, blunt = {3239, 3240, 3241, 7965, 12643}}
K.STONE_WORD = {edged = 'Sharpening stones', blunt = 'Weightstones'}
K.SPIKES = {6042, 7967, 12645}                            -- Iron, Mithril, Thorium Shield Spike
K.PROF = {kit = 'Leatherworking', stone = 'Blacksmithing', spike = 'Blacksmithing'}
-- Which stone a weapon takes, by its subclass (Q-ITEM-24): edged for axes, polearms, swords and daggers, blunt for maces
-- and staves; fist weapons left out (which one they take is not known here: never a guess).
K.EDGE = {[0] = 'edged', [1] = 'edged', [6] = 'edged', [7] = 'edged', [8] = 'edged', [15] = 'edged',
          [4] = 'blunt', [5] = 'blunt', [10] = 'blunt'}
K.HANDS = {16, 17}
K.STONE_COUNT = 5                                         -- a hand, kept to full (FIGHT-12); one lasts 30 minutes
K.SPIKE_COUNT = 1
-- Who is melee: warriors and rogues; paladins, shamans and druids by the spec (Gear's: the Settings pick, else the
-- talents read; none known, nothing). A rogue takes stones only until it poisons (FIGHT-23: the same place on the
-- weapon); a shaman's imbues and a druid's forms leave a stone nothing to do, so they carry kits only.
K.ALWAYS_MELEE = {WARRIOR = true, ROGUE = true}
K.MELEE_SPECS = {PALADIN = {Protection = true, Retribution = true}, SHAMAN = {Enhancement = true},
                 DRUID = {['Feral Combat'] = true, Feral = true}}
K.NO_STONES = {SHAMAN = true, DRUID = true}
K.POISON_LEVEL = 20                                       -- SKILL-05: a rogue's poisons from here
-- OTHER-08d (12-04, "actually probably only tanks need it"): the spike's damage comes only with a block, so only a tank
-- carries one.
K.TANKS = {WARRIOR = {Protection = true}, PALADIN = {Protection = true}}
K.ARMOR, K.WEAPON, K.SHIELD = 4, 2, 6                     -- the game's item class ids, and the shield's subclass
K.UNPRICED = 50000                                        -- PROF-19: a part with no price counts 5g
K.CHEAP = 0.10                                            -- a spike (no level asks one) at most a tenth of his gold (ours)
K.RECHECK = {4, 8}                                        -- seconds after his click on a stone or spike: looked at again
K.STAMP = FS.game.STAMP or 30                             -- MAIL-04
K.KEEP = 60                                               -- seconds the account's plan is kept; events forget it (ours)
K.KIT_PENDING = 15                                        -- OTHER-08a
K.KIT_CHECK, K.KIT_REFUSED = 8, 30 * 60                   -- OTHER-08b
K.ALL = {}
for _, id in ipairs(K.KITS) do K.ALL[id] = 'kit' end
for _, list in pairs(K.STONES) do for _, id in ipairs(list) do K.ALL[id] = 'stone' end end
for _, id in ipairs(K.SPIKES) do K.ALL[id] = 'spike' end

local function me() return FS.game.me() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function lean(id) return FS.ask('Item data', 'lean', tonumber(id)) end
local function levelOf(id) local it = lean(id); return it and it.reqLevel or 0 end
local function nameOf(id) return FS.ask('Item data', 'name', tonumber(id)) or ('item ' .. tostring(id)) end
local function held(item, key, where) return FS.ask('Characters', 'count', tostring(item), where, key) or 0 end
-- In a plan: what a character holds (bags, bank, worn), read once a plan (Characters' shared count).
local function has(memo, item, key)
    if not memo then return held(item, key) end
    memo.counts = memo.counts or {}
    local n = memo.counts[key]
    if not n then n = FS.ask('Characters', 'counts', key) or {}; memo.counts[key] = n end
    return n[tostring(item)] or 0
end
local function short(key) return charOf(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end
local function joinWords(list)
    if #list <= 1 then return list[1] or '' end
    return table.concat(list, ', ', 1, #list - 1) .. ' and ' .. list[#list]
end

-- The permanent enchant on a link: its number, 0 for none, nil with no link (unknown: nothing is decided).
function K.enchantOf(link)
    if type(link) ~= 'string' then return nil end
    local e = link:match('item:%-?%d+:(%-?%d*)')
    if e == nil then return nil end
    return tonumber(e) or 0
end

-- What is on its way to a character (Mail's letters sent, the job board's), counted as its own (MAIL-27).
local function onTheWay(key, item)
    local n = 0
    for _, who in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(who, 'transit', key) or {}) do
            if t.item and FS.game.itemId(t.item) == tonumber(item) then n = n + (t.count or 0) end
        end
    end
    return n
end

------------------------------------------------------------------------------------------------------ who carries
-- {stones, kits, spike, class, level, c} for a melee character, else nil.
function K.role(key)
    local c = charOf(key)
    local cls = c.class and tostring(c.class):upper()
    if not cls then return nil end
    local s = FS.ask('Gear', 'spec', key)
    local spec = type(s) == 'table' and s.known ~= false and s.name or nil
    local melee = K.ALWAYS_MELEE[cls] or (spec ~= nil and K.MELEE_SPECS[cls] ~= nil and K.MELEE_SPECS[cls][spec]) or false
    if not melee then return nil end
    local stones = not K.NO_STONES[cls]
    if cls == 'ROGUE' and (c.level or 1) >= K.POISON_LEVEL then stones = false end
    local tank = spec ~= nil and K.TANKS[cls] ~= nil and K.TANKS[cls][spec] == true
    return {stones = stones, kits = true, spike = tank, class = cls, level = c.level or 1, c = c}
end

-- Who of ours makes an item: {{char, spell, r}} from the books read (learned, with its reagents).
local function recipeIn(prof, key, item)
    local book = FS.ask('Professions', 'book', prof, key)
    for k, r in pairs(type(book) == 'table' and book or {}) do
        if type(k) == 'number' and type(r) == 'table' and r.learned and tostring(r.item) == tostring(item)
                and type(r.reagents) == 'table' and #r.reagents > 0 then
            return k, r
        end
    end
end
function K.makers(item, prof, memo)
    local k = prof .. '|' .. tostring(item)
    if memo and memo[k] then return memo[k] end
    local out = {}
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        if FS.ask('Professions', 'knowsRecipeFor', tostring(item), c, prof) == true then   -- its index first: no book scan
            local spell, r = recipeIn(prof, c, item)
            if spell then out[#out + 1] = {char = c, spell = spell, r = r} end
        end
    end
    if memo then memo[k] = out end
    return out
end
-- A unit's price to buy: a vendor's (never one behind a reputation above Friendly), else the house's usual.
local function unitPrice(item)
    local v = FS.ask('World', 'vendorPrice', tostring(item))
    if v and v.unit and not (v.faction and (v.rank or 0) > 3) then return v.unit, 'vendor' end
    local h = FS.ask('House prices', 'usual', tostring(item))
    if h then return h, 'house' end
    return nil
end
-- What n crafts' parts cost (PROF-19: a part with no price counts 5g).
local function partsCost(r, crafts)
    local total = 0
    for _, g in ipairs(r.reagents or {}) do
        total = total + (unitPrice(g.item) or K.UNPRICED) * (g.count or 1) * crafts
    end
    return total
end

-- The cheapest way to one: bought, or a maker's parts (another's with the stamp); nil when there is none.
local function cheapest(id, prof, key, memo)
    local c = unitPrice(id)
    for _, mk in ipairs(K.makers(id, prof, memo)) do
        local m = partsCost(mk.r, 1) + (mk.char ~= key and K.STAMP or 0)
        if not c or m < c then c = m end
    end
    return c
end
-- The best of a line this level uses and can get (held, a vendor's, priced at the house, or made by one of ours): its
-- id and level. `cap`: one not held must cost at most this (a spike: OTHER-08d).
local function bestOf(list, prof, key, level, memo, cap)
    local best, bestLv
    for _, id in ipairs(list) do
        local lv = levelOf(id)
        if lean(id) and lv <= level and (not bestLv or lv >= bestLv) then
            local ok = has(memo, id, key) > 0
            if not ok then
                local c = cheapest(id, prof, key, memo)
                ok = c ~= nil and (not cap or c <= cap)
            end
            if ok then best, bestLv = id, lv end
        end
    end
    return best, bestLv
end
-- The ones of a line he holds at least as good as the best (the kind he uses now), the best first; how many.
local function atLeast(list, best, lv, key, level, memo)
    local items, have = {best}, has(memo, best, key) + onTheWay(key, best)
    for _, id in ipairs(list) do
        local l = levelOf(id)
        if id ~= best and l >= lv and l <= level and has(memo, id, key) > 0 then
            items[#items + 1] = id
            have = have + has(memo, id, key)
        end
    end
    return items, have
end

-- OTHER-08, 08d: what one character carries: {{key, kind, line, item (the one to get), items (counted), count, have,
-- words}}. A stone line for each kind its hands take; a kit for each bare chest, legs, hands and feet piece; a spike
-- for a tank's bare shield. A piece is bare by its link (none read: nothing decided).
function K.specs(key, memo)
    local r = K.role(key)
    local out = {}
    if not r then return out end
    local eq = r.c.equipped or {}
    if r.stones then
        local per, order = {}, {}
        for _, slot in ipairs(K.HANDS) do
            local e = eq[slot]
            local it = e and e.item and lean(FS.game.itemId(e.item))
            local kind = it and it.classId == K.WEAPON and K.EDGE[it.subclassId or -1]
            if kind then
                if not per[kind] then per[kind] = {n = 0, words = {}}; order[#order + 1] = kind end
                per[kind].n = per[kind].n + 1
                table.insert(per[kind].words, K.WORD[slot])
            end
        end
        for _, kind in ipairs(order) do
            local best, lv = bestOf(K.STONES[kind], K.PROF.stone, key, r.level, memo)
            if best then
                local items, have = atLeast(K.STONES[kind], best, lv, key, r.level, memo)
                out[#out + 1] = {key = 'stone-' .. kind, kind = 'stone', edge = kind, line = K.STONES[kind], item = best,
                                 items = items, have = have, count = K.STONE_COUNT * per[kind].n,
                                 words = joinWords(per[kind].words)}
            end
        end
    end
    if r.kits then
        local bare = {}
        for _, slot in ipairs(K.KIT_SLOTS) do
            local e = eq[slot]
            local it = e and e.item and lean(FS.game.itemId(e.item))
            if it and it.classId == K.ARMOR and K.enchantOf(e.link) == 0 then bare[#bare + 1] = K.WORD[slot] end
        end
        if #bare > 0 then
            local best, lv = bestOf(K.KITS, K.PROF.kit, key, r.level, memo)
            if best then
                local items, have = atLeast(K.KITS, best, lv, key, r.level, memo)
                out[#out + 1] = {key = 'kit', kind = 'kit', line = K.KITS, item = best, items = items, have = have,
                                 count = #bare, words = joinWords(bare)}
            end
        end
    end
    if r.spike then
        local e = eq[17]
        local it = e and e.item and lean(FS.game.itemId(e.item))
        if it and it.classId == K.ARMOR and it.subclassId == K.SHIELD and K.enchantOf(e.link) == 0 then
            local best, lv = bestOf(K.SPIKES, K.PROF.spike, key, r.level, memo, (r.c.money or 0) * K.CHEAP)
            if best then
                local items, have = atLeast(K.SPIKES, best, lv, key, r.level, memo)
                out[#out + 1] = {key = 'spike', kind = 'spike', line = K.SPIKES, item = best, items = items, have = have,
                                 count = K.SPIKE_COUNT, words = 'shield'}
            end
        end
    end
    return out
end

-- PROF-21: bought, or made by one of ours when that is cheaper; another's make comes by mail, its stamp counted (MAIL-04),
-- and never what a vendor sells (MAIL-06: each buys its own). {how = 'vendor'|'house'|'make'|'none', maker, spell, r, cost,
-- unit}.
local function choose(key, s, n, memo)
    local unit, how = unitPrice(s.item)
    local best
    for _, mk in ipairs(K.makers(s.item, K.PROF[s.kind], memo)) do
        if mk.char == key or how ~= 'vendor' then
            local qty = math.max(1, tonumber(mk.r.qty) or 1)
            local cost = partsCost(mk.r, math.ceil(n / qty)) + (mk.char ~= key and K.STAMP or 0)
            if not best or cost < best.cost or (cost == best.cost and mk.char == key) then
                best = {how = 'make', maker = mk.char, spell = mk.spell, r = mk.r, cost = cost}
            end
        end
    end
    if best and not (unit and unit * n <= best.cost) then return best end
    if unit then return {how = how, unit = unit} end
    return {how = 'none'}
end

-- The account's plan: {by = {[char] = specs}, makes = {[maker] = {[item] = {item, n, make, prof, spell, r, who}}}}.
-- A maker makes what each character short of one asks, less what he already holds past his own carry (mailed first).
local plan, planAt
function K.plan()
    local t = FS.game.now()
    if plan and planAt and t - planAt < K.KEEP then return plan end
    local memo = {}
    local p = {by = {}, makes = {}}
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        local list = K.specs(c, memo)
        p.by[c] = list
        for _, s in ipairs(list) do
            local n = s.count - s.have
            s.source = n > 0 and choose(c, s, n, memo) or {how = 'held'}
            if s.source.how == 'make' then
                local m = p.makes[s.source.maker] or {}
                p.makes[s.source.maker] = m
                local e = m[s.item]
                if not e then
                    e = {item = s.item, n = 0, prof = K.PROF[s.kind], spell = s.source.spell, r = s.source.r, who = {}}
                    m[s.item] = e
                end
                e.n = e.n + n
                if c ~= s.source.maker then e.who[#e.who + 1] = c end
            end
        end
    end
    for m, items in pairs(p.makes) do
        for item, e in pairs(items) do
            local own = 0
            for _, s in ipairs(p.by[m] or {}) do if s.item == item then own = own + s.count end end
            e.own = own
            e.make = math.max(0, e.n - math.max(0, has(memo, item, m) - own))
        end
    end
    plan, planAt = p, t
    return p
end
function K.forget() plan, planAt = nil, nil end

------------------------------------------------------------------------------------------------- the carrier's asks
local function whyOf(s)
    local src = s.source or {}
    local by = src.how == 'make' and (src.maker == s.char and 'you make them' or (short(src.maker) .. ' makes them'))
        or (src.how == 'house' and 'bought at the house') or (src.how == 'vendor' and 'bought from a vendor') or nil
    local tail = by and ('; ' .. by) or ''
    if s.kind == 'kit' then
        return string.format('Armor kits for your %s: %d of %d. Each adds armor for good; the button beside To do puts '
            .. 'it on (OTHER-08)%s', s.words, s.have, s.count, tail)
    elseif s.kind == 'spike' then
        return string.format('A shield spike for your shield: %d of %d. It hurts whatever you block, a tank\'s blocks '
            .. 'all fight long; the button beside To do puts it on (OTHER-08d)%s', s.have, s.count, tail)
    end
    return string.format('%s for your %s: %d of %d. Each adds damage for 30 minutes; the button beside To do puts one '
        .. 'on (OTHER-08)%s', K.STONE_WORD[s.edge], s.words, s.have, s.count, tail)
end

-- The carry (OTHER-08): the best one in the bags, to full; the bank's taken out, another's make mailed, a vendor's bought.
-- A maker's craft makes his own; the house's are Buying's (below).
function K.stock(key)
    key = key or me()
    local out = {}
    for _, s in ipairs(K.plan().by[key] or {}) do
        s.char = key
        local others = 0
        for i = 2, #s.items do others = others + held(s.items[i], key, 'bags') end
        local bags = math.max(0, s.count - others)
        if bags > 0 then
            local src = s.source or {}
            local get = {'bank'}
            if src.how == 'vendor' then get[#get + 1] = 'vendor'
            elseif src.how == 'make' and src.maker ~= key then get[#get + 1] = 'mail' end
            out[#out + 1] = {item = tostring(s.item), kind = s.kind, bags = bags, bank = 0, get = get, urgency = 'soon',
                             why = whyOf(s)}
        end
    end
    -- the maker's parts for this visit's crafts (PROF-40, as the alchemist's): in a city the bags, a vendor's bought;
    -- the others send theirs (MAIL-05b), never a vendor's (MAIL-06: each buys its own)
    for _, c in ipairs(K.crafts(key)) do
        for _, g in ipairs(c.mats or {}) do
            local sold = FS.ask('World', 'vendorPrice', tostring(g.item)) ~= nil
            local get
            if key == me() then get = (sold and FS.ask('Professions', 'inCity')) and {'bank', 'vendor'} or {'bank'}
            elseif not sold then get = {'mail'} end
            if get then
                out[#out + 1] = {item = tostring(g.item), kind = 'part', bags = g.count, bank = 0, get = get,
                                 urgency = 'soon', why = 'For ' .. c.label .. ' (OTHER-08e)'}
            end
        end
    end
    return out
end

-- What the house is asked for: a carry the house sells cheapest (AH-43's limit), and a maker's parts no vendor sells.
-- Each saves its fight's minutes (MONEY-18: the fight kit spends the purse).
local function minutesFor(cost, n)
    local m = tonumber(FS.ask('Gold', 'minutes', cost)) or 0
    return math.max(n, m * 2 + n)
end
function K.houseBuys(key)
    key = key or me()
    if key ~= me() then return {} end
    local out = {}
    for _, s in ipairs(K.plan().by[key] or {}) do
        local n = s.count - s.have
        if n > 0 and s.source and s.source.how == 'house' then
            out[#out + 1] = {item = tostring(s.item), count = n, minutes = minutesFor((s.source.unit or 0) * n, n),
                             urgency = 'soon', why = whyOf(s)}
        end
    end
    for _, c in ipairs(K.crafts(key)) do
        for _, g in ipairs(c.mats or {}) do
            local unit, how = unitPrice(g.item)
            local n = g.count - held(g.item, key)
            if how == 'house' and n > 0 then
                out[#out + 1] = {item = tostring(g.item), count = n, part = true, minutes = minutesFor(unit * n, n),
                                 urgency = 'soon', why = 'A part for ' .. c.label .. ' (OTHER-08e)'}
            end
        end
    end
    return out
end

-- Kept: his carry rides in the bags and is never sold; a maker's made ones for the others stay until mailed.
function K.claims(key)
    key = key or me()
    local p = K.plan()
    local out = {}
    for _, s in ipairs(p.by[key] or {}) do
        for i, id in ipairs(s.items) do
            out[#out + 1] = {item = tostring(id), count = i == 1 and s.count or nil, where = 'bags', never = {'sell'},
                             why = whyOf(s)}
        end
    end
    for item, e in pairs(p.makes[key] or {}) do
        if #e.who > 0 and held(item, key) > e.own then
            local names = {}
            for _, c in ipairs(e.who) do names[#names + 1] = short(c) end
            out[#out + 1] = {item = tostring(item), count = 0, where = 'bags', never = {'bank', 'sell'},
                             why = string.format('%s for %s: mailed to them (OTHER-08e)', nameOf(item), joinWords(names))}
        end
    end
    return out
end

-- OTHER-08e: the maker's crafts (the executor's rows, in a city): what he still makes, and first the parts he makes
-- himself (a smith's grinding stones) when the bags are short of them.
function K.crafts(key)
    key = key or me()
    local out = {}
    local items = {}
    for item in pairs(K.plan().makes[key] or {}) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        local e = K.plan().makes[key][item]
        if e.make > 0 then
            local qty = math.max(1, tonumber(e.r.qty) or 1)
            local crafts = math.ceil(e.make / qty)
            local names = {}
            for _, c in ipairs(e.who) do names[#names + 1] = short(c) end
            if e.own > 0 then table.insert(names, 1, 'you') end
            local label = string.format('%d %s for %s', crafts * qty, nameOf(item), joinWords(names))
            local mats = {}
            for _, g in ipairs(e.r.reagents) do
                local need = (g.count or 1) * crafts
                local spell, r = recipeIn(e.prof, key, g.item)
                local miss = need - held(g.item, key)
                if spell and miss > 0 then
                    local q2 = math.max(1, tonumber(r.qty) or 1)
                    local c2 = math.ceil(miss / q2)
                    out[#out + 1] = {key = 'part:' .. tostring(g.item), item = tostring(g.item), spell = spell, prof = e.prof,
                                     count = c2, urgency = 'soon', label = label,
                                     why = string.format('%d %s, a part of %s (OTHER-08e)', c2 * q2, nameOf(g.item), label)}
                    for _, g2 in ipairs(r.reagents) do mats[#mats + 1] = {item = g2.item, count = (g2.count or 1) * c2} end
                else
                    mats[#mats + 1] = {item = g.item, count = need}
                end
            end
            out[#out + 1] = {key = 'best:' .. tostring(item), item = tostring(item), spell = e.spell, prof = e.prof,
                             count = crafts, urgency = 'soon', label = label, mats = mats,
                             why = string.format('%s (OTHER-08e): cheaper made than bought', label)}
        end
    end
    return out
end

K:answer('stock', K.stock)
K:answer('houseBuys', K.houseBuys)
K:answer('claims', K.claims)
K:answer('crafts', K.crafts)
K:answer('role', K.role)

------------------------------------------------------------------------------------------------ the buttons (UI-43)
-- OTHER-08a, 08b: a piece his click is putting a kit on is passed over for 15 s; one that did not take it (the kit
-- still in the bags 8 s after his click) for 30 minutes while it is worn.
local function pending()
    local s = K:charSaved()
    s.kitPending = s.kitPending or {}
    return s.kitPending
end
local function passedOver(slot, e)
    local p = pending()[slot]
    if type(p) ~= 'table' or not e or p.piece ~= e.item then return false end
    local t = FS.game.time()
    return t - (p.at or 0) < K.KIT_PENDING or (p.refused ~= nil and t - p.refused < K.KIT_REFUSED)
end
-- The best of a line in his bags he can use: {id, name}.
local function bestHeld(list, level)
    local best, bestLv
    for _, id in ipairs(list) do
        local lv = levelOf(id)
        if lv <= level and held(id, nil, 'bags') > 0 and (not bestLv or lv >= bestLv) then best, bestLv = id, lv end
    end
    return best
end
local function useOn(id, slot) return {type = 'macro', macrotext = string.format('/use %s\n/use %d', nameOf(id), slot)} end

local shown = {}
local function say(key, n)
    shown[key] = true
    K:need(key, n)
end
function K.buttons()
    local key = me()
    local r = K.role(key)
    local was = shown
    shown = {}
    K.kitAt = nil
    if r and not FS.game.dead() then
        local eq = r.c.equipped or {}
        if r.kits then
            local kit = bestHeld(K.KITS, r.level)
            local bare = {}
            for _, slot in ipairs(K.KIT_SLOTS) do
                local e = eq[slot]
                local it = e and e.item and lean(FS.game.itemId(e.item))
                if it and it.classId == K.ARMOR and K.enchantOf(e.link) == 0 and not passedOver(slot, e) then
                    bare[#bare + 1] = slot
                end
            end
            if kit and #bare > 0 then
                local slot, name = bare[1], nameOf(kit)
                K.kitAt = {slot = slot, kit = kit, piece = eq[slot].item}
                say('kit', {words = 'Use ' .. name .. ' on your ' .. K.WORD[slot], buff = 'Armor kit', urgency = 'now',
                            item = kit, act = useOn(kit, slot), how = 'Puts it on your ' .. K.WORD[slot] .. '.',
                            why = 'Your ' .. K.WORD[slot] .. ' has nothing on it. ' .. name .. ' adds armor to it for good.'
                                .. (#bare > 1 and (' Then ' .. (#bare - 1) .. ' more piece' .. (#bare > 2 and 's' or '') .. '.')
                                    or '') .. ' (OTHER-08, UI-43)'})
            end
        end
        if r.stones then
            local on = FS.game.weaponEnchants() or {}
            for _, slot in ipairs(K.HANDS) do
                local e = eq[slot]
                local it = e and e.item and lean(FS.game.itemId(e.item))
                local kind = it and it.classId == K.WEAPON and K.EDGE[it.subclassId or -1]
                local busy = (slot == 16 and on.main) or (slot == 17 and on.off)
                local stone = kind and not busy and bestHeld(K.STONES[kind], r.level)
                if stone then
                    local name = nameOf(stone)
                    say('stone:' .. slot, {words = 'Use ' .. name .. ' on your ' .. K.WORD[slot], buff = 'Weapon stone',
                        urgency = 'now', item = stone, act = useOn(stone, slot), how = 'Puts it on your ' .. K.WORD[slot] .. '.',
                        why = 'Your ' .. K.WORD[slot] .. ' has nothing on it. ' .. name .. ' adds damage to every hit for '
                            .. '30 minutes; a few seconds standing still (OTHER-08, UI-43)'})
                end
            end
        end
        if r.spike then
            local e = eq[17]
            local it = e and e.item and lean(FS.game.itemId(e.item))
            local spike = it and it.classId == K.ARMOR and it.subclassId == K.SHIELD and K.enchantOf(e.link) == 0
                and bestHeld(K.SPIKES, r.level)
            if spike then
                local name = nameOf(spike)
                say('spike', {words = 'Use ' .. name .. ' on your shield', buff = 'Shield spike', urgency = 'now',
                    item = spike, act = useOn(spike, 17), how = 'Puts it on your shield.',
                    why = 'Your shield has nothing on it. ' .. name .. ' hurts whatever you block, for good: a tank '
                        .. 'blocks all fight long (OTHER-08d)'})
            end
        end
    end
    for k in pairs(was) do if not shown[k] then K:drop(k) end end
end

-- OTHER-08a, 08b: his click on the kit's button; a stone's or a spike's is looked at again once it has gone on.
K:listen('Director.pressed', function(owner, key)
    if owner ~= 'Stones and kits' then return end
    if key ~= 'kit' then
        for _, s in ipairs(K.RECHECK) do K:after(s, K.buttons, 'recheck ' .. key .. ' ' .. s) end
        return
    end
    if not K.kitAt then return end
    local at = K.kitAt
    local before = held(at.kit, nil, 'bags')
    pending()[at.slot] = {at = FS.game.time(), piece = at.piece, kit = at.kit}
    K:after(K.KIT_CHECK, function()
        local p = pending()[at.slot]
        if p and p.piece == at.piece and held(at.kit, nil, 'bags') >= before then p.refused = FS.game.time() end
        K.buttons()
    end, 'kit check ' .. at.slot)
    K:after(K.KIT_PENDING + 0.5, K.buttons, 'kit pending ' .. at.slot)
    K.buttons()
end)

------------------------------------------------------------------------------------------------------- the events
local function again()
    K.forget()
    K.buttons()
    K:announce('crafts')
end
K:listen('Core.ready', again)
for _, e in ipairs({'Characters.equipped', 'Characters.levelUp', 'Professions.read'}) do K:listen(e, again) end
-- his spec picked in Settings (a tank's spike, a melee paladin's stones and kits), his or another's
local function specChanged(name, key) if name == 'Gear' and key == 'spec' then K:after(0.1, again, 'spec') end end
K:listen('Core.settingChanged', specChanged)
K:listen('Core.settingOfChanged', specChanged)
-- a bag change that moved a stone, kit, spike or one of their parts (out of a town the plan waits, FS.calm)
K:listen('Characters.bags', function()
    if FS.bagsTouched(function(id) return K.ALL[id] ~= nil end) then K.buttons() end
    if FS.inField() then
        if FS.bagsTouched(FS.bagsIs.crafted) then FS.calm(K, 'plan', function() K.forget(); K:announce('crafts') end) end
        return
    end
    K.forget()
    K:announce('crafts')
end)
-- a stone wearing off, or put on (the hands' temporary enchant): a melee character's own inventory change
local stoneAs
K:listen('UNIT_INVENTORY_CHANGED', function(unit)
    if unit ~= 'player' then return end
    local key = me()
    if not stoneAs or stoneAs.key ~= key then
        local r = K.role(key)
        if not r then return end
        stoneAs = {key = key, stones = r.stones}
    end
    if stoneAs.stones then FS.calm(K, 'hands', K.buttons) end
end)
for _, e in ipairs({'PLAYER_REGEN_ENABLED', 'PLAYER_ALIVE', 'PLAYER_UNGHOST'}) do K:listen(e, K.buttons) end
K:listen('Characters.levelUp', function() stoneAs = nil end)

K:answer('debug', function()
    local p = K.plan()
    local out = {carry = {}, make = {}, buttons = {}}
    for _, s in ipairs(p.by[me()] or {}) do
        out.carry[#out.carry + 1] = string.format('%s %s: %d of %d, %s', s.key, nameOf(s.item), s.have, s.count,
            s.source and s.source.how or '?')
    end
    for m, items in pairs(p.makes) do
        for item, e in pairs(items) do
            out.make[#out.make + 1] = string.format('%s makes %d %s (%d asked)', short(m), e.make, nameOf(item), e.n)
        end
    end
    for k in pairs(shown) do out.buttons[#out.buttons + 1] = k end
    table.sort(out.buttons)
    return out
end)
